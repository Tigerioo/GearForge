-- GearForge Engine/SlotCatalog.lua
-- Per-slot multi-source gear upgrade catalog (Quest Rewards + AH BOE + 5-Man Dungeon Drops)
-- powering the Paperdoll 17-slot status badges and the right-hand slot candidate browser.

local _, ns = ...

local SlotCatalog = {}
ns.SlotCatalog = SlotCatalog

local pairs, ipairs, max, min, floor, log = pairs, ipairs, math.max, math.min, math.floor, math.log
local LOG10 = log(10)

local function log10(x)
	return log(max(1, x)) / LOG10
end

local function bitAnd(a, b)
	if bit and bit.band then return bit.band(a, b) end
	local res, p = 0, 1
	while a > 0 and b > 0 do
		if (a % 2) == 1 and (b % 2) == 1 then res = res + p end
		a = floor(a / 2); b = floor(b / 2); p = p * 2
	end
	return res
end

local function matchesSide(side, faction)
	if not side or side == 3 or side == 0 then return true end
	if side == 1 then return faction == "Alliance" end
	if side == 2 then return faction == "Horde" end
	return true
end

-- Exact mapping from physical equipment slotID -> matching invTypes
SlotCatalog.SLOT_TO_INVS = {
	[1]  = { 1 },
	[2]  = { 2 },
	[3]  = { 3 },
	[5]  = { 5, 20 },
	[6]  = { 6 },
	[7]  = { 7 },
	[8]  = { 8 },
	[9]  = { 9 },
	[10] = { 10 },
	[11] = { 11 },
	[12] = { 11 },
	[13] = { 12 },
	[14] = { 12 },
	[15] = { 16 },
	[16] = { 17, 13, 21 },
	[17] = { 14, 23, 22, 13 },
	[18] = { 15, 26, 25, 28 },
}

local function invMatchesSlot(inv, slotID)
	local list = SlotCatalog.SLOT_TO_INVS[slotID]
	if not list then return false end
	for i = 1, #list do
		if list[i] == inv then return true end
	end
	return false
end

-- Score a candidate specifically against the user-selected slotID
local function evaluateForSlot(slotID, itemID, item, snapshot)
	local spec = snapshot.spec
	local evalLevel = max(snapshot.level or 1, item.req or 1)
	if not ns.StatScorer.CanEquipItem(item, snapshot.classFile, snapshot.classBit, evalLevel, spec) then
		return nil
	end
	-- Dual-wield guard when inspecting Off-hand (slot 17) with a 1H weapon
	if slotID == 17 and item.cls == 2 then
		local prof = ns.Weights.GetProficiency(snapshot.classFile)
		if (snapshot.level or 1) < (prof.dualWieldLv or 99) then return nil end
	end
	local slots = snapshot.slots or {}
	local curItem = slots[slotID]
	if curItem and curItem.itemID == itemID then return nil end
	-- Unique item already equipped in the OTHER finger/trinket slot
	if item.uniq and snapshot.equippedIDs and snapshot.equippedIDs[itemID] then
		return nil
	end

	local candWithId = {
		itemID = itemID, inv = item.inv, ilvl = item.ilvl, req = item.req,
		q = item.q, cls = item.cls, sub = item.sub, s = item.s,
	}

	local curScore = 0
	local replacesBothHands = false
	local slotCtx
	if slotID == 16 and item.inv == 17 then
		local mh, oh = slots[16], slots[17]
		slotCtx = ns.StatScorer.BuildSlotContext(snapshot, mh, oh)
		curScore = (mh and ns.StatScorer.ScoreItem(mh, spec, slotCtx) or 0)
			+ (oh and ns.StatScorer.ScoreItem(oh, spec, slotCtx) or 0)
		replacesBothHands = (oh ~= nil)
	else
		slotCtx = ns.StatScorer.BuildSlotContext(snapshot, curItem)
		curScore = curItem and ns.StatScorer.ScoreItem(curItem, spec, slotCtx) or 0
	end

	local newScore = ns.StatScorer.ScoreItem(candWithId, spec, slotCtx)
	if newScore <= 0.5 then return nil end

	local delta = newScore - curScore
	local isEmpty = (curItem == nil or curScore <= 0.1)
	local gainPct = isEmpty and 100 or floor((delta / max(1, curScore)) * 100 + 0.5)

	return {
		curItem = curItem,
		curScore = floor(curScore * 10 + 0.5) / 10,
		newScore = newScore,
		delta = floor(delta * 10 + 0.5) / 10,
		gainPct = gainPct,
		isEmptySlot = isEmpty,
		replacesBothHands = replacesBothHands,
	}
end

-- Build full multi-source candidate list for a single equipment slot
function SlotCatalog.GetSlotCandidates(slotID, report, opts)
	opts = opts or {}
	report = report or (ns.UpgradeAggregator and ns.UpgradeAggregator.GetReport())
	if not (report and report.snapshot) then return { slotID = slotID, candidates = {} } end

	local snap = report.snapshot
	local C = ns.Compat
	local items = ns.Items or {}
	local quests = ns.QuestUpgrades or {}
	local milestones = ns.Milestones or {}
	local dungDrops = ns.DungeonDrops or {}
	local dungEnts = ns.DungeonEntrances or {}
	local raidDrops = ns.RaidDrops or {}
	local raidEnts = ns.RaidEntrances or {}
	local specialSources = ns.SpecialSources or {}
	local boeByInv = ns.BOEByInv or {}
	local dungByInv = ns.DungeonByInv or {}
	local raidByInv = ns.RaidByInv or {}
	local specialByInv = ns.SpecialByInv or {}

	local level = snap.level or 1
	local faction = snap.faction or "Alliance"
	local classBit = snap.classBit or 1
	local sourceFilter = opts.sourceFilter or "all" -- "all" | "quest" | "ah" | "dungeon" | "raid"
	local includeUpcoming = (opts.includeUpcoming ~= false)
	local includeEndgame = (opts.includeEndgame ~= false)
	local onlyUpgrades = (opts.onlyUpgrades == true)
	local maxReqLv = includeUpcoming and min(60, level + 5) or level
	local minReqLv = max(1, level - 9)

	local prof = ns.Weights.GetProficiency(snap.classFile)
	local primaryArmorSub = (level >= 40) and prof.armorHigh or prof.armorLow

	-- Helper: allow real upgrades (+5%+), AND when browsing a slot (onlyUpgrades == false) also include
	-- same-level-bracket primary-armor/weapon peers so players can inspect ALL options in their dungeon/quest bracket!
	local function passesSlotFilter(it, ev)
		if not ev then return false end
		if ev.isEmptySlot or ev.gainPct >= 5 then return true end
		if onlyUpgrades then return false end
		-- For non-upgrade peers: keep level-relevant items matching primary armor type (or non-armor/weapon slots)
		if it.cls == 4 and it.sub and it.sub >= 1 and it.sub <= 4 then
			if not (snap.spec and snap.spec.crossArmor) and it.sub ~= primaryArmorSub then
				return false
			end
		end
		local effLv = (it.req and it.req > 0) and it.req or (it.ilvl and max(1, it.ilvl - 5) or 1)
		return effLv >= max(1, level - 8) and ev.gainPct >= -45
	end

	local isCompletedFn = opts.isCompletedFn or (C and C.IsQuestCompleted) or function() return false end
	local priceFn = opts.getPriceFn or (ns.PriceEngine and ns.PriceEngine.GetUnitPrice) or function() return nil end
	local outOfStockFn = opts.isOutOfStockFn or (ns.PriceEngine and ns.PriceEngine.IsOutOfStock) or function() return false end
	local playerMapID = opts.playerMapID or (C and C.GetPlayerMapPosition and C.GetPlayerMapPosition()) or nil

	local money = snap.money or 0
	local budgetRatio = (ns.GetBudgetRatio and ns.GetBudgetRatio()) or 0.40
	local maxBudget = floor(money * budgetRatio)
	local coveredSlots = report.coveredSlots or {}

	local byItemID = {}
	local list = {}

	local function registerCandidate(entry)
		-- Automatically attach Forever 1.60.1 Community BiS tag if item matches current class/spec/phase
		if ns.BisTags and ns.BisTags.GetTag and snap.spec then
			entry.bisTag = ns.BisTags.GetTag(entry.itemID, snap.classFile, snap.spec.key, level)
		end
		local existing = byItemID[entry.itemID]
		if existing then
			-- Prefer quest > dungeon > ah > rep/pvp > raid if an item appears in multiple tables
			local ord = { quest = 1, dungeon = 2, ah = 3, rep = 4, pvp = 5, raid = 6 }
			if (ord[entry.kind] or 9) < (ord[existing.kind] or 9) then
				for i = 1, #list do
					if list[i] == existing then list[i] = entry; break end
				end
				byItemID[entry.itemID] = entry
			end
			return
		end
		byItemID[entry.itemID] = entry
		list[#list + 1] = entry
	end

	-- 1. Quest Rewards for this slot (Solo + 5-Man Dungeon + Raid Token Quests)
	if sourceFilter == "all" or sourceFilter == "quest" or sourceFilter == "raid" then
		for qid, q in pairs(quests) do
			local isRaidQ = (q.raid == true)
			local allowByFilter = (sourceFilter == "raid" and isRaidQ)
				or (sourceFilter == "quest" and (not isRaidQ or includeEndgame))
				or (sourceFilter == "all" and (not isRaidQ or (includeEndgame and level >= 55)))
			if allowByFilter
				and matchesSide(q.side, faction)
				and (not q.reqClass or q.reqClass == 0 or bitAnd(q.reqClass, classBit) ~= 0)
				and not isCompletedFn(qid)
			then
				local reqLv = q.req or 0
				local qLv = q.lvl or reqLv
				if reqLv <= maxReqLv and qLv <= maxReqLv + 10 and qLv >= max(1, level - 14) then
					for _, iid in ipairs(q.rewards or {}) do
						local it = items[iid]
						if it and invMatchesSlot(it.inv, slotID) then
							local ev = evaluateForSlot(slotID, iid, it, snap)
							if passesSlotFilter(it, ev) then
								local ms = milestones[iid]
								local nav = ns.QuestUpgradeEngine.ResolveChainStart(qid, faction, playerMapID, isCompletedFn)
								local zName = (nav.mapID and nav.mapID > 0 and C.GetMapName(nav.mapID)) or "任务区"
								local isSolo = (not isRaidQ) and ((ms and ms.solo ~= nil) and ms.solo or (not q.dungeon))
								local upcoming = reqLv > level
								local srcTag = isRaidQ and "团本任务" or (isSolo and "单人任务" or "副本任务")

								registerCandidate({
									kind = "quest",
									raid = isRaidQ,
									sourceTag = srcTag,
									itemID = iid,
									itemName = C.GetItemName(iid, it.name),
									quality = it.q or 2,
									ilvl = it.ilvl or 0,
									reqLv = reqLv,
									upcoming = upcoming,
									slotID = slotID,
									curItem = ev.curItem,
									curScore = ev.curScore,
									newScore = ev.newScore,
									delta = ev.delta,
									gainPct = ev.gainPct,
									isEmptySlot = ev.isEmptySlot,
									replacesBothHands = ev.replacesBothHands,
									statsBrief = ns.AHUpgradeScanner.FormatStatsBrief(it.s),
									questID = qid,
									questName = q.name,
									questLvl = qLv,
									solo = isSolo,
									milestone = ms,
									zoneName = zName,
									nav = nav,
									routeSummary = isRaidQ
										and string.format("团本兑换【%s】· %s (%s)", q.name, zName, nav.npcName ~= "" and nav.npcName or "团本内")
										or string.format("任务【%s】· 起点 %s (%s)", q.name, zName, nav.npcName ~= "" and nav.npcName or "任务点"),
									routeNote = ms and ms.note or (isRaidQ
										and string.format("需要 %d 级 · 团本兑换任务（%s）", reqLv, zName)
										or string.format("需要 %d 级 · %s · 免费获取", reqLv, isSolo and "单人可完成" or "建议 5 人小队")),
									actionLabel = isRaidQ and ("查看团本坐标 (" .. zName .. ")") or ("打印接取坐标 (" .. zName .. ")"),
									location = (nav.mapID and nav.mapID > 0) and {
										mapID = nav.mapID, zoneName = zName, x = nav.x, y = nav.y, npcName = nav.npcName or "",
										title = (nav.stepQuestID ~= qid and ("前置：" .. nav.stepQuestName) or ("任务：" .. q.name)),
										subtitle = string.format("%s · %s（%s）", zName, nav.npcName ~= "" and nav.npcName or "起始点", it.name),
										kind = "quest", questID = nav.stepQuestID, itemID = iid,
									} or nil,
								})
							end
						end
					end
				end
			end
		end
	end

	-- 2. 5-Man Dungeon Boss Drops for this slot
	if sourceFilter == "all" or sourceFilter == "dungeon" then
		for _, inv in ipairs(SlotCatalog.SLOT_TO_INVS[slotID] or {}) do
			for _, iid in ipairs(dungByInv[inv] or {}) do
				local it = items[iid]
				local dr = dungDrops[iid]
				if it and dr then
					local reqLv = (it.req and it.req > 0) and it.req or dr.minLv
					if reqLv <= maxReqLv and dr.minLv <= maxReqLv + 2 and dr.maxLv >= max(1, level - 7) then
						local ev = evaluateForSlot(slotID, iid, it, snap)
						if passesSlotFilter(it, ev) then
							local ent = dungEnts[dr.key]
							local entZone = ent and ent.mapID and C.GetMapName(ent.mapID) or dr.dungeon
							local upcoming = reqLv > level
							registerCandidate({
								kind = "dungeon",
								sourceTag = "5人本掉落",
								itemID = iid,
								itemName = C.GetItemName(iid, it.name),
								quality = it.q or 3,
								ilvl = it.ilvl or 0,
								reqLv = reqLv,
								upcoming = upcoming,
								slotID = slotID,
								curItem = ev.curItem,
								curScore = ev.curScore,
								newScore = ev.newScore,
								delta = ev.delta,
								gainPct = ev.gainPct,
								isEmptySlot = ev.isEmptySlot,
								replacesBothHands = ev.replacesBothHands,
								statsBrief = ns.AHUpgradeScanner.FormatStatsBrief(it.s),
								dungeonName = dr.dungeon,
								bossName = dr.boss,
								dungeonMinLv = dr.minLv,
								dungeonMaxLv = dr.maxLv,
								zoneName = entZone,
								routeSummary = string.format("%s（%d-%d级）· %s", dr.dungeon, dr.minLv, dr.maxLv, dr.boss),
								routeNote = string.format("5人地下城掉落 · 入口位于 %s", entZone),
								actionLabel = "查看入口坐标 (" .. entZone .. ")",
								location = (ent and ent.mapID and ent.mapID > 0) and {
									mapID = ent.mapID, zoneName = entZone, x = ent.x, y = ent.y,
									title = "副本入口：" .. dr.dungeon,
									subtitle = string.format("%s · %s 掉落【%s】", entZone, dr.boss, it.name),
									kind = "dungeon", itemID = iid,
								} or nil,
							})
						end
					end
				end
			end
		end
	end

	-- 3. Auction House BOE Items for this slot
	if sourceFilter == "all" or sourceFilter == "ah" then
		for _, inv in ipairs(SlotCatalog.SLOT_TO_INVS[slotID] or {}) do
			for _, iid in ipairs(boeByInv[inv] or {}) do
				local it = items[iid]
				if it and it.boe and it.req >= minReqLv and it.req <= maxReqLv and it.ilvl <= maxReqLv + 9 then
					local ev = evaluateForSlot(slotID, iid, it, snap)
					if passesSlotFilter(it, ev) and (not onlyUpgrades or ev.isEmptySlot or ev.gainPct >= 8) then
						local priceCopper, priceSrc = priceFn(iid)
						local isOut = (not (priceCopper and priceCopper > 0)) and ((priceSrc == "unlisted") or (outOfStockFn(iid) == true))
						local overBudget = (priceCopper and money > 0 and priceCopper > maxBudget) and true or false
						local grade = "?"
						if priceCopper and priceCopper > 0 then
							local vs = ev.gainPct / log10(priceCopper / 10000 + 2)
							grade = (vs >= 36 and "S") or (vs >= 20 and "A") or "B"
						end
						local qConf = coveredSlots[slotID]
						local upcoming = (it.req or 0) > level
						local priceStr = (priceCopper and priceCopper > 0) and C.FormatMoneyPlain(priceCopper)
							or (isOut and "当前无货" or "待扫价")
						registerCandidate({
							kind = "ah",
							sourceTag = "AH 装绑",
							itemID = iid,
							itemName = C.GetItemName(iid, it.name),
							quality = it.q or 2,
							ilvl = it.ilvl or 0,
							reqLv = it.req or 1,
							upcoming = upcoming,
							slotID = slotID,
							curItem = ev.curItem,
							curScore = ev.curScore,
							newScore = ev.newScore,
							delta = ev.delta,
							gainPct = ev.gainPct,
							isEmptySlot = ev.isEmptySlot,
							replacesBothHands = ev.replacesBothHands,
							statsBrief = ns.AHUpgradeScanner.FormatStatsBrief(it.s),
							price = priceCopper,
							priceSource = priceSrc,
							outOfStock = isOut,
							grade = grade,
							overBudget = overBudget,
							questConflict = qConf,
							routeSummary = isOut
								and "拍卖行装绑 · 当前拍卖行无货（已扫价）"
								or string.format("拍卖行装绑 · 当前低价 %s%s", priceStr, overBudget and "（超预算）" or ""),
							routeNote = qConf
								and string.format("提示：该部位可免费拿任务装【%s】，请酌情购买", qConf.itemName)
								or (priceCopper and ("性价比评级 " .. grade .. " · 打开拍卖行可一键跳转搜索")
									or (isOut and "最近扫价时拍卖行 0 挂单，打开拍卖行可随时点击重查" or "打开拍卖行后点击即可直接搜索查价")),
							actionLabel = (ns.PriceEngine and ns.PriceEngine.IsAHOpen()) and (isOut and "在拍卖行重查" or "在拍卖行中搜索") or "复制名称 (进AH搜)",
						})
					end
				end
			end
		end
	end

	-- 4. Phase 1 Raid Boss Drops (Dec 10 Onyxia preview — only shown when includeEndgame or sourceFilter == "raid")
	if (sourceFilter == "raid" or (sourceFilter == "all" and includeEndgame and level >= 55)) then
		for _, inv in ipairs(SlotCatalog.SLOT_TO_INVS[slotID] or {}) do
			for _, iid in ipairs(raidByInv[inv] or {}) do
				local it = items[iid]
				local rr = raidDrops[iid]
				if it and rr and (it.req or 60) <= maxReqLv then
					local ev = evaluateForSlot(slotID, iid, it, snap)
					if passesSlotFilter(it, ev) then
						local ent = raidEnts[rr.key]
						local entZone = ent and ent.mapID and C.GetMapName(ent.mapID) or rr.raid
						registerCandidate({
							kind = "raid",
							raid = true,
							sourceTag = string.format("%d人团本", rr.size or 40),
							itemID = iid,
							itemName = C.GetItemName(iid, it.name),
							quality = it.q or 4,
							ilvl = it.ilvl or 60,
							reqLv = it.req or 60,
							upcoming = (it.req or 60) > level,
							slotID = slotID,
							curItem = ev.curItem,
							curScore = ev.curScore,
							newScore = ev.newScore,
							delta = ev.delta,
							gainPct = ev.gainPct,
							isEmptySlot = ev.isEmptySlot,
							replacesBothHands = ev.replacesBothHands,
							statsBrief = ns.AHUpgradeScanner.FormatStatsBrief(it.s),
							raidName = rr.raid,
							bossName = rr.boss,
							zoneName = entZone,
							routeSummary = string.format("%d人团本 · %s (%s)", rr.size or 40, rr.raid or "", rr.boss or "首领"),
							routeNote = string.format("P1首批团本(12月10日开放) · 入口位于 %s", entZone),
							actionLabel = "查看入口坐标 (" .. entZone .. ")",
							location = (ent and ent.mapID and ent.mapID > 0) and {
								mapID = ent.mapID, zoneName = entZone, x = ent.x, y = ent.y,
								title = "团本入口：" .. (rr.raid or ""),
								subtitle = string.format("%s · %s 掉落【%s】", entZone, rr.boss or "首领", it.name),
								kind = "dungeon", itemID = iid,
							} or nil,
						})
					end
				end
			end
		end
	end

	-- 5. Pre-Raid Reputation, BoP Crafted & Own-Faction PvP Rank Gear (available TODAY at Lv.55+!)
	if (sourceFilter == "raid" or (sourceFilter == "all" and level >= 55)) then
		for _, inv in ipairs(SlotCatalog.SLOT_TO_INVS[slotID] or {}) do
			for _, iid in ipairs(specialByInv[inv] or {}) do
				local it = items[iid]
				local sp = specialSources[iid]
				if it and sp and matchesSide(sp.side, faction) and (it.req or 0) <= maxReqLv and (it.req or 0) >= max(1, level - 12) then
					local ev = evaluateForSlot(slotID, iid, it, snap)
					if passesSlotFilter(it, ev) then
						local isPvp = (sp.kind == "pvp")
						local isCraft = (sp.kind == "craft")
						registerCandidate({
							kind = sp.kind,
							raid = false,
							sourceTag = isPvp and "PvP军衔" or (isCraft and "专业制造" or "声望军需"),
							itemID = iid,
							itemName = C.GetItemName(iid, it.name),
							quality = it.q or 3,
							ilvl = it.ilvl or 60,
							reqLv = it.req or 60,
							upcoming = (it.req or 0) > level,
							slotID = slotID,
							curItem = ev.curItem,
							curScore = ev.curScore,
							newScore = ev.newScore,
							delta = ev.delta,
							gainPct = ev.gainPct,
							isEmptySlot = ev.isEmptySlot,
							replacesBothHands = ev.replacesBothHands,
							statsBrief = ns.AHUpgradeScanner.FormatStatsBrief(it.s),
							specialLabel = sp.label or (isPvp and "PvP军衔" or (isCraft and "专业拾绑制造" or "声望奖励")),
							routeSummary = isPvp
								and string.format("本阵营荣誉军衔装备 · %s", sp.label or "PvP军衔")
								or (isCraft and "专业专属制造装备（拾取绑定，需对应专业自制）"
									or string.format("阵营声望军需官兑换 · %s", sp.label or "声望奖励")),
							routeNote = isPvp
								and "通过战场与荣誉击杀提升军衔后于主城军需官处兑换（拾取绑定，非拍卖行装绑）"
								or (isCraft and "学习对应制造专业并收集图纸与材料后自行打造（拾取绑定，不可拍卖行购买）"
									or string.format("提升【%s】声望至%s后于对应军需官处购买", sp.faction or "对应阵营", sp.standing or "要求等级")),
							actionLabel = isPvp and "打开荣誉军衔说明" or (isCraft and "查看专业制造说明" or "查看声望来源"),
						})
					end
				end
			end
		end
	end

	-- Sort: Positive upgrades strictly above non-upgrade peers; usable now > upcoming; milestone & BiS boost
	local function rankKey(c)
		local isUp = (c.isEmptySlot or (c.gainPct and c.gainPct > 0))
		local upGroup = isUp and 500 or 0
		local usableBonus = c.upcoming and -110 or 0
		local msBonus = (isUp and c.milestone) and 75 or 0
		local bisBonus = c.bisTag and ((c.bisTag.tier == 1) and 38 or 16) or 0
		local kindBonus = (c.kind == "quest" and (c.raid and -12 or 22))
			or (c.kind == "dungeon" and 12)
			or (c.kind == "ah" and (c.overBudget and -25 or (c.outOfStock and -22 or 8)))
			or (c.kind == "rep" and 0)
			or (c.kind == "pvp" and -6)
			or -10 -- raid drops: still high when gainPct is huge, while Pre-BiS quests/milestones stay accessible!
		return upGroup + usableBonus + msBonus + bisBonus + kindBonus + (c.gainPct or 0)
	end

	table.sort(list, function(a, b)
		local ra, rb = rankKey(a), rankKey(b)
		if ra ~= rb then return ra > rb end
		if a.delta ~= b.delta then return a.delta > b.delta end
		return a.itemID < b.itemID
	end)

	local trimmed = {}
	for i = 1, min(60, #list) do
		trimmed[i] = list[i]
	end

	-- Attach slot's enchant audit info
	local enchInfo = nil
	if report.enchants and report.enchants.items then
		for _, e in ipairs(report.enchants.items) do
			if e.slotID == slotID then enchInfo = e; break end
		end
	end

	local eq = snap.slots and snap.slots[slotID]
	local curScore = eq and ns.StatScorer.ScoreItem(eq, snap.spec) or 0

	return {
		slotID = slotID,
		slotName = (ns.GearInspector and ns.GearInspector.SLOT_NAME_BY_ID[slotID]) or "装备槽",
		equipped = eq,
		equippedScore = curScore,
		enchantInfo = enchInfo,
		candidates = trimmed,
		totalFound = #list,
	}
end

-- Fast 17-slot status summary for left-hand Paperdoll badges
function SlotCatalog.BuildSlotSummaries(report, opts)
	local snap = report and report.snapshot
	if not snap then return {}, 16 end

	local summaries = {}
	local bestSlotID, bestRank = 16, -1

	for _, meta in ipairs(ns.GearInspector.SLOT_LIST) do
		local sid = meta.id
		local cat = SlotCatalog.GetSlotCandidates(sid, report, {
			sourceFilter = "all",
			includeUpcoming = false,
			includeEndgame = false, -- Left Paperdoll prioritizes immediately actionable Pre-BiS / leveling upgrades
			onlyUpgrades = true,
			isCompletedFn = opts and opts.isCompletedFn,
			getPriceFn = opts and opts.getPriceFn,
			playerMapID = opts and opts.playerMapID,
		})
		if not cat.candidates[1] and (snap.level or 1) >= 58 then
			-- Geared Lv.60 slot with no Pre-BiS upgrades left -> surface Raid/Rep/PvP Endgame upgrade!
			cat = SlotCatalog.GetSlotCandidates(sid, report, {
				sourceFilter = "all",
				includeUpcoming = false,
				includeEndgame = true,
				onlyUpgrades = true,
				isCompletedFn = opts and opts.isCompletedFn,
				getPriceFn = opts and opts.getPriceFn,
				playerMapID = opts and opts.playerMapID,
			})
		end
		local top = cat.candidates[1]
		local eq = snap.slots and snap.slots[sid]

		local bestGain = top and top.gainPct or 0
		local bestKind = top and top.kind or nil
		local rank = bestGain + (top and top.milestone and 50 or 0) + (sid == 16 and 15 or 0)
		if top and rank > bestRank then
			bestRank = rank
			bestSlotID = sid
		end

		summaries[sid] = {
			slotID = sid,
			slotName = meta.name,
			equipped = eq,
			isEmpty = (eq == nil),
			bestGainPct = bestGain,
			bestKind = bestKind,
			bestItemName = top and top.itemName or nil,
			bestIsMilestone = (top and top.milestone ~= nil) and true or false,
			candidateCount = cat.totalFound or 0,
		}
	end

	return summaries, bestSlotID
end

---------------------------------------------------------------------------
-- Global All-Item Gear Search (searches ALL 7,200+ items across every source)
---------------------------------------------------------------------------

local INV_TO_PRIMARY_SLOT = {
	[1] = 1, [2] = 2, [3] = 3, [5] = 5, [20] = 5,
	[6] = 6, [7] = 7, [8] = 8, [9] = 9, [10] = 10,
	[11] = 11, [12] = 13, [16] = 15,
	[17] = 16, [13] = 16, [21] = 16,
	[14] = 17, [22] = 17, [23] = 17,
	[15] = 18, [25] = 18, [26] = 18, [28] = 18,
}

local ARMOR_SUB_NAMES = {
	[1] = "布甲", [2] = "皮甲", [3] = "锁甲", [4] = "板甲", [6] = "盾牌",
}

local WEAPON_SUB_NAMES = {
	[0] = "单手斧", [1] = "双手斧", [2] = "弓", [3] = "枪械",
	[4] = "单手锤", [5] = "双手锤", [6] = "长柄", [7] = "单手剑",
	[8] = "双手剑", [10] = "法杖", [13] = "拳套", [15] = "匕首",
	[16] = "投掷", [18] = "弩", [19] = "魔杖",
}

local questByItemCache = nil

local function getQuestByItem()
	if questByItemCache then return questByItemCache end
	questByItemCache = {}
	for qid, q in pairs(ns.QuestUpgrades or {}) do
		for _, iid in ipairs(q.rewards or {}) do
			local bucket = questByItemCache[iid]
			if not bucket then
				bucket = {}
				questByItemCache[iid] = bucket
			end
			bucket[#bucket + 1] = qid
		end
	end
	return questByItemCache
end

local function pickQuestForItem(qids, faction, isCompletedFn)
	if not qids or #qids == 0 then return nil, false, false end
	local quests = ns.QuestUpgrades or {}
	local bestOwnOpen, bestOwnDone, bestAny = nil, nil, nil
	for _, qid in ipairs(qids) do
		local q = quests[qid]
		if q then
			if not bestAny then bestAny = qid end
			if matchesSide(q.side, faction) then
				if not isCompletedFn(qid) then
					if not bestOwnOpen then bestOwnOpen = qid end
				else
					if not bestOwnDone then bestOwnDone = qid end
				end
			end
		end
	end
	if bestOwnOpen then return bestOwnOpen, false, false end
	if bestOwnDone then return bestOwnDone, true, false end
	return bestAny, (bestAny and isCompletedFn(bestAny) or false), true
end

local function pickCompareSlotID(inv, snapshot)
	local base = INV_TO_PRIMARY_SLOT[inv]
	if not base then return nil end
	local slots = (snapshot and snapshot.slots) or {}
	local spec = snapshot and snapshot.spec
	if base == 11 then
		local s11 = slots[11] and ns.StatScorer.ScoreItem(slots[11], spec) or 0
		local s12 = slots[12] and ns.StatScorer.ScoreItem(slots[12], spec) or 0
		return (s12 < s11) and 12 or 11
	elseif base == 13 then
		local s13 = slots[13] and ns.StatScorer.ScoreItem(slots[13], spec) or 0
		local s14 = slots[14] and ns.StatScorer.ScoreItem(slots[14], spec) or 0
		return (s14 < s13) and 14 or 13
	end
	return base
end

function SlotCatalog.SearchAllItems(rawQuery, report, opts)
	opts = opts or {}
	report = report or (ns.UpgradeAggregator and ns.UpgradeAggregator.GetReport())
	local snap = (report and report.snapshot) or {}
	local C = ns.Compat
	local items = ns.Items or {}
	local quests = ns.QuestUpgrades or {}
	local milestones = ns.Milestones or {}
	local dungDrops = ns.DungeonDrops or {}
	local dungEnts = ns.DungeonEntrances or {}
	local raidDrops = ns.RaidDrops or {}
	local raidEnts = ns.RaidEntrances or {}
	local specialSources = ns.SpecialSources or {}
	local qByItem = getQuestByItem()

	local trimmed = (rawQuery or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local totalDB = (ns.ItemsMeta and ns.ItemsMeta.total) or 0
	if trimmed == "" then
		return { query = "", totalMatched = 0, totalDB = totalDB, candidates = {} }
	end

	local sourceFilter = opts.sourceFilter or "all" -- "all" | "quest" | "ah" | "dungeon" | "raid"
	local onlyUsable = (opts.onlyUsable == true)
	local onlyUpgrades = (opts.onlyUpgrades == true)
	local limit = opts.limit or 80

	local level = snap.level or 1
	local faction = snap.faction or "Alliance"
	local classFile = snap.classFile or "WARRIOR"
	local classBit = snap.classBit or 1
	local isCompletedFn = opts.isCompletedFn or (C and C.IsQuestCompleted) or function() return false end
	local priceFn = opts.getPriceFn or (ns.PriceEngine and ns.PriceEngine.GetUnitPrice) or function() return nil end
	local outOfStockFn = opts.isOutOfStockFn or (ns.PriceEngine and ns.PriceEngine.IsOutOfStock) or function() return false end
	local playerMapID = opts.playerMapID or (C and C.GetPlayerMapPosition and C.GetPlayerMapPosition()) or nil

	local money = snap.money or 0
	local budgetRatio = (ns.GetBudgetRatio and ns.GetBudgetRatio()) or 0.40
	local maxBudget = floor(money * budgetRatio)
	local coveredSlots = (report and report.coveredSlots) or {}
	local slotNames = (ns.GearInspector and ns.GearInspector.SLOT_NAME_BY_ID) or {}

	-- Parse exact ID query or space-separated multi-keyword tokens
	local exactID = tonumber(trimmed:match("^#?(%d+)$"))
	local tokens = {}
	if not exactID then
		for tok in trimmed:lower():gmatch("%S+") do
			tokens[#tokens + 1] = tok
		end
	end
	if not exactID and #tokens == 0 then
		return { query = trimmed, totalMatched = 0, totalDB = totalDB, candidates = {} }
	end

	local matches = {}

	for iid, it in pairs(items) do
		local qids = qByItem[iid]
		local dr = dungDrops[iid]
		local rr = raidDrops[iid]
		local sp = specialSources[iid]

		-- Determine primary acquisition kind
		local kind, isRaidQ = "other", false
		local qid, qDone, qOtherFaction = nil, false, false
		if qids then
			qid, qDone, qOtherFaction = pickQuestForItem(qids, faction, isCompletedFn)
			if qid then
				kind = "quest"
				isRaidQ = (quests[qid] and quests[qid].raid == true) or false
			end
		elseif dr then
			kind = "dungeon"
		elseif rr then
			kind = "raid"
		elseif sp then
			kind = sp.kind or "rep"
		elseif it.boe then
			kind = "ah"
		end

		-- Apply source filter pill
		local passSource = (sourceFilter == "all")
			or (sourceFilter == "quest" and kind == "quest")
			or (sourceFilter == "dungeon" and kind == "dungeon")
			or (sourceFilter == "ah" and (kind == "ah" or it.boe == true))
			or (sourceFilter == "raid" and (kind == "raid" or kind == "rep" or kind == "pvp" or isRaidQ))

		if passSource then
			local itemName = (C and C.GetItemName(iid, it.name)) or it.name or ""
			local lowName = itemName:lower()
			local matchScore = 0

			if exactID then
				if iid == exactID then
					matchScore = 3000
				elseif tostring(iid):find(tostring(exactID), 1, true) then
					matchScore = 900
				end
			else
				-- Fast check against name first, only build extended haystack if needed!
				local allInName = true
				for i = 1, #tokens do
					if not lowName:find(tokens[i], 1, true) then
						allInName = false
						break
					end
				end

				if allInName then
					if lowName == trimmed:lower() then
						matchScore = 2000
					elseif lowName:sub(1, #tokens[1]) == tokens[1] then
						matchScore = 1200
					else
						matchScore = 800
					end
				else
					-- Extended haystack: slot name, armor/weapon type, quest/dungeon/raid/boss/zone/faction, stats
					local slotID0 = INV_TO_PRIMARY_SLOT[it.inv]
					local sName = (slotID0 and slotNames[slotID0]) or ""
					local subName = (it.cls == 4 and ARMOR_SUB_NAMES[it.sub]) or (it.cls == 2 and WEAPON_SUB_NAMES[it.sub]) or ""
					local qRec = qid and quests[qid]
					local srcHay = ""
					if qRec then
						local qMap = (qRec.mapID and qRec.mapID > 0 and C and C.GetMapName(qRec.mapID)) or ""
						srcHay = (qRec.name or "") .. " " .. qMap .. " 任务 " .. (isRaidQ and "团本任务" or "单人任务")
					elseif dr then
						local ent = dungEnts[dr.key]
						local ez = (ent and ent.mapID and C and C.GetMapName(ent.mapID)) or ""
						srcHay = (dr.dungeon or "") .. " " .. (dr.boss or "") .. " " .. ez .. " 5人本 副本"
					elseif rr then
						local ent = raidEnts[rr.key]
						local ez = (ent and ent.mapID and C and C.GetMapName(ent.mapID)) or ""
						srcHay = (rr.raid or "") .. " " .. (rr.boss or "") .. " " .. ez .. " 团本"
					elseif sp then
						srcHay = (sp.label or "") .. " " .. (sp.faction or "") .. " " .. (sp.kind == "pvp" and "pvp 军衔 荣誉" or "声望 军需官")
					elseif it.boe then
						srcHay = "ah 装绑 拍卖行"
					else
						srcHay = "世界 制造 其他"
					end
					if it.boe then srcHay = srcHay .. " ah 装绑" end
					local statsTxt = (ns.AHUpgradeScanner and ns.AHUpgradeScanner.FormatStatsBrief(it.s)) or ""
					local hay = (lowName .. " " .. sName .. " " .. subName .. " " .. srcHay .. " " .. statsTxt):lower()

					local okAll = true
					for i = 1, #tokens do
						if not hay:find(tokens[i], 1, true) then
							okAll = false
							break
						end
					end
					if okAll then
						matchScore = 300
						if lowName:find(tokens[1], 1, true) then matchScore = matchScore + 250 end
					end
				end
			end

			if matchScore > 0 then
				-- Evaluate equippability & score against player's current gear
				local cmpSlotID = pickCompareSlotID(it.inv, snap)
				local reqLv = (it.req and it.req > 0) and it.req or 1
				local evalLv = max(level, reqLv)
				local canEquip = (snap.spec ~= nil)
					and ns.StatScorer.CanEquipItem(it, classFile, classBit, evalLv, snap.spec) or false
				local otherFaction = false
				if kind == "quest" and qOtherFaction then otherFaction = true end
				if sp and not matchesSide(sp.side, faction) then otherFaction = true end

				local alreadyEquipped = (snap.equippedIDs and snap.equippedIDs[iid]) and true or false
				local ev = nil
				if canEquip and cmpSlotID and not alreadyEquipped then
					ev = evaluateForSlot(cmpSlotID, iid, it, snap)
				end

				local passUsable = (not onlyUsable) or (canEquip and not otherFaction)
				local passUp = (not onlyUpgrades) or (ev ~= nil and (ev.isEmptySlot or (ev.gainPct or 0) > 0))

				if passUsable and passUp then
					matches[#matches + 1] = {
						iid = iid,
						it = it,
						itemName = itemName,
						kind = (sourceFilter == "ah" and it.boe) and "ah" or kind,
						isRaidQ = isRaidQ,
						qid = qid,
						qDone = qDone,
						dr = dr,
						rr = rr,
						sp = sp,
						cmpSlotID = cmpSlotID,
						canEquip = canEquip,
						otherFaction = otherFaction,
						alreadyEquipped = alreadyEquipped,
						ev = ev,
						matchScore = matchScore,
					}
				end
			end
		end
	end

	-- Rank: exact/name match > usable by current class > same faction > higher ilvl/gain
	table.sort(matches, function(a, b)
		if a.matchScore ~= b.matchScore then return a.matchScore > b.matchScore end
		local au = (a.canEquip and not a.otherFaction) and 1 or 0
		local bu = (b.canEquip and not b.otherFaction) and 1 or 0
		if au ~= bu then return au > bu end
		local ag = (a.ev and a.ev.gainPct) or -999
		local bg = (b.ev and b.ev.gainPct) or -999
		if a.canEquip and b.canEquip and ((ag > 0) ~= (bg > 0)) then return ag > bg end
		if (a.it.ilvl or 0) ~= (b.it.ilvl or 0) then return (a.it.ilvl or 0) > (b.it.ilvl or 0) end
		if (a.it.q or 0) ~= (b.it.q or 0) then return (a.it.q or 0) > (b.it.q or 0) end
		return a.iid < b.iid
	end)

	-- Materialize top N entries with full route/nav/price metadata (fast: at most `limit` items!)
	local candidates = {}
	local nOut = min(limit, #matches)
	for i = 1, nOut do
		local m = matches[i]
		local iid, it, ev = m.iid, m.it, m.ev
		local slotID = m.cmpSlotID or INV_TO_PRIMARY_SLOT[it.inv] or 16
		local sName = slotNames[slotID] or "装备"
		local subLabel = (it.cls == 4 and ARMOR_SUB_NAMES[it.sub]) or (it.cls == 2 and WEAPON_SUB_NAMES[it.sub]) or ""
		local statsBrief = (ns.AHUpgradeScanner and ns.AHUpgradeScanner.FormatStatsBrief(it.s)) or ""
		local bisTag = (ns.BisTags and ns.BisTags.GetTag and snap.spec)
			and ns.BisTags.GetTag(iid, classFile, snap.spec.key, level) or nil
		local ms = milestones[iid]
		local reqLv = (it.req and it.req > 0) and it.req or 1

		local entry = {
			kind = m.kind,
			raid = (m.kind == "raid" or m.kind == "rep" or m.kind == "pvp" or m.isRaidQ),
			itemID = iid,
			itemName = m.itemName,
			quality = it.q or 2,
			ilvl = it.ilvl or 0,
			reqLv = reqLv,
			upcoming = reqLv > level,
			slotID = slotID,
			slotName = sName,
			subLabel = subLabel,
			canEquip = m.canEquip,
			otherFaction = m.otherFaction,
			alreadyEquipped = m.alreadyEquipped,
			completed = m.qDone,
			curItem = ev and ev.curItem or (snap.slots and snap.slots[slotID]),
			curScore = ev and ev.curScore or 0,
			newScore = ev and ev.newScore or 0,
			delta = ev and ev.delta or 0,
			gainPct = ev and ev.gainPct or 0,
			isEmptySlot = ev and ev.isEmptySlot or false,
			replacesBothHands = ev and ev.replacesBothHands or false,
			statsBrief = statsBrief,
			bisTag = bisTag,
			milestone = ms,
		}

		if m.kind == "quest" and m.qid and quests[m.qid] then
			local q = quests[m.qid]
			local qFaction = m.otherFaction and (faction == "Alliance" and "Horde" or "Alliance") or faction
			local nav = ns.QuestUpgradeEngine.ResolveChainStart(m.qid, qFaction, playerMapID, isCompletedFn)
			local zName = (nav.mapID and nav.mapID > 0 and C.GetMapName(nav.mapID)) or "任务区"
			local isSolo = (not m.isRaidQ) and ((ms and ms.solo ~= nil) and ms.solo or (not q.dungeon))
			entry.questID = m.qid
			entry.questName = q.name
			entry.reqLv = q.req or reqLv
			entry.upcoming = entry.reqLv > level
			entry.solo = isSolo
			entry.zoneName = zName
			entry.nav = nav
			entry.sourceTag = m.isRaidQ and "团本任务" or (isSolo and "单人任务" or "副本任务")
			if m.qDone then entry.sourceTag = entry.sourceTag .. "(已完成)" end
			if m.otherFaction then entry.sourceTag = "敌对任务" end
			entry.routeSummary = m.isRaidQ
				and string.format("团本兑换【%s】· %s (%s)", q.name, zName, nav.npcName ~= "" and nav.npcName or "团本内")
				or string.format("任务【%s】· 起点 %s (%s)", q.name, zName, nav.npcName ~= "" and nav.npcName or "任务点")
			entry.routeNote = ms and ms.note or string.format("需要 %d 级 · %s · 编号 #%d", entry.reqLv, entry.sourceTag, iid)
			entry.actionLabel = m.isRaidQ and ("查看团本坐标 (" .. zName .. ")") or ("打印接取坐标 (" .. zName .. ")")
			entry.location = (not m.otherFaction and nav.mapID and nav.mapID > 0) and {
				mapID = nav.mapID, zoneName = zName, x = nav.x, y = nav.y, npcName = nav.npcName or "",
				title = (nav.stepQuestID ~= m.qid and ("前置：" .. nav.stepQuestName) or ("任务：" .. q.name)),
				subtitle = string.format("%s · %s（%s）", zName, nav.npcName ~= "" and nav.npcName or "起始点", m.itemName),
				kind = "quest", questID = nav.stepQuestID, itemID = iid,
			} or nil
		elseif m.kind == "dungeon" and m.dr then
			local dr = m.dr
			local ent = dungEnts[dr.key]
			local entZone = ent and ent.mapID and C.GetMapName(ent.mapID) or dr.dungeon
			entry.sourceTag = "5人本掉落"
			entry.dungeonName = dr.dungeon
			entry.bossName = dr.boss
			entry.zoneName = entZone
			entry.routeSummary = string.format("%s（%d-%d级）· %s", dr.dungeon, dr.minLv, dr.maxLv, dr.boss)
			entry.routeNote = string.format("5人地下城掉落 · 入口位于 %s · 编号 #%d", entZone, iid)
			entry.actionLabel = "查看入口坐标 (" .. entZone .. ")"
			entry.location = (ent and ent.mapID and ent.mapID > 0) and {
				mapID = ent.mapID, zoneName = entZone, x = ent.x, y = ent.y,
				title = "副本入口：" .. dr.dungeon,
				subtitle = string.format("%s · %s 掉落【%s】", entZone, dr.boss, m.itemName),
				kind = "dungeon", itemID = iid,
			} or nil
		elseif m.kind == "raid" and m.rr then
			local rr = m.rr
			local ent = raidEnts[rr.key]
			local entZone = ent and ent.mapID and C.GetMapName(ent.mapID) or rr.raid
			entry.sourceTag = string.format("%d人团本", rr.size or 40)
			entry.raidName = rr.raid
			entry.bossName = rr.boss
			entry.zoneName = entZone
			entry.routeSummary = string.format("%d人团本 · %s (%s)", rr.size or 40, rr.raid or "", rr.boss or "首领")
			entry.routeNote = string.format("团队副本掉落 · 入口位于 %s · 编号 #%d", entZone, iid)
			entry.actionLabel = "查看入口坐标 (" .. entZone .. ")"
			entry.location = (ent and ent.mapID and ent.mapID > 0) and {
				mapID = ent.mapID, zoneName = entZone, x = ent.x, y = ent.y,
				title = "团本入口：" .. (rr.raid or ""),
				subtitle = string.format("%s · %s 掉落【%s】", entZone, rr.boss or "首领", m.itemName),
				kind = "dungeon", itemID = iid,
			} or nil
		elseif (m.kind == "rep" or m.kind == "pvp" or m.kind == "craft") and m.sp then
			local sp = m.sp
			local isPvp = (sp.kind == "pvp")
			local isCraft = (sp.kind == "craft")
			entry.sourceTag = isPvp and "PvP军衔" or (isCraft and "专业制造" or "声望军需")
			entry.specialLabel = sp.label or (isPvp and "PvP军衔" or (isCraft and "专业拾绑制造" or "声望奖励"))
			entry.routeSummary = isPvp
				and string.format("%s荣誉军衔装备 · %s", m.otherFaction and "敌对阵营" or "本阵营", entry.specialLabel)
				or (isCraft and "专业专属制造装备（拾取绑定，需对应专业自制）"
					or string.format("阵营声望军需官兑换 · %s", entry.specialLabel))
			entry.routeNote = isPvp
				and string.format("战场/荣誉军衔兑换（拾取绑定）· 编号 #%d", iid)
				or (isCraft and string.format("专业打造专属拾绑装备 · 需 %d 级 · 编号 #%d", reqLv, iid)
					or string.format("提升【%s】声望至%s后于军需官处购买 · 编号 #%d", sp.faction or "对应阵营", sp.standing or "要求等级", iid))
			entry.actionLabel = isPvp and "查看军衔来源" or (isCraft and "查看专业制造说明" or "查看声望来源")
		elseif m.kind == "ah" then
			local priceCopper, priceSrc = priceFn(iid)
			local isOut = (not (priceCopper and priceCopper > 0)) and ((priceSrc == "unlisted") or (outOfStockFn(iid) == true))
			local overBudget = (priceCopper and money > 0 and priceCopper > maxBudget) and true or false
			local grade = "?"
			if priceCopper and priceCopper > 0 and ev and (ev.gainPct or 0) > 0 then
				local vs = ev.gainPct / log10(priceCopper / 10000 + 2)
				grade = (vs >= 36 and "S") or (vs >= 20 and "A") or "B"
			end
			local priceStr = (priceCopper and priceCopper > 0) and C.FormatMoneyPlain(priceCopper)
				or (isOut and "当前无货" or "待扫价")
			entry.sourceTag = "AH 装绑"
			entry.price = priceCopper
			entry.priceSource = priceSrc
			entry.outOfStock = isOut
			entry.grade = grade
			entry.overBudget = overBudget
			entry.questConflict = coveredSlots[slotID]
			entry.routeSummary = isOut
				and "拍卖行装绑 · 当前拍卖行无货（已扫价）"
				or string.format("拍卖行装绑 · 当前低价 %s%s", priceStr, overBudget and "（超预算）" or "")
			entry.routeNote = string.format("可交易装备（装绑/专业制造）· 需 %d 级 · 编号 #%d", reqLv, iid)
			entry.actionLabel = (ns.PriceEngine and ns.PriceEngine.IsAHOpen()) and "在拍卖行中搜索" or "复制名称 (进AH搜)"
		else
			entry.sourceTag = "其他来源"
			entry.routeSummary = string.format("装备类型：%s %s · 装等 %d（需 %d 级）", sName, subLabel, it.ilvl or 0, reqLv)
			entry.routeNote = string.format("世界掉落 / 专业拾绑 / 特殊商人或隐藏来源 · 物品编号 #%d", iid)
			entry.actionLabel = "打印物品详情"
		end

		candidates[i] = entry
	end

	return {
		query = trimmed,
		totalMatched = #matches,
		totalDB = totalDB,
		candidates = candidates,
	}
end

---------------------------------------------------------------------------
-- Full 16-Slot Forever 1.60.1 BiS Checklist & Live Ownership Tracker
---------------------------------------------------------------------------

local BIS_SLOT_ORDER = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }
local MAX_BIS_PICKS_PER_SLOT = 4

local function slotLabel(slotID)
	local map = ns.GearInspector and ns.GearInspector.SLOT_NAME_BY_ID
	return (map and map[slotID]) or "装备"
end

function SlotCatalog.GetBisSelectionKey(specKey, level)
	return tostring(specKey or "arms") .. ":" .. tostring(level or 60)
end

function SlotCatalog.SetBisSlotPick(specKey, level, slotID, itemID)
	local charDB = nil
	if ns.GetDB then _, charDB = ns.GetDB() end
	if not charDB then return end
	charDB.bisSelections = charDB.bisSelections or {}
	local k = SlotCatalog.GetBisSelectionKey(specKey, level)
	charDB.bisSelections[k] = charDB.bisSelections[k] or {}
	charDB.bisSelections[k][slotID] = itemID
end

function SlotCatalog.ResetBisSelections(specKey, level)
	local charDB = nil
	if ns.GetDB then _, charDB = ns.GetDB() end
	if not charDB or not charDB.bisSelections then return end
	local k = SlotCatalog.GetBisSelectionKey(specKey, level)
	charDB.bisSelections[k] = nil
end

function SlotCatalog.SetPvpBisSlotPick(specKey, level, slotID, itemID)
	local charDB = nil
	if ns.GetDB then _, charDB = ns.GetDB() end
	if not charDB then return end
	charDB.pvpBisSelections = charDB.pvpBisSelections or {}
	local k = SlotCatalog.GetBisSelectionKey(specKey, level)
	charDB.pvpBisSelections[k] = charDB.pvpBisSelections[k] or {}
	charDB.pvpBisSelections[k][slotID] = itemID
end

function SlotCatalog.ResetPvpBisSelections(specKey, level)
	local charDB = nil
	if ns.GetDB then _, charDB = ns.GetDB() end
	if not charDB or not charDB.pvpBisSelections then return end
	local k = SlotCatalog.GetBisSelectionKey(specKey, level)
	charDB.pvpBisSelections[k] = nil
end

local PVP_BRACKET_LABELS = {
	[19] = "19级小号战场",
	[29] = "29级小号战场",
	[39] = "39级小号战场",
	[49] = "49级小号战场",
	[60] = "60级满级PVP",
}

local function buildQuestByItemIndex()
	local idx = {}
	local quests = ns.QuestUpgrades or {}
	for qid, q in pairs(quests) do
		for _, rid in ipairs(q.rewards or {}) do
			local bucket = idx[rid]
			if not bucket then
				bucket = {}
				idx[rid] = bucket
			end
			bucket[#bucket + 1] = qid
		end
	end
	return idx
end

local cachedQuestByItem = nil

local function resolveDisplayName(iid, it)
	local C = ns.Compat
	if C and C.GetItemName then
		local live = C.GetItemName(iid)
		if live and live ~= "" and not live:match("^物品 #") then
			return live
		end
	end
	return (it and it.name) or ("装备 #" .. tostring(iid))
end

local function resolveItemBrief(iid, slotID, snap, opts, fallbackSrcMap)
	local C = ns.Compat
	local items = ns.Items or {}
	local quests = ns.QuestUpgrades or {}
	local dungDrops = ns.DungeonDrops or {}
	local dungEnts = ns.DungeonEntrances or {}
	local raidDrops = ns.RaidDrops or {}
	local raidEnts = ns.RaidEntrances or {}
	local specialSources = ns.SpecialSources or {}
	local milestones = ns.Milestones or {}

	if not cachedQuestByItem then
		cachedQuestByItem = buildQuestByItemIndex()
	end

	local it = items[iid]
	local name = resolveDisplayName(iid, it)
	local ilvl = (it and it.ilvl) or 0
	local reqLv = (it and it.req) or 1
	local quality = (it and it.q) or 3
	local equipped = (snap and snap.equippedIDs and snap.equippedIDs[iid] == true) or false
	local bagCnt = 0
	if not equipped and C and C.GetItemCounts then
		local tot = C.GetItemCounts(iid, true)
		bagCnt = tot or 0
	end
	local status = equipped and "equipped" or (bagCnt > 0 and "bag" or "missing")
	local statsBrief = (it and it.s and ns.AHUpgradeScanner and ns.AHUpgradeScanner.FormatStatsBrief)
		and ns.AHUpgradeScanner.FormatStatsBrief(it.s) or ""

	local faction = (snap and snap.faction) or "Alliance"
	local playerSide = (faction == "Horde") and 2 or 1
	local priceFn = (opts and opts.getPriceFn) or (ns.PriceEngine and ns.PriceEngine.GetUnitPrice) or function() return nil end
	local outOfStockFn = (opts and opts.isOutOfStockFn) or (ns.PriceEngine and ns.PriceEngine.IsOutOfStock) or function() return false end
	local isCompletedFn = (opts and opts.isCompletedFn) or (C and C.IsQuestCompleted) or function() return false end
	local playerMapID = (opts and opts.playerMapID) or (C and C.GetPlayerMapPosition and C.GetPlayerMapPosition()) or nil
	local ahOpen = ns.PriceEngine and ns.PriceEngine.IsAHOpen and ns.PriceEngine.IsAHOpen()

	local rec = {
		itemID = iid,
		itemName = name,
		quality = quality,
		ilvl = ilvl,
		reqLv = reqLv,
		inv = (it and it.inv) or 0,
		slotID = slotID or 0,
		slotName = slotLabel(slotID or 0),
		status = status,
		equipped = equipped,
		bagCount = bagCnt,
		statsBrief = statsBrief,
		kind = "other",
		sourceTag = "其他来源",
		sourceLine = "",
		actionLabel = "查看来源",
		location = nil,
	}

	local qidMatch = nil
	for _, qid in ipairs(cachedQuestByItem[iid] or {}) do
		local q = quests[qid]
		if q then
			local qSide = q.side or 3
			if qSide == 3 or qSide == playerSide then
				qidMatch = qid
				break
			end
		end
	end

	local hintSrc = fallbackSrcMap and fallbackSrcMap[iid]
	if qidMatch and quests[qidMatch] then
		local q = quests[qidMatch]
		local ms = milestones[qidMatch]
		local nav = ns.QuestUpgradeEngine and ns.QuestUpgradeEngine.ResolveChainStart
			and ns.QuestUpgradeEngine.ResolveChainStart(qidMatch, faction, playerMapID, isCompletedFn)
		local zName = (nav and nav.mapID and nav.mapID > 0 and C.GetMapName(nav.mapID)) or "任务区"
		local isRaidQ = (q.raid == true)
		local isSolo = (not isRaidQ) and ((ms and ms.solo ~= nil) and ms.solo or (not q.dungeon))
		rec.kind = "quest"
		rec.questID = qidMatch
		rec.questName = q.name
		rec.zoneName = zName
		rec.nav = nav
		rec.sourceTag = isRaidQ and "团本任务" or (isSolo and "单人任务" or "副本任务")
		rec.sourceLine = string.format("%s · %s（%s）", rec.sourceTag, zName, q.name or "")
		rec.actionLabel = isRaidQ and ("查看团本坐标 (" .. zName .. ")") or ("打印接取坐标 (" .. zName .. ")")
		rec.location = (nav and nav.mapID and nav.mapID > 0) and {
			mapID = nav.mapID, zoneName = zName, x = nav.x, y = nav.y, npcName = nav.npcName or "",
			title = (nav.stepQuestID ~= qidMatch and ("前置：" .. nav.stepQuestName) or ("任务：" .. (q.name or ""))),
			subtitle = string.format("%s · %s（%s）", zName, nav.npcName ~= "" and nav.npcName or "起始点", name),
			kind = "quest", questID = nav.stepQuestID, itemID = iid,
		} or nil
	elseif dungDrops[iid] then
		local dr = dungDrops[iid]
		local ent = dungEnts[dr.key]
		local entZone = ent and ent.mapID and C.GetMapName(ent.mapID) or dr.dungeon
		rec.kind = "dungeon"
		rec.dungeonName = dr.dungeon
		rec.bossName = dr.boss
		rec.zoneName = entZone
		rec.sourceTag = "5人本"
		rec.sourceLine = string.format("5人本 · %s (%s)", dr.dungeon or "", dr.boss or "首领")
		rec.actionLabel = "查看入口坐标 (" .. entZone .. ")"
		rec.location = (ent and ent.mapID and ent.mapID > 0) and {
			mapID = ent.mapID, zoneName = entZone, x = ent.x, y = ent.y,
			title = "副本入口：" .. (dr.dungeon or ""),
			subtitle = string.format("%s · %s 掉落【%s】", entZone, dr.boss or "首领", name),
			kind = "dungeon", itemID = iid,
		} or nil
	elseif raidDrops[iid] then
		local rr = raidDrops[iid]
		local ent = raidEnts[rr.key]
		local entZone = ent and ent.mapID and C.GetMapName(ent.mapID) or rr.raid
		rec.kind = "raid"
		rec.raidName = rr.raid
		rec.bossName = rr.boss
		rec.zoneName = entZone
		rec.sourceTag = string.format("%d人团本", rr.size or 40)
		rec.sourceLine = string.format("%s · %s (%s)", rec.sourceTag, rr.raid or "", rr.boss or "首领")
		rec.actionLabel = "查看入口坐标 (" .. entZone .. ")"
		rec.location = (ent and ent.mapID and ent.mapID > 0) and {
			mapID = ent.mapID, zoneName = entZone, x = ent.x, y = ent.y,
			title = "团本入口：" .. (rr.raid or ""),
			subtitle = string.format("%s · %s 掉落【%s】", entZone, rr.boss or "首领", name),
			kind = "dungeon", itemID = iid,
		} or nil
	elseif specialSources[iid] then
		local sp = specialSources[iid]
		rec.kind = sp.kind or "rep"
		rec.sourceTag = (sp.kind == "pvp" and "PvP军衔") or (sp.kind == "craft" and "专业制造") or "声望军需"
		rec.sourceLine = string.format("%s · %s", rec.sourceTag, sp.label or "")
		rec.actionLabel = "查看获取说明"
	elseif it and it.boe then
		local priceCopper, priceSrc = priceFn(iid)
		local isOut = (not (priceCopper and priceCopper > 0)) and ((priceSrc == "unlisted") or (outOfStockFn(iid) == true))
		local pStr = (priceCopper and priceCopper > 0) and C.FormatMoneyPlain(priceCopper)
			or (isOut and "当前无货" or "待扫价")
		rec.kind = "ah"
		rec.price = priceCopper
		rec.outOfStock = isOut
		rec.sourceTag = "AH装绑"
		rec.sourceLine = string.format("AH装绑 · %s%s", pStr, (hintSrc and (" · " .. hintSrc) or ""))
		rec.actionLabel = ahOpen and "在拍卖行中搜索" or "复制名称 (进AH搜)"
	elseif hintSrc and hintSrc ~= "" then
		rec.kind = "vendor"
		rec.sourceTag = "特殊获取"
		rec.sourceLine = hintSrc
		rec.actionLabel = "打印获取说明"
	else
		rec.sourceLine = string.format("装等 %d · 需 %d 级 · 编号 #%d", ilvl, reqLv, iid)
		rec.actionLabel = "打印物品详情"
	end

	return rec
end

local function buildBisChecklistCore(dataMod, storageField, modeTag, report, targetLevel, opts)
	opts = opts or {}
	report = report or (ns.UpgradeAggregator and ns.UpgradeAggregator.GetReport())
	local snap = report and report.snapshot
	local defaultLevels = (modeTag == "pvp") and { 19, 29, 39, 49, 60 } or { 20, 30, 40, 50, 60 }
	if not (snap and dataMod and dataMod.GetSpecList) then
		return {
			mode = modeTag,
			level = targetLevel or 60,
			levels = defaultLevels,
			bracketLabel = (modeTag == "pvp") and (PVP_BRACKET_LABELS[targetLevel or 60] or "PVP BiS") or nil,
			slots = {},
			slotsByID = {},
			totalSlots = 0,
			ownedCount = 0,
			exactCount = 0,
			equippedCount = 0,
			bagCount = 0,
			missingCount = 0,
			pct = 0,
			allPrimaryIDs = {},
			selectedItemIDs = {},
		}
	end

	local items = ns.Items or {}
	local bisSources = dataMod.Sources or {}

	local classFile = snap.classFile or "WARRIOR"
	local specKey = (snap.spec and snap.spec.key) or "arms"
	local specName = (snap.spec and snap.spec.name) or specKey
	local faction = snap.faction or "Alliance"
	local playerSide = (faction == "Horde") and 2 or 1
	local wantLv = targetLevel or (dataMod.PickDefaultLevel and dataMod.PickDefaultLevel(snap.level)) or 60
	local specList, resolvedLv = dataMod.GetSpecList(classFile, specKey, wantLv)

	local charDB = nil
	if ns.GetDB then _, charDB = ns.GetDB() end
	local selKey = SlotCatalog.GetBisSelectionKey(specKey, resolvedLv)
	local selStore = charDB and charDB[storageField]
	local savedPicks = opts.selections or (selStore and selStore[selKey]) or {}

	local slotsOut = {}
	local slotsByID = {}
	local ownedCount, exactCount, equippedCount, bagCount = 0, 0, 0, 0
	local allPrimaryIDs = {}
	local selectedItemIDs = {}
	local hasCustomPicks = false
	local firstMissingSlotID = nil
	local usedPrimaryByPair = {}
	local mainHandSelectedInv = nil

	if type(specList) == "table" then
		for _, slotID in ipairs(BIS_SLOT_ORDER) do
			local sd = specList[slotID]
			if sd and type(sd.p) == "table" and #sd.p > 0 then
				-- Filter picks to player's faction first (fallback to all if none match), capped to MAX 4
				local filtered = {}
				local seen = {}
				for _, pRec in ipairs(sd.p) do
					local iid = pRec[1]
					local pSide = pRec[2] or 0
					if iid and not seen[iid] and (pSide == 0 or pSide == playerSide) then
						seen[iid] = true
						filtered[#filtered + 1] = pRec
						if #filtered >= MAX_BIS_PICKS_PER_SLOT then break end
					end
				end
				if #filtered == 0 then
					for _, pRec in ipairs(sd.p) do
						local iid = pRec[1]
						if iid and not seen[iid] then
							seen[iid] = true
							filtered[#filtered + 1] = pRec
							if #filtered >= MAX_BIS_PICKS_PER_SLOT then break end
						end
					end
				end

				-- Smart Ring2/Trinket2 dedup: never default Slot 12/14 to the exact same item as Slot 11/13
				local pairFirstID = (slotID == 12 and usedPrimaryByPair[11]) or (slotID == 14 and usedPrimaryByPair[13])
				if pairFirstID and #filtered >= 2 and filtered[1][1] == pairFirstID then
					for j = 2, #filtered do
						if filtered[j][1] ~= pairFirstID then
							local swap = filtered[j]
							table.remove(filtered, j)
							table.insert(filtered, 1, swap)
							break
						end
					end
				end

				if #filtered > 0 then
					local curEq = snap.slots and snap.slots[slotID]
					local curScore = (curEq and ns.StatScorer and ns.StatScorer.ScoreItem)
						and ns.StatScorer.ScoreItem(curEq, snap.spec, snap) or 0

					local picks = {}
					for rankIdx, pRec in ipairs(filtered) do
						local pk = resolveItemBrief(pRec[1], slotID, snap, opts, bisSources)
						pk.side = pRec[2] or 0
						pk.deltaPct = pRec[3] or 0
						pk.easy = (pRec[4] == 1)
						pk.rank = rankIdx
						if ns.StatScorer and ns.StatScorer.ScoreItem and items[pk.itemID] then
							local sc = ns.StatScorer.ScoreItem(items[pk.itemID], snap.spec, snap)
							pk.score = sc
							if curScore > 0 and sc > 0 then
								pk.gainPct = floor(((sc - curScore) / curScore) * 100 + 0.5)
							elseif not curEq and sc > 0 then
								pk.gainPct = 100
							end
						end
						picks[#picks + 1] = pk
					end

					local primary = picks[1]
					local alts = {}
					for i = 2, #picks do alts[#alts + 1] = picks[i] end

					-- Determine selected pick for Paperdoll & 3D Try-On (defaults to #1 BiS!)
					local savedID = savedPicks[slotID]
					local selectedPick = primary
					local selectedRank = 1
					if savedID then
						for idx, pk in ipairs(picks) do
							if pk.itemID == savedID then
								selectedPick = pk
								selectedRank = idx
								break
							end
						end
					end
					if selectedRank > 1 then hasCustomPicks = true end
					if slotID == 11 or slotID == 13 then
						usedPrimaryByPair[slotID] = selectedPick.itemID
					end
					if slotID == 16 then
						mainHandSelectedInv = selectedPick.inv
					end

					local slotStatus = selectedPick.status or "missing"
					local owned = (slotStatus == "equipped" or slotStatus == "bag")
					if primary.status == "equipped" or primary.status == "bag" then
						exactCount = exactCount + 1
					end
					if not owned then
						for _, pk in ipairs(picks) do
							if pk.status == "equipped" then
								slotStatus = "alt_equipped"
								owned = true
								break
							elseif pk.status == "bag" then
								slotStatus = "alt_bag"
								owned = true
							end
						end
					end
					if slotStatus == "equipped" or slotStatus == "alt_equipped" then
						equippedCount = equippedCount + 1
					elseif slotStatus == "bag" or slotStatus == "alt_bag" then
						bagCount = bagCount + 1
					end
					if owned then
						ownedCount = ownedCount + 1
					elseif not firstMissingSlotID then
						firstMissingSlotID = slotID
					end

					allPrimaryIDs[#allPrimaryIDs + 1] = primary.itemID
					if not (slotID == 17 and mainHandSelectedInv == 17) then
						selectedItemIDs[#selectedItemIDs + 1] = selectedPick.itemID
					end

					local entry = {
						slotID = slotID,
						slotName = slotLabel(slotID),
						primary = primary,
						selectedPick = selectedPick,
						selectedRank = selectedRank,
						alts = alts,
						picks = picks,
						enchant = sd.e or "",
						status = slotStatus,
						selectedStatus = selectedPick.status or "missing",
						owned = owned,
						equippedItem = curEq,
					}
					slotsOut[#slotsOut + 1] = entry
					slotsByID[slotID] = entry
				end
			end
		end
	end

	local totalSlots = #slotsOut
	return {
		mode = modeTag,
		level = resolvedLv,
		levels = dataMod.Levels or defaultLevels,
		bracketLabel = (modeTag == "pvp") and (PVP_BRACKET_LABELS[resolvedLv] or (tostring(resolvedLv) .. "级PVP")) or nil,
		classFile = classFile,
		specKey = specKey,
		specName = specName,
		slots = slotsOut,
		slotsByID = slotsByID,
		totalSlots = totalSlots,
		ownedCount = ownedCount,
		exactCount = exactCount,
		equippedCount = equippedCount,
		bagCount = bagCount,
		missingCount = max(0, totalSlots - ownedCount),
		pct = (totalSlots > 0) and floor((ownedCount / totalSlots) * 100 + 0.5) or 0,
		allPrimaryIDs = allPrimaryIDs,
		selectedItemIDs = selectedItemIDs,
		hasCustomPicks = hasCustomPicks,
		firstMissingSlotID = firstMissingSlotID,
	}
end

function SlotCatalog.GetBisChecklist(report, targetLevel, opts)
	return buildBisChecklistCore(ns.BisTags, "bisSelections", "pve", report, targetLevel, opts)
end

function SlotCatalog.GetPvpBisChecklist(report, targetLevel, opts)
	return buildBisChecklistCore(ns.PvpBis, "pvpBisSelections", "pvp", report, targetLevel, opts)
end

---------------------------------------------------------------------------
-- PVE & PVP Gear Sets Catalog (Hyjal T1 / Classic Raids / T0-T0.5 / R7-R13 / BG)
---------------------------------------------------------------------------

local function classMaxArmor(classFile)
	local prof = ns.Weights and ns.Weights.GetProficiency and ns.Weights.GetProficiency(classFile)
	if prof and prof.armorHigh then return prof.armorHigh end
	if classFile == "WARRIOR" or classFile == "PALADIN" then return 4 end
	if classFile == "HUNTER" or classFile == "SHAMAN" then return 3 end
	if classFile == "ROGUE" or classFile == "DRUID" then return 2 end
	return 1
end

function SlotCatalog.GetGearSets(report, mode, opts)
	opts = opts or {}
	mode = (mode == "pvp") and "pvp" or "pve"
	report = report or (ns.UpgradeAggregator and ns.UpgradeAggregator.GetReport())
	local snap = report and report.snapshot
	local gs = ns.GearSets
	local rawList = gs and ((mode == "pvp") and gs.PvpSets or gs.PveSets) or {}

	local classFile = (snap and snap.classFile) or "WARRIOR"
	local maxArm = classMaxArmor(classFile)
	local faction = (snap and snap.faction) or "Alliance"
	local playerSide = (faction == "Horde") and 2 or 1
	local catFilter = opts.catFilter or "all"
	local onlyMyClass = (opts.onlyMyClass ~= false)
	local onlyMyFaction = (opts.onlyMyFaction ~= false)

	local counts = { all = 0 }
	local out = {}

	for _, raw in ipairs(rawList) do
		local sideOk = (not onlyMyFaction) or (not raw.side) or (raw.side == 0) or (raw.side == playerSide)
		local clsOk = (not onlyMyClass)
			or (raw.cls == classFile)
			or (raw.cls == "ALL" and ((raw.arm or 0) == 0 or raw.arm <= maxArm))

		if sideOk and clsOk then
			local cat = raw.cat or "other"
			counts.all = (counts.all or 0) + 1
			counts[cat] = (counts[cat] or 0) + 1

			if catFilter == "all" or cat == catFilter then
				local pieces = {}
				local piecesBySlotID = {}
				local pieceItemIDs = {}
				local equippedCount, bagCount, ownedCount = 0, 0, 0

				for _, pTuple in ipairs(raw.p or {}) do
					local iid = pTuple[1]
					local slotID = pTuple[2] or 1
					local pReq = pTuple[3] or raw.minLv or 60
					local pc = resolveItemBrief(iid, slotID, snap, opts, nil)
					if pc.reqLv <= 1 and pReq > 1 then pc.reqLv = pReq end
					if pc.sourceLine == "" or pc.kind == "other" then
						pc.sourceLine = raw.src or raw.tier or ""
					end
					if pc.status == "equipped" then
						equippedCount = equippedCount + 1
						ownedCount = ownedCount + 1
					elseif pc.status == "bag" then
						bagCount = bagCount + 1
						ownedCount = ownedCount + 1
					end
					pieces[#pieces + 1] = pc
					pieceItemIDs[#pieceItemIDs + 1] = iid
					if not piecesBySlotID[slotID] then
						piecesBySlotID[slotID] = pc
					elseif slotID == 11 and not piecesBySlotID[12] then
						piecesBySlotID[12] = pc
					elseif slotID == 13 and not piecesBySlotID[14] then
						piecesBySlotID[14] = pc
					elseif slotID == 16 and not piecesBySlotID[17] then
						piecesBySlotID[17] = pc
					end
				end

				local bonuses = {}
				local activeBonusCount = 0
				for _, bTuple in ipairs(raw.b or {}) do
					local need = bTuple[1] or 2
					local isAct = equippedCount >= need
					if isAct then activeBonusCount = activeBonusCount + 1 end
					bonuses[#bonuses + 1] = {
						count = need,
						text = bTuple[2] or "",
						active = isAct,
					}
				end

				out[#out + 1] = {
					id = raw.id,
					name = raw.name or ("套装 #" .. tostring(raw.id)),
					cat = cat,
					tierLabel = raw.tier or "",
					classFile = raw.cls or "ALL",
					armor = raw.arm or 0,
					specHint = raw.spec or "",
					side = raw.side or 0,
					minLv = raw.minLv or 60,
					source = raw.src or "",
					pieces = pieces,
					piecesBySlotID = piecesBySlotID,
					pieceItemIDs = pieceItemIDs,
					totalPieces = #pieces,
					equippedCount = equippedCount,
					bagCount = bagCount,
					ownedCount = ownedCount,
					bonuses = bonuses,
					activeBonusCount = activeBonusCount,
				}
			end
		end
	end

	return {
		mode = mode,
		catFilter = catFilter,
		onlyMyClass = onlyMyClass,
		onlyMyFaction = onlyMyFaction,
		counts = counts,
		sets = out,
	}
end

---------------------------------------------------------------------------
-- PVP R1-R14 Rank Progression & 4 Battlegrounds Reputation Rewards
---------------------------------------------------------------------------

local STANDING_ORDER = {
	{ key = "friendly", label = "友善" },
	{ key = "honored",  label = "尊敬" },
	{ key = "revered",  label = "崇敬" },
	{ key = "exalted",  label = "崇拜" },
}

local function itemWearableForClass(iid, snap)
	local it = ns.Items and ns.Items[iid]
	if not (it and snap) then return true end
	if ns.StatScorer and ns.StatScorer.CanEquipItem then
		return ns.StatScorer.CanEquipItem(it, snap.classFile, snap.classBit, 60, snap.spec)
	end
	if it.clsM and it.clsM > 0 and snap.classBit then
		return bitAnd(it.clsM, snap.classBit) ~= 0
	end
	return true
end

function SlotCatalog.GetPvpRankAndBG(report, opts)
	opts = opts or {}
	report = report or (ns.UpgradeAggregator and ns.UpgradeAggregator.GetReport())
	local snap = report and report.snapshot
	local gs = ns.GearSets or {}
	local faction = (snap and snap.faction) or "Alliance"
	local sideKey = (faction == "Horde") and "H" or "A"
	local onlyMyClass = (opts.onlyMyClass ~= false)

	local ranksOut = {}
	for _, r in ipairs(gs.PvpRanks or {}) do
		local rawIds = (sideKey == "H") and (r.h or {}) or (r.a or {})
		local itemsOut = {}
		for _, iid in ipairs(rawIds) do
			if (not onlyMyClass) or itemWearableForClass(iid, snap) then
				local rec = resolveItemBrief(iid, 0, snap, opts, nil)
				rec.sourceLine = string.format("R%d %s · 荣誉军官", r.rank or 1, (sideKey == "H") and (r.hTitle or "") or (r.aTitle or ""))
				itemsOut[#itemsOut + 1] = rec
			end
		end
		ranksOut[#ranksOut + 1] = {
			rank = r.rank,
			title = (sideKey == "H") and (r.hTitle or "") or (r.aTitle or ""),
			pts = r.pts or 0,
			cum = r.cum or 0,
			week = r.week or 0,
			note = r.note or "",
			marks = r.marks or {},
			items = itemsOut,
		}
	end

	local bgsOut = {}
	local bgsByKey = {}
	for _, bg in ipairs(gs.Battlegrounds or {}) do
		local standings = {}
		local totalItems = 0
		local repName = (sideKey == "H") and (bg.repH or "") or (bg.repA or "")
		for _, stDef in ipairs(STANDING_ORDER) do
			local stTbl = bg.rep and bg.rep[stDef.key]
			local rawIds = (stTbl and stTbl[sideKey]) or {}
			local stItems = {}
			for _, iid in ipairs(rawIds) do
				if (not onlyMyClass) or itemWearableForClass(iid, snap) then
					local rec = resolveItemBrief(iid, 0, snap, opts, nil)
					rec.sourceLine = string.format("%s · %s（%s）", bg.name or "", repName, stDef.label)
					stItems[#stItems + 1] = rec
					totalItems = totalItems + 1
				end
			end
			standings[#standings + 1] = {
				key = stDef.key,
				label = stDef.label,
				items = stItems,
			}
		end
		local bgObj = {
			key = bg.key,
			name = bg.name,
			minLv = bg.minLv or 10,
			size = bg.size or 15,
			repName = repName,
			standings = standings,
			totalItems = totalItems,
		}
		bgsOut[#bgsOut + 1] = bgObj
		bgsByKey[bg.key] = bgObj
	end

	return {
		faction = faction,
		sideKey = sideKey,
		onlyMyClass = onlyMyClass,
		ranks = ranksOut,
		battlegrounds = bgsOut,
		bgsByKey = bgsByKey,
	}
end
