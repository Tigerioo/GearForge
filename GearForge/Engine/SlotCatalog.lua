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

local function evaluateForSlot(slotID, itemID, item, snapshot)
	return ns.StatScorer.EvaluateForSlot(slotID, itemID, item, snapshot, true)
end

-- Shared indexes for the paperdoll, search and checklist. Quests with several
-- rewards of the same type only need one completion check per slot.
local rewardIndex
local function getRewards()
	if rewardIndex then return rewardIndex end
	local byItem, byInv = {}, {}
	for qid, q in pairs(ns.QuestUpgrades) do
		for _, iid in ipairs(q.rewards or {}) do
			local ids = byItem[iid] or {}
			ids[#ids + 1] = qid
			byItem[iid] = ids
			local it = ns.Items[iid]
			if it and it.inv then
				local bucket = byInv[it.inv] or {}
				bucket[qid] = q
				byInv[it.inv] = bucket
			end
		end
	end
	for _, ids in pairs(byItem) do table.sort(ids) end
	rewardIndex = { byItem = byItem, byInv = byInv }
	return rewardIndex
end

local function pickQuestForItem(qids, faction, classBit, isCompletedFn)
	if not qids then return nil end
	local done, restricted
	for _, qid in ipairs(qids) do
		local q = ns.QuestUpgrades[qid]
		if ns.QuestUpgradeEngine.IsEligible(q, faction, classBit) then
			if not isCompletedFn(qid) then return qid, false, false, false end
			done = done or qid
		elseif matchesSide(q.side, faction) then
			restricted = restricted or qid
		end
	end
	if done then return done, true, false, false end
	if restricted then return restricted, false, false, true end
	return qids[1], false, true, false
end

local function questAction(nav, qid, iid, itemName, zone, unavailable)
	if unavailable or not nav.hasLocation or nav.remainingSteps == 0 then return "查看任务说明" end
	local label = nav.isEntrance and ("前往" .. nav.locationLabel) or ("带我去接任务 (" .. zone .. ")")
	return label, {
		mapID = nav.mapID, x = nav.x, y = nav.y,
		title = nav.isEntrance and label or ((nav.stepQuestID ~= qid and "前置：" or "接任务：") .. nav.stepQuestName),
		subtitle = string.format("%s · %s（%s）", zone, nav.locationLabel, itemName),
		kind = "quest", questID = nav.stepQuestID, itemID = iid,
	}
end

local function soloQuest(q, milestone)
	if q.raid then return false end
	if milestone and milestone.solo ~= nil then return milestone.solo end
	return not q.dungeon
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

	local primaryArmorSub = snap.maxArmor or ns.StatScorer.GetMaxArmor(snap.classFile, level)

	-- Helper: allow real upgrades (+5%+), AND when browsing a slot (onlyUpgrades == false) also include
	-- same-level-bracket primary-armor/weapon peers so players can inspect ALL options in their dungeon/quest bracket!
	local function passesSlotFilter(it, ev)
		if not ev then return false end
		if ev.requiresMainHand then return not onlyUpgrades end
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
	local priceFn = opts.getPriceFn or ns.PriceEngine.GetAHPrice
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
		local byInv = getRewards().byInv
		for _, inv in ipairs(SlotCatalog.SLOT_TO_INVS[slotID] or {}) do
			for qid, q in pairs(byInv[inv] or {}) do
				local isRaidQ = (q.raid == true)
				local allowByFilter = (sourceFilter == "raid" and isRaidQ)
					or (sourceFilter == "quest" and (not isRaidQ or includeEndgame))
					or (sourceFilter == "all" and (not isRaidQ or (includeEndgame and level >= 55)))
				local reqLv = q.req or 0
				local qLv = q.lvl or reqLv
				if allowByFilter and reqLv <= maxReqLv and qLv <= maxReqLv + 10 and qLv >= max(1, level - 14)
					and ns.QuestUpgradeEngine.IsEligible(q, faction, classBit) and not isCompletedFn(qid)
				then
					for _, iid in ipairs(q.rewards or {}) do
						local it = items[iid]
						if it and it.inv == inv then
							local ev = evaluateForSlot(slotID, iid, it, snap)
							if passesSlotFilter(it, ev) then
								local ms = milestones[iid]
								local nav = ns.QuestUpgradeEngine.ResolveChainStart(qid, faction, playerMapID, isCompletedFn)
								local zName = nav.zoneName
								local isSolo = soloQuest(q, ms)
								local upcoming = reqLv > level
								local action, target = questAction(nav, qid, iid, it.name, zName)
								local srcTag = isRaidQ and "团本任务" or (isSolo and "单人任务" or "副本任务")

								registerCandidate({
									kind = "quest",
									raid = isRaidQ,
									sourceTag = srcTag,
									itemID = iid,
									itemName = it.name,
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
									requiresMainHand = ev.requiresMainHand,
									statsBrief = ns.AHUpgradeScanner.FormatStatsBrief(it.s),
									questID = qid,
									questName = q.name,
									questLvl = qLv,
									solo = isSolo,
									milestone = ms,
									zoneName = zName,
									nav = nav,
									routeSummary = isRaidQ
										and string.format("团本兑换【%s】· %s (%s)", q.name, zName, nav.locationLabel)
										or string.format("任务【%s】· 起点 %s (%s)", q.name, zName, nav.npcName ~= "" and nav.npcName or "任务点"),
									routeNote = ms and ms.note or (isRaidQ
										and string.format("需要 %d 级 · 团本兑换任务（%s）", reqLv, zName)
										or string.format("需要 %d 级 · %s · 免费获取", reqLv, isSolo and "单人可完成" or "建议 5 人小队")),
									actionLabel = action,
									navTarget = target,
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
								requiresMainHand = ev.requiresMainHand,
								statsBrief = ns.AHUpgradeScanner.FormatStatsBrief(it.s),
								dungeonName = dr.dungeon,
								bossName = dr.boss,
								dungeonMinLv = dr.minLv,
								dungeonMaxLv = dr.maxLv,
								zoneName = entZone,
								routeSummary = string.format("%s（%d-%d级）· %s", dr.dungeon, dr.minLv, dr.maxLv, dr.boss),
								routeNote = string.format("5人地下城掉落 · 入口位于 %s", entZone),
								actionLabel = "带我去副本入口 (" .. entZone .. ")",
								navTarget = (ent and ent.mapID and ent.mapID > 0) and {
									mapID = ent.mapID, x = ent.x, y = ent.y,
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
						local priceCopper, priceSrc, isOut, estimate = ns.AHUpgradeScanner.GetQuote(iid, priceFn, outOfStockFn, snap.moneyKnown)
						local overBudget = (priceCopper and priceCopper > maxBudget) and true or false
						local grade = "?"
						if priceCopper and priceCopper > 0 then
							local vs = ev.gainPct / log10(priceCopper / 10000 + 2)
							grade = (vs >= 36 and "S") or (vs >= 20 and "A") or "B"
						end
						local qConf = coveredSlots[slotID]
						local upcoming = (it.req or 0) > level
						local priceStr = ns.AHUpgradeScanner.FormatQuote(priceCopper, priceSrc, isOut, estimate)
						registerCandidate({
							kind = "ah",
							sourceTag = "AH 装绑",
							itemID = iid,
							itemName = it.name,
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
							requiresMainHand = ev.requiresMainHand,
							statsBrief = ns.AHUpgradeScanner.FormatStatsBrief(it.s),
							price = priceCopper,
							priceSource = priceSrc,
							estimatePrice = estimate,
							outOfStock = isOut,
							grade = grade,
							overBudget = overBudget,
							questConflict = qConf,
							routeSummary = isOut
								and "拍卖行装绑 · 当前拍卖行无货（已扫价）"
								or string.format("拍卖行装绑 · %s%s", priceStr, overBudget and "（超预算）" or ""),
							routeNote = qConf
								and string.format("提示：该部位可免费拿任务装【%s】，请酌情购买", qConf.itemName)
								or (priceCopper and ("性价比评级 " .. grade .. " · 打开拍卖行可一键跳转搜索")
									or (isOut and "最近扫价时拍卖行 0 挂单，打开拍卖行可随时点击重查" or "打开拍卖行后点击即可直接搜索查价")),
							actionLabel = (ns.PriceEngine and ns.PriceEngine.IsAHOpen()) and (isOut and "在拍卖行重查" or "在拍卖行中搜索") or "带我去最近拍卖师",
						})
					end
				end
			end
		end
	end

	-- 4. Lv.60 Endgame Raid Boss Drops (MC / ONY / BWL / ZG / AQ20 / AQ40 / Naxx)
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
							requiresMainHand = ev.requiresMainHand,
							statsBrief = ns.AHUpgradeScanner.FormatStatsBrief(it.s),
							raidName = rr.raid,
							bossName = rr.boss,
							zoneName = entZone,
							routeSummary = string.format("%d人团本 · %s (%s)", rr.size or 40, rr.raid or "", rr.boss or "首领"),
							routeNote = string.format("团队副本掉落 · 入口位于 %s", entZone),
							actionLabel = "带我去团本入口 (" .. entZone .. ")",
							navTarget = (ent and ent.mapID and ent.mapID > 0) and {
								mapID = ent.mapID, x = ent.x, y = ent.y,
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

	-- 5. Faction Reputation & Own-Faction PvP Rank Gear (strictly filtered to player's faction!)
	if (sourceFilter == "raid" or (sourceFilter == "all" and includeEndgame and level >= 55)) then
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
							raid = not isCraft,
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
							requiresMainHand = ev.requiresMainHand,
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
	local curScore = eq and ns.StatScorer.ScoreItem(eq, snap.spec, ns.StatScorer.BuildSlotContext(snap, eq)) or 0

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

	local enchBySlot = {}
	for _, e in ipairs((report.enchants and report.enchants.items) or {}) do
		enchBySlot[e.slotID] = e
	end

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
		local ench = enchBySlot[sid]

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
			isEmpty = (eq == nil and not (sid == 17 and snap.slots[16] and snap.slots[16].inv == 17)),
			bestGainPct = bestGain,
			bestKind = bestKind,
			bestItemName = top and top.itemName or nil,
			bestIsMilestone = (top and top.milestone ~= nil) and true or false,
			candidateCount = cat.totalFound or 0,
			enchantInfo = ench,
			enchantStatus = ench and ench.status or nil,
			isForeverEnchant = (sid == 2 or sid == 17),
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

-- Search uses the complete stat set, independent of the three-stat UI preview.
local STAT_WORDS = {
	str = "力量 力", agi = "敏捷 敏", sta = "耐力 耐", int = "智力 智", spi = "精神 精",
	ap = "攻击强度 攻强", rap = "远程攻击强度 远程攻强", feralAp = "野性攻击强度 野性攻强",
	hit = "命中 命", spellHit = "法术命中 法命", crit = "暴击 爆击 暴", spellCrit = "法术暴击 法术爆击 法爆",
	sp = "法术强度 法术伤害 法伤", heal = "治疗效果 治疗", mpr = "每5秒回蓝 法力恢复 5回",
	hpr = "生命恢复 回血", armor = "护甲", defense = "防御 防", dodge = "躲闪 闪避", parry = "招架",
	block = "格挡", blockValue = "格挡值", hp = "生命值", mana = "法力值",
	dps = "每秒伤害 秒伤", spd = "攻击速度 攻速 秒伤", dmin = "最小伤害", dmax = "最大伤害",
	spFire = "火焰伤害 火伤", spFrost = "冰霜伤害 冰伤", spNature = "自然伤害", spShadow = "暗影伤害 暗伤",
	spHoly = "神圣伤害", spArcane = "奥术伤害",
}
local searchText = {}
local function indexedText(iid, it, qids, dr, rr, sp)
	if searchText[iid] then return searchText[iid] end
	local fields = {
		(it.name or ""), ns.GearInspector.SLOT_NAME_BY_ID[INV_TO_PRIMARY_SLOT[it.inv]] or "",
		(it.cls == 4 and ARMOR_SUB_NAMES[it.sub]) or (it.cls == 2 and WEAPON_SUB_NAMES[it.sub]) or "",
	}
	local function addMap(id)
		if id and id > 0 then fields[#fields + 1] = ns.Zones.GetName(id) or ns.Compat.GetMapName(id) or "" end
	end
	if qids then
		for _, qid in ipairs(qids) do
			local q = ns.QuestUpgrades[qid]
			fields[#fields + 1] = q.name .. (q.raid and " 团本任务" or (q.dungeon and " 副本任务" or " 单人任务"))
			addMap(q.mapID)
		end
	elseif dr or rr then
		local src = dr or rr
		local ent = (dr and ns.DungeonEntrances or ns.RaidEntrances)[src.key]
		fields[#fields + 1] = (src.dungeon or src.raid or "") .. " " .. (src.boss or "") .. (dr and " 5人本 副本" or " 团本")
		if ent then addMap(ent.mapID) end
	elseif sp then
		fields[#fields + 1] = (sp.label or "") .. " " .. (sp.faction or "")
			.. (sp.kind == "pvp" and " pvp 军衔 荣誉" or (sp.kind == "craft" and " 专业 制造" or " 声望 军需官"))
	elseif not it.boe then
		fields[#fields + 1] = "世界 制造 其他"
	end
	if it.boe then fields[#fields + 1] = "ah 装绑 拍卖行" end
	for stat, value in pairs(it.s or {}) do
		if type(value) == "number" and value > 0 then
			local words = STAT_WORDS[stat] or stat
			fields[#fields + 1] = words .. "+" .. value .. " " .. stat
		end
	end
	searchText[iid] = table.concat(fields, " "):lower()
	return searchText[iid]
end

local function matchText(iid, it, qids, dr, rr, sp, tokens, query)
	local name = (it.name or ""):lower()
	-- Newly-added English records may have a localized cached name. Do not
	-- request data for every uncached item on every keystroke.
	if name:match("^[%w%s%p]+$") and C_Item and C_Item.GetItemNameByID then
		local ok, localized = pcall(C_Item.GetItemNameByID, iid)
		if ok and type(localized) == "string" and not ns.Compat.IsSecret(localized) then
			name = name .. " " .. localized:lower()
		end
	end
	if name == query then return 2000 end
	local allName = true
	for _, token in ipairs(tokens) do
		if not name:find(token, 1, true) then
			allName = false
			if not indexedText(iid, it, qids, dr, rr, sp):find(token, 1, true) then return 0 end
		end
	end
	if allName then return name:sub(1, #tokens[1]) == tokens[1] and 1200 or 800 end
	return name:find(tokens[1], 1, true) and 550 or 300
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
	local qByItem = getRewards().byItem

	local trimmed = (rawQuery or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local totalDB = (ns.ItemsMeta and ns.ItemsMeta.total) or 0
	if trimmed == "" then
		return { query = "", totalMatched = 0, totalDB = totalDB, candidates = {} }
	end

	local sourceFilter = opts.sourceFilter or "all" -- "all" | "quest" | "ah" | "dungeon" | "raid"
	local onlyUsable = (opts.onlyUsable == true)
	local onlyUpgrades = (opts.onlyUpgrades == true)
	local limit = max(1, floor(opts.limit or 80))
	local offset = max(0, floor(opts.offset or 0))

	local level = snap.level or 1
	local faction = snap.faction or "Alliance"
	local classFile = snap.classFile or "WARRIOR"
	local classBit = snap.classBit or 1
	local isCompletedFn = opts.isCompletedFn or (C and C.IsQuestCompleted) or function() return false end
	local priceFn = opts.getPriceFn or ns.PriceEngine.GetAHPrice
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

	local query = trimmed:lower()
	local pool = exactID and { [exactID] = items[exactID] } or items
	for iid, it in pairs(pool) do
		local qids = qByItem[iid]
		local dr, rr, sp = dungDrops[iid], raidDrops[iid], specialSources[iid]
		local matchScore = exactID and 3000 or matchText(iid, it, qids, dr, rr, sp, tokens, query)
		if matchScore > 0 then
			local qid, qDone, qOtherFaction, restricted = pickQuestForItem(qids, faction, classBit, isCompletedFn)
			local isRaidQ = qid and quests[qid].raid == true
			local kind = (qid and "quest") or (dr and "dungeon") or (rr and "raid")
				or (sp and sp.kind) or (it.boe and "ah") or "other"
			if sourceFilter == "ah" and it.boe then kind = "ah" end
			local passSource = sourceFilter == "all" or sourceFilter == kind
				or (sourceFilter == "raid" and (kind == "rep" or kind == "pvp" or isRaidQ))
			if passSource then
				local cmpSlotID = ns.StatScorer.GetCompareSlot(it, snap)
				local canEquip = snap.spec and not restricted
					and ns.StatScorer.CanEquipItem(it, classFile, classBit, max(level, it.req or 1), snap.spec) or false
				local otherFaction = qOtherFaction or (sp and not matchesSide(sp.side, faction)) or false
				local alreadyEquipped = (snap.equippedIDs and snap.equippedIDs[iid]) or false
				local ev
				if canEquip and cmpSlotID and not alreadyEquipped and not otherFaction and not qDone then
					ev = evaluateForSlot(cmpSlotID, iid, it, snap)
				end
				if (not onlyUsable or (canEquip and not otherFaction))
					and (not onlyUpgrades or (ev and (ev.isEmptySlot or ev.gainPct > 0))) then
					matches[#matches + 1] = {
						iid = iid, it = it, kind = kind, isRaidQ = isRaidQ,
						qid = qid, qDone = qDone, restricted = restricted,
						dr = dr, rr = rr, sp = sp, cmpSlotID = cmpSlotID,
						canEquip = canEquip, otherFaction = otherFaction,
						alreadyEquipped = alreadyEquipped, ev = ev, matchScore = matchScore,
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
		if (ag > 0) ~= (bg > 0) then return ag > bg end
		if (a.it.ilvl or 0) ~= (b.it.ilvl or 0) then return (a.it.ilvl or 0) > (b.it.ilvl or 0) end
		if (a.it.q or 0) ~= (b.it.q or 0) then return (a.it.q or 0) > (b.it.q or 0) end
		return a.iid < b.iid
	end)

	-- Materialize top N entries with full route/nav/price metadata (fast: at most `limit` items!)
	local candidates = {}
	local nOut = max(0, min(limit, #matches - offset))
	for i = 1, nOut do
		local m = matches[offset + i]
		m.itemName = C.GetItemName(m.iid, m.it.name)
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
			requiresMainHand = ev and ev.requiresMainHand,
			statsBrief = statsBrief,
			bisTag = bisTag,
			milestone = ms,
		}

		if m.kind == "quest" and m.qid and quests[m.qid] then
			local q = quests[m.qid]
			local qFaction = m.otherFaction and (faction == "Alliance" and "Horde" or "Alliance") or faction
			local nav = ns.QuestUpgradeEngine.ResolveChainStart(m.qid, qFaction, playerMapID, isCompletedFn)
			local zName = nav.zoneName
			local isSolo = soloQuest(q, ms)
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
			if m.restricted then entry.sourceTag = "其他职业任务" end
			entry.routeSummary = m.isRaidQ
				and string.format("团本兑换【%s】· %s (%s)", q.name, zName, nav.locationLabel)
				or string.format("任务【%s】· 起点 %s (%s)", q.name, zName, nav.npcName ~= "" and nav.npcName or "任务点")
			entry.routeNote = ms and ms.note or string.format("需要 %d 级 · %s · 编号 #%d", entry.reqLv, entry.sourceTag, iid)
			entry.actionLabel, entry.navTarget = questAction(nav, m.qid, iid, m.itemName, zName,
				m.qDone or m.otherFaction or m.restricted)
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
			entry.actionLabel = "带我去副本入口 (" .. entZone .. ")"
			entry.navTarget = (ent and ent.mapID and ent.mapID > 0) and {
				mapID = ent.mapID, x = ent.x, y = ent.y,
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
			entry.actionLabel = "带我去团本入口 (" .. entZone .. ")"
			entry.navTarget = (ent and ent.mapID and ent.mapID > 0) and {
				mapID = ent.mapID, x = ent.x, y = ent.y,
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
			local priceCopper, priceSrc, isOut, estimate = ns.AHUpgradeScanner.GetQuote(iid, priceFn, outOfStockFn, snap.moneyKnown)
			local overBudget = (priceCopper and priceCopper > maxBudget) and true or false
			local grade = "?"
			if priceCopper and priceCopper > 0 and ev and (ev.gainPct or 0) > 0 then
				local vs = ev.gainPct / log10(priceCopper / 10000 + 2)
				grade = (vs >= 36 and "S") or (vs >= 20 and "A") or "B"
			end
			local priceStr = ns.AHUpgradeScanner.FormatQuote(priceCopper, priceSrc, isOut, estimate)
			entry.sourceTag = "AH 装绑"
			entry.price = priceCopper
			entry.priceSource = priceSrc
			entry.estimatePrice = estimate
			entry.outOfStock = isOut
			entry.grade = grade
			entry.overBudget = overBudget
			entry.questConflict = coveredSlots[slotID]
			entry.routeSummary = isOut
				and "拍卖行装绑 · 当前拍卖行无货（已扫价）"
				or string.format("拍卖行装绑 · %s%s", priceStr, overBudget and "（超预算）" or "")
			entry.routeNote = string.format("可交易装备（装绑/专业制造）· 需 %d 级 · 编号 #%d", reqLv, iid)
			entry.actionLabel = (ns.PriceEngine and ns.PriceEngine.IsAHOpen()) and "在拍卖行中搜索" or "带我去最近拍卖师"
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
		offset = offset, limit = limit, hasMore = offset + nOut < #matches,
		totalDB = totalDB,
		candidates = candidates,
	}
end

---------------------------------------------------------------------------
-- Full 16-Slot Forever 1.60.1 BiS Checklist & Live Ownership Tracker
---------------------------------------------------------------------------

local BIS_SLOT_ORDER = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }

local function slotLabel(slotID)
	local map = ns.GearInspector and ns.GearInspector.SLOT_NAME_BY_ID
	return (map and map[slotID]) or "装备"
end

function SlotCatalog.GetBisChecklist(report, targetLevel, opts)
	opts = opts or {}
	report = report or (ns.UpgradeAggregator and ns.UpgradeAggregator.GetReport())
	local snap = report and report.snapshot
	if not (snap and ns.BisTags and ns.BisTags.GetSpecList) then
		return {
			level = targetLevel or 60,
			levels = { 20, 30, 40, 50, 60 },
			slots = {},
			totalSlots = 0,
			ownedCount = 0,
			exactCount = 0,
			equippedCount = 0,
			bagCount = 0,
			missingCount = 0,
			pct = 0,
			allPrimaryIDs = {},
		}
	end

	local C = ns.Compat
	local items = ns.Items or {}
	local quests = ns.QuestUpgrades or {}
	local dungDrops = ns.DungeonDrops or {}
	local dungEnts = ns.DungeonEntrances or {}
	local raidDrops = ns.RaidDrops or {}
	local raidEnts = ns.RaidEntrances or {}
	local specialSources = ns.SpecialSources or {}
	local bisSources = ns.BisTags.Sources or {}
	local milestones = ns.Milestones or {}

	local cachedQuestByItem = getRewards().byItem

	local classFile = snap.classFile or "WARRIOR"
	local specKey = (snap.spec and snap.spec.key) or "arms"
	local specName = (snap.spec and snap.spec.name) or specKey
	local faction = snap.faction or "Alliance"
	local playerSide = (faction == "Horde") and 2 or 1
	local wantLv = targetLevel or (ns.BisTags.PickDefaultLevel and ns.BisTags.PickDefaultLevel(snap.level)) or 60
	local specList, resolvedLv = ns.BisTags.GetSpecList(classFile, specKey, wantLv)

	local priceFn = opts.getPriceFn or ns.PriceEngine.GetAHPrice
	local outOfStockFn = opts.isOutOfStockFn or (ns.PriceEngine and ns.PriceEngine.IsOutOfStock) or function() return false end
	local isCompletedFn = opts.isCompletedFn or (C and C.IsQuestCompleted) or function() return false end
	local playerMapID = opts.playerMapID or (C and C.GetPlayerMapPosition and C.GetPlayerMapPosition()) or nil
	local ahOpen = ns.PriceEngine and ns.PriceEngine.IsAHOpen and ns.PriceEngine.IsAHOpen()

	local function resolveDisplayName(iid, it)
		if C and C.GetItemName then
			local live = C.GetItemName(iid)
			if live and live ~= "" and not live:match("^物品 #") then
				return live
			end
		end
		return (it and it.name) or ("装备 #" .. tostring(iid))
	end

	-- GetItemCount(..., false) counts equipped copies as well as bags. Reserve
	-- the worn copies first. Do not label a bank-only copy as a bag item.
	local worn, inventory = {}, {}
	for _, eq in pairs(snap.slots or {}) do
		if eq.itemID then worn[eq.itemID] = (worn[eq.itemID] or 0) + 1 end
	end
	local function resolvePick(iid, pRec, slotID)
		local it = items[iid]
		local qidMatch, done, other, restricted = pickQuestForItem(cachedQuestByItem[iid], faction, snap.classBit, isCompletedFn)
		if other or restricted then return nil end
		local source = specialSources[iid]
		if source and not matchesSide(source.side, faction) then return nil end
		local name = resolveDisplayName(iid, it)
		local ilvl = it.ilvl or 0
		local reqLv = it.req or 1
		local quality = it.q or 3
		if not inventory[iid] then
			local carried = C.GetItemCounts(iid, false)
			local count = max(worn[iid] or 0, carried)
			inventory[iid] = it.uniq and min(1, count) or count
		end
		local equipped = (worn[iid] or 0) > 0
		local bagCnt = max(0, inventory[iid] - (worn[iid] or 0))
		local status = equipped and "equipped" or (bagCnt > 0 and "bag" or "missing")
		local statsBrief = (it and it.s and ns.AHUpgradeScanner and ns.AHUpgradeScanner.FormatStatsBrief)
			and ns.AHUpgradeScanner.FormatStatsBrief(it.s) or ""

		local pick = {
			itemID = iid,
			itemName = name,
			quality = quality,
			ilvl = ilvl,
			reqLv = reqLv,
			slotID = slotID,
			slotName = slotLabel(slotID),
			side = pRec[2] or 0,
			deltaPct = pRec[3] or 0,
			easy = (pRec[4] == 1),
			status = status,
			equipped = equipped,
			bagCount = bagCnt,
			statsBrief = statsBrief,
			kind = "other",
			sourceTag = "其他来源",
			sourceLine = "",
			actionLabel = "查看来源",
			navTarget = nil,
		}

		if qidMatch and quests[qidMatch] then
			local q = quests[qidMatch]
			local ms = milestones[iid]
			local nav = ns.QuestUpgradeEngine.ResolveChainStart(qidMatch, faction, playerMapID, isCompletedFn)
			local zName = nav.zoneName
			local isRaidQ = (q.raid == true)
			local isSolo = soloQuest(q, ms)
			pick.kind = "quest"
			pick.questID = qidMatch
			pick.questName = q.name
			pick.zoneName = zName
			pick.nav = nav
			pick.sourceTag = isRaidQ and "团本任务" or (isSolo and "单人任务" or "副本任务")
			pick.sourceLine = string.format("%s · %s（%s）", pick.sourceTag, zName, q.name or "")
			pick.completed = done
			if done then pick.sourceLine = pick.sourceLine .. "（已完成）" end
			pick.actionLabel, pick.navTarget = questAction(nav, qidMatch, iid, name, zName, done)
		elseif dungDrops[iid] then
			local dr = dungDrops[iid]
			local ent = dungEnts[dr.key]
			local entZone = ent and ent.mapID and C.GetMapName(ent.mapID) or dr.dungeon
			pick.kind = "dungeon"
			pick.dungeonName = dr.dungeon
			pick.bossName = dr.boss
			pick.zoneName = entZone
			pick.sourceTag = "5人本"
			pick.sourceLine = string.format("5人本 · %s (%s)", dr.dungeon or "", dr.boss or "首领")
			pick.actionLabel = "带我去副本入口 (" .. entZone .. ")"
			pick.navTarget = (ent and ent.mapID and ent.mapID > 0) and {
				mapID = ent.mapID, x = ent.x, y = ent.y,
				title = "副本入口：" .. (dr.dungeon or ""),
				subtitle = string.format("%s · %s 掉落【%s】", entZone, dr.boss or "首领", name),
				kind = "dungeon", itemID = iid,
			} or nil
		elseif raidDrops[iid] then
			local rr = raidDrops[iid]
			local ent = raidEnts[rr.key]
			local entZone = ent and ent.mapID and C.GetMapName(ent.mapID) or rr.raid
			pick.kind = "raid"
			pick.raidName = rr.raid
			pick.bossName = rr.boss
			pick.zoneName = entZone
			pick.sourceTag = string.format("%d人团本", rr.size or 40)
			pick.sourceLine = string.format("%s · %s (%s)", pick.sourceTag, rr.raid or "", rr.boss or "首领")
			pick.actionLabel = "带我去团本入口 (" .. entZone .. ")"
			pick.navTarget = (ent and ent.mapID and ent.mapID > 0) and {
				mapID = ent.mapID, x = ent.x, y = ent.y,
				title = "团本入口：" .. (rr.raid or ""),
				subtitle = string.format("%s · %s 掉落【%s】", entZone, rr.boss or "首领", name),
				kind = "dungeon", itemID = iid,
			} or nil
		elseif specialSources[iid] then
			local sp = specialSources[iid]
			pick.kind = sp.kind or "rep"
			pick.sourceTag = (sp.kind == "pvp" and "PvP军衔") or (sp.kind == "craft" and "专业制造") or "声望军需"
			pick.sourceLine = string.format("%s · %s", pick.sourceTag, sp.label or "")
			pick.actionLabel = "查看获取说明"
		elseif it and it.boe then
			local priceCopper, priceSrc, isOut, estimate = ns.AHUpgradeScanner.GetQuote(iid, priceFn, outOfStockFn, snap.moneyKnown)
			local pStr = ns.AHUpgradeScanner.FormatQuote(priceCopper, priceSrc, isOut, estimate)
			pick.kind = "ah"
			pick.price = priceCopper
			pick.priceSource = priceSrc
			pick.estimatePrice = estimate
			pick.outOfStock = isOut
			pick.sourceTag = "AH装绑"
			pick.sourceLine = string.format("AH装绑 · %s%s", pStr, (bisSources[iid] and (" · " .. bisSources[iid]) or ""))
			pick.actionLabel = ahOpen and "在拍卖行中搜索" or "带我去最近拍卖师"
		elseif bisSources[iid] and bisSources[iid] ~= "" then
			pick.kind = "vendor"
			pick.sourceTag = "特殊获取"
			pick.sourceLine = bisSources[iid]
			pick.actionLabel = "打印获取说明"
		else
			pick.sourceLine = string.format("装等 %d · 需 %d 级 · 编号 #%d", ilvl, reqLv, iid)
			pick.actionLabel = "打印物品详情"
		end

		return pick
	end

	local slotsOut = {}
	local ownedCount, exactCount, equippedCount, bagCount = 0, 0, 0, 0
	local allPrimaryIDs = {}

	local bySlot, unique = {}, {}
	local allowedArmor = { crossArmor = true } -- BiS can intentionally differ from scoring preferences.
	local prof = ns.Weights.GetProficiency(classFile)
	for _, sid in ipairs(BIS_SLOT_ORDER) do
		local sd = specList and specList[sid]
		local mh = bySlot[16] and items[bySlot[16].primary.itemID]
		if sd and (sid ~= 17 or (mh and mh.inv ~= 17)) then
			local picks, seen = {}, {}
			for _, rec in ipairs(sd.p or {}) do
				local iid, side = rec[1], rec[2] or 0
				local it = items[iid]
				if it and not seen[iid] and not unique[iid] and (side == 0 or side == playerSide)
					and invMatchesSlot(it.inv, sid) and (it.req or 0) <= resolvedLv
					and ns.StatScorer.CanEquipItem(it, classFile, snap.classBit, resolvedLv, allowedArmor)
					and not (sid == 17 and it.cls == 2 and resolvedLv < (prof.dualWieldLv or 99)) then
					local pick = resolvePick(iid, rec, sid)
					if pick then
						seen[iid] = true
						picks[#picks + 1] = pick
					end
				end
			end
			if picks[1] then
				local primary = picks[1]
				local alts = {}
				for i = 2, #picks do alts[#alts + 1] = picks[i] end
				local row = {
					slotID = sid, slotName = slotLabel(sid), primary = primary, alts = alts, picks = picks,
					enchant = sd.e or "", status = "missing", owned = false,
				}
				bySlot[sid] = row
				slotsOut[#slotsOut + 1] = row
				allPrimaryIDs[#allPrimaryIDs + 1] = primary.itemID
				if items[primary.itemID].uniq then unique[primary.itemID] = true end
			end
		end
	end

	-- At most two slots compete for an item. Find a compatible assignment
	-- before counting, so a shared alternative cannot hide a second need.
	local function assign(row, pick, other)
		if not row then return end
		for _, p in ipairs(row.picks) do
			if other and p.itemID == other.itemID and inventory[p.itemID] < 2 then
				p.status, p.equipped, p.bagCount = "missing", false, 0
			end
		end
		if not pick then return end
		local exact = pick == row.primary
		row.owned = true
		row.status = (exact and "" or "alt_") .. pick.status
		ownedCount = ownedCount + 1
		if exact then exactCount = exactCount + 1 end
		if pick.equipped then equippedCount = equippedCount + 1 else bagCount = bagCount + 1 end
	end

	local function options(row)
		local out = {}
		if row then
			for _, p in ipairs(row.picks) do
				if p.status ~= "missing" then out[#out + 1] = p end
			end
		end
		out[#out + 1] = false -- leave this slot missing only after considering the available picks
		return out
	end

	local function priority(row, pick)
		if not pick then return 0 end
		local eq = snap.slots and snap.slots[row.slotID]
		return 16 + (pick == row.primary and 4 or 0) + (pick.equipped and 1 or 0)
			+ (eq and eq.itemID == pick.itemID and 2 or 0)
	end

	local partners = { [11] = 12, [13] = 14, [16] = 17 }
	for _, row in ipairs(slotsOut) do
		local sid = row.slotID
		if not (partners[sid - 1] == sid and bySlot[sid - 1]) then
			local partner = bySlot[partners[sid]]
			local best, first, second = -1, nil, nil
			local list = options(partner)
			for _, p in ipairs(options(row)) do
				for _, q in ipairs(list) do
					if not p or not q or ((p.itemID ~= q.itemID or inventory[p.itemID] >= 2) and items[p.itemID].inv ~= 17) then
						local score = priority(row, p) + priority(partner, q)
						if score > best then best, first, second = score, p, q end
					end
				end
			end
			if first and second and first.itemID == second.itemID and worn[first.itemID] == 1 then
				local eq = snap.slots and snap.slots[row.slotID]
				local bag = (eq and eq.itemID == first.itemID) and second or first
				bag.status, bag.equipped = "bag", false
			end
			assign(row, first, second)
			assign(partner, second, first)
		end
	end

	local totalSlots = #slotsOut
	return {
		level = resolvedLv,
		levels = ns.BisTags.Levels or { 20, 30, 40, 50, 60 },
		classFile = classFile,
		specKey = specKey,
		specName = specName,
		slots = slotsOut,
		totalSlots = totalSlots,
		ownedCount = ownedCount,
		exactCount = exactCount,
		equippedCount = equippedCount,
		bagCount = bagCount,
		missingCount = max(0, totalSlots - ownedCount),
		pct = (totalSlots > 0) and floor((ownedCount / totalSlots) * 100 + 0.5) or 0,
		allPrimaryIDs = allPrimaryIDs,
	}
end
