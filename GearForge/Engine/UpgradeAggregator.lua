-- GearForge Engine/UpgradeAggregator.lua
-- Central 4-dimension readiness audit orchestrator.
-- Runs GearInspector -> QuestUpgradeEngine -> AHUpgradeScanner -> EnchantAdvisor -> ConsumableAdvisor -> CampAdvisor,
-- builds Hero Upgrade, Top Ranked Action List, and Idle HintBanner (max 2 high-value items).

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
	local enchantReport = ns.EnchantAdvisor.Audit(snapshot, overrideOpts)
	local consumableReport = ns.ConsumableAdvisor.Audit(snapshot, overrideOpts)
	local campReport = ns.CampAdvisor.Audit(snapshot, overrideOpts)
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

	-- 2. Build Unified High-Value Action List (across all 4 dimensions)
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
				priority = a.valueScore + 15,
				actionKind = "ah",
			}
		end
	end

	-- Add next top quest upgrades (skipping hero)
	local addedQ = 0
	for _, q in ipairs(questList) do
		if (not hero or q.itemID ~= hero.itemID) and addedQ < 3 then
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
				questID = q.questID,
				navTarget = q.navTarget,
				priority = q.priority,
				actionKind = "nav",
			}
		end
	end

	-- Add #1 missing enchant (non-skip)
	for _, e in ipairs(enchantReport.items) do
		if e.status == "missing" or e.status == "upgrade" then
			topActions[#topActions + 1] = {
				id = "enchant_" .. tostring(e.slotID),
				kind = "enchant",
				accent = "amber",
				title = string.format("%s附魔 · 【%s】（%s）", e.slotLabel, e.recShort or e.recName, e.curEnchantName),
				sub = string.format("%s · %s%s", e.tierLabel, e.recEffect or "",
					e.matCost and (" · 材料约 " .. ns.Compat.FormatMoneyPlain(e.matCost)) or ""),
				badgeTop = "补缺口",
				badgeSub = "附魔提升",
				slotID = e.slotID,
				priority = 42 + (e.tier or 1) * 5,
				actionKind = "tab_enchant",
			}
			break
		end
	end

	-- Add #1 missing high-priority camp item (e.g. Cozy Sleeping Bag or Basic Campfire)
	for _, cp in ipairs(campReport.missingHighPriority or {}) do
		topActions[#topActions + 1] = {
			id = "camp_" .. cp.id,
			kind = "camp",
			accent = "jade",
			title = "露营 · " .. cp.name,
			sub = cp.note or cp.statusText,
			badgeTop = "必拿增益",
			badgeSub = "露营体系",
			navTarget = cp.navTarget,
			itemID = cp.itemID,
			priority = (cp.id == "sleeping_bag") and 88 or 55,
			actionKind = cp.actionKind or "tab_camp",
			profKey = cp.profKey,
		}
		break
	end

	-- Add #1 missing food / consumable buff
	for _, fd in ipairs(consumableReport.items) do
		if fd.status ~= "ok" then
			topActions[#topActions + 1] = {
				id = "food_" .. fd.id,
				kind = "food",
				accent = "amber",
				title = string.format("%s · 【%s】", fd.category, fd.name),
				sub = fd.statusText .. " · " .. (fd.costNote or fd.effect),
				badgeTop = "缺Buff",
				badgeSub = fd.category,
				itemID = fd.itemID,
				priority = 32,
				actionKind = fd.preferCraft and "open_prof" or "ah",
				profKey = fd.profKey,
			}
			break
		end
	end

	table.sort(topActions, function(a, b)
		return (a.priority or 0) > (b.priority or 0)
	end)

	-- 3. Build Discreet Idle HintBanner Items (strictly max 2 ultra-high-value rows!)
	local hintItems = {}
	if hero and (hero.milestone or hero.gainPct >= 20 or hero.isEmptySlot) then
		hintItems[#hintItems + 1] = {
			key = "hero_" .. tostring(hero.itemID),
			tag = hero.slotName,
			text = (hero.kind == "quest")
				and string.format("可取任务神装 |cff42D4C4%s|r |cff58C98F+%d%%|r", hero.itemName, hero.gainPct)
				or string.format("AH 性价比装绑 |cffF2AA61%s|r |cff58C98F+%d%%|r", hero.itemName, hero.gainPct),
			actionLabel = (hero.kind == "quest") and "去获取" or "去拍卖行",
			navTarget = hero.navTarget,
			actionKind = (hero.kind == "quest") and "nav" or "ah",
			itemID = hero.itemID,
		}
	end
	for _, cp in ipairs(campReport.missingHighPriority or {}) do
		if #hintItems < 2 then
			hintItems[#hintItems + 1] = {
				key = "camp_" .. cp.id,
				tag = "露营",
				text = (cp.id == "sleeping_bag")
					and "尚未拥有 |cff42D4C4舒适的睡袋|r（+双倍经验/12格包）"
					or string.format("尚未携带 |cff42D4C4%s|r", cp.name),
				actionLabel = "去获取",
				navTarget = cp.navTarget,
				actionKind = cp.actionKind or "tab_camp",
				profKey = cp.profKey,
				itemID = cp.itemID,
			}
		end
	end
	if #hintItems < 2 and enchantReport.missingCount > 0 then
		for _, e in ipairs(enchantReport.items) do
			if e.status == "missing" and e.tier >= 2 then
				hintItems[#hintItems + 1] = {
					key = "ench_" .. tostring(e.slotID),
					tag = "附魔",
					text = string.format("%s可补 |cffF2AA61%s|r（%s）", e.slotLabel, e.recShort, e.recEffect),
					actionLabel = "去查看",
					actionKind = "tab_enchant",
				}
				break
			end
		end
	end

	local totalHighValue = (hero and 1 or 0) + #topActions

	lastReport = {
		snapshot = snapshot,
		quests = questList,
		coveredSlots = coveredSlots,
		ah = ahReport,
		enchants = enchantReport,
		consumables = consumableReport,
		camp = campReport,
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

	-- Persist current character's BOE/enchant-mat/consumable watchlist into account-level sharedWatchlist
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
