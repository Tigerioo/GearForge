-- Regression tests for quest availability, routes and progress with the HUD hidden.
return function(ns, mockState, check)
	local Q, Z, B, N = ns.QuestUpgradeEngine, ns.Zones, ns.NavBridge, ns.Navigator
	local function none() return false end

	local crown = Q.ResolveChainStart(8561, "Alliance", 1453, none)
	local aq = ns.RaidEntrances.AQ40
	check(crown.hasLocation and crown.isEntrance and crown.mapID == aq.mapID
		and crown.x == aq.x and crown.y == aq.y and crown.zoneName == aq.name,
		"Quest #8561 preserves AQ40 label and routes to its exterior entrance")
	local starter = Q.ResolveChainStart(1200, "Alliance", 1453, none)
	local bfd = ns.DungeonEntrances.BFD
	check(starter.isEntrance and starter.mapID == bfd.mapID and starter.x == bfd.x and starter.y == bfd.y,
		"An instance NPC overrides the quest's generic zone when no starter coordinates exist")
	local missing = Q.ResolveChainStart(770, "Horde", 1412, none)
	check(not missing.hasLocation and missing.mapID == 1412 and not missing.x and not missing.y,
		"Zone-only quests keep the area without inventing a waypoint")
	check(not N.StartNav({mapID=1412, x=0, y=0}) and not N.StartNav({mapID=1412, x=10, y=120}),
		"Navigator rejects placeholder or out-of-range coordinates")
	local invalid, incomplete = 0, 0
	for qid, quest in pairs(ns.QuestUpgrades) do
		local nav = Q.ResolveChainStart(qid, quest.side == 2 and "Horde" or "Alliance", 1453, none)
		if nav.hasLocation and not Z.IsWaypoint(nav.mapID, nav.x, nav.y) then invalid = invalid + 1 end
		if nav.incomplete then incomplete = incomplete + 1 end
	end
	check(invalid == 0, "All quest navigation targets have valid coordinates")
	check(incomplete == 0, "The generated quest graph resolves without missing prerequisite records or cycles")

	local dream = Q.ResolveChainStart(5944, "Alliance", 1453, none)
	check(dream.stepQuestID == 5542 and dream.chain[2].questID == 5543 and dream.chain[3].questID == 5544
		and dream.totalSteps > 8 and not dream.incomplete, "In Dreams includes all three prerequisites of Redemption")
	local done = Q.ResolveChainStart(5944, "Alliance", 1453, function(id) return id == 5944 end)
	check(done.remainingSteps == 0 and not done.hasLocation, "Completed reward cannot send the player to an earlier quest")
	check(not Q.IsEligible(ns.QuestUpgrades[9104], "Alliance", 128), "Mage cannot obtain class-locked reward #22505")

	local original = ns.QuestPrereqs
	ns.QuestPrereqs = {
		[100001]={name="Final", preAll={100002,100003}, preAny={100004,100005}},
		[100002]={name="First"}, [100003]={name="Second", preAll={100002}},
		[100004]={name="Either"}, [100005]={name="Other"},
		[100006]={name="Cycle", preAll={100007}}, [100007]={name="Cycle", preAll={100006}},
		[100008]={name="Gap", preAll={100009}},
	}
	local chain = Q.ResolveChainStart(100001,"Alliance",1453,function(id) return id == 100002 or id == 100005 end)
	check(chain.stepQuestID == 100003 and chain.remainingSteps == 2 and chain.totalSteps == 4
		and chain.chain[3].questID == 100005, "Shared prerequisites count once and a completed alternative satisfies the group")
	check(Q.ResolveChainStart(100006,"Alliance",1453,none).incomplete
		and Q.ResolveChainStart(100008,"Alliance",1453,none).incomplete, "Cycles and missing quests are reported")
	ns.QuestPrereqs = original

	local state = B.GetState()
	state.points = {{x=0,y=0}, {x=100,y=0}}
	local _, _, remaining = B.GetAimPoint(20, 0)
	local aim = B.GetAimPoint(40, 0)
	check(remaining == 80 and aim == 72, "Projection decreases remaining distance and keeps sparse paths ahead")
	state.points = {{x=0,y=0}, {x=100,y=0}, {x=100,y=100}}
	local x, y, yards = B.GetAimPoint(90, 0)
	check(x == 100 and y == 22 and yards == 110, "Lookahead crosses a bend without counting the segment twice")
	B.Clear()

	check(Z.FindNearestAuctioneer(1426,53,38,"Alliance").mapID == 1455
		and Z.FindNearestAuctioneer(1412,38,34,"Horde").mapID == 1456,
		"Cross-zone auctioneer lookup chooses Ironforge and Thunder Bluff by distance")
	local allValid = true
	for _, inn in ipairs(Z.Inns) do
		if not Z.IsWaypoint(inn.mapID,inn.x,inn.y) then allValid = false end
	end
	check(#Z.Inns == 51 and allValid, "All inn coordinates are valid percentages")
	local function flight(known)
		local steps = B.PlanJourney(Z.TaxiNodes[4], Z.TaxiNodes[6], {
			faction="Alliance", level=39, hearthReady=false, knownFlights=known,
		})
		for _, step in ipairs(steps) do if step.kind == "flight" then return step end end
	end
	local tentative = flight({})
	check(tentative and tentative.unconfirmed, "Flights without records are marked tentative")
	local alternate = flight({[4]=true,[2]=true,[6]=false})
	check(not flight({[4]=true}) and (not alternate or alternate.mapID == 1453),
		"Unconfirmed and unavailable flight points are excluded with partial taxi records")
	local confirmed = flight({[4]=true,[2]=true,[6]=true})
	check(confirmed and not confirmed.unconfirmed, "Confirmed connections can still be used")

	local oldReport, oldPos = ns.UpgradeAggregator.GetReport, ns.Compat.GetPlayerWorldPosition
	local db = ns.GetDB()
	local oldShown = db.ui.arrowShown
	local target = {mapID=1436,x=50,y=55,itemID=6773}
	ns.UpgradeAggregator.GetReport = function()
		return {
			hintItems={{navTarget=target,actionKind="nav"}},
			topActions={{navTarget={mapID=1420,x=30,y=75,itemID=280505}}},
		}
	end
	db.ui.arrowShown = false
	ns.Compat.GetPlayerWorldPosition = function() return Z.MapToWorldStatic(1436,45,55) end
	N.StartRecommendedNav()
	check(N.GetActiveTarget() and N.GetActiveTarget().itemID == target.itemID,
		"Default navigation follows the first hint")
	ns.Compat.GetPlayerWorldPosition = function() return Z.MapToWorldStatic(1436,50,55) end
	B.Update(false)
	check(not N.IsNavActive(), "Arrival ends navigation even with arrow disabled")
	ns.Compat.GetPlayerWorldPosition = function() return nil end
	N.StartNav({mapID=1413,x=42.3,y=89.6})
	ns.Compat.GetPlayerWorldPosition = function() return Z.MapToWorldStatic(1436,45,55) end
	B.Update(false)
	check(#B.GetState().steps > 1, "An initially missing player position is retried after loading")
	N.StopNav(true)
	db.ui.arrowShown = oldShown
	ns.UpgradeAggregator.GetReport, ns.Compat.GetPlayerWorldPosition = oldReport, oldPos
end
