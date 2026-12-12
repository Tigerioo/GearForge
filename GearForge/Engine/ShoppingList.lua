-- GearForge Engine/ShoppingList.lua
-- Account-wide Cross-Character Shopping List (GearForgeDB.shoppingList):
--   * Main character queues AH BOE gear, missing enchant mats, or food/consumables with 1 click ("+清单")
--   * Bank Alt / Auction Alt opens AH -> sees unified account shopping list with sequential Search & 1-Click Buy!
--   * Only an identified purchase receipt or an explicit manual action advances a cart row.

local _, ns = ...

local ShoppingList = {}
ns.ShoppingList = ShoppingList

local ipairs, max, floor, tremove = ipairs, math.max, math.floor, table.remove

local function getList()
	local db = ns.GetDB()
	db.shoppingList = db.shoppingList or {}
	return db.shoppingList
end

local function identity(entry)
	local current = ns.Compat.GetPlayerName()
	local name = entry.forChar or current or "当前角色"
	local guid = entry.forGUID or (name == current and ns.Compat.GetPlayerGUID() or nil)
	-- Keep pre-GUID rows intact. A legacy name cannot establish cross-realm identity.
	return tostring(entry.itemID) .. "@" .. (guid or name), name, guid
end

function ShoppingList.FindByKey(key)
	for _, rec in ipairs(getList()) do
		if rec.key == key then return rec end
	end
end

local function add(entry, fillMissing)
	if not (entry and entry.itemID and entry.itemID > 0) then return nil end
	local key, name, guid = identity(entry)
	local rec = ShoppingList.FindByKey(key)
	local qty = max(1, floor(tonumber(entry.qty) or 1))
	if not rec then
		local list = getList()
		rec = {
			key = key, itemID = entry.itemID, forChar = name, forGUID = guid,
			forLevel = entry.forLevel or ns.Compat.GetPlayerLevel() or 1,
			name = entry.name or ns.Compat.GetItemName(entry.itemID) or ("物品 #" .. tostring(entry.itemID)),
			kind = entry.kind or "ah", slotName = entry.slotName or "", note = entry.note or "",
			addedAt = ns.Compat.Now(), qty = 0, bought = 0,
		}
		list[#list + 1] = rec
	end
	if fillMissing then
		-- Different enchants can require the same reagent. Repeated clicks for
		-- one source update its target; already queued or purchased units count.
		rec.targets = rec.targets or {}
		local source = entry.source or ((entry.kind or "ah") .. "@" .. (entry.slotName or ""))
		rec.targets[source] = qty
		local target = 0
		for _, need in pairs(rec.targets) do target = target + need end
		if rec.qty >= target then return nil end
		rec.qty = target
	else
		if rec.bought >= rec.qty then
			rec.qty, rec.bought, rec.targets = 0, 0, nil
		end
		rec.qty = rec.qty + qty
	end
	rec.updatedAt = ns.Compat.Now()
	return rec
end

function ShoppingList.Add(entry)
	local rec = add(entry)
	if rec then
		ns.Fire("SHOPPING_LIST_UPDATED")
		ns.Print(string.format("购物清单已更新：【%s】x%d（为 %s）", rec.name, rec.qty, rec.forChar))
	end
	return rec
end

function ShoppingList.AddMany(entries, opts)
	local changed, added = {}, 0
	for _, entry in ipairs(entries or {}) do
		local rec = add(entry, opts and opts.fillMissing)
		if rec and not changed[rec.key] then
			changed[rec.key] = true
			added = added + 1
		end
	end
	if added > 0 then ns.Fire("SHOPPING_LIST_UPDATED") end
	return added
end

local function locked(key)
	local req = ns.PriceEngine.GetPendingPurchase()
	return req and req.key == key
end

function ShoppingList.Remove(key)
	if locked(key) then return false end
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
	if locked(key) then return false end
	local list = getList()
	for _, rec in ipairs(list) do
		if rec.key == key then
			rec.unverified = nil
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
	if locked(key) then return false end
	local list = getList()
	for _, rec in ipairs(list) do
		if rec.key == key then
			rec.unverified = nil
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
	if ns.PriceEngine.GetPendingPurchase() then return false end
	local db = ns.GetDB()
	db.shoppingList = {}
	ns.Fire("SHOPPING_LIST_UPDATED")
	return true
end

function ShoppingList.IsQueued(itemID, forChar)
	if not itemID then return nil end
	local key = forChar and identity({ itemID = itemID, forChar = forChar })
	for _, rec in ipairs(getList()) do
		if rec.itemID == itemID and (not key or rec.key == key) and (rec.bought or 0) < (rec.qty or 1) then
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
		local unitP, priceSource
		if rem > 0 and priceFn then unitP, priceSource = priceFn(rec.itemID) end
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
			forGUID = rec.forGUID,
			unverified = rec.unverified ~= nil,
			priceSource = priceSource,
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
		if a.itemID ~= b.itemID then return a.itemID < b.itemID end
		return a.key < b.key
	end)

	return out, pendingCount, totalCopper
end

function ShoppingList.GetPendingCount()
	local cnt = 0
	for _, rec in ipairs(getList()) do
		if (rec.bought or 0) < (rec.qty or 1) then cnt = cnt + 1 end
	end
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

-- A submission can be left unresolved by disconnects, a reload or an
-- unsupported receipt event. Keep its exact quantity for manual reconciliation.
function ShoppingList.ResolveUnverified(key, bought)
	if locked(key) then return false end
	local rec = ShoppingList.FindByKey(key)
	if not rec or not rec.unverified then return false end
	local qty = rec.unverified
	rec.unverified = nil
	if bought then return ShoppingList.MarkBought(key, qty) end
	ns.Fire("SHOPPING_LIST_UPDATED")
	return true
end
