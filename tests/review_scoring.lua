-- Regression scenarios use the shipped item and quest tables and the unit-test API stubs.
return function(ns, mockState, check)
	local G, S, SC = ns.GearInspector, ns.SlotCatalog, ns.StatScorer
	local function snap(class, key, level, slots, faction)
		return G.BuildSnapshot({
			classFile = class, specKey = key, level = level, slots = slots or {},
			faction = faction or "Alliance", raceFile = "Human", money = 10000, professions = {},
		})
	end
	local function slot(list, id)
		for _, row in ipairs(list.slots) do if row.slotID == id then return row end end
	end
	local oldCounts = mockState.itemCounts
	mockState.itemCounts = {}
	local war = snap("WARRIOR", "arms", 39)
	local tank = snap("WARRIOR", "prot", 60)
	check(war.maxArmor == 3 and snap("WARRIOR", "prot", 40).maxArmor == 4, "Armor proficiency changes at 40")
	check(snap("ROGUE", "combat", 35).maxArmor == 2, "Dungeon snapshot includes leather proficiency")
	local dungeons = ns.DungeonAdvisor.Rank(tank, {})
	local plate = 0
	for _, dungeon in ipairs(dungeons.list) do
		for _, e in ipairs(dungeon.drops) do
			local it = ns.Items[e.itemID]
			if it.cls == 4 and it.sub == 4 and not e.bisTag then plate = plate + 1 end
		end
	end
	check(plate > 0, "Ordinary plate drops survive the tank dungeon filter")

	local function enchant(snapshot, options)
		return ns.EnchantAdvisor.Audit(snapshot, options).items[1]
	end
	for _, who in ipairs({ tank, snap("PALADIN", "prot_pal", 60), snap("DRUID", "bear", 60) }) do
		who.slots[15] = { itemID = 1234, inv = 16, q = 4, ilvl = 65 }
		local e = enchant(who)
		check(e and e.recommended and e.recommended.spellID ~= 25084 and SC.ScoreEnchant(ns.Enchants[25084], who.spec) < 0
			and SC.ScoreEnchant(ns.Enchants[25072], who.spec) > 0, "Threat direction on tank enchants " .. who.spec.key)
	end
	tank.slots[15].enchantID = 2622
	check(enchant(tank).status == "unknown", "Conflicting cloak effects do not receive a passing grade")
	tank.slots[15].enchantID = 999999
	check(enchant(tank).status == "unknown", "Unknown enchant is not classified ready")
	local low = snap("WARRIOR", "arms", 28, { [5] = { itemID = 1001, inv = 5, ilvl = 28, q = 2 } })
	local highPrice = { getPriceFn = function() return 10000 end }
	check(enchant(low, highPrice).status == "skip", "Do not fall back to over-budget leveling enchants")
	highPrice.getItemCountFn = function() return 100 end
	low.professions.enchanting = { rank = 300 }
	local originalRecipe = ns.Compat.IsRecipeKnown
	ns.Compat.IsRecipeKnown = function() return nil end
	local owned = enchant(low, highPrice)
	check(owned.matCost == 0 and owned.fullMatCost > 0 and not owned.canSelfEnchant and owned.recipePending,
		"Owned materials cost nothing to replenish and unknown recipe remains pending")
	ns.Compat.IsRecipeKnown = function() return true end
	check(enchant(low, highPrice).canSelfEnchant == true, "Learned recipe and sufficient skill permit self-enchanting")
	ns.Compat.IsRecipeKnown = originalRecipe

	local hunter = snap("HUNTER", "bm", 30, { [11] = { itemID = 285190 } })
	mockState.itemCounts[285190] = 1
	local bis = S.GetBisChecklist({ snapshot = hunter }, 30)
	check(slot(bis, 11).owned and not slot(bis, 12).owned and bis.exactCount == 1 and bis.equippedCount == 1,
		"Only one ring is checked off for one worn copy")
	mockState.itemCounts[285190] = 2
	bis = S.GetBisChecklist({ snapshot = hunter }, 30)
	check(bis.exactCount == 2 and bis.bagCount == 1 and bis.equippedCount == 1, "Second ring in bags fills the other slot")
	mockState.itemCounts[285190] = nil
	local bad = 0
	for _, level in ipairs(ns.BisTags.Levels) do
		for class, specs in pairs(ns.Weights.Specs) do
			for _, spec in ipairs(specs) do
				for side, faction in ipairs({ "Alliance", "Horde" }) do
					local b = S.GetBisChecklist({ snapshot = snap(class, spec.key, level, nil, faction) }, level)
					local seen = {}
					local mh = slot(b, 16)
					if mh and ns.Items[mh.primary.itemID].inv == 17 and slot(b, 17) then bad = bad + 1 end
					if b.totalSlots < 12 or b.totalSlots ~= #b.allPrimaryIDs then bad = bad + 1 end
					for i, row in ipairs(b.slots) do
						local iid = row.primary.itemID
						if (seen[iid] and ns.Items[iid].uniq) or b.allPrimaryIDs[i] ~= iid then bad = bad + 1 end
						seen[iid] = true
						for _, p in ipairs(row.picks) do
							if p.side ~= 0 and p.side ~= side then bad = bad + 1 end
						end
					end
				end
			end
		end
	end
	check(bad == 0, "All 280 faction checklists obey unique, faction, two-hand, and preview constraints (" .. bad .. ")")

	local mage = snap("MAGE", "frost", 40, { [16] = ns.Items[873] })
	local report = { snapshot = mage }
	local off = S.GetSlotCandidates(17, report, { onlyUpgrades = true, includeUpcoming = false })
	local orb = S.SearchAllItems("#7515", report).candidates[1]
	check(off.totalFound == 0 and orb and orb.requiresMainHand and not orb.isEmptySlot and orb.gainPct == 0
		and not SC.EvaluateCandidate(7515, ns.Items[7515], mage), "Off-hand held item requires replacing the equipped staff")
	local spec, ambiguous = SC.DetectSpec("DRUID", { 0, 51, 0 })
	local manual, askAgain = SC.DetectSpec("DRUID", { 0, 51, 0 }, "bear")
	check(spec and ambiguous and manual.key == "bear" and not askAgain, "Feral auto-selection is ambiguous until overridden")
	local sword = { inv = 17, cls = 2, sub = 8, s = { str = 12, hit = 1 } }
	local axe = { inv = 17, cls = 2, sub = 1, s = { str = 12, hit = 1 } }
	local human = snap("WARRIOR", "arms", 60, { [16] = sword, [1] = { s = { hit = 6 } } })
	local ev = SC.EvaluateForSlot(16, 90000, axe, human, true)
	check(SC.GetAutoProfile(human).hitCap == 6 and ev.delta > 0, "Replacement axe uses a new cap on a human wielding a sword")
	human.slots[16] = axe
	check(SC.GetAutoProfile(human).hitCap == 9 and not SC.GetAutoProfile(human).racialTag, "Human axe does not activate sword specialty")

	local function price(id) if id == 3837 then return 100, "scan" end end
	local scan = ns.AHUpgradeScanner.Scan(war, {}, { getPriceFn = price })
	check(#scan.affordable == 1 and scan.affordable[1].itemID == 3837 and #scan.funnel <= 50, "Known quotes survive queue truncation")
	check(#ns.AHUpgradeScanner.Scan(war, {}, { money = 0, getPriceFn = price }).affordable == 0, "Zero wallet excludes all paid gear")
	war.moneyKnown = false
	check(#ns.AHUpgradeScanner.Scan(war, {}, { getPriceFn = price }).affordable == 0, "Unknown wallet excludes all paid gear")
	war.moneyKnown = true
	for _, src in ipairs({ "stale", "auctionator", "tsm", "craftforge" }) do
		local a = ns.AHUpgradeScanner.Scan(war, {}, { getPriceFn = function() return 100, src end })
		check(#a.affordable == 0 and a.unpriced[1].estimatePrice == 100, "Reference price does not assert stock " .. src)
	end

	local nNames, nQuests = 0, 0
	local nameFn = ns.Compat.GetItemName
	ns.Compat.GetItemName = function(...) nNames = nNames + 1; return nameFn(...) end
	local exact = S.SearchAllItems("19019", report, { isCompletedFn = function() nQuests = nQuests + 1; return false end })
	ns.Compat.GetItemName = nameFn
	check(exact.totalMatched == 1 and nNames <= 1 and nQuests < 8, "Exact ID bypasses unrelated name and quest lookups")
	local hits = S.SearchAllItems("命中", report, { limit = 10000 })
	local hitIDs = {}
	for _, entry in ipairs(hits.candidates) do hitIDs[entry.itemID] = true end
	local omitted = 0
	for id, it in pairs(ns.Items) do if it.s and (it.s.hit or 0) > 0 and not hitIDs[id] then omitted = omitted + 1 end end
	check(omitted == 0 and hits.totalMatched > 0, "Full hit index includes stats omitted from preview")
	local page = S.SearchAllItems("命中", report, { limit = 10, offset = 10 })
	check(page.hasMore and #page.candidates == 10 and page.candidates[1].itemID == hits.candidates[11].itemID,
		"Search offsets follow a stable sort")
	check(S.SearchAllItems("#22505", report, { onlyUsable = true }).totalMatched == 0, "Wrong-class quest rewards filtered from search")
	local priest = snap("PRIEST", "holy_priest", 60, {}, "Horde")
	local done = { isCompletedFn = function() return true end }
	local hat = S.SearchAllItems("#260212", { snapshot = priest }, done).candidates[1]
	check(hat.completed and not hat.navTarget, "No route for a completed quest in global search")
	local head = slot(S.GetBisChecklist({ snapshot = priest }, 60, done), 1)
	check(head.primary.completed and not head.primary.navTarget, "No route for a completed quest in BiS")
	mockState.itemCounts = oldCounts
end
