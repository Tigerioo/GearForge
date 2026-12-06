-- GearForge Engine/UpgradeAggregator.lua
-- Central pure-gear audit orchestrator.
-- Runs GearInspector -> QuestUpgradeEngine -> AHUpgradeScanner -> DungeonAdvisor -> SlotCatalog -> BiS,
-- builds Hero Upgrade, Top Ranked Action List, and Idle HintBanner (max 2 high-value gear items).

local _, ns = ...

local UpgradeAggregator = {}
ns.UpgradeAggregator = UpgradeAggregator

local ipairs = ipairs

local lastReport = nil
local dirtyPending = false

function UpgradeAggregator.RunAudit(overrideOpts)
	local snapshot = ns.GearInspector.BuildSnapshot(overrideOpts)
	local questList, coveredSlots = ns.QuestUpgradeEngine.Scan(snapshot, overrideOpts)
	local ahReport = ns.AHUpgradeScanner.Scan(snapshot, coveredSlots, overrideOpts)
	local dungeonReport = (ns.DungeonAdvisor and ns.DungeonAdvisor.Rank)
		and ns.DungeonAdvisor.Rank(snapshot, questList, overrideOpts)
		or { list = {}, best = nil, totalDungeons = 0 }
	local questRoutes = (ns.DungeonAdvisor and ns.DungeonAdvisor.SummarizeQuests)
		and ns.DungeonAdvisor.SummarizeQuests(snapshot, questList)
		or { items = {}, zones = {}, totalQuests = 0, slotsCovered = 0, totalGainPct = 0 }
	local ahRoutes = (ns.DungeonAdvisor and ns.DungeonAdvisor.SummarizeAH)
		and ns.DungeonAdvisor.SummarizeAH(snapshot, ahReport)
		or { items = {}, totalSlots = 0, pricedCount = 0, unpricedCount = 0, estimatedCost = 0, totalGainPct = 0 }

	-- 1. Select Hero Upgrade (prefer immediately actionable non-raid quest or affordable AH gear; fallback to raid quest)
	local hero = nil
	for _, q in ipairs(questList) do
		if not q.raid then hero = q; break end
	end
	if not hero and ahReport.affordable[1] then
		hero = ahReport.affordable[1]
	end
	if not hero then
		hero = questList[1]
	end

	-- 2. Build Unified High-Value Gear Action List (Quest + AH BOE + Top 5-Man Dungeon)
	local topActions = {}

	-- Add best affordable AH BOE (if not conflicting with hero)
	for i = 1, math.min(2, #ahReport.affordable) do
		local a = ahReport.affordable[i]
		if not hero or a.itemID ~= hero.itemID then
			topActions[#topActions + 1] = {
				id = "ah_" .. tostring(a.itemID),
				kind = "ah",
				accent = "amber",
				title = string.format("%s · 【%s】（AH 装绑）", a.slotName, a.itemName),
				sub = string.format("拍卖行最低 %s · 性价比 %s · %s",
					ns.Compat.FormatMoneyPlain(a.price), a.grade, a.statsSummary ~= "" and a.statsSummary or "预算内可购"),
				badgeTop = "+" .. tostring(a.gainPct) .. "%",
				badgeSub = "拍卖行最优",
				itemID = a.itemID,
				itemName = a.itemName,
				priority = a.valueScore + 15,
				actionKind = "ah",
			}
		end
	end

	-- Add next top quest upgrades (skipping hero)
	local addedQ = 0
	for _, q in ipairs(questList) do
		if (not hero or q.itemID ~= hero.itemID) and addedQ < 4 then
			addedQ = addedQ + 1
			topActions[#topActions + 1] = {
				id = "quest_" .. tostring(q.questID),
				kind = "quest",
				accent = q.raid and "epic" or "green",
				title = string.format("%s · 【%s】（%s）", q.slotName, q.itemName, q.raid and "团本任务" or (q.solo and "单人任务" or "副本任务")),
				sub = string.format("任务【%s】· %s可接", q.questName, q.zoneName or ""),
				badgeTop = "+" .. tostring(q.gainPct) .. "%",
				badgeSub = q.raid and "团本兑换" or "任务奖励",
				itemID = q.itemID,
				itemName = q.itemName,
				questID = q.questID,
				location = q.location,
				priority = q.priority,
				actionKind = "info",
			}
		end
	end

	-- Add #1 most worthwhile 5-man dungeon
	if dungeonReport.best and (dungeonReport.best.needCount or 0) > 0 then
		local bd = dungeonReport.best
		topActions[#topActions + 1] = {
			id = "dung_" .. tostring(bd.key),
			kind = "dungeon",
			accent = "jade",
			title = string.format("5人本 · 【%s】（需求 %d 件）", bd.name or "", bd.needCount or 0),
			sub = string.format("%s · 预计累计 +%d%% · %s", bd.zoneName or "", bd.totalGainPct or 0, bd.levelFit or "适级"),
			badgeTop = "值得刷",
			badgeSub = "副本提升",
			location = bd.location,
			priority = 52,
			actionKind = "tab_dungeon",
		}
	end

	table.sort(topActions, function(a, b)
		return (a.priority or 0) > (b.priority or 0)
	end)

	-- 3. Build Discreet Idle HintBanner Items (strictly max 2 ultra-high-value gear rows!)
	local hintItems = {}
	if hero and (hero.milestone or hero.gainPct >= 20 or hero.isEmptySlot) then
		hintItems[#hintItems + 1] = {
			key = "hero_" .. tostring(hero.itemID),
			tag = hero.slotName,
			text = (hero.kind == "quest")
				and string.format("可取任务神装 |cff42D4C4%s|r |cff58C98F+%d%%|r", hero.itemName, hero.gainPct)
				or string.format("AH 性价比装绑 |cffF2AA61%s|r |cff58C98F+%d%%|r", hero.itemName, hero.gainPct),
			actionLabel = "去查看",
			location = hero.location,
			actionKind = (hero.kind == "quest") and "tab_quest" or "tab_ah",
			itemID = hero.itemID,
		}
	end
	if #hintItems < 2 and dungeonReport.best and (dungeonReport.best.needCount or 0) >= 2 then
		local bd = dungeonReport.best
		hintItems[#hintItems + 1] = {
			key = "dung_" .. tostring(bd.key),
			tag = "副本",
			text = string.format("推荐刷 |cff42D4C4%s|r（需求 %d 件 · 累计 +%d%%）",
				bd.name or "", bd.needCount or 0, bd.totalGainPct or 0),
			actionLabel = "去查看",
			actionKind = "tab_dungeon",
		}
	end

	local totalHighValue = (hero and 1 or 0) + #topActions

	lastReport = {
		snapshot = snapshot,
		quests = questList,
		coveredSlots = coveredSlots,
		ah = ahReport,
		dungeons = dungeonReport,
		bestDungeon = dungeonReport.best,
		questRoutes = questRoutes,
		ahRoutes = ahRoutes,
		hero = hero,
		topActions = topActions,
		hintItems = hintItems,
		totalHighValue = totalHighValue,
		generatedAt = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0,
	}

	if ns.SlotCatalog and ns.SlotCatalog.BuildSlotSummaries then
		local summaries, bestSlotID = ns.SlotCatalog.BuildSlotSummaries(lastReport, overrideOpts)
		lastReport.slotSummaries = summaries
		lastReport.bestSlotID = bestSlotID
	end
	if ns.SlotCatalog and ns.SlotCatalog.GetBisChecklist then
		lastReport.bis = ns.SlotCatalog.GetBisChecklist(lastReport, nil, overrideOpts)
	end
	if ns.SlotCatalog and ns.SlotCatalog.GetPvpBisChecklist then
		lastReport.pvpBis = ns.SlotCatalog.GetPvpBisChecklist(lastReport, nil, overrideOpts)
	end

	-- Persist current character's BOE gear watchlist into account-level sharedWatchlist
	if not overrideOpts and ns.AHUpgradeScanner and ns.AHUpgradeScanner.SaveCharWatchlist then
		ns.AHUpgradeScanner.SaveCharWatchlist(lastReport)
	end

	ns.Fire("AUDIT_UPDATED", lastReport)
	return lastReport
end

function UpgradeAggregator.GetReport()
	if not lastReport then
		return UpgradeAggregator.RunAudit()
	end
	return lastReport
end

ns.On("AUDIT_DIRTY", function()
	if dirtyPending then return end
	dirtyPending = true
	ns.After(0.18, function()
		dirtyPending = false
		UpgradeAggregator.RunAudit()
	end)
end)

-- Whenever a single item price or out-of-stock status updates outside a batch scan, refresh audit cleanly
ns.On("PRICE_UPDATED", function()
	if ns.PriceEngine and ns.PriceEngine.IsScanning and ns.PriceEngine.IsScanning() then return end
	if dirtyPending then return end
	dirtyPending = true
	ns.After(0.18, function()
		dirtyPending = false
		UpgradeAggregator.RunAudit()
	end)
end)
