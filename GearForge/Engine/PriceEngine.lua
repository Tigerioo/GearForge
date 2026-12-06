-- GearForge Engine/PriceEngine.lua
-- Unified Live Price Resolver & Native Throttled AH Scanner (Forever 16001):
--   * Zero-wait priority: Vendor -> Fresh GearForge scan (12h) -> Auctionator API -> TSM API
--     -> Passive CraftForgeDB cache -> Stale GearForge cache
--   * Throttled C_AuctionHouse queue supporting BOTH commodities (mats/food) AND non-stackable BOE gear
--     via SendSearchQuery + SendBrowseQuery, listening to COMMODITY_SEARCH_RESULTS_UPDATED,
--     ITEM_SEARCH_RESULTS_UPDATED, AUCTION_HOUSE_BROWSE_RESULTS_UPDATED, AUCTION_HOUSE_THROTTLED_SYSTEM_READY.
--   * One-click AH search jump for BOE gear, enchant mats, and consumables.

local _, ns = ...

local PriceEngine = {}
ns.PriceEngine = PriceEngine

local ipairs, pairs, floor, max, pcall, type = ipairs, pairs, math.floor, math.max, pcall, type

local FRESH_TTL_SEC = 43200 -- 12 hours fresh TTL for BOE & mats

local scan = {
	running = false,
	label = "",
	queue = {},
	idx = 0,
	total = 0,
	priced = 0,
	inFlightItemID = nil,
	token = 0,
	currentName = "",
	onComplete = nil,
}

local keyWaitItemID = nil
local pendingSearchQty = {} -- [itemID] = desiredQty for auto-filling Commodities buy box
local readyListing = nil    -- { itemID, isCommodity, auctionID, unitPrice, buyoutAmount, quantity, listingCount, itemKey, readyAt }
local pendingCommodityBuy = nil -- { itemID, qty, maxTotal } waiting on COMMODITY_PRICE_UPDATED
local searchState = { itemID = nil, status = "idle", name = "", stock = 0 } -- "idle" | "searching" | "ready" | "empty"

local function frameShown(f)
	return type(f) == "table" and type(f.IsShown) == "function" and f:IsShown() and true or false
end

function PriceEngine.IsAHOpen()
	return frameShown(_G.AuctionHouseFrame) or frameShown(_G.AuctionFrame)
end

---------------------------------------------------------------------------
-- 1. Multi-Source Zero-Wait Price Resolution
---------------------------------------------------------------------------

function PriceEngine.HasExternalPriceSource()
	if _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1 and _G.Auctionator.API.v1.GetAuctionPriceByItemID then
		return "Auctionator"
	end
	if _G.TSM_API and _G.TSM_API.GetCustomPriceValue then
		return "TSM"
	end
	return nil
end

local function readExternalPrice(itemID)
	local aApi = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
	if aApi and aApi.GetAuctionPriceByItemID then
		local ok, val = pcall(aApi.GetAuctionPriceByItemID, "GearForge", itemID)
		if ok and type(val) == "number" and val > 0 then
			return floor(val), "auctionator"
		end
	end
	if _G.TSM_API and _G.TSM_API.GetCustomPriceValue then
		local ok, val = pcall(_G.TSM_API.GetCustomPriceValue, "dbminbuyout", "i:" .. tostring(itemID))
		if ok and type(val) == "number" and val > 0 then
			return floor(val), "tsm"
		end
	end
	-- Optional read-only synergy with sister addon CraftForge if both are installed
	if type(_G.CraftForgeDB) == "table" and type(_G.CraftForgeDB.prices) == "table" then
		local cfRec = _G.CraftForgeDB.prices[itemID]
		if type(cfRec) == "table" and type(cfRec.price) == "number" and cfRec.price > 0 then
			local now = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0
			local age = (now > 0 and cfRec.seenAt and cfRec.seenAt > 0) and max(0, now - cfRec.seenAt) or 0
			if age <= FRESH_TTL_SEC * 2 then
				return floor(cfRec.price), "craftforge"
			end
		end
	end
	return nil, nil
end

-- Returns: unitCopper (number|nil), source ("vendor"|"scan"|"auctionator"|"tsm"|"craftforge"|"stale"|nil), ageSec (number|nil)
function PriceEngine.GetUnitPrice(itemID, opts)
	if not itemID then return nil, nil, nil end
	local db = ns.GetDB and ns.GetDB() or {}
	local now = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0

	-- Tier 1: Observed vendor price
	local observedVendor = db.vendorPrices and db.vendorPrices[itemID]
	if observedVendor and observedVendor > 0 then
		return observedVendor, "vendor", 0
	end

	-- Tier 2: Fresh GearForge AH scan cache (<= 12h) or freshly confirmed out-of-stock (<= 2h)
	local rec = db.prices and db.prices[itemID]
	if rec and rec.unlisted and rec.seenAt then
		local age = (now > 0 and rec.seenAt > 0) and max(0, now - rec.seenAt) or 0
		if age <= 7200 then
			return nil, "unlisted", age
		end
	end
	if rec and not rec.unlisted and rec.price and rec.price > 0 then
		local age = (now > 0 and rec.seenAt and rec.seenAt > 0) and max(0, now - rec.seenAt) or 0
		if age <= FRESH_TTL_SEC then
			return rec.price, "scan", age
		end
	end

	-- Tier 3 & 4: Zero-wait external addons (Auctionator / TSM / CraftForge cache)
	if not (opts and opts.skipExternal) then
		local extPrice, extSrc = readExternalPrice(itemID)
		if extPrice then
			return extPrice, extSrc, 0
		end
	end

	-- Tier 5: Stale GearForge cache (> 12h)
	if rec and rec.price and rec.price > 0 then
		local age = (now > 0 and rec.seenAt and rec.seenAt > 0) and max(0, now - rec.seenAt) or FRESH_TTL_SEC
		return rec.price, "stale", age
	end

	return nil, nil, nil
end

function PriceEngine.RecordPrice(itemID, unitCopper)
	if not (itemID and type(unitCopper) == "number" and unitCopper > 0) then return end
	local db = ns.GetDB and ns.GetDB()
	if not db then return end
	db.prices = db.prices or {}
	db.prices[itemID] = {
		price = floor(unitCopper),
		unlisted = false,
		seenAt = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0,
	}
	ns.Fire("PRICE_UPDATED", itemID, floor(unitCopper))
end

function PriceEngine.RecordUnlisted(itemID)
	if not itemID then return end
	local db = ns.GetDB and ns.GetDB()
	if not db then return end
	db.prices = db.prices or {}
	local prev = db.prices[itemID]
	db.prices[itemID] = {
		price = prev and prev.price or nil,
		unlisted = true,
		seenAt = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0,
	}
	if not scan.running then
		ns.Fire("PRICE_UPDATED", itemID, nil)
	end
end

function PriceEngine.IsOutOfStock(itemID)
	local db = ns.GetDB and ns.GetDB()
	local rec = db and db.prices and db.prices[itemID]
	if not (rec and rec.unlisted and rec.seenAt) then return false end
	local now = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0
	return (now - rec.seenAt) <= 7200
end

---------------------------------------------------------------------------
-- 2. One-Click AH Search Jump (Supports Both BOE Equipment & Commodities)
---------------------------------------------------------------------------

local function openAHItemNative(itemID)
	local AH = _G.C_AuctionHouse
	local F = _G.AuctionHouseFrame
	if not (frameShown(F) and AH and AH.MakeItemKey and AH.GetItemKeyInfo and F.SelectBrowseResult) then
		return false
	end
	-- Ensure Blizzard AH is on Buy mode if player was viewing Sell / Auctions tab
	local DM = _G.AuctionHouseFrameDisplayMode
	if DM and DM.Buy and F.GetDisplayMode and F.SetDisplayMode then
		local okM, mode = pcall(F.GetDisplayMode, F)
		if okM and mode ~= DM.Buy and mode ~= DM.CommoditiesBuy and mode ~= DM.ItemBuy then
			pcall(F.SetDisplayMode, F, DM.Buy)
		end
	end
	local key = AH.MakeItemKey(itemID)
	local info = AH.GetItemKeyInfo(key)
	if not info then
		keyWaitItemID = itemID
		return true
	end
	keyWaitItemID = nil
	local ctx = _G.AuctionHouseSearchContext
	local alreadyUp = frameShown(info.isCommodity and F.CommoditiesBuyFrame or F.ItemBuyFrame)
	pcall(F.SelectBrowseResult, F, { itemKey = key, minPrice = 0, totalQuantity = 0 })
	if alreadyUp and ctx and F.RefreshSearchResults then
		pcall(F.RefreshSearchResults, F, info.isCommodity and ctx.BuyCommodities or ctx.BuyItems, key)
	end
	return true
end

function PriceEngine.GetSearchState()
	return searchState
end

function PriceEngine.SearchItemInAH(itemID, itemName, desiredQty)
	if not PriceEngine.IsAHOpen() then
		ns.Print("拍卖行未打开，已为你导航至最近拍卖师。")
		if ns.Navigator and ns.Navigator.NavigateToAuctioneer then
			ns.Navigator.NavigateToAuctioneer()
		end
		return false
	end
	if desiredQty and desiredQty > 0 then
		pendingSearchQty[itemID] = floor(desiredQty)
	end
	local resolvedName = itemName or (ns.Compat and ns.Compat.GetItemName(itemID)) or ("物品 #" .. tostring(itemID))
	readyListing = nil
	searchState = { itemID = itemID, status = "searching", name = resolvedName, stock = 0 }
	ns.Fire("AH_SEARCH_STATE", searchState)

	if openAHItemNative(itemID) then
		return true
	end
	local AH = _G.C_AuctionHouse
	if AH and AH.SendBrowseQuery and resolvedName ~= "" then
		local ok = pcall(AH.SendBrowseQuery, { searchString = resolvedName, sorts = {}, filters = {} })
		if ok then return true end
	end
	local aApi = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
	if aApi and aApi.MultiSearchAdvanced and resolvedName ~= "" then
		pcall(aApi.MultiSearchAdvanced, "GearForge", { { searchString = resolvedName, isExact = true, quantity = desiredQty or 1 } })
		return true
	end
	return false
end

function PriceEngine.GetReadyListing(itemID)
	if not readyListing then return nil end
	if itemID and readyListing.itemID ~= itemID then return nil end
	return readyListing
end

-- Hardware-click triggered 1-click buy for an already-located AH listing (strict wallet safety guard!)
function PriceEngine.QuickBuyReady(itemID, desiredQty)
	if not PriceEngine.IsAHOpen() then
		ns.Print("请先打开拍卖行窗口。")
		return false
	end
	local AH = _G.C_AuctionHouse
	if not AH then return false end
	local lst = PriceEngine.GetReadyListing(itemID)
	if not lst then
		-- Not loaded yet: locate it in AH first so player sees live price before purchase
		return PriceEngine.SearchItemInAH(itemID, nil, desiredQty or 1)
	end

	local qty = max(1, floor(desiredQty or 1))
	local money = (ns.Compat and ns.Compat.GetMoney and ns.Compat.GetMoney()) or 0

	if lst.isCommodity then
		local estTotal = (lst.unitPrice or 0) * qty
		if money > 0 and estTotal > money then
			ns.Print("当前角色金币不足以购买该数量，已取消直购。")
			return false
		end
		if AH.StartCommoditiesPurchase then
			pendingCommodityBuy = { itemID = itemID, qty = qty, maxTotal = estTotal * 1.25 + 100 }
			local ok = pcall(AH.StartCommoditiesPurchase, itemID, qty)
			if ok then
				ns.Print(string.format("已发起购买【%s】x%d，如弹出确认框点击确认即可完成。",
					ns.Compat.GetItemName(itemID), qty))
				return true
			end
		end
	else
		local buyout = lst.buyoutAmount
		if not (lst.auctionID and buyout and buyout > 0) then
			ns.Print("当前拍卖条目无一口价，请在拍卖行列表中手动确认。")
			return false
		end
		if money > 0 and buyout > money then
			ns.Print("当前角色金币不足，无法一口价购买该装备。")
			return false
		end
		if AH.PlaceBid then
			local ok = pcall(AH.PlaceBid, lst.auctionID, buyout)
			if ok then
				readyListing = nil
				ns.Print(string.format("已一口价拍下【%s】（%s）！",
					ns.Compat.GetItemName(itemID), ns.Compat.FormatMoneyPlain(buyout)))
				ns.Fire("AH_PURCHASE_SENT", itemID, 1, buyout)
				return true
			end
		end
	end
	return false
end

---------------------------------------------------------------------------
-- 3. Native Throttled AH Batch Scanner (BOE Equipment + Commodities)
---------------------------------------------------------------------------

function PriceEngine.IsScanning()
	return scan.running == true
end

function PriceEngine.GetScanStatus()
	return {
		running = scan.running,
		label = scan.label,
		done = scan.idx,
		total = scan.total,
		priced = scan.priced,
		currentName = scan.currentName,
	}
end

local function finishScan(cancelled)
	local priced, total = scan.priced, scan.total
	local cb = scan.onComplete
	scan.running = false
	scan.queue = {}
	scan.inFlightItemID = nil
	scan.currentName = ""
	scan.onComplete = nil
	ns.Fire("SCAN_PROGRESS", PriceEngine.GetScanStatus())
	if not cancelled then
		ns.Print(string.format("拍卖行扫价完成（%d/%d 项获取实时低价），已更新性价比排行。", priced, total))
		ns.Fire("SCAN_COMPLETE", priced, total)
		ns.Fire("AUDIT_DIRTY", "ah_scan_complete")
		if type(cb) == "function" then pcall(cb, priced, total) end
	elseif priced and priced > 0 then
		ns.Fire("AUDIT_DIRTY", "ah_scan_partial")
	end
end

function PriceEngine.CancelScan()
	if not scan.running then return end
	scan.token = scan.token + 1
	finishScan(true)
end

local dispatchNext
dispatchNext = function()
	if not scan.running then return end
	if not PriceEngine.IsAHOpen() then
		PriceEngine.CancelScan()
		return
	end
	if scan.inFlightItemID then return end
	if scan.idx >= scan.total then
		finishScan(false)
		return
	end

	local AH = _G.C_AuctionHouse
	if AH and AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
		return -- AUCTION_HOUSE_THROTTLED_SYSTEM_READY will pump next
	end

	scan.idx = scan.idx + 1
	local itemID = scan.queue[scan.idx]
	scan.currentName = (ns.Compat and ns.Compat.GetItemName and ns.Compat.GetItemName(itemID)) or ("#" .. tostring(itemID))
	scan.inFlightItemID = itemID
	scan.token = scan.token + 1
	local myToken = scan.token
	ns.Fire("SCAN_PROGRESS", PriceEngine.GetScanStatus())

	local sent = false
	if AH and AH.SendSearchQuery and AH.MakeItemKey then
		local ok = pcall(AH.SendSearchQuery, AH.MakeItemKey(itemID), {}, false)
		sent = ok
	elseif AH and AH.SendBrowseQuery then
		local ok = pcall(AH.SendBrowseQuery, { searchString = scan.currentName, sorts = {}, filters = {} })
		sent = ok
	end

	if not sent then
		scan.inFlightItemID = nil
		ns.After(0.08, dispatchNext)
		return
	end

	-- Per-item safety timeout so unlisted items never stall the throttled queue
	ns.After(2.8, function()
		if scan.running and scan.token == myToken and scan.inFlightItemID == itemID then
			PriceEngine.RecordUnlisted(itemID)
			scan.inFlightItemID = nil
			dispatchNext()
		end
	end)
end

function PriceEngine.OnScanResult(itemID, minCopper)
	if not scan.running or scan.inFlightItemID ~= itemID then return end
	if minCopper and minCopper > 0 then
		PriceEngine.RecordPrice(itemID, minCopper)
		scan.priced = scan.priced + 1
	else
		PriceEngine.RecordUnlisted(itemID)
	end
	scan.inFlightItemID = nil
	ns.Fire("SCAN_PROGRESS", PriceEngine.GetScanStatus())
	if minCopper and minCopper > 0 and scan.priced > 0 and (scan.priced % 5 == 0) then
		ns.Fire("AUDIT_DIRTY", "ah_scan_tick")
	end
	ns.After(0.10, dispatchNext)
end

function PriceEngine.StartBatchScan(itemIDs, label, onComplete)
	if not PriceEngine.IsAHOpen() then
		ns.Print("请先打开拍卖行窗口，再点击扫描精选装绑或材料物价。")
		return false
	end
	if scan.running then
		ns.Print(string.format("正在扫描中（%d/%d）...", scan.idx, scan.total))
		return true
	end
	if type(itemIDs) ~= "table" or #itemIDs == 0 then
		ns.Print("当前没有需要扫描的候选项。")
		return false
	end

	local db = ns.GetDB()
	local now = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0
	local queue = {}
	local seen = {}
	local alreadyFresh = 0
	for _, iid in ipairs(itemIDs) do
		if iid and not seen[iid] then
			seen[iid] = true
			local rec = db.prices and db.prices[iid]
			if rec and rec.price and rec.price > 0 and rec.seenAt and (now - rec.seenAt) < 600 then
				alreadyFresh = alreadyFresh + 1
			else
				queue[#queue + 1] = iid
			end
		end
	end

	if #queue == 0 then
		ns.Print(string.format("全部 %d 项在 10 分钟内已扫描，直接复用实时低价。", alreadyFresh))
		ns.Fire("AUDIT_DIRTY", "ah_scan_cached")
		if type(onComplete) == "function" then pcall(onComplete, alreadyFresh, alreadyFresh) end
		return true
	end

	scan.running = true
	scan.label = label or "精选战备"
	scan.queue = queue
	scan.idx = 0
	scan.total = #queue
	scan.priced = alreadyFresh
	scan.inFlightItemID = nil
	scan.currentName = ""
	scan.onComplete = onComplete

	ns.Print(string.format("开始限流扫描 %d 项%s（请保持拍卖行打开）...", #queue, scan.label))
	ns.Fire("SCAN_PROGRESS", PriceEngine.GetScanStatus())
	dispatchNext()
	return true
end

---------------------------------------------------------------------------
-- 4. Forever 16001 AH Event Listeners (Commodity + Item + Browse + Throttle)
---------------------------------------------------------------------------

ns.RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, itemID)
	itemID = ns.Compat.Readable(itemID)
	local AH = _G.C_AuctionHouse
	if not (type(itemID) == "number" and AH and AH.GetNumCommoditySearchResults and AH.GetCommoditySearchResultInfo) then return end
	local n = ns.Compat.Readable(AH.GetNumCommoditySearchResults(itemID)) or 0
	local best = nil
	local totalStock = 0
	for i = 1, n do
		local info = AH.GetCommoditySearchResultInfo(itemID, i)
		if type(info) == "table" and info.unitPrice and info.unitPrice > 0 then
			if not best or info.unitPrice < best then best = info.unitPrice end
			totalStock = totalStock + (tonumber(info.quantity) or 1)
		end
	end
	if best then
		PriceEngine.RecordPrice(itemID, best)
		readyListing = {
			itemID = itemID, isCommodity = true, unitPrice = best,
			quantity = totalStock, listingCount = n,
			readyAt = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0,
		}
		if not scan.running or searchState.itemID == itemID then
			searchState = { itemID = itemID, status = "ready", name = (ns.Compat and ns.Compat.GetItemName(itemID)) or "", stock = totalStock }
			ns.Fire("AH_SEARCH_STATE", searchState)
		end
		ns.Fire("AH_LISTING_READY", readyListing)
	else
		PriceEngine.RecordUnlisted(itemID)
		if searchState.itemID == itemID then
			readyListing = nil
			searchState = { itemID = itemID, status = "empty", name = searchState.name or "", stock = 0 }
			ns.Fire("AH_SEARCH_STATE", searchState)
		end
	end
	-- Auto-fill quantity in Blizzard's Commodities Buy panel when triggered by Shopping List
	local want = pendingSearchQty[itemID]
	if want then
		pendingSearchQty[itemID] = nil
		local F, M = _G.AuctionHouseFrame, _G.AuctionHouseFrameMixin
		local ev = M and M.Event and M.Event.CommoditiesQuantitySelectionChanged
		if ev and F and F.TriggerEvent then
			ns.After(0, function() pcall(F.TriggerEvent, F, ev, want) end)
		end
	end
	if scan.running and scan.inFlightItemID == itemID then
		PriceEngine.OnScanResult(itemID, best)
	end
end)

ns.RegisterEvent("COMMODITY_PRICE_UPDATED", function(_, _unitPrice, totalPrice)
	if not pendingCommodityBuy then return end
	local req = pendingCommodityBuy
	pendingCommodityBuy = nil
	local AH = _G.C_AuctionHouse
	totalPrice = ns.Compat.Readable(totalPrice)
	if AH and AH.ConfirmCommoditiesPurchase and type(totalPrice) == "number" and totalPrice > 0 then
		if totalPrice <= (req.maxTotal or totalPrice) then
			local ok = pcall(AH.ConfirmCommoditiesPurchase, req.itemID, req.qty, totalPrice)
			if ok then
				ns.Fire("AH_PURCHASE_SENT", req.itemID, req.qty, totalPrice)
			end
		else
			ns.Print("商品价格发生较大波动，已出于安全取消自动确认，请手动核对。")
		end
	end
end)

ns.RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED", function(_, itemKey)
	local AH = _G.C_AuctionHouse
	local itemID = type(itemKey) == "table" and ns.Compat.Readable(itemKey.itemID) or nil
	if not (itemID and AH and AH.GetNumItemSearchResults and AH.GetItemSearchResultInfo) then return end
	local n = ns.Compat.Readable(AH.GetNumItemSearchResults(itemKey)) or 0
	local best, bestAuctionID, bestBuyout = nil, nil, nil
	local validCount = 0
	for i = 1, n do
		local info = AH.GetItemSearchResultInfo(itemKey, i)
		if type(info) == "table" then
			local price = info.buyoutAmount or info.minBid
			if price and price > 0 then
				validCount = validCount + 1
				if not best or price < best then
					best = price
					if info.buyoutAmount and info.buyoutAmount > 0 and info.auctionID then
						bestAuctionID = info.auctionID
						bestBuyout = info.buyoutAmount
					end
				end
			end
		end
	end
	if best then
		PriceEngine.RecordPrice(itemID, best)
		readyListing = {
			itemID = itemID, isCommodity = false,
			auctionID = bestAuctionID, buyoutAmount = bestBuyout or best, unitPrice = best,
			quantity = validCount, listingCount = validCount,
			itemKey = itemKey,
			readyAt = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0,
		}
		if not scan.running or searchState.itemID == itemID then
			searchState = { itemID = itemID, status = "ready", name = (ns.Compat and ns.Compat.GetItemName(itemID)) or "", stock = validCount }
			ns.Fire("AH_SEARCH_STATE", searchState)
		end
		ns.Fire("AH_LISTING_READY", readyListing)
	else
		PriceEngine.RecordUnlisted(itemID)
		if searchState.itemID == itemID then
			readyListing = nil
			searchState = { itemID = itemID, status = "empty", name = searchState.name or "", stock = 0 }
			ns.Fire("AH_SEARCH_STATE", searchState)
		end
	end
	pendingSearchQty[itemID] = nil
	if scan.running and scan.inFlightItemID == itemID then
		PriceEngine.OnScanResult(itemID, best)
	end
end)

ns.RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
	local AH = _G.C_AuctionHouse
	if not (AH and AH.GetNumBrowseResults and AH.GetBrowseResultInfo) then return end
	local n = ns.Compat.Readable(AH.GetNumBrowseResults()) or 0
	local targetID = scan.running and scan.inFlightItemID or nil
	local foundPrice = nil
	local minByItem = {}
	for i = 1, n do
		local info = AH.GetBrowseResultInfo(i)
		local iid = type(info) == "table" and info.itemKey and ns.Compat.Readable(info.itemKey.itemID) or nil
		local mp = type(info) == "table" and ns.Compat.Readable(info.minPrice) or nil
		if iid and mp and mp > 0 then
			if not minByItem[iid] or mp < minByItem[iid] then
				minByItem[iid] = mp
			end
			if targetID and iid == targetID and (not foundPrice or mp < foundPrice) then
				foundPrice = mp
			end
		end
	end
	-- Passively cache EVERY visible AH browse price (even when user searches manually!)
	local anyRecorded = false
	for iid, mp in pairs(minByItem) do
		if iid ~= targetID then
			PriceEngine.RecordPrice(iid, mp)
			anyRecorded = true
		end
	end
	if targetID then
		PriceEngine.OnScanResult(targetID, foundPrice)
	elseif anyRecorded then
		ns.Fire("AUDIT_DIRTY", "ah_browse_passive")
	end
end)

ns.RegisterEvent("ITEM_KEY_ITEM_INFO_RECEIVED", function(_, itemID)
	if keyWaitItemID and itemID == keyWaitItemID then
		openAHItemNative(itemID)
	end
end)

ns.RegisterEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
	if scan.running and not scan.inFlightItemID then
		dispatchNext()
	end
end)

ns.RegisterEvent("AUCTION_HOUSE_CLOSED", function()
	keyWaitItemID = nil
	readyListing = nil
	pendingCommodityBuy = nil
	pendingSearchQty = {}
	searchState = { itemID = nil, status = "idle", name = "", stock = 0 }
	if scan.running then
		PriceEngine.CancelScan()
	end
end)

ns.RegisterEvent("MERCHANT_SHOW", function()
	local db = ns.GetDB()
	db.vendorPrices = db.vendorPrices or {}
	local n = ns.Compat and ns.Compat.GetMerchantItemCount and ns.Compat.GetMerchantItemCount() or 0
	for i = 1, n do
		local info = ns.Compat.GetMerchantItem(i)
		if info and info.itemID and info.price and info.price > 0 then
			local unit = max(1, floor(info.price / max(1, info.perStack or 1)))
			db.vendorPrices[info.itemID] = unit
		end
	end
end)
