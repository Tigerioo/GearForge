-- GearForge UI/MainWindow.lua
-- Original Obsidian Forge Dual-Pane Workbench (748x552):
--   * Left Pane: Character Spec/Budget Bar + 17-Slot PaperdollPanel with live 3D DressUpModel Try-On
--   * Right Pane:
--       - Tab 1 (装备升级): Selected Slot Baseline + Source Filters (全部/任务/AH装绑/5人本)
--         + Candidate Comparison Cards (hover native GameTooltip + 3D 试穿 + inline Accordion Acquisition Route!)
--         + 1-click toggle to Cross-Slot Overview (全身总览)
--       - Tab 2 (附魔体检): 10-slot Forever enchant audit synced with left Paperdoll enchant highlight mode
--       - Tab 3 (食药增益): Well Fed / Elixir / Weapon Stone-Oil status + Self-Cook vs AH comparison
--       - Tab 4 (露营睡袋): Cozy Sleeping Bag 211527, Tents, 3-Tier Campfires, 1h Buff & 10 Prof Facilities

local _, ns = ...

local MainWindow = {}
ns.MainWindow = MainWindow

local ipairs, pairs, max, floor, pcall = ipairs, pairs, math.max, math.floor, pcall

local win
local tabButtons = {}
local filterButtons = {}
local rowPool = {}
local candPool = {}
local dungPool = {}
local cartPool = {}
local bisPool = {}
local cartBar
local ahSummaryCard
local bisHeaderCard
local foodBuffBar
local foodHeaderCard
local heroCard
local specMenu
local copyPopup

local selectedSlotID = nil     -- Currently selected Paperdoll slotID (auto-picks bestSlotID on open)
local viewOverview = false     -- false = Per-Slot Candidate Browser, true = Cross-Slot Overview
local sourceFilter = "all"     -- "all" | "quest" | "ah" | "dungeon" | "raid"
local includeUpcoming = true   -- Show Lv+1..Lv+5 upcoming preview gear
local includeEndgame = true    -- Show Lv.60 Raids, Reputation & Own-Faction PvP Rank gear
local searchQuery = ""         -- Non-empty = Global All-Item Search across entire gear DB
local searchOnlyUsable = false -- false = 全职业 (all 7,600+ items), true = 仅本职业
local searchOnlyUpgrades = false -- false = 全部匹配, true = 仅看有提升
local searchDebounceVer = 0
local searchOffset, lastSearchKey = 0, nil
local lastViewKey
local function toggleSelection(current, value)
	-- false means explicitly collapsed. nil still auto-opens the first result.
	if current == value then return false end
	return value
end
local expandedItemID = nil     -- Accordion: itemID whose Acquisition Route drawer is currently expanded
local expandedDungeonKey = nil -- Accordion: dungeon key expanded in 下副本 view
local expandedZoneKey = nil    -- Accordion: quest zone key expanded in 做任务(按地区) view
local expandedRouteItemID = nil -- Accordion: itemID expanded in 用钱买 / 做任务(排行) view
local expandedBisSlotID = nil  -- Accordion: slotID expanded in BiS清单 view
local bisLevelOverride = nil   -- nil = auto PickDefaultLevel(playerLv) | 20 | 30 | 40 | 50 | 60
local bisOnlyMissing = false   -- false = 全部槽位, true = 仅看未获取
local dungeonShowAll = false   -- false = level-appropriate / Lv.60 endgame; true = all 29 5-man dungeons
local routeMode = "quest"      -- "quest" (做任务) | "ah" (用钱买) | "dungeon" (下副本) | "bis" (BiS清单)
local questGroupByZone = true  -- true = group quests by starting map/zone; false = flat gain rank
local foodCategory = "food"    -- "food" | "elixir" | "weapon"
local foodSortMode = "value"   -- "value" (性价比) | "power" (最高提升) | "cheap" (最便宜)
local selectedBuffSlot = nil   -- Non-nil = filter Food Tab list to this Buff Bar channel (best-first!)
local disabledBuffSlots = {}   -- [buffSlotKey] = true when user right-clicks a slot off in Simulated Buff Bar

local TABS = {
	{ key = "gear",    label = "装备升级" },
	{ key = "routes",  label = "获取路线" },
	{ key = "enchant", label = "附魔体检" },
	{ key = "food",    label = "食药增益" },
	{ key = "camp",    label = "露营睡袋" },
}

local SOURCE_FILTERS = {
	{ key = "all",     label = "全部",   w = 44 },
	{ key = "quest",   label = "任务",   w = 44 },
	{ key = "ah",      label = "AH装绑", w = 58 },
	{ key = "dungeon", label = "5人本",  w = 52 },
	{ key = "raid",    label = "团本",   w = 44 },
}

local function savePosition()
	if not win then return end
	local db = ns.GetDB()
	local pt, _, relPt, x, y = win:GetPoint(1)
	if pt and x and y then
		db.ui.point = { pt, "UIParent", relPt or pt, floor(x + 0.5), floor(y + 0.5) }
	end
end

function MainWindow.ResetPosition()
	if not win then return end
	win:ClearAllPoints()
	win:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
	savePosition()
end

function MainWindow.GetFrame() return win end
function MainWindow.IsShown() return win ~= nil and win.IsShown and win:IsShown() and true or false end
function MainWindow.GetSelectedSlot() return selectedSlotID end

local function executeAction(actionKind, data)
	if actionKind == "nav" and data then
		if data.navTarget then ns.Navigator.StartNav(data.navTarget) else ns.Print(data.note or data.sub or "暂无确切位置。") end
	elseif actionKind == "ah" then
		if ns.PriceEngine and ns.PriceEngine.IsAHOpen() and data and data.itemID then
			ns.PriceEngine.SearchItemInAH(data.itemID, data.itemName or data.name)
		else
			ns.Navigator.NavigateToAuctioneer(data and (data.itemName or data.name) and ("拍卖行购买：" .. (data.itemName or data.name)) or nil)
		end
	elseif actionKind == "open_prof" and data and data.profKey then
		if not ns.Compat.OpenProfession(data.profKey) then
			ns.Print("请先学习或手动打开对应专业窗口。")
		end
	elseif actionKind == "tab_enchant" then
		MainWindow.OpenTab("enchant")
	elseif actionKind == "tab_camp" then
		MainWindow.OpenTab("camp")
	elseif actionKind == "tab_food" then
		MainWindow.OpenTab("food")
	elseif actionKind == "tab_dungeon" then
		MainWindow.OpenTab("dungeon")
	elseif actionKind == "tab_cart" then
		MainWindow.OpenTab("cart")
	elseif actionKind == "tip" and data then
		ns.Print(data.note or data.sub or "暂无确切位置。")
	end
end

local function printQuestChain(c)
	if c.nav and c.nav.incomplete then ns.Print("部分前置条件未知，以下仅列已收录的步骤。") end
	local ch = c.nav and c.nav.chain or {}
	if #ch == 0 then
		ns.Print(string.format("任务【%s】（需 %d 级）：%s", c.questName or "", c.reqLv or 1, c.routeNote or c.note or ""))
	else
		local parts = {}
		for i, st in ipairs(ch) do
			parts[#parts + 1] = string.format("%d.%s%s", i, st.name or "", st.done and "[已完成]" or "")
		end
		ns.Print("任务链：" .. table.concat(parts, " -> "))
	end
end

---------------------------------------------------------------------------
-- Pooled Generic Row (used by Overview, Enchant, Food, Camp tabs)
---------------------------------------------------------------------------

local function ensureCopyPopup()
	if copyPopup or type(CreateFrame) ~= "function" then return copyPopup end
	local T = ns.Theme
	copyPopup = CreateFrame("Frame", "GearForgeCopyPopup", UIParent)
	copyPopup:SetSize(308, 88)
	copyPopup:SetFrameStrata("DIALOG")
	if copyPopup.SetToplevel then copyPopup:SetToplevel(true) end
	copyPopup:SetClampedToScreen(true)
	copyPopup:EnableMouse(true)
	copyPopup:SetMovable(true)
	copyPopup:RegisterForDrag("LeftButton")
	copyPopup:SetScript("OnDragStart", function(self) self:StartMoving() end)
	copyPopup:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
	T.StylePanel(copyPopup, T.Colors.bgCard, T.Colors.borderAccent, { topSheen = true, accentBar = true, accentColor = T.Colors.amberBright })
	copyPopup:SetScale(ns.GetUIScale and ns.GetUIScale() or 1.0)
	if type(UISpecialFrames) == "table" then
		table.insert(UISpecialFrames, "GearForgeCopyPopup")
	end

	local hdr = T.CreateFontString(copyPopup, 11, T.Colors.amberBright, "LEFT")
	hdr:SetPoint("TOPLEFT", copyPopup, "TOPLEFT", 12, -8)
	hdr:SetText("复制物品名称（按 Ctrl+C / Cmd+C）")
	copyPopup._hdr = hdr

	local closeBtn = T.CreateIconButton(copyPopup, 18, "close", T.Colors.textSub, "关闭（ESC）")
	closeBtn:SetPoint("TOPRIGHT", copyPopup, "TOPRIGHT", -7, -6)
	closeBtn:SetScript("OnClick", function() copyPopup:Hide() end)

	local boxWrap = CreateFrame("Frame", nil, copyPopup)
	boxWrap:SetPoint("TOPLEFT", copyPopup, "TOPLEFT", 12, -30)
	boxWrap:SetSize(210, 26)
	T.StylePanel(boxWrap, T.Colors.bgInset, T.Colors.amberBright)

	local eb = CreateFrame("EditBox", "GearForgeCopyBox", boxWrap)
	eb:SetPoint("TOPLEFT", boxWrap, "TOPLEFT", 6, -2)
	eb:SetPoint("BOTTOMRIGHT", boxWrap, "BOTTOMRIGHT", -6, 2)
	if eb.SetAutoFocus then eb:SetAutoFocus(false) end
	if eb.SetFont and STANDARD_TEXT_FONT then eb:SetFont(STANDARD_TEXT_FONT, 14, "") end
	if eb.SetTextColor then eb:SetTextColor(T.Unpack(T.Colors.amberBright)) end
	if eb.SetJustifyH then eb:SetJustifyH("LEFT") end
	eb:SetScript("OnEscapePressed", function(self)
		if self.ClearFocus then self:ClearFocus() end
		copyPopup:Hide()
	end)
	eb:SetScript("OnEnterPressed", function(self)
		if self.ClearFocus then self:ClearFocus() end
		copyPopup:Hide()
	end)
	eb:SetScript("OnEditFocusGained", function(self)
		if self.HighlightText then self:HighlightText() end
	end)
	copyPopup._box = eb

	local actBtn = T.CreateGhostButton(copyPopup, 70, 26, "全选", T.Colors.jade, true)
	actBtn:SetPoint("LEFT", boxWrap, "RIGHT", 6, 0)
	copyPopup._actBtn = actBtn

	local hint = T.CreateFontString(copyPopup, 10, T.Colors.textSub, "LEFT")
	hint:SetPoint("BOTTOMLEFT", copyPopup, "BOTTOMLEFT", 12, 8)
	hint:SetWidth(284)
	hint:SetWordWrap(false)
	hint:SetText("打开拍卖行时右键直搜 · Shift+右键随时复制")
	copyPopup._hint = hint

	copyPopup:Hide()
	return copyPopup
end

function MainWindow.ShowCopyPopup(text, itemID)
	local clean = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if clean == "" and itemID and ns.Compat and ns.Compat.GetItemName then
		clean = ns.Compat.GetItemName(itemID) or ""
	end
	if clean == "" then return false end
	local pop = ensureCopyPopup()
	if not pop then return false end
	pop:SetScale(ns.GetUIScale and ns.GetUIScale() or 1.0)
	pop:ClearAllPoints()
	if win and win:IsShown() then
		pop:SetPoint("CENTER", win, "CENTER", 0, 24)
	else
		pop:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
	end
	pop._itemID = itemID
	pop._copyText = clean
	local ahOpen = ns.PriceEngine and ns.PriceEngine.IsAHOpen and ns.PriceEngine.IsAHOpen()
	if ahOpen and itemID then
		pop._actBtn:SetLabel("搜拍卖行")
		pop._actBtn:SetScript("OnClick", function()
			ns.PriceEngine.SearchItemInAH(itemID, clean, 1)
			pop:Hide()
		end)
		pop._hint:SetText("已全选 · 按 Ctrl+C/Cmd+C 复制，或点右侧直搜拍卖行")
	else
		pop._actBtn:SetLabel("全选")
		pop._actBtn:SetScript("OnClick", function()
			if pop._box.SetFocus then pop._box:SetFocus() end
			if pop._box.HighlightText then pop._box:HighlightText() end
		end)
		pop._hint:SetText("已全选 · 按 Ctrl+C/Cmd+C 复制 · 打开拍卖行时右键直搜")
	end
	pop:Show()
	if pop.Raise then pop:Raise() end
	pop._box:SetText(clean)
	if pop._box.SetFocus then pop._box:SetFocus() end
	if pop._box.HighlightText then pop._box:HighlightText() end
	return true
end

local function handleItemRightClick(itemID, itemName, qty)
	local name = itemName or (itemID and ns.Compat and ns.Compat.GetItemName and ns.Compat.GetItemName(itemID)) or ""
	if name == "" and not itemID then return false end
	local forceCopy = (IsShiftKeyDown and IsShiftKeyDown()) == true
	if not forceCopy and ns.PriceEngine and ns.PriceEngine.IsAHOpen and ns.PriceEngine.IsAHOpen() then
		ns.PriceEngine.SearchItemInAH(itemID, name, qty or 1)
		ns.Print(string.format("已在拍卖行搜索【%s】（Shift+右键可复制名称）", name))
		return true
	end
	return MainWindow.ShowCopyPopup(name, itemID)
end
MainWindow.HandleItemRightClick = handleItemRightClick

local function acquireRow(idx, parent)
	local row = rowPool[idx]
	if not row then
		local T = ns.Theme
		row = CreateFrame("Button", nil, parent)
		row:SetSize(386, 54)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		T.StylePanel(row, T.Colors.bgSubCard, T.Colors.border, { accentBar = true, accentColor = T.Colors.amber })

		local glyph = T.CreateGlyph(row, "dot", 11, T.Colors.green)
		glyph:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -10)
		glyph:Hide()
		row._glyph = glyph

		local title = T.CreateFontString(row, 12, T.Colors.text, "LEFT")
		title:SetPoint("TOPLEFT", row, "TOPLEFT", 12, -8)
		title:SetWidth(272)
		title:SetWordWrap(false)
		row._title = title

		local sub = T.CreateFontString(row, 10, T.Colors.textSub, "LEFT")
		sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
		sub:SetWidth(272)
		sub:SetWordWrap(false)
		row._sub = sub

		local rightTop = T.CreateFontString(row, 11, T.Colors.green, "RIGHT")
		rightTop:SetPoint("TOPRIGHT", row, "TOPRIGHT", -10, -8)
		rightTop:SetWidth(96)
		rightTop:SetWordWrap(false)
		row._rightTop = rightTop

		local rightSub = T.CreateFontString(row, 10, T.Colors.textDim, "RIGHT")
		rightSub:SetPoint("TOPRIGHT", rightTop, "BOTTOMRIGHT", 0, -4)
		rightSub:SetWidth(96)
		rightSub:SetWordWrap(false)
		row._rightSub = rightSub

		row:SetScript("OnEnter", function(self)
			self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgHover))
			if self._tipText and GameTooltip then
				GameTooltip:SetOwner(self, "ANCHOR_LEFT")
				GameTooltip:SetText(self._tipTitle or "", T.Unpack(T.Colors.amberBright))
				GameTooltip:AddLine(self._tipText, 0.92, 0.88, 0.84, true)
				GameTooltip:Show()
			end
		end)
		row:SetScript("OnLeave", function(self)
			self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgSubCard))
			if GameTooltip then GameTooltip:Hide() end
		end)
		row:SetScript("OnClick", function(self, btn)
			if btn == "RightButton" and (self._itemID or self._itemName) then
				handleItemRightClick(self._itemID, self._itemName, self._qty)
			elseif self._onClick then
				self._onClick()
			end
		end)

		rowPool[idx] = row
	end
	row._itemID = nil
	row._itemName = nil
	row._qty = nil
	row:SetParent(parent)
	return row
end

local function hideUnusedRows(used)
	for i = used + 1, #rowPool do rowPool[i]:Hide() end
end

---------------------------------------------------------------------------
-- Pooled Per-Slot Candidate Card (with Native Item Tooltip, 3D Try-On & Inline Route Drawer)
---------------------------------------------------------------------------

local function acquireCandCard(idx, parent)
	local card = candPool[idx]
	if not card then
		local T = ns.Theme
		card = CreateFrame("Button", nil, parent)
		card:SetSize(386, 60)
		card:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		T.StylePanel(card, T.Colors.bgSubCard, T.Colors.border, { accentBar = true, accentColor = T.Colors.green })

		-- Interactive 34x34 Item Icon (hover displays native WoW Item Tooltip!)
		local icBtn = CreateFrame("Button", nil, card)
		icBtn:SetSize(34, 34)
		icBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -12)
		icBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		T.StylePanel(icBtn, T.Colors.bgInset, T.Colors.border)
		local icTex = icBtn:CreateTexture(nil, "ARTWORK")
		icTex:SetPoint("TOPLEFT", icBtn, "TOPLEFT", 2, -2)
		icTex:SetPoint("BOTTOMRIGHT", icBtn, "BOTTOMRIGHT", -2, 2)
		icTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		icBtn._tex = icTex
		icBtn:SetScript("OnEnter", function(self)
			if GameTooltip and self._itemID then
				GameTooltip:SetOwner(self, "ANCHOR_LEFT")
				if GameTooltip.SetItemByID then
					pcall(GameTooltip.SetItemByID, GameTooltip, self._itemID)
				elseif GameTooltip.SetHyperlink then
					pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. tostring(self._itemID))
				end
				if GameTooltip.AddLine then
					local ahOpen = ns.PriceEngine and ns.PriceEngine.IsAHOpen and ns.PriceEngine.IsAHOpen()
					GameTooltip:AddLine(" ")
					GameTooltip:AddLine(ahOpen
						and "左键：3D试穿 | 右键：直接在拍卖行搜索 | Shift+右键：复制名称"
						or "左键：3D试穿 | 右键：弹窗复制物品名称", 0.26, 0.83, 0.77, true)
				end
				GameTooltip:Show()
			end
		end)
		icBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
		icBtn:SetScript("OnClick", function(self, btn)
			if btn == "RightButton" then
				handleItemRightClick(self._itemID, self._itemName, 1)
			elseif self._itemID and ns.PaperdollPanel then
				ns.PaperdollPanel.TryOn(self._itemID, self._itemName)
			end
		end)
		card._icBtn = icBtn

		local title = T.CreateFontString(card, 12, T.Colors.text, "LEFT")
		title:SetPoint("TOPLEFT", icBtn, "TOPRIGHT", 8, 1)
		title:SetWidth(232)
		title:SetWordWrap(false)
		card._title = title

		local gainTxt = T.CreateFontString(card, 12, T.Colors.green, "RIGHT")
		gainTxt:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -10)
		gainTxt:SetWidth(82)
		gainTxt:SetWordWrap(false)
		card._gainTxt = gainTxt

		local sub = T.CreateFontString(card, 10, T.Colors.textSub, "LEFT")
		sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
		sub:SetWidth(226)
		sub:SetWordWrap(false)
		card._sub = sub

		-- Right compact action pills: [试穿] + [路线]
		local routeBtn = T.CreateGhostButton(card, 44, 18, "路线", T.Colors.jade, true)
		routeBtn:SetPoint("TOPRIGHT", gainTxt, "BOTTOMRIGHT", 0, -4)
		card._routeBtn = routeBtn

		local tryBtn = T.CreateGhostButton(card, 42, 18, "试穿", T.Colors.amberBright, true)
		tryBtn:SetPoint("RIGHT", routeBtn, "LEFT", -4, 0)
		card._tryBtn = tryBtn

		-- Inline Expandable Acquisition Route Drawer (hidden until expanded!)
		local drawer = CreateFrame("Frame", nil, card)
		drawer:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -58)
		drawer:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -58)
		drawer:SetHeight(82)
		T.StylePanel(drawer, T.Colors.bgInset, T.Colors.borderAccent)

		local rLine1 = T.CreateFontString(drawer, 11, T.Colors.jade, "LEFT")
		rLine1:SetPoint("TOPLEFT", drawer, "TOPLEFT", 8, -7)
		rLine1:SetWidth(350)
		rLine1:SetWordWrap(false)
		drawer._line1 = rLine1

		local rLine2 = T.CreateFontString(drawer, 10, T.Colors.textSub, "LEFT")
		rLine2:SetPoint("TOPLEFT", rLine1, "BOTTOMLEFT", 0, -4)
		rLine2:SetWidth(350)
		rLine2:SetWordWrap(false)
		drawer._line2 = rLine2

		local ctaBtn = T.CreatePrimaryButton(drawer, 240, 24, "带我去获取")
		ctaBtn:SetPoint("BOTTOMLEFT", drawer, "BOTTOMLEFT", 8, 8)
		drawer._ctaBtn = ctaBtn

		local extraBtn = T.CreateGhostButton(drawer, 102, 24, "查看任务链", T.Colors.text, true)
		extraBtn:SetPoint("LEFT", ctaBtn, "RIGHT", 8, 0)
		drawer._extraBtn = extraBtn

		drawer:Hide()
		card._drawer = drawer

		card:SetScript("OnEnter", function(self)
			if not self._expanded then
				self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgHover))
			end
		end)
		card:SetScript("OnLeave", function(self)
			self._gfBg:SetVertexColor(T.Unpack(self._expanded and T.Colors.bgCard or T.Colors.bgSubCard))
		end)
		card:SetScript("OnClick", function(self, btn)
			if btn == "RightButton" then
				handleItemRightClick(self._icBtn._itemID, self._icBtn._itemName, 1)
			elseif self._onLeftClick then
				self._onLeftClick()
			end
		end)

		candPool[idx] = card
	end
	card:SetParent(parent)
	return card
end

local function hideUnusedCands(used)
	for i = used + 1, #candPool do candPool[i]:Hide() end
end

local function hideUnusedDungeons(used)
	for i = used + 1, #dungPool do dungPool[i]:Hide() end
end

local function hideUnusedCart(used)
	for i = used + 1, #cartPool do cartPool[i]:Hide() end
end

local function hideUnusedBis(used)
	for i = used + 1, #bisPool do bisPool[i]:Hide() end
end

---------------------------------------------------------------------------
-- Pooled 16-Slot BiS Checklist Card & Pinned Phase/Progress Header
---------------------------------------------------------------------------

local MAX_BIS_PICK_ROWS = 4

local function acquireBisCard(idx, parent)
	local card = bisPool[idx]
	if not card then
		local T = ns.Theme
		card = CreateFrame("Button", nil, parent)
		card:SetSize(386, 60)
		card:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		T.StylePanel(card, T.Colors.bgSubCard, T.Colors.border, { accentBar = true, accentColor = T.Colors.amberBright })

		local icBtn = CreateFrame("Button", nil, card)
		icBtn:SetSize(34, 34)
		icBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -12)
		icBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		T.StylePanel(icBtn, T.Colors.bgInset, T.Colors.border)
		local icTex = icBtn:CreateTexture(nil, "ARTWORK")
		icTex:SetPoint("TOPLEFT", icBtn, "TOPLEFT", 2, -2)
		icTex:SetPoint("BOTTOMRIGHT", icBtn, "BOTTOMRIGHT", -2, 2)
		icTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		icBtn._tex = icTex
		icBtn:SetScript("OnEnter", function(self)
			if GameTooltip and self._itemID then
				GameTooltip:SetOwner(self, "ANCHOR_LEFT")
				if GameTooltip.SetItemByID then
					pcall(GameTooltip.SetItemByID, GameTooltip, self._itemID)
				elseif GameTooltip.SetHyperlink then
					pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. tostring(self._itemID))
				end
				if GameTooltip.AddLine then
					local ahOpen = ns.PriceEngine and ns.PriceEngine.IsAHOpen and ns.PriceEngine.IsAHOpen()
					GameTooltip:AddLine(" ")
					GameTooltip:AddLine(ahOpen
						and "左键：3D试穿 | 右键：直接在拍卖行搜索 | Shift+右键：复制名称"
						or "左键：3D试穿 | 右键：弹窗复制物品名称", 0.26, 0.83, 0.77, true)
				end
				GameTooltip:Show()
			end
		end)
		icBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
		icBtn:SetScript("OnClick", function(self, btn)
			if btn == "RightButton" then
				handleItemRightClick(self._itemID, self._itemName, 1)
			elseif self._itemID and ns.PaperdollPanel then
				ns.PaperdollPanel.TryOn(self._itemID, self._itemName)
			end
		end)
		card._icBtn = icBtn

		local title = T.CreateFontString(card, 12, T.Colors.text, "LEFT")
		title:SetPoint("TOPLEFT", icBtn, "TOPRIGHT", 8, 1)
		title:SetWidth(232)
		title:SetWordWrap(false)
		card._title = title

		local statusTxt = T.CreateFontString(card, 11, T.Colors.amberBright, "RIGHT")
		statusTxt:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -10)
		statusTxt:SetWidth(82)
		statusTxt:SetWordWrap(false)
		card._statusTxt = statusTxt

		local sub = T.CreateFontString(card, 10, T.Colors.textSub, "LEFT")
		sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
		sub:SetWidth(226)
		sub:SetWordWrap(false)
		card._sub = sub

		local detailBtn = T.CreateGhostButton(card, 44, 18, "备选", T.Colors.jade, true)
		detailBtn:SetPoint("TOPRIGHT", statusTxt, "BOTTOMRIGHT", 0, -4)
		card._detailBtn = detailBtn

		local tryBtn = T.CreateGhostButton(card, 42, 18, "试穿", T.Colors.amberBright, true)
		tryBtn:SetPoint("RIGHT", detailBtn, "LEFT", -4, 0)
		card._tryBtn = tryBtn

		local drawer = CreateFrame("Frame", nil, card)
		drawer:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -58)
		drawer:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -58)
		drawer:SetHeight(110)
		T.StylePanel(drawer, T.Colors.bgInset, T.Colors.borderAccent)

		drawer._pickRows = {}
		for r = 1, MAX_BIS_PICK_ROWS do
			local pr = CreateFrame("Button", nil, drawer)
			pr:SetSize(350, 21)
			pr:SetPoint("TOPLEFT", drawer, "TOPLEFT", 8, -6 - (r - 1) * 22)
			pr:RegisterForClicks("LeftButtonUp", "RightButtonUp")

			local pl = T.CreateFontString(pr, 11, T.Colors.text, "LEFT")
			pl:SetPoint("LEFT", pr, "LEFT", 2, 0)
			pl:SetWidth(252)
			pl:SetWordWrap(false)
			pr._left = pl

			local prt = T.CreateFontString(pr, 10, T.Colors.textSub, "RIGHT")
			prt:SetPoint("RIGHT", pr, "RIGHT", -2, 0)
			prt:SetWidth(92)
			prt:SetWordWrap(false)
			pr._right = prt

			pr:SetScript("OnEnter", function(self)
				if GameTooltip and self._itemID then
					GameTooltip:SetOwner(self, "ANCHOR_LEFT")
					if GameTooltip.SetItemByID then
						pcall(GameTooltip.SetItemByID, GameTooltip, self._itemID)
					elseif GameTooltip.SetHyperlink then
						pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. tostring(self._itemID))
					end
					if GameTooltip.AddLine then
						GameTooltip:AddLine(" ")
						GameTooltip:AddLine("左键：3D试穿 | 右键：拍卖行搜索 / 复制名称", 0.26, 0.83, 0.77, true)
					end
					GameTooltip:Show()
				end
			end)
			pr:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
			pr:SetScript("OnClick", function(self, btn)
				if btn == "RightButton" then
					handleItemRightClick(self._itemID, self._itemName, 1)
				elseif self._itemID and ns.PaperdollPanel then
					ns.PaperdollPanel.TryOn(self._itemID, self._itemName)
				end
			end)
			pr:Hide()
			drawer._pickRows[r] = pr
		end

		local enchLine = T.CreateFontString(drawer, 10, T.Colors.jade, "LEFT")
		enchLine:SetWidth(350)
		enchLine:SetWordWrap(false)
		drawer._enchLine = enchLine

		local ctaBtn = T.CreatePrimaryButton(drawer, 236, 24, "带我去获取")
		ctaBtn:SetPoint("BOTTOMLEFT", drawer, "BOTTOMLEFT", 8, 8)
		drawer._ctaBtn = ctaBtn

		local extraBtn = T.CreateGhostButton(drawer, 106, 24, "复制名称", T.Colors.text, true)
		extraBtn:SetPoint("LEFT", ctaBtn, "RIGHT", 8, 0)
		drawer._extraBtn = extraBtn

		drawer:Hide()
		card._drawer = drawer

		card:SetScript("OnEnter", function(self)
			if not self._expanded then
				self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgHover))
			end
		end)
		card:SetScript("OnLeave", function(self)
			self._gfBg:SetVertexColor(T.Unpack(self._expanded and T.Colors.bgCard or T.Colors.bgSubCard))
		end)
		card:SetScript("OnClick", function(self, btn)
			if btn == "RightButton" then
				handleItemRightClick(self._icBtn._itemID, self._icBtn._itemName, 1)
			elseif self._onLeftClick then
				self._onLeftClick()
			end
		end)

		bisPool[idx] = card
	end
	card:SetParent(parent)
	return card
end

local function ensureBisHeaderCard(parent)
	if bisHeaderCard then
		bisHeaderCard:SetParent(parent)
		return bisHeaderCard
	end
	local T = ns.Theme
	bisHeaderCard = CreateFrame("Frame", "GearForgeBisHeaderCard", parent)
	bisHeaderCard:SetHeight(62)
	T.StylePanel(bisHeaderCard, T.Colors.bgCard, T.Colors.borderAccent, { topSheen = true, accentBar = true, accentColor = T.Colors.amberBright })

	bisHeaderCard._lvBtns = {}
	local lvs = { 20, 30, 40, 50, 60 }
	for i, lv in ipairs(lvs) do
		local b = T.CreateGhostButton(bisHeaderCard, 48, 22, tostring(lv) .. "级", T.Colors.textSub, true)
		b:SetPoint("TOPLEFT", bisHeaderCard, "TOPLEFT", 10 + (i - 1) * 52, -6)
		b:SetScript("OnClick", function()
			MainWindow.SetBisLevel(lv)
		end)
		bisHeaderCard._lvBtns[lv] = b
	end

	local missBtn = T.CreateGhostButton(bisHeaderCard, 92, 22, "仅看未获取", T.Colors.jade, true)
	missBtn:SetPoint("TOPRIGHT", bisHeaderCard, "TOPRIGHT", -10, -6)
	missBtn:SetScript("OnClick", function()
		MainWindow.ToggleBisOnlyMissing()
	end)
	bisHeaderCard._missBtn = missBtn

	local barBg = CreateFrame("Frame", nil, bisHeaderCard)
	barBg:SetSize(382, 20)
	barBg:SetPoint("TOPLEFT", bisHeaderCard, "TOPLEFT", 10, -34)
	T.StylePanel(barBg, T.Colors.bgInset, T.Colors.border)
	local barFill = barBg:CreateTexture(nil, "ARTWORK")
	barFill:SetTexture(T.WHITE)
	barFill:SetVertexColor(T.Unpack(T.Colors.greenBg))
	barFill:SetPoint("TOPLEFT", barBg, "TOPLEFT", 1, -1)
	barFill:SetPoint("BOTTOMLEFT", barBg, "BOTTOMLEFT", 1, 1)
	barFill:SetWidth(2)
	barBg._fill = barFill

	local barTxt = T.CreateFontString(barBg, 10, T.Colors.text, "LEFT")
	barTxt:SetPoint("LEFT", barBg, "LEFT", 8, 0)
	barTxt:SetWidth(366)
	barTxt:SetWordWrap(false)
	barBg._txt = barTxt
	bisHeaderCard._bar = barBg

	bisHeaderCard:Hide()
	return bisHeaderCard
end

---------------------------------------------------------------------------
-- Pooled 5-Man Dungeon Advisor Card (with Expandable Needed Drops & 3D Try-On)
---------------------------------------------------------------------------

local MAX_DUNGEON_DROP_ROWS = 8

local function acquireDungeonCard(idx, parent)
	local card = dungPool[idx]
	if not card then
		local T = ns.Theme
		card = CreateFrame("Button", nil, parent)
		card:SetSize(386, 62)
		T.StylePanel(card, T.Colors.bgSubCard, T.Colors.border, { accentBar = true, accentColor = T.Colors.jade })

		local title = T.CreateFontString(card, 12, T.Colors.text, "LEFT")
		title:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -9)
		title:SetWidth(268)
		title:SetWordWrap(false)
		card._title = title

		local needTxt = T.CreateFontString(card, 12, T.Colors.green, "RIGHT")
		needTxt:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -9)
		needTxt:SetWidth(94)
		needTxt:SetWordWrap(false)
		card._needTxt = needTxt

		local sub = T.CreateFontString(card, 10, T.Colors.textSub, "LEFT")
		sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
		sub:SetWidth(268)
		sub:SetWordWrap(false)
		card._sub = sub

		local gainTxt = T.CreateFontString(card, 10, T.Colors.amberBright, "RIGHT")
		gainTxt:SetPoint("TOPRIGHT", needTxt, "BOTTOMRIGHT", 0, -5)
		gainTxt:SetWidth(94)
		gainTxt:SetWordWrap(false)
		card._gainTxt = gainTxt

		local drawer = CreateFrame("Frame", nil, card)
		drawer:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -58)
		drawer:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -58)
		drawer:SetHeight(80)
		T.StylePanel(drawer, T.Colors.bgInset, T.Colors.borderAccent)

		drawer._dropRows = {}
		for r = 1, MAX_DUNGEON_DROP_ROWS do
			local dr = CreateFrame("Button", nil, drawer)
			dr:SetSize(350, 21)
			dr:SetPoint("TOPLEFT", drawer, "TOPLEFT", 8, -6 - (r - 1) * 22)
			dr:RegisterForClicks("LeftButtonUp", "RightButtonUp")

			local dl = T.CreateFontString(dr, 11, T.Colors.text, "LEFT")
			dl:SetPoint("LEFT", dr, "LEFT", 2, 0)
			dl:SetWidth(246)
			dl:SetWordWrap(false)
			dr._left = dl

			local drt = T.CreateFontString(dr, 10, T.Colors.textSub, "RIGHT")
			drt:SetPoint("RIGHT", dr, "RIGHT", -2, 0)
			drt:SetWidth(98)
			drt:SetWordWrap(false)
			dr._right = drt

			dr:SetScript("OnEnter", function(self)
				if GameTooltip and self._itemID then
					GameTooltip:SetOwner(self, "ANCHOR_LEFT")
					if GameTooltip.SetItemByID then
						pcall(GameTooltip.SetItemByID, GameTooltip, self._itemID)
					elseif GameTooltip.SetHyperlink then
						pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. tostring(self._itemID))
					end
					GameTooltip:Show()
				end
			end)
			dr:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
			dr:SetScript("OnClick", function(self, btn)
				if btn == "RightButton" then
					handleItemRightClick(self._itemID, self._itemName, 1)
				elseif self._itemID and ns.PaperdollPanel then
					ns.PaperdollPanel.TryOn(self._itemID, self._itemName)
				end
			end)
			dr:Hide()
			drawer._dropRows[r] = dr
		end

		local navBtn = T.CreatePrimaryButton(drawer, 236, 24, "带我去副本入口")
		navBtn:SetPoint("BOTTOMLEFT", drawer, "BOTTOMLEFT", 8, 8)
		drawer._navBtn = navBtn

		local listBtn = T.CreateGhostButton(drawer, 106, 24, "打印全掉落", T.Colors.text, true)
		listBtn:SetPoint("LEFT", navBtn, "RIGHT", 8, 0)
		drawer._listBtn = listBtn

		drawer:Hide()
		card._drawer = drawer

		card:SetScript("OnEnter", function(self)
			if not self._expanded then
				self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgHover))
			end
		end)
		card:SetScript("OnLeave", function(self)
			self._gfBg:SetVertexColor(T.Unpack(self._expanded and T.Colors.bgCard or T.Colors.bgSubCard))
		end)

		dungPool[idx] = card
	end
	card:SetParent(parent)
	return card
end

---------------------------------------------------------------------------
-- Pooled Cross-Character Shopping List Row
---------------------------------------------------------------------------

local function acquireCartRow(idx, parent)
	local row = cartPool[idx]
	if not row then
		local T = ns.Theme
		row = CreateFrame("Button", nil, parent)
		row:SetSize(386, 54)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		T.StylePanel(row, T.Colors.bgSubCard, T.Colors.border, { accentBar = true, accentColor = T.Colors.amber })

		local icBtn = CreateFrame("Button", nil, row)
		icBtn:SetSize(30, 30)
		icBtn:SetPoint("LEFT", row, "LEFT", 10, 0)
		icBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		T.StylePanel(icBtn, T.Colors.bgInset, T.Colors.border)
		local icTex = icBtn:CreateTexture(nil, "ARTWORK")
		icTex:SetPoint("TOPLEFT", icBtn, "TOPLEFT", 2, -2)
		icTex:SetPoint("BOTTOMRIGHT", icBtn, "BOTTOMRIGHT", -2, 2)
		icTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		icBtn._tex = icTex
		icBtn:SetScript("OnEnter", function(self)
			if GameTooltip and self._itemID then
				GameTooltip:SetOwner(self, "ANCHOR_LEFT")
				if GameTooltip.SetItemByID then pcall(GameTooltip.SetItemByID, GameTooltip, self._itemID) end
				GameTooltip:Show()
			end
		end)
		icBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
		icBtn:SetScript("OnClick", function(self, btn)
			if btn == "RightButton" then
				handleItemRightClick(self._itemID, self._itemName, self._qty or 1)
			end
		end)
		row._icBtn = icBtn

		local title = T.CreateFontString(row, 12, T.Colors.text, "LEFT")
		title:SetPoint("TOPLEFT", icBtn, "TOPRIGHT", 8, 2)
		title:SetWidth(236)
		title:SetWordWrap(false)
		row._title = title

		local sub = T.CreateFontString(row, 10, T.Colors.textSub, "LEFT")
		sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
		sub:SetWidth(236)
		sub:SetWordWrap(false)
		row._sub = sub

		local delBtn = T.CreateIconButton(row, 20, "close", T.Colors.textDim, "从清单移除")
		delBtn:SetPoint("RIGHT", row, "RIGHT", -8, 0)
		row._delBtn = delBtn

		local actBtn = T.CreateGhostButton(row, 64, 22, "标记已购", T.Colors.jade, true)
		actBtn:SetPoint("RIGHT", delBtn, "LEFT", -6, 0)
		row._actBtn = actBtn

		row:SetScript("OnEnter", function(self) self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgHover)) end)
		row:SetScript("OnLeave", function(self) self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgSubCard)) end)

		cartPool[idx] = row
	end
	row:SetParent(parent)
	return row
end

local function ensureCartBar(parent)
	if cartBar then
		cartBar:SetParent(parent)
		return cartBar
	end
	local T = ns.Theme
	cartBar = CreateFrame("Frame", nil, parent)
	cartBar:SetSize(386, 40)
	T.StylePanel(cartBar, T.Colors.bgCard, T.Colors.borderAccent)

	local goBtn = T.CreatePrimaryButton(cartBar, 246, 26, "带我去拍卖行采购")
	goBtn:SetPoint("LEFT", cartBar, "LEFT", 8, 0)
	cartBar._goBtn = goBtn

	local clearBtn = T.CreateGhostButton(cartBar, 116, 26, "清空已购", T.Colors.jade, true)
	clearBtn:SetPoint("LEFT", goBtn, "RIGHT", 8, 0)
	cartBar._clearBtn = clearBtn

	return cartBar
end

local function ensureFoodBuffBar(parent)
	if foodBuffBar then
		foodBuffBar:SetParent(parent)
		return foodBuffBar
	end
	local T = ns.Theme
	foodBuffBar = CreateFrame("Frame", "GearForgeFoodBuffBar", parent)
	foodBuffBar:SetHeight(122)
	T.StylePanel(foodBuffBar, T.Colors.bgCard, T.Colors.borderAccent, { topSheen = true, accentBar = true, accentColor = T.Colors.jade })

	local title = T.CreateFontString(foodBuffBar, 11, T.Colors.amberBright, "LEFT")
	title:SetPoint("TOPLEFT", foodBuffBar, "TOPLEFT", 10, -7)
	title:SetWidth(278)
	title:SetWordWrap(false)
	foodBuffBar._title = title

	local addAllBtn = T.CreateGhostButton(foodBuffBar, 102, 20, "一键补缺入清单", T.Colors.jade, true)
	addAllBtn:SetPoint("TOPRIGHT", foodBuffBar, "TOPRIGHT", -8, -5)
	foodBuffBar._addAllBtn = addAllBtn

	foodBuffBar._slotBtns = {}
	for i = 1, 16 do
		local sb = CreateFrame("Button", "GearForgeBuffSimSlot" .. tostring(i), foodBuffBar)
		sb:SetSize(26, 40)
		sb:RegisterForClicks("LeftButtonUp", "RightButtonUp")

		local icBox = CreateFrame("Frame", nil, sb)
		icBox:SetSize(24, 24)
		icBox:SetPoint("TOP", sb, "TOP", 0, 0)
		T.StylePanel(icBox, T.Colors.bgInset, T.Colors.border)
		sb._icBox = icBox

		local sel = icBox:CreateTexture(nil, "OVERLAY", nil, 4)
		sel:SetAllPoints(icBox)
		sel:SetTexture(T.WHITE)
		sel:SetVertexColor(T.Unpack(T.Colors.amberBright, 0.28))
		sel:Hide()
		sb._sel = sel

		local tex = icBox:CreateTexture(nil, "ARTWORK")
		tex:SetPoint("TOPLEFT", icBox, "TOPLEFT", 2, -2)
		tex:SetPoint("BOTTOMRIGHT", icBox, "BOTTOMRIGHT", -2, 2)
		tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		sb._tex = tex

		local dot = icBox:CreateTexture(nil, "OVERLAY", nil, 6)
		dot:SetSize(6, 6)
		dot:SetPoint("TOPRIGHT", icBox, "TOPRIGHT", -1, -1)
		dot:SetTexture(T.WHITE)
		dot:SetVertexColor(T.Unpack(T.Colors.green))
		dot:Hide()
		sb._dot = dot

		local lbl = T.CreateFontString(sb, 9, T.Colors.textSub, "CENTER")
		lbl:SetPoint("BOTTOM", sb, "BOTTOM", 0, 0)
		lbl:SetWidth(30)
		lbl:SetWordWrap(false)
		sb._lbl = lbl

		sb:SetScript("OnEnter", function(self)
			local sl = self._slotData
			if not (sl and GameTooltip) then return end
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			GameTooltip:SetText(sl.name or "增益槽", T.Unpack(T.Colors.amberBright))
			local isOff = disabledBuffSlots[sl.key] == true
			local stLine = sl.active
				and ("当前状态：已生效（" .. (sl.activeBuffName or "激活中") .. "）")
				or ((sl.bagCount or 0) > 0 and ("当前状态：背包已有 x" .. tostring(sl.bagCount) .. "（" .. (sl.bagItemName or sl.itemName or "") .. "）")
					or "当前状态：未激活")
			local stCol = sl.active and T.Colors.green or ((sl.bagCount or 0) > 0 and T.Colors.jade or T.Colors.orange)
			GameTooltip:AddLine(stLine .. (isOff and " [模拟已取消]" or " [已纳入模拟]"), stCol[1], stCol[2], stCol[3], true)
			local pTxt = (sl.effectivePrice and sl.effectivePrice > 0) and (" · " .. ns.Compat.FormatMoneyPlain(sl.effectivePrice)) or ""
			GameTooltip:AddLine(string.format("推荐：【%s】%s%s", sl.itemName or "", (sl.effect and sl.effect ~= "") and (" " .. sl.effect) or "", pTxt), 0.96, 0.94, 0.91, true)
			if sl.rule and sl.rule ~= "" then
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine("60级叠加规则：" .. sl.rule, 0.26, 0.83, 0.77, true)
			end
			if sl.alternatives and #sl.alternatives > 1 then
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine(string.format("同槽互斥备选（共 %d 种，同时仅生效 1 种）：", sl.altCount or #sl.alternatives), 0.72, 0.67, 0.63)
				for idx2, alt in ipairs(sl.alternatives) do
					if idx2 <= 4 then
						local ap = (alt.effectivePrice and alt.effectivePrice > 0) and (" [" .. ns.Compat.FormatMoneyPlain(alt.effectivePrice) .. "]") or ""
						GameTooltip:AddLine(string.format("  - %s：%s%s", alt.name or "", alt.shortEffect or alt.effect or "", ap), 0.82, 0.78, 0.74, true)
					end
				end
			end
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("左键：筛选下方列表查看本槽全部备选（按最优排序）", 0.95, 0.67, 0.38)
			GameTooltip:AddLine(sl.isFree and "右键：勾选/取消纳入模拟总加成" or "右键：勾选/取消模拟 · Shift+左键：加购物清单/搜AH", 0.56, 0.52, 0.48)
			GameTooltip:Show()
		end)
		sb:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
		sb:SetScript("OnClick", function(self, btn)
			local sl = self._slotData
			if not sl then return end
			if btn == "RightButton" then
				MainWindow.ToggleBuffSimSlot(sl.key)
			elseif IsShiftKeyDown and IsShiftKeyDown() then
				if sl.key == "camp_buff" then
					MainWindow.OpenTab("camp")
				elseif sl.bop then
					ns.Print(string.format("【%s】为拾取绑定团本增益：%s", sl.itemName or "", sl.rule or ""))
				elseif ns.PriceEngine and ns.PriceEngine.IsAHOpen() and sl.itemID then
					executeAction("ah", { itemID = sl.itemID, itemName = sl.itemName })
				elseif ns.ShoppingList and sl.itemID then
					ns.ShoppingList.Add({
						itemID = sl.itemID,
						name = sl.itemName,
						qty = sl.defaultBuyQty or 5,
						kind = "food",
						slotName = sl.short,
						note = sl.name,
					})
					MainWindow.Refresh()
				end
			else
				MainWindow.SelectBuffSimSlot(sl.key)
			end
		end)
		sb:Hide()
		foodBuffBar._slotBtns[i] = sb
	end

	local statsLine = T.CreateFontString(foodBuffBar, 10, T.Colors.green, "LEFT")
	statsLine:SetPoint("TOPLEFT", foodBuffBar, "TOPLEFT", 10, -76)
	statsLine:SetWidth(382)
	statsLine:SetWordWrap(false)
	foodBuffBar._statsLine = statsLine

	local metaLine = T.CreateFontString(foodBuffBar, 10, T.Colors.textSub, "LEFT")
	metaLine:SetPoint("TOPLEFT", foodBuffBar, "TOPLEFT", 10, -96)
	metaLine:SetWidth(382)
	metaLine:SetWordWrap(false)
	foodBuffBar._metaLine = metaLine

	foodBuffBar:Hide()
	return foodBuffBar
end

local function ensureFoodHeaderCard(parent)
	if foodHeaderCard then
		foodHeaderCard:SetParent(parent)
		return foodHeaderCard
	end
	local T = ns.Theme
	foodHeaderCard = CreateFrame("Frame", "GearForgeFoodHeaderCard", parent)
	foodHeaderCard:SetHeight(58)
	T.StylePanel(foodHeaderCard, T.Colors.bgCard, T.Colors.border, { accentBar = true, accentColor = T.Colors.green })

	local cFood = T.CreateGhostButton(foodHeaderCard, 124, 22, "食物排行", T.Colors.green, true)
	cFood:SetPoint("TOPLEFT", foodHeaderCard, "TOPLEFT", 10, -6)
	cFood:SetScript("OnClick", function()
		selectedBuffSlot = nil
		foodCategory = "food"
		foodSortMode = "value"
		MainWindow.Refresh()
	end)

	local cElix = T.CreateGhostButton(foodHeaderCard, 124, 22, "药剂/合剂", T.Colors.jade, true)
	cElix:SetPoint("LEFT", cFood, "RIGHT", 6, 0)
	cElix:SetScript("OnClick", function()
		selectedBuffSlot = nil
		foodCategory = "elixir"
		foodSortMode = "value"
		MainWindow.Refresh()
	end)

	local cWeap = T.CreateGhostButton(foodHeaderCard, 124, 22, "武器/卷轴", T.Colors.amberBright, true)
	cWeap:SetPoint("LEFT", cElix, "RIGHT", 6, 0)
	cWeap:SetScript("OnClick", function()
		selectedBuffSlot = nil
		foodCategory = "weapon"
		foodSortMode = "value"
		MainWindow.Refresh()
	end)

	local scanBtn = T.CreatePrimaryButton(foodHeaderCard, 384, 22, "一键扫描全部有益食物价格")
	scanBtn:SetPoint("TOPLEFT", foodHeaderCard, "TOPLEFT", 10, -32)
	foodHeaderCard._scanBtn = scanBtn
	foodHeaderCard._cats = { food = cFood, elixir = cElix, weapon = cWeap }
	foodHeaderCard:Hide()
	return foodHeaderCard
end

local function ensureAHSummaryCard(parent)
	if ahSummaryCard then
		ahSummaryCard:SetParent(parent)
		return ahSummaryCard
	end
	local T = ns.Theme
	ahSummaryCard = CreateFrame("Frame", "GearForgeAHSummaryCard", parent)
	ahSummaryCard:SetSize(386, 70)
	T.StylePanel(ahSummaryCard, T.Colors.bgCard, T.Colors.borderAccent, { topSheen = true, accentBar = true, accentColor = T.Colors.amberBright })

	local line1 = T.CreateFontString(ahSummaryCard, 13, T.Colors.amberBright, "LEFT")
	line1:SetPoint("TOPLEFT", ahSummaryCard, "TOPLEFT", 12, -8)
	line1:SetWidth(272)
	line1:SetWordWrap(false)
	ahSummaryCard._line1 = line1

	local statusTxt = T.CreateFontString(ahSummaryCard, 11, T.Colors.green, "RIGHT")
	statusTxt:SetPoint("TOPRIGHT", ahSummaryCard, "TOPRIGHT", -10, -10)
	statusTxt:SetWidth(94)
	statusTxt:SetWordWrap(false)
	ahSummaryCard._statusTxt = statusTxt

	local line2 = T.CreateFontString(ahSummaryCard, 10, T.Colors.textSub, "LEFT")
	line2:SetPoint("TOPLEFT", line1, "BOTTOMLEFT", 0, -5)
	line2:SetWidth(362)
	line2:SetWordWrap(false)
	ahSummaryCard._line2 = line2

	local line3 = T.CreateFontString(ahSummaryCard, 10, T.Colors.textDim, "LEFT")
	line3:SetPoint("TOPLEFT", line2, "BOTTOMLEFT", 0, -4)
	line3:SetWidth(362)
	line3:SetWordWrap(false)
	ahSummaryCard._line3 = line3

	ahSummaryCard:Hide()
	return ahSummaryCard
end

---------------------------------------------------------------------------
-- Hero Milestone Card (for Cross-Slot Overview Mode)
---------------------------------------------------------------------------

local function ensureHeroCard(parent)
	if heroCard then
		heroCard:SetParent(parent)
		return heroCard
	end
	local T = ns.Theme
	heroCard = CreateFrame("Frame", nil, parent)
	heroCard:SetSize(386, 156)
	T.StylePanel(heroCard, T.Colors.bgCard, T.Colors.borderAccent, { topSheen = true, accentBar = true, accentColor = T.Colors.green })

	local badge = T.CreateBadge(heroCard, "里程碑任务神装 · 强烈推荐", T.Colors.greenBg, T.Colors.green)
	badge:SetPoint("TOPLEFT", heroCard, "TOPLEFT", 12, -10)
	heroCard._badge = badge

	local slotLbl = T.CreateFontString(heroCard, 10, T.Colors.textSub, "RIGHT")
	slotLbl:SetPoint("TOPRIGHT", heroCard, "TOPRIGHT", -12, -12)
	slotLbl:SetWidth(96)
	heroCard._slotLbl = slotLbl

	local itemTitle = T.CreateFontString(heroCard, 13, T.Colors.jade, "LEFT")
	itemTitle:SetPoint("TOPLEFT", badge, "BOTTOMLEFT", 0, -7)
	itemTitle:SetWidth(360)
	itemTitle:SetWordWrap(false)
	heroCard._itemTitle = itemTitle

	local desc = T.CreateFontString(heroCard, 11, T.Colors.textSub, "LEFT")
	desc:SetPoint("TOPLEFT", itemTitle, "BOTTOMLEFT", 0, -4)
	desc:SetWidth(360)
	desc:SetWordWrap(true)
	heroCard._desc = desc

	local cmpBox = CreateFrame("Frame", nil, heroCard)
	cmpBox:SetSize(362, 24)
	cmpBox:SetPoint("BOTTOMLEFT", heroCard, "BOTTOMLEFT", 12, 42)
	T.StylePanel(cmpBox, T.Colors.bgInset, T.Colors.border)
	local cmpTxt = T.CreateFontString(cmpBox, 11, T.Colors.green, "LEFT")
	cmpTxt:SetPoint("LEFT", cmpBox, "LEFT", 8, 0)
	cmpTxt:SetPoint("RIGHT", cmpBox, "RIGHT", -8, 0)
	cmpTxt:SetWordWrap(false)
	heroCard._cmpTxt = cmpTxt

	local primaryBtn = T.CreatePrimaryButton(heroCard, 242, 26, "带我去接任务")
	primaryBtn:SetPoint("BOTTOMLEFT", heroCard, "BOTTOMLEFT", 12, 10)
	heroCard._primaryBtn = primaryBtn

	local secondaryBtn = T.CreateGhostButton(heroCard, 112, 26, "查看任务链", T.Colors.text, true)
	secondaryBtn:SetPoint("LEFT", primaryBtn, "RIGHT", 8, 0)
	heroCard._secondaryBtn = secondaryBtn

	return heroCard
end

local function toggleSpecMenu()
	if not win then return end
	local T = ns.Theme
	if specMenu and specMenu:IsShown() then specMenu:Hide(); return end
	if not specMenu then
		specMenu = CreateFrame("Frame", "GearForgeSpecMenu", win)
		specMenu:SetFrameStrata("DIALOG")
		T.StylePanel(specMenu, T.Colors.bgCard, T.Colors.borderAccent, { topSheen = true })
		specMenu._btns = {}
	end
	local rep = ns.UpgradeAggregator.GetReport()
	local classFile = rep and rep.snapshot and rep.snapshot.classFile or "WARRIOR"
	local curSpecKey = rep and rep.snapshot and rep.snapshot.spec and rep.snapshot.spec.key
	local specs = ns.Weights.GetClassSpecs(classFile)

	specMenu:SetSize(130, 10 + (#specs + 1) * 24)
	specMenu:ClearAllPoints()
	specMenu:SetPoint("TOPRIGHT", win._specBtn, "BOTTOMRIGHT", 0, -4)

	local entries = {}
	for _, sp in ipairs(specs) do entries[#entries + 1] = { key = sp.key, label = sp.name } end
	entries[#entries + 1] = { key = nil, label = "自动识别天赋" }

	for i, ent in ipairs(entries) do
		local b = specMenu._btns[i]
		if not b then
			b = T.CreateGhostButton(specMenu, 118, 22, ent.label, T.Colors.text, false)
			specMenu._btns[i] = b
		end
		b:SetPoint("TOPLEFT", specMenu, "TOPLEFT", 6, -5 - (i - 1) * 24)
		b:SetLabel(ent.label)
		b:SetActive(ent.key ~= nil and ent.key == curSpecKey)
		b:SetScript("OnClick", function()
			ns.GetDB().chars[ns.GetCharKey()].specOverride = ent.key
			specMenu:Hide()
			ns.UpgradeAggregator.RunAudit()
		end)
		b:Show()
	end
	for i = #entries + 1, #specMenu._btns do specMenu._btns[i]:Hide() end
	specMenu:Show()
end

---------------------------------------------------------------------------
-- Window Construction (Dual-Pane 748 x 552)
---------------------------------------------------------------------------

local function createWindow()
	if win or type(CreateFrame) ~= "function" then return end
	local T = ns.Theme
	local db = ns.GetDB()

	win = CreateFrame("Frame", "GearForgeMainWindow", UIParent)
	win:SetSize(748, 578)
	win:SetFrameStrata("HIGH")
	if win.SetToplevel then win:SetToplevel(true) end
	win:SetClampedToScreen(true)
	if type(UISpecialFrames) == "table" then
		table.insert(UISpecialFrames, "GearForgeMainWindow")
	end
	win:SetMovable(true)
	win:EnableMouse(true)
	win:RegisterForDrag("LeftButton")
	win:SetScript("OnDragStart", function(self)
		if not ns.GetDB().ui.locked then self:StartMoving() end
	end)
	win:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		savePosition()
	end)
	win:SetScript("OnHide", function()
		ns.GetDB().ui.shown = false
		if specMenu then specMenu:Hide() end
		if ns.HintBanner and ns.HintBanner.Refresh then ns.HintBanner.Refresh() end
	end)

	T.StylePanel(win, T.Colors.bg, T.Colors.borderAccent, { topSheen = true })

	local p = db.ui.point or { "CENTER", "UIParent", "CENTER", 0, 20 }
	win:SetPoint(p[1], _G[p[2]] or UIParent, p[3], p[4], p[5])
	win:SetScale(ns.GetUIScale and ns.GetUIScale() or db.ui.scale or 1.0)

	-- 1. Header Bar (Logo + 5 Tabs + Cart + Nav Toggle + Close)
	local header = CreateFrame("Frame", nil, win)
	header:SetHeight(36)
	header:SetPoint("TOPLEFT", win, "TOPLEFT", 1, -1)
	header:SetPoint("TOPRIGHT", win, "TOPRIGHT", -1, -1)
	T.StylePanel(header, T.Colors.bgHeader, T.Colors.divider)

	local logo = T.CreateGlyph(header, "forge", 12, T.Colors.amber)
	logo:SetPoint("LEFT", header, "LEFT", 10, 0)

	local title = T.CreateFontString(header, 12, T.Colors.amberBright, "LEFT")
	title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
	title:SetText("战备工坊 · GearForge")

	for i, def in ipairs(TABS) do
		local tb = T.CreateGhostButton(header, 68, 24, def.label, T.Colors.textSub, true)
		tb:SetPoint("LEFT", header, "LEFT", 184 + (i - 1) * 72, 0)
		tb:SetScript("OnClick", function() MainWindow.OpenTab(def.key) end)
		tabButtons[def.key] = tb
	end

	local closeBtn = T.CreateIconButton(header, 22, "close", T.Colors.textSub, "关闭主窗口（/gf 重新打开）")
	closeBtn:SetPoint("RIGHT", header, "RIGHT", -8, 0)
	closeBtn:SetScript("OnClick", function() MainWindow.Hide() end)

	local navBtn = T.CreateGhostButton(header, 68, 22, "开启导航", T.Colors.amberBright, true)
	navBtn:SetPoint("RIGHT", closeBtn, "LEFT", -5, 0)
	navBtn:SetScript("OnClick", function()
		if ns.Navigator.IsNavActive() then ns.Navigator.StopNav() else ns.Navigator.StartRecommendedNav() end
	end)
	win._navBtn = navBtn

	local cartBtn = T.CreateGhostButton(header, 72, 22, "购物清单", T.Colors.jade, true)
	cartBtn:SetPoint("RIGHT", navBtn, "LEFT", -5, 0)
	cartBtn:SetScript("OnClick", function() MainWindow.OpenTab("cart") end)
	win._cartBtn = cartBtn
	tabButtons["cart"] = cartBtn

	-- 2. Left Column: Character Status Bar + 17-Slot PaperdollPanel (width 316)
	local statusCard = CreateFrame("Frame", nil, win)
	statusCard:SetSize(316, 48)
	statusCard:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 10, -8)
	T.StylePanel(statusCard, T.Colors.bgCard, T.Colors.border)

	local charTitle = T.CreateFontString(statusCard, 12, T.Colors.text, "LEFT")
	charTitle:SetPoint("TOPLEFT", statusCard, "TOPLEFT", 10, -6)
	charTitle:SetWidth(206)
	charTitle:SetWordWrap(false)
	win._charTitle = charTitle

	local specBtn = T.CreateGhostButton(statusCard, 82, 20, "武器战", T.Colors.amberBright, true)
	specBtn:SetPoint("TOPRIGHT", statusCard, "TOPRIGHT", -8, -5)
	local specChev = T.CreateGlyph(specBtn, "chevron_down", 7, T.Colors.amberBright)
	specChev:SetPoint("RIGHT", specBtn, "RIGHT", -5, 0)
	specBtn:SetScript("OnClick", toggleSpecMenu)
	win._specBtn = specBtn

	local charSub = T.CreateFontString(statusCard, 10, T.Colors.textSub, "LEFT")
	charSub:SetPoint("TOPLEFT", charTitle, "BOTTOMLEFT", 0, -4)
	charSub:SetWidth(214)
	charSub:SetWordWrap(false)
	win._charSub = charSub

	local budgetBtn = T.CreateGhostButton(statusCard, 82, 18, "预算40%", T.Colors.jade, true)
	budgetBtn:SetPoint("BOTTOMRIGHT", statusCard, "BOTTOMRIGHT", -8, 4)
	budgetBtn:SetScript("OnClick", function()
		local curDb = ns.GetDB()
		local cur = ns.BUDGET_MODES[curDb.budget or "balanced"] or ns.BUDGET_MODES.balanced
		curDb.budget = cur.next
		ns.Print("拍卖行预算守卫已切换为：" .. ns.BUDGET_MODES[curDb.budget].label)
		ns.UpgradeAggregator.RunAudit()
	end)
	win._budgetBtn = budgetBtn

	local pd = ns.PaperdollPanel.Create(win, function(slotID)
		MainWindow.SelectSlot(slotID)
	end)
	if pd then
		pd:SetPoint("TOPLEFT", statusCard, "BOTTOMLEFT", 0, -6)
	end
	win._paperdoll = pd

	-- 3. Right Column: Global Gear Search Bar + Slot Inspector / Tab Detail Workspace (width 402)
	local rightPane = CreateFrame("Frame", nil, win)
	rightPane:SetPoint("TOPLEFT", statusCard, "TOPRIGHT", 10, 0)
	rightPane:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -10, 32)
	win._rightPane = rightPane

	-- Global All-Item Search Bar (always accessible at top of rightPane; searches all 7,600+ gear items!)
	local searchBar = CreateFrame("Frame", "GearForgeSearchBar", rightPane)
	searchBar:SetHeight(26)
	searchBar:SetPoint("TOPLEFT", rightPane, "TOPLEFT", 0, 0)
	searchBar:SetPoint("TOPRIGHT", rightPane, "TOPRIGHT", 0, 0)
	win._searchBar = searchBar

	local searchWrap = CreateFrame("Frame", nil, searchBar)
	searchWrap:SetPoint("TOPLEFT", searchBar, "TOPLEFT", 0, 0)
	searchWrap:SetPoint("BOTTOMRIGHT", searchBar, "BOTTOMRIGHT", -84, 0)
	T.StylePanel(searchWrap, T.Colors.bgInset, T.Colors.border)
	win._searchWrap = searchWrap

	local searchIcon = T.CreateGlyph(searchWrap, "search", 12, T.Colors.amber)
	searchIcon:SetPoint("LEFT", searchWrap, "LEFT", 8, 0)

	local searchHint = T.CreateFontString(searchWrap, 10, T.Colors.textDim, "LEFT")
	searchHint:SetPoint("LEFT", searchWrap, "LEFT", 24, 0)
	searchHint:SetPoint("RIGHT", searchWrap, "RIGHT", -40, 0)
	searchHint:SetWordWrap(false)
	searchHint:SetText("搜全库装备：名称 / 副本 / 任务 / 编号...")
	win._searchHint = searchHint

	local clearSearchBtn = T.CreateGhostButton(searchWrap, 36, 18, "清空", T.Colors.textSub, false)
	clearSearchBtn:SetPoint("RIGHT", searchWrap, "RIGHT", -3, 0)
	clearSearchBtn:Hide()
	win._clearSearchBtn = clearSearchBtn

	local searchBox = CreateFrame("EditBox", "GearForgeSearchBox", searchWrap)
	searchBox:SetPoint("TOPLEFT", searchWrap, "TOPLEFT", 24, -2)
	searchBox:SetPoint("BOTTOMRIGHT", searchWrap, "BOTTOMRIGHT", -42, 2)
	if searchBox.SetAutoFocus then searchBox:SetAutoFocus(false) end
	if searchBox.SetMaxLetters then searchBox:SetMaxLetters(48) end
	if searchBox.SetFont and STANDARD_TEXT_FONT then searchBox:SetFont(STANDARD_TEXT_FONT, 13, "") end
	if searchBox.SetTextColor then searchBox:SetTextColor(T.Unpack(T.Colors.text)) end
	if searchBox.SetJustifyH then searchBox:SetJustifyH("LEFT") end
	searchBox:SetScript("OnEditFocusGained", function()
		T.SetBorderColor(searchWrap, T.Colors.amberBright)
	end)
	searchBox:SetScript("OnEditFocusLost", function()
		T.SetBorderColor(searchWrap, searchQuery ~= "" and T.Colors.borderAccent or T.Colors.border)
	end)
	searchBox:SetScript("OnEscapePressed", function(self)
		if self.ClearFocus then self:ClearFocus() end
	end)
	searchBox:SetScript("OnEnterPressed", function(self)
		if self.ClearFocus then self:ClearFocus() end
		MainWindow.Refresh()
	end)
	searchBox:SetScript("OnTextChanged", function(self, userInput)
		local txt = ((self.GetText and self:GetText()) or ""):gsub("^%s+", ""):gsub("%s+$", "")
		local changed = (txt ~= searchQuery)
		searchQuery = txt
		if txt == "" then
			searchHint:Show()
			clearSearchBtn:Hide()
			T.SetBorderColor(searchWrap, (self.HasFocus and self:HasFocus()) and T.Colors.amberBright or T.Colors.border)
		else
			searchHint:Hide()
			clearSearchBtn:Show()
			T.SetBorderColor(searchWrap, T.Colors.amberBright)
			ns.GetDB().ui.activeTab = "gear"
			viewOverview = false
		end
		if not changed then return end
		expandedItemID = nil
		if userInput then
			searchDebounceVer = searchDebounceVer + 1
			local ver = searchDebounceVer
			ns.After(0.10, function()
				if ver == searchDebounceVer then
					MainWindow.Refresh()
				end
			end)
		else
			MainWindow.Refresh()
		end
	end)
	clearSearchBtn:SetScript("OnClick", function()
		MainWindow.ClearSearch()
	end)
	win._searchBox = searchBox

	local scopeBtn = T.CreateGhostButton(searchBar, 78, 26, "全职业", T.Colors.jade, true)
	scopeBtn:SetPoint("RIGHT", searchBar, "RIGHT", 0, 0)
	scopeBtn:SetScript("OnClick", function()
		searchOnlyUsable = not searchOnlyUsable
		MainWindow.Refresh()
	end)
	win._searchScopeBtn = scopeBtn

	-- Right Pane Top Header
	local rHead = CreateFrame("Frame", nil, rightPane)
	rHead:SetHeight(24)
	rHead:SetPoint("TOPLEFT", searchBar, "BOTTOMLEFT", 0, -6)
	rHead:SetPoint("TOPRIGHT", searchBar, "BOTTOMRIGHT", 0, -6)
	win._rHead = rHead

	local rTitle = T.CreateFontString(rHead, 12, T.Colors.amberBright, "LEFT")
	rTitle:SetPoint("LEFT", rHead, "LEFT", 2, 0)
	rTitle:SetWidth(286)
	rTitle:SetWordWrap(false)
	win._rTitle = rTitle

	local modeBtn = T.CreateGhostButton(rHead, 92, 22, "全身总览", T.Colors.jade, true)
	modeBtn:SetPoint("RIGHT", rHead, "RIGHT", 0, 0)
	modeBtn:SetScript("OnClick", function()
		viewOverview = not viewOverview
		MainWindow.Refresh()
	end)
	win._modeBtn = modeBtn

	-- Current Equipped Baseline Card (shown in Per-Slot Gear Browser mode)
	local baseCard = CreateFrame("Frame", nil, rightPane)
	baseCard:SetHeight(56)
	baseCard:SetPoint("TOPLEFT", rHead, "BOTTOMLEFT", 0, -6)
	baseCard:SetPoint("TOPRIGHT", rHead, "BOTTOMRIGHT", 0, -6)
	T.StylePanel(baseCard, T.Colors.bgCard, T.Colors.border, { accentBar = true, accentColor = T.Colors.jade })

	local bIcon = CreateFrame("Button", nil, baseCard)
	bIcon:SetSize(36, 36)
	bIcon:SetPoint("LEFT", baseCard, "LEFT", 10, 0)
	T.StylePanel(bIcon, T.Colors.bgInset, T.Colors.border)
	local bTex = bIcon:CreateTexture(nil, "ARTWORK")
	bTex:SetPoint("TOPLEFT", bIcon, "TOPLEFT", 2, -2)
	bTex:SetPoint("BOTTOMRIGHT", bIcon, "BOTTOMRIGHT", -2, 2)
	bTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	bIcon._tex = bTex
	bIcon:SetScript("OnEnter", function(self)
		if GameTooltip and self._slotID and GameTooltip.SetInventoryItem then
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			pcall(GameTooltip.SetInventoryItem, GameTooltip, "player", self._slotID)
			GameTooltip:Show()
		end
	end)
	bIcon:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
	baseCard._icon = bIcon

	local bLine1 = T.CreateFontString(baseCard, 12, T.Colors.text, "LEFT")
	bLine1:SetPoint("TOPLEFT", bIcon, "TOPRIGHT", 8, -1)
	bLine1:SetWidth(272)
	bLine1:SetWordWrap(false)
	baseCard._line1 = bLine1

	local bLine2 = T.CreateFontString(baseCard, 10, T.Colors.textSub, "LEFT")
	bLine2:SetPoint("TOPLEFT", bLine1, "BOTTOMLEFT", 0, -5)
	bLine2:SetWidth(262)
	bLine2:SetWordWrap(false)
	baseCard._line2 = bLine2

	local bEnchBtn = T.CreateGhostButton(baseCard, 66, 20, "补附魔", T.Colors.jade, true)
	bEnchBtn:SetPoint("RIGHT", baseCard, "RIGHT", -8, -8)
	bEnchBtn:Hide()
	baseCard._enchBtn = bEnchBtn
	win._baseCard = baseCard

	-- Source Filter Bar (全部 / 任务 / AH装绑 / 5人本 / 团本 + 自适应右开关)
	local filterBar = CreateFrame("Frame", nil, rightPane)
	filterBar:SetHeight(24)
	filterBar:SetPoint("TOPLEFT", baseCard, "BOTTOMLEFT", 0, -6)
	filterBar:SetPoint("TOPRIGHT", baseCard, "BOTTOMRIGHT", 0, -6)

	local fx = 0
	for _, fd in ipairs(SOURCE_FILTERS) do
		local fw = fd.w or 48
		local fb = T.CreateGhostButton(filterBar, fw, 22, fd.label, T.Colors.textSub, true)
		fb:SetPoint("LEFT", filterBar, "LEFT", fx, 0)
		fb:SetScript("OnClick", function()
			sourceFilter = fd.key
			MainWindow.Refresh()
		end)
		filterButtons[fd.key] = fb
		fx = fx + fw + 4
	end

	local upBtn = T.CreateGhostButton(filterBar, 102, 22, "含+5级前瞻", T.Colors.textSub, true)
	upBtn:SetPoint("RIGHT", filterBar, "RIGHT", 0, 0)
	upBtn:SetScript("OnClick", function()
		includeUpcoming = not includeUpcoming
		MainWindow.Refresh()
	end)
	win._upBtn = upBtn
	win._filterBar = filterBar

	-- 4-Way Acquisition Route Switcher Bar (做任务 | 用钱买 | 下副本 | BiS清单) — shown in 获取路线 tab!
	local routeBar = CreateFrame("Frame", nil, rightPane)
	routeBar:SetHeight(26)
	routeBar:SetPoint("TOPLEFT", rHead, "BOTTOMLEFT", 0, -6)
	routeBar:SetPoint("TOPRIGHT", rHead, "BOTTOMRIGHT", 0, -6)

	local rQuestBtn = T.CreateGhostButton(routeBar, 96, 24, "做任务 (0)", T.Colors.green, true)
	rQuestBtn:SetPoint("LEFT", routeBar, "LEFT", 0, 0)
	rQuestBtn:SetScript("OnClick", function()
		routeMode = "quest"
		expandedRouteItemID = nil
		MainWindow.Refresh()
	end)
	routeBar._questBtn = rQuestBtn

	local rAHBtn = T.CreateGhostButton(routeBar, 96, 24, "用钱买 (0)", T.Colors.amberBright, true)
	rAHBtn:SetPoint("LEFT", rQuestBtn, "RIGHT", 6, 0)
	rAHBtn:SetScript("OnClick", function()
		routeMode = "ah"
		expandedRouteItemID = nil
		MainWindow.Refresh()
	end)
	routeBar._ahBtn = rAHBtn

	local rDungBtn = T.CreateGhostButton(routeBar, 96, 24, "下副本 (0)", T.Colors.jade, true)
	rDungBtn:SetPoint("LEFT", rAHBtn, "RIGHT", 6, 0)
	rDungBtn:SetScript("OnClick", function()
		routeMode = "dungeon"
		MainWindow.Refresh()
	end)
	routeBar._dungBtn = rDungBtn

	local rBisBtn = T.CreateGhostButton(routeBar, 96, 24, "BiS清单", T.Colors.amberBright, true)
	rBisBtn:SetPoint("LEFT", rDungBtn, "RIGHT", 6, 0)
	rBisBtn:SetScript("OnClick", function()
		routeMode = "bis"
		expandedBisSlotID = nil
		MainWindow.Refresh()
	end)
	routeBar._bisBtn = rBisBtn

	routeBar:Hide()
	win._routeBar = routeBar

	-- Right Scroll List (dynamically anchored below filterBar / routeBar / rHead depending on view!)
	local scroll, child = T.CreateSmoothScroll(rightPane)
	scroll:SetPoint("TOPLEFT", filterBar, "BOTTOMLEFT", 0, -6)
	scroll:SetPoint("BOTTOMRIGHT", rightPane, "BOTTOMRIGHT", 0, 0)
	win._scroll = scroll
	win._child = child

	-- 4. Footer Bar
	local divFoot = T.CreateDivider(win)
	divFoot:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", 10, 28)
	divFoot:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -10, 28)

	local footLeft = T.CreateFontString(win, 10, T.Colors.textDim, "LEFT")
	footLeft:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", 12, 8)
	footLeft:SetWidth(468)
	footLeft:SetWordWrap(false)
	win._footLeft = footLeft

	local footRight = T.CreateFontString(win, 10, T.Colors.textDim, "RIGHT")
	footRight:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -12, 8)
	footRight:SetText("/gf · 黑曜工坊")

	local scaleBtn = T.CreateGhostButton(win, 76, 18, "缩放 100%", T.Colors.amberBright, true)
	if _G and not _G.GearForgeScaleBtn then _G.GearForgeScaleBtn = scaleBtn end
	scaleBtn:SetPoint("RIGHT", footRight, "LEFT", -8, 0)
	scaleBtn:SetScript("OnClick", function()
		if ns.CycleUIScale then
			local s = ns.CycleUIScale()
			if s then
				ns.Print(string.format("全局界面缩放已切换为 %d%%（支持 /gf scale 85~140 精确调整）", math.floor(s * 100 + 0.5)))
			end
		end
	end)
	scaleBtn:HookScript("OnEnter", function(self)
		if GameTooltip then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText("全局界面与字体缩放", T.Unpack(T.Colors.amberBright))
			GameTooltip:AddLine("左键点击：在 100% / 115% / 130% / 90% 间循环切换", 0.92, 0.88, 0.84, true)
			GameTooltip:AddLine("也可在聊天框输入 /gf scale 120 精确设置（85%~140%）", 0.56, 0.52, 0.48, true)
			GameTooltip:Show()
		end
	end)
	scaleBtn:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
	win._scaleBtn = scaleBtn

	if not db.ui.shown then win:Hide() end
end

---------------------------------------------------------------------------
-- Right Pane Renderers
---------------------------------------------------------------------------

local function setRightHeaderChrome(mode)
	if ahSummaryCard then ahSummaryCard:Hide() end
	if bisHeaderCard then bisHeaderCard:Hide() end
	if foodBuffBar then foodBuffBar:Hide() end
	if foodHeaderCard then foodHeaderCard:Hide() end
	if mode ~= "bis" then hideUnusedBis(0) end

	local showSearch = (mode == true or mode == "slot" or mode == "search" or mode == "overview")
	if win._searchBar and win._rHead then
		win._rHead:ClearAllPoints()
		if showSearch then
			win._searchBar:Show()
			win._rHead:SetPoint("TOPLEFT", win._searchBar, "BOTTOMLEFT", 0, -6)
			win._rHead:SetPoint("TOPRIGHT", win._searchBar, "BOTTOMRIGHT", 0, -6)
		else
			win._searchBar:Hide()
			win._rHead:SetPoint("TOPLEFT", win._rightPane, "TOPLEFT", 0, 0)
			win._rHead:SetPoint("TOPRIGHT", win._rightPane, "TOPRIGHT", 0, 0)
		end
	end

	if mode == true or mode == "slot" then
		win._baseCard:Show()
		win._filterBar:ClearAllPoints()
		win._filterBar:SetPoint("TOPLEFT", win._baseCard, "BOTTOMLEFT", 0, -6)
		win._filterBar:SetPoint("TOPRIGHT", win._baseCard, "BOTTOMRIGHT", 0, -6)
		win._filterBar:Show()
		if win._routeBar then win._routeBar:Hide() end
		win._scroll:ClearAllPoints()
		win._scroll:SetPoint("TOPLEFT", win._filterBar, "BOTTOMLEFT", 0, -6)
		win._scroll:SetPoint("BOTTOMRIGHT", win._rightPane, "BOTTOMRIGHT", 0, 0)
	elseif mode == "search" then
		win._baseCard:Hide()
		win._filterBar:ClearAllPoints()
		win._filterBar:SetPoint("TOPLEFT", win._rHead, "BOTTOMLEFT", 0, -6)
		win._filterBar:SetPoint("TOPRIGHT", win._rHead, "BOTTOMRIGHT", 0, -6)
		win._filterBar:Show()
		if win._routeBar then win._routeBar:Hide() end
		win._scroll:ClearAllPoints()
		win._scroll:SetPoint("TOPLEFT", win._filterBar, "BOTTOMLEFT", 0, -6)
		win._scroll:SetPoint("BOTTOMRIGHT", win._rightPane, "BOTTOMRIGHT", 0, 0)
	elseif mode == "food" then
		win._baseCard:Hide()
		win._filterBar:Hide()
		if win._routeBar then win._routeBar:Hide() end
		local bbar = ensureFoodBuffBar(win._rightPane)
		bbar:ClearAllPoints()
		bbar:SetPoint("TOPLEFT", win._rHead, "BOTTOMLEFT", 0, -6)
		bbar:SetPoint("TOPRIGHT", win._rHead, "BOTTOMRIGHT", 0, -6)
		bbar:Show()
		local fcard = ensureFoodHeaderCard(win._rightPane)
		fcard:ClearAllPoints()
		fcard:SetPoint("TOPLEFT", bbar, "BOTTOMLEFT", 0, -6)
		fcard:SetPoint("TOPRIGHT", bbar, "BOTTOMRIGHT", 0, -6)
		fcard:Show()
		win._scroll:ClearAllPoints()
		win._scroll:SetPoint("TOPLEFT", fcard, "BOTTOMLEFT", 0, -6)
		win._scroll:SetPoint("BOTTOMRIGHT", win._rightPane, "BOTTOMRIGHT", 0, 0)
	elseif mode == "bis" then
		win._baseCard:Hide()
		win._filterBar:Hide()
		if win._routeBar then win._routeBar:Show() end
		local bh = ensureBisHeaderCard(win._rightPane)
		bh:ClearAllPoints()
		bh:SetPoint("TOPLEFT", win._routeBar, "BOTTOMLEFT", 0, -6)
		bh:SetPoint("TOPRIGHT", win._routeBar, "BOTTOMRIGHT", 0, -6)
		bh:Show()
		win._scroll:ClearAllPoints()
		win._scroll:SetPoint("TOPLEFT", bh, "BOTTOMLEFT", 0, -6)
		win._scroll:SetPoint("BOTTOMRIGHT", win._rightPane, "BOTTOMRIGHT", 0, 0)
	elseif mode == "routes" then
		win._baseCard:Hide()
		win._filterBar:Hide()
		if win._routeBar then win._routeBar:Show() end
		win._scroll:ClearAllPoints()
		win._scroll:SetPoint("TOPLEFT", win._routeBar, "BOTTOMLEFT", 0, -6)
		win._scroll:SetPoint("BOTTOMRIGHT", win._rightPane, "BOTTOMRIGHT", 0, 0)
	else
		win._baseCard:Hide()
		win._filterBar:Hide()
		if win._routeBar then win._routeBar:Hide() end
		win._scroll:ClearAllPoints()
		win._scroll:SetPoint("TOPLEFT", win._rHead, "BOTTOMLEFT", 0, -6)
		win._scroll:SetPoint("BOTTOMRIGHT", win._rightPane, "BOTTOMRIGHT", 0, 0)
	end
end

local function renderSlotBrowser(report, child)
	local T = ns.Theme
	if heroCard then heroCard:Hide() end
	if cartBar then cartBar:Hide() end
	hideUnusedRows(0)
	hideUnusedDungeons(0)
	hideUnusedCart(0)
	setRightHeaderChrome(true)

	selectedSlotID = selectedSlotID or report.bestSlotID or 16
	local playerLv = (report.snapshot and report.snapshot.level) or 1
	local cat = ns.SlotCatalog.GetSlotCandidates(selectedSlotID, report, {
		sourceFilter = sourceFilter,
		includeUpcoming = includeUpcoming,
		includeEndgame = includeEndgame,
	})

	win._rTitle:SetText(string.format("%s · 可替换备选（%d 件）", cat.slotName, #cat.candidates))
	if sourceFilter == "ah" and ns.PriceEngine and ns.PriceEngine.IsAHOpen() then
		win._modeBtn:SetLabel("扫本槽装绑")
		win._modeBtn:SetScript("OnClick", function()
			if ns.AHUpgradeScanner and ns.AHUpgradeScanner.ScanSlotBOEs then
				ns.AHUpgradeScanner.ScanSlotBOEs(selectedSlotID, includeUpcoming)
			end
		end)
	else
		win._modeBtn:SetLabel("全身总览")
		win._modeBtn:SetScript("OnClick", function()
			viewOverview = true
			MainWindow.Refresh()
		end)
	end
	win._modeBtn:Show()

	-- Update Filter Pill active states (at Lv.60, right toggle switches Raid/Rep/PvP Endgame visibility)
	for k, fb in pairs(filterButtons) do fb:SetActive(k == sourceFilter) end
	if playerLv >= 60 then
		win._upBtn:SetLabel("含团本/军衔")
		win._upBtn:SetActive(includeEndgame)
		win._upBtn:SetScript("OnClick", function()
			includeEndgame = not includeEndgame
			MainWindow.Refresh()
		end)
	else
		win._upBtn:SetLabel("含+5级前瞻")
		win._upBtn:SetActive(includeUpcoming)
		win._upBtn:SetScript("OnClick", function()
			includeUpcoming = not includeUpcoming
			MainWindow.Refresh()
		end)
	end

	-- Update Baseline Card (Currently Equipped + Slot Enchant Summary)
	local eq = cat.equipped
	win._baseCard._icon._slotID = selectedSlotID
	if eq then
		local tex = (GetInventoryItemTexture and GetInventoryItemTexture("player", selectedSlotID)) or eq.icon or ns.Compat.GetItemIcon(eq.itemID)
		win._baseCard._icon._tex:SetTexture(tex)
		win._baseCard._line1:SetText(string.format("当前：%s【%s】|r · 装等 %d · 评分 %.0f",
			T.QualityHex(eq.q), eq.name or "装备", eq.ilvl or 0, cat.equippedScore or 0))
	else
		win._baseCard._icon._tex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
		local mh = report.snapshot.slots[16]
		win._baseCard._line1:SetText(selectedSlotID == 17 and mh and mh.inv == 17
			and "当前：双手武器占用副手，需要先更换主手" or "当前：空槽")
	end

	local ench = cat.enchantInfo
	if ench and (ench.status == "missing" or ench.status == "upgrade") then
		win._baseCard._line2:SetText(string.format("附魔：%s -> 推荐 |cff42D4C4%s|r（%s）",
			ench.curEnchantName or "无附魔", ench.recShort or ench.recName or "", ench.recEffect or ""))
		win._baseCard._enchBtn:SetLabel(ench.canSelfEnchant and "自己附魔" or "补附魔")
		win._baseCard._enchBtn:SetScript("OnClick", function()
			if ench.canSelfEnchant then
				executeAction("open_prof", { profKey = "enchanting" })
			else
				MainWindow.OpenTab("enchant")
			end
		end)
		win._baseCard._enchBtn:Show()
	elseif ench and (ench.status == "unknown" or ench.status == "skip") then
		win._baseCard._line2:SetText(ench.note or ench.statusText or "")
		win._baseCard._enchBtn:Hide()
	elseif ench and ench.status == "ok" then
		win._baseCard._line2:SetText("附魔：|cff58C98F已附魔|r（" .. (ench.curEnchantName or "达标") .. "） · 点下方备选看获取路线")
		win._baseCard._enchBtn:Hide()
	else
		win._baseCard._line2:SetText("悬停图标看属性 · 点击卡片展路线 · 右键搜拍卖行/复制名")
		win._baseCard._enchBtn:Hide()
	end

	-- Render Candidate List with Inline Accordion Acquisition Route Drawer
	local y = 0
	local usedC = 0
	if #cat.candidates == 0 then
		hideUnusedCands(0)
		local row = acquireRow(1, child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
		T.AddLeftAccentBar(row, T.Colors.green)
		row._glyph:SetKind("check")
		row._glyph:SetColor(T.Colors.green)
		row._glyph:Show()
		row._title:ClearAllPoints()
		row._title:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -8)
		row._title:SetText("当前孔位在本筛选条件下已是顶配")
		row._sub:SetText(playerLv >= 60
			and "可切换顶部「全部 / 团本」或点亮右上「含团本/军衔」查看团本、声望与本阵营军衔装。"
			or "可切换顶部「全部 / 含+5级前瞻」查看其他来源或未来 5 级规划。")
		row._rightTop:SetText("已达标")
		row._rightTop:SetTextColor(T.Unpack(T.Colors.green))
		row._rightSub:SetText("")
		row._onClick = nil
		row:Show()
		return 68
	end

	for _, c in ipairs(cat.candidates) do
		usedC = usedC + 1
		local card = acquireCandCard(usedC, child)
		card:ClearAllPoints()
		card:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)

		local isExp = (expandedItemID == c.itemID)
		card._expanded = isExp

		local barCol = (c.kind == "quest" and (c.raid and T.Colors.epic or T.Colors.green))
			or (c.kind == "dungeon" and T.Colors.jade)
			or (c.kind == "raid" and T.Colors.epic)
			or (c.kind == "rep" and T.Colors.rare)
			or (c.kind == "craft" and T.Colors.jade)
			or (c.kind == "pvp" and T.Colors.orange)
			or (c.outOfStock and T.Colors.red)
			or T.Colors.amber
		T.AddLeftAccentBar(card, barCol)
		card._gfBg:SetVertexColor(T.Unpack(isExp and T.Colors.bgCard or T.Colors.bgSubCard))

		-- Item icon & tooltip binding
		card._icBtn._itemID = c.itemID
		card._icBtn._itemName = c.itemName
		card._icBtn._tex:SetTexture(ns.Compat.GetItemIcon(c.itemID))

		local bisPrefix = c.bisTag and ("|cffF2AA61[" .. c.bisTag.label .. "]|r ") or ""
		local upTag = c.upcoming and (" |cffF2B653[需" .. tostring(c.reqLv) .. "级]|r") or ""
		card._title:SetText(string.format("%s%s【%s】|r 装等%d%s",
			bisPrefix, T.QualityHex(c.quality), c.itemName or "装备", c.ilvl or 0, upTag))
		local gain = c.gainPct or 0
		if c.requiresMainHand then
			card._gainTxt:SetText("需更换主手")
			card._gainTxt:SetTextColor(T.Unpack(T.Colors.orange))
		elseif gain > 0 then
			card._gainTxt:SetText(string.format("+%d%%", gain))
			card._gainTxt:SetTextColor(T.Unpack(c.upcoming and T.Colors.orange or T.Colors.green))
		elseif gain == 0 then
			card._gainTxt:SetText("同档 0%")
			card._gainTxt:SetTextColor(T.Unpack(T.Colors.textSub))
		else
			card._gainTxt:SetText(string.format("%d%% 略低", gain))
			card._gainTxt:SetTextColor(T.Unpack(T.Colors.textDim))
		end

		local srcDetail
		if c.kind == "quest" then
			srcDetail = string.format("%s · %s", c.milestone and "里程碑神装" or c.sourceTag, c.zoneName or "")
		elseif c.kind == "dungeon" then
			srcDetail = string.format("5人本 · %s (%s)", c.dungeonName or "", c.bossName or "")
		elseif c.kind == "raid" then
			srcDetail = string.format("%s · %s (%s)", c.sourceTag or "团本", c.raidName or "", c.bossName or "")
		elseif c.kind == "rep" or c.kind == "pvp" or c.kind == "craft" then
			srcDetail = string.format("%s · %s", c.sourceTag or "", c.specialLabel or "")
		else
			local pStr = ns.AHUpgradeScanner.FormatQuote(c.price, c.priceSource, c.outOfStock, c.estimatePrice)
			srcDetail = string.format("AH装绑 · %s%s", pStr, (c.grade and c.grade ~= "?") and (" · " .. c.grade) or "")
		end
		if c.statsBrief and c.statsBrief ~= "" then
			srcDetail = srcDetail .. " | " .. c.statsBrief
		end
		card._sub:SetText(srcDetail)

		card._tryBtn:SetScript("OnClick", function()
			if ns.PaperdollPanel then ns.PaperdollPanel.TryOn(c.itemID, c.itemName) end
		end)

		local function toggleExpand()
			if expandedItemID == c.itemID then
				expandedItemID = nil
			else
				expandedItemID = c.itemID
				if ns.PaperdollPanel then ns.PaperdollPanel.TryOn(c.itemID, c.itemName) end
			end
			MainWindow.Refresh()
		end
		card._routeBtn:SetLabel(isExp and "收起" or "路线")
		card._routeBtn:SetActive(isExp)
		card._routeBtn:SetScript("OnClick", toggleExpand)
		card._onLeftClick = toggleExpand

		if isExp then
			card:SetHeight(148)
			local dr = card._drawer
			dr._line1:SetText(c.routeSummary or "")
			if c.kind == "quest" and c.nav and c.nav.totalSteps and c.nav.totalSteps > 1 then
				dr._line2:SetText(string.format("前置链进度：剩 %d/%d 步 · 当前【%s】",
					c.nav.remainingSteps or 1, c.nav.totalSteps, c.nav.stepQuestName or c.questName or ""))
			else
				dr._line2:SetText(c.routeNote or "")
			end
			dr._ctaBtn:SetLabel(c.actionLabel or "开启获取导航")
			dr._ctaBtn:SetScript("OnClick", function()
				if c.kind == "ah" then
					executeAction("ah", c)
				elseif c.navTarget then
					executeAction("nav", c)
				else
					ns.Print(string.format("【%s】%s · %s", c.itemName or "", c.routeSummary or "", c.routeNote or ""))
				end
			end)
			if c.kind == "quest" then
				dr._extraBtn:SetLabel("查看任务链")
				dr._extraBtn:SetScript("OnClick", function() printQuestChain(c) end)
			elseif c.kind == "ah" then
				local queued = ns.ShoppingList and ns.ShoppingList.IsQueued(c.itemID, ns.Compat.GetPlayerName())
				dr._extraBtn:SetLabel(queued and "查看清单" or "加入购物清单")
				dr._extraBtn:SetScript("OnClick", function()
					if ns.ShoppingList and ns.ShoppingList.IsQueued(c.itemID, ns.Compat.GetPlayerName()) then
						MainWindow.OpenTab("cart")
					elseif ns.ShoppingList then
						ns.ShoppingList.Add({
							itemID = c.itemID,
							name = c.itemName,
							qty = 1,
							kind = "ah",
							slotName = cat.slotName,
							note = string.format("装绑 +%d%%", c.gainPct or 0),
						})
						MainWindow.Refresh()
					end
				end)
			else
				dr._extraBtn:SetLabel("重置试穿")
				dr._extraBtn:SetScript("OnClick", function()
					if ns.PaperdollPanel then ns.PaperdollPanel.ResetModel() end
				end)
			end
			dr:Show()
			y = y + 154
		else
			card:SetHeight(60)
			card._drawer:Hide()
			y = y + 65
		end
		card:Show()
	end

	hideUnusedCands(usedC)
	return y + 8
end

local function renderSearchBrowser(report, child)
	local T = ns.Theme
	if heroCard then heroCard:Hide() end
	if cartBar then cartBar:Hide() end
	hideUnusedRows(0)
	hideUnusedDungeons(0)
	hideUnusedCart(0)
	setRightHeaderChrome("search")

	local searchKey = table.concat({searchQuery, sourceFilter, tostring(searchOnlyUsable), tostring(searchOnlyUpgrades)}, "|")
	if lastSearchKey ~= searchKey then
		lastSearchKey, searchOffset = searchKey, 0
	end
	local res = ns.SlotCatalog.SearchAllItems(searchQuery, report, {
		offset = searchOffset, limit = 80,
		sourceFilter = sourceFilter,
		onlyUsable = searchOnlyUsable,
		onlyUpgrades = searchOnlyUpgrades,
	})

	if searchOffset > 0 and searchOffset >= res.totalMatched then
		searchOffset = 0
		return renderSearchBrowser(report, child)
	end
	if res.totalMatched > #(res.candidates) then
		win._rTitle:SetText(string.format("全库搜「%s」%d-%d / %d 件", res.query, searchOffset + 1, searchOffset + #res.candidates, res.totalMatched))
	else
		win._rTitle:SetText(string.format("全库搜「%s」（匹配 %d 件 / 全库 %d）", res.query, res.totalMatched, res.totalDB or 0))
	end
	win._modeBtn:SetLabel("返回孔位")
	win._modeBtn:SetScript("OnClick", function()
		MainWindow.ClearSearch()
	end)
	win._modeBtn:Show()

	for k, fb in pairs(filterButtons) do fb:SetActive(k == sourceFilter) end
	win._upBtn:SetLabel("仅看有提升")
	win._upBtn:SetActive(searchOnlyUpgrades)
	win._upBtn:SetScript("OnClick", function()
		searchOnlyUpgrades = not searchOnlyUpgrades
		MainWindow.Refresh()
	end)

	if #(res.candidates) == 0 then
		hideUnusedCands(0)
		local row = acquireRow(1, child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
		T.AddLeftAccentBar(row, T.Colors.amber)
		row._glyph:SetKind("dot")
		row._glyph:SetColor(T.Colors.amber)
		row._glyph:Show()
		row._title:ClearAllPoints()
		row._title:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -8)
		row._title:SetText("未找到匹配「" .. (res.query or "") .. "」的装备")
		row._sub:SetText("可尝试短词（如「坏帽子」「血藤」「黑石」「260212」），或点亮「全部 / 全职业」放宽筛选。")
		row._rightTop:SetText("0 匹配")
		row._rightTop:SetTextColor(T.Unpack(T.Colors.textDim))
		row._rightSub:SetText("")
		row._onClick = nil
		row:Show()
		return 68
	end

	local y = 0
	local usedC = 0
	for _, c in ipairs(res.candidates) do
		usedC = usedC + 1
		local card = acquireCandCard(usedC, child)
		card:ClearAllPoints()
		card:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)

		local isExp = (expandedItemID == c.itemID)
		card._expanded = isExp

		local barCol = (c.kind == "quest" and (c.raid and T.Colors.epic or T.Colors.green))
			or (c.kind == "dungeon" and T.Colors.jade)
			or (c.kind == "raid" and T.Colors.epic)
			or (c.kind == "rep" and T.Colors.rare)
			or (c.kind == "craft" and T.Colors.jade)
			or (c.kind == "pvp" and T.Colors.orange)
			or (c.kind == "ah" and (c.outOfStock and T.Colors.red or T.Colors.amber))
			or T.Colors.border
		T.AddLeftAccentBar(card, barCol)
		card._gfBg:SetVertexColor(T.Unpack(isExp and T.Colors.bgCard or T.Colors.bgSubCard))

		card._icBtn._itemID = c.itemID
		card._icBtn._itemName = c.itemName
		card._icBtn._tex:SetTexture(ns.Compat.GetItemIcon(c.itemID))

		local bisPrefix = c.bisTag and ("|cffF2AA61[" .. c.bisTag.label .. "]|r ") or ""
		local upTag = (c.canEquip and c.upcoming) and (" |cffF2B653[需" .. tostring(c.reqLv) .. "级]|r") or ""
		card._title:SetText(string.format("[%s] %s%s【%s】|r 装等%d%s",
			c.slotName or "装", bisPrefix, T.QualityHex(c.quality), c.itemName or "装备", c.ilvl or 0, upTag))

		if c.alreadyEquipped then
			card._gainTxt:SetText("已装备")
			card._gainTxt:SetTextColor(T.Unpack(T.Colors.jade))
		elseif c.otherFaction then
			card._gainTxt:SetText("敌对阵营")
			card._gainTxt:SetTextColor(T.Unpack(T.Colors.red))
		elseif c.requiresMainHand then
			card._gainTxt:SetText("需更换主手")
			card._gainTxt:SetTextColor(T.Unpack(T.Colors.orange))
		elseif not c.canEquip then
			card._gainTxt:SetText("不可穿")
			card._gainTxt:SetTextColor(T.Unpack(T.Colors.textDim))
		else
			local gain = c.gainPct or 0
			if gain > 0 then
				card._gainTxt:SetText(string.format("+%d%%", gain))
				card._gainTxt:SetTextColor(T.Unpack(c.upcoming and T.Colors.orange or T.Colors.green))
			elseif gain == 0 then
				card._gainTxt:SetText("同档 0%")
				card._gainTxt:SetTextColor(T.Unpack(T.Colors.textSub))
			else
				card._gainTxt:SetText(string.format("%d%% 略低", gain))
				card._gainTxt:SetTextColor(T.Unpack(T.Colors.textDim))
			end
		end

		local srcDetail
		if c.kind == "quest" then
			srcDetail = string.format("%s · %s", c.milestone and "里程碑神装" or c.sourceTag, c.zoneName or "")
		elseif c.kind == "dungeon" then
			srcDetail = string.format("5人本 · %s (%s)", c.dungeonName or "", c.bossName or "")
		elseif c.kind == "raid" then
			srcDetail = string.format("%s · %s (%s)", c.sourceTag or "团本", c.raidName or "", c.bossName or "")
		elseif c.kind == "rep" or c.kind == "pvp" or c.kind == "craft" then
			srcDetail = string.format("%s · %s", c.sourceTag or "", c.specialLabel or "")
		elseif c.kind == "ah" then
			local pStr = ns.AHUpgradeScanner.FormatQuote(c.price, c.priceSource, c.outOfStock, c.estimatePrice)
			srcDetail = string.format("AH装绑 · %s%s", pStr, (c.grade and c.grade ~= "?") and (" · " .. c.grade) or "")
		else
			srcDetail = string.format("%s · %s", c.sourceTag or "其他来源", (c.subLabel and c.subLabel ~= "") and c.subLabel or (c.slotName or "装备"))
		end
		if c.statsBrief and c.statsBrief ~= "" then
			srcDetail = srcDetail .. " | " .. c.statsBrief
		end
		card._sub:SetText(srcDetail)

		card._tryBtn:SetScript("OnClick", function()
			if ns.PaperdollPanel then ns.PaperdollPanel.TryOn(c.itemID, c.itemName) end
		end)

		local function toggleExpand()
			if expandedItemID == c.itemID then
				expandedItemID = nil
			else
				expandedItemID = c.itemID
				if ns.PaperdollPanel then ns.PaperdollPanel.TryOn(c.itemID, c.itemName) end
			end
			MainWindow.Refresh()
		end
		card._routeBtn:SetLabel(isExp and "收起" or "路线")
		card._routeBtn:SetActive(isExp)
		card._routeBtn:SetScript("OnClick", toggleExpand)
		card._onLeftClick = toggleExpand

		if isExp then
			card:SetHeight(148)
			local dr = card._drawer
			dr._line1:SetText(c.routeSummary or "")
			if c.kind == "quest" and c.nav and c.nav.totalSteps and c.nav.totalSteps > 1 then
				dr._line2:SetText(string.format("前置链进度：剩 %d/%d 步 · 当前【%s】",
					c.nav.remainingSteps or 1, c.nav.totalSteps, c.nav.stepQuestName or c.questName or ""))
			else
				dr._line2:SetText(c.routeNote or "")
			end
			dr._ctaBtn:SetLabel(c.actionLabel or "查看获取详情")
			dr._ctaBtn:SetScript("OnClick", function()
				if c.kind == "ah" then
					executeAction("ah", c)
				elseif c.navTarget then
					executeAction("nav", c)
				else
					ns.Print(string.format("【%s】(#%d) %s · %s", c.itemName or "", c.itemID or 0, c.routeSummary or "", c.routeNote or ""))
				end
			end)
			if c.kind == "quest" then
				dr._extraBtn:SetLabel("查看任务链")
				dr._extraBtn:SetScript("OnClick", function() printQuestChain(c) end)
			elseif c.kind == "ah" then
				local queued = ns.ShoppingList and ns.ShoppingList.IsQueued(c.itemID, ns.Compat.GetPlayerName())
				dr._extraBtn:SetLabel(queued and "查看清单" or "加入购物清单")
				dr._extraBtn:SetScript("OnClick", function()
					if ns.ShoppingList and ns.ShoppingList.IsQueued(c.itemID, ns.Compat.GetPlayerName()) then
						MainWindow.OpenTab("cart")
					elseif ns.ShoppingList then
						ns.ShoppingList.Add({
							itemID = c.itemID,
							name = c.itemName,
							qty = 1,
							kind = "ah",
							slotName = c.slotName,
							note = string.format("装绑 +%d%%", c.gainPct or 0),
						})
						MainWindow.Refresh()
					end
				end)
			else
				dr._extraBtn:SetLabel("重置试穿")
				dr._extraBtn:SetScript("OnClick", function()
					if ns.PaperdollPanel then ns.PaperdollPanel.ResetModel() end
				end)
			end
			dr:Show()
			y = y + 154
		else
			card:SetHeight(60)
			card._drawer:Hide()
			y = y + 65
		end
		card:Show()
	end

	hideUnusedCands(usedC)
	if searchOffset > 0 or res.hasMore then
		if not win._pagePrev then
			win._pagePrev = T.CreateGhostButton(child, 90, 24, "上一页", T.Colors.jade, true)
			win._pageNext = T.CreateGhostButton(child, 90, 24, "下一页", T.Colors.jade, true)
		end
		local function pageButton(button, dx, dest)
			button:ClearAllPoints()
			button:SetPoint("TOPLEFT", child, "TOPLEFT", dx, -y)
			if dest < 0 or dest >= res.totalMatched then button:Hide(); return end
			button:SetScript("OnClick", function()
				searchOffset, expandedItemID = dest, nil
				MainWindow.Refresh()
			end)
			button:Show()
		end
		pageButton(win._pagePrev, 94, searchOffset - 80)
		pageButton(win._pageNext, 196, searchOffset + 80)
		y = y + 32
	end
	return y + 8
end

local function renderOverviewTab(report, child)
	local T = ns.Theme
	if cartBar then cartBar:Hide() end
	hideUnusedCands(0)
	hideUnusedDungeons(0)
	hideUnusedCart(0)
	setRightHeaderChrome("overview")

	win._rTitle:SetText("全身战备总览（里程碑 + 跨部位性价比 Top）")
	win._modeBtn:SetLabel("返回孔位")
	win._modeBtn:SetScript("OnClick", function()
		viewOverview = false
		MainWindow.Refresh()
	end)
	win._modeBtn:Show()

	local y = 0
	local usedRows = 0

	if report.hero then
		local h = report.hero
		local hc = ensureHeroCard(child)
		hc:ClearAllPoints()
		hc:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)

		local isQuest = (h.kind == "quest")
		T.AddLeftAccentBar(hc, isQuest and T.Colors.green or T.Colors.amber)
		hc._badge:SetBadge(
			isQuest and ((h.milestone and "里程碑任务神装 · 强烈推荐") or "高价值任务升级") or "拍卖行高性价比装绑",
			isQuest and T.Colors.greenBg or T.Colors.amberSoft,
			isQuest and T.Colors.green or T.Colors.amberBright
		)
		hc._slotLbl:SetText((h.slotName or "装备") .. "槽")
		local qualLabel = (h.quality == 4 and "史诗紫装") or (h.quality == 3 and "精良蓝装") or "优秀绿装"
		hc._itemTitle:SetText(string.format("【%s】（装等 %d · %s）", h.itemName or "装备", h.ilvl or 0, qualLabel))
		hc._desc:SetText(h.note or (h.statsSummary or "相对当前装备提升显著"))

		local curName = (h.curItem and h.curItem.name) or "空槽"
		hc._cmpTxt:SetText(string.format("当前：%s (%.0f) -> %s (%.0f · +%d%%)",
			curName, h.curScore or 0, h.itemName or "", h.newScore or 0, h.gainPct or 0))

		if isQuest then
			hc._primaryBtn:SetLabel(h.navTarget and (h.nav and h.nav.isEntrance and "前往副本入口" or "带我去接任务 (" .. (h.zoneName or "任务区") .. ")") or "查看任务说明")
			hc._primaryBtn:SetScript("OnClick", function()
				if h.navTarget then executeAction("nav", h) else printQuestChain(h) end
			end)
			hc._secondaryBtn:SetLabel("查看任务链")
			hc._secondaryBtn:SetScript("OnClick", function() printQuestChain(h) end)
		else
			hc._primaryBtn:SetLabel("前往拍卖行购买 (" .. ns.Compat.FormatMoneyPlain(h.price) .. ")")
			hc._primaryBtn:SetScript("OnClick", function() executeAction("ah", h) end)
			local queued = ns.ShoppingList and ns.ShoppingList.IsQueued(h.itemID, ns.Compat.GetPlayerName())
			hc._secondaryBtn:SetLabel(queued and "查看清单" or "加入购物清单")
			hc._secondaryBtn:SetScript("OnClick", function()
				if ns.ShoppingList and ns.ShoppingList.IsQueued(h.itemID, ns.Compat.GetPlayerName()) then
					MainWindow.OpenTab("cart")
				elseif ns.ShoppingList then
					ns.ShoppingList.Add({
						itemID = h.itemID,
						name = h.itemName,
						qty = 1,
						kind = "ah",
						slotName = h.slotName,
						note = string.format("装绑 +%d%%", h.gainPct or 0),
					})
					MainWindow.Refresh()
				end
			end)
		end
		hc:Show()
		y = y + 164
	elseif heroCard then
		heroCard:Hide()
	end

	for _, act in ipairs(report.topActions or {}) do
		usedRows = usedRows + 1
		local row = acquireRow(usedRows, child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)

		local barCol = (act.accent == "green" and T.Colors.green)
			or (act.accent == "jade" and T.Colors.jade)
			or (act.accent == "epic" and T.Colors.epic)
			or T.Colors.amber
		T.AddLeftAccentBar(row, barCol)
		row._glyph:Hide()
		row._title:ClearAllPoints()
		row._title:SetPoint("TOPLEFT", row, "TOPLEFT", 12, -8)
		row._title:SetText(act.title or "")
		row._sub:SetText(act.sub or "")
		row._rightTop:SetText(act.badgeTop or "")
		row._rightTop:SetTextColor(T.Unpack(barCol))
		row._rightSub:SetText(act.badgeSub or "")
		row._tipTitle = act.title
		row._tipText = act.sub
		row._onClick = function() executeAction(act.actionKind, act) end
		row:Show()
		y = y + 60
	end

	hideUnusedRows(usedRows)
	return y + 8
end

-- Keep the route badge and the open checklist on the same phase. A new
-- audit replaces the report and invalidates the previously selected phase.
local function currentChecklist(report)
	if not bisLevelOverride or (report.bis and bisLevelOverride == report.bis.level) then return report.bis end
	if not report.selectedBis or report.selectedBis.level ~= bisLevelOverride then
		report.selectedBis = ns.SlotCatalog.GetBisChecklist(report, bisLevelOverride)
	end
	return report.selectedBis
end

local function updateRouteBarBadges(report)
	if not (win and win._routeBar) then return end
	local rb = win._routeBar
	local qCnt = (report.questRoutes and report.questRoutes.totalQuests) or #(report.quests or {})
	local aCnt = (report.ahRoutes and report.ahRoutes.totalSlots) or 0
	local dCnt = (report.dungeons and report.dungeons.totalDungeons) or 0
	local bisSum = currentChecklist(report)
	rb._questBtn:SetLabel(string.format("做任务 (%d)", qCnt))
	rb._ahBtn:SetLabel(string.format("用钱买 (%d)", aCnt))
	rb._dungBtn:SetLabel(string.format("下副本 (%d)", dCnt))
	if rb._bisBtn then
		if bisSum and (bisSum.totalSlots or 0) > 0 then
			rb._bisBtn:SetLabel(string.format("BiS (%d/%d)", bisSum.ownedCount or 0, bisSum.totalSlots))
		else
			rb._bisBtn:SetLabel("BiS清单")
		end
		rb._bisBtn:SetActive(routeMode == "bis")
	end
	rb._questBtn:SetActive(routeMode == "quest")
	rb._ahBtn:SetActive(routeMode == "ah")
	rb._dungBtn:SetActive(routeMode == "dungeon")
end

local function renderBisRouteTab(report, child)
	local T = ns.Theme
	if heroCard then heroCard:Hide() end
	if cartBar then cartBar:Hide() end
	hideUnusedRows(0)
	hideUnusedCands(0)
	hideUnusedDungeons(0)
	hideUnusedCart(0)
	setRightHeaderChrome("bis")

	local bis = currentChecklist(report)
		or (report.bis or { level = 60, slots = {}, totalSlots = 0, ownedCount = 0, equippedCount = 0, bagCount = 0, missingCount = 0, pct = 0, allPrimaryIDs = {} })

	updateRouteBarBadges(report)
	win._rTitle:SetText(string.format("BiS 毕业清单 · %s（%d级）", bis.specName or "专精", bis.level or 60))
	win._modeBtn:SetLabel("全套3D试穿")
	win._modeBtn:SetScript("OnClick", function()
		if ns.PaperdollPanel and ns.PaperdollPanel.TryOnSet and bis.allPrimaryIDs and #bis.allPrimaryIDs > 0 then
			ns.PaperdollPanel.TryOnSet(bis.allPrimaryIDs, string.format("%d级 %s 全套 BiS", bis.level or 60, bis.specName or ""))
		end
	end)
	win._modeBtn:Show()

	local bh = ensureBisHeaderCard(win._rightPane)
	for lv, btn in pairs(bh._lvBtns) do
		btn:SetActive(lv == bis.level)
	end
	bh._missBtn:SetActive(bisOnlyMissing)
	local pct = (bis.totalSlots and bis.totalSlots > 0) and ((bis.ownedCount or 0) / bis.totalSlots) or 0
	bh._bar._fill:SetWidth(max(2, floor(pct * 380)))
	bh._bar._txt:SetText(string.format("%d级进度：%d/%d (%d%%) · 已穿 %d · 背包 %d · 待获取 %d",
		bis.level or 60, bis.ownedCount or 0, bis.totalSlots or 0, bis.pct or 0,
		bis.equippedCount or 0, bis.bagCount or 0, bis.missingCount or 0))

	local displaySlots = {}
	for _, sl in ipairs(bis.slots or {}) do
		if not bisOnlyMissing or not sl.owned then
			displaySlots[#displaySlots + 1] = sl
		end
	end

	if #displaySlots == 0 then
		hideUnusedBis(0)
		local row = acquireRow(1, child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
		T.AddLeftAccentBar(row, T.Colors.green)
		row._glyph:SetKind("check")
		row._glyph:SetColor(T.Colors.green)
		row._glyph:Show()
		row._title:ClearAllPoints()
		row._title:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -8)
		row._title:SetText(bisOnlyMissing and string.format("恭喜！%d级 BiS 全部位均已获取", bis.level or 60) or "当前阶段暂无 BiS 配置")
		row._sub:SetText(bisOnlyMissing and "点击上方「仅看未获取」可查看全部部位及推荐附魔，或切换下一阶段目标。" or "请尝试切换上方 20/30/40/50/60 级阶段标签。")
		row._rightTop:SetText("已完成")
		row._rightTop:SetTextColor(T.Unpack(T.Colors.green))
		row._rightSub:SetText("")
		row._onClick = nil
		row:Show()
		return 68
	end

	local ahOpen = ns.PriceEngine and ns.PriceEngine.IsAHOpen and ns.PriceEngine.IsAHOpen()
	local y = 0
	local usedB = 0
	for _, sl in ipairs(displaySlots) do
		local p = sl.primary
		if p then
			usedB = usedB + 1
			local card = acquireBisCard(usedB, child)
			card:ClearAllPoints()
			card:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)

			local isExp = (expandedBisSlotID == sl.slotID)
			card._expanded = isExp

			local barCol = (sl.status == "equipped" and T.Colors.green)
				or ((sl.status == "alt_equipped" or sl.status == "bag" or sl.status == "alt_bag") and T.Colors.jade)
				or (p.kind == "raid" and T.Colors.epic)
				or (p.kind == "quest" and T.Colors.green)
				or (p.kind == "dungeon" and T.Colors.jade)
				or T.Colors.amberBright
			T.AddLeftAccentBar(card, barCol)
			card._gfBg:SetVertexColor(T.Unpack(isExp and T.Colors.bgCard or T.Colors.bgSubCard))

			card._icBtn._itemID = p.itemID
			card._icBtn._itemName = p.itemName
			card._icBtn._tex:SetTexture(ns.Compat.GetItemIcon(p.itemID))

			card._title:SetText(string.format("[%s] %s【%s】|r 装等%d",
				sl.slotName or "装", T.QualityHex(p.quality), p.itemName or "装备", p.ilvl or 0))

			local stLabel, stCol
			if sl.status == "equipped" then
				stLabel, stCol = "已穿戴", T.Colors.green
			elseif sl.status == "bag" then
				stLabel, stCol = "背包已有", T.Colors.jade
			elseif sl.status == "alt_equipped" then
				stLabel, stCol = "备选已穿", T.Colors.jade
			elseif sl.status == "alt_bag" then
				stLabel, stCol = "备选在包", T.Colors.jade
			else
				stLabel, stCol = "待获取", T.Colors.amberBright
			end
			card._statusTxt:SetText(stLabel)
			card._statusTxt:SetTextColor(T.Unpack(stCol))

			local altCnt = #(sl.alts or {})
			local altStr = altCnt > 0 and (" · 备选" .. tostring(altCnt) .. "件") or ""
			local enchBrief = (sl.enchant and sl.enchant ~= "") and (" | 附魔:" .. sl.enchant) or ""
			card._sub:SetText((p.sourceLine or p.sourceTag or "") .. altStr .. enchBrief)

			card._tryBtn:SetScript("OnClick", function()
				if ns.PaperdollPanel then ns.PaperdollPanel.TryOn(p.itemID, p.itemName) end
			end)
			local function toggleExp()
				expandedBisSlotID = toggleSelection(expandedBisSlotID, sl.slotID)
				if expandedBisSlotID and ns.PaperdollPanel then
					ns.PaperdollPanel.TryOn(p.itemID, p.itemName)
				end
				MainWindow.Refresh()
			end
			card._detailBtn:SetLabel(isExp and "收起" or "备选")
			card._detailBtn:SetActive(isExp)
			card._detailBtn:SetScript("OnClick", toggleExp)
			card._onLeftClick = toggleExp

			if isExp then
				local dr = card._drawer
				local picks = sl.picks or { p }
				local showN = math.min(MAX_BIS_PICK_ROWS, #picks)
				for r = 1, MAX_BIS_PICK_ROWS do
					local prow = dr._pickRows[r]
					local pk = picks[r]
					if pk and r <= showN then
						prow._itemID = pk.itemID
						prow._itemName = pk.itemName
						local rankTag = (r == 1) and "|cffF2AA61[#1 BiS]|r"
							or string.format("|cffB8ABA0[备%d%s]|r", r - 1, (pk.deltaPct and pk.deltaPct < 0) and (tostring(pk.deltaPct) .. "%") or "")
						prow._left:SetText(string.format("%s %s【%s】|r · %s",
							rankTag, T.QualityHex(pk.quality), pk.itemName or "", pk.sourceTag or ""))
						if pk.status == "equipped" then
							prow._right:SetText("|cff58C98F已穿戴|r")
						elseif pk.status == "bag" then
							prow._right:SetText("|cff42D4C4背包已有|r")
						elseif pk.kind == "ah" and pk.price and pk.price > 0 then
							prow._right:SetText("|cffF2AA61" .. ns.Compat.FormatMoneyPlain(pk.price) .. "|r")
						else
							prow._right:SetText("|cff9C9289" .. (pk.easy and "易获取" or "待获取") .. "|r")
						end
						prow:Show()
					else
						prow:Hide()
					end
				end

				local hasEnch = (sl.enchant and sl.enchant ~= "")
				local enchH = 0
				if hasEnch then
					dr._enchLine:ClearAllPoints()
					dr._enchLine:SetPoint("TOPLEFT", dr, "TOPLEFT", 10, -10 - showN * 22)
					dr._enchLine:SetText("推荐附魔：" .. sl.enchant)
					dr._enchLine:Show()
					enchH = 20
				else
					dr._enchLine:Hide()
				end

				local drawerH = 14 + showN * 22 + enchH + 34
				dr:SetHeight(drawerH)

				if p.kind == "ah" then
					dr._ctaBtn:SetLabel(ahOpen and "在拍卖行搜索 #1 BiS" or "带我去最近拍卖师")
					dr._ctaBtn:SetScript("OnClick", function() executeAction("ah", p) end)
					local queued = ns.ShoppingList and ns.ShoppingList.IsQueued(p.itemID, ns.Compat.GetPlayerName())
					dr._extraBtn:SetLabel(queued and "查看清单" or "加入购物清单")
					dr._extraBtn:SetScript("OnClick", function()
						if ns.ShoppingList and ns.ShoppingList.IsQueued(p.itemID, ns.Compat.GetPlayerName()) then
							MainWindow.OpenTab("cart")
						elseif ns.ShoppingList then
							ns.ShoppingList.Add({
								itemID = p.itemID,
								name = p.itemName,
								qty = 1,
								kind = "ah",
								slotName = sl.slotName,
								note = string.format("%d级BiS", bis.level or 60),
							})
							MainWindow.Refresh()
						end
					end)
				elseif p.navTarget then
					dr._ctaBtn:SetLabel(p.actionLabel or "带我去获取")
					dr._ctaBtn:SetScript("OnClick", function() executeAction("nav", p) end)
					dr._extraBtn:SetLabel(hasEnch and "去附魔体检" or "复制名称")
					dr._extraBtn:SetScript("OnClick", function()
						if hasEnch then
							MainWindow.OpenTab("enchant")
						else
							MainWindow.ShowCopyPopup(p.itemName, p.itemID)
						end
					end)
				else
					dr._ctaBtn:SetLabel("打印获取说明")
					dr._ctaBtn:SetScript("OnClick", function()
						ns.Print(string.format("%d级BiS【%s】[%s]：%s（编号 #%d）",
							bis.level or 60, p.itemName or "", sl.slotName or "", p.sourceLine or "", p.itemID or 0))
					end)
					dr._extraBtn:SetLabel(hasEnch and "去附魔体检" or "复制名称")
					dr._extraBtn:SetScript("OnClick", function()
						if hasEnch then
							MainWindow.OpenTab("enchant")
						else
							MainWindow.ShowCopyPopup(p.itemName, p.itemID)
						end
					end)
				end

				dr:Show()
				card:SetHeight(66 + drawerH)
				y = y + 72 + drawerH
			else
				card:SetHeight(60)
				card._drawer:Hide()
				y = y + 65
			end
			card:Show()
		end
	end
	hideUnusedBis(usedB)
	return max(68, y + 8)
end

local function renderQuestRouteTab(report, child)
	local T = ns.Theme
	if heroCard then heroCard:Hide() end
	if cartBar then cartBar:Hide() end
	hideUnusedRows(0)
	hideUnusedCart(0)
	setRightHeaderChrome("routes")
	updateRouteBarBadges(report)

	local qr = report.questRoutes or { items = {}, zones = {}, totalQuests = 0, slotsCovered = 0, soloCount = 0 }
	win._rTitle:SetText(string.format("做任务获取：共 %d 件（覆盖 %d 槽 · 单人 %d 件）",
		qr.totalQuests or 0, qr.slotsCovered or 0, qr.soloCount or 0))
	win._modeBtn:SetLabel(questGroupByZone and "按提升排行" or "按地区汇总")
	win._modeBtn:SetScript("OnClick", function()
		questGroupByZone = not questGroupByZone
		expandedZoneKey = nil
		expandedRouteItemID = nil
		MainWindow.Refresh()
	end)
	win._modeBtn:Show()

	if (qr.totalQuests or 0) == 0 then
		hideUnusedCands(0)
		hideUnusedDungeons(0)
		local row = acquireRow(1, child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
		T.AddLeftAccentBar(row, T.Colors.green)
		row._glyph:SetKind("check")
		row._glyph:SetColor(T.Colors.green)
		row._glyph:Show()
		row._title:ClearAllPoints()
		row._title:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -8)
		row._title:SetText("当前等级段暂无更高提升的任务装备")
		row._sub:SetText("可切换到上方「用钱买」或「下副本」查看当前提升最大的来源。")
		row._rightTop:SetText("已完成")
		row._rightTop:SetTextColor(T.Unpack(T.Colors.green))
		row._rightSub:SetText("")
		row._onClick = nil
		row:Show()
		return 68
	end

	-- Mode A: Grouped by starting zone (mirrors Dungeon Advisor's clarity!)
	if questGroupByZone then
		hideUnusedCands(0)
		local zones = qr.zones or {}
		if expandedZoneKey == nil and zones[1] then
			expandedZoneKey = zones[1].key
		end
		local y = 0
		local usedZ = 0
		for idx, z in ipairs(zones) do
			usedZ = usedZ + 1
			local card = acquireDungeonCard(usedZ, child)
			card:ClearAllPoints()
			card:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)

			local isExp = (expandedZoneKey == z.key)
			card._expanded = isExp
			local barCol = (z.milestoneCount > 0 and T.Colors.amberBright) or (idx == 1 and T.Colors.green) or T.Colors.jade
			T.AddLeftAccentBar(card, barCol)
			card._gfBg:SetVertexColor(T.Unpack(isExp and T.Colors.bgCard or T.Colors.bgSubCard))

			local tag = (idx == 1) and "|cff58C98F[最值得去]|r " or ("#" .. tostring(idx) .. " ")
			card._title:SetText(string.format("%s【%s】任务区", tag, z.zoneName or "任务区"))
			card._needTxt:SetText(string.format("可做 %d 件", z.count or 0))
			card._needTxt:SetTextColor(T.Unpack(T.Colors.green))

			local parts = {}
			if (z.milestoneCount or 0) > 0 then parts[#parts + 1] = string.format("含%d里程碑", z.milestoneCount) end
			if (z.soloCount or 0) > 0 then parts[#parts + 1] = string.format("单人%d", z.soloCount) end
			if (z.dungeonCount or 0) > 0 then parts[#parts + 1] = string.format("副本任务%d", z.dungeonCount) end
			if (z.raidCount or 0) > 0 then parts[#parts + 1] = string.format("团本任务%d", z.raidCount) end
			parts[#parts + 1] = string.format("覆盖%d槽", z.slotsCovered or 1)
			card._sub:SetText(table.concat(parts, " · "))

			card._gainTxt:SetText(string.format("覆盖 %d 槽", z.slotsCovered or 0))
			card._gainTxt:SetTextColor(T.Unpack(T.Colors.amberBright))

			card:SetScript("OnClick", function()
				expandedZoneKey = toggleSelection(expandedZoneKey, z.key)
				MainWindow.Refresh()
			end)

			if isExp then
				local dr = card._drawer
				local showN = math.min(MAX_DUNGEON_DROP_ROWS, #(z.quests or {}))
				for r = 1, MAX_DUNGEON_DROP_ROWS do
					local drow = dr._dropRows[r]
					local q = z.quests and z.quests[r]
					if q and r <= showN then
						drow._itemID = q.itemID
						drow._itemName = q.itemName
						local qTag = q.milestone and "|cffF2AA61[里程碑]|r "
							or (q.raid and "|cffB86BFA[团本]|r "
							or (q.solo and "" or "|cff42D4C4[副本]|r "))
						drow._left:SetText(string.format("[%s] %s%s【%s】|r",
							q.slotName or "装", qTag, T.QualityHex(q.quality), q.itemName or ""))
						drow._right:SetText(string.format("|cff58C98F+%d%%|r · %s", q.gainPct or 0, q.questName or ""))
						drow:Show()
					else
						drow:Hide()
					end
				end
				local drawerH = 44 + showN * 22
				dr:SetHeight(drawerH)
				dr._navBtn:SetLabel(z.topQuest and z.topQuest.navTarget and "导航到本区首个目标" or "查看任务说明")
				dr._navBtn:SetScript("OnClick", function()
					if z.topQuest and z.topQuest.navTarget then
						executeAction("nav", z.topQuest)
					else
						if z.topQuest then printQuestChain(z.topQuest) end
					end
				end)
				dr._listBtn:SetLabel(string.format("打印本区任务(%d)", z.count or 0))
				dr._listBtn:SetScript("OnClick", function()
					ns.Print(string.format("=== %s 任务装备（共 %d 件 · 覆盖 %d 槽）===", z.zoneName or "", z.count or 0, z.slotsCovered or 0))
					for i2, q in ipairs(z.quests or {}) do
						ns.Print(string.format("%d. [%s] 【%s】 +%d%% - 任务【%s】(需%d级)",
							i2, q.slotName or "装", q.itemName or "", q.gainPct or 0, q.questName or "", q.reqLv or 1))
					end
				end)
				dr:Show()
				card:SetHeight(64 + drawerH)
				y = y + 70 + drawerH
			else
				card:SetHeight(62)
				card._drawer:Hide()
				y = y + 68
			end
			card:Show()
		end
		hideUnusedDungeons(usedZ)
		return max(68, y + 8)
	end

	-- Mode B: Flat Priority List of every Quest Upgrade
	hideUnusedDungeons(0)
	local y = 0
	local usedC = 0
	for _, q in ipairs(qr.items or {}) do
		usedC = usedC + 1
		local card = acquireCandCard(usedC, child)
		card:ClearAllPoints()
		card:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)

		local isExp = (expandedRouteItemID == q.itemID)
		card._expanded = isExp
		T.AddLeftAccentBar(card, q.milestone and T.Colors.amberBright or (q.raid and T.Colors.epic or T.Colors.green))
		card._gfBg:SetVertexColor(T.Unpack(isExp and T.Colors.bgCard or T.Colors.bgSubCard))

		card._icBtn._itemID = q.itemID
		card._icBtn._itemName = q.itemName
		card._icBtn._tex:SetTexture(ns.Compat.GetItemIcon(q.itemID))

		local mPrefix = q.milestone and "|cffF2AA61[里程碑]|r " or ""
		card._title:SetText(string.format("[%s] %s%s【%s】|r",
			q.slotName or "装", mPrefix, T.QualityHex(q.quality), q.itemName or "装备"))
		card._gainTxt:SetText(string.format("+%d%%", q.gainPct or 0))
		card._gainTxt:SetTextColor(T.Unpack(T.Colors.green))
		card._sub:SetText(string.format("%s · %s · 任务【%s】",
			q.raid and "团本任务" or (q.solo and "单人任务" or "副本任务"), q.zoneName or "", q.questName or ""))

		card._tryBtn:SetScript("OnClick", function()
			if ns.PaperdollPanel then ns.PaperdollPanel.TryOn(q.itemID, q.itemName) end
		end)
		local function toggleExp()
			expandedRouteItemID = toggleSelection(expandedRouteItemID, q.itemID)
			if expandedRouteItemID and ns.PaperdollPanel then ns.PaperdollPanel.TryOn(q.itemID, q.itemName) end
			MainWindow.Refresh()
		end
		card._routeBtn:SetLabel(isExp and "收起" or "路线")
		card._routeBtn:SetActive(isExp)
		card._routeBtn:SetScript("OnClick", toggleExp)
		card._onLeftClick = toggleExp

		if isExp then
			card:SetHeight(148)
			local dr = card._drawer
			dr._line1:SetText(string.format("接取地点：%s（需 %d 级）· 任务【%s】",
				q.zoneName or "任务区", q.reqLv or 1, q.questName or ""))
			dr._line2:SetText(q.nav and q.nav.incomplete and "部分前置未知，请结合任务日志核对" or q.note or "可展开查看任务链")
			dr._ctaBtn:SetLabel(q.navTarget and (q.nav and q.nav.isEntrance and "前往副本入口" or "带我去接任务 (" .. (q.zoneName or "任务区") .. ")") or "查看任务说明")
			dr._ctaBtn:SetScript("OnClick", function()
				if q.navTarget then executeAction("nav", q) else printQuestChain(q) end
			end)
			dr._extraBtn:SetLabel("查看任务链")
			dr._extraBtn:SetScript("OnClick", function() printQuestChain(q) end)
			dr:Show()
			y = y + 154
		else
			card:SetHeight(60)
			card._drawer:Hide()
			y = y + 65
		end
		card:Show()
	end
	hideUnusedCands(usedC)
	return max(68, y + 8)
end

local function renderAHRouteTab(report, child)
	local T = ns.Theme
	if heroCard then heroCard:Hide() end
	if cartBar then cartBar:Hide() end
	hideUnusedRows(0)
	hideUnusedDungeons(0)
	hideUnusedCart(0)
	setRightHeaderChrome("routes")
	updateRouteBarBadges(report)

	local ar = report.ahRoutes or { items = {}, totalSlots = 0, pricedCount = 0, unpricedCount = 0, estimatedCost = 0 }
	local costStr = (ar.estimatedCost and ar.estimatedCost > 0)
		and (" · 约 " .. ns.Compat.FormatMoneyPlain(ar.estimatedCost))
		or ""
	win._rTitle:SetText(string.format("用钱买装绑：可购 %d 槽%s · 待扫 %d",
		ar.pricedCount or 0, costStr, ar.unpricedCount or 0))
	local entries = {}
	for _, it in ipairs(ar.items or {}) do
		if it.priced and not it.questConflict and not it.outOfStock then
			entries[#entries + 1] = {
				itemID = it.itemID, name = it.itemName, qty = 1, kind = "ah",
				slotName = it.slotName, note = string.format("装绑 +%d%%", it.gainPct or 0),
			}
		end
	end
	win._modeBtn:SetLabel("一键全加清单(" .. #entries .. ")")
	win._modeBtn:SetScript("OnClick", function()
		if #entries > 0 then
			local added = ns.ShoppingList.AddMany(entries, { fillMissing = true })
			ns.Print(string.format("新增 %d 件有报价的装绑，已跳过有免费任务替代的部位。", added))
		else
			ns.Print("暂无符合条件的装绑。请先扫价，或逐件选择有免费替代的装备。")
		end
	end)
	win._modeBtn:Show()

	if #(ar.items or {}) == 0 then
		hideUnusedCands(0)
		local row = acquireRow(1, child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
		T.AddLeftAccentBar(row, T.Colors.amber)
		row._glyph:SetKind("check")
		row._glyph:SetColor(T.Colors.green)
		row._glyph:Show()
		row._title:ClearAllPoints()
		row._title:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -8)
		row._title:SetText("当前预算下暂无推荐购买的 AH 装绑")
		row._sub:SetText(string.format("已过滤超预算 %d 件，可点左栏「预算」调高档位或换小号扫描拍卖行。", ar.overBudgetCount or 0))
		row._rightTop:SetText("已达标")
		row._rightTop:SetTextColor(T.Unpack(T.Colors.green))
		row._rightSub:SetText("")
		row._onClick = nil
		row:Show()
		return 68
	end

	local ahOpen = ns.PriceEngine and ns.PriceEngine.IsAHOpen()
	local y = 0

	-- Prominent Total Gold Cost & Wallet Comparison Summary Card at top of 用钱买 tab!
	local scard = ensureAHSummaryCard(child)
	scard:ClearAllPoints()
	scard:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
	local money = (report.snapshot and report.snapshot.money) or 0
	if (ar.pricedCount or 0) > 0 then
		local est = ar.estimatedCost or 0
		scard._line1:SetText(string.format("推荐总花费：%s（共 %d 槽）",
			ns.Compat.FormatMoney(est), ar.pricedCount))
		if money >= est then
			scard._statusTxt:SetText("钱包充足")
			scard._statusTxt:SetTextColor(T.Unpack(T.Colors.green))
			local remain = money - est
			scard._line2:SetText(string.format("当前钱包 %s · 买齐剩余 %s",
				ns.Compat.FormatMoneyPlain(money), ns.Compat.FormatMoneyPlain(remain)))
		else
			local deficit = est - money
			scard._statusTxt:SetText("差 " .. ns.Compat.FormatMoneyPlain(deficit))
			scard._statusTxt:SetTextColor(T.Unpack(T.Colors.red))
			scard._line2:SetText(string.format("当前钱包 %s · 买齐尚差 %s",
				ns.Compat.FormatMoneyPlain(money), ns.Compat.FormatMoneyPlain(deficit)))
		end
		local l3Parts = {}
		if (ar.noConflictCount or 0) > 0 and (ar.noConflictCount < ar.pricedCount) then
			l3Parts[#l3Parts + 1] = string.format("剔除有免费任务槽仅需 %s(%d件)",
				ns.Compat.FormatMoneyPlain(ar.noConflictCost or 0), ar.noConflictCount)
		end
		if (ar.unpricedCount or 0) > 0 then
			l3Parts[#l3Parts + 1] = string.format("另有 %d 槽待扫价未计入", ar.unpricedCount)
		end
		if (ar.outOfStockCount or 0) > 0 then
			l3Parts[#l3Parts + 1] = string.format("%d 槽当前无货", ar.outOfStockCount)
		end
		if #l3Parts == 0 then
			l3Parts[1] = "一键全加清单仅补齐有报价且无免费替代的装备。"
		end
		scard._line3:SetText(table.concat(l3Parts, " · "))
	else
		local pendN = (ar.unpricedCount or 0) + (ar.outOfStockCount or 0)
		scard._line1:SetText(string.format("推荐总花费：|cffF2B653待扫拍卖行物价|r（%d 槽候选）", pendN))
		scard._statusTxt:SetText("未出价")
		scard._statusTxt:SetTextColor(T.Unpack(T.Colors.orange))
		scard._line2:SetText(string.format("当前钱包 %s · 单件预算上限 %s",
			ns.Compat.FormatMoneyPlain(money), ns.Compat.FormatMoneyPlain(ar.maxBudget or 0)))
		scard._line3:SetText("打开拍卖行点「全扫武器+护甲」，获取当前报价后再加入清单。")
	end
	scard:Show()
	y = 76

	local usedC = 0
	for _, it in ipairs(ar.items or {}) do
		usedC = usedC + 1
		local card = acquireCandCard(usedC, child)
		card:ClearAllPoints()
		card:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)

		local isExp = (expandedRouteItemID == it.itemID)
		card._expanded = isExp
		local barCol = (it.priced and ((it.grade == "S" and T.Colors.amberBright) or T.Colors.amber))
			or (it.outOfStock and T.Colors.red)
			or T.Colors.border
		T.AddLeftAccentBar(card, barCol)
		card._gfBg:SetVertexColor(T.Unpack(isExp and T.Colors.bgCard or T.Colors.bgSubCard))

		card._icBtn._itemID = it.itemID
		card._icBtn._itemName = it.itemName
		card._icBtn._tex:SetTexture(ns.Compat.GetItemIcon(it.itemID))

		local bisPrefix = it.bisTag and ("|cffF2AA61[" .. it.bisTag.label .. "]|r ") or ""
		card._title:SetText(string.format("[%s] %s%s【%s】|r 装等%d",
			it.slotName or "装", bisPrefix, T.QualityHex(it.quality), it.itemName or "装备", it.ilvl or 0))
		card._gainTxt:SetText(string.format("+%d%%", it.gainPct or 0))
		card._gainTxt:SetTextColor(T.Unpack(it.priced and T.Colors.green or T.Colors.jade))

		local pTxt = (it.priced and it.price)
			and string.format("%s · 性价比 %s", ns.Compat.FormatMoneyPlain(it.price), it.grade or "B")
			or (ns.AHUpgradeScanner.FormatQuote(nil, it.priceSource, it.outOfStock, it.estimatePrice) .. " · 需" .. (it.reqLv or 1) .. "级")
		local conflictTxt = it.questConflict and " · 有免费任务替代" or ""
		local statTxt = (it.statsSummary and it.statsSummary ~= "") and (" | " .. it.statsSummary) or ""
		card._sub:SetText(pTxt .. conflictTxt .. statTxt)

		card._tryBtn:SetScript("OnClick", function()
			if ns.PaperdollPanel then ns.PaperdollPanel.TryOn(it.itemID, it.itemName) end
		end)
		local function toggleExp()
			expandedRouteItemID = toggleSelection(expandedRouteItemID, it.itemID)
			if expandedRouteItemID and ns.PaperdollPanel then ns.PaperdollPanel.TryOn(it.itemID, it.itemName) end
			MainWindow.Refresh()
		end
		card._routeBtn:SetLabel(isExp and "收起" or "购买")
		card._routeBtn:SetActive(isExp)
		card._routeBtn:SetScript("OnClick", toggleExp)
		card._onLeftClick = toggleExp

		if isExp then
			card:SetHeight(148)
			local dr = card._drawer
			if it.priced and it.price then
				dr._line1:SetText(string.format("拍卖行低价 %s（性价比 %s）%s",
					ns.Compat.FormatMoneyPlain(it.price), it.grade or "B",
					it.questConflict and " · 提示：该部位有免费任务装" or " · 当前预算内可直购"))
			else
				dr._line1:SetText(ns.AHUpgradeScanner.FormatQuote(nil, it.priceSource, it.outOfStock, it.estimatePrice)
					.. " · 请在拍卖行重新查询当前挂单")
			end
			dr._line2:SetText(string.format("钱包预算上限 %s（已过滤超预算 %d 件 · 点左栏预算可切换档位）",
				ns.Compat.FormatMoneyPlain(ar.maxBudget or 0), ar.overBudgetCount or 0))
			dr._ctaBtn:SetLabel(ahOpen and "立即在拍卖行搜索" or "带我去最近拍卖师")
			dr._ctaBtn:SetScript("OnClick", function() executeAction("ah", it) end)
			local queued = ns.ShoppingList and ns.ShoppingList.IsQueued(it.itemID, ns.Compat.GetPlayerName())
			dr._extraBtn:SetLabel(queued and "查看清单" or "加入购物清单")
			dr._extraBtn:SetScript("OnClick", function()
				if ns.ShoppingList and ns.ShoppingList.IsQueued(it.itemID, ns.Compat.GetPlayerName()) then
					MainWindow.OpenTab("cart")
				elseif ns.ShoppingList then
					ns.ShoppingList.Add({
						itemID = it.itemID,
						name = it.itemName,
						qty = 1,
						kind = "ah",
						slotName = it.slotName,
						note = string.format("装绑 +%d%%", it.gainPct or 0),
					})
					MainWindow.Refresh()
				end
			end)
			dr:Show()
			y = y + 154
		else
			card:SetHeight(60)
			card._drawer:Hide()
			y = y + 65
		end
		card:Show()
	end
	hideUnusedCands(usedC)
	return max(68, y + 8)
end

local function renderDungeonTab(report, child)
	local T = ns.Theme
	if heroCard then heroCard:Hide() end
	if cartBar then cartBar:Hide() end
	hideUnusedCands(0)
	hideUnusedRows(0)
	hideUnusedCart(0)
	setRightHeaderChrome("routes")
	updateRouteBarBadges(report)

	local dungRep
	if dungeonShowAll and ns.DungeonAdvisor then
		dungRep = ns.DungeonAdvisor.Rank(report.snapshot, report.quests, { showAllLevels = true })
	else
		dungRep = report.dungeons or { list = {}, totalDungeons = 0 }
	end
	local list = dungRep.list or {}
	local lv = (report.snapshot and report.snapshot.level) or 1

	if lv >= 58 then
		win._rTitle:SetText(string.format("满级最值得刷的 5 人本（%d 个仍有需求）", #list))
	else
		win._rTitle:SetText(string.format("最值得去的 5 人本（共 %d 个有需求）", #list))
	end
	win._modeBtn:SetLabel(dungeonShowAll and "仅看适级" or "全部5人本")
	win._modeBtn:SetScript("OnClick", function()
		dungeonShowAll = not dungeonShowAll
		expandedDungeonKey = nil
		MainWindow.Refresh()
	end)
	win._modeBtn:Show()

	if #list == 0 then
		hideUnusedDungeons(0)
		local row = acquireRow(1, child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
		T.AddLeftAccentBar(row, T.Colors.green)
		row._glyph:SetKind("check")
		row._glyph:SetColor(T.Colors.green)
		row._glyph:Show()
		row._title:ClearAllPoints()
		row._title:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -8)
		row._title:SetText("当前等级段 5 人本装备已基本毕业")
		row._sub:SetText("可点击右上「全部5人本」查看高等级或满级 5 人本掉落规划。")
		row._rightTop:SetText("已毕业")
		row._rightTop:SetTextColor(T.Unpack(T.Colors.green))
		row._rightSub:SetText("")
		row._onClick = nil
		row:Show()
		return 68
	end

	-- Auto-expand #1 best dungeon so the player immediately sees its drops & nav CTA!
	if expandedDungeonKey == nil and list[1] then
		expandedDungeonKey = list[1].key
	end

	local y = 0
	local usedD = 0
	for idx, d in ipairs(list) do
		usedD = usedD + 1
		local card = acquireDungeonCard(usedD, child)
		card:ClearAllPoints()
		card:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)

		local isExp = (expandedDungeonKey == d.key)
		card._expanded = isExp
		local barCol = (idx == 1 and T.Colors.jade) or (d.bisCount > 0 and T.Colors.amberBright) or T.Colors.green
		T.AddLeftAccentBar(card, barCol)
		card._gfBg:SetVertexColor(T.Unpack(isExp and T.Colors.bgCard or T.Colors.bgSubCard))

		local bestBadge = (idx == 1) and "|cff42D4C4[最值得去]|r " or ("#" .. tostring(idx) .. " ")
		card._title:SetText(string.format("%s【%s】 (%d-%d级)", bestBadge, d.name or "", d.minLv or 1, d.maxLv or 60))
		card._needTxt:SetText(string.format("需求 %d 件", d.needCount or 0))
		card._needTxt:SetTextColor(T.Unpack(idx == 1 and T.Colors.jade or T.Colors.green))

		local subParts = {}
		if d.topBoss and (d.topBossCount or 0) > 0 then
			subParts[#subParts + 1] = string.format("重点Boss:%s(%d件)", d.topBoss, d.topBossCount)
		else
			subParts[#subParts + 1] = string.format("覆盖%d槽", d.slotsCovered or 1)
		end
		if (d.questCount or 0) > 0 then
			subParts[#subParts + 1] = string.format("含%d任务", d.questCount)
		end
		if (d.bisCount or 0) > 0 then
			subParts[#subParts + 1] = string.format("含%d件BiS", d.bisCount)
		end
		subParts[#subParts + 1] = d.levelFit or "适级"
		card._sub:SetText(table.concat(subParts, " · "))

		card._gainTxt:SetText(string.format("覆盖 %d 槽", d.slotsCovered or 0))
		card._gainTxt:SetTextColor(T.Unpack(T.Colors.amberBright))

		card:SetScript("OnClick", function()
			expandedDungeonKey = toggleSelection(expandedDungeonKey, d.key)
			MainWindow.Refresh()
		end)

		if isExp then
			local dr = card._drawer
			local showN = math.min(MAX_DUNGEON_DROP_ROWS, #(d.drops or {}))
			for r = 1, MAX_DUNGEON_DROP_ROWS do
				local drow = dr._dropRows[r]
				local drop = d.drops and d.drops[r]
				if drop and r <= showN then
					drow._itemID = drop.itemID
					drow._itemName = drop.itemName
					local tag = (drop.kind == "quest" and "|cff42D4C4[任务]|r ")
						or (drop.bisTag and "|cffF2AA61[BiS]|r ")
						or ""
					drow._left:SetText(string.format("[%s] %s%s【%s】|r",
						drop.slotName or "装", tag, T.QualityHex(drop.quality), drop.itemName or ""))
					drow._right:SetText(string.format("|cff58C98F+%d%%|r · %s", drop.gainPct or 0, drop.boss or ""))
					drow:Show()
				else
					drow:Hide()
				end
			end

			local drawerH = 44 + showN * 22
			dr:SetHeight(drawerH)
			dr._navBtn:SetLabel("带我去副本入口 (" .. (d.zoneName or "入口") .. ")")
			dr._navBtn:SetScript("OnClick", function()
				if d.navTarget then
					executeAction("nav", d)
				else
					ns.Print("该副本入口坐标暂未收录：" .. (d.name or ""))
				end
			end)
			dr._listBtn:SetLabel(string.format("打印全掉落(%d)", d.needCount or 0))
			dr._listBtn:SetScript("OnClick", function()
				ns.Print(string.format("=== %s（需求 %d 件 · 覆盖 %d 槽）===", d.name or "", d.needCount or 0, d.slotsCovered or 0))
				for i2, drop in ipairs(d.drops or {}) do
					ns.Print(string.format("%d. [%s] 【%s】 +%d%% (%s)",
						i2, drop.slotName or "装", drop.itemName or "", drop.gainPct or 0, drop.boss or ""))
				end
			end)
			dr:Show()
			card:SetHeight(64 + drawerH)
			y = y + 70 + drawerH
		else
			card:SetHeight(62)
			card._drawer:Hide()
			y = y + 68
		end
		card:Show()
	end

	hideUnusedDungeons(usedD)
	return max(68, y + 8)
end

local function renderCartTab(report, child)
	local T = ns.Theme
	if heroCard then heroCard:Hide() end
	hideUnusedCands(0)
	hideUnusedRows(0)
	hideUnusedDungeons(0)
	setRightHeaderChrome(false)

	local items, pendingCnt, estTotal = ns.ShoppingList.GetItems()
	local totalStr = (estTotal and estTotal > 0) and (" · 估价 " .. ns.Compat.FormatMoneyPlain(estTotal)) or ""
	win._rTitle:SetText(string.format("跨角色购物清单（待购 %d 项%s）", pendingCnt or 0, totalStr))
	win._modeBtn:SetLabel("清空已购")
	win._modeBtn:SetScript("OnClick", function()
		local removed = ns.ShoppingList.ClearBought()
		if removed > 0 then ns.Print("已清理 " .. tostring(removed) .. " 项已购记录。") end
		MainWindow.Refresh()
	end)
	win._modeBtn:Show()

	if #items == 0 then
		hideUnusedCart(0)
		if cartBar then cartBar:Hide() end
		local row = acquireRow(1, child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
		T.AddLeftAccentBar(row, T.Colors.jade)
		row._glyph:SetKind("dot")
		row._glyph:SetColor(T.Colors.jade)
		row._glyph:Show()
		row._title:ClearAllPoints()
		row._title:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -8)
		row._title:SetText("账号购物清单目前为空")
		row._sub:SetText("在「装备升级 -> AH装绑」「附魔体检」「食药增益」点加清单，换小号到拍卖行逐项核价采购。")
		row._rightTop:SetText("待添加")
		row._rightTop:SetTextColor(T.Unpack(T.Colors.textDim))
		row._rightSub:SetText("")
		row._onClick = nil
		row:Show()
		return 68
	end

	local ahOpen = ns.PriceEngine and ns.PriceEngine.IsAHOpen()
	local y = 0
	local used = 0
	for _, it in ipairs(items) do
		used = used + 1
		local row = acquireCartRow(used, child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)

		local barCol = it.done and T.Colors.green or ((it.kind == "enchant" and T.Colors.jade) or T.Colors.amber)
		T.AddLeftAccentBar(row, barCol)
		row._icBtn._itemID = it.itemID
		row._icBtn._itemName = it.name
		row._icBtn._qty = it.remaining
		row._icBtn._tex:SetTexture(ns.Compat.GetItemIcon(it.itemID))

		local statusTag = it.done and "|cff58C98F[已购]|r " or ""
		local qtyStr = it.done
			and string.format("(%d/%d)", it.bought, it.qty)
			or string.format("x%d", it.remaining)
		row._title:SetText(string.format("%s【%s】 %s", statusTag, it.name or "物品", qtyStr))

		local pText = (it.lineTotal and it.lineTotal > 0)
			and ("估价 " .. ns.Compat.FormatMoneyPlain(it.lineTotal))
			or "待小号扫价"
		row._sub:SetText(string.format("为 %s(Lv.%d) · %s · %s",
			it.forChar or "角色", it.forLevel or 1, (it.note ~= "" and it.note or it.slotName or "采购"), pText))

		local P, L = ns.PriceEngine, ns.ShoppingList
		local pending = P.GetPendingPurchase()
		local mine = pending and pending.key == it.key
		local search = P.GetSearchState()
		local ready = ahOpen and P.GetReadyListing(it.itemID)
		local quote = ready and P.GetBuyQuote(it.itemID, it.remaining)
		local label, click
		local function searchAgain() P.SearchItemInAH(it.itemID, it.name, it.remaining) end
		if mine and pending.status == "quoted" then
			local total = pending.total
			label = "确认购买"
			row._sub:SetText("总价 " .. P.FormatBuyPrice(total) .. " · " .. pending.qty .. " 件 · 为 " .. it.forChar)
			click = function() P.QuickBuyReady(it.itemID, pending.qty, it.key, total) end
		elseif mine then
			label = pending.status == "quoting" and "锁价中" or "待回执"
		elseif it.unverified then
			label = "确认已购"
			row._sub:SetText("待核实 · 点行标为未成交 · 为 " .. it.forChar)
			click = function() L.ResolveUnverified(it.key, true) end
		elseif it.done or not ahOpen then
			label = it.done and "取消已购" or "标记已购"
			click = function() L.ToggleBought(it.key) end
		elseif pending then
			label = "请稍候"
		elseif ready and quote then
			label = ready.isCommodity and "获取报价" or "买一件"
			row._sub:SetText((ready.isCommodity and "预计总价 " or "一件 ") .. P.FormatBuyPrice(quote) .. " · 为 " .. it.forChar)
			click = function() P.QuickBuyReady(it.itemID, it.remaining, it.key, quote) end
		elseif search.itemID == it.itemID and search.status == "searching" then
			label = "查询中"
		else
			label = (ready or search.itemID == it.itemID) and "重新查询" or "去搜价"
			if ready then row._sub:SetText("库存不足 · 为 " .. it.forChar) end
			click = searchAgain
		end
		row._actBtn:SetLabel(label)
		row._actBtn:SetActive(click ~= nil and (mine == true or quote ~= nil))
		row._actBtn:SetScript("OnClick", click)
		row._delBtn:SetScript("OnClick", function() L.Remove(it.key) end)
		row:SetScript("OnClick", function(_, btn)
			if mine then return end
			if it.unverified then
				if btn == "LeftButton" then L.ResolveUnverified(it.key, false) end
			elseif btn == "RightButton" then
				handleItemRightClick(it.itemID, it.name, it.remaining)
			elseif ahOpen and not it.done then
				if not pending then searchAgain() end
			else
				L.ToggleBought(it.key)
			end
		end)

		row:Show()
		y = y + 60
	end
	hideUnusedCart(used)

	local cb = ensureCartBar(child)
	cb:ClearAllPoints()
	cb:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
	if ahOpen then
		cb._goBtn:SetLabel("切到拍卖行伴随面板一键采购")
		cb._goBtn:SetScript("OnClick", function()
			if ns.AHCompanion and ns.AHCompanion.OpenCart then ns.AHCompanion.OpenCart() end
		end)
	else
		cb._goBtn:SetLabel("带我去拍卖行采购")
		cb._goBtn:SetScript("OnClick", function()
			ns.Navigator.NavigateToAuctioneer(string.format("拍卖行采购（购物清单待购 %d 项）", pendingCnt or 0))
		end)
	end
	if ahOpen then
		cb._clearBtn:SetLabel("扫描清单物价")
		cb._clearBtn:SetScript("OnClick", function()
			if ns.ShoppingList then ns.ShoppingList.ScanAllPrices() end
		end)
	else
		cb._clearBtn:SetLabel("清空已购")
		cb._clearBtn:SetScript("OnClick", function()
			if ns.ShoppingList then
				local removed = ns.ShoppingList.ClearBought()
				if removed > 0 then ns.Print("已清理 " .. tostring(removed) .. " 项已购记录。") end
				MainWindow.Refresh()
			end
		end)
	end
	cb:Show()
	y = y + 48

	return max(68, y + 6)
end

local function renderEnchantTab(report, child)
	local T = ns.Theme
	if heroCard then heroCard:Hide() end
	if cartBar then cartBar:Hide() end
	hideUnusedCands(0)
	hideUnusedDungeons(0)
	hideUnusedCart(0)
	setRightHeaderChrome(false)

	local ench = report.enchants or { items = {}, missingCount = 0, readyCount = 0 }
	win._rTitle:SetText(string.format("全 10 槽附魔体检（缺 %d · 已附 %d · 含无限服项链/副手）",
		ench.missingCount or 0, ench.readyCount or 0))
	win._modeBtn:Hide()

	-- Put currently selected slot first if it exists in enchant list
	local ordered = {}
	for _, e in ipairs(ench.items or {}) do
		if e.slotID == selectedSlotID then ordered[#ordered + 1] = e end
	end
	for _, e in ipairs(ench.items or {}) do
		if e.slotID ~= selectedSlotID then ordered[#ordered + 1] = e end
	end

	local y = 0
	local usedRows = 0
	for _, e in ipairs(ordered) do
		usedRows = usedRows + 1
		local row = acquireRow(usedRows, child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)

		local isOk = (e.status == "ok")
		local isSkip = (e.status == "skip" or e.status == "unknown")
		local barCol = (isOk and T.Colors.green) or (isSkip and T.Colors.textDim) or (e.isForeverSlot and T.Colors.jade or T.Colors.amber)
		T.AddLeftAccentBar(row, barCol)
		row._glyph:SetKind(isOk and "check" or (isSkip and "minus" or "bang"))
		row._glyph:SetColor(barCol)
		row._glyph:Show()
		row._title:ClearAllPoints()
		row._title:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -8)

		if isSkip then
			row._title:SetText(string.format("%s · %s", e.slotLabel, e.itemName or ""))
			row._sub:SetText(e.note or "建议先换装再附魔")
			row._rightTop:SetText(e.status == "unknown" and "待核实" or "暂跳过")
			row._rightTop:SetTextColor(T.Unpack(T.Colors.textDim))
			row._rightSub:SetText(e.status == "unknown" and "查看装备" or "省金币")
			row._tipTitle, row._tipText = e.itemName, e.note
			row._onClick = nil
		else
			row._title:SetText(string.format("%s · 【%s】", e.slotLabel, e.recShort or e.recName or ""))
			local costS = e.matCost and e.matCost > 0 and (" · 缺口约 " .. ns.Compat.FormatMoneyPlain(e.matCost)) or ""
			row._sub:SetText(string.format("%s | %s%s", e.recEffect or "", e.tierLabel or "", costS))
			row._rightTop:SetText(e.statusText or "")
			row._rightTop:SetTextColor(T.Unpack(barCol))
			local hasMissingMats = (e.missingMats and #e.missingMats > 0)
			local ahOpen = ns.PriceEngine and ns.PriceEngine.IsAHOpen()
			row._rightSub:SetText(isOk and "已达标" or (e.canSelfEnchant and "打开附魔" or (hasMissingMats and (ahOpen and "去搜材料" or "加购物清单") or (e.actionLabel or "去买材料"))))
			row._tipTitle = (e.recName or "") .. " (" .. (e.itemName or "") .. ")"
			local matTip = ""
			if e.mats and #e.mats > 0 then
				local mp = {}
				for _, m in ipairs(e.mats) do mp[#mp + 1] = string.format("%s x%d (有%d)", m.name, m.need, m.owned) end
				matTip = "所需材料：" .. table.concat(mp, "、")
			end
			row._tipText = (e.recEffect or "") .. (e.recipePending and "\n技能等级足够，配方待核实。" or "") .. (matTip ~= "" and ("\n" .. matTip) or "") .. (hasMissingMats and "\n点击将缺口材料一键加入跨角色购物清单" or "")
			row._onClick = function()
				if isOk then return end
				if e.canSelfEnchant then
					executeAction("open_prof", { profKey = "enchanting" })
				elseif hasMissingMats and not ahOpen and ns.ShoppingList then
					local entries = {}
					for _, mm in ipairs(e.missingMats) do
						entries[#entries + 1] = {
							itemID = mm.itemID,
							name = mm.name,
							qty = mm.missing,
							kind = "enchant",
							slotName = e.slotLabel,
							note = "附魔材料:" .. (e.recShort or e.recName or ""),
						}
					end
					ns.ShoppingList.AddMany(entries, { fillMissing = true })
				elseif hasMissingMats then
					executeAction("ah", { itemID = e.missingMats[1].itemID, itemName = e.missingMats[1].name })
				else
					ns.Navigator.NavigateToAuctioneer("购买附魔材料")
				end
			end
		end
		row:Show()
		y = y + 60
	end

	hideUnusedRows(usedRows)
	return max(68, y + 8)
end

local function renderFoodTab(report, child)
	local T = ns.Theme
	if heroCard then heroCard:Hide() end
	if cartBar then cartBar:Hide() end
	hideUnusedCands(0)
	hideUnusedDungeons(0)
	hideUnusedCart(0)
	setRightHeaderChrome("food")

	local cons = report.consumables or {}
	local ahOpen = ns.PriceEngine and ns.PriceEngine.IsAHOpen()
	local sc = ns.PriceEngine and ns.PriceEngine.GetScanStatus and ns.PriceEngine.GetScanStatus() or {}
	local lo = cons.buffLoadout or { slots = {}, maxCount = 0, activeCount = 0 }

	-- Validate selectedBuffSlot still exists for current character/level/spec
	local activeSlotMeta = nil
	if selectedBuffSlot then
		for _, sl in ipairs(lo.slots or {}) do
			if sl.key == selectedBuffSlot then activeSlotMeta = sl; break end
		end
		if not activeSlotMeta then selectedBuffSlot = nil end
	end

	local ranked = {}
	if selectedBuffSlot and ns.ConsumableAdvisor and ns.ConsumableAdvisor.GetBuffSlotItems then
		ranked = ns.ConsumableAdvisor.GetBuffSlotItems(selectedBuffSlot, report, foodSortMode)
	else
		local srcList = (foodCategory == "elixir" and cons.elixirs)
			or (foodCategory == "weapon" and cons.weapons)
			or (cons.foods or {})
		for i = 1, #srcList do ranked[i] = srcList[i] end
		if ns.ConsumableAdvisor and ns.ConsumableAdvisor.SortEntries then
			ns.ConsumableAdvisor.SortEntries(ranked, foodSortMode)
		end
	end

	local pricedInCat = 0
	for _, it in ipairs(ranked) do
		if it.effectivePrice and it.effectivePrice > 0 then
			pricedInCat = pricedInCat + 1
		end
	end

	local catName = (foodCategory == "elixir" and "药剂/合剂") or (foodCategory == "weapon" and "武器/卷轴") or "有益食物"
	if activeSlotMeta then
		if selectedBuffSlot == "camp_buff" then
			win._rTitle:SetText("筛选增益 · 无限服营火（1小时免费独立BUFF）")
		elseif activeSlotMeta.bop then
			win._rTitle:SetText(string.format("筛选增益 · %s（共 %d 项 · 团本拾绑）", activeSlotMeta.short or "赞扎", #ranked))
		else
			win._rTitle:SetText(string.format("筛选增益 · %s（共 %d 项 · 已扫 %d/%d）",
				activeSlotMeta.name or activeSlotMeta.short or "", #ranked, pricedInCat, #ranked))
		end
	else
		win._rTitle:SetText(string.format("食药增益 · %s全覆盖排行（已扫 %d/%d）", catName, pricedInCat, #ranked))
	end

	local sortLabels = { value = "排序:性价比", power = "排序:最高提升", cheap = "排序:最便宜" }
	win._modeBtn:SetLabel(sortLabels[foodSortMode] or "排序:性价比")
	win._modeBtn:SetScript("OnClick", function()
		if foodSortMode == "value" then foodSortMode = "power"
		elseif foodSortMode == "power" then foodSortMode = "cheap"
		else foodSortMode = "value" end
		MainWindow.Refresh()
	end)
	win._modeBtn:Show()

	-- 1. Populate Pinned Simulated Stackable Buff Bar (Classic 60 / Forever 1.60.1)
	local bbar = ensureFoodBuffBar(win._rightPane)
	local sum = (ns.ConsumableAdvisor and ns.ConsumableAdvisor.SummarizeLoadout)
		and ns.ConsumableAdvisor.SummarizeLoadout(lo, disabledBuffSlots)
		or { enabledCount = 0, maxCount = 0, activeEnabled = 0, statsText = "", totalCost = 0, pricedSlots = 0, missingEntries = {} }

	local slots = lo.slots or {}
	local nSlots = #slots
	if sum.enabledCount < nSlots then
		bbar._title:SetText(string.format("模拟可叠 BUFF 栏（已生效 %d · 勾选 %d / 最多 %d 个）",
			lo.activeCount or 0, sum.enabledCount or 0, nSlots))
	else
		bbar._title:SetText(string.format("模拟可叠 BUFF 栏（已生效 %d / 最多可叠 %d 个）",
			lo.activeCount or 0, nSlots))
	end

	local missN = #(sum.missingEntries or {})
	bbar._addAllBtn:SetLabel(missN > 0 and string.format("补缺入清单(%d)", missN) or "已全齐/在包")
	bbar._addAllBtn:SetScript("OnClick", function()
		if missN > 0 and ns.ShoppingList then
			local added = ns.ShoppingList.AddMany(sum.missingEntries, { fillMissing = true })
			ns.Print(string.format("已将模拟 BUFF 栏中 %d 项缺口食药加入跨角色购物清单。", added))
		else
			ns.Print("当前勾选的食药 BUFF 均已生效或已在背包中！")
		end
	end)

	local iconSz, cellW, gap = 26, 28, 3
	if nSlots == 13 then
		iconSz, cellW, gap = 24, 26, 3
	elseif nSlots == 14 then
		iconSz, cellW, gap = 22, 24, 3
	elseif nSlots >= 15 then
		iconSz, cellW, gap = 21, 23, 2
	end
	local x0 = 10
	for i = 1, 16 do
		local sb = bbar._slotBtns[i]
		local sl = slots[i]
		if sl and i <= 16 then
			sb._slotData = sl
			sb:SetSize(cellW, 40)
			sb._icBox:SetSize(iconSz, iconSz)
			sb:ClearAllPoints()
			sb:SetPoint("TOPLEFT", bbar, "TOPLEFT", x0 + (i - 1) * (cellW + gap), -28)

			local texPath = (sl.key == "camp_buff")
				and "Interface\\Icons\\Spell_Fire_Fire"
				or ns.Compat.GetItemIcon(sl.itemID)
			sb._tex:SetTexture(texPath)

			local isOff = (disabledBuffSlots[sl.key] == true)
			local isSel = (selectedBuffSlot ~= nil and selectedBuffSlot == sl.key)
			if isSel then sb._sel:Show() else sb._sel:Hide() end

			if isOff then
				T.SetBorderColor(sb._icBox, isSel and T.Colors.amberBright or T.Colors.border)
				sb._tex:SetVertexColor(0.35, 0.32, 0.30, 0.55)
				sb._dot:Hide()
				sb._lbl:SetTextColor(T.Unpack(isSel and T.Colors.amberBright or T.Colors.textDim))
			elseif sl.active then
				T.SetBorderColor(sb._icBox, isSel and T.Colors.amberBright or T.Colors.green)
				sb._tex:SetVertexColor(1, 1, 1, 1)
				sb._dot:SetVertexColor(T.Unpack(T.Colors.green))
				sb._dot:Show()
				sb._lbl:SetTextColor(T.Unpack(isSel and T.Colors.amberBright or T.Colors.green))
			elseif sl.status == "bag" then
				T.SetBorderColor(sb._icBox, isSel and T.Colors.amberBright or T.Colors.jade)
				sb._tex:SetVertexColor(1, 1, 1, 1)
				sb._dot:SetVertexColor(T.Unpack(T.Colors.jade))
				sb._dot:Show()
				sb._lbl:SetTextColor(T.Unpack(isSel and T.Colors.amberBright or T.Colors.jade))
			else
				T.SetBorderColor(sb._icBox, isSel and T.Colors.amberBright or T.Colors.amber)
				sb._tex:SetVertexColor(0.86, 0.82, 0.78, 0.92)
				sb._dot:Hide()
				sb._lbl:SetTextColor(T.Unpack(isSel and T.Colors.amberBright or T.Colors.textSub))
			end
			sb._lbl:SetText(sl.short or "")
			sb:Show()
		else
			sb._slotData = nil
			sb:Hide()
		end
	end

	local statPrefix = (sum.enabledCount < nSlots) and "已勾总加成：" or "满Buff总加成："
	bbar._statsLine:SetText(statPrefix .. (sum.statsText or ""))

	if activeSlotMeta then
		bbar._metaLine:SetText(string.format("|cffF2AA61已筛选【%s】|r · 同槽互斥（仅生效1个）· 再点图标看全类",
			activeSlotMeta.short or ""))
	else
		local metaParts = {}
		if (sum.totalCost or 0) > 0 then
			metaParts[#metaParts + 1] = string.format("估价 %s(%d/%d已出价)",
				ns.Compat.FormatMoneyPlain(sum.totalCost), sum.pricedSlots or 0, sum.enabledCount or 0)
		else
			metaParts[#metaParts + 1] = "点上方图标筛选该BUFF备选"
		end
		if lo.canDualWield then
			metaParts[#metaParts + 1] = "双持可涂主副手"
		end
		metaParts[#metaParts + 1] = "右键勾选模拟 · 悬停看互斥"
		bbar._metaLine:SetText(table.concat(metaParts, " | "))
	end

	-- 2. Populate Pinned Category Switch + 1-Click AH Scan Card
	local fcard = ensureFoodHeaderCard(win._rightPane)
	local cats = fcard._cats
	cats.food:SetLabel(string.format("食物(%d)", cons.foodTotal or 0))
	cats.elixir:SetLabel(string.format("药剂(%d)", cons.elixirTotal or 0))
	cats.weapon:SetLabel(string.format("武器/卷轴(%d)", cons.weaponTotal or 0))
	for k, b in pairs(cats) do b:SetActive((selectedBuffSlot == nil) and (k == foodCategory)) end

	if activeSlotMeta and selectedBuffSlot == "camp_buff" then
		fcard._scanBtn:SetLabel("前往「露营睡袋」查看 1 小时营火增益获取与搭建")
		fcard._scanBtn:SetScript("OnClick", function()
			MainWindow.OpenTab("camp")
		end)
	elseif activeSlotMeta and activeSlotMeta.bop then
		fcard._scanBtn:SetLabel("拾取绑定团本增益 · 祖格赞扎/诅咒之地兑换（点击看说明）")
		fcard._scanBtn:SetScript("OnClick", function()
			ns.Print("赞扎之魂（祖尔格拉布声望兑换，+50耐+50精）与诅咒之地药剂（+25力/敏/智/耐）同槽互斥，与全部常规药剂/合剂/食物叠加，拾取绑定无法在拍卖行购买。")
		end)
	elseif ahOpen then
		if sc.running then
			fcard._scanBtn:SetLabel(string.format("正在扫价 (%d/%d · 已出价 %d) · 点击停止", sc.done or 0, sc.total or 0, sc.priced or 0))
			fcard._scanBtn:SetScript("OnClick", function()
				ns.PriceEngine.CancelScan()
				MainWindow.Refresh()
			end)
		elseif activeSlotMeta then
			fcard._scanBtn:SetLabel(string.format("一键扫描【%s】全部备选价格 (%d项 · 自动排性价比)", activeSlotMeta.short or "", #ranked))
			fcard._scanBtn:SetScript("OnClick", function()
				if ns.ConsumableAdvisor and ns.ConsumableAdvisor.StartScanBuffSlot then
					ns.ConsumableAdvisor.StartScanBuffSlot(selectedBuffSlot, report)
				end
			end)
		else
			fcard._scanBtn:SetLabel(string.format("一键扫描全部%s价格 (%d项 · 自动排性价比)", catName, #ranked))
			fcard._scanBtn:SetScript("OnClick", function()
				if ns.AHCompanion and ns.AHCompanion.OpenFood then ns.AHCompanion.OpenFood(foodCategory) end
				if ns.ConsumableAdvisor and ns.ConsumableAdvisor.StartScan then
					ns.ConsumableAdvisor.StartScan(foodCategory)
				end
			end)
		end
	else
		local targetLbl = activeSlotMeta and ("【" .. (activeSlotMeta.short or "") .. "】备选") or ("全部" .. catName)
		fcard._scanBtn:SetLabel(string.format("去拍卖行扫描%s (%d项 · 自动排名)", targetLbl, #ranked))
		fcard._scanBtn:SetScript("OnClick", function()
			ns.Navigator.NavigateToAuctioneer("去拍卖行扫描" .. targetLbl)
		end)
	end

	-- 3. Render Scrollable Ranked Consumable List starting cleanly at y = 0 (zero clipping!)
	local y = 0
	local usedRows = 0
	if activeSlotMeta and selectedBuffSlot == "camp_buff" then
		usedRows = 1
		local row = acquireRow(1, child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
		local isAct = activeSlotMeta.active == true
		T.AddLeftAccentBar(row, isAct and T.Colors.green or T.Colors.jade)
		row._glyph:SetKind(isAct and "check" or "bang")
		row._glyph:SetColor(isAct and T.Colors.green or T.Colors.jade)
		row._glyph:Show()
		row._title:ClearAllPoints()
		row._title:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -8)
		row._title:SetText("【无限服 1 小时营火增益】免费独立 BUFF 位")
		row._sub:SetText(activeSlotMeta.rule or "与全部食物、药剂、合剂、武器油同时叠加")
		row._rightTop:SetText(isAct and "已生效" or "未开启")
		row._rightTop:SetTextColor(T.Unpack(isAct and T.Colors.green or T.Colors.orange))
		row._rightSub:SetText("点此去露营页")
		row._tipTitle = "无限服营火增益（#1229741）"
		row._tipText = (activeSlotMeta.rule or "") .. "\n点击前往「露营睡袋」查看营火工具包、蓝图与专业设施。"
		row._onClick = function() MainWindow.OpenTab("camp") end
		row:Show()
		hideUnusedRows(1)
		return 72
	end
	for idx, item in ipairs(ranked) do
		usedRows = usedRows + 1
		local row = acquireRow(usedRows, child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)

		local isOk = (item.status == "ok")
		local isOut = item.isOutOfStock == true
		local barCol = (item.grade == "S" and T.Colors.amberBright)
			or (item.grade == "A" and T.Colors.jade)
			or (item.grade == "B" and T.Colors.green)
			or (item.grade == "C" and T.Colors.orange)
			or (isOut and T.Colors.red)
			or (item.preferCraft and T.Colors.jade)
			or T.Colors.border
		T.AddLeftAccentBar(row, barCol)
		row._glyph:SetKind(isOk and "check" or (isOut and "minus" or "dot"))
		row._glyph:SetColor(barCol)
		row._glyph:Show()
		row._title:ClearAllPoints()
		row._title:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -8)

		local gradeTag = item.grade and string.format("[%s] ", item.grade) or ""
		local bagTag = (item.bagCount and item.bagCount > 0) and string.format(" (包x%d)", item.bagCount) or ""
		row._title:SetText(string.format("#%d %s【%s】%s", idx, gradeTag, item.name or "", bagTag))
		row._sub:SetText(string.format("%s | %s", item.effect or "", item.costNote or ""))

		if item.bop then
			row._rightTop:SetText("拾取绑定")
			row._rightTop:SetTextColor(T.Unpack(T.Colors.epic))
		elseif item.effectivePrice and item.effectivePrice > 0 then
			local prefix = item.preferCraft and "自烹 " or "AH "
			row._rightTop:SetText(prefix .. ns.Compat.FormatMoneyPlain(item.effectivePrice))
			row._rightTop:SetTextColor(T.Unpack(item.grade == "C" and T.Colors.orange or T.Colors.green))
		elseif isOut then
			row._rightTop:SetText("当前无货")
			row._rightTop:SetTextColor(T.Unpack(T.Colors.red))
		else
			row._rightTop:SetText("待扫价")
			row._rightTop:SetTextColor(T.Unpack(T.Colors.textDim))
		end

		local buyQty = item.defaultBuyQty or 10
		local queued = (not item.preferCraft and not item.bop and ns.ShoppingList and ns.ShoppingList.IsQueued(item.itemID, ns.Compat.GetPlayerName()))
		row._rightSub:SetText(item.bop and "赞扎/诅咒兑换" or (item.preferCraft and "自制更省" or (ahOpen and "去搜拍卖行" or (queued and "已在清单" or ("加清单 x" .. tostring(buyQty))))))
		row._itemID = item.itemID
		row._itemName = item.name
		row._qty = buyQty
		row._tipTitle = string.format("#%d %s (%s · 需%d级)", idx, item.name or "", item.category or "食药", item.reqLv or 1)
		row._tipText = (item.effect or "") .. "\n" .. (item.costNote or "")
			.. (item.bop and "\n拾取绑定团本增益，不可拍卖行购买" or (item.grade and ("\n性价比评级：" .. item.grade .. " 级（结合属性提升与实时价格）") or "\n在拍卖行点击「一键扫描」即可自动排出性价比"))
			.. "\n左键：" .. (item.bop and "在聊天框输出兑换说明" or (ahOpen and "立即在拍卖行搜索该物品" or (item.preferCraft and "打开专业自制" or ("加入跨角色购物清单 x" .. tostring(buyQty)))))
			.. " | 右键：" .. (ahOpen and "拍卖行直搜 / Shift+右键复制" or "弹窗复制名称")
		row._onClick = function()
			if item.bop then
				ns.Print(string.format("【%s】%s（%s）", item.name or "", item.effect or "", item.costNote or "拾取绑定"))
			elseif ahOpen then
				executeAction("ah", item)
			elseif item.preferCraft and item.profKey then
				executeAction("open_prof", item)
			elseif ns.ShoppingList and item.itemID then
				if ns.ShoppingList.IsQueued(item.itemID, ns.Compat.GetPlayerName()) then
					MainWindow.OpenTab("cart")
				else
					ns.ShoppingList.Add({
						itemID = item.itemID,
						name = item.name,
						qty = buyQty,
						kind = "food",
						slotName = item.category,
						note = item.shortEffect or item.category or "战斗补给",
					})
					MainWindow.Refresh()
				end
			else
				executeAction("ah", item)
			end
		end
		row:Show()
		y = y + 60
	end

	hideUnusedRows(usedRows)
	return max(120, y + 8)
end

local function renderCampTab(report, child)
	local T = ns.Theme
	if heroCard then heroCard:Hide() end
	if cartBar then cartBar:Hide() end
	hideUnusedCands(0)
	hideUnusedDungeons(0)
	hideUnusedCart(0)
	setRightHeaderChrome(false)

	local camp = report.camp or { items = {}, doneCount = 0, totalCount = 0 }
	win._rTitle:SetText(string.format("无限服露营 / 睡袋 / 营火体检（已获 %d / %d）",
		camp.doneCount or 0, camp.totalCount or 0))
	win._modeBtn:Hide()

	local y = 0
	local usedRows = 0
	for _, c in ipairs(camp.items or {}) do
		usedRows = usedRows + 1
		local row = acquireRow(usedRows, child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)

		local barCol = c.owned and T.Colors.green or (c.highPriority and T.Colors.jade or T.Colors.amber)
		T.AddLeftAccentBar(row, barCol)
		row._glyph:SetKind(c.owned and "check" or "bang")
		row._glyph:SetColor(barCol)
		row._glyph:Show()
		row._title:ClearAllPoints()
		row._title:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -8)
		row._title:SetText(c.name or "")
		row._sub:SetText(c.note or c.statusText or "")
		row._rightTop:SetText(c.owned and "已拥有" or (c.actionLabel or "去获取"))
		row._rightTop:SetTextColor(T.Unpack(c.owned and T.Colors.green or barCol))
		row._rightSub:SetText(c.statusText or "")
		row._tipTitle = c.name
		row._tipText = c.note or ""
		row._onClick = function()
			if c.owned then return end
			executeAction(c.actionKind, c)
		end
		row:Show()
		y = y + 60
	end

	hideUnusedRows(usedRows)
	return max(68, y + 8)
end

---------------------------------------------------------------------------
-- Public Window API
---------------------------------------------------------------------------

function MainWindow.SelectSlot(slotID)
	selectedSlotID = slotID
	expandedItemID = nil
	viewOverview = false
	if searchQuery ~= "" then
		searchQuery = ""
		if win and win._searchBox then
			win._searchBox:SetText("")
			if win._searchBox.ClearFocus then win._searchBox:ClearFocus() end
		end
		if win and win._searchHint then win._searchHint:Show() end
		if win and win._clearSearchBtn then win._clearSearchBtn:Hide() end
	end
	local db = ns.GetDB()
	if db.ui.activeTab ~= "gear" and db.ui.activeTab ~= "enchant" then
		db.ui.activeTab = "gear"
	end
	MainWindow.Refresh()
end

function MainWindow.SetSearchQuery(query, focusIfEmpty)
	createWindow()
	local q = (query or ""):gsub("^%s+", ""):gsub("%s+$", "")
	searchQuery = q
	expandedItemID = nil
	ns.GetDB().ui.activeTab = "gear"
	viewOverview = false
	if win and win._searchBox then
		win._searchBox:SetText(q)
		if q == "" and focusIfEmpty and win._searchBox.SetFocus then
			win._searchBox:SetFocus()
		end
	end
	if win and win._searchHint then
		if q == "" then win._searchHint:Show() else win._searchHint:Hide() end
	end
	if win and win._clearSearchBtn then
		if q == "" then win._clearSearchBtn:Hide() else win._clearSearchBtn:Show() end
	end
	MainWindow.Show()
end

function MainWindow.ClearSearch()
	searchQuery = ""
	expandedItemID = nil
	if win and win._searchBox then
		win._searchBox:SetText("")
		if win._searchBox.ClearFocus then win._searchBox:ClearFocus() end
	end
	if win and win._searchHint then win._searchHint:Show() end
	if win and win._clearSearchBtn then win._clearSearchBtn:Hide() end
	if win and win._searchWrap then ns.Theme.SetBorderColor(win._searchWrap, ns.Theme.Colors.border) end
	MainWindow.Refresh()
end

function MainWindow.GetSearchQuery()
	return searchQuery
end

function MainWindow.SetSearchOnlyUsable(flag)
	searchOnlyUsable = (flag == true)
	MainWindow.Refresh()
end

function MainWindow.SetSearchOnlyUpgrades(flag)
	searchOnlyUpgrades = (flag == true)
	MainWindow.Refresh()
end

function MainWindow.SetSourceFilter(filterKey)
	sourceFilter = filterKey or "all"
	expandedItemID = nil
	MainWindow.Refresh()
end

function MainWindow.SetIncludeEndgame(flag)
	includeEndgame = (flag ~= false)
	expandedItemID = nil
	MainWindow.Refresh()
end

function MainWindow.GetRouteMode()
	return routeMode
end

function MainWindow.SetRouteMode(mode)
	if mode == "quest" or mode == "ah" or mode == "dungeon" then
		routeMode = mode
		expandedRouteItemID = nil
	end
	MainWindow.Refresh()
end

function MainWindow.SetFoodCategory(cat)
	if cat == "food" or cat == "elixir" or cat == "weapon" then
		selectedBuffSlot = nil
		foodCategory = cat
		MainWindow.Refresh()
	end
end

function MainWindow.SelectBuffSimSlot(slotKey)
	if not slotKey or selectedBuffSlot == slotKey then
		selectedBuffSlot = nil
		foodSortMode = "value"
	else
		selectedBuffSlot = slotKey
		foodSortMode = "power"
	end
	MainWindow.Refresh()
end

function MainWindow.GetSelectedBuffSlot()
	return selectedBuffSlot
end

function MainWindow.SetFoodSortMode(sm)
	if sm == "value" or sm == "power" or sm == "cheap" then
		foodSortMode = sm
		MainWindow.Refresh()
	end
end

function MainWindow.ToggleBuffSimSlot(slotKey)
	if not slotKey then return end
	if disabledBuffSlots[slotKey] then
		disabledBuffSlots[slotKey] = nil
	else
		disabledBuffSlots[slotKey] = true
	end
	MainWindow.Refresh()
end

function MainWindow.ResetBuffSim()
	disabledBuffSlots = {}
	MainWindow.Refresh()
end

function MainWindow.GetDisabledBuffSlots()
	return disabledBuffSlots
end

function MainWindow.Refresh()
	createWindow()
	if not win then return end
	local db = ns.GetDB()
	local T = ns.Theme
	local report = ns.UpgradeAggregator.GetReport()
	local snap = report.snapshot

	if not selectedSlotID then
		selectedSlotID = report.bestSlotID or 16
	end

	if win._pagePrev then win._pagePrev:Hide(); win._pageNext:Hide() end
	if searchQuery == "" then searchOffset, lastSearchKey = 0, nil end
	-- Header nav toggle & cart count badge
	local navOn = ns.Navigator and ns.Navigator.IsNavActive()
	win._navBtn:SetLabel(navOn and "停止导航" or "开启导航")
	win._navBtn:SetActive(navOn)

	local cartCnt = ns.ShoppingList and ns.ShoppingList.GetPendingCount and ns.ShoppingList.GetPendingCount() or 0
	if win._cartBtn then
		win._cartBtn:SetLabel(cartCnt > 0 and ("清单(" .. tostring(cartCnt) .. ")") or "购物清单")
	end

	-- Character Status Header
	win._charTitle:SetText(string.format("Lv.%d %s%s · %s",
		snap.level or 1, snap.race or "", snap.className or "战士", snap.name or "冒险者"))
	win._charSub:SetText(string.format("钱包 %s · %d 项高价值提升",
		snap.moneyKnown == false and "待确认" or ns.Compat.FormatMoneyPlain(snap.money or 0), report.totalHighValue or 0))
	win._specBtn:SetLabel(snap.specAmbiguous and "猫/熊待确认" or (snap.spec and snap.spec.name) or "默认专精")
	local _, bMode = ns.GetBudgetRatio()
	win._budgetBtn:SetLabel("预算" .. tostring(floor((bMode.ratio or 0.4) * 100)) .. "%")

	local activeTab = db.ui.activeTab or "gear"
	if activeTab == "dungeon" then activeTab = "routes"; routeMode = "dungeon" end
	for k, tb in pairs(tabButtons) do tb:SetActive(k == activeTab) end

	-- Sync global search scope toggle & clear button state
	if win._searchScopeBtn then
		win._searchScopeBtn:SetLabel(searchOnlyUsable and "仅本职业" or "全职业")
		win._searchScopeBtn:SetActive(searchOnlyUsable)
	end
	if win._searchHint and win._clearSearchBtn then
		if searchQuery ~= "" then
			win._searchHint:Hide()
			win._clearSearchBtn:Show()
		else
			win._searchHint:Show()
			win._clearSearchBtn:Hide()
		end
	end

	-- Refresh Left Paperdoll Panel (highlights enchant mode when on Enchant tab)
	if ns.PaperdollPanel then
		ns.PaperdollPanel.Refresh(report, (not viewOverview and searchQuery == "") and selectedSlotID or nil, activeTab)
	end

	-- Render Right Pane
	local contentH = 120
	if activeTab == "routes" then
		if routeMode == "quest" then
			contentH = renderQuestRouteTab(report, win._child)
		elseif routeMode == "ah" then
			contentH = renderAHRouteTab(report, win._child)
		elseif routeMode == "bis" then
			contentH = renderBisRouteTab(report, win._child)
		else
			contentH = renderDungeonTab(report, win._child)
		end
	elseif activeTab == "cart" then
		contentH = renderCartTab(report, win._child)
	elseif activeTab == "enchant" then
		contentH = renderEnchantTab(report, win._child)
	elseif activeTab == "food" then
		contentH = renderFoodTab(report, win._child)
	elseif activeTab == "camp" then
		contentH = renderCampTab(report, win._child)
	elseif searchQuery ~= "" then
		contentH = renderSearchBrowser(report, win._child)
	elseif viewOverview then
		contentH = renderOverviewTab(report, win._child)
	else
		contentH = renderSlotBrowser(report, win._child)
	end
	local key = table.concat({
		activeTab, routeMode, tostring(selectedSlotID), tostring(viewOverview), searchQuery,
		sourceFilter, tostring(searchOffset), tostring(searchOnlyUsable), tostring(searchOnlyUpgrades),
		tostring(bisLevelOverride), tostring(bisOnlyMissing), tostring(questGroupByZone),
		foodCategory, selectedBuffSlot or "", foodSortMode, tostring(dungeonShowAll),
	}, "|")
	win._scroll:SetContentHeight(contentH, key ~= lastViewKey)
	lastViewKey = key

	if win._scaleBtn then
		local curScale = ns.GetUIScale and ns.GetUIScale() or 1.0
		win._scaleBtn:SetLabel(string.format("缩放 %d%%", math.floor(curScale * 100 + 0.5)))
	end
	if navOn then
		local wp = ns.Navigator.GetActiveTarget()
		win._footLeft:SetText("正在导航：" .. (wp and wp.title or "目标点"))
		win._footLeft:SetTextColor(T.Unpack(T.Colors.jade))
	else
		local autoProf = ns.StatScorer and ns.StatScorer.GetAutoProfile and ns.StatScorer.GetAutoProfile(snap)
		win._footLeft:SetText((autoProf and autoProf.summary) or "默认待机不弹箭头 · 点左侧孔位查看备选")
		win._footLeft:SetTextColor(T.Unpack(T.Colors.textSub))
	end
end

function MainWindow.Show()
	createWindow()
	if not win then return end
	ns.GetDB().ui.shown = true
	win:Show()
	if win.Raise then win:Raise() end
	MainWindow.Refresh()
	if ns.HintBanner and ns.HintBanner.Refresh then ns.HintBanner.Refresh() end
end

function MainWindow.Hide()
	if not win then return end
	ns.GetDB().ui.shown = false
	if specMenu then specMenu:Hide() end
	if copyPopup then copyPopup:Hide() end
	if win._searchBox and win._searchBox.ClearFocus then win._searchBox:ClearFocus() end
	win:Hide()
	if ns.HintBanner and ns.HintBanner.Refresh then ns.HintBanner.Refresh() end
end

function MainWindow.Toggle()
	createWindow()
	if not win then return end
	if win:IsShown() then MainWindow.Hide() else MainWindow.Show() end
end

function MainWindow.OpenTab(tabKey)
	if win and win._searchBox and win._searchBox.ClearFocus then win._searchBox:ClearFocus() end
	if tabKey ~= "gear" and searchQuery ~= "" then
		searchQuery = ""
		if win and win._searchBox then win._searchBox:SetText("") end
	end
	if tabKey == "dungeon" then
		routeMode = "dungeon"
		ns.GetDB().ui.activeTab = "routes"
	elseif tabKey == "quest" then
		routeMode = "quest"
		ns.GetDB().ui.activeTab = "routes"
	elseif tabKey == "ah" then
		routeMode = "ah"
		ns.GetDB().ui.activeTab = "routes"
	elseif tabKey == "bis" then
		routeMode = "bis"
		ns.GetDB().ui.activeTab = "routes"
	else
		ns.GetDB().ui.activeTab = tabKey or "gear"
	end
	if tabKey == "gear" then viewOverview = false end
	MainWindow.Show()
end

function MainWindow.SetBisLevel(lv)
	if lv == 20 or lv == 30 or lv == 40 or lv == 50 or lv == 60 then
		bisLevelOverride = lv
		expandedBisSlotID = nil
		MainWindow.Refresh()
	end
end

function MainWindow.GetBisLevel()
	return bisLevelOverride
end

function MainWindow.ToggleBisOnlyMissing()
	bisOnlyMissing = not bisOnlyMissing
	expandedBisSlotID = nil
	MainWindow.Refresh()
end

function MainWindow.OpenBis(lv)
	if lv == nil or lv == 20 or lv == 30 or lv == 40 or lv == 50 or lv == 60 then
		bisLevelOverride = lv
	end
	expandedBisSlotID = nil
	MainWindow.OpenTab("bis")
end

ns.On("ADDON_READY", createWindow)
ns.On("AUDIT_UPDATED", function()
	if win and win:IsShown() then MainWindow.Refresh() end
end)
ns.On("NAV_CHANGED", function()
	if win and win:IsShown() then MainWindow.Refresh() end
end)
ns.On("SHOPPING_LIST_UPDATED", function()
	if win and win:IsShown() then MainWindow.Refresh() end
end)
local function refreshCart()
	if win and win:IsShown() and ns.GetDB().ui.activeTab == "cart" then MainWindow.Refresh() end
end
ns.On("AH_PURCHASE_STATE", refreshCart)
ns.On("AH_SEARCH_STATE", refreshCart)
ns.RegisterEvent("AUCTION_HOUSE_SHOW", refreshCart)
ns.RegisterEvent("AUCTION_HOUSE_CLOSED", refreshCart)
ns.On("BUFFS_UPDATED", function()
	if not win or not win:IsShown() then return end
	local tab = ns.GetDB().ui.activeTab
	if tab == "food" or tab == "camp" or (tab == "gear" and viewOverview) then MainWindow.Refresh() end
end)
ns.On("SCAN_PROGRESS", function(sc)
	if not (win and win:IsShown() and ns.GetDB().ui.activeTab == "food" and foodHeaderCard) then return end
	if sc and sc.running then
		foodHeaderCard._scanBtn:SetLabel(string.format("正在扫价 (%d/%d · 已出价 %d) · 点击停止", sc.done or 0, sc.total or 0, sc.priced or 0))
		foodHeaderCard._scanBtn:SetScript("OnClick", ns.PriceEngine.CancelScan)
	else
		MainWindow.Refresh()
	end
end)
ns.On("UI_SCALE_CHANGED", function(scale)
	local s = scale or (ns.GetUIScale and ns.GetUIScale()) or 1.0
	if win then
		win:SetScale(s)
		if win._scaleBtn then
			win._scaleBtn:SetLabel(string.format("缩放 %d%%", math.floor(s * 100 + 0.5)))
		end
	end
	if copyPopup then copyPopup:SetScale(s) end
end)
