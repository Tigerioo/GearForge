-- Event scope, cache lifetime, profession, aura, inventory and diagnostic regressions.
return function(ns, state, check)
	local C, A = ns.Compat, ns.UpgradeAggregator
	local errors = {}
	local reportError = ns.ReportError
	ns.ReportError = function(event, message) errors[#errors+1] = {event, message} end
	local priceCalls, bagCalls, quests, reports = 0, 0, 0, 0
	local oldPrice, oldCount = ns.PriceEngine.GetUnitPrice, C_Item.GetItemCount
	local oldQuest, oldAudit = _G.IsQuestFlaggedCompleted, A.RunAudit
	local seen, repeated = {}, false
	_G.IsQuestFlaggedCompleted = function(id)
		quests = quests + 1
		if seen[id] then repeated = true end
		seen[id] = true
		return oldQuest(id)
	end
	C_Item.GetItemCount = function(...)
		bagCalls = bagCalls + 1
		return oldCount(...)
	end
	ns.PriceEngine.GetUnitPrice = function(...)
		priceCalls = priceCalls + 1
		return oldPrice(...)
	end
	A.RunAudit = function(...)
		reports = reports + 1
		return oldAudit(...)
	end
	state.level = 60
	state.inCombat = true
	state.itemCounts[279981] = 1
	local report = A.RunAudit()
	check(quests > 0 and not repeated, "Each quest is queried at most once per full audit")
	local timers = {}
	_G.C_Timer = {After = function(_, fn) timers[#timers+1] = fn end}
	local function flush()
		local pending = timers
		timers = {}
		for _, fn in ipairs(pending) do fn() end
	end
	local function buffChanges(list)
		state.buffs = list
		ns.DispatchEvent("UNIT_AURA", "player")
		flush()
	end
	priceCalls, bagCalls, quests, reports = 0, 0, 0, 0
	local buffsUpdated = 0
	ns.On("BUFFS_UPDATED", function() buffsUpdated = buffsUpdated + 1 end)
	buffChanges({{name="猫鼬药剂",spellId=999},{name="Camp Benefits",spellId=1229741}})
	local active = {}
	for _, e in ipairs(report.consumables.elixirs) do
		if e.buffActive then active[#active+1] = e.name end
	end
	check(#active == 1 and active[1] == "猫鼬药剂", "One active elixir does not imply all other products are active")
	local slots = {}
	for _, s in ipairs(report.consumables.buffLoadout.slots) do slots[s.key] = s end
	check(slots.camp_buff.active and report.camp.buffActive, "Camp aura ID agrees in both views, independent of localization")
	check(slots.elixir_agi.active and not slots.elixir_str.active, "Separate stacking channels retain their own state")
	buffChanges(state.buffs)
	check(buffsUpdated == 1, "Unchanged aura selections do not redraw the UI")
	buffChanges({})
	check(buffsUpdated == 2 and not report.camp.buffActive and not slots.camp_buff.active and not slots.elixir_agi.active,
		"Removal of an aura clears the camp row and corresponding channels")
	check(reports == 0 and quests == 0 and bagCalls == 0 and priceCalls == 0,
		"Aura-only traffic does not recompute gear, quest, inventory, or auction data")
	ns.DispatchEvent("UNIT_AURA", "target")
	check(#timers == 0, "Non-player aura events are ignored")
	ns.DispatchEvent("UNIT_AURA", "player")
	ns.DispatchEvent("PLAYER_EQUIPMENT_CHANGED", 16)
	ns.DispatchEvent("PLAYER_MONEY")
	check(#timers == 1, "A burst of mixed updates is coalesced")
	flush()
	check(reports == 1 and quests > 0 and report.snapshot ~= A.GetReport().snapshot,
		"Equipment changes dominate any pending partial updates")
	local old = A.GetReport()
	state.money = 0
	ns.DispatchEvent("PLAYER_MONEY")
	flush()
	local zero = A.GetReport()
	check(zero.quests == old.quests and zero.dungeons == old.dungeons and zero.snapshot.money == 0 and zero.snapshot.moneyKnown,
		"Wallet change reuses gear results, zero is a known balance")
	local moneyAPI = _G.GetMoney
	_G.GetMoney = function() error("no balance") end
	local _, known = C.GetMoney()
	check(not known, "Unavailable balance is distinct from zero")
	_G.GetMoney = moneyAPI

	local calls, auctionator = 0, _G.Auctionator
	_G.Auctionator = {API={v1={GetAuctionPriceByItemID=function(_, id)
		calls = calls + 1
		if id == 900001 then return 500 end
	end}}}
	local PE = ns.PriceEngine
	ns.GetDB().vendorPrices[900001] = 20
	C.WithAuditReads(function()
		check(PE.GetUnitPrice(900001) == 20 and PE.GetAHPrice(900001) == 500
			and PE.GetUnitPrice(900001, {skipVendor=true, skipExternal=true}) == nil,
			"Vendor, auction and offline lookups use different cache entries")
		check(PE.GetAHPrice(900001) == 500 and PE.GetAHPrice(900002) == nil and PE.GetAHPrice(900002) == nil
			and calls == 2, "One external lookup per item per mode, including misses")
	end)
	check(PE.GetAHPrice(900001) == 500 and calls == 3, "Prices can change between audits")
	_G.Auctionator = auctionator

	local originalState = state.itemCounts[11175]
	local _, char = ns.GetDB()
	char.bankCache[11175] = 3
	state.itemCounts[11175] = 3
	check(C.GetOwnedCount(11175) == 3, "Withdrawing all items does not add old bank holdings to bags")
	C_Item.GetItemCount = function(id, bank)
		if bank then return 8 end
		return 3
	end
	local bags, total = C.GetItemCounts(11175, true)
	check(bags == 3 and total == 8 and C.GetOwnedCount(11175) == 8, "Bank and bags have distinct counts")
	C_Item.GetItemCount = function(id, bank) if bank then error("bank unavailable") end return 3 end
	check(C.GetOwnedCount(11175) == 6, "An unavailable bank can use the last known snapshot")
	C_Item.GetItemCount = oldCount
	state.itemCounts[11175] = originalState
	pcall(C.WithAuditReads, function() C.IsQuestCompleted(9999); error("abort") end)
	state.completedQuests[9999] = true
	check(C.IsQuestCompleted(9999), "Aborted audit does not leak the read cache")
	_G.C_TradeSkillUI = {GetRecipeInfo=function() return {learned=false} end}
	check(C.IsRecipeKnown(123) == false, "Explicitly unlearned recipe")
	_G.C_TradeSkillUI = nil
	check(C.IsRecipeKnown(123) == nil, "Recipe unavailable remains unknown")
	local food = ns.ConsumableAdvisor.Audit(zero.snapshot, {isRecipeKnownFn=function() return nil end})
	local possible
	for _, f in ipairs(food.foods) do if f.recipePending then possible = f; break end end
	check(possible and not possible.canCraft and not possible.preferCraft, "Skill rank without a learned recipe does not promise crafting")
	local list = ns.ConsumableAdvisor.GetScanItemIDs("food", {consumables={foods={
		{itemID=1234,canCraft=true,mats={{101,2},{102,1}}},
		{itemID=1235,canCraft=true,mats={{101,1}}},
	}}})
	check(#list == 4 and list[3] == 101 and list[4] == 102, "Scan includes known recipe reagents once, after products")
	check(#errors == 0, "No errors swallowed in event dispatch or timer callbacks")
	_G.GearForgeDB = {ui=1, budget="conservative", shoppingList={{itemID=3840,qty=2}}, chars={[state.guid]={bankCache=1}}}
	ns.InitDB()
	local db, repair = ns.GetDB()
	check(type(db.ui) == "table" and type(repair.bankCache) == "table" and db.budget == "conservative" and db.shoppingList[1].qty == 2,
		"Repair malformed settings without losing valid account data")
	ns.After(0.05, function() error("test timer") end)
	flush()
	check(#errors == 1 and errors[1][1] == "定时器", "Asynchronous errors are reported")
	db.prices[3840] = {price=22, seenAt="broken"}
	db.vendorPrices[3840] = {}
	db.shoppingList[2] = {itemID=7777, qty="unknown"}
	db.shoppingList[4] = {itemID=8888, qty=3, bought=1, unverified=1, forChar="测试"}
	ns.InitDB()
	local rows = ns.ShoppingList.GetItems()
	local price, src = PE.GetUnitPrice(3840)
	check(price == 22 and src == "stale", "A broken timestamp leaves the last price available only as an estimate")
	check(#rows == 2 and #db.invalidShoppingRows == 1 and db.invalidShoppingRows[1].itemID == 7777
		and rows[1].key and db.shoppingList[2].unverified == 1 and db.shoppingList[2].bought == 1,
		"Keep valid orders and unresolved receipts across holes, quarantine invalid quantities")
	check(#errors == 2 and errors[2][1] == "购物清单", "A damaged cart row reports a diagnostic")
	ns.ReportError = reportError
end
