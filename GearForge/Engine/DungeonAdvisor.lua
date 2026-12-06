-- GearForge Engine/DungeonAdvisor.lua
-- "Most Worthwhile 5-Man Dungeon" Ranking Engine (works from Lv.13 leveling through Lv.60 pre-BiS farming!):
--   * Aggregates EVERY remaining upgrade drop (from ns.DungeonDrops) & dungeon quest reward per 5-man dungeon
--   * Computes exact remaining needed item count ("需求 N 件"), slot-deduplicated total % gain,
--     Forever BiS count, top priority Boss, level fit tag, and 1-click entrance navigation!

local _, ns = ...

local DungeonAdvisor = {}
ns.DungeonAdvisor = DungeonAdvisor

local pairs, ipairs, floor, max = pairs, ipairs, math.floor, math.max

-- Match dungeon quest titles/zones to our canonical dungeon catalog keys
local QUEST_DUNGEON_KEYWORDS = {
	{ kw = "血色修道院", key = "SM_CAT" },
	{ kw = "血色",       key = "SM_ARM" },
	{ kw = "玛拉顿",     key = "MARA" },
	{ kw = "黑石塔",     key = "UBRS" },
	{ kw = "达基萨斯",   key = "UBRS" },
	{ kw = "黑石深渊",   key = "BRD" },
	{ kw = "斯坦索姆",   key = "STRAT" },
	{ kw = "通灵学院",   key = "SCHO" },
	{ kw = "厄运之槌",   key = "DM_E" },
	{ kw = "沉没的神庙", key = "ST" },
	{ kw = "阿塔哈卡",   key = "ST" },
	{ kw = "祖尔法拉克", key = "ZF" },
	{ kw = "奥达曼",     key = "ULD" },
	{ kw = "剃刀高地",   key = "RFD" },
	{ kw = "剃刀沼泽",   key = "RFK" },
	{ kw = "诺莫瑞根",   key = "GNOM" },
	{ kw = "黑暗深渊",   key = "BFD" },
	{ kw = "影牙城堡",   key = "SFK" },
	{ kw = "死亡矿井",   key = "DM" },
	{ kw = "迪菲亚",     key = "DM" },
	{ kw = "哀嚎洞穴",   key = "WC" },
	{ kw = "尖牙德鲁伊", key = "WC" },
	{ kw = "监狱",       key = "STK" },
	{ kw = "怒焰裂谷",   key = "RFC" },
	{ kw = "领主之厅",   key = "HALL" },
	{ kw = "洛丹伦废墟", key = "LORD" },
	{ kw = "湿地挖掘场", key = "EXCV" },
	{ kw = "达拉然城",   key = "DAL" },
	{ kw = "黑喉要塞",   key = "BMAW" },
	{ kw = "造物者平台", key = "SHAPER" },
}

local BOSS_NAME_ZH = {
	["Ironspine"] = "铁脊死灵",
	["Tribute"] = "厄运贡品箱",
	["Chest"] = "副本宝箱",
	["Dark Coffer"] = "黑暗宝箱",
	["Trash"] = "副本小怪",
}

local function localizeBossName(raw)
	if not raw or raw == "" then return "副本首领" end
	return BOSS_NAME_ZH[raw] or raw
end

local function isDungeonArmorAppropriate(it, snapshot, bisTag)
	if not (it and it.cls == 4) then return true end -- weapons / non-armor always allowed
	if it.inv == 16 or it.inv == 2 or it.inv == 11 or it.inv == 12 or it.inv == 14 or it.inv == 23 then
		return true -- cloak, neck, ring, trinket, shield, offhand
	end
	local sub = it.sub or 0
	if sub < 1 or sub > 4 then return true end
	local maxArmor = (snapshot and snapshot.maxArmor) or 1
	local role = (snapshot and snapshot.spec and snapshot.spec.role) or "melee"
	if sub == maxArmor then return true end
	if bisTag then return true end
	-- Tanks strictly want primary armor class (e.g. Mail <40, Plate 40+, Leather for Bear)
	if role == "tank" then return false end
	-- Endgame Melee DPS (e.g. Lv.55+ Fury Warrior) may wear 1-tier-lower Blue/Epic DPS gear with melee stats (e.g. Devilsaur/Truestrike)
	if role == "melee" and (snapshot.level or 1) >= 52 and sub == maxArmor - 1 and (it.q or 2) >= 3 then
		local s = it.s or {}
		if (s.hit or 0) > 0 or (s.crit or 0) > 0 or (s.ap or 0) > 0 or (s.str or 0) >= 8 or (s.agi or 0) >= 8 then
			return true
		end
	end
	-- Healers / Casters who wear Mail/Plate (Paladin/Shaman) can wear 1-tier lower or cloth with spell/heal stats
	if (role == "healer" or role == "caster") and maxArmor >= 3 then
		local s = it.s or {}
		if (s.heal or 0) > 0 or (s.sp or 0) > 0 or (s.mpr or 0) > 0 or (s.spellCrit or 0) > 0 then
			return true
		end
	end
	return false
end

local function isLevelEligible(level, minLv, maxLv, showAllLevels)
	if showAllLevels then return true end
	-- At Lv.55-60, focus on Lv.55-60 endgame pre-BiS 5-man dungeons!
	if level >= 55 then
		return maxLv >= 55
	end
	return (minLv <= level + 6) and (maxLv >= max(1, level - 5))
end

local function matchQuestDungeonKey(q)
	local text = (q.questName or "") .. " " .. (q.note or "")
	for _, pair in ipairs(QUEST_DUNGEON_KEYWORDS) do
		if text:find(pair.kw, 1, true) then return pair.key end
	end
	return nil
end

function DungeonAdvisor.Rank(snapshot, questList, opts)
	opts = opts or {}
	local ents = ns.DungeonEntrances or {}
	local drops = ns.DungeonDrops or {}
	local items = ns.Items or {}
	local C = ns.Compat

	local level = (snapshot and snapshot.level) or 1
	local showAllLevels = (opts.showAllLevels == true)
	local minGainPct = opts.minGainPct or 6

	-- Initialize buckets per dungeon key
	local buckets = {}
	local function ensureBucket(dkey)
		local b = buckets[dkey]
		if b then return b end
		local ent = ents[dkey]
		if not ent then return nil end
		local entZone = (ent.mapID and ent.mapID > 0 and C and C.GetMapName(ent.mapID)) or ent.name
		b = {
			key = dkey,
			name = ent.name,
			minLv = ent.minLv,
			maxLv = ent.maxLv,
			mapID = ent.mapID,
			x = ent.x,
			y = ent.y,
			zoneName = entZone,
			rawDrops = {},
			seenItems = {},
			questCount = 0,
			bisCount = 0,
		}
		buckets[dkey] = b
		return b
	end

	-- 1. Scan all 1,122 5-man dungeon boss drops
	for iid, dr in pairs(drops) do
		local ent = ents[dr.key]
		local it = items[iid]
		if ent and it and isLevelEligible(level, ent.minLv, ent.maxLv, showAllLevels) then
			local reqLv = (it.req and it.req > 0) and it.req or ent.minLv
			local ownedCnt = (C and C.GetItemCounts and C.GetItemCounts(iid, true)) or 0
			if showAllLevels or reqLv <= level + 6 or level >= 55 then
				local bisTag = ns.BisTags and ns.BisTags.GetTag and ns.BisTags.GetTag(iid, snapshot.classFile, snapshot.spec.key, level)
				if isDungeonArmorAppropriate(it, snapshot, bisTag) then
					local ev = ns.StatScorer.EvaluateCandidate(iid, it, snapshot)
					if ev and (ev.isEmptySlot or ev.gainPct >= minGainPct) then
						local b = ensureBucket(dr.key)
						if b and not b.seenItems[iid] then
							b.seenItems[iid] = true
							local bossName = localizeBossName(dr.boss)
							b.rawDrops[#b.rawDrops + 1] = {
								kind = "boss",
								itemID = iid,
								itemName = (C and C.GetItemName(iid, it.name)) or it.name,
								quality = it.q or 3,
								ilvl = it.ilvl or 0,
								reqLv = reqLv,
								slotID = ev.slotID,
								slotName = ev.slotName,
								boss = bossName,
								gainPct = ev.gainPct,
								delta = ev.delta,
								curScore = ev.curScore,
								newScore = ev.newScore,
								bisTag = bisTag,
								owned = (ownedCnt > 0),
							}
						end
					end
				end
			end
		end
	end

	-- 2. Fold in uncompleted Dungeon Quests from questList (e.g., SM Bonebiter, Maraudon Thrash Blade, UBRS Blackhand's Breadth!)
	for _, q in ipairs(questList or {}) do
		if q.dungeon and (q.isEmptySlot or (q.gainPct or 0) >= minGainPct) then
			local dkey = matchQuestDungeonKey(q)
			local ent = dkey and ents[dkey]
			if ent and isLevelEligible(level, ent.minLv, ent.maxLv, showAllLevels) then
				local b = ensureBucket(dkey)
				if b and not b.seenItems[q.itemID] then
					b.seenItems[q.itemID] = true
					b.rawDrops[#b.rawDrops + 1] = {
						kind = "quest",
						questID = q.questID,
						questName = q.questName,
						itemID = q.itemID,
						itemName = q.itemName,
						quality = q.quality or 3,
						ilvl = q.ilvl or 0,
						reqLv = q.reqLv or 1,
						slotID = q.slotID,
						slotName = q.slotName,
						boss = "任务：" .. (q.questName or "副本任务"),
						gainPct = q.gainPct or 0,
						delta = q.delta or 0,
						curScore = q.curScore or 0,
						newScore = q.newScore or 0,
						milestone = q.milestone,
					}
				end
			end
		end
	end

	-- 3. Deduplicate to the BEST real upgrade per slot (1 per single slot; 2 for Ring/Trinket) & compute Worth Score
	local ranked = {}
	for _, b in pairs(buckets) do
		if #b.rawDrops > 0 then
			table.sort(b.rawDrops, function(a, c)
				local aQ = (a.kind == "quest" and 25 or 0) + (a.bisTag and 35 or 0) + (a.quality >= 4 and 20 or (a.quality == 3 and 8 or 0))
				local cQ = (c.kind == "quest" and 25 or 0) + (c.bisTag and 35 or 0) + (c.quality >= 4 and 20 or (c.quality == 3 and 8 or 0))
				if a.delta ~= c.delta then return (a.delta + aQ * 0.5) > (c.delta + cQ * 0.5) end
				return (a.gainPct + aQ) > (c.gainPct + cQ)
			end)

			local selected = {}
			local slotPicked = {}
			local bestSlotGain = {}
			local bestSlotDelta = {}
			local bossCounts = {}
			local questCount, bisCount = 0, 0

			for _, dr in ipairs(b.rawDrops) do
				local sid = dr.slotID or 0
				local curCnt = slotPicked[sid] or 0
				-- Pick the best target per slot (plus any Forever BiS or Dungeon Quest rewards).
				-- If the best target for a slot is ALREADY owned in bags/bank, mark that slot fulfilled
				-- instead of promoting a weaker backup drop!
				if curCnt < 1 or dr.bisTag or dr.kind == "quest" then
					slotPicked[sid] = curCnt + 1
					if not dr.owned then
						selected[#selected + 1] = dr
						if dr.kind == "quest" then questCount = questCount + 1 end
						if dr.bisTag then bisCount = bisCount + 1 end
						if dr.kind == "boss" and dr.boss ~= "任何敌人" and dr.boss ~= "多个首领" and dr.boss ~= "副本小怪" then
							bossCounts[dr.boss] = (bossCounts[dr.boss] or 0) + 1
						end
						if not bestSlotGain[sid] or dr.gainPct > bestSlotGain[sid] then
							bestSlotGain[sid] = dr.gainPct
							bestSlotDelta[sid] = dr.delta
						end
					end
				end
			end

			if #selected == 0 then
				-- All best drops for this dungeon are already owned!
			else

			table.sort(selected, function(a, c)
				local aQ = (a.kind == "quest" and 25 or 0) + (a.bisTag and 30 or 0)
				local cQ = (c.kind == "quest" and 25 or 0) + (c.bisTag and 30 or 0)
				if (a.gainPct + aQ) ~= (c.gainPct + cQ) then return (a.gainPct + aQ) > (c.gainPct + cQ) end
				return a.delta > c.delta
			end)

			local totalGainPct, cappedGainPct, totalDelta, slotsCovered = 0, 0, 0, 0
			for sid, g in pairs(bestSlotGain) do
				slotsCovered = slotsCovered + 1
				totalGainPct = totalGainPct + g
				cappedGainPct = cappedGainPct + math.min(120, g)
				totalDelta = totalDelta + (bestSlotDelta[sid] or 0)
			end

			local topBoss, topBossCnt = nil, 0
			for bn, cnt in pairs(bossCounts) do
				if cnt > topBossCnt then topBoss, topBossCnt = bn, cnt end
			end

			local levelFit, fitMult
			if level >= 58 and b.maxLv >= 58 then
				levelFit, fitMult = "满级必刷", 1.15
			elseif level >= b.minLv and level <= b.maxLv then
				levelFit, fitMult = "当前适级", 1.12
			elseif level < b.minLv then
				levelFit, fitMult = "略高前瞻", 0.85
			else
				levelFit, fitMult = "速通补缺", 0.92
			end

			local worthScore = (cappedGainPct + slotsCovered * 26 + (#selected) * 10 + questCount * 28 + bisCount * 35) * fitMult

			b.drops = selected
			b.rawDrops = nil
			b.needCount = #selected
			b.slotsCovered = slotsCovered
			b.questCount = questCount
			b.bisCount = bisCount
			b.totalGainPct = floor(totalGainPct + 0.5)
			b.totalDelta = floor(totalDelta * 10 + 0.5) / 10
			b.topBoss = topBoss
			b.topBossCount = topBossCnt
			b.levelFit = levelFit
			b.worthScore = floor(worthScore * 10 + 0.5) / 10
			b.location = (b.mapID and b.mapID > 0) and {
				mapID = b.mapID,
				zoneName = b.zoneName,
				x = b.x,
				y = b.y,
				title = "副本入口：" .. b.name,
				subtitle = string.format("%s · 需求 %d 件（预计累计 +%d%%）", b.zoneName, b.needCount, b.totalGainPct),
				kind = "dungeon",
			} or nil

			ranked[#ranked + 1] = b
			end
		end
	end

	table.sort(ranked, function(a, b)
		if a.worthScore ~= b.worthScore then return a.worthScore > b.worthScore end
		if a.needCount ~= b.needCount then return a.needCount > b.needCount end
		return a.minLv > b.minLv
	end)

	return {
		list = ranked,
		best = ranked[1],
		totalDungeons = #ranked,
	}
end

---------------------------------------------------------------------------
-- 2. Quest Acquisition Route Summary (Grouped by Zone + Flat Priority List)
---------------------------------------------------------------------------

function DungeonAdvisor.SummarizeQuests(snapshot, questList)
	local C = ns.Compat
	local items = {}
	local zoneBuckets = {}
	local overallBestSlot = {}
	local soloCount, dungeonCount, raidCount, milestoneCount = 0, 0, 0, 0

	for _, q in ipairs(questList or {}) do
		local ownedCnt = (C and C.GetItemCounts and q.itemID and C.GetItemCounts(q.itemID, true)) or 0
		if ownedCnt == 0 and (q.isEmptySlot or (q.gainPct or 0) >= 6) then
			items[#items + 1] = q
			if q.raid then
				raidCount = raidCount + 1
			elseif q.solo then
				soloCount = soloCount + 1
			else
				dungeonCount = dungeonCount + 1
			end
			if q.milestone then milestoneCount = milestoneCount + 1 end

			local sid = q.slotID or 0
			if not overallBestSlot[sid] or (q.gainPct or 0) > overallBestSlot[sid] then
				overallBestSlot[sid] = q.gainPct or 0
			end

			local zName = (q.zoneName and q.zoneName ~= "" and q.zoneName) or "其他区域"
			local zKey = tostring(q.mapID or zName)
			local zb = zoneBuckets[zKey]
			if not zb then
				zb = {
					key = zKey,
					zoneName = zName,
					mapID = q.mapID or 0,
					quests = {},
					bestSlotGain = {},
					soloCount = 0,
					dungeonCount = 0,
					raidCount = 0,
					milestoneCount = 0,
				}
				zoneBuckets[zKey] = zb
			end
			zb.quests[#zb.quests + 1] = q
			if q.raid then
				zb.raidCount = zb.raidCount + 1
			elseif q.solo then
				zb.soloCount = zb.soloCount + 1
			else
				zb.dungeonCount = zb.dungeonCount + 1
			end
			if q.milestone then zb.milestoneCount = zb.milestoneCount + 1 end
			if not zb.bestSlotGain[sid] or (q.gainPct or 0) > zb.bestSlotGain[sid] then
				zb.bestSlotGain[sid] = q.gainPct or 0
			end
		end
	end

	local zones = {}
	for _, zb in pairs(zoneBuckets) do
		local totalGainPct, cappedGainPct, slotsCovered = 0, 0, 0
		for _, g in pairs(zb.bestSlotGain) do
			slotsCovered = slotsCovered + 1
			totalGainPct = totalGainPct + g
			cappedGainPct = cappedGainPct + math.min(120, g)
		end
		zb.count = #zb.quests
		zb.slotsCovered = slotsCovered
		zb.totalGainPct = floor(totalGainPct + 0.5)
		zb.worthScore = floor((cappedGainPct + slotsCovered * 26 + zb.count * 10 + zb.milestoneCount * 42 + zb.soloCount * 10) * 10 + 0.5) / 10
		zb.topQuest = zb.quests[1]
		zb.location = zb.topQuest and zb.topQuest.location or nil
		zones[#zones + 1] = zb
	end

	table.sort(zones, function(a, b)
		if a.worthScore ~= b.worthScore then return a.worthScore > b.worthScore end
		if a.count ~= b.count then return a.count > b.count end
		return a.zoneName < b.zoneName
	end)

	local totalSlots, totalGainPct = 0, 0
	for _, g in pairs(overallBestSlot) do
		totalSlots = totalSlots + 1
		totalGainPct = totalGainPct + g
	end

	return {
		items = items,
		zones = zones,
		bestZone = zones[1],
		totalQuests = #items,
		slotsCovered = totalSlots,
		soloCount = soloCount,
		dungeonCount = dungeonCount,
		raidCount = raidCount,
		milestoneCount = milestoneCount,
		totalGainPct = floor(totalGainPct + 0.5),
	}
end

---------------------------------------------------------------------------
-- 3. AH Gold-Buy Acquisition Summary (Slot-Best Priced + Unpriced BOEs)
---------------------------------------------------------------------------

function DungeonAdvisor.SummarizeAH(snapshot, ahReport)
	ahReport = ahReport or {}
	local C = ns.Compat
	local bestBySlot = {}
	local items = {}
	local pricedCount, unpricedCount, estimatedCost, totalGainPct = 0, 0, 0, 0
	local pricedGainPct, noConflictCount, noConflictCost = 0, 0, 0

	-- 1. First pick the #1 highest-value affordable priced BOE per slot
	for _, a in ipairs(ahReport.affordable or {}) do
		local sid = a.slotID or 0
		local ownedCnt = (C and C.GetItemCounts and a.itemID and C.GetItemCounts(a.itemID, true)) or 0
		if ownedCnt == 0 and not bestBySlot[sid] then
			local rec = {
				itemID = a.itemID,
				itemName = a.itemName,
				quality = a.quality or 2,
				ilvl = a.ilvl or 0,
				reqLv = a.reqLv or 1,
				slotID = sid,
				slotName = a.slotName or "装备",
				gainPct = a.gainPct or 0,
				delta = a.delta or 0,
				price = a.price,
				priceSource = a.priceSource,
				grade = a.grade or "B",
				valueScore = a.valueScore or 0,
				statsSummary = a.statsSummary or "",
				questConflict = a.questConflict,
				priced = true,
				bisTag = ns.BisTags and ns.BisTags.GetTag and snapshot and ns.BisTags.GetTag(a.itemID, snapshot.classFile, snapshot.spec and snapshot.spec.key, snapshot.level),
			}
			bestBySlot[sid] = rec
			items[#items + 1] = rec
			pricedCount = pricedCount + 1
			estimatedCost = estimatedCost + (a.price or 0)
			pricedGainPct = pricedGainPct + (a.gainPct or 0)
			totalGainPct = totalGainPct + (a.gainPct or 0)
			if not a.questConflict then
				noConflictCount = noConflictCount + 1
				noConflictCost = noConflictCost + (a.price or 0)
			end
		end
	end

	-- 2. For remaining slots without a priced BOE, pick the #1 highest-gain unpriced (preferring unscanned over confirmed out-of-stock)
	local outOfStockCount = 0
	for pass = 1, 2 do
		for _, u in ipairs(ahReport.unpriced or {}) do
			local wantOut = (pass == 2)
			if (u.outOfStock == true) == wantOut then
				local sid = u.slotID or 0
				local ownedCnt = (C and C.GetItemCounts and u.itemID and C.GetItemCounts(u.itemID, true)) or 0
				if ownedCnt == 0 and not bestBySlot[sid] then
					local rec = {
						itemID = u.itemID,
						itemName = u.itemName,
						quality = u.quality or 2,
						ilvl = u.ilvl or 0,
						reqLv = u.reqLv or 1,
						slotID = sid,
						slotName = u.slotName or "装备",
						gainPct = u.gainPct or 0,
						delta = u.delta or 0,
						price = nil,
						outOfStock = u.outOfStock == true,
						grade = "?",
						valueScore = 0,
						statsSummary = u.statsSummary or "",
						questConflict = u.questConflict,
						priced = false,
						bisTag = ns.BisTags and ns.BisTags.GetTag and snapshot and ns.BisTags.GetTag(u.itemID, snapshot.classFile, snapshot.spec and snapshot.spec.key, snapshot.level),
					}
					bestBySlot[sid] = rec
					items[#items + 1] = rec
					if rec.outOfStock then
						outOfStockCount = outOfStockCount + 1
					else
						unpricedCount = unpricedCount + 1
					end
					totalGainPct = totalGainPct + (u.gainPct or 0)
				end
			end
		end
	end

	return {
		items = items,
		best = items[1],
		totalSlots = #items,
		pricedCount = pricedCount,
		unpricedCount = unpricedCount,
		outOfStockCount = outOfStockCount,
		estimatedCost = estimatedCost,
		pricedGainPct = floor(pricedGainPct + 0.5),
		noConflictCount = noConflictCount,
		noConflictCost = noConflictCost,
		totalGainPct = floor(totalGainPct + 0.5),
		overBudgetCount = ahReport.overBudgetCount or 0,
		questSkippedCount = ahReport.questSkippedCount or 0,
		maxBudget = ahReport.maxBudget or 0,
		budgetRatio = ahReport.budgetRatio or 0.4,
	}
end
