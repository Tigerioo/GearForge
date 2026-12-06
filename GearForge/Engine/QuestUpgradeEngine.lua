-- GearForge Engine/QuestUpgradeEngine.lua
-- Evaluates all 1,000+ WoW: Forever 1.60.1 gear-reward quests against current equipment.
-- Resolves prerequisite quest chains recursively to navigate straight to the earliest uncompleted step,
-- matches faction-specific multi-starters (e.g., Warrior trainers for Whirlwind Axe chain),
-- and highlights curated milestone quests (Whirlwind Axe, Thrash Blade, Bonebiter, Mark of the Chosen, etc.).

local _, ns = ...

local QuestUpgradeEngine = {}
ns.QuestUpgradeEngine = QuestUpgradeEngine

local pairs, ipairs, floor = pairs, ipairs, math.floor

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

-- Pick the best starter NPC/Object matching player faction & continent
local function pickStarter(qRec, faction, playerMapID)
	local npcCoords = ns.NpcCoords or {}
	local zones = ns.Zones
	local candidates = qRec.startNpcs
	if type(candidates) == "table" and #candidates > 1 then
		local pCont = playerMapID and zones and zones.GetContinent(playerMapID) or nil
		local bestID, bestRec, bestScore = nil, nil, math.huge
		for _, sid in ipairs(candidates) do
			local nc = npcCoords[sid]
			if nc and nc.mapID and nc.mapID > 0 then
				local z = zones and zones.Get(nc.mapID)
				if not z or not z.faction or z.faction == faction then
					local sc = 100
					if playerMapID and nc.mapID == playerMapID then sc = 1
					elseif pCont and z and z.cont == pCont then sc = 20
					elseif z and z.city then sc = 40 end
					if sc < bestScore then
						bestScore, bestID, bestRec = sc, sid, nc
					end
				end
			end
		end
		if bestRec then
			return bestID, bestRec.name, bestRec.mapID, bestRec.x, bestRec.y
		end
	end

	local sid = qRec.startNpc or 0
	local nc = sid ~= 0 and npcCoords[sid] or nil
	if nc and nc.mapID and nc.mapID > 0 then
		return sid, nc.name, nc.mapID, nc.x, nc.y
	end
	return sid, (nc and nc.name) or "", qRec.mapID or 0, qRec.x or 0, qRec.y or 0
end

-- Recursively walk prerequisite chain to find the earliest uncompleted step
function QuestUpgradeEngine.ResolveChainStart(questID, faction, playerMapID, isCompletedFn)
	local qMap = ns.QuestUpgrades or {}
	local pMap = ns.QuestPrereqs or {}
	local checkDone = isCompletedFn or (ns.Compat and ns.Compat.IsQuestCompleted) or function() return false end

	local chain = {}
	local curID = questID
	local seen = {}
	while curID and not seen[curID] and #chain < 8 do
		seen[curID] = true
		local rec = qMap[curID] or pMap[curID]
		if not rec then break end
		chain[#chain + 1] = { questID = curID, rec = rec, done = checkDone(curID) }
		-- Pick first uncompleted prereq (or first prereq to build full display chain)
		local nextPre = nil
		if type(rec.pre) == "table" then
			for _, pq in ipairs(rec.pre) do
				local pr = qMap[pq] or pMap[pq]
				if pr and matchesSide(pr.side, faction) then
					nextPre = pq
					if not checkDone(pq) then break end
				end
			end
		end
		curID = nextPre
	end

	-- Reverse chain so index 1 is the earliest step and #chain is the final reward quest
	local ordered = {}
	for i = #chain, 1, -1 do
		ordered[#ordered + 1] = chain[i]
	end

	-- Earliest uncompleted step is our navigation target
	local activeStep = ordered[#ordered]
	local remaining = 0
	for _, st in ipairs(ordered) do
		if not st.done then
			if remaining == 0 then activeStep = st end
			remaining = remaining + 1
		end
	end

	local npcID, npcName, mapID, x, y = pickStarter(activeStep.rec, faction, playerMapID)
	local namesList = {}
	for _, st in ipairs(ordered) do
		namesList[#namesList + 1] = {
			questID = st.questID,
			name = st.rec.name,
			done = st.done,
		}
	end

	return {
		stepQuestID = activeStep.questID,
		stepQuestName = activeStep.rec.name,
		npcID = npcID,
		npcName = npcName,
		mapID = mapID,
		x = x,
		y = y,
		totalSteps = #ordered,
		remainingSteps = remaining,
		chain = namesList,
	}
end

function QuestUpgradeEngine.Scan(snapshot, opts)
	local quests = ns.QuestUpgrades or {}
	local items = ns.Items or {}
	local milestones = ns.Milestones or {}
	local C = ns.Compat
	local isCompletedFn = (opts and opts.isCompletedFn) or (C and C.IsQuestCompleted) or function() return false end
	local playerMapID = (opts and opts.playerMapID) or (C and C.GetPlayerMapPosition and C.GetPlayerMapPosition()) or nil

	local level = snapshot.level or 1
	local faction = snapshot.faction or "Alliance"
	local classBit = snapshot.classBit or 1
	local minGainPct = (opts and opts.minGainPct) or 15

	local results = {}
	local coveredSlots = {} -- [slotID] = best upcoming/current free quest upgrade (including within +2 levels)

	for qid, q in pairs(quests) do
		if matchesSide(q.side, faction)
			and (not q.reqClass or q.reqClass == 0 or bitAnd(q.reqClass, classBit) ~= 0)
			and not isCompletedFn(qid)
		then
			local reqLv = q.req or 0
			local qLv = q.lvl or reqLv
			-- Check both immediately acceptable (level >= reqLv) AND near-upcoming (within +2 levels for AH conflict guard)
			local acceptableNow = (level >= reqLv) and (qLv <= level + 11)
			local nearUpcoming = (reqLv > level) and (reqLv <= level + 2) and (qLv <= level + 12)

			if acceptableNow or nearUpcoming then
				local bestEval, bestItemID, bestMs = nil, nil, nil
				for _, iid in ipairs(q.rewards or {}) do
					local it = items[iid]
					if it then
						local ev = ns.StatScorer.EvaluateCandidate(iid, it, snapshot)
						if ev then
							local ms = milestones[iid]
							local scoreKey = ev.delta + (ms and 40 or 0)
							if not bestEval or scoreKey > (bestEval.delta + (bestMs and 40 or 0)) then
								bestEval, bestItemID, bestMs = ev, iid, ms
							end
						end
					end
				end

				if bestEval then
					local qualifies = bestEval.isEmptySlot or (bestEval.gainPct >= minGainPct) or (bestMs ~= nil and bestEval.gainPct >= 8)
					if qualifies then
						-- Track covered slots for AHUpgradeScanner anti-waste guard (solo or milestone quests ONLY — NEVER 40-man raid token quests!)
						if not q.raid and (not q.dungeon or bestMs) then
							local prevCov = coveredSlots[bestEval.slotID]
							if not prevCov or bestEval.gainPct > prevCov.gainPct then
								coveredSlots[bestEval.slotID] = {
									questID = qid,
									questName = q.name,
									itemID = bestItemID,
									itemName = bestEval.item.name,
									gainPct = bestEval.gainPct,
									reqLv = reqLv,
									isMilestone = bestMs ~= nil,
								}
							end
						end

						if acceptableNow then
							local nav = QuestUpgradeEngine.ResolveChainStart(qid, faction, playerMapID, isCompletedFn)
							local msBonus = bestMs and 0.90 or 0
							local isRaidQ = (q.raid == true)
							local soloMult = isRaidQ and 0.55 or ((not q.dungeon) and 1.25 or 0.90)
							local weapMult = (bestEval.slotID == 16 or (snapshot.classFile == "HUNTER" and bestEval.slotID == 18)) and 1.28 or 1.0
							local emptyBoost = bestEval.isEmptySlot and 10 or 0
							local priority = (bestEval.gainPct + emptyBoost) * (1 + msBonus) * soloMult * weapMult

							local zoneName = (nav.mapID and nav.mapID > 0 and C.GetMapName(nav.mapID)) or "任务区"
							local isSolo = (not isRaidQ) and ((bestMs and bestMs.solo ~= nil) and bestMs.solo or (not q.dungeon))

							results[#results + 1] = {
								kind = "quest",
								questID = qid,
								questName = q.name,
								questLvl = qLv,
								reqLv = reqLv,
								raid = isRaidQ,
								dungeon = (not isRaidQ) and (not isSolo),
								solo = isSolo,
								itemID = bestItemID,
								itemName = bestEval.item.name,
								quality = bestEval.item.q or 2,
								ilvl = bestEval.item.ilvl or 0,
								slotID = bestEval.slotID,
								slotName = bestEval.slotName,
								curItem = bestEval.curItem,
								curScore = bestEval.curScore,
								newScore = bestEval.newScore,
								delta = bestEval.delta,
								gainPct = bestEval.gainPct,
								isEmptySlot = bestEval.isEmptySlot,
								replacesBothHands = bestEval.replacesBothHands,
								milestone = bestMs,
								keepUntil = bestMs and bestMs.keepUntil or nil,
								note = bestMs and bestMs.note or (isRaidQ
									and string.format("团本兑换任务【%s】· %s", q.name, zoneName)
									or string.format("任务【%s】奖励 · %s可接", q.name, zoneName)),
								tag = bestMs and bestMs.tag or (isRaidQ and "团本任务" or (isSolo and "单人任务奖励" or "副本任务奖励")),
								priority = floor(priority * 10 + 0.5) / 10,
								nav = nav,
								zoneName = zoneName,
								location = (nav.mapID and nav.mapID > 0) and {
									mapID = nav.mapID,
									zoneName = zoneName,
									x = nav.x,
									y = nav.y,
									npcName = nav.npcName or "",
									title = (nav.stepQuestID ~= qid and ("前置：" .. nav.stepQuestName) or ("任务：" .. q.name)),
									subtitle = string.format("%s · %s（%s）", zoneName, nav.npcName ~= "" and nav.npcName or "起始点", bestEval.item.name),
									kind = "quest",
									questID = nav.stepQuestID,
									itemID = bestItemID,
								} or nil,
							}
						end
					end
				end
			end
		end
	end

	table.sort(results, function(a, b)
		if a.priority ~= b.priority then return a.priority > b.priority end
		if a.gainPct ~= b.gainPct then return a.gainPct > b.gainPct end
		return a.itemID < b.itemID
	end)

	-- Deduplicate: keep at most 2 top quest recommendations per slot (best overall + best solo if top is dungeon)
	local deduped = {}
	local slotCount = {}
	for _, r in ipairs(results) do
		local c = slotCount[r.slotID] or 0
		if c < 2 then
			deduped[#deduped + 1] = r
			slotCount[r.slotID] = c + 1
		end
	end

	return deduped, coveredSlots
end
