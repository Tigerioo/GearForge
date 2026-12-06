-- GearForge Engine/CampAdvisor.lua
-- WoW: Forever 1.60.1 Exclusive Camping / Sleeping Bag / Tent / Campfire / 10 Profession Facilities Auditor.
-- Checks bag + bank ownership, 1-hour Camp Benefits aura (spell:1229741), Sleeping Bag quest chain (211527),
-- 3-tier Campfire kits & blueprints (279981/279961/279974), Tents (279978/288185), and player's learned
-- profession camp facilities with 1-click navigation to Westfall/Barrens or Camping 101 quest NPCs.

local _, ns = ...

local CampAdvisor = {}
ns.CampAdvisor = CampAdvisor

local ipairs = ipairs

function CampAdvisor.Audit(snapshot, opts)
	local B = ns.CampBuffs
	if not B then return { items = {}, doneCount = 0, totalCount = 0, missingHighPriority = {} } end

	local C = ns.Compat
	local level = snapshot.level or 1
	local faction = snapshot.faction or "Alliance"
	local profs = snapshot.professions or {}

	local getCount = (opts and opts.getItemCountFn) or function(iid)
		local _, total = C.GetItemCounts(iid, true)
		return total
	end
	local isQuestDone = (opts and opts.isQuestDoneFn) or C.IsQuestCompleted
	local hasAura = (opts and opts.hasAuraFn) or C.HasAuraBySpellID

	local checks = {}
	local doneCount = 0
	local totalCount = 0
	local highMissing = {}

	local function addCheck(entry)
		totalCount = totalCount + 1
		if entry.owned then doneCount = doneCount + 1 end
		checks[#checks + 1] = entry
		if not entry.owned and entry.highPriority then
			highMissing[#highMissing + 1] = entry
		end
	end

	-- 1. Campfire Kit Tier Audit (Basic 279981 -> Intermediate 279961 -> Advanced 279974)
	local ownedFireTier = 0
	local ownedFireName = nil
	for _, cf in ipairs(B.Campfires or {}) do
		if getCount(cf.itemID) > 0 then
			if cf.tier > ownedFireTier then
				ownedFireTier = cf.tier
				ownedFireName = cf.name
			end
		end
	end

	local basicCF = B.Campfires[1]
	addCheck({
		id = "campfire_basic",
		category = "campfire",
		itemID = basicCF.itemID,
		name = basicCF.name .. " (#" .. basicCF.itemID .. ")",
		owned = ownedFireTier >= 1,
		statusText = ownedFireTier >= 1 and ("已拥有" .. (ownedFireTier > 1 and (" · " .. ownedFireName) or "")) or "未携带",
		actionLabel = "打开烹饪制作",
		actionKind = "open_prof",
		profKey = "cooking",
		note = basicCF.note,
		highPriority = true,
	})

	-- Check next blueprint upgrade if player meets level gate
	local nextFire = (level >= 40 and ownedFireTier < 3) and B.Campfires[3]
		or (level >= 20 and ownedFireTier < 2) and B.Campfires[2]
		or nil
	if nextFire then
		local hasBP = nextFire.blueprintID > 0 and getCount(nextFire.blueprintID) > 0
		addCheck({
			id = "campfire_upgrade_" .. nextFire.tier,
			category = "campfire",
			itemID = nextFire.blueprintID > 0 and nextFire.blueprintID or nextFire.itemID,
			name = nextFire.blueprintName ~= "" and (nextFire.blueprintName .. " (#" .. nextFire.blueprintID .. ")") or nextFire.name,
			owned = false,
			statusText = hasBP and "已有蓝图待学习" or "营地增益升级",
			actionLabel = hasBP and "打开烹饪" or "去拍卖行查蓝图",
			actionKind = hasBP and "open_prof" or "ah",
			profKey = "cooking",
			note = nextFire.note,
			highPriority = false,
		})
	end

	-- 2. Tents (Camp Tent 279978 / Adventurer's Tent 288185)
	local hasBasicTent = getCount(279978) > 0
	local hasAdvTent = getCount(288185) > 0
	local tent1 = B.Tents[1]
	local lwQ = tent1 and tent1.quests and (tent1.quests[faction] or tent1.quests.Neutral) or nil
	local tentLoc = nil
	if lwQ and lwQ.mapID and lwQ.mapID > 0 then
		local tz = C.GetMapName(lwQ.mapID) or ""
		tentLoc = {
			mapID = lwQ.mapID, zoneName = tz, x = lwQ.x, y = lwQ.y,
			npcName = lwQ.npcName or "",
			title = "露营基础：制皮（营地帐篷）",
			subtitle = tz .. " · " .. (lwQ.npcName or ""),
			kind = "camp", questID = lwQ.questID, itemID = 279978,
		}
	end
	addCheck({
		id = "tent",
		category = "tent",
		itemID = hasAdvTent and 288185 or 279978,
		name = hasAdvTent and "冒险者帐篷 (#288185)" or "营地帐篷 (#279978)",
		owned = hasBasicTent or hasAdvTent,
		statusText = hasAdvTent and "已拥有进阶帐篷" or (hasBasicTent and "已拥有" or "尚未携带"),
		actionLabel = (profs.leatherworking and tentLoc) and "查看配方坐标" or "去拍卖行购买",
		actionKind = (profs.leatherworking and tentLoc) and "info" or "ah",
		location = tentLoc,
		note = tent1 and tent1.note or "营地双倍休息与营火协同帐篷",
		highPriority = (level >= 10),
	})

	-- 3. Cozy Sleeping Bag (211527) — triggers at Lv.14+
	local sb = B.SleepingBag
	local hasBag = getCount(sb.itemID) > 0 or isQuestDone(sb.finalQuestID)
	if level >= sb.minLevel or hasBag then
		local chain = (sb.chains and sb.chains[faction]) or sb.chains.Alliance
		local nextStep = chain[1]
		local stepIdx = 1
		for i, st in ipairs(chain) do
			if not isQuestDone(st.questID) then
				nextStep = st
				stepIdx = i
				break
			end
		end
		local zoneName = nextStep and C.GetMapName(nextStep.mapID) or "西部荒野"
		local bagLoc = nextStep and {
			mapID = nextStep.mapID,
			zoneName = zoneName,
			x = nextStep.x,
			y = nextStep.y,
			title = string.format("睡袋任务(%d/%d)：%s", stepIdx, #chain, nextStep.title),
			subtitle = zoneName .. " · " .. (nextStep.note or ""),
			kind = "camp",
			questID = nextStep.questID,
			itemID = sb.itemID,
		} or nil

		addCheck({
			id = "sleeping_bag",
			category = "sleeping_bag",
			itemID = sb.itemID,
			name = string.format("%s (#%d · 14级+任务链)", sb.name, sb.itemID),
			owned = hasBag,
			statusText = hasBag and "已拥有" or string.format("进度 %d/%d · 起点%s", stepIdx - 1, #chain, zoneName),
			actionLabel = "查看任务坐标 (" .. zoneName .. ")",
			actionKind = "info",
			location = bagLoc,
			note = sb.note,
			highPriority = true,
			chainSteps = chain,
			currentStepIdx = stepIdx,
		})
	end

	-- 4. 1-Hour Camp Benefits Buff (Spell 1229741)
	local buffActive = hasAura(B.BuffSpellID)
	if ownedFireTier >= 1 then
		addCheck({
			id = "camp_buff",
			category = "buff",
			itemID = basicCF.itemID,
			spellID = B.BuffSpellID,
			name = "1小时营地增益 Buff (#1229741)",
			owned = buffActive,
			statusText = buffActive and "增益激活中" or "当前无营地Buff",
			actionLabel = "原地生火坐1分钟",
			actionKind = "tip",
			note = "背包已有营火工具包，脱战原地生火并静坐约1分钟即可获得1小时营地增益。",
			highPriority = false,
		})
	end

	-- 5. Learned Profession Camp Facilities (out of the 10 Forever facilities)
	for _, fac in ipairs(B.Facilities or {}) do
		if profs[fac.profKey] then
			local owned = getCount(fac.itemID) > 0
			local qInfo = fac.quests and (fac.quests[faction] or fac.quests.Neutral) or nil
			local qZone = qInfo and qInfo.mapID and qInfo.mapID > 0 and C.GetMapName(qInfo.mapID) or ""
			local facLoc = (qInfo and qInfo.mapID and qInfo.mapID > 0) and {
				mapID = qInfo.mapID,
				zoneName = qZone,
				x = qInfo.x,
				y = qInfo.y,
				npcName = qInfo.npcName or "",
				title = qInfo.name or ("露营基础：" .. fac.profName),
				subtitle = string.format("%s · %s（%s）", qZone, qInfo.npcName or "", fac.name),
				kind = "camp",
				questID = qInfo.questID,
				itemID = fac.itemID,
			} or nil

			addCheck({
				id = "facility_" .. fac.profKey,
				category = "facility",
				itemID = fac.itemID,
				profKey = fac.profKey,
				name = string.format("%s (#%d · %s露营设施)", fac.name, fac.itemID, fac.profName),
				owned = owned,
				statusText = owned and "已拥有" or ("需" .. fac.profName .. " " .. tostring(fac.reqSkill)),
				actionLabel = facLoc and "查看任务坐标" or "打开专业",
				actionKind = facLoc and "info" or "open_prof",
				location = facLoc,
				note = fac.effect .. (qZone ~= "" and (" · 任务起点：" .. qZone) or ""),
				highPriority = false,
			})
		end
	end

	return {
		items = checks,
		doneCount = doneCount,
		totalCount = totalCount,
		buffActive = buffActive,
		hasSleepingBag = hasBag,
		ownedFireTier = ownedFireTier,
		missingHighPriority = highMissing,
	}
end
