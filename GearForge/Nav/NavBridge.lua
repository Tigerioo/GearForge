-- GearForge Nav/NavBridge.lua
-- Explicit Opt-In Navigator (charDB.navActive = false by default) + Multi-Modal Step-by-Step Route Planner!
-- Combines real Azeroth & Forever 1.60.1 transport networks:
--   * Hearthstone / Shaman Astral Recall (when ready & genuinely faster)
--   * Mage / Druid Class Teleports (when learned + reagent in bags)
--   * Multi-Hop Flight Masters (67 Forever nodes, 288 connections, auto-learns known nodes on TAXIMAP_OPENED)
--   * Boats, Zeppelins, Forever Airships & Deeprun Tram (15 lines)
--   * Walk-in Portals (Darnassus <-> Rut'theran)
--   * Local Road Pathfinding via Polestar_NavEngine (FindCoarse + Find ONLY on the active walking leg!)
-- Auto-advances step-by-step as you board flights, ride ships/trams, hearth, or reach each waypoint.

local _, ns = ...

local NavBridge = {}
ns.NavBridge = NavBridge

local Navigator = {}
ns.Navigator = Navigator

local pairs, ipairs, sqrt, floor, max = pairs, ipairs, math.sqrt, math.floor, math.max

local state = {
	target = nil,        -- Final destination { mapID, x, y, title, subtitle, kind, questID, itemID }
	steps = {},          -- Planned multi-step itinerary: array of step tables
	stepIndex = 1,       -- Current active step index (1..#steps)
	totalEstSec = 0,     -- Estimated total travel duration across all steps
	routeSummary = "",   -- Compact route overview e.g. "藏宝海湾[飞] -> 南海镇 -> 血色修道院"
	continent = nil,     -- Continent of current active walking leg
	points = {},         -- World points of current active walking leg
	isRoadPath = false,
	yards = nil,
	activeJob = nil,
	coarseJob = nil,
	lastKey = nil,
	lastLegKey = nil,
	lastQueryAt = 0,
	lastStartX = nil,
	lastStartY = nil,
}

---------------------------------------------------------------------------
-- 1. Transport Graph & Multi-Modal Dijkstra Route Planner
---------------------------------------------------------------------------

local KIND_LABEL = {
	hearth         = "炉石",
	teleport       = "传送",
	goto_flight    = "跑向飞行点",
	flight         = "乘飞行",
	goto_boat      = "前往码头",
	boat           = "乘船",
	goto_zeppelin  = "前往飞艇塔",
	zeppelin       = "乘飞艇",
	goto_airship   = "前往空港",
	airship        = "乘飞空艇",
	goto_tram      = "前往地铁站",
	tram           = "乘矿道地铁",
	goto_portal    = "前往传送门",
	portal         = "过传送门",
	walk           = "道路前往",
}
NavBridge.KIND_LABEL = KIND_LABEL

local function euclid(x1, y1, x2, y2)
	local dx, dy = x2 - x1, y2 - y1
	return sqrt(dx * dx + dy * dy)
end

-- Minimum safe zone level for high-level taxi hubs (avoid routing a Lv.33 player into Lv.55 Plaguelands!)
local ZONE_SAFE_MIN_LV = {
	[1422] = 48, -- 西瘟疫之地 (冰风岗)
	[1423] = 52, -- 东瘟疫之地 (圣光之愿)
	[1425] = 43, -- 辛特兰 (鹰巢山/恶齿村)
	[1427] = 43, -- 灼热峡谷 (瑟银哨塔)
	[1428] = 48, -- 燃烧平原 (摩根的岗哨/烈焰峰)
	[1419] = 44, -- 诅咒之地 (守望堡)
	[1448] = 46, -- 费伍德森林
	[1449] = 47, -- 安戈洛环形山
	[1451] = 53, -- 希利苏斯
	[1452] = 52, -- 冬泉谷
	[2482] = 55, -- 海加尔山
}

-- Check if walking straight between two points on the same continent crosses an impassable ocean/cliff barrier
local function isWalkBlocked(c, x1, y1, x2, y2)
	if c == 1 then
		-- Teldrassil (wx > 8350) is separated from Darkshore mainland by sea; must take Auberdine <-> Rut'theran boat!
		local t1 = (x1 > 8350)
		local t2 = (x2 > 8350)
		if t1 ~= t2 then return true end
		-- Rut'theran Village dock (wx < 9080) is at the base of Teldrassil cliff; must use Darnassus portal!
		if t1 and t2 then
			local r1 = (x1 < 9080)
			local r2 = (x2 < 9080)
			if r1 ~= r2 then return true end
		end
	elseif c == 0 then
		-- Ironforge / Dun Morogh mountain wall directly south of Menethil Harbor / Wetlands!
		-- You cannot walk north over the cliff between Dun Morogh (wx < -4450) and Wetlands (wx > -4250) west of Loch Modan tunnel (wy > -2200).
		local inDun1 = (x1 < -4450 and x1 > -6200 and y1 > -2100)
		local inWet2 = (x2 > -4250 and x2 < -2100 and y2 > -2100)
		local inDun2 = (x2 < -4450 and x2 > -6200 and y2 > -2100)
		local inWet1 = (x1 > -4250 and x1 < -2100 and y1 > -2100)
		if (inDun1 and inWet2) or (inDun2 and inWet1) then return true end
	end
	return false
end

local function estimateWalkSec(dist, walkSpeed)
	if dist <= 1 then return 0 end
	local winding = (dist > 3500 and 1.65) or (dist > 1400 and 1.42) or 1.22
	return (dist * winding) / walkSpeed
end

local function formatDuration(sec)
	sec = floor((sec or 0) + 0.5)
	if sec < 60 then return tostring(max(5, sec)) .. "秒" end
	local m = floor(sec / 60)
	local s = sec % 60
	if s < 10 then return string.format("%d分", m) end
	return string.format("%d分%02d秒", m, s)
end
NavBridge.FormatDuration = formatDuration

local function transportKindZh(kind)
	if kind == "boat" then return "乘船"
	elseif kind == "zeppelin" then return "乘飞艇"
	elseif kind == "airship" then return "乘飞空艇"
	elseif kind == "tram" then return "乘矿道地铁"
	end
	return "乘交通"
end

-- Plans optimal multi-step itinerary from startPos -> target.
-- startPos = { c, wx, wy, mapID, x, y }
-- opts (optional overrides for unit testing): { faction, level, classFile, bindLoc, hearthReady, knownSpells, knownFlights, hasRune }
function NavBridge.PlanJourney(startPos, target, opts)
	opts = opts or {}
	local Z = ns.Zones
	local C = ns.Compat
	if not (Z and target and Z.IsWaypoint(target.mapID, target.x, target.y)) then
		return {}, 0, ""
	end

	local tc, twx, twy = target.c, target.wx, target.wy
	if not (tc and twx and twy) then
		tc, twx, twy = C.MapToWorld(target.mapID, target.x, target.y)
	end
	if not (startPos and startPos.c and startPos.wx and startPos.wy and tc and twx and twy) then
		local zName = C.GetMapName(target.mapID)
		local fallbackStep = {
			pendingPosition = true,
			kind = "walk",
			tag = "目标点",
			title = "前往" .. (target.title or zName),
			detail = string.format("%s (%.1f, %.1f)", zName, target.x, target.y),
			shortLabel = target.title or zName,
			mapID = target.mapID,
			x = target.x,
			y = target.y,
			c = tc,
			wx = twx,
			wy = twy,
			estSec = 0,
			isFinal = true,
		}
		return { fallbackStep }, 0, fallbackStep.shortLabel
	end

	local faction = opts.faction or (C and C.GetPlayerFaction and C.GetPlayerFaction()) or "Alliance"
	local level = opts.level or (C and C.GetPlayerLevel and C.GetPlayerLevel()) or 1
	local classFile = opts.classFile or (C and C.GetPlayerClass and C.GetPlayerClass()) or "WARRIOR"
	local walkSpeed = (level >= 60 and 11.0) or (level >= 40 and 9.2) or 7.0
	local flightNoun = (faction == "Horde") and "双足飞龙" or "狮鹫"

	local _, charDB = ns.GetDB()
	local knownFlights = opts.knownFlights or (charDB and charDB.knownFlights)
	local hasKnownTable = (type(knownFlights) == "table" and next(knownFlights) ~= nil)
	-- With records, only suggest a flight if both ends of every hop are
	-- confirmed. Before the first taxi map, offer a clearly tentative route.
	local tentativeFlights = not hasKnownTable and not opts.confirmedFlightsOnly
	local function known(nid, name)
		if not hasKnownTable then return false end
		if knownFlights[nid] ~= nil then return knownFlights[nid] == true end
		return knownFlights[name] == true
	end

	-- Short local walk shortcut: same continent, unblocked, <= 950 yd -> just walk directly on road!
	if startPos.c == tc and not isWalkBlocked(tc, startPos.wx, startPos.wy, twx, twy) then
		local directD = euclid(startPos.wx, startPos.wy, twx, twy)
		if directD <= 950 then
			local sec = estimateWalkSec(directD, walkSpeed)
			local zName = C.GetMapName(target.mapID)
			local s = {
				kind = "walk",
				tag = "道路前往",
				title = "前往：" .. (target.title or zName),
				detail = string.format("%s (%.1f, %.1f) · 约 %s", zName, target.x, target.y, formatDuration(sec)),
				shortLabel = target.title or zName,
				mapID = target.mapID,
				x = target.x,
				y = target.y,
				c = tc,
				wx = twx,
				wy = twy,
				estSec = sec,
				isFinal = true,
			}
			return { s }, sec, s.shortLabel
		end
	end

	-- Build Graph Nodes
	local nodes = {}
	local adj = {}
	local function addNode(id, info)
		nodes[id] = info
		adj[id] = adj[id] or {}
	end
	local function addEdge(u, v, cost, kind, meta)
		if not (nodes[u] and nodes[v]) then return end
		adj[u][#adj[u] + 1] = { to = v, cost = cost, kind = kind, meta = meta }
	end

	addNode("START", { c = startPos.c, wx = startPos.wx, wy = startPos.wy, mapID = startPos.mapID or 0, x = startPos.x or 50, y = startPos.y or 50, name = "当前位置" })
	addNode("GOAL", { c = tc, wx = twx, wy = twy, mapID = target.mapID, x = target.x, y = target.y, name = target.title or C.GetMapName(target.mapID) })

	local transitList = {} -- all non-START/GOAL spatial nodes for walking connectors

	-- A. Flight Master Nodes
	for nid, tn in pairs(Z.TaxiNodes or {}) do
		local facOk = Z.MatchesFaction(tn.faction, faction)
		local clsOk = (not tn.cls) or (tn.cls == classFile)
		if facOk and clsOk then
			-- Skip unsafe high-level zone flight masters unless player is close in level, has it discovered, or target is in that zone!
			local zMinLv = ZONE_SAFE_MIN_LV[tn.mapID] or 1
			local isKnown = known(nid, tn.name)
			local safeForLv = (level + 8 >= zMinLv) or isKnown or (target.mapID == tn.mapID)
			if safeForLv and (isKnown or tentativeFlights) then
				local id = "taxi_" .. tostring(nid)
				addNode(id, { c = tn.c, wx = tn.wx, wy = tn.wy, mapID = tn.mapID, x = tn.x, y = tn.y, name = tn.name, nodeType = "taxi", taxiID = nid })
				transitList[#transitList + 1] = id
			end
		end
	end
	for srcID, edges in pairs(Z.FlightEdges or {}) do
		local u = "taxi_" .. tostring(srcID)
		if nodes[u] then
			for _, e in ipairs(edges) do
				local v = "taxi_" .. tostring(e[1])
				if nodes[v] then
					-- Real Classic/Forever taxi flight speed ~36 yd/s; no mid-flight dismount/boarding delay!
					local flySec = (e[2] / 36.0) + 1.5
					addEdge(u, v, flySec, "flight", { yards = e[2] })
				end
			end
		end
	end

	-- B. Boats, Zeppelins, Forever Airships & Deeprun Tram
	for _, tr in ipairs(Z.Transports or {}) do
		if Z.MatchesFaction(tr.faction, faction) then
			local idA = "tr_" .. tr.id .. "_a"
			local idB = "tr_" .. tr.id .. "_b"
			addNode(idA, { c = tr.a.c, wx = tr.a.wx, wy = tr.a.wy, mapID = tr.a.mapID, x = tr.a.x, y = tr.a.y, name = tr.a.name, nodeType = tr.kind })
			addNode(idB, { c = tr.b.c, wx = tr.b.wx, wy = tr.b.wy, mapID = tr.b.mapID, x = tr.b.x, y = tr.b.y, name = tr.b.name, nodeType = tr.kind })
			transitList[#transitList + 1] = idA
			transitList[#transitList + 1] = idB
			-- Include realistic loading-screen / boarding friction so multi-hop direct flights aren't awkwardly broken up by Tram!
			local transferBias = (tr.kind == "tram") and 45 or 18
			addEdge(idA, idB, (tr.ab or 90) + (tr.waitA or 120) * 0.42 + transferBias, tr.kind, { id = tr.id })
			addEdge(idB, idA, (tr.ba or 90) + (tr.waitB or 120) * 0.42 + transferBias, tr.kind, { id = tr.id })
		end
	end

	-- C. Walk-in Portals (Darnassus <-> Rut'theran)
	for _, pt in ipairs(Z.Portals or {}) do
		local idA = "pt_" .. pt.id .. "_a"
		local idB = "pt_" .. pt.id .. "_b"
		addNode(idA, { c = pt.a.c, wx = pt.a.wx, wy = pt.a.wy, mapID = pt.a.mapID, x = pt.a.x, y = pt.a.y, name = pt.a.name, nodeType = "portal" })
		addNode(idB, { c = pt.b.c, wx = pt.b.wx, wy = pt.b.wy, mapID = pt.b.mapID, x = pt.b.x, y = pt.b.y, name = pt.b.name, nodeType = "portal" })
		transitList[#transitList + 1] = idA
		transitList[#transitList + 1] = idB
		addEdge(idA, idB, pt.sec or 8, "portal", { id = pt.id })
	end

	-- D. Hearthstone / Astral Recall (when ready & bound to a known inn!)
	local hearthReady, hearthLabel
	if opts.hearthReady ~= nil then
		hearthReady = opts.hearthReady
		hearthLabel = opts.hearthLabel or "炉石"
	else
		local rdy, _, lbl = C.GetHearthstoneStatus()
		hearthReady, hearthLabel = rdy, lbl
	end
	local bindLoc = opts.bindLoc or (C and C.GetBindLocation and C.GetBindLocation())
	if hearthReady and bindLoc then
		local inn = Z.FindInnByBindName(bindLoc)
		if inn then
			addNode("HEARTH", { c = inn.c, wx = inn.wx, wy = inn.wy, mapID = inn.mapID, x = inn.x, y = inn.y, name = inn.name, nodeType = "hearth" })
			transitList[#transitList + 1] = "HEARTH"
			-- 10s cast + 45s conservation bias so Hearthstone is suggested only when it saves real time!
			addEdge("START", "HEARTH", 55, "hearth", { label = hearthLabel, innName = inn.name })
		end
	end

	-- E. Class Teleports (Mage City Teleports + Druid Teleport: Moonglade)
	local hasRune = opts.hasRune
	if hasRune == nil then
		hasRune = (C and C.GetItemCounts and C.GetItemCounts(17031, false) or 0) > 0
	end
	for _, tp in ipairs(Z.Teleports or {}) do
		if Z.MatchesFaction(tp.faction, faction) then
			local knows
			if opts.knownSpells then
				knows = opts.knownSpells[tp.spell] == true
			else
				knows = C and C.IsSpellKnown and C.IsSpellKnown(tp.spell)
			end
			if knows and (not tp.reagent or hasRune) then
				local id = "tele_" .. tostring(tp.spell)
				local d = tp.dest
				addNode(id, { c = d.c, wx = d.wx, wy = d.wy, mapID = d.mapID, x = d.x, y = d.y, name = d.name, nodeType = "teleport" })
				transitList[#transitList + 1] = id
				addEdge("START", id, 24, "teleport", { spellName = tp.name, destName = d.name })
			end
		end
	end

	-- F. Walking Connectors (same continent, unblocked)
	-- Direct START -> GOAL
	if startPos.c == tc and not isWalkBlocked(tc, startPos.wx, startPos.wy, twx, twy) then
		local d = euclid(startPos.wx, startPos.wy, twx, twy)
		addEdge("START", "GOAL", estimateWalkSec(d, walkSpeed), "walk", { yards = d })
	end

	-- START -> transit nodes & transit nodes -> GOAL
	for _, id in ipairs(transitList) do
		local n = nodes[id]
		if n.c == startPos.c and not isWalkBlocked(n.c, startPos.wx, startPos.wy, n.wx, n.wy) then
			local d = euclid(startPos.wx, startPos.wy, n.wx, n.wy)
			if d <= 8000 then
				addEdge("START", id, estimateWalkSec(d, walkSpeed) + (n.nodeType == "taxi" and 6 or 0), "walk", { yards = d })
			end
		end
		if n.c == tc and not isWalkBlocked(n.c, n.wx, n.wy, twx, twy) then
			local d = euclid(n.wx, n.wy, twx, twy)
			if d <= 8000 then
				addEdge(id, "GOAL", estimateWalkSec(d, walkSpeed), "walk", { yards = d })
			end
		end
	end

	-- Inter-transit local transfer walks (e.g., Stormwind Taxi <-> Tram <-> Harbor, Ironforge Inn <-> Taxi, Undercity Taxi <-> Zeppelin)
	for i = 1, #transitList do
		local u = transitList[i]
		local nu = nodes[u]
		for j = i + 1, #transitList do
			local v = transitList[j]
			local nv = nodes[v]
			if nu.c == nv.c and not isWalkBlocked(nu.c, nu.wx, nu.wy, nv.wx, nv.wy) then
				local d = euclid(nu.wx, nu.wy, nv.wx, nv.wy)
				if d <= 2600 then
					local sec = estimateWalkSec(d, walkSpeed)
					addEdge(u, v, sec + (nv.nodeType == "taxi" and 5 or 0), "walk", { yards = d })
					addEdge(v, u, sec + (nu.nodeType == "taxi" and 5 or 0), "walk", { yards = d })
				end
			end
		end
	end

	-- G. Run Dijkstra (small graph ~100 nodes -> executes in < 0.4ms!)
	local distMap = { START = 0 }
	local prevNode = {}
	local prevEdge = {}
	local visited = {}

	while true do
		local bestU, bestD = nil, math.huge
		for id, d in pairs(distMap) do
			if not visited[id] and d < bestD then
				bestU, bestD = id, d
			end
		end
		if not bestU or bestU == "GOAL" then break end
		visited[bestU] = true

		for _, e in ipairs(adj[bestU] or {}) do
			if not visited[e.to] then
				local nd = bestD + e.cost
				if nd < (distMap[e.to] or math.huge) then
					distMap[e.to] = nd
					prevNode[e.to] = bestU
					prevEdge[e.to] = e
				end
			end
		end
	end

	if not prevNode["GOAL"] then
		local zName = C.GetMapName(target.mapID)
		local s = {
			kind = "walk",
			tag = "跨区目标",
			title = "前往：" .. (target.title or zName),
			detail = string.format("%s (%.1f, %.1f)", zName, target.x, target.y),
			shortLabel = target.title or zName,
			mapID = target.mapID,
			x = target.x,
			y = target.y,
			c = tc,
			wx = twx,
			wy = twy,
			estSec = 0,
			isFinal = true,
		}
		return { s }, 0, s.shortLabel
	end

	-- Reconstruct raw path edges
	local rawEdges = {}
	local cur = "GOAL"
	while cur ~= "START" do
		local p = prevNode[cur]
		local e = prevEdge[cur]
		rawEdges[#rawEdges + 1] = { from = p, to = cur, edge = e }
		cur = p
	end
	-- Reverse into forward order
	for i = 1, floor(#rawEdges / 2) do
		rawEdges[i], rawEdges[#rawEdges - i + 1] = rawEdges[#rawEdges - i + 1], rawEdges[i]
	end

	-- H. Compress raw edges into crisp, human-friendly step-by-step itinerary!
	local steps = {}
	local summaryParts = {}
	local idx = 1
	while idx <= #rawEdges do
		local seg = rawEdges[idx]
		local uNode, vNode = nodes[seg.from], nodes[seg.to]
		local k = seg.edge.kind

		if k == "hearth" then
			local lbl = (seg.edge.meta and seg.edge.meta.label) or "炉石"
			steps[#steps + 1] = {
				kind = "hearth",
				tag = lbl,
				title = string.format("使用【%s】回到「%s」", lbl, vNode.name),
				detail = string.format("冷却就绪，直接回「%s」比跑路/转机更省时间", vNode.name),
				shortLabel = vNode.name .. "[" .. lbl .. "]",
				mapID = vNode.mapID, x = vNode.x, y = vNode.y, c = vNode.c, wx = vNode.wx, wy = vNode.wy,
				estSec = 10,
			}
			summaryParts[#summaryParts + 1] = vNode.name .. "[" .. lbl .. "]"
			idx = idx + 1

		elseif k == "teleport" then
			local spName = (seg.edge.meta and seg.edge.meta.spellName) or "传送"
			steps[#steps + 1] = {
				kind = "teleport",
				tag = "传送",
				title = string.format("施放【%s】", spName),
				detail = string.format("直接传送至「%s」", vNode.name),
				shortLabel = vNode.name .. "[传]",
				mapID = vNode.mapID, x = vNode.x, y = vNode.y, c = vNode.c, wx = vNode.wx, wy = vNode.wy,
				estSec = 10,
			}
			summaryParts[#summaryParts + 1] = vNode.name .. "[传]"
			idx = idx + 1

		elseif k == "flight" then
			-- Merge consecutive flight hops (e.g. Booty Bay -> Stormwind -> Ironforge -> Southshore) into ONE flight step!
			local startFlight = uNode
			local via = {}
			local totalFlySec = seg.edge.cost
			local endFlight = vNode
			while idx + 1 <= #rawEdges and rawEdges[idx + 1].edge.kind == "flight" do
				via[#via + 1] = endFlight.name
				idx = idx + 1
				endFlight = nodes[rawEdges[idx].to]
				totalFlySec = totalFlySec + rawEdges[idx].edge.cost
			end
			local viaTxt = (#via > 0) and ("（经停 " .. table.concat(via, " -> ") .. "）") or ""
			steps[#steps + 1] = {
				kind = "flight",
				unconfirmed = tentativeFlights,
				tag = tentativeFlights and "待确认" or ("乘" .. flightNoun),
				title = string.format(tentativeFlights and "确认「%s」能否飞往「%s」" or "在「%s」飞往「%s」", startFlight.name, endFlight.name),
				detail = string.format(tentativeFlights and "确认能否飞「%s」%s · 约 %s" or "找飞行管理员直飞「%s」%s · 约 %s", endFlight.name, viaTxt, formatDuration(totalFlySec)),
				shortLabel = endFlight.name .. "[飞]",
				fromMapID = startFlight.mapID, fromX = startFlight.x, fromY = startFlight.y, fromWX = startFlight.wx, fromWY = startFlight.wy,
				mapID = endFlight.mapID, x = endFlight.x, y = endFlight.y, c = endFlight.c, wx = endFlight.wx, wy = endFlight.wy,
				estSec = totalFlySec,
			}
			if #summaryParts == 0 or summaryParts[#summaryParts] ~= startFlight.name .. "[飞]" then
				summaryParts[#summaryParts + 1] = startFlight.name .. "[飞]"
			end
			summaryParts[#summaryParts + 1] = endFlight.name
			idx = idx + 1

		elseif k == "boat" or k == "zeppelin" or k == "airship" or k == "tram" then
			local noun = transportKindZh(k)
			steps[#steps + 1] = {
				kind = k,
				tag = noun,
				title = string.format("在「%s」%s去「%s」", uNode.name, noun, vNode.name),
				detail = string.format("登乘前往「%s」（%s） · 约 %s", vNode.name, C.GetMapName(vNode.mapID), formatDuration(seg.edge.cost)),
				shortLabel = vNode.name .. "[" .. (k == "tram" and "地铁" or (k == "boat" and "船" or "飞艇")) .. "]",
				fromMapID = uNode.mapID, fromX = uNode.x, fromY = uNode.y, fromWX = uNode.wx, fromWY = uNode.wy,
				mapID = vNode.mapID, x = vNode.x, y = vNode.y, c = vNode.c, wx = vNode.wx, wy = vNode.wy,
				estSec = seg.edge.cost,
			}
			summaryParts[#summaryParts + 1] = uNode.name .. "[" .. (k == "tram" and "地铁" or (k == "boat" and "船" or "飞艇")) .. "]"
			summaryParts[#summaryParts + 1] = vNode.name
			idx = idx + 1

		elseif k == "portal" then
			steps[#steps + 1] = {
				kind = "portal",
				tag = "传送门",
				title = string.format("走「%s」前往「%s」", uNode.name, vNode.name),
				detail = string.format("穿过传送门进入「%s」", vNode.name),
				shortLabel = vNode.name .. "[门]",
				mapID = vNode.mapID, x = vNode.x, y = vNode.y, c = vNode.c, wx = vNode.wx, wy = vNode.wy,
				estSec = 8,
			}
			summaryParts[#summaryParts + 1] = vNode.name .. "[门]"
			idx = idx + 1

		elseif k == "walk" then
			local dYards = (seg.edge.meta and seg.edge.meta.yards) or euclid(uNode.wx, uNode.wy, vNode.wx, vNode.wy)
			local isFinal = (seg.to == "GOAL")
			local nextEdge = rawEdges[idx + 1] and rawEdges[idx + 1].edge
			-- Skip tiny < 35 yd walk between an inn/port and an immediately adjacent flight master/dock unless it's the final target
			if isFinal or dYards >= 35 then
				local wkKind = "walk"
				local wkTag = "道路前往"
				local wkTitle = "沿路前往：" .. vNode.name
				local wkDetail = string.format("%s (%.1f, %.1f) · 约 %s", C.GetMapName(vNode.mapID), vNode.x, vNode.y, formatDuration(seg.edge.cost))
				if not isFinal and nextEdge then
					if nextEdge.kind == "flight" then
						wkKind, wkTag = "goto_flight", tentativeFlights and "航线待确认" or "跑向飞行点"
						wkTitle = string.format("前往「%s」找飞行管理员", vNode.name)
						wkDetail = string.format("%s (%.1f, %.1f) · 约 %s", C.GetMapName(vNode.mapID), vNode.x, vNode.y, formatDuration(seg.edge.cost))
					elseif nextEdge.kind == "boat" then
						wkKind, wkTag = "goto_boat", "前往码头"
						wkTitle = string.format("前往「%s」码头登船", vNode.name)
					elseif nextEdge.kind == "zeppelin" then
						wkKind, wkTag = "goto_zeppelin", "前往飞艇塔"
						wkTitle = string.format("前往「%s」飞艇塔", vNode.name)
					elseif nextEdge.kind == "airship" then
						wkKind, wkTag = "goto_airship", "前往空港"
						wkTitle = string.format("前往「%s」飞空艇站", vNode.name)
					elseif nextEdge.kind == "tram" then
						wkKind, wkTag = "goto_tram", "前往地铁站"
						wkTitle = string.format("前往「%s」矿道地铁入口", vNode.name)
					elseif nextEdge.kind == "portal" then
						wkKind, wkTag = "goto_portal", "前往传送门"
						wkTitle = string.format("前往「%s」", vNode.name)
					end
				end
				steps[#steps + 1] = {
					kind = wkKind,
					tag = wkTag,
					title = wkTitle,
					detail = wkDetail,
					shortLabel = vNode.name,
					mapID = vNode.mapID, x = vNode.x, y = vNode.y, c = vNode.c, wx = vNode.wx, wy = vNode.wy,
					estSec = seg.edge.cost,
					isFinal = isFinal,
				}
				if isFinal then
					summaryParts[#summaryParts + 1] = vNode.name
				end
			end
			idx = idx + 1
		else
			idx = idx + 1
		end
	end

	if #steps > 0 then
		steps[#steps].isFinal = true
	end

	-- Deduplicate adjacent summary labels
	local cleanSummary = {}
	for _, p in ipairs(summaryParts) do
		if cleanSummary[#cleanSummary] ~= p then
			cleanSummary[#cleanSummary + 1] = p
		end
	end

	local totalSec = 0
	for _, st in ipairs(steps) do totalSec = totalSec + (st.estSec or 0) end

	return steps, totalSec, table.concat(cleanSummary, " -> ")
end

---------------------------------------------------------------------------
-- 2. Opt-In Navigation State Machine (ns.Navigator)
---------------------------------------------------------------------------

function Navigator.IsNavActive()
	local _, charDB = ns.GetDB()
	return charDB and charDB.navActive == true or false
end

function Navigator.GetActiveTarget()
	if not Navigator.IsNavActive() then return nil end
	local _, charDB = ns.GetDB()
	return charDB and charDB.activeTarget or nil
end

function Navigator.StartNav(target)
	if not (target and ns.Zones.IsWaypoint(target.mapID, target.x, target.y)) then
		ns.Print("该目标暂无明确地图坐标，请查看任务说明。")
		return false
	end
	local _, charDB = ns.GetDB()
	charDB.activeTarget = {
		mapID = target.mapID,
		x = target.x,
		y = target.y,
		title = target.title or "战备目标",
		subtitle = target.subtitle or "",
		kind = target.kind or "quest",
		questID = target.questID,
		itemID = target.itemID,
	}
	charDB.navActive = true
	if ns.Compat and ns.Compat.PlayCue then ns.Compat.PlayCue(8959) end

	state.confirmedFlightsOnly = false
	NavBridge.ReplanJourney()
	if #state.steps > 1 then
		ns.Print(string.format("已规划 %d 步路线（预计 %s）：%s",
			#state.steps, formatDuration(state.totalEstSec), state.routeSummary))
		if state.unconfirmed then
			ns.Print("飞行点尚未确认。按住 Shift 点击下一步，可避开未确认航线。")
		end
		for i, st in ipairs(state.steps) do
			ns.Print(string.format("  第%d步 [%s]：%s", i, st.tag or "前往", st.title or ""))
		end
	else
		local zName = ns.Compat and ns.Compat.GetMapName(target.mapID) or ""
		ns.Print(string.format("已开启导航：%s（%s %.1f, %.1f）", charDB.activeTarget.title, zName, target.x, target.y))
	end

	ns.Fire("NAV_CHANGED", true, charDB.activeTarget)
	return true
end

function Navigator.StopNav(silent)
	local _, charDB = ns.GetDB()
	local wasActive = charDB.navActive == true
	charDB.navActive = false
	charDB.activeTarget = nil
	NavBridge.Clear()
	ns.Fire("NAV_CHANGED", false, nil)
	if wasActive and not silent then
		ns.Print("已停止战备导航，恢复待机零打扰状态。")
	end
end

function Navigator.NavigateToAuctioneer(reasonTitle, itemID)
	local C = ns.Compat
	local pMap, px, py = C.GetPlayerMapPosition()
	local fac = C.GetPlayerFaction()
	local ah = ns.Zones and ns.Zones.FindNearestAuctioneer(pMap, px, py, fac)
	if not ah then
		ns.Print("未找到同阵营拍卖师坐标。")
		return false
	end
	return Navigator.StartNav({
		mapID = ah.mapID,
		x = ah.x,
		y = ah.y,
		title = reasonTitle or (ah.city .. " · 拍卖行"),
		subtitle = ah.npc,
		itemID = itemID,
		kind = "ah",
	})
end

local function startAction(act)
	if not act then return false end
	if act.actionKind == "ah" or act.kind == "ah" then
		return Navigator.NavigateToAuctioneer(nil, act.itemID)
	end
	local target = act.navTarget
	if target and ns.Zones.IsWaypoint(target.mapID, target.x, target.y) then
		return Navigator.StartNav(target)
	end
	return false
end

function Navigator.StartRecommendedNav()
	local rep = ns.UpgradeAggregator and ns.UpgradeAggregator.GetReport()
	if rep then
		for _, hint in ipairs(rep.hintItems or {}) do
			if startAction(hint) then return true end
		end
		if startAction(rep.hero) then return true end
		for _, act in ipairs(rep.topActions or {}) do
			if startAction(act) then return true end
		end
	end
	ns.Print("当前推荐没有可定位的目标，改为导航至最近的拍卖行。")
	return Navigator.NavigateToAuctioneer("战备工坊 · 前往拍卖行")
end

---------------------------------------------------------------------------
-- 3. Step Progression & Local Walking Leg Road Pathfinding (Polestar_Nav)
---------------------------------------------------------------------------

function NavBridge.HasPolestarNav(continentID)
	local db = ns.GetDB and ns.GetDB()
	if db and db.nav and db.nav.usePolestarNav == false then return false end
	local eng = _G.Polestar_NavEngine
	if type(eng) ~= "table" or type(eng.Find) ~= "function" then return false end
	if continentID and type(eng.Available) == "function" then
		local ok, avail = pcall(eng.Available, continentID)
		return ok and avail and true or false
	end
	return true
end

local function cancelJobs()
	local eng = _G.Polestar_NavEngine
	if state.activeJob and eng and type(eng.Cancel) == "function" then
		pcall(eng.Cancel, state.activeJob)
	end
	if state.coarseJob and eng and type(eng.Cancel) == "function" then
		pcall(eng.Cancel, state.coarseJob)
	end
	state.activeJob = nil
	state.coarseJob = nil
end

function NavBridge.Clear()
	cancelJobs()
	state.target = nil
	state.steps = {}
	state.stepIndex = 1
	state.totalEstSec = 0
	state.routeSummary = ""
	state.continent = nil
	state.points = {}
	state.isRoadPath = false
	state.yards = nil
	state.lastKey = nil
	state.lastLegKey = nil
end

function NavBridge.GetActiveStep()
	if not (state.steps and #state.steps > 0) then return nil end
	return state.steps[state.stepIndex] or state.steps[#state.steps]
end

function NavBridge.GetNextStep()
	if not (state.steps and state.stepIndex < #state.steps) then return nil end
	return state.steps[state.stepIndex + 1]
end

function NavBridge.NextStep()
	if state.steps and state.stepIndex < #state.steps then
		state.stepIndex = state.stepIndex + 1
		state.lastLegKey = nil
		state.points = {}
		state.isRoadPath = false
		local cur = state.steps[state.stepIndex]
		if cur then
			ns.Print(string.format("进入第 %d/%d 步 [%s]：%s", state.stepIndex, #state.steps, cur.tag or "前往", cur.title or ""))
		end
		NavBridge.Update(true)
		ns.Fire("PATH_COMPUTED", state)
		return true
	end
	return false
end

function NavBridge.PrevStep()
	if state.steps and state.stepIndex > 1 then
		state.stepIndex = state.stepIndex - 1
		state.lastLegKey = nil
		state.points = {}
		state.isRoadPath = false
		NavBridge.Update(true)
		ns.Fire("PATH_COMPUTED", state)
		return true
	end
	return false
end

local function targetKey(wp)
	if not wp then return nil end
	return string.format("%d:%.2f:%.2f", wp.mapID or 0, wp.x or 0, wp.y or 0)
end

function NavBridge.ReplanJourney()
	local wp = Navigator.GetActiveTarget()
	state.target = wp
	if not wp then
		NavBridge.Clear()
		return state
	end
	local C = ns.Compat
	local pc, pwx, pwy = C.GetPlayerWorldPosition()
	local pMap, px, py = C.GetPlayerMapPosition()
	local startPos = (pc and pwx and pwy) and { c = pc, wx = pwx, wy = pwy, mapID = pMap, x = px, y = py } or nil
	cancelJobs()
	local steps, totalSec, summary = NavBridge.PlanJourney(startPos, wp, {
		confirmedFlightsOnly = state.confirmedFlightsOnly,
	})
	state.unconfirmed = false
	for _, st in ipairs(steps) do
		if st.unconfirmed then state.unconfirmed = true; break end
	end
	state.steps = steps
	state.stepIndex = 1
	state.totalEstSec = totalSec
	state.routeSummary = summary
	state.lastKey = targetKey(wp)
	state.lastLegKey = nil
	state.points = {}
	state.isRoadPath = false
	return state
end

function NavBridge.AvoidUnknownFlights()
	if not Navigator.IsNavActive() or not state.unconfirmed then return false end
	state.confirmedFlightsOnly = true
	NavBridge.ReplanJourney()
	NavBridge.Update(true)
	ns.Fire("PATH_COMPUTED", state)
	ns.Print("已避开未确认航线：" .. state.routeSummary)
	return true
end

-- Distance to the closest point on the polyline, not to the closest vertex.
-- Return the next vertex as well, so the arrow and minimap follow the same leg.
local function project(px, py, pts)
	local best, idx, x, y = math.huge
	for i = 2, #pts do
		local a, b = pts[i - 1], pts[i]
		local dx, dy = b.x - a.x, b.y - a.y
		local len2 = dx * dx + dy * dy
		local t = len2 > 0 and ((px - a.x) * dx + (py - a.y) * dy) / len2 or 0
		t = math.min(1, max(0, t))
		local sx, sy = a.x + t * dx, a.y + t * dy
		local d2 = (px - sx)^2 + (py - sy)^2
		if d2 < best then best, idx, x, y = d2, i, sx, sy end
	end
	return sqrt(best), idx, x, y
end
NavBridge.ProjectPath = project

-- Auto-advance stepIndex when player completes the current step (reaches flight master, lands, arrives off boat/tram, finishes hearth!)
local function checkStepAdvancement(pc, pwx, pwy)
	if not (state.steps and #state.steps > 1 and state.stepIndex < #state.steps) then return false end
	local C = ns.Compat
	local cur = state.steps[state.stepIndex]
	if not cur then return false end
	local onTaxi = C and C.IsOnTaxi and C.IsOnTaxi()

	local advance = false
	local k = cur.kind

	if k == "goto_flight" then
		if onTaxi then
			advance = true
		elseif pc and cur.c == pc and pwx and cur.wx and euclid(pwx, pwy, cur.wx, cur.wy) <= 32 then
			advance = true
		end
	elseif k == "goto_boat" or k == "goto_zeppelin" or k == "goto_airship" or k == "goto_tram" or k == "goto_portal" or k == "walk" then
		if pc and cur.c == pc and pwx and cur.wx and euclid(pwx, pwy, cur.wx, cur.wy) <= 35 then
			advance = true
		else
			-- Also advance if player somehow already reached the NEXT step's destination continent/area!
			local nxt = state.steps[state.stepIndex + 1]
			if nxt and pc and nxt.c == pc and pwx and nxt.wx and euclid(pwx, pwy, nxt.wx, nxt.wy) <= 220 then
				state.stepIndex = state.stepIndex + 1
				advance = true
			end
		end
	elseif k == "flight" then
		if not onTaxi and pc and cur.c == pc and pwx and cur.wx and euclid(pwx, pwy, cur.wx, cur.wy) <= 220 then
			advance = true
		end
	elseif k == "boat" or k == "zeppelin" or k == "airship" or k == "tram" or k == "portal" then
		if pc and cur.c == pc and pwx and cur.wx and euclid(pwx, pwy, cur.wx, cur.wy) <= 280 then
			advance = true
		end
	elseif k == "hearth" or k == "teleport" then
		if pc and cur.c == pc and pwx and cur.wx and euclid(pwx, pwy, cur.wx, cur.wy) <= 360 then
			advance = true
		end
	end

	if advance and state.stepIndex < #state.steps then
		state.stepIndex = state.stepIndex + 1
		state.lastLegKey = nil
		state.points = {}
		state.isRoadPath = false
		if C and C.PlayCue then C.PlayCue(8959) end
		local nextSt = state.steps[state.stepIndex]
		if nextSt then
			ns.Print(string.format("步骤完成！第 %d/%d 步 [%s]：%s",
				state.stepIndex, #state.steps, nextSt.tag or "前往", nextSt.title or ""))
		end
		ns.Fire("PATH_COMPUTED", state)
		return true
	end
	return false
end

function NavBridge.Update(force)
	local wp = Navigator.GetActiveTarget()
	state.target = wp
	if not wp or not wp.mapID or not wp.x or not wp.y then
		NavBridge.Clear()
		return state
	end

	local key = targetKey(wp)
	if key ~= state.lastKey or #state.steps == 0 then
		NavBridge.ReplanJourney()
	end

	local C = ns.Compat
	local pc, pwx, pwy = C.GetPlayerWorldPosition()
	if pc and pwx and pwy then
		if state.steps[1] and state.steps[1].pendingPosition and C.MapToWorld(wp.mapID, wp.x, wp.y) then
			NavBridge.ReplanJourney()
			ns.Fire("PATH_COMPUTED", state)
		end
		checkStepAdvancement(pc, pwx, pwy)
	end

	local curStep = NavBridge.GetActiveStep()
	if not curStep then return state end

	local tc, twx, twy = curStep.c, curStep.wx, curStep.wy
	if not (tc and twx and twy) then
		tc, twx, twy = C.MapToWorld(curStep.mapID, curStep.x, curStep.y)
		curStep.c, curStep.wx, curStep.wy = tc, twx, twy
	end

	-- Non-walking transit steps (flight / boat / zeppelin / airship / tram / hearth / teleport):
	-- Do NOT run walking road pathfinder across oceans/air; show direct transit arc from current pos to step destination!
	local isTransitAction = (curStep.kind == "flight" or curStep.kind == "boat" or curStep.kind == "zeppelin"
		or curStep.kind == "airship" or curStep.kind == "tram" or curStep.kind == "hearth" or curStep.kind == "teleport")

	if not (pc and tc and pc == tc and pwx and pwy and twx and twy) then
		cancelJobs()
		state.continent = tc
		state.points = {}
		state.isRoadPath = false
		state.yards = nil
		return state
	end

	state.continent = pc
	local directYards = C.WorldDistance(pc, pwx, pwy, tc, twx, twy)
	local db = ns.GetDB()
	if curStep.isFinal and directYards and directYards <= ((db.nav and db.nav.arrivalYards) or 18) then
		C.PlayCue(8959)
		ns.Print("已抵达：" .. (wp.title or "目的地"))
		Navigator.StopNav(true)
		return state
	end
	local legKey = string.format("%s#%d", key or "", state.stepIndex)
	local now = C.GetTime()

	if isTransitAction then
		cancelJobs()
		state.lastLegKey = legKey
		state.points = { { x = pwx, y = pwy }, { x = twx, y = twy } }
		state.isRoadPath = false
		state.yards = directYards
		return state
	end

	local needRecompute = force
		or (legKey ~= state.lastLegKey)
		or (#state.points == 0)
		or (state.isRoadPath and (now - state.lastQueryAt) > 2.5 and project(pwx, pwy, state.points) > 42)
		or (not state.isRoadPath and state.lastStartX and euclid(pwx, pwy, state.lastStartX, state.lastStartY) > 25 and (now - state.lastQueryAt) > 2.0)

	if not needRecompute then
		return state
	end

	state.lastLegKey = legKey
	state.lastQueryAt = now
	state.lastStartX = pwx
	state.lastStartY = pwy

	if #state.points == 0 or not state.isRoadPath then
		state.points = { { x = pwx, y = pwy }, { x = twx, y = twy } }
		state.isRoadPath = false
		state.yards = directYards
	end

	-- Query Polestar_NavEngine ONLY for this active walking leg (instant coarse road skeleton + full road refinement!)
	if directYards and directYards > 20 and NavBridge.HasPolestarNav(pc) then
		cancelJobs()
		local eng = _G.Polestar_NavEngine
		local reqLeg = legKey
		if type(eng.FindCoarse) == "function" then
			local okC, cJob = pcall(eng.FindCoarse, pc, { x = pwx, y = pwy }, { x = twx, y = twy }, function(pts, _cost, doneJob)
				if state.lastLegKey ~= reqLeg or state.isRoadPath then return end
				state.coarseJob = nil
				if type(pts) == "table" and #pts >= 2 then
					state.points = pts
					state.yards = (doneJob and doneJob.yards) or directYards
					ns.Fire("PATH_COMPUTED", state)
				end
			end)
			if okC and cJob then state.coarseJob = cJob end
		end
		local ok, job = pcall(eng.Find, pc, { x = pwx, y = pwy }, { x = twx, y = twy }, function(pts, _cost, doneJob)
			if state.lastLegKey ~= reqLeg then return end
			state.activeJob = nil
			if type(pts) == "table" and #pts >= 2 then
				state.points = pts
				state.isRoadPath = true
				state.yards = (doneJob and doneJob.yards) or directYards
				ns.Fire("PATH_COMPUTED", state)
			end
		end)
		if ok and job then state.activeJob = job end
	end

	return state
end

function NavBridge.GetAimPoint(pwx, pwy)
	local pts = state.points
	if not (pts and #pts >= 2 and pwx and pwy) then return nil, nil, nil end

	local remYards, idx, x, y = project(pwx, pwy, pts)
	local lookahead = 32
	local aimX, aimY
	for i = idx, #pts do
		local pt = pts[i]
		local seg = euclid(x, y, pt.x, pt.y)
		if not aimX and seg >= lookahead and seg > 0 then
			local t = lookahead / seg
			aimX, aimY = x + (pt.x - x) * t, y + (pt.y - y) * t
		end
		remYards = remYards + seg
		lookahead = lookahead - seg
		x, y = pt.x, pt.y
	end
	return aimX or x, aimY or y, remYards
end

function NavBridge.GetState()
	return state
end

-- WoW's taxi list can include inaccessible nodes. A missing type is
-- inconclusive and must not count as a confirmed route.
ns.RegisterEvent("TAXIMAP_OPENED", function()
	if not (NumTaxiNodes and TaxiNodeName and TaxiNodeGetType) then return end
	local _, charDB = ns.GetDB()
	local known = charDB.knownFlights or {}
	charDB.knownFlights = known
	for i = 1, (NumTaxiNodes() or 0) do
		local raw, status = TaxiNodeName(i), TaxiNodeGetType(i)
		local usable = status == "CURRENT" or status == "REACHABLE" or status == "DISTANT"
		if type(raw) == "string" and raw ~= "" and (usable or status == "UNREACHABLE") then
			local short = raw:gsub("，", ","):match("^([^,]+)") or raw
			known[short] = usable
		end
	end
	if state.unconfirmed and Navigator.IsNavActive() and next(known) then
		NavBridge.ReplanJourney()
		NavBridge.Update(true)
		ns.Fire("PATH_COMPUTED", state)
	end
end)

-- The itinerary lives independently from the optional arrow. Stop ticking
-- entirely when idle, including when a player reaches the final destination.
local ticker, elapsedSinceTick
local function tick(_, elapsed)
	elapsedSinceTick = elapsedSinceTick + elapsed
	if elapsedSinceTick < 0.35 then return end
	elapsedSinceTick = 0
	NavBridge.Update(false)
end

local function refreshZone()
	if not Navigator.IsNavActive() then return end
	NavBridge.Update(true)
	ns.Fire("PATH_COMPUTED", state)
end
ns.RegisterEvent("ZONE_CHANGED_NEW_AREA", refreshZone)
ns.RegisterEvent("PLAYER_ENTERING_WORLD", refreshZone)

ns.On("NAV_CHANGED", function()
	if Navigator.IsNavActive() then
		if not ticker and type(CreateFrame) == "function" then
			ticker = CreateFrame("Frame", "GearForgeNavigationTicker", UIParent)
		end
		elapsedSinceTick = 0
		if ticker then ticker:SetScript("OnUpdate", tick) end
		NavBridge.Update(true)
	else
		if ticker then ticker:SetScript("OnUpdate", nil) end
		NavBridge.Clear()
	end
end)
