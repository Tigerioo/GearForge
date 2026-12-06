-- GearForge UI/AHCompanion.lua
-- Auction House Docked Companion Panel (Two Modes):
--   * Tab 1 (购物清单): Account-wide Cross-Character Shopping List for Bank Alts & Mains.
--       - 1-button sequential workflow: "一键搜索下一待购" -> auto-flips to "一键购买" on AH_LISTING_READY!
--       - Hardware-click safe PlaceBid (BOE gear) & Start/ConfirmCommoditiesPurchase (mats/consumables)
--       - Batch price scan ("扫描清单物价") + Auctionator shopping list export ("导出 Auctionator")
--   * Tab 2 (装绑排行): Current level-bracket BOE value ranking + cross-character alt proxy scan.

local _, ns = ...

local AHCompanion = {}
ns.AHCompanion = AHCompanion

local ipairs, floor = ipairs, math.floor

local panel
local switcher
local boeRows = {}
local cartRows = {}
local activeMode = "boe" -- "cart" | "boe"
local cfHooked = false
local dockChoice = nil   -- nil (auto) | "gear" | "craft"
local internalToggle = false

function AHCompanion.GetFrame()
	return panel
end

function AHCompanion.GetSwitcher()
	return switcher
end

function AHCompanion.GetMode()
	return activeMode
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

local function createPanel()
	if panel or type(CreateFrame) ~= "function" then return end
	local T = ns.Theme

	panel = CreateFrame("Frame", "GearForgeAHCompanion", UIParent)
	panel:SetSize(336, 468)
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
	panel:Hide()

	local title = T.CreateFontString(panel, 13, T.Colors.amberBright, "LEFT")
	title:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -10)
	title:SetText("战备工坊 · 拍卖行助手")
	panel._title = title

	local closeBtn = T.CreateIconButton(panel, 20, "close", T.Colors.textSub, "关闭拍卖行伴随面板")
	closeBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -6, -7)
	closeBtn:SetScript("OnClick", function()
		panel:Hide()
		if switcher then switcher:Hide() end
	end)

	local budgetBtn = T.CreateGhostButton(panel, 74, 20, "预算 10金", T.Colors.jade, true)
	budgetBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
	budgetBtn:SetScript("OnClick", function()
		local db = ns.GetDB()
		local cur = ns.BUDGET_MODES[db.budget or "balanced"] or ns.BUDGET_MODES.balanced
		db.budget = cur.next
		ns.Print("拍卖行预算守卫已切换为：" .. ns.BUDGET_MODES[db.budget].label)
		ns.UpgradeAggregator.RunAudit()
		AHCompanion.Refresh()
	end)
	panel._budgetBtn = budgetBtn

	-- Top 2-Mode Switch Tabs: 购物清单 (N) | 装绑排行
	local cartTab = T.CreateGhostButton(panel, 152, 24, "购物清单", T.Colors.jade, true)
	cartTab:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -34)
	cartTab:SetScript("OnClick", function()
		activeMode = "cart"
		AHCompanion.Refresh()
	end)
	panel._cartTab = cartTab

	local boeTab = T.CreateGhostButton(panel, 152, 24, "装绑排行", T.Colors.amberBright, true)
	boeTab:SetPoint("LEFT", cartTab, "RIGHT", 8, 0)
	boeTab:SetScript("OnClick", function()
		activeMode = "boe"
		AHCompanion.Refresh()
	end)
	panel._boeTab = boeTab

	-- Cart Mode Controls (Primary sequential Search/Buy CTA + Scan/Export row)
	local heroBuyBtn = T.CreatePrimaryButton(panel, 312, 28, "一键搜索下一待购")
	heroBuyBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -64)
	panel._heroBuyBtn = heroBuyBtn

	local cartScanBtn = T.CreateGhostButton(panel, 152, 22, "扫描清单物价", T.Colors.jade, true)
	cartScanBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -98)
	cartScanBtn:SetScript("OnClick", function()
		if ns.PriceEngine.IsScanning() then
			ns.PriceEngine.CancelScan()
			AHCompanion.Refresh()
		elseif ns.ShoppingList then
			ns.ShoppingList.ScanAllPrices()
		end
	end)
	panel._cartScanBtn = cartScanBtn

	local exportBtn = T.CreateGhostButton(panel, 152, 22, "导出 Auctionator", T.Colors.text, true)
	exportBtn:SetPoint("LEFT", cartScanBtn, "RIGHT", 8, 0)
	exportBtn:SetScript("OnClick", function()
		if ns.ShoppingList then ns.ShoppingList.ExportToAuctionator() end
	end)
	panel._exportBtn = exportBtn

	-- BOE Mode Controls (Current Char Funnel Scan + Cross-Char Alt Proxy Scan)
	local scanBtn = T.CreateGhostButton(panel, 312, 26, "一键扫描当前等级段精选装绑", T.Colors.jade, true)
	scanBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -64)
	scanBtn:SetScript("OnClick", function()
		if ns.PriceEngine.IsScanning() then
			ns.PriceEngine.CancelScan()
			AHCompanion.Refresh()
		else
			ns.AHUpgradeScanner.StartScan()
		end
	end)
	panel._scanBtn = scanBtn

	local altScanBtn = T.CreateGhostButton(panel, 312, 24, "替其他角色代扫战备物价", T.Colors.amberBright, true)
	altScanBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -95)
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

	local div1 = T.CreateDivider(panel)
	div1:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -126)
	div1:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -126)
	panel._div1 = div1

	local scroll, child = T.CreateSmoothScroll(panel)
	scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -132)
	scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -10, 44)
	panel._scroll = scroll
	panel._child = child

	local div2 = T.CreateDivider(panel)
	div2:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 10, 38)
	div2:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -10, 38)

	local foot = T.CreateFontString(panel, 10, T.Colors.textDim, "LEFT")
	foot:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 12, 8)
	foot:SetWidth(312)
	foot:SetWordWrap(true)
	panel._foot = foot
end

---------------------------------------------------------------------------
-- CraftForge Co-Existence Smart Docking & Compact Switcher Bar
---------------------------------------------------------------------------

local function isCraftForgeSidebarActive()
	local cf = _G.CraftForgeAuctionSidebar
	if not cf then return false end
	-- Active if currently shown OR previously co-existing in this AH session (hidden only by our switcher)
	return (cf.IsShown and cf:IsShown()) or (cf._gfWasCoexisting == true)
end

local function hasSideBySideRoom(cf)
	local uiRight = (UIParent and UIParent.GetRight and UIParent:GetRight())
		or (UIParent and UIParent.GetWidth and UIParent:GetWidth()) or 1600
	local cfRight = cf and cf.GetRight and cf:GetRight()
	if not cfRight or cfRight <= 0 then
		-- Estimate from AH anchor if frame hasn't laid out its right edge yet
		local ah = (_G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown() and _G.AuctionHouseFrame)
			or (_G.AuctionFrame and _G.AuctionFrame:IsShown() and _G.AuctionFrame)
		local ahRight = (ah and ah.GetRight and ah:GetRight()) or 840
		local cfW = (cf and cf.GetWidth and cf:GetWidth()) or 320
		cfRight = ahRight + 6 + cfW
	end
	return (cfRight + 6 + 336) <= (uiRight - 8)
end

local function ensureSwitcher()
	if switcher or type(CreateFrame) ~= "function" then return end
	local T = ns.Theme
	switcher = CreateFrame("Frame", "GearForgeAHDockSwitcher", UIParent)
	switcher:SetSize(336, 26)
	switcher:SetFrameStrata("HIGH")
	switcher:SetClampedToScreen(true)
	T.StylePanel(switcher, T.Colors.bgHeader, T.Colors.borderAccent)

	local cfBtn = T.CreateGhostButton(switcher, 160, 20, "匠途工坊 (专业材料)", T.Colors.jade, true)
	cfBtn:SetPoint("LEFT", switcher, "LEFT", 5, 0)
	cfBtn:SetScript("OnClick", function()
		dockChoice = "craft"
		AHCompanion.Refresh()
	end)
	switcher._cfBtn = cfBtn

	local gfBtn = T.CreateGhostButton(switcher, 160, 20, "战备工坊 (清单/装绑)", T.Colors.amberBright, true)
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
			-- Re-dock cleanly next to AuctionHouseFrame when user closes CraftForge
			AHCompanion.Refresh()
		end
	end)
end

local function acquireBOERow(idx, parent)
	local row = boeRows[idx]
	if not row then
		local T = ns.Theme
		row = CreateFrame("Button", nil, parent)
		row:SetSize(304, 52)
		T.StylePanel(row, T.Colors.bgSubCard, T.Colors.border, { accentBar = true, accentColor = T.Colors.amber })

		local title = T.CreateFontString(row, 12, T.Colors.amberBright, "LEFT")
		title:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -8)
		title:SetWidth(196)
		title:SetWordWrap(false)
		row._title = title

		local sub = T.CreateFontString(row, 10, T.Colors.textSub, "LEFT")
		sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
		sub:SetWidth(196)
		sub:SetWordWrap(false)
		row._sub = sub

		local rightTop = T.CreateFontString(row, 11, T.Colors.green, "RIGHT")
		rightTop:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -8)
		rightTop:SetWidth(92)
		rightTop:SetWordWrap(false)
		row._rightTop = rightTop

		local rightSub = T.CreateFontString(row, 10, T.Colors.amberBright, "RIGHT")
		rightSub:SetPoint("TOPRIGHT", rightTop, "BOTTOMRIGHT", 0, -4)
		rightSub:SetWidth(92)
		rightSub:SetWordWrap(false)
		row._rightSub = rightSub

		row:SetScript("OnEnter", function(self) self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgHover)) end)
		row:SetScript("OnLeave", function(self) self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgSubCard)) end)
		row:SetScript("OnClick", function(self)
			if self._itemID then
				ns.PriceEngine.SearchItemInAH(self._itemID, self._itemName)
			end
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
		row:SetSize(304, 54)
		T.StylePanel(row, T.Colors.bgSubCard, T.Colors.border, { accentBar = true, accentColor = T.Colors.jade })

		local title = T.CreateFontString(row, 12, T.Colors.text, "LEFT")
		title:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -8)
		title:SetWidth(182)
		title:SetWordWrap(false)
		row._title = title

		local sub = T.CreateFontString(row, 10, T.Colors.textSub, "LEFT")
		sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
		sub:SetWidth(182)
		sub:SetWordWrap(false)
		row._sub = sub

		local doneBtn = T.CreateGhostButton(row, 42, 22, "已购", T.Colors.textSub, true)
		doneBtn:SetPoint("RIGHT", row, "RIGHT", -6, 0)
		row._doneBtn = doneBtn

		local buyBtn = T.CreateGhostButton(row, 54, 22, "搜索", T.Colors.amberBright, true)
		buyBtn:SetPoint("RIGHT", doneBtn, "LEFT", -4, 0)
		row._buyBtn = buyBtn

		row:SetScript("OnEnter", function(self) self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgHover)) end)
		row:SetScript("OnLeave", function(self) self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgSubCard)) end)

		cartRows[idx] = row
	end
	row:SetParent(parent)
	return row
end

local function hideRows(pool, fromIdx)
	for i = fromIdx, #pool do pool[i]:Hide() end
end

local function renderCartMode(sc)
	local T = ns.Theme
	panel._scanBtn:Hide()
	panel._altScanBtn:Hide()
	panel._heroBuyBtn:Show()
	panel._cartScanBtn:Show()
	panel._exportBtn:Show()
	hideRows(boeRows, 1)

	panel._div1:ClearAllPoints()
	panel._div1:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -126)
	panel._div1:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -126)
	panel._scroll:ClearAllPoints()
	panel._scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -132)
	panel._scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -10, 44)

	local items, pendingCnt, estTotal = ns.ShoppingList.GetItems()
	local nextItem = ns.ShoppingList.GetNextPending()

	-- Configure Sequential Hero CTA (Search -> auto-flips to 1-Click Buy when AH_LISTING_READY!)
	if nextItem then
		local ready = ns.PriceEngine.GetReadyListing and ns.PriceEngine.GetReadyListing(nextItem.itemID)
		if ready then
			local cost = ready.isCommodity
				and ((ready.unitPrice or 0) * nextItem.remaining)
				or (ready.buyoutAmount or 0)
			panel._heroBuyBtn:SetLabel(string.format("一键购买：%s x%d (%s)",
				nextItem.name or "物品", nextItem.remaining, ns.Compat.FormatMoneyPlain(cost)))
			panel._heroBuyBtn:SetScript("OnClick", function()
				ns.PriceEngine.QuickBuyReady(nextItem.itemID, nextItem.remaining)
			end)
		else
			panel._heroBuyBtn:SetLabel(string.format("一键搜索下一待购：%s x%d (剩%d)",
				nextItem.name or "物品", nextItem.remaining, pendingCnt))
			panel._heroBuyBtn:SetScript("OnClick", function()
				ns.PriceEngine.SearchItemInAH(nextItem.itemID, nextItem.name, nextItem.remaining)
			end)
		end
	else
		panel._heroBuyBtn:SetLabel(#items > 0 and "已全部买齐 · 点击清理已购" or "购物清单为空 · 请在大号界面加清单")
		panel._heroBuyBtn:SetScript("OnClick", function()
			if #items > 0 then
				ns.ShoppingList.ClearBought()
				AHCompanion.Refresh()
			end
		end)
	end

	if sc.running then
		panel._cartScanBtn:SetLabel(string.format("扫价中 %d/%d (取消)", sc.done, sc.total))
		panel._cartScanBtn:SetActive(true)
	else
		panel._cartScanBtn:SetLabel("扫描清单物价")
		panel._cartScanBtn:SetActive(false)
	end

	local y = 0
	local used = 0
	for _, it in ipairs(items) do
		used = used + 1
		local row = acquireCartRow(used, panel._child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", panel._child, "TOPLEFT", 0, -y)

		local ready = (not it.done) and ns.PriceEngine.GetReadyListing and ns.PriceEngine.GetReadyListing(it.itemID)
		local barCol = it.done and T.Colors.green or (ready and T.Colors.amberBright or T.Colors.jade)
		T.AddLeftAccentBar(row, barCol)

		local prefix = it.done and "|cff58C98F[已购]|r " or ""
		local qtyTxt = it.done and string.format("%d/%d", it.bought, it.qty) or ("x" .. tostring(it.remaining))
		row._title:SetText(string.format("%s【%s】 %s", prefix, it.name or "物品", qtyTxt))

		local priceTxt = (it.lineTotal and it.lineTotal > 0)
			and ns.Compat.FormatMoneyPlain(it.lineTotal)
			or "待扫价"
		row._sub:SetText(string.format("为 %s(Lv.%d) · %s", it.forChar or "角色", it.forLevel or 1, priceTxt))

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
		else
			row._buyBtn:SetLabel(ready and "一键买" or "搜索")
			row._buyBtn:SetActive(ready ~= nil)
			row._buyBtn:SetScript("OnClick", function()
				if ns.PriceEngine.GetReadyListing and ns.PriceEngine.GetReadyListing(it.itemID) then
					ns.PriceEngine.QuickBuyReady(it.itemID, it.remaining)
				else
					ns.PriceEngine.SearchItemInAH(it.itemID, it.name, it.remaining)
				end
			end)
			row._doneBtn:SetLabel("已购")
			row._doneBtn:SetScript("OnClick", function()
				ns.ShoppingList.MarkBought(it.key)
				AHCompanion.Refresh()
			end)
		end

		row:SetScript("OnClick", function()
			if not it.done then
				ns.PriceEngine.SearchItemInAH(it.itemID, it.name, it.remaining)
			end
		end)
		row:Show()
		y = y + 60
	end
	hideRows(cartRows, used + 1)
	panel._scroll:SetContentHeight(math.max(60, y + 6), false)

	local estStr = (estTotal and estTotal > 0) and (" · 预估总价 " .. ns.Compat.FormatMoneyPlain(estTotal)) or ""
	panel._foot:SetText(string.format("小号采购：连点顶部主按钮「搜价 -> 一键购买」，购入自动勾除%s。", estStr))
end

local function renderBOEMode(rep, sc)
	local T = ns.Theme
	local ah = rep.ah
	local snap = rep.snapshot

	panel._heroBuyBtn:Hide()
	panel._cartScanBtn:Hide()
	panel._exportBtn:Hide()
	panel._scanBtn:Show()
	hideRows(cartRows, 1)

	if sc.running then
		panel._scanBtn:SetLabel(string.format("扫价中 %d/%d · %s（点此取消）", sc.done, sc.total, sc.currentName or ""))
		panel._scanBtn:SetActive(true)
	else
		panel._scanBtn:SetLabel(string.format("一键扫描 %d-%d 级%s精选装绑（%d 件候选）",
			ah.levelMin or 1, ah.levelMax or snap.level or 1, snap.className or "", #(ah.funnel or {})))
		panel._scanBtn:SetActive(false)
	end

	-- Cross-character proxy scan button (e.g. Lv.1 Bank Alt scanning for Lv.39 Main!)
	local altChars, altIDs = ns.AHUpgradeScanner.GetOtherCharsWatchlist()
	if #altChars > 0 and #altIDs > 0 then
		if sc.running then
			panel._altScanBtn:SetLabel("扫价进行中 · 点此取消")
			panel._altScanBtn:SetActive(true)
		elseif #altChars == 1 then
			panel._altScanBtn:SetLabel(string.format("替大号扫价：%s (Lv.%d · %d项)",
				altChars[1].name, altChars[1].level or 1, #altIDs))
			panel._altScanBtn:SetActive(false)
		else
			panel._altScanBtn:SetLabel(string.format("替其他角色代扫：%s等%d人 (%d项)",
				altChars[1].name, #altChars, #altIDs))
			panel._altScanBtn:SetActive(false)
		end
		panel._altScanBtn:Show()
		panel._div1:ClearAllPoints()
		panel._div1:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -124)
		panel._div1:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -124)
		panel._scroll:ClearAllPoints()
		panel._scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -130)
		panel._scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -10, 44)
	else
		panel._altScanBtn:Hide()
		panel._div1:ClearAllPoints()
		panel._div1:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -96)
		panel._div1:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -96)
		panel._scroll:ClearAllPoints()
		panel._scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -102)
		panel._scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -10, 44)
	end

	local y = 0
	local used = 0

	for _, item in ipairs(ah.affordable or {}) do
		used = used + 1
		local row = acquireBOERow(used, panel._child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", panel._child, "TOPLEFT", 0, -y)

		local barCol = (item.grade == "S" and T.Colors.amberBright) or (item.grade == "A" and T.Colors.jade) or T.Colors.textSub
		T.AddLeftAccentBar(row, barCol)
		row._title:SetText(string.format("【%s】· %s替换", item.itemName, item.slotName))
		row._sub:SetText(string.format("%s · 性价比 %s%s",
			item.statsSummary ~= "" and item.statsSummary or ("需" .. tostring(item.reqLv) .. "级"),
			item.grade or "B",
			item.questConflict and " · 有免费任务替代" or ""))
		row._rightTop:SetText(string.format("+%d%% 提升", item.gainPct or 0))
		row._rightTop:SetTextColor(T.Unpack(T.Colors.green))
		row._rightSub:SetText(ns.Compat.FormatMoneyPlain(item.price) .. " · 跳转")
		row._itemID = item.itemID
		row._itemName = item.itemName
		row:Show()
		y = y + 58
	end

	local maxUnpriced = math.max(0, 10 - used)
	for i = 1, math.min(maxUnpriced, #(ah.unpriced or {})) do
		local item = ah.unpriced[i]
		used = used + 1
		local row = acquireBOERow(used, panel._child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", panel._child, "TOPLEFT", 0, -y)

		T.AddLeftAccentBar(row, T.Colors.border)
		row._title:SetText(string.format("【%s】· %s", item.itemName, item.slotName))
		row._sub:SetText((item.statsSummary ~= "" and item.statsSummary or ("需" .. tostring(item.reqLv) .. "级")) .. " · 待扫价")
		row._rightTop:SetText(string.format("+%d%% 提升", item.gainPct or 0))
		row._rightTop:SetTextColor(T.Unpack(T.Colors.jade))
		row._rightSub:SetText("点击查价")
		row._itemID = item.itemID
		row._itemName = item.itemName
		row:Show()
		y = y + 58
	end

	for _, cb in ipairs((rep.consumables and rep.consumables.items) or {}) do
		if cb.status == "missing" and not cb.preferCraft then
			used = used + 1
			local row = acquireBOERow(used, panel._child)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", panel._child, "TOPLEFT", 0, -y)

			T.AddLeftAccentBar(row, T.Colors.green)
			row._title:SetText(string.format("【%s】· %s", cb.name, cb.category))
			row._sub:SetText(cb.effect or "战斗补给")
			row._rightTop:SetText("未携带")
			row._rightTop:SetTextColor(T.Unpack(T.Colors.orange))
			row._rightSub:SetText((cb.ahUnitPrice and (ns.Compat.FormatMoneyPlain(cb.ahUnitPrice) .. " · 跳转")) or "点击搜索")
			row._itemID = cb.itemID
			row._itemName = cb.name
			row:Show()
			y = y + 58
		end
	end

	hideRows(boeRows, used + 1)
	panel._scroll:SetContentHeight(math.max(60, y + 6), false)

	local ratioPct = floor((ah.budgetRatio or 0.4) * 100)
	panel._foot:SetText(string.format("注：已自动过滤超钱包 %d%% 装绑（跳过 %d 件），免费任务可替代部位已降权提醒（%d 件）。",
		ratioPct, ah.overBudgetCount or 0, ah.questSkippedCount or 0))
end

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

	panel._budgetBtn:SetLabel("预算 " .. ns.Compat.FormatMoneyPlain((rep.ah and rep.ah.maxBudget) or 0))
	panel._cartTab:SetLabel(pendingCnt > 0 and ("购物清单 (" .. tostring(pendingCnt) .. ")") or "购物清单")
	panel._cartTab:SetActive(activeMode == "cart")
	panel._boeTab:SetActive(activeMode == "boe")

	if activeMode == "cart" then
		renderCartMode(sc)
	else
		renderBOEMode(rep, sc)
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
			-- Wide screen: place GearForge cleanly side-by-side right of CraftForge!
			if switcher then switcher:Hide() end
			internalToggle = true
			if not cf:IsShown() then cf:Show() end
			internalToggle = false
			panel:ClearAllPoints()
			panel:SetPoint("TOPLEFT", cf, "TOPRIGHT", 6, 0)
			panel:Show()
		else
			-- Compact screen: dock sleek 2-tab Switcher Bar above sidebar so ONLY ONE is shown at a time!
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
	if panel then panel._userDragged = false end
	ns.After(0.15, function()
		if ns.ShoppingList and ns.ShoppingList.GetPendingCount() > 0 then
			activeMode = "cart"
		else
			activeMode = "boe"
		end
		ns.UpgradeAggregator.RunAudit()
		AHCompanion.Refresh()
		-- Second pass after 0.2s in case CraftForgeAuctionSidebar mounts slightly later
		ns.After(0.2, function()
			if ns.PriceEngine and ns.PriceEngine.IsAHOpen() then
				AHCompanion.Refresh()
			end
		end)
	end)
end)

ns.RegisterEvent("AUCTION_HOUSE_CLOSED", function()
	dockChoice = nil
	if panel then panel:Hide() end
	if switcher then switcher:Hide() end
	local cf = _G.CraftForgeAuctionSidebar
	if cf then cf._gfWasCoexisting = false end
end)

ns.On("SCAN_PROGRESS", function()
	if panel and panel:IsShown() then AHCompanion.Refresh() end
end)
ns.On("AUDIT_UPDATED", function()
	if panel and panel:IsShown() then AHCompanion.Refresh() end
end)
ns.On("SHOPPING_LIST_UPDATED", function()
	if (panel and panel:IsShown()) or (switcher and switcher:IsShown()) then AHCompanion.Refresh() end
end)
ns.On("AH_LISTING_READY", function()
	if panel and panel:IsShown() and activeMode == "cart" then AHCompanion.Refresh() end
end)
