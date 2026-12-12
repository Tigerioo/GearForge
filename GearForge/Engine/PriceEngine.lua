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

local browse = {
	running = false,
	label = "",
	categories = {},
	catIdx = 0,
	page = 0,
	recorded = 0,
	seenIDs = {},
	inFlight = false,
	waitingMore = false,
	waitingCat = false,
	token = 0,
	fallbackIDs = nil,
	onComplete = nil,
}
local MAX_BROWSE_PAGES = 80
local keyWaitItemID = nil
local readyListing -- only a foreground item search can authorize a purchase
local pendingPurchase -- one foreground transaction, tied to the original cart row
local searchState = { itemID = nil, status = "idle", name = "", stock = 0 }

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
local function resolveUnitPrice(itemID, opts)
	if not itemID then return nil, nil, nil end
	local db = ns.GetDB and ns.GetDB() or {}
	local now = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0

	-- Tier 1: Observed vendor price
	local observedVendor = db.vendorPrices and db.vendorPrices[itemID]
	if not (opts and opts.skipVendor) and observedVendor and observedVendor > 0 then
		return observedVendor, "vendor", 0
	end

	-- Tier 2: Fresh GearForge AH scan cache (<= 12h) or freshly confirmed out-of-stock (<= 2h)
	local rec = db.prices and db.prices[itemID]
	if rec and rec.unlisted and rec.seenAt then
		local age = (now > 0 and rec.seenAt > 0) and max(0, now - rec.seenAt) or 0
		if rec.seenAt > 0 and now >= rec.seenAt and age <= 7200 then
			return nil, "unlisted", age
		end
	end
	if rec and not rec.unlisted and rec.price and rec.price > 0 then
		local age = (now > 0 and rec.seenAt and rec.seenAt > 0) and max(0, now - rec.seenAt) or 0
		if rec.seenAt and rec.seenAt > 0 and now >= rec.seenAt and age <= FRESH_TTL_SEC then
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

-- Cache both hits and misses for the duration of a single synchronous audit.
function PriceEngine.GetUnitPrice(itemID, opts)
	local cache = ns.Compat.GetAuditPriceCache()
	if not cache or not itemID then return resolveUnitPrice(itemID, opts) end
	local mode = (opts and opts.skipVendor and 1 or 0) + (opts and opts.skipExternal and 2 or 0)
	local byMode = cache[mode]
	if not byMode then byMode = {}; cache[mode] = byMode end
	local result = byMode[itemID]
	if not result then
		result = { resolveUnitPrice(itemID, opts) }
		byMode[itemID] = result
	end
	return result[1], result[2], result[3]
end

local ahPriceOptions = { skipVendor = true }
function PriceEngine.GetAHPrice(itemID)
	return PriceEngine.GetUnitPrice(itemID, ahPriceOptions)
end

function PriceEngine.RecordPrice(itemID, unitCopper, silent)
	if not (itemID and type(unitCopper) == "number" and unitCopper > 0) then return end
	local db = ns.GetDB and ns.GetDB()
	if not db then return end
	db.prices = db.prices or {}
	local p = floor(unitCopper)
	db.prices[itemID] = {
		price = p,
		unlisted = false,
		seenAt = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0,
	}
	if not silent then
		ns.Fire("PRICE_UPDATED", itemID, p)
	end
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
	return rec.seenAt > 0 and now >= rec.seenAt and (now - rec.seenAt) <= 7200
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
	local ok, result = pcall(F.SelectBrowseResult, F, { itemKey = key, minPrice = 0, totalQuantity = 0 })
	if not ok or result == false then return false end
	if alreadyUp and ctx and F.RefreshSearchResults then
		pcall(F.RefreshSearchResults, F, info.isCommodity and ctx.BuyCommodities or ctx.BuyItems, key)
	end
	return true
end

function PriceEngine.GetSearchState()
	return searchState
end

local function endSearch(status)
	readyListing, keyWaitItemID = nil, nil
	searchState.status = status
	ns.Fire("AH_SEARCH_STATE", searchState)
end

local function searchFailed()
	endSearch("error")
	ns.Print("查询未完成，请重试或在拍卖行手动搜索。")
end

function PriceEngine.SearchItemInAH(itemID, itemName, desiredQty)
	if not PriceEngine.IsAHOpen() then
		ns.Print("拍卖行未打开，已为你导航至最近拍卖师。")
		if ns.Navigator and ns.Navigator.NavigateToAuctioneer then ns.Navigator.NavigateToAuctioneer() end
		return false
	end
	if pendingPurchase then
		ns.Print("已有交易在处理，请先确认报价或等待成交回执。")
		return false
	end
	if PriceEngine.IsScanning() then PriceEngine.CancelScan() end
	local name = itemName or ns.Compat.GetItemName(itemID) or ("物品 #" .. tostring(itemID))
	readyListing, keyWaitItemID = nil, nil
	local request = { itemID = itemID, status = "searching", name = name, stock = 0, qty = desiredQty }
	searchState = request
	ns.Fire("AH_SEARCH_STATE", request)

	local sb = _G.AuctionHouseFrame and _G.AuctionHouseFrame.SearchBar and _G.AuctionHouseFrame.SearchBar.SearchBox
	if sb and sb.SetText then pcall(sb.SetText, sb, name) end

	local ok, opened = pcall(openAHItemNative, itemID)
	if not ok or not opened then
		-- A browse-only fallback cannot correlate results or safely enable buying.
		local AH = _G.C_AuctionHouse
		local api = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
		if AH and AH.SendBrowseQuery then
			pcall(AH.SendBrowseQuery, { searchString = name, sorts = {}, filters = {} })
		elseif api and api.MultiSearchAdvanced then
			pcall(api.MultiSearchAdvanced, "GearForge", { { searchString = name, isExact = true, quantity = desiredQty or 1 } })
		end
		searchFailed()
		return false
	end
	if C_Timer and C_Timer.After then
		ns.After(6, function()
			if searchState == request and request.status == "searching" then searchFailed() end
		end)
	end
	return true
end

function PriceEngine.GetReadyListing(itemID)
	if not readyListing or (itemID and readyListing.itemID ~= itemID) then return nil end
	return readyListing
end

function PriceEngine.GetPendingPurchase()
	return pendingPurchase
end

-- Never round off copper on a payment button.
function PriceEngine.FormatBuyPrice(copper)
	if not copper or copper <= 0 then return "未知" end
	local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
	return (g > 0 and (g .. "金") or "") .. (s > 0 and (s .. "银") or "") .. (c > 0 and (c .. "铜") or "")
end

-- Return the full cost of the requested quantity, never a partial order.
function PriceEngine.GetBuyQuote(itemID, desiredQty)
	local lst = PriceEngine.GetReadyListing(itemID)
	if not lst then return nil end
	if not lst.isCommodity then return lst.buyoutAmount end -- one identified auction per click
	local qty = max(1, floor(desiredQty or 1))
	if pendingPurchase and pendingPurchase.itemID == itemID and pendingPurchase.qty == qty and pendingPurchase.status == "quoted" then
		return pendingPurchase.total
	end
	local total = 0
	for _, tier in ipairs(lst.tiers) do
		local take = math.min(qty, tier.quantity)
		total = total + take * tier.unitPrice
		qty = qty - take
		if qty == 0 then return total end
	end
end

local function enoughMoney(cost)
	local money, known = ns.Compat.GetMoney()
	if known == false or not money or money < cost then
		ns.Print(known == false and "无法读取钱包余额，已停止购买。" or "当前角色金币不足，已停止购买。")
		return false
	end
	return true
end

local function completePurchase(req, result)
	if pendingPurchase ~= req then return end
	pendingPurchase = nil
	local AH = _G.C_AuctionHouse
	if req.status ~= "submitted" and AH and AH.CancelCommoditiesPurchase then
		pcall(AH.CancelCommoditiesPurchase)
	end
	local row = req.row
	if row and row == ns.ShoppingList.FindByKey(req.key) and row.forGUID == req.forGUID then
		if result == "success" then
			ns.ShoppingList.ResolveUnverified(req.key, true)
		elseif result == "failed" then
			row.unverified = nil
		end
	end
	if result == "success" then
		ns.Print(string.format("已收到成交回执：【%s】x%d（%s）", ns.Compat.GetItemName(req.itemID), req.qty, PriceEngine.FormatBuyPrice(req.total)))
	elseif result == "unknown" then
		ns.Print("未收到可核对的成交回执，请查看邮箱并手动核实，清单进度已保留。")
	else
		ns.Print("购买未完成或报价已失效，请重新查询。")
	end
	endSearch(result == "success" and "idle" or "error")
	ns.Fire("AH_PURCHASE_STATE")
end

local function purchaseTimeout(req)
	if not (C_Timer and C_Timer.After) then return end
	local status = req.status
	ns.After(10, function()
		if pendingPurchase == req and req.status == status then
			completePurchase(req, status == "submitted" and "unknown" or "failed")
		end
	end)
end

local function submitPurchase(req)
	local AH = _G.C_AuctionHouse
	if not enoughMoney(req.total) then
		completePurchase(req, "failed")
		return false
	end
	req.status = "submitted"
	if req.row then req.row.unverified = req.qty end
	local ok, result
	if req.auctionID then
		ok, result = pcall(AH.PlaceBid, req.auctionID, req.total)
	else
		ok, result = pcall(AH.ConfirmCommoditiesPurchase, req.itemID, req.qty)
	end
	if not ok or result == false then
		completePurchase(req, "failed")
		return false
	end
	if pendingPurchase == req then
		ns.Print("购买请求已提交，等待成交回执。")
		purchaseTimeout(req)
		ns.Fire("AH_PURCHASE_STATE", req)
	end
	return true
end

-- Called only from a hardware click. Commodity quotes never authorize payment
-- on their own. The confirmation click must carry the exact displayed amount.
function PriceEngine.QuickBuyReady(itemID, desiredQty, key, displayedTotal)
	local AH = _G.C_AuctionHouse
	if not AH or not PriceEngine.IsAHOpen() then return false end
	local qty = max(1, floor(desiredQty or 1))
	local pending = pendingPurchase
	if pending then
		if pending.status ~= "quoted" or pending.key ~= key or pending.itemID ~= itemID or pending.qty ~= qty
			or pending.total ~= displayedTotal then return false end
		if pending.row and ns.ShoppingList.FindByKey(key) ~= pending.row then
			completePurchase(pending, "failed")
			return false
		end
		return submitPurchase(pending)
	end
	local lst = PriceEngine.GetReadyListing(itemID)
	if not lst then return PriceEngine.SearchItemInAH(itemID, nil, qty) end
	local total = PriceEngine.GetBuyQuote(itemID, qty)
	if not total then
		ns.Print("当前库存不足，请调整数量或重新查询。")
		return false
	end
	if displayedTotal and displayedTotal ~= total then
		ns.Print("价格已变化，请核对最新总价。")
		return false
	end
	if not lst.isCommodity then qty = 1 end
	local row = key and ns.ShoppingList.FindByKey(key)
	if key and (not row or row.itemID ~= itemID or row.unverified or row.qty - row.bought < qty) then return false end
	if not enoughMoney(total) then return false end
	local req = {
		itemID = itemID, qty = qty, key = key, row = row, forGUID = row and row.forGUID,
		total = total, auctionID = lst.auctionID, status = "quoting",
	}
	pendingPurchase = req
	if not lst.isCommodity then return submitPurchase(req) end
	local ok, result = pcall(AH.StartCommoditiesPurchase, itemID, qty)
	if not ok or result == false then
		completePurchase(req, "failed")
		return false
	end
	purchaseTimeout(req)
	ns.Fire("AH_PURCHASE_STATE", req)
	return true
end

---------------------------------------------------------------------------
-- 3. Native Throttled AH Batch Scanner (BOE Equipment + Commodities)
---------------------------------------------------------------------------

function PriceEngine.IsScanning()
	return scan.running == true or browse.running == true
end

function PriceEngine.GetScanStatus()
	if browse.running then
		local cat = browse.categories[browse.catIdx]
		local catLbl = (cat and cat.label) or browse.label or "全类装绑"
		return {
			running = true,
			isBrowse = true,
			label = browse.label,
			done = browse.catIdx,
			total = #browse.categories,
			page = browse.page,
			priced = browse.recorded,
			currentName = string.format("%s 第%d页", catLbl, max(1, browse.page)),
		}
	end
	return {
		running = scan.running,
		isBrowse = false,
		label = scan.label,
		done = scan.priced + (scan.empty or 0) + (scan.failed or 0),
		cached = scan.cached or 0,
		live = scan.priced - (scan.cached or 0),
		empty = scan.empty or 0,
		failed = scan.failed or 0,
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
		ns.Print(string.format("扫价完成，有价 %d/%d（实查 %d · 缓存 %d）· 无货 %d · 未查到 %d。",
			priced, total, priced - scan.cached, scan.cached, scan.empty, scan.failed))
		ns.Fire("SCAN_COMPLETE", priced, total)
		ns.Fire("AUDIT_DIRTY", "ah_scan_complete")
		if type(cb) == "function" then pcall(cb, priced, total) end
	elseif priced > scan.cached or scan.empty > 0 then
		ns.Fire("AUDIT_DIRTY", "ah_scan_partial")
	end
end

local finishBrowseScan
local dispatchNextBrowseCategory
local requestNextBrowsePage

finishBrowseScan = function(cancelled)
	local recorded = browse.recorded
	local label = browse.label
	local fallbackIDs = browse.fallbackIDs
	local cb = browse.onComplete

	browse.running = false
	browse.categories = {}
	browse.catIdx = 0
	browse.page = 0
	browse.recorded = 0
	browse.seenIDs = {}
	browse.inFlight = false
	browse.waitingMore = false
	browse.waitingCat = false
	browse.fallbackIDs = nil
	browse.onComplete = nil
	ns.Fire("SCAN_PROGRESS", PriceEngine.GetScanStatus())

	if cancelled then
		if recorded and recorded > 0 then
			ns.Fire("AUDIT_DIRTY", "ah_browse_partial")
		end
		return
	end

	-- Graceful fallback: if client/server returned 0 browse results, fall back to item-by-item queue
	if (recorded or 0) == 0 and type(fallbackIDs) == "table" and #fallbackIDs > 0 and PriceEngine.IsAHOpen() then
		ns.Print("全类快扫未返回条目，自动切换逐件限流扫价...")
		PriceEngine.StartBatchScan(fallbackIDs, label, cb)
		return
	end

	-- Browse events carry no query ID. Even a "full" page can be a player's
	-- filtered view. Only exact item searches may establish a negative result.
	ns.Print(string.format("全类快扫【%s】完成：收录 %d 件低价，未见物品请逐件查价。", label or "武器+护甲", recorded or 0))
	ns.Fire("SCAN_COMPLETE", recorded or 0, recorded or 0)
	ns.Fire("AUDIT_DIRTY", "ah_browse_complete")
	if type(cb) == "function" then pcall(cb, recorded or 0, recorded or 0) end
end

requestNextBrowsePage = function()
	if not (browse.running and browse.inFlight) then return end
	if not PriceEngine.IsAHOpen() then
		PriceEngine.CancelScan()
		return
	end
	local AH = _G.C_AuctionHouse
	if not (AH and AH.RequestMoreBrowseResults) then
		browse.inFlight = false
		ns.After(0.10, dispatchNextBrowseCategory)
		return
	end
	if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
		browse.waitingMore = true
		local wtToken = browse.token
		ns.After(0.45, function()
			if browse.running and browse.waitingMore and browse.token == wtToken then
				browse.waitingMore = false
				requestNextBrowsePage()
			end
		end)
		return
	end
	browse.waitingMore = false
	browse.token = browse.token + 1
	local myToken = browse.token
	local ok = pcall(AH.RequestMoreBrowseResults)
	if not ok then
		browse.inFlight = false
		ns.After(0.10, dispatchNextBrowseCategory)
		return
	end
	ns.After(4.5, function()
		if browse.running and browse.inFlight and browse.token == myToken then
			browse.inFlight = false
			dispatchNextBrowseCategory()
		end
	end)
end

dispatchNextBrowseCategory = function()
	if not browse.running then return end
	if not PriceEngine.IsAHOpen() then
		PriceEngine.CancelScan()
		return
	end
	if browse.inFlight then return end
	local AH = _G.C_AuctionHouse
	if not (AH and AH.SendBrowseQuery) then
		finishBrowseScan(false)
		return
	end
	if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
		browse.waitingCat = true
		local wtToken = browse.token
		ns.After(0.45, function()
			if browse.running and browse.waitingCat and browse.token == wtToken then
				browse.waitingCat = false
				dispatchNextBrowseCategory()
			end
		end)
		return
	end
	browse.waitingCat = false
	browse.catIdx = browse.catIdx + 1
	local cat = browse.categories[browse.catIdx]
	if not cat then
		finishBrowseScan(false)
		return
	end

	browse.page = 0
	browse.inFlight = true
	browse.waitingMore = false
	browse.token = browse.token + 1
	local myToken = browse.token
	ns.Fire("SCAN_PROGRESS", PriceEngine.GetScanStatus())

	local query = {
		searchString = "",
		sorts = {},
		filters = {},
		itemClassFilters = { { classID = cat.classID, subClassID = cat.subClassID } },
	}
	local ok = pcall(AH.SendBrowseQuery, query)
	if not ok then
		browse.inFlight = false
		ns.After(0.10, dispatchNextBrowseCategory)
		return
	end
	ns.After(4.5, function()
		if browse.running and browse.inFlight and browse.token == myToken then
			browse.inFlight = false
			dispatchNextBrowseCategory()
		end
	end)
end

local function advanceBrowsePage()
	if not (browse.running and browse.inFlight) then return end
	local AH = _G.C_AuctionHouse
	local hasFull
	if AH and AH.HasFullBrowseResults then
		local okF, full = pcall(AH.HasFullBrowseResults)
		if okF then hasFull = full end
	end
	ns.Fire("SCAN_PROGRESS", PriceEngine.GetScanStatus())
	if hasFull ~= false or browse.page >= MAX_BROWSE_PAGES or not (AH and AH.RequestMoreBrowseResults) then
		browse.inFlight = false
		ns.After(0.12, dispatchNextBrowseCategory)
	else
		ns.After(0.08, requestNextBrowsePage)
	end
end

function PriceEngine.StartBrowseCategoryScan(categories, label, opts)
	if not PriceEngine.IsAHOpen() then
		ns.Print("请先打开拍卖行窗口，再点击全扫拍卖行武器与护甲。")
		return false
	end
	if pendingPurchase then
		ns.Print("请先完成当前交易，再开始扫价。")
		return false
	end
	if PriceEngine.IsScanning() then
		local st = PriceEngine.GetScanStatus()
		ns.Print(string.format("正在扫描中（%s）...", st.currentName or st.label or "..."))
		return true
	end
	if type(categories) ~= "table" or #categories == 0 then
		return false
	end
	local AH = _G.C_AuctionHouse
	if not (AH and AH.SendBrowseQuery) then
		if opts and type(opts.fallbackIDs) == "table" and #opts.fallbackIDs > 0 then
			return PriceEngine.StartBatchScan(opts.fallbackIDs, label, opts.onComplete)
		end
		return false
	end

	if searchState.status == "searching" or readyListing then endSearch("idle") end
	browse.running = true
	browse.label = label or "全拍卖行武器+护甲"
	browse.categories = categories
	browse.catIdx = 0
	browse.page = 0
	browse.recorded = 0
	browse.seenIDs = {}
	browse.inFlight = false
	browse.waitingMore = false
	browse.waitingCat = false
	browse.token = browse.token + 1
	browse.fallbackIDs = opts and opts.fallbackIDs or nil
	browse.onComplete = opts and opts.onComplete or nil

	ns.Print(string.format("开始全类快扫【%s】（自动分页拉取全部在售物品，请保持拍卖行打开）...", browse.label))
	ns.Fire("SCAN_PROGRESS", PriceEngine.GetScanStatus())
	dispatchNextBrowseCategory()
	return true
end

function PriceEngine.CancelScan()
	if browse.running then
		browse.token = browse.token + 1
		finishBrowseScan(true)
	end
	if scan.running then
		scan.token = scan.token + 1
		finishScan(true)
	end
end

local dispatchNext
dispatchNext = function()
	if not scan.running then return end
	if not PriceEngine.IsAHOpen() then
		PriceEngine.CancelScan()
		return
	end
	if scan.inFlightItemID then return end
	if scan.idx >= #scan.queue then
		finishScan(false)
		return
	end

	local AH = _G.C_AuctionHouse
	if AH and AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then
		-- A dropped readiness event must not leave the progress bar permanently locked.
		if not scan.waiting then
			scan.waiting = true
			local token = scan.token
			ns.After(6, function()
				if scan.running and scan.waiting and scan.token == token then
					ns.Print("拍卖行暂时繁忙，已停止本轮扫描，请稍后重试。")
					PriceEngine.CancelScan()
				end
			end)
		end
		return
	end

	scan.waiting = false
	scan.idx = scan.idx + 1
	local itemID = scan.queue[scan.idx]
	scan.currentName = (ns.Compat and ns.Compat.GetItemName and ns.Compat.GetItemName(itemID)) or ("#" .. tostring(itemID))
	scan.inFlightItemID = itemID
	scan.token = scan.token + 1
	local myToken = scan.token
	ns.Fire("SCAN_PROGRESS", PriceEngine.GetScanStatus())

	local sent = false
	scan.usesBrowse = false
	if AH and AH.SendSearchQuery and AH.MakeItemKey then
		local ok, result = pcall(function() return AH.SendSearchQuery(AH.MakeItemKey(itemID), {}, false) end)
		sent = ok and result ~= false
	elseif AH and AH.SendBrowseQuery then
		scan.usesBrowse = true
		local ok, result = pcall(AH.SendBrowseQuery, { searchString = scan.currentName, sorts = {}, filters = {} })
		sent = ok and result ~= false
	end

	if not sent then
		PriceEngine.OnScanResult(itemID)
		return
	end

	-- Per-item safety timeout so unlisted items never stall the throttled queue
	ns.After(2.8, function()
		if scan.running and scan.token == myToken and scan.inFlightItemID == itemID then
			-- Timeouts carry no stock information. Preserve the previous observation.
			PriceEngine.OnScanResult(itemID)
		end
	end)
end

function PriceEngine.OnScanResult(itemID, minCopper, confirmedEmpty)
	if not scan.running or scan.inFlightItemID ~= itemID then return end
	if minCopper and minCopper > 0 then
		PriceEngine.RecordPrice(itemID, minCopper, true)
		scan.priced = scan.priced + 1
	elseif confirmedEmpty then
		PriceEngine.RecordUnlisted(itemID)
		scan.empty = scan.empty + 1
	else
		scan.failed = scan.failed + 1
	end
	scan.inFlightItemID = nil
	ns.Fire("SCAN_PROGRESS", PriceEngine.GetScanStatus())
	ns.After(0.10, dispatchNext)
end

function PriceEngine.StartBatchScan(itemIDs, label, onComplete)
	if not PriceEngine.IsAHOpen() then
		ns.Print("请先打开拍卖行窗口，再点击扫描精选装绑或材料物价。")
		return false
	end
	if pendingPurchase then
		ns.Print("请先完成当前交易，再开始扫价。")
		return false
	end
	if PriceEngine.IsScanning() then
		local st = PriceEngine.GetScanStatus()
		ns.Print(string.format("正在扫描中（%s）...", st.currentName or st.label or "..."))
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
			if rec and not rec.unlisted and rec.price and rec.price > 0 and rec.seenAt and rec.seenAt > 0 and now >= rec.seenAt and (now - rec.seenAt) < 600 then
				alreadyFresh = alreadyFresh + 1
			else
				queue[#queue + 1] = iid
			end
		end
	end

	scan.running = true
	scan.label = label or "精选战备"
	scan.queue = queue
	scan.idx = 0
	scan.total = #queue + alreadyFresh
	scan.cached = alreadyFresh
	scan.priced = alreadyFresh
	scan.waiting, scan.empty, scan.failed = false, 0, 0
	scan.inFlightItemID = nil
	scan.currentName = ""
	scan.onComplete = onComplete

	if #queue == 0 then
		finishScan(false)
		return true
	end
	if searchState.status == "searching" or readyListing then endSearch("idle") end
	ns.Print(string.format("开始限流扫描 %d 项%s（请保持拍卖行打开）...", #queue, scan.label))
	ns.Fire("SCAN_PROGRESS", PriceEngine.GetScanStatus())
	dispatchNext()
	return true
end

---------------------------------------------------------------------------
-- 4. Forever 16001 AH Event Listeners (Commodity + Item + Browse + Throttle)
---------------------------------------------------------------------------

-- Some client versions flag an empty first page while the server is still
-- calculating results. Never cache that transient page as a stock observation.
local function confirmedEmpty(n, hasFull, key)
	if n ~= 0 or type(hasFull) ~= "function" then return false end
	local ok, full = pcall(hasFull, key)
	return ok and full == true
end

local function captureSearch(itemID, listing, confirmedEmpty)
	local foreground = searchState.itemID == itemID and searchState.status == "searching"
	if scan.running and scan.inFlightItemID == itemID then
		PriceEngine.OnScanResult(itemID, listing and listing.unitPrice, confirmedEmpty)
	elseif listing then
		PriceEngine.RecordPrice(itemID, listing.unitPrice)
	elseif foreground and confirmedEmpty then
		PriceEngine.RecordUnlisted(itemID)
	end
	if not foreground then return end
	if not listing then
		endSearch(confirmedEmpty and "empty" or "error")
		return
	end
	readyListing = listing
	searchState.status, searchState.stock = "ready", listing.quantity
	ns.Fire("AH_SEARCH_STATE", searchState)
	ns.Fire("AH_LISTING_READY", listing)
end

ns.RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, itemID)
	itemID = ns.Compat.Readable(itemID)
	local AH = _G.C_AuctionHouse
	if not (type(itemID) == "number" and AH and AH.GetNumCommoditySearchResults and AH.GetCommoditySearchResultInfo) then return end
	local n = ns.Compat.Readable(AH.GetNumCommoditySearchResults(itemID))
	if type(n) ~= "number" then return end
	local tiers, stock = {}, 0
	for i = 1, n do
		local info = AH.GetCommoditySearchResultInfo(itemID, i)
		local price = info and ns.Compat.Readable(info.unitPrice)
		local qty = info and ns.Compat.Readable(info.quantity)
		if price and price > 0 and qty and qty > 0 then
			tiers[#tiers + 1] = { unitPrice = price, quantity = qty }
			stock = stock + qty
		end
	end
	table.sort(tiers, function(a, b) return a.unitPrice < b.unitPrice end)
	local listing = tiers[1] and {
		itemID = itemID, isCommodity = true, unitPrice = tiers[1].unitPrice,
		quantity = stock, listingCount = #tiers, tiers = tiers,
	}
	captureSearch(itemID, listing, confirmedEmpty(n, AH.HasFullCommoditySearchResults, itemID))
	local want = searchState.qty
	if listing and listing == readyListing and want and want > 0 and want <= stock then
		local F, M = _G.AuctionHouseFrame, _G.AuctionHouseFrameMixin
		local ev = M and M.Event and M.Event.CommoditiesQuantitySelectionChanged
		if ev and F and F.TriggerEvent then
			ns.After(0, function()
				if listing == readyListing then pcall(F.TriggerEvent, F, ev, want) end
			end)
		end
	end
end)

ns.RegisterEvent("COMMODITY_PRICE_UPDATED", function(_, _, totalPrice)
	local req = pendingPurchase
	if not req or req.auctionID or req.status == "submitted" then return end
	local total = ns.Compat.Readable(totalPrice)
	if type(total) ~= "number" or total <= 0 or not enoughMoney(total) then
		completePurchase(req, "failed")
		return
	end
	req.total, req.status = total, "quoted"
	purchaseTimeout(req)
	ns.Fire("AH_PURCHASE_STATE", req)
end)

ns.RegisterEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", function(_, auctionID)
	local req = pendingPurchase
	if req and req.status == "submitted" and req.auctionID and req.auctionID == ns.Compat.Readable(auctionID) then
		completePurchase(req, "success")
	end
end)

-- COMMODITY_PURCHASE_SUCCEEDED has no identifying payload. A success from
-- another addon or the Blizzard UI must not be assigned to this cart row.
ns.RegisterEvent("COMMODITY_PURCHASED", function(_, itemID, qty)
	local req = pendingPurchase
	if req and req.status == "submitted" and not req.auctionID
		and req.itemID == ns.Compat.Readable(itemID) and req.qty == ns.Compat.Readable(qty) then
		completePurchase(req, "success")
	end
end)

local function commodityFailed()
	local req = pendingPurchase
	-- An unkeyed failure can also come from another purchase in the native UI.
	-- After submission keep the order blocked until the player has checked it.
	if req and not req.auctionID then
		completePurchase(req, req.status == "submitted" and "unknown" or "failed")
	end
end
ns.RegisterEvent("COMMODITY_PURCHASE_FAILED", commodityFailed)
ns.RegisterEvent("COMMODITY_PRICE_UNAVAILABLE", commodityFailed)
ns.RegisterEvent("COMMODITY_PRICE_UNAVAILABLE_SELF_FOUND", commodityFailed)

ns.RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED", function(_, itemKey)
	local AH = _G.C_AuctionHouse
	local itemID = type(itemKey) == "table" and ns.Compat.Readable(itemKey.itemID)
	if not (itemID and AH and AH.GetNumItemSearchResults and AH.GetItemSearchResultInfo) then return end
	local n = ns.Compat.Readable(AH.GetNumItemSearchResults(itemKey))
	if type(n) ~= "number" then return end
	local best, auctionID, count = nil, nil, 0
	for i = 1, n do
		local info = AH.GetItemSearchResultInfo(itemKey, i)
		local price = info and ns.Compat.Readable(info.buyoutAmount)
		local id = info and ns.Compat.Readable(info.auctionID)
		if price and price > 0 and id then
			count = count + 1
			if not best or price < best then best, auctionID = price, id end
		end
	end
	captureSearch(itemID, best and {
		itemID = itemID, isCommodity = false, auctionID = auctionID, buyoutAmount = best,
		unitPrice = best, quantity = count, listingCount = count, itemKey = itemKey,
	}, confirmedEmpty(n, AH.HasFullItemSearchResults, itemKey))
end)

local function ingestBrowseBatch(entries, isActiveBrowse)
	local minByItem = {}
	local targetID = (not isActiveBrowse and scan.running and scan.usesBrowse) and scan.inFlightItemID or nil
	local foundPrice = nil
	for _, info in ipairs(entries) do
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
	local anyRecorded = false
	for iid, mp in pairs(minByItem) do
		if isActiveBrowse then
			local prev = browse.seenIDs[iid]
			if not prev then
				browse.seenIDs[iid] = mp
				browse.recorded = browse.recorded + 1
				PriceEngine.RecordPrice(iid, mp, true)
				anyRecorded = true
			elseif mp < prev then
				browse.seenIDs[iid] = mp
				PriceEngine.RecordPrice(iid, mp, true)
				anyRecorded = true
			end
		elseif iid ~= targetID then
			PriceEngine.RecordPrice(iid, mp, true)
			anyRecorded = true
		end
	end
	return anyRecorded, foundPrice
end

local function browseEntries(added)
	if type(added) == "table" and #added > 0 then return added end
	local AH = _G.C_AuctionHouse
	if not AH then return end
	if AH.GetBrowseResults then
		local ok, entries = pcall(AH.GetBrowseResults)
		if ok and type(entries) == "table" then return entries end
	end
	if not (AH.GetNumBrowseResults and AH.GetBrowseResultInfo) then return end
	local entries = {}
	for i = 1, ns.Compat.Readable(AH.GetNumBrowseResults()) or 0 do
		entries[#entries + 1] = AH.GetBrowseResultInfo(i)
	end
	return entries
end

local function matchesCategory(entries, category)
	if #entries == 0 then return true end
	local known = false
	for _, info in ipairs(entries) do
		local iid = info.itemKey and ns.Compat.Readable(info.itemKey.itemID)
		local item = ns.Items and ns.Items[iid]
		local cls = item and item.cls
		if not cls and iid then
			local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
			if instant then cls = select(6, instant(iid)) end
		end
		if cls and cls ~= category.classID then return false end
		if cls then known = true end
	end
	return known
end

local function captureBrowse(entries)
	if not entries then return end
	if browse.running and browse.inFlight then
		if not matchesCategory(entries, browse.categories[browse.catIdx]) then return end
		browse.page = browse.page + 1
		ingestBrowseBatch(entries, true)
		advanceBrowsePage()
		return
	end
	local targetID = scan.running and scan.usesBrowse and scan.inFlightItemID or nil
	local anyRecorded, foundPrice = ingestBrowseBatch(entries, false)
	if targetID and foundPrice then
		PriceEngine.OnScanResult(targetID, foundPrice)
	elseif anyRecorded and not PriceEngine.IsScanning() then
		ns.Fire("AUDIT_DIRTY", "ah_browse_passive")
	end
end

ns.RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
	captureBrowse(browseEntries())
end)

ns.RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function(_, added)
	captureBrowse(browseEntries(added))
end)

ns.RegisterEvent("ITEM_KEY_ITEM_INFO_RECEIVED", function(_, itemID)
	if keyWaitItemID and itemID == keyWaitItemID then
		local ok, opened = pcall(openAHItemNative, itemID)
		if not ok or not opened then searchFailed() end
	end
end)

ns.RegisterEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
	if browse.running then
		if browse.waitingMore then
			browse.waitingMore = false
			requestNextBrowsePage()
			return
		elseif browse.waitingCat then
			browse.waitingCat = false
			dispatchNextBrowseCategory()
			return
		end
	end
	if scan.running and not scan.inFlightItemID then
		dispatchNext()
	end
end)

ns.RegisterEvent("AUCTION_HOUSE_CLOSED", function()
	keyWaitItemID = nil
	readyListing = nil
	if pendingPurchase then completePurchase(pendingPurchase, pendingPurchase.status == "submitted" and "unknown" or "failed") end
	searchState = { itemID = nil, status = "idle", name = "", stock = 0 }
	if PriceEngine.IsScanning() then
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
