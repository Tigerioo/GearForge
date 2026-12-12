-- GearForge UI/AHCompanion.lua
-- Redesigned Obsidian Forge Auction House Companion Panel (360 x 504):
--   * Tab 1 (购物清单): Cross-character account shopping list with live wallet/total strip,
--       smart sequential Hero CTA ("一键搜索下一待购" -> "查询中..." -> "一键购买" / "无货 -> 跳过搜下一件"),
--       32x32 quality-bordered icons with native GameTooltip hover, and 1-click scan/clear.
--   * Tab 2 (装绑排行): Smart Bank-Alt vs Main scan controls, visual scan progress bar,
--       quick filters ("全部" / "仅看有货" / "S/A高性价"), 32x32 tooltips, per-row 1-click Buy & "+单".
--   * Tab 3 (食药排行): Full beneficial Food / Elixir / Weapon Oil & Scroll coverage with 1-click AH scan,
--       cost-effectiveness S/A/B/C ranking, and 1-click Buy & "+单".
--   * Automatic CraftForge co-existence (wide screen side-by-side / compact screen 2-tab switcher bar).

local _, ns = ...

local AHCompanion = {}
ns.AHCompanion = AHCompanion

local ipairs, floor, max, min, pcall = ipairs, math.floor, math.max, math.min, pcall

local PANEL_W = 360
local PANEL_H = 504

local panel
local switcher
local boeRows = {}
local BOE_PAGE_SIZE = 24
local boeLimit = BOE_PAGE_SIZE
local cartRows = {}
local activeMode = "boe"     -- "cart" | "boe" | "food"
local boeFilter = "all"      -- "all" | "priced" | "sa"
local foodCat = "food"       -- "food" | "elixir" | "weapon"
local foodSort = "value"     -- "value" | "power" | "cheap"
local skippedCartKeys = {}   -- [cartKey] = true when player skipped an out-of-stock item this AH session
local cfHooked = false
local dockChoice = nil       -- nil (auto) | "gear" | "craft"
local internalToggle = false

function AHCompanion.GetFrame() return panel end
function AHCompanion.GetSwitcher() return switcher end
function AHCompanion.GetMode() return activeMode end
function AHCompanion.GetBOEFilter() return boeFilter end
function AHCompanion.GetFoodCategory() return foodCat end
function AHCompanion.GetFoodSort() return foodSort end

function AHCompanion.SetBOEFilter(fk)
	if fk == "all" or fk == "priced" or fk == "sa" then
		boeFilter = fk
		AHCompanion.Refresh()
	end
end

function AHCompanion.SetFoodCategory(cat)
	if cat == "food" or cat == "elixir" or cat == "weapon" then
		foodCat = cat
		AHCompanion.Refresh()
	end
end

function AHCompanion.SetFoodSort(sm)
	if sm == "value" or sm == "power" or sm == "cheap" then
		foodSort = sm
		AHCompanion.Refresh()
	end
end

function AHCompanion.OpenCart()
	activeMode = "cart"
	dockChoice = "gear"
	AHCompanion.Refresh()
end

function AHCompanion.OpenBOE()
	activeMode = "boe"
	dockChoice = "gear"
	AHCompanion.Refresh()
end

function AHCompanion.OpenFood(cat)
	activeMode = "food"
	if cat == "food" or cat == "elixir" or cat == "weapon" then foodCat = cat end
	dockChoice = "gear"
	AHCompanion.Refresh()
end

local function createPanel()
	if panel or type(CreateFrame) ~= "function" then return end
	local T = ns.Theme

	panel = CreateFrame("Frame", "GearForgeAHCompanion", UIParent)
	panel:SetSize(PANEL_W, PANEL_H)
	panel:SetFrameStrata("HIGH")
	if panel.SetToplevel then panel:SetToplevel(true) end
	panel:SetClampedToScreen(true)
	panel:SetMovable(true)
	panel:EnableMouse(true)
	panel:RegisterForDrag("LeftButton")
	panel:SetScript("OnDragStart", function(self)
		self._userDragged = true
		self:StartMoving()
	end)
	panel:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
	T.StylePanel(panel, T.Colors.bg, T.Colors.borderAccent, { topSheen = true, accentBar = true, accentColor = T.Colors.amber })
	panel:SetScale(ns.GetUIScale and ns.GetUIScale() or 1.0)
	panel:Hide()

	-- 1. Header Bar
	local hdr = CreateFrame("Frame", nil, panel)
	hdr:SetHeight(34)
	hdr:SetPoint("TOPLEFT", panel, "TOPLEFT", 1, -1)
	hdr:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -1, -1)
	T.StylePanel(hdr, T.Colors.bgHeader, T.Colors.divider)

	local logo = T.CreateGlyph(hdr, "forge", 11, T.Colors.amber)
	logo:SetPoint("LEFT", hdr, "LEFT", 10, 0)

	local title = T.CreateFontString(hdr, 12, T.Colors.amberBright, "LEFT")
	title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
	title:SetText("战备工坊 · 拍卖行助手")
	panel._title = title

	local closeBtn = T.CreateIconButton(hdr, 20, "close", T.Colors.textSub, "关闭拍卖行伴随面板")
	closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -7, 0)
	closeBtn:SetScript("OnClick", function()
		panel:Hide()
		if switcher then switcher:Hide() end
	end)

	local budgetBtn = T.CreateGhostButton(hdr, 84, 20, "预算 10金", T.Colors.jade, true)
	budgetBtn:SetPoint("RIGHT", closeBtn, "LEFT", -5, 0)
	budgetBtn:SetScript("OnClick", function()
		local db = ns.GetDB()
		local cur = ns.BUDGET_MODES[db.budget or "balanced"] or ns.BUDGET_MODES.balanced
		db.budget = cur.next
		ns.Print("拍卖行预算守卫已切换为：" .. ns.BUDGET_MODES[db.budget].label)
		ns.UpgradeAggregator.RunAudit()
		AHCompanion.Refresh()
	end)
	panel._budgetBtn = budgetBtn

	-- 2. Mode Tabs: 购物清单 | 装绑排行 | 食药排行 (108x3 + 12 = 336)
	local cartTab = T.CreateGhostButton(panel, 108, 24, "购物清单", T.Colors.jade, true)
	cartTab:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -41)
	cartTab:SetScript("OnClick", function()
		activeMode = "cart"
		AHCompanion.Refresh()
	end)
	panel._cartTab = cartTab

	local boeTab = T.CreateGhostButton(panel, 108, 24, "装绑排行", T.Colors.amberBright, true)
	boeTab:SetPoint("LEFT", cartTab, "RIGHT", 6, 0)
	boeTab:SetScript("OnClick", function()
		activeMode = "boe"
		AHCompanion.Refresh()
	end)
	panel._boeTab = boeTab

	local foodTab = T.CreateGhostButton(panel, 108, 24, "食药排行", T.Colors.green, true)
	foodTab:SetPoint("LEFT", boeTab, "RIGHT", 6, 0)
	foodTab:SetScript("OnClick", function()
		activeMode = "food"
		AHCompanion.Refresh()
	end)
	panel._foodTab = foodTab

	-- 3. Visual Batch Scan Progress Bar (shown cleanly ONLY while scanning!)
	local progBar = CreateFrame("Frame", nil, panel)
	progBar:SetSize(336, 26)
	progBar:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -71)
	T.StylePanel(progBar, T.Colors.bgInset, T.Colors.borderJade)

	local progFill = progBar:CreateTexture(nil, "ARTWORK")
	progFill:SetTexture(T.WHITE)
	progFill:SetVertexColor(T.Unpack(T.Colors.jadeBg))
	progFill:SetPoint("TOPLEFT", progBar, "TOPLEFT", 1, -1)
	progFill:SetPoint("BOTTOMLEFT", progBar, "BOTTOMLEFT", 1, 1)
	progFill:SetWidth(4)
	progBar._fill = progFill

	local progText = T.CreateFontString(progBar, 10, T.Colors.jade, "LEFT")
	progText:SetPoint("LEFT", progBar, "LEFT", 8, 0)
	progText:SetWidth(270)
	progText:SetWordWrap(false)
	progBar._text = progText

	local cancelScanBtn = T.CreateGhostButton(progBar, 46, 18, "取消", T.Colors.red, true)
	cancelScanBtn:SetPoint("RIGHT", progBar, "RIGHT", -4, 0)
	cancelScanBtn:SetScript("OnClick", function()
		ns.PriceEngine.CancelScan()
		AHCompanion.Refresh()
	end)
	progBar:Hide()
	panel._progBar = progBar

	-- 4A. Cart Mode Action Deck
	local cartDeck = CreateFrame("Frame", nil, panel)
	cartDeck:SetSize(336, 82)
	cartDeck:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -71)

	local cartSummaryL = T.CreateFontString(cartDeck, 10, T.Colors.textSub, "LEFT")
	cartSummaryL:SetPoint("TOPLEFT", cartDeck, "TOPLEFT", 2, -2)
	cartSummaryL:SetWidth(204)
	cartSummaryL:SetWordWrap(false)
	cartDeck._sumL = cartSummaryL

	local cartSummaryR = T.CreateFontString(cartDeck, 10, T.Colors.green, "RIGHT")
	cartSummaryR:SetPoint("TOPRIGHT", cartDeck, "TOPRIGHT", -2, -2)
	cartSummaryR:SetWidth(124)
	cartSummaryR:SetWordWrap(false)
	cartDeck._sumR = cartSummaryR

	local heroBuyBtn = T.CreatePrimaryButton(cartDeck, 336, 30, "一键搜索下一待购")
	heroBuyBtn:SetPoint("TOPLEFT", cartDeck, "TOPLEFT", 0, -20)
	panel._heroBuyBtn = heroBuyBtn

	local cartScanBtn = T.CreateGhostButton(cartDeck, 116, 22, "扫描清单物价", T.Colors.jade, true)
	cartScanBtn:SetPoint("TOPLEFT", cartDeck, "TOPLEFT", 0, -56)
	cartScanBtn:SetScript("OnClick", function()
		if ns.PriceEngine.IsScanning() then
			ns.PriceEngine.CancelScan()
			AHCompanion.Refresh()
		elseif ns.ShoppingList then
			ns.ShoppingList.ScanAllPrices()
		end
	end)
	panel._cartScanBtn = cartScanBtn

	local cartFullGearBtn = T.CreateGhostButton(cartDeck, 128, 22, "全扫武器+护甲", T.Colors.amberBright, true)
	cartFullGearBtn:SetPoint("LEFT", cartScanBtn, "RIGHT", 6, 0)
	cartFullGearBtn:SetScript("OnClick", function()
		if ns.PriceEngine.IsScanning() then
			ns.PriceEngine.CancelScan()
			AHCompanion.Refresh()
		elseif ns.AHUpgradeScanner and ns.AHUpgradeScanner.StartFullGearScan then
			ns.AHUpgradeScanner.StartFullGearScan()
		end
	end)
	panel._cartFullGearBtn = cartFullGearBtn

	local clearDoneBtn = T.CreateGhostButton(cartDeck, 80, 22, "清空已购", T.Colors.textSub, true)
	clearDoneBtn:SetPoint("LEFT", cartFullGearBtn, "RIGHT", 6, 0)
	clearDoneBtn:SetScript("OnClick", function()
		if ns.ShoppingList then
			local n = ns.ShoppingList.ClearBought()
			skippedCartKeys = {}
			if n > 0 then ns.Print("已清理 " .. tostring(n) .. " 项已购记录。") end
			AHCompanion.Refresh()
		end
	end)
	panel._clearDoneBtn = clearDoneBtn
	panel._cartDeck = cartDeck

	-- 4B. BOE Mode Action Deck (Full AH Weapon+Armor Scan + Alt Proxy Scan + 3 Quick Filters)
	local boeDeck = CreateFrame("Frame", nil, panel)
	boeDeck:SetSize(336, 56)
	boeDeck:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -71)

	local scanBtn = T.CreateGhostButton(boeDeck, 336, 26, "一键全扫拍卖行武器+护甲", T.Colors.jade, true)
	scanBtn:SetPoint("TOPLEFT", boeDeck, "TOPLEFT", 0, 0)
	scanBtn:SetScript("OnClick", function()
		if ns.PriceEngine.IsScanning() then
			ns.PriceEngine.CancelScan()
			AHCompanion.Refresh()
		else
			ns.AHUpgradeScanner.StartScan()
		end
	end)
	panel._scanBtn = scanBtn

	local altScanBtn = T.CreateGhostButton(boeDeck, 164, 26, "替大号扫价", T.Colors.amberBright, true)
	altScanBtn:SetPoint("TOPRIGHT", boeDeck, "TOPRIGHT", 0, 0)
	altScanBtn:SetScript("OnClick", function()
		if ns.PriceEngine.IsScanning() then
			ns.PriceEngine.CancelScan()
			AHCompanion.Refresh()
		else
			ns.AHUpgradeScanner.StartSharedAltScan()
		end
	end)
	altScanBtn:Hide()
	panel._altScanBtn = altScanBtn

	local fAllBtn = T.CreateGhostButton(boeDeck, 108, 22, "全部候选", T.Colors.textSub, true)
	fAllBtn:SetPoint("TOPLEFT", boeDeck, "TOPLEFT", 0, -32)
	fAllBtn:SetScript("OnClick", function() AHCompanion.SetBOEFilter("all") end)

	local fPricedBtn = T.CreateGhostButton(boeDeck, 108, 22, "仅看有货", T.Colors.jade, true)
	fPricedBtn:SetPoint("LEFT", fAllBtn, "RIGHT", 6, 0)
	fPricedBtn:SetScript("OnClick", function() AHCompanion.SetBOEFilter("priced") end)

	local fSABtn = T.CreateGhostButton(boeDeck, 108, 22, "S/A 高性价", T.Colors.amberBright, true)
	fSABtn:SetPoint("LEFT", fPricedBtn, "RIGHT", 6, 0)
	fSABtn:SetScript("OnClick", function() AHCompanion.SetBOEFilter("sa") end)

	boeDeck._filters = { all = fAllBtn, priced = fPricedBtn, sa = fSABtn }
	panel._boeDeck = boeDeck

	-- 4C. Food / Consumables Ranking Action Deck (Full Coverage Scan + Sort + 3 Categories)
	local foodDeck = CreateFrame("Frame", nil, panel)
	foodDeck:SetSize(336, 78)
	foodDeck:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -71)

	local foodScanBtn = T.CreateGhostButton(foodDeck, 228, 26, "一键扫全部食物价格", T.Colors.green, true)
	foodScanBtn:SetPoint("TOPLEFT", foodDeck, "TOPLEFT", 0, 0)
	foodScanBtn:SetScript("OnClick", function()
		if ns.PriceEngine.IsScanning() then
			ns.PriceEngine.CancelScan()
			AHCompanion.Refresh()
		elseif ns.ConsumableAdvisor and ns.ConsumableAdvisor.StartScan then
			ns.ConsumableAdvisor.StartScan(foodCat)
		end
	end)
	panel._foodScanBtn = foodScanBtn

	local foodSortBtn = T.CreateGhostButton(foodDeck, 100, 26, "排序:性价比", T.Colors.amberBright, true)
	foodSortBtn:SetPoint("LEFT", foodScanBtn, "RIGHT", 8, 0)
	foodSortBtn:SetScript("OnClick", function()
		if foodSort == "value" then foodSort = "power"
		elseif foodSort == "power" then foodSort = "cheap"
		else foodSort = "value" end
		AHCompanion.Refresh()
	end)
	panel._foodSortBtn = foodSortBtn

	local cFoodBtn = T.CreateGhostButton(foodDeck, 108, 22, "食物", T.Colors.green, true)
	cFoodBtn:SetPoint("TOPLEFT", foodDeck, "TOPLEFT", 0, -32)
	cFoodBtn:SetScript("OnClick", function() AHCompanion.SetFoodCategory("food") end)

	local cElixBtn = T.CreateGhostButton(foodDeck, 108, 22, "药剂/合剂", T.Colors.jade, true)
	cElixBtn:SetPoint("LEFT", cFoodBtn, "RIGHT", 6, 0)
	cElixBtn:SetScript("OnClick", function() AHCompanion.SetFoodCategory("elixir") end)

	local cWeapBtn = T.CreateGhostButton(foodDeck, 108, 22, "武器/卷轴", T.Colors.amberBright, true)
	cWeapBtn:SetPoint("LEFT", cElixBtn, "RIGHT", 6, 0)
	cWeapBtn:SetScript("OnClick", function() AHCompanion.SetFoodCategory("weapon") end)

	local foodSumTxt = T.CreateFontString(foodDeck, 10, T.Colors.textSub, "LEFT")
	foodSumTxt:SetPoint("TOPLEFT", foodDeck, "TOPLEFT", 2, -60)
	foodSumTxt:SetWidth(332)
	foodSumTxt:SetWordWrap(false)
	foodDeck._sumTxt = foodSumTxt
	foodDeck._cats = { food = cFoodBtn, elixir = cElixBtn, weapon = cWeapBtn }
	foodDeck:Hide()
	panel._foodDeck = foodDeck

	-- 5. Divider + Scroll Area + Footer
	local div1 = T.CreateDivider(panel)
	div1:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -158)
	div1:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -158)
	panel._div1 = div1

	local scroll, child = T.CreateSmoothScroll(panel)
	scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -164)
	scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -10, 38)
	panel._scroll = scroll
	panel._child = child
	local more = T.CreateGhostButton(child, 328, 24, "显示更多", T.Colors.jade, true)
	more:SetScript("OnClick", function()
		boeLimit = boeLimit + BOE_PAGE_SIZE
		AHCompanion.Refresh()
	end)
	panel._showMore = more

	local div2 = T.CreateDivider(panel)
	div2:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 10, 32)
	div2:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -10, 32)

	local foot = T.CreateFontString(panel, 10, T.Colors.textDim, "LEFT")
	foot:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 12, 9)
	foot:SetWidth(336)
	foot:SetWordWrap(false)
	panel._foot = foot
end

---------------------------------------------------------------------------
-- CraftForge Co-Existence Smart Docking & Compact Switcher Bar
---------------------------------------------------------------------------

local function isCraftForgeSidebarActive()
	local cf = _G.CraftForgeAuctionSidebar
	if not cf then return false end
	return (cf.IsShown and cf:IsShown()) or (cf._gfWasCoexisting == true)
end

local function hasSideBySideRoom(cf)
	local uiRight = (UIParent and UIParent.GetRight and UIParent:GetRight())
		or (UIParent and UIParent.GetWidth and UIParent:GetWidth()) or 1600
	local cfRight = cf and cf.GetRight and cf:GetRight()
	if not cfRight or cfRight <= 0 then
		local ah = (_G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown() and _G.AuctionHouseFrame)
			or (_G.AuctionFrame and _G.AuctionFrame:IsShown() and _G.AuctionFrame)
		local ahRight = (ah and ah.GetRight and ah:GetRight()) or 840
		local cfW = (cf and cf.GetWidth and cf:GetWidth()) or 320
		cfRight = ahRight + 6 + cfW
	end
	local scale = (ns.GetUIScale and ns.GetUIScale()) or 1.0
	return (cfRight + 6 + PANEL_W * scale) <= (uiRight - 8)
end

local function ensureSwitcher()
	if switcher or type(CreateFrame) ~= "function" then return end
	local T = ns.Theme
	switcher = CreateFrame("Frame", "GearForgeAHDockSwitcher", UIParent)
	switcher:SetSize(PANEL_W, 26)
	switcher:SetFrameStrata("HIGH")
	switcher:SetClampedToScreen(true)
	T.StylePanel(switcher, T.Colors.bgHeader, T.Colors.borderAccent)
	switcher:SetScale(ns.GetUIScale and ns.GetUIScale() or 1.0)

	local cfBtn = T.CreateGhostButton(switcher, 172, 20, "匠途工坊 (专业材料)", T.Colors.jade, true)
	cfBtn:SetPoint("LEFT", switcher, "LEFT", 5, 0)
	cfBtn:SetScript("OnClick", function()
		dockChoice = "craft"
		AHCompanion.Refresh()
	end)
	switcher._cfBtn = cfBtn

	local gfBtn = T.CreateGhostButton(switcher, 172, 20, "战备工坊 (清单/装绑)", T.Colors.amberBright, true)
	gfBtn:SetPoint("LEFT", cfBtn, "RIGHT", 6, 0)
	gfBtn:SetScript("OnClick", function()
		dockChoice = "gear"
		AHCompanion.Refresh()
	end)
	switcher._gfBtn = gfBtn

	switcher:Hide()
end

local function hookCraftForgeSidebar()
	local cf = _G.CraftForgeAuctionSidebar
	if not cf or cfHooked or not cf.HookScript then return end
	cfHooked = true
	cf:HookScript("OnShow", function()
		if internalToggle then return end
		cf._gfWasCoexisting = true
		if ns.PriceEngine and ns.PriceEngine.IsAHOpen() then
			AHCompanion.Refresh()
		end
	end)
	cf:HookScript("OnHide", function()
		if internalToggle then return end
		cf._gfWasCoexisting = false
		if switcher and switcher:IsShown() and dockChoice ~= "gear" then
			switcher:Hide()
		end
		if panel and panel:IsShown() and ns.PriceEngine and ns.PriceEngine.IsAHOpen() then
			AHCompanion.Refresh()
		end
	end)
end

---------------------------------------------------------------------------
-- Pooled Rich Item Cards (32x32 Quality Icon + Native GameTooltip + Instant Buy)
---------------------------------------------------------------------------

local function showItemTooltip(owner, itemID)
	if not (GameTooltip and itemID) then return end
	GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
	if GameTooltip.SetItemByID then
		pcall(GameTooltip.SetItemByID, GameTooltip, itemID)
	elseif GameTooltip.SetHyperlink then
		pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. tostring(itemID))
	end
	if GameTooltip.AddLine then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("左键：在拍卖行搜索 | 右键：弹窗复制物品名称", 0.26, 0.83, 0.77, true)
	end
	GameTooltip:Show()
end

local function acquireBOERow(idx, parent)
	local row = boeRows[idx]
	if not row then
		local T = ns.Theme
		row = CreateFrame("Button", nil, parent)
		row:SetSize(328, 56)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		T.StylePanel(row, T.Colors.bgSubCard, T.Colors.border, { accentBar = true, accentColor = T.Colors.amber })

		local icBtn = CreateFrame("Frame", nil, row)
		icBtn:SetSize(32, 32)
		icBtn:SetPoint("LEFT", row, "LEFT", 10, 0)
		T.StylePanel(icBtn, T.Colors.bgInset, T.Colors.border)
		local icTex = icBtn:CreateTexture(nil, "ARTWORK")
		icTex:SetPoint("TOPLEFT", icBtn, "TOPLEFT", 2, -2)
		icTex:SetPoint("BOTTOMRIGHT", icBtn, "BOTTOMRIGHT", -2, 2)
		icTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		icBtn._tex = icTex
		row._icBtn = icBtn

		local title = T.CreateFontString(row, 11, T.Colors.text, "LEFT")
		title:SetPoint("TOPLEFT", icBtn, "TOPRIGHT", 7, 2)
		title:SetWidth(174)
		title:SetWordWrap(false)
		row._title = title

		local sub = T.CreateFontString(row, 10, T.Colors.textSub, "LEFT")
		sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
		sub:SetWidth(174)
		sub:SetWordWrap(false)
		row._sub = sub

		local rightTop = T.CreateFontString(row, 11, T.Colors.green, "RIGHT")
		rightTop:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -7)
		rightTop:SetWidth(94)
		rightTop:SetWordWrap(false)
		row._rightTop = rightTop

		local addBtn = T.CreateGhostButton(row, 38, 19, "+单", T.Colors.jade, true)
		addBtn:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 6)
		row._addBtn = addBtn

		local actBtn = T.CreateGhostButton(row, 52, 19, "查价", T.Colors.amberBright, true)
		actBtn:SetPoint("RIGHT", addBtn, "LEFT", -4, 0)
		row._actBtn = actBtn

		row:SetScript("OnEnter", function(self)
			if not self._highlighted then self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgHover)) end
			showItemTooltip(self, self._itemID)
		end)
		row:SetScript("OnLeave", function(self)
			self._gfBg:SetVertexColor(T.Unpack(self._highlighted and T.Colors.bgCard or T.Colors.bgSubCard))
			if GameTooltip then GameTooltip:Hide() end
		end)

		boeRows[idx] = row
	end
	row:SetParent(parent)
	return row
end

local function acquireCartRow(idx, parent)
	local row = cartRows[idx]
	if not row then
		local T = ns.Theme
		row = CreateFrame("Button", nil, parent)
		row:SetSize(328, 56)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		T.StylePanel(row, T.Colors.bgSubCard, T.Colors.border, { accentBar = true, accentColor = T.Colors.jade })

		local icBtn = CreateFrame("Frame", nil, row)
		icBtn:SetSize(32, 32)
		icBtn:SetPoint("LEFT", row, "LEFT", 10, 0)
		T.StylePanel(icBtn, T.Colors.bgInset, T.Colors.border)
		local icTex = icBtn:CreateTexture(nil, "ARTWORK")
		icTex:SetPoint("TOPLEFT", icBtn, "TOPLEFT", 2, -2)
		icTex:SetPoint("BOTTOMRIGHT", icBtn, "BOTTOMRIGHT", -2, 2)
		icTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		icBtn._tex = icTex
		row._icBtn = icBtn

		local title = T.CreateFontString(row, 11, T.Colors.text, "LEFT")
		title:SetPoint("TOPLEFT", icBtn, "TOPRIGHT", 7, 2)
		title:SetWidth(168)
		title:SetWordWrap(false)
		row._title = title

		local sub = T.CreateFontString(row, 10, T.Colors.textSub, "LEFT")
		sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
		sub:SetWidth(168)
		sub:SetWordWrap(false)
		row._sub = sub

		local doneBtn = T.CreateGhostButton(row, 38, 22, "已购", T.Colors.textSub, true)
		doneBtn:SetPoint("RIGHT", row, "RIGHT", -6, 0)
		row._doneBtn = doneBtn

		local buyBtn = T.CreateGhostButton(row, 56, 22, "搜索", T.Colors.amberBright, true)
		buyBtn:SetPoint("RIGHT", doneBtn, "LEFT", -4, 0)
		row._buyBtn = buyBtn

		row:SetScript("OnEnter", function(self)
			if not self._highlighted then self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgHover)) end
			showItemTooltip(self, self._itemID)
		end)
		row:SetScript("OnLeave", function(self)
			self._gfBg:SetVertexColor(T.Unpack(self._highlighted and T.Colors.bgCard or T.Colors.bgSubCard))
			if GameTooltip then GameTooltip:Hide() end
		end)

		cartRows[idx] = row
	end
	row:SetParent(parent)
	return row
end

local function hideRows(pool, fromIdx)
	for i = fromIdx, #pool do pool[i]:Hide() end
end

local function getItemQualityColor(itemID)
	local T = ns.Theme
	local it = ns.Items and ns.Items[itemID]
	local q = it and it.q or 2
	if q == 4 then return T.Colors.epic, T.QualityHex(4)
	elseif q == 3 then return T.Colors.rare, T.QualityHex(3)
	elseif q == 2 then return T.Colors.uncommon, T.QualityHex(2)
	end
	return T.Colors.border, "|cffFFFFFF"
end

local function getNextActivePending(items)
	for _, it in ipairs(items) do
		if not it.done and not it.unverified and not skippedCartKeys[it.key] then
			return it
		end
	end
	return nil
end

local function updateScanProgressBar(sc)
	if sc and sc.running then
		if sc.isBrowse then
			local totalC = max(1, sc.total or 2)
			local doneC = max(1, sc.done or 1)
			local subFrac = min(0.85, (sc.page or 0) * 0.08)
			local pct = min(0.98, ((doneC - 1) + 0.15 + subFrac) / totalC)
			panel._progBar._fill:SetWidth(max(18, floor(pct * 278)))
			panel._progBar._text:SetText(string.format("全扫 %s · 已录 %d 件低价",
				sc.currentName or sc.label or "武器+护甲", sc.priced or 0))
		else
			local pct = (sc.total and sc.total > 0) and (sc.done / sc.total) or 0
			panel._progBar._fill:SetWidth(max(4, floor(pct * 278)))
			local lbl = (sc.label and sc.label ~= "") and (sc.label .. " ") or ""
			panel._progBar._text:SetText(string.format("%s%d/%d · 出价%d · %s",
				lbl, sc.done or 0, sc.total or 0, sc.priced or 0, sc.currentName or "..."))
		end
		panel._progBar:Show()
		return 32
	end
	panel._progBar:Hide()
	return 0
end

local function layoutDeckAndScroll(deck, deckH, extraTop)
	local deckY = -71 - (extraTop or 0)
	deck:ClearAllPoints()
	deck:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, deckY)
	local divY = deckY - deckH - 5
	panel._div1:ClearAllPoints()
	panel._div1:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, divY)
	panel._div1:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, divY)
	panel._scroll:ClearAllPoints()
	panel._scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, divY - 6)
	panel._scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -10, 38)
end

---------------------------------------------------------------------------
-- Render Tab 1: Cross-Character Shopping List
---------------------------------------------------------------------------

-- Bind the amount actually shown on this row. Never turn a search click
-- into a payment because a new result arrived between rendering and clicking.
local function bindBuyButton(btn, iid, name, qty, key, ready, searching, unavailable)
	local PE = ns.PriceEngine
	local req = PE.GetPendingPurchase()
	local total = ready and PE.GetBuyQuote(iid, qty)
	local confirm = req and req.status == "quoted" and req.itemID == iid and req.key == key and req.qty == qty
	if req and not confirm then
		btn:SetLabel(req.status == "submitted" and "待回执" or "锁价中")
		btn:SetActive(false)
		btn:SetScript("OnClick", nil)
	elseif total then
		btn:SetLabel(confirm and "确认买" or (ready.isCommodity and "锁价" or "一键买"))
		btn:SetActive(true)
		btn:SetScript("OnClick", function() PE.QuickBuyReady(iid, qty, key, total) end)
	elseif searching then
		btn:SetLabel("查询中")
		btn:SetActive(false)
		btn:SetScript("OnClick", nil)
	else
		btn:SetLabel((unavailable or ready) and "重查" or "查价")
		btn:SetActive(false)
		btn:SetScript("OnClick", function()
			if key then skippedCartKeys[key] = nil end
			PE.SearchItemInAH(iid, name, qty)
		end)
	end
end

local function renderCartMode(rep, sc, progOffset)
	local T = ns.Theme
	panel._boeDeck:Hide()
	panel._foodDeck:Hide()
	panel._cartDeck:Show()
	hideRows(boeRows, 1)
	layoutDeckAndScroll(panel._cartDeck, 82, progOffset)

	local items, pendingCnt, estTotal = ns.ShoppingList.GetItems()
	local money, known = ns.Compat.GetMoney()
	local PE = ns.PriceEngine
	local req = PE.GetPendingPurchase()
	local ss = ns.PriceEngine.GetSearchState and ns.PriceEngine.GetSearchState() or {}
	local nextItem = getNextActivePending(items)

	-- Summary strip: Pending count + Est Total vs Current Alt Wallet
	local estStr = (estTotal and estTotal > 0) and ("估价 " .. ns.Compat.FormatMoneyPlain(estTotal)) or "待扫价"
	panel._cartDeck._sumL:SetText(string.format("待购 %d 项 · %s", pendingCnt or 0, estStr))
	if known == false or money == 0 or (estTotal and estTotal > 0 and money < estTotal) then
		panel._cartDeck._sumR:SetText(known == false and "余额未知" or ("钱包 " .. (money == 0 and "0铜" or ns.Compat.FormatMoneyPlain(money)) .. " (不足)"))
		panel._cartDeck._sumR:SetTextColor(T.Unpack(T.Colors.red))
	else
		panel._cartDeck._sumR:SetText("钱包 " .. ns.Compat.FormatMoneyPlain(money))
		panel._cartDeck._sumR:SetTextColor(T.Unpack(T.Colors.green))
	end

	local hero = panel._heroBuyBtn
	if req then
		local total = req.total
		local item = ns.Compat.GetItemName(req.itemID) or "物品"
		hero:SetScript("OnClick", nil)
		if req.status == "quoted" then
			hero:SetLabel(string.format("确认支付 %s · %s x%d", PE.FormatBuyPrice(total), item, req.qty))
			hero:SetScript("OnClick", function() PE.QuickBuyReady(req.itemID, req.qty, req.key, total) end)
		else
			hero:SetLabel((req.status == "submitted" and "等待成交回执 · " or "等待报价 · ") .. item)
		end
	elseif nextItem then
		local ready = PE.GetReadyListing(nextItem.itemID)
		local cost = ready and PE.GetBuyQuote(nextItem.itemID, nextItem.remaining)
		local isSearching = (ss.itemID == nextItem.itemID and ss.status == "searching")
		local isEmpty = (ss.itemID == nextItem.itemID and ss.status == "empty") or PE.IsOutOfStock(nextItem.itemID)
		if cost then
			hero:SetLabel(string.format("%s %s · %s x%d", ready.isCommodity and "锁价" or "一键购买",
				PE.FormatBuyPrice(cost), nextItem.name or "物品", ready.isCommodity and nextItem.remaining or 1))
			hero:SetScript("OnClick", function()
				PE.QuickBuyReady(nextItem.itemID, nextItem.remaining, nextItem.key, cost)
			end)
		elseif ready or (ss.itemID == nextItem.itemID and ss.status == "error") then
			hero:SetLabel((ready and "库存不足" or "查询未完成") .. " · 点击重查 " .. nextItem.name)
			hero:SetScript("OnClick", function() PE.SearchItemInAH(nextItem.itemID, nextItem.name, nextItem.remaining) end)
		elseif isSearching then
			panel._heroBuyBtn:SetLabel("正在拍卖行查询：" .. (nextItem.name or "物品") .. "...")
			panel._heroBuyBtn:SetScript("OnClick", nil)
		elseif isEmpty then
			panel._heroBuyBtn:SetLabel(string.format("%s 暂无货 -> 跳过搜下一件", nextItem.name or "物品"))
			panel._heroBuyBtn:SetScript("OnClick", function()
				skippedCartKeys[nextItem.key] = true
				local nxt = getNextActivePending(items)
				if nxt then
					ns.PriceEngine.SearchItemInAH(nxt.itemID, nxt.name, nxt.remaining)
				end
				AHCompanion.Refresh()
			end)
		else
			panel._heroBuyBtn:SetLabel(string.format("一键搜索下一待购：%s x%d (剩%d)",
				nextItem.name or "物品", nextItem.remaining, pendingCnt))
			panel._heroBuyBtn:SetScript("OnClick", function()
				ns.PriceEngine.SearchItemInAH(nextItem.itemID, nextItem.name, nextItem.remaining)
			end)
		end
	elseif pendingCnt > 0 then
		panel._heroBuyBtn:SetLabel("待核实请检查邮箱 · 点击重查其余项")
		panel._heroBuyBtn:SetScript("OnClick", function()
			skippedCartKeys = {}
			local nxt = getNextActivePending(items)
			if nxt then ns.PriceEngine.SearchItemInAH(nxt.itemID, nxt.name, nxt.remaining) end
			AHCompanion.Refresh()
		end)
	else
		panel._heroBuyBtn:SetLabel(#items > 0 and "已全部买齐 · 点击清理已购" or "购物清单为空 · 在大号界面点加清单")
		panel._heroBuyBtn:SetScript("OnClick", function()
			if #items > 0 then
				ns.ShoppingList.ClearBought()
				skippedCartKeys = {}
				AHCompanion.Refresh()
			end
		end)
	end

	panel._cartScanBtn:SetLabel((sc.running and not sc.isBrowse) and "停止扫价" or "扫描清单物价")
	panel._cartScanBtn:SetActive(sc.running == true and not sc.isBrowse)
	if panel._cartFullGearBtn then
		panel._cartFullGearBtn:SetLabel((sc.running and sc.isBrowse) and "停止全扫" or "全扫武器+护甲")
		panel._cartFullGearBtn:SetActive(sc.running == true and sc.isBrowse == true)
	end

	local y = 0
	local used = 0
	for _, it in ipairs(items) do
		used = used + 1
		local row = acquireCartRow(used, panel._child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", panel._child, "TOPLEFT", 0, -y)

		local ready = (not it.done) and ns.PriceEngine.GetReadyListing and ns.PriceEngine.GetReadyListing(it.itemID)
		local isSearching = (not it.done) and (ss.itemID == it.itemID and ss.status == "searching")
		local isOut = (not it.done) and ((ss.itemID == it.itemID and ss.status == "empty") or ns.PriceEngine.IsOutOfStock(it.itemID))
		local isActive = (ready ~= nil or isSearching)
		row._highlighted = isActive
		row._itemID = it.itemID

		local barCol = it.done and T.Colors.green
			or (ready and T.Colors.amberBright)
			or (isOut and T.Colors.red)
			or (isSearching and T.Colors.jade)
			or T.Colors.borderAccent
		T.AddLeftAccentBar(row, barCol)
		row._gfBg:SetVertexColor(T.Unpack(isActive and T.Colors.bgCard or T.Colors.bgSubCard))

		local qBorder, qHex = getItemQualityColor(it.itemID)
		row._icBtn._itemID = it.itemID
		row._icBtn._tex:SetTexture(ns.Compat.GetItemIcon(it.itemID))
		T.SetBorderColor(row._icBtn, qBorder)

		local prefix = it.done and "|cff58C98F[已购]|r " or ""
		local qtyTxt = it.done and string.format("%d/%d", it.bought, it.qty) or ("x" .. tostring(it.remaining))
		row._title:SetText(string.format("%s%s%s|r %s", prefix, qHex, it.name or "物品", qtyTxt))

		local statusDetail
		local checkReceipt = it.unverified and not (req and req.key == it.key)
		if checkReceipt then
			statusDetail = "待核实 · 请检查邮箱后选择 · " .. it.forChar
		elseif ready then
			local cost = PE.GetBuyQuote(it.itemID, it.remaining)
			local label = ready.isCommodity and (req and req.status == "quoted" and "总价 " or "预估 ") or "单件 "
			statusDetail = (cost and (label .. PE.FormatBuyPrice(cost)) or "库存不足") .. " · 为" .. it.forChar
		elseif isSearching then
			statusDetail = "|cff42D4C4正在拍卖行查询...|r"
		elseif isOut then
			statusDetail = string.format("|cffE8635D当前无货|r · 为%s", it.forChar or "")
		else
			local pTxt = it.lineTotal and ("估价 " .. ns.Compat.FormatMoneyPlain(it.lineTotal)) or "待扫价"
			statusDetail = string.format("为 %s(Lv.%d) · %s", it.forChar or "角色", it.forLevel or 1, pTxt)
		end
		row._sub:SetText(statusDetail)

		if it.done then
			row._buyBtn:SetLabel("重购")
			row._buyBtn:SetActive(false)
			row._buyBtn:SetScript("OnClick", function()
				ns.ShoppingList.ToggleBought(it.key)
				AHCompanion.Refresh()
			end)
			row._doneBtn:SetLabel("移除")
			row._doneBtn:SetScript("OnClick", function()
				ns.ShoppingList.Remove(it.key)
				AHCompanion.Refresh()
			end)
		elseif checkReceipt then
			row._buyBtn:SetLabel("未成交")
			row._buyBtn:SetActive(false)
			row._buyBtn:SetScript("OnClick", function() ns.ShoppingList.ResolveUnverified(it.key, false) end)
			row._doneBtn:SetLabel("已购")
			row._doneBtn:SetScript("OnClick", function() ns.ShoppingList.ResolveUnverified(it.key, true) end)
		else
			bindBuyButton(row._buyBtn, it.itemID, it.name, it.remaining, it.key, ready, isSearching, isOut)
			row._doneBtn:SetLabel("已购")
			row._doneBtn:SetScript("OnClick", function()
				ns.ShoppingList.MarkBought(it.key)
				AHCompanion.Refresh()
			end)
		end

		row:SetScript("OnClick", function(_, btn)
			if btn == "RightButton" then
				if ns.MainWindow and ns.MainWindow.ShowCopyPopup then
					ns.MainWindow.ShowCopyPopup(it.name, it.itemID)
				end
			elseif not it.done and not it.unverified then
				skippedCartKeys[it.key] = nil
				ns.PriceEngine.SearchItemInAH(it.itemID, it.name, it.remaining)
			end
		end)
		row:Show()
		y = y + 61
	end
	hideRows(cartRows, used + 1)
	panel._scroll:SetContentHeight(max(60, y + 6), panel._resetScroll)

	panel._foot:SetText("材料按整单锁价，核对总价后点确认。未收到回执请核实邮箱。")
end

---------------------------------------------------------------------------
-- Render Tab 2: BOE Value Ranking & Alt Proxy Scan
---------------------------------------------------------------------------

local function renderBOEMode(rep, sc, progOffset)
	local T = ns.Theme
	local ah = rep.ah
	local snap = rep.snapshot
	local ss = ns.PriceEngine.GetSearchState and ns.PriceEngine.GetSearchState() or {}

	panel._cartDeck:Hide()
	panel._foodDeck:Hide()
	panel._boeDeck:Show()
	hideRows(cartRows, 1)
	layoutDeckAndScroll(panel._boeDeck, 56, progOffset)

	-- Smart Scan Bar: on low-level Bank Alt (<=10) with Main watchlist, highlight Alt Proxy Scan prominently!
	local altChars, altIDs = ns.AHUpgradeScanner.GetOtherCharsWatchlist()
	local hasAlt = (#altChars > 0 and #altIDs > 0)
	local isBankAlt = ((snap.level or 1) <= 10) and hasAlt

	if hasAlt then
		panel._scanBtn:SetWidth(164)
		panel._altScanBtn:SetWidth(164)
		panel._scanBtn:ClearAllPoints()
		panel._altScanBtn:ClearAllPoints()
		if isBankAlt then
			-- Bank Alt: put "替大号扫价" on the primary LEFT slot!
			panel._altScanBtn:SetPoint("TOPLEFT", panel._boeDeck, "TOPLEFT", 0, 0)
			panel._scanBtn:SetPoint("LEFT", panel._altScanBtn, "RIGHT", 8, 0)
		else
			panel._scanBtn:SetPoint("TOPLEFT", panel._boeDeck, "TOPLEFT", 0, 0)
			panel._altScanBtn:SetPoint("LEFT", panel._scanBtn, "RIGHT", 8, 0)
		end
		panel._scanBtn:SetLabel(sc.running and "停止扫价" or "全扫武器+护甲")
		panel._scanBtn:SetActive(sc.running == true)
		if #altChars == 1 then
			panel._altScanBtn:SetLabel(string.format("替%s扫清单(%d)", altChars[1].name, #altIDs))
		else
			panel._altScanBtn:SetLabel(string.format("替大号扫清单(%d人·%d)", #altChars, #altIDs))
		end
		panel._altScanBtn:SetActive(isBankAlt and not sc.running)
		panel._altScanBtn:Show()
	else
		panel._altScanBtn:Hide()
		panel._scanBtn:ClearAllPoints()
		panel._scanBtn:SetPoint("TOPLEFT", panel._boeDeck, "TOPLEFT", 0, 0)
		panel._scanBtn:SetWidth(336)
		panel._scanBtn:SetLabel(sc.running and "全扫进行中 · 点击取消" or "一键全扫拍卖行武器+护甲（含全等级装备）")
		panel._scanBtn:SetActive(sc.running == true)
	end

	-- Update quick filter counts & active states
	local pricedN = #(ah.affordable or {})
	local saN = 0
	for _, it in ipairs(ah.affordable or {}) do
		if it.grade == "S" or it.grade == "A" then saN = saN + 1 end
	end
	local allN = pricedN + #(ah.unpriced or {})
	local fl = panel._boeDeck._filters
	fl.all:SetLabel(string.format("全部 (%d)", allN))
	fl.priced:SetLabel(string.format("仅看有货 (%d)", pricedN))
	fl.sa:SetLabel(string.format("S/A高性价 (%d)", saN))
	for k, b in pairs(fl) do b:SetActive(k == boeFilter) end

	-- Build filtered display entries
	local entries = {}
	for _, item in ipairs(ah.affordable or {}) do
		if boeFilter ~= "sa" or item.grade == "S" or item.grade == "A" then
			entries[#entries + 1] = { kind = "priced", data = item }
		end
	end
	if boeFilter == "all" then
		for i = 1, #(ah.unpriced or {}) do
			entries[#entries + 1] = { kind = "unpriced", data = ah.unpriced[i] }
		end
	end

	local y = 0
	local used = 0
	for _, ent in ipairs(entries) do
		if used >= boeLimit then break end
		used = used + 1
		local row = acquireBOERow(used, panel._child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", panel._child, "TOPLEFT", 0, -y)

		local d = ent.data
		local iid = d.itemID
		local iName = d.itemName or d.name or "物品"
		local ready = ns.PriceEngine.GetReadyListing and ns.PriceEngine.GetReadyListing(iid)
		local isSearching = (ss.itemID == iid and ss.status == "searching")
		local isOut = (ss.itemID == iid and ss.status == "empty") or ns.PriceEngine.IsOutOfStock(iid)
		local isActive = (ready ~= nil or isSearching)
		row._highlighted = isActive
		row._itemID = iid

		local qBorder, qHex = getItemQualityColor(iid)
		row._icBtn._itemID = iid
		row._icBtn._tex:SetTexture(ns.Compat.GetItemIcon(iid))
		T.SetBorderColor(row._icBtn, qBorder)

		local barCol
		if ready then barCol = T.Colors.amberBright
		elseif isOut then barCol = T.Colors.red
		elseif ent.kind == "priced" then barCol = (d.grade == "S" and T.Colors.amberBright) or (d.grade == "A" and T.Colors.jade) or T.Colors.textSub
		elseif ent.kind == "consumable" then barCol = T.Colors.green
		else barCol = T.Colors.border end
		T.AddLeftAccentBar(row, barCol)
		row._gfBg:SetVertexColor(T.Unpack(isActive and T.Colors.bgCard or T.Colors.bgSubCard))

		if ent.kind == "consumable" then
			row._title:SetText(string.format("%s%s|r · %s", qHex, iName, d.category or "补给"))
			row._sub:SetText(isOut and "|cffE8635D当前无货|r" or (d.ahUnitPrice and (ns.Compat.FormatMoneyPlain(d.ahUnitPrice) .. " | " .. (d.effect or "")) or (d.effect or "战斗补给")))
			row._rightTop:SetText("未携带")
			row._rightTop:SetTextColor(T.Unpack(T.Colors.orange))
		else
			row._title:SetText(string.format("[%s] %s%s|r", d.slotName or "装", qHex, iName))
			if ready then
				row._sub:SetText(string.format("|cff58C98F一口价 %s|r%s",
					ns.PriceEngine.FormatBuyPrice(ready.buyoutAmount or ready.unitPrice),
					d.questConflict and " · 有免费任务" or ""))
			elseif isSearching then
				row._sub:SetText("|cff42D4C4正在查询拍卖行...|r")
			elseif isOut then
				row._sub:SetText("|cffE8635D当前暂无挂单|r · 需" .. tostring(d.reqLv or 1) .. "级")
			elseif d.estimatePrice then
				row._sub:SetText(ns.AHUpgradeScanner.FormatQuote(nil, d.priceSource, false, d.estimatePrice) .. " · 待查库存")
			elseif ent.kind == "priced" then
				row._sub:SetText(string.format("%s · %s级%s",
					ns.Compat.FormatMoneyPlain(d.price), d.grade or "B",
					d.questConflict and " · 有任务替代" or (d.statsSummary ~= "" and (" | " .. d.statsSummary) or "")))
			else
				row._sub:SetText(string.format("待扫价 · 需%d级%s",
					d.reqLv or 1, d.statsSummary ~= "" and (" | " .. d.statsSummary) or ""))
			end
			row._rightTop:SetText(string.format("+%d%%", d.gainPct or 0))
			row._rightTop:SetTextColor(T.Unpack(ent.kind == "priced" and T.Colors.green or T.Colors.jade))
		end

		-- Action pill: 查价 -> 查询中 -> 一键买!
		local buyQty = (ent.kind == "consumable") and 5 or 1
		bindBuyButton(row._actBtn, iid, iName, buyQty, nil, ready, isSearching, isOut)

		-- "+单" quick queue to cross-character ShoppingList
		local queued = ns.ShoppingList and ns.ShoppingList.IsQueued(iid, ns.Compat.GetPlayerName())
		row._addBtn:SetLabel(queued and "已加" or "+单")
		row._addBtn:SetActive(queued ~= nil)
		row._addBtn:SetScript("OnClick", function()
			if not ns.ShoppingList then return end
			if ns.ShoppingList.IsQueued(iid, ns.Compat.GetPlayerName()) then
				AHCompanion.OpenCart()
			else
				ns.ShoppingList.Add({
					itemID = iid,
					name = iName,
					qty = buyQty,
					kind = (ent.kind == "consumable") and "food" or "ah",
					slotName = d.slotName or d.category or "装绑",
					note = (ent.kind == "consumable") and (d.category or "补给") or string.format("装绑 +%d%%", d.gainPct or 0),
				})
				AHCompanion.Refresh()
			end
		end)

		row:SetScript("OnClick", function(_, btn)
			if btn == "RightButton" then
				if ns.MainWindow and ns.MainWindow.ShowCopyPopup then
					ns.MainWindow.ShowCopyPopup(iName, iid)
				end
			else
				ns.PriceEngine.SearchItemInAH(iid, iName, buyQty)
			end
		end)
		row:Show()
		y = y + 61
	end

	hideRows(boeRows, used + 1)
	if used < #entries then
		local more = panel._showMore
		more:ClearAllPoints()
		more:SetPoint("TOPLEFT", panel._child, "TOPLEFT", 1, -y)
		more:SetLabel(string.format("显示更多（已显示 %d / %d）", used, #entries))
		more:Show()
		y = y + 30
	end
	panel._scroll:SetContentHeight(max(60, y + 6), panel._resetScroll)

	local ratioPct = floor((ah.budgetRatio or 0.4) * 100)
	panel._foot:SetText(string.format("已滤超钱包 %d%% 装绑(%d件) · 悬停看属性 · 点行直搜",
		ratioPct, ah.overBudgetCount or 0))
end

---------------------------------------------------------------------------
-- Render Tab 3: Complete Beneficial Food / Elixir / Weapon Value Ranking
---------------------------------------------------------------------------

local function renderFoodMode(rep, sc, progOffset)
	local T = ns.Theme
	local cons = rep.consumables or {}
	local ss = ns.PriceEngine.GetSearchState and ns.PriceEngine.GetSearchState() or {}

	panel._cartDeck:Hide()
	panel._boeDeck:Hide()
	panel._foodDeck:Show()
	hideRows(cartRows, 1)
	layoutDeckAndScroll(panel._foodDeck, 78, progOffset)

	local srcList = (foodCat == "elixir" and cons.elixirs)
		or (foodCat == "weapon" and cons.weapons)
		or (cons.foods or {})

	-- Shallow copy & apply current sort mode
	local ranked = {}
	for i = 1, #srcList do ranked[i] = srcList[i] end
	if ns.ConsumableAdvisor and ns.ConsumableAdvisor.SortEntries then
		ns.ConsumableAdvisor.SortEntries(ranked, foodSort)
	end

	local catLabel = (foodCat == "elixir" and "药剂/合剂") or (foodCat == "weapon" and "武器/卷轴") or "有益食物"
	panel._foodScanBtn:SetLabel(sc.running and "停止扫价" or string.format("一键扫全部%s (%d项)", catLabel, #ranked))
	panel._foodScanBtn:SetActive(sc.running == true)

	local sortNames = { value = "排序:性价比", power = "排序:最高提升", cheap = "排序:最便宜" }
	panel._foodSortBtn:SetLabel(sortNames[foodSort] or "排序:性价比")

	local cats = panel._foodDeck._cats
	cats.food:SetLabel(string.format("食物(%d)", cons.foodTotal or 0))
	cats.elixir:SetLabel(string.format("药剂(%d)", cons.elixirTotal or 0))
	cats.weapon:SetLabel(string.format("武器/卷轴(%d)", cons.weaponTotal or 0))
	for k, b in pairs(cats) do b:SetActive(k == foodCat) end

	local pricedInCat = 0
	local topPriced = nil
	for _, it in ipairs(ranked) do
		if it.effectivePrice and it.effectivePrice > 0 then
			pricedInCat = pricedInCat + 1
			if not topPriced then topPriced = it end
		end
	end
	if topPriced then
		panel._foodDeck._sumTxt:SetText(string.format("已扫 %d/%d · #1最值【%s】%s (%s级)",
			pricedInCat, #ranked, topPriced.name or "", ns.Compat.FormatMoneyPlain(topPriced.effectivePrice), topPriced.grade or "S"))
		panel._foodDeck._sumTxt:SetTextColor(T.Unpack(T.Colors.green))
	else
		panel._foodDeck._sumTxt:SetText(string.format("共覆盖 %d 项%s · 点上方扫价后按性价比排名", #ranked, catLabel))
		panel._foodDeck._sumTxt:SetTextColor(T.Unpack(T.Colors.textSub))
	end

	local y = 0
	local used = 0
	for idx, it in ipairs(ranked) do
		used = used + 1
		local row = acquireBOERow(used, panel._child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", panel._child, "TOPLEFT", 0, -y)

		local iid = it.itemID
		local iName = it.name or "消耗品"
		local buyQty = it.defaultBuyQty or 10
		local ready = ns.PriceEngine.GetReadyListing and ns.PriceEngine.GetReadyListing(iid)
		local isSearching = (ss.itemID == iid and ss.status == "searching")
		local isOut = (ss.itemID == iid and ss.status == "empty") or it.isOutOfStock
		local isActive = (ready ~= nil or isSearching)
		row._highlighted = isActive
		row._itemID = iid

		local qBorder = (it.grade == "S" and T.Colors.amberBright)
			or (it.grade == "A" and T.Colors.jade)
			or (it.grade == "B" and T.Colors.green)
			or T.Colors.border
		row._icBtn._itemID = iid
		row._icBtn._tex:SetTexture(ns.Compat.GetItemIcon(iid))
		T.SetBorderColor(row._icBtn, qBorder)

		local barCol = ready and T.Colors.amberBright
			or (isOut and T.Colors.red)
			or (it.grade == "S" and T.Colors.amberBright)
			or (it.grade == "A" and T.Colors.jade)
			or (it.grade == "B" and T.Colors.green)
			or (it.grade == "C" and T.Colors.orange)
			or T.Colors.border
		T.AddLeftAccentBar(row, barCol)
		row._gfBg:SetVertexColor(T.Unpack(isActive and T.Colors.bgCard or T.Colors.bgSubCard))

		local gradeTag = it.grade and string.format("[%s] ", it.grade) or ""
		local rankCol = (idx == 1 and it.grade) and "|cffF2AA61" or (it.grade == "A" and "|cff42D4C4" or "|cffF4EFE7")
		row._title:SetText(string.format("%s#%d %s%s|r", rankCol, idx, gradeTag, iName))

		if ready then
			local cost = ns.PriceEngine.GetBuyQuote(iid, buyQty)
			row._sub:SetText(cost and string.format("%d件合计 %s", ready.isCommodity and buyQty or 1, ns.PriceEngine.FormatBuyPrice(cost)) or "库存不足，请重查")
		elseif isSearching then
			row._sub:SetText("|cff42D4C4正在查询拍卖行...|r")
		elseif isOut then
			row._sub:SetText("|cffE8635D当前无货|r | " .. (it.shortEffect or ""))
		else
			row._sub:SetText(string.format("%s | %s", it.shortEffect or "", it.costNote or ""))
		end

		if it.effectivePrice and it.effectivePrice > 0 then
			local bagS = (it.bagCount and it.bagCount > 0) and (" 包" .. tostring(it.bagCount)) or ""
			row._rightTop:SetText(ns.Compat.FormatMoneyPlain(it.effectivePrice) .. bagS)
			row._rightTop:SetTextColor(T.Unpack((it.grade == "C") and T.Colors.orange or T.Colors.green))
		elseif isOut then
			row._rightTop:SetText("无货")
			row._rightTop:SetTextColor(T.Unpack(T.Colors.red))
		else
			row._rightTop:SetText("Lv." .. tostring(it.reqLv or 1))
			row._rightTop:SetTextColor(T.Unpack(T.Colors.textDim))
		end

		bindBuyButton(row._actBtn, iid, iName, buyQty, nil, ready, isSearching, isOut)

		local queued = ns.ShoppingList and ns.ShoppingList.IsQueued(iid, ns.Compat.GetPlayerName())
		row._addBtn:SetLabel(queued and "已加" or "+单")
		row._addBtn:SetActive(queued ~= nil)
		row._addBtn:SetScript("OnClick", function()
			if not ns.ShoppingList then return end
			if ns.ShoppingList.IsQueued(iid, ns.Compat.GetPlayerName()) then
				AHCompanion.OpenCart()
			else
				ns.ShoppingList.Add({
					itemID = iid,
					name = iName,
					qty = buyQty,
					kind = "food",
					slotName = it.category or "食药",
					note = it.shortEffect or it.category or "战斗补给",
				})
				AHCompanion.Refresh()
			end
		end)

		row:SetScript("OnClick", function(_, btn)
			if btn == "RightButton" then
				if ns.MainWindow and ns.MainWindow.ShowCopyPopup then
					ns.MainWindow.ShowCopyPopup(iName, iid)
				end
			else
				ns.PriceEngine.SearchItemInAH(iid, iName, buyQty)
			end
		end)
		row:Show()
		y = y + 61
	end

	hideRows(boeRows, used + 1)
	panel._scroll:SetContentHeight(max(60, y + 6), panel._resetScroll)
	panel._foot:SetText("扫价完自动按「提升幅度 + 实价」评 S/A/B/C 级 · 点行直搜")
end

---------------------------------------------------------------------------
-- Main Refresh & Smart CraftForge Docking
---------------------------------------------------------------------------

function AHCompanion.Refresh()
	createPanel()
	if not panel then return end
	if not (ns.PriceEngine and ns.PriceEngine.IsAHOpen()) then
		panel:Hide()
		if switcher then switcher:Hide() end
		return
	end

	hookCraftForgeSidebar()

	local anchor = (_G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown() and _G.AuctionHouseFrame)
		or (_G.AuctionFrame and _G.AuctionFrame:IsShown() and _G.AuctionFrame)
	local cf = _G.CraftForgeAuctionSidebar
	local cfActive = isCraftForgeSidebarActive()

	local rep = ns.UpgradeAggregator.GetReport()
	local sc = ns.PriceEngine.GetScanStatus()
	local pendingCnt = (ns.ShoppingList and ns.ShoppingList.GetPendingCount()) or 0
	local pricedN = (rep.ah and rep.ah.affordable and #rep.ah.affordable) or 0
	local foodPriced = (rep.consumables and rep.consumables.foodPriced) or 0

	local budget = rep.ah and rep.ah.maxBudget or 0
	panel._budgetBtn:SetLabel(rep.snapshot.moneyKnown == false and "余额未知" or ("预算 " .. (budget == 0 and "0铜" or ns.Compat.FormatMoneyPlain(budget))))
	panel._cartTab:SetLabel(pendingCnt > 0 and ("清单(" .. tostring(pendingCnt) .. ")") or "购物清单")
	panel._boeTab:SetLabel(pricedN > 0 and ("装绑(" .. tostring(pricedN) .. ")") or "装绑排行")
	panel._foodTab:SetLabel(foodPriced > 0 and ("食药(" .. tostring(foodPriced) .. ")") or "食药排行")
	panel._cartTab:SetActive(activeMode == "cart")
	panel._boeTab:SetActive(activeMode == "boe")
	panel._foodTab:SetActive(activeMode == "food")

	local listKey = activeMode .. (activeMode == "boe" and boeFilter or (activeMode == "food" and (foodCat .. foodSort) or ""))
	panel._resetScroll = panel._listKey ~= listKey
	if panel._resetScroll then boeLimit = BOE_PAGE_SIZE end
	panel._listKey = listKey
	panel._showMore:Hide()
	local progOffset = updateScanProgressBar(sc)
	if activeMode == "cart" then
		renderCartMode(rep, sc, progOffset)
	elseif activeMode == "food" then
		renderFoodMode(rep, sc, progOffset)
	else
		renderBOEMode(rep, sc, progOffset)
	end

	-- Smart Co-Existence Docking with CraftForgeAuctionSidebar (ZERO overlap!)
	if panel._userDragged then
		if switcher then switcher:Hide() end
		panel:Show()
		return
	end

	if cf and cfActive then
		cf._gfWasCoexisting = true
		if hasSideBySideRoom(cf) then
			if switcher then switcher:Hide() end
			internalToggle = true
			if not cf:IsShown() then cf:Show() end
			internalToggle = false
			panel:ClearAllPoints()
			panel:SetPoint("TOPLEFT", cf, "TOPRIGHT", 6, 0)
			panel:Show()
		else
			ensureSwitcher()
			if not dockChoice then
				dockChoice = (pendingCnt > 0) and "gear" or "craft"
			end
			panel:ClearAllPoints()
			if anchor then
				panel:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, 0)
			else
				panel:SetPoint("RIGHT", UIParent, "RIGHT", -36, 0)
			end
			internalToggle = true
			if dockChoice == "gear" then
				cf:Hide()
				panel:Show()
			else
				panel:Hide()
				cf:Show()
			end
			internalToggle = false

			if switcher then
				local host = (dockChoice == "gear") and panel or cf
				switcher:ClearAllPoints()
				switcher:SetPoint("BOTTOMLEFT", host, "TOPLEFT", 0, 4)
				switcher._cfBtn:SetActive(dockChoice == "craft")
				switcher._gfBtn:SetLabel(pendingCnt > 0 and ("战备工坊 · 清单(" .. tostring(pendingCnt) .. ")") or "战备工坊 (装绑)")
				switcher._gfBtn:SetActive(dockChoice == "gear")
				switcher:Show()
			end
		end
	else
		if switcher then switcher:Hide() end
		panel:ClearAllPoints()
		if anchor then
			panel:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, 0)
		else
			panel:SetPoint("RIGHT", UIParent, "RIGHT", -36, 0)
		end
		panel:Show()
	end
end

ns.RegisterEvent("AUCTION_HOUSE_SHOW", function()
	dockChoice = nil
	skippedCartKeys = {}
	if panel then panel._userDragged = false end
	ns.After(0.15, function()
		if ns.ShoppingList and ns.ShoppingList.GetPendingCount() > 0 then
			activeMode = "cart"
		else
			activeMode = "boe"
		end
		ns.UpgradeAggregator.RunAudit()
		AHCompanion.Refresh()
		ns.After(0.2, function()
			if ns.PriceEngine and ns.PriceEngine.IsAHOpen() then
				AHCompanion.Refresh()
			end
		end)
	end)
end)

ns.RegisterEvent("AUCTION_HOUSE_CLOSED", function()
	dockChoice = nil
	skippedCartKeys = {}
	if panel then panel:Hide() end
	if switcher then switcher:Hide() end
	local cf = _G.CraftForgeAuctionSidebar
	if cf then cf._gfWasCoexisting = false end
end)

ns.On("SCAN_PROGRESS", function(sc)
	if not panel or not panel:IsShown() then return end
	if sc.running and panel._progBar:IsShown() then
		updateScanProgressBar(sc)
	else
		AHCompanion.Refresh()
	end
end)
ns.On("BUFFS_UPDATED", function()
	if activeMode == "food" and panel and panel:IsShown() then AHCompanion.Refresh() end
end)
ns.On("AUDIT_UPDATED", function()
	if panel and panel:IsShown() then AHCompanion.Refresh() end
end)
ns.On("SHOPPING_LIST_UPDATED", function()
	if (panel and panel:IsShown()) or (switcher and switcher:IsShown()) then AHCompanion.Refresh() end
end)
ns.On("AH_PURCHASE_STATE", function()
	if panel and panel:IsShown() then AHCompanion.Refresh() end
end)
ns.On("AH_SEARCH_STATE", function()
	if panel and panel:IsShown() then AHCompanion.Refresh() end
end)
ns.On("UI_SCALE_CHANGED", function(scale)
	local s = scale or (ns.GetUIScale and ns.GetUIScale()) or 1.0
	if panel then panel:SetScale(s) end
	if switcher then switcher:SetScale(s) end
end)
