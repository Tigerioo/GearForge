-- GearForge Engine/ShoppingList.lua
-- Account-wide Cross-Character Shopping List (GearForgeDB.shoppingList):
--   * Main character queues AH BOE gear, missing enchant mats, or food/consumables with 1 click ("+清单")
--   * Bank Alt / Auction Alt opens AH -> sees unified account shopping list with sequential Search & 1-Click Buy!
--   * Auto-detects items bought into bags while AH is open + supports Auctionator shopping list export.

local _, ns = ...

local ShoppingList = {}
ns.ShoppingList = ShoppingList

local ipairs, max, floor, tremove = ipairs, math.max, math.floor, table.remove

local bagBaseline = {} -- [itemID] = bagCount snapshot when AH opens (for auto-buy progress tracking)

local function getList()
	local db = ns.GetDB()
	db.shoppingList = db.shoppingList or {}
	return db.shoppingList
end

local function makeKey(itemID, forChar)
	return tostring(itemID) .. "@" .. tostring(forChar or "账号通用")
end

function ShoppingList.Add(entry)
	if not (entry and entry.itemID and entry.itemID > 0) then return nil end
	local list = getList()
	local C = ns.Compat
	local forChar = entry.forChar or (C and C.GetPlayerName and C.GetPlayerName()) or "当前角色"
	local forLevel = entry.forLevel or (C and C.GetPlayerLevel and C.GetPlayerLevel()) or 1
	local key = makeKey(entry.itemID, forChar)
	local addQty = max(1, floor(tonumber(entry.qty) or 1))
	local name = entry.name or (C and C.GetItemName and C.GetItemName(entry.itemID)) or ("物品 #" .. tostring(entry.itemID))

	for _, existing in ipairs(list) do
		if existing.key == key then
			if existing.bought >= existing.qty then
				existing.qty = addQty
				existing.bought = 0
			else
				existing.qty = existing.qty + addQty
			end
			existing.updatedAt = (C and C.Now and C.Now()) or 0
			ns.Fire("SHOPPING_LIST_UPDATED")
			ns.Print(string.format("已更新购物清单：【%s】x%d（为 %s）", existing.name, existing.qty, forChar))
			return existing
		end
	end

	local rec = {
		key = key,
		itemID = entry.itemID,
		name = name,
		qty = addQty,
		bought = 0,
		kind = entry.kind or "ah", -- "ah" | "enchant" | "food" | "camp"
		forChar = forChar,
		forLevel = forLevel,
		slotName = entry.slotName or "",
		note = entry.note or "",
		addedAt = (C and C.Now and C.Now()) or 0,
	}
	list[#list + 1] = rec
	ns.Fire("SHOPPING_LIST_UPDATED")
	ns.Print(string.format("已加入购物清单：【%s】x%d（为 %s，换小号开拍卖行可一键买）", rec.name, rec.qty, forChar))
	return rec
end

function ShoppingList.AddMany(entries)
	local added = 0
	for _, e in ipairs(entries or {}) do
		if ShoppingList.Add(e) then added = added + 1 end
	end
	return added
end

function ShoppingList.Remove(key)
	local list = getList()
	for i = #list, 1, -1 do
		if list[i].key == key then
			tremove(list, i)
			ns.Fire("SHOPPING_LIST_UPDATED")
			return true
		end
	end
	return false
end

function ShoppingList.MarkBought(key, deltaQty)
	local list = getList()
	for _, rec in ipairs(list) do
		if rec.key == key then
			if deltaQty then
				rec.bought = math.min(rec.qty, (rec.bought or 0) + max(1, floor(deltaQty)))
			else
				rec.bought = rec.qty
			end
			ns.Fire("SHOPPING_LIST_UPDATED")
			return true
		end
	end
	return false
end

function ShoppingList.ToggleBought(key)
	local list = getList()
	for _, rec in ipairs(list) do
		if rec.key == key then
			rec.bought = (rec.bought >= rec.qty) and 0 or rec.qty
			ns.Fire("SHOPPING_LIST_UPDATED")
			return true
		end
	end
	return false
end

function ShoppingList.ClearBought()
	local list = getList()
	local removed = 0
	for i = #list, 1, -1 do
		if (list[i].bought or 0) >= (list[i].qty or 1) then
			tremove(list, i)
			removed = removed + 1
		end
	end
	if removed > 0 then ns.Fire("SHOPPING_LIST_UPDATED") end
	return removed
end

function ShoppingList.ClearAll()
	local db = ns.GetDB()
	db.shoppingList = {}
	ns.Fire("SHOPPING_LIST_UPDATED")
end

function ShoppingList.IsQueued(itemID, forChar)
	if not itemID then return nil end
	local list = getList()
	for _, rec in ipairs(list) do
		if rec.itemID == itemID and (not forChar or rec.forChar == forChar) and (rec.bought or 0) < (rec.qty or 1) then
			return rec
		end
	end
	return nil
end

-- Returns enriched items (pending first, then bought), pendingCount, estimatedTotalCopper
function ShoppingList.GetItems()
	local list = getList()
	local out = {}
	local pendingCount = 0
	local totalCopper = 0
	local priceFn = ns.PriceEngine and ns.PriceEngine.GetUnitPrice

	for _, rec in ipairs(list) do
		local rem = max(0, (rec.qty or 1) - (rec.bought or 0))
		local unitP = priceFn and priceFn(rec.itemID) or nil
		local lineTotal = (unitP and rem > 0) and (unitP * rem) or nil
		if rem > 0 then
			pendingCount = pendingCount + 1
			if lineTotal then totalCopper = totalCopper + lineTotal end
		end
		out[#out + 1] = {
			key = rec.key,
			itemID = rec.itemID,
			name = rec.name,
			qty = rec.qty or 1,
			bought = rec.bought or 0,
			remaining = rem,
			done = (rem == 0),
			kind = rec.kind or "ah",
			forChar = rec.forChar or "",
			forLevel = rec.forLevel or 1,
			slotName = rec.slotName or "",
			note = rec.note or "",
			unitPrice = unitP,
			lineTotal = lineTotal,
		}
	end

	table.sort(out, function(a, b)
		if a.done ~= b.done then return not a.done end
		if a.forChar ~= b.forChar then return a.forChar < b.forChar end
		return a.itemID < b.itemID
	end)

	return out, pendingCount, totalCopper
end

function ShoppingList.GetPendingCount()
	local _, cnt = ShoppingList.GetItems()
	return cnt
end

function ShoppingList.GetNextPending()
	local items = ShoppingList.GetItems()
	for _, it in ipairs(items) do
		if not it.done then return it end
	end
	return nil
end

function ShoppingList.ScanAllPrices()
	local items = ShoppingList.GetItems()
	local ids = {}
	for _, it in ipairs(items) do
		if not it.done then ids[#ids + 1] = it.itemID end
	end
	if #ids == 0 then
		ns.Print("购物清单当前没有待购物品。")
		return false
	end
	return ns.PriceEngine.StartBatchScan(ids, "购物清单物价")
end

function ShoppingList.ExportToAuctionator()
	local api = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
	if not api then
		ns.Print("未检测到 Auctionator 插件，请直接使用右侧「一键搜索/购买」按钮。")
		return false
	end
	local items = ShoppingList.GetItems()
	local terms = {}
	local names = {}
	for _, it in ipairs(items) do
		if not it.done then
			terms[#terms + 1] = { searchString = it.name, isExact = true, quantity = it.remaining }
			names[#names + 1] = '"' .. it.name .. '"'
		end
	end
	if #terms == 0 then
		ns.Print("购物清单中所有物品均已买齐。")
		return false
	end
	if api.MultiSearchAdvanced then
		pcall(api.MultiSearchAdvanced, "GearForge", terms)
		ns.Print(string.format("已向 Auctionator 发送 %d 项精确购物搜索！", #terms))
		return true
	end
	if api.CreateShoppingList then
		pcall(api.CreateShoppingList, "GearForge", "GearForge-战备购物清单", names)
		ns.Print(string.format("已创建 Auctionator 清单（%d 项）！", #names))
		return true
	end
	return false
end

---------------------------------------------------------------------------
-- Automatic Purchase Detection while Auction House is Open
---------------------------------------------------------------------------

local function snapshotBags()
	bagBaseline = {}
	local list = getList()
	for _, rec in ipairs(list) do
		if (rec.bought or 0) < (rec.qty or 1) then
			local inBags = ns.Compat and ns.Compat.GetItemCounts and ns.Compat.GetItemCounts(rec.itemID, false) or 0
			bagBaseline[rec.itemID] = inBags
		end
	end
end

local function checkBagPurchases()
	if not (ns.PriceEngine and ns.PriceEngine.IsAHOpen and ns.PriceEngine.IsAHOpen()) then return end
	local list = getList()
	local changed = false
	for _, rec in ipairs(list) do
		local rem = max(0, (rec.qty or 1) - (rec.bought or 0))
		if rem > 0 then
			local nowCnt = ns.Compat and ns.Compat.GetItemCounts and ns.Compat.GetItemCounts(rec.itemID, false) or 0
			local prev = bagBaseline[rec.itemID]
			if prev ~= nil and nowCnt > prev then
				local gained = nowCnt - prev
				rec.bought = math.min(rec.qty, (rec.bought or 0) + gained)
				bagBaseline[rec.itemID] = nowCnt
				changed = true
				ns.Print(string.format("已自动记录购入：【%s】x%d（清单进度 %d/%d）",
					rec.name, gained, rec.bought, rec.qty))
			elseif prev == nil then
				bagBaseline[rec.itemID] = nowCnt
			end
		end
	end
	if changed then ns.Fire("SHOPPING_LIST_UPDATED") end
end

ns.RegisterEvent("AUCTION_HOUSE_SHOW", snapshotBags)
ns.RegisterEvent("BAG_UPDATE_DELAYED", checkBagPurchases)
ns.On("AH_PURCHASE_SENT", function(itemID, qty)
	local it = ShoppingList.IsQueued(itemID)
	if it then
		ShoppingList.MarkBought(it.key, qty or 1)
	end
end)
