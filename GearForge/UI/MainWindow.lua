-- GearForge UI/MainWindow.lua
-- Original Obsidian Forge Dual-Domain Dual-Pane Workbench (748x578) — Pure Gear Focus (装备工坊):
--   * Top Bar: [ PVE | PVP ] Segmented Switcher + Contextual Tabs + Account Cart
--   * PVE Domain (4 tabs):
--       - 装备升级: 17-Slot Paperdoll + 3D Model + Global 8,600+ Item Search + Per-Slot Upgrades
--       - BiS搭配: Independent 20/30/40/50/60级 PVE BiS Paperdoll & 3D Full-Set Try-On
--       - PVE套装: Hyjal T1 / Classic Raids / T0-T0.5 / Leveling Sets + Paperdoll Set Mode & Live Bonuses
--       - 获取路线: 3-Way Acquisition Planner (做任务 / 用钱买 / 下副本)
--   * PVP Domain (3 tabs):
--       - PVP BiS: Independent 19/29/39/49级 Twink BG & Lv.60 PVP BiS Paperdoll & 3D Full-Set Try-On
--       - PVP套装: R12-13 Epic / R7-10 Blue / BG Sets (auto-matched to faction, incl. Alliance Shaman & Horde Paladin)
--       - 军衔战场: R1-R14 Honor Rank Roadmap + 4 Battlegrounds (暗矛群岛 / 阿拉希 / 战歌 / 奥山)

local _, ns = ...

local MainWindow = {}
ns.MainWindow = MainWindow

local ipairs, pairs, max, floor, pcall = ipairs, pairs, math.max, math.floor, pcall

local win
local domainButtons = {}
local tabButtons = {}
local filterButtons = {}
local rowPool = {}
local candPool = {}
local dungPool = {}
local cartPool = {}
local bisPool = {}
local setPool = {}
local rankPool = {}
local cartBar
local ahSummaryCard
local bisHeaderCard
local heroCard
local specMenu
local copyPopup

local selectedSlotID = nil     -- Currently selected Paperdoll slotID (shared across 装备升级 & BiS搭配 & PVP BiS)
local viewOverview = false     -- false = Per-Slot Candidate Browser, true = Cross-Slot Overview
local sourceFilter = "all"     -- "all" | "quest" | "ah" | "dungeon" | "raid"
local includeUpcoming = true   -- Show Lv+1..Lv+5 upcoming preview gear
local includeEndgame = false   -- Default OFF (pure Pre-Raid today! Toggle on to preview Dec 10 P1 Onyxia)
local searchQuery = ""         -- Non-empty = Global All-Item Search across entire gear DB
local searchOnlyUsable = false -- false = 全职业, true = 仅本职业
local searchOnlyUpgrades = false -- false = 全部匹配, true = 仅看有提升
local searchDebounceVer = 0
local expandedItemID = nil     -- Accordion: itemID whose Acquisition Route drawer is currently expanded
local expandedDungeonKey = nil -- Accordion: dungeon key expanded in 下副本 view
local expandedZoneKey = nil    -- Accordion: quest zone key expanded in 做任务(按地区) view
local expandedRouteItemID = nil -- Accordion: itemID expanded in 用钱买 / 做任务(排行) view
local bisLevelOverride = nil   -- nil = auto PickDefaultLevel(playerLv) | 20 | 30 | 40 | 50 | 60
local dungeonShowAll = false   -- false = level-appropriate / Lv.60 endgame; true = all 5-man dungeons
local routeMode = "quest"      -- "quest" (做任务) | "ah" (用钱买) | "dungeon" (下副本)
local questGroupByZone = true  -- true = group quests by starting map/zone; false = flat gain rank

-- Grouped PVE/PVP Dual-Domain UI State (keeps Lua 5.1 local count well below 200!)
local extState = {
	lastPveTab = "gear",
	lastPvpTab = "pvp_bis",
	pvpBisLevelOverride = nil,  -- nil = auto | 19 | 29 | 39 | 49 | 60
	pveSetCat = "all",          -- "all" | "hyjal" | "raid" | "dungeon" | "leveling"
	pvpSetCat = "all",          -- "all" | "epic" | "blue" | "bg"
	setsOnlyMyClass = true,
	pvpSetsOnlyMyFaction = true,
	selectedPveSetID = nil,
	selectedPvpSetID = nil,
	rankMode = "ranks",         -- "ranks" | "spear" | "ab" | "wsg" | "av"
	rankOnlyMyClass = true,
	expandedRankNum = 14,
}

local PVE_TABS = {
	{ key = "gear",     label = "当前换装", desc = "按17个部位对比当前装备，筛选任务/副本/装绑升级" },
	{ key = "bis",      label = "PVE BiS",  desc = "20-60级团本前全专精BiS搭配，左侧3D整套试穿" },
	{ key = "pve_sets", label = "PVE套装",  desc = "地下城T0/T0.5、练级套与12月10日海加尔T1图鉴" },
	{ key = "routes",   label = "刷本/任务", desc = "按做任务 / 用钱买 / 下5人本三路汇总最高提升" },
}

local PVP_TABS = {
	{ key = "pvp_bis",  label = "PVP BiS",  desc = "19/29/39/49小号战场与60级满级PVP 3D配装" },
	{ key = "pvp_sets", label = "PVP套装",  desc = "R12-13紫装、R7-10蓝装与战场套（含联盟萨满/部落骑士）" },
	{ key = "pvp_rank", label = "军衔战场", desc = "R1-R14荣誉军衔进度与暗矛/阿拉希/战歌/奥山声望" },
}

local TAB_SUBTITLES = {
	gear     = "点左侧孔位换部位 · 右键装备卡直搜拍卖行/复制名",
	overview = "跨17个部位汇总里程碑神装与最高性价比升级",
	search   = "跨全库当前可获取装备模糊检索 · 点清空返回孔位",
	bis      = "左侧默认摆满最优BiS · 点任意孔位从右栏选配换装",
	pve_sets = "点套装高亮左侧槽位并3D整套试穿 · 绿字为已激活加成",
	routes   = "三路一眼看清去哪做任务、买装绑或刷5人本最划算",
	pvp_bis  = "支持19/29/39/49小号战场与60级PVP · 点孔位选配试穿",
	pvp_sets = "自动匹配本阵营军衔与战场套装 · 含联盟萨满/部落骑士",
	pvp_rank = "查看R1-R14荣誉周数与四大战场声望可穿装备",
	cart     = "大号加清单 · 换小号开拍卖行一键连点买齐",
}

local PVE_SET_CATS = {
	{ key = "all",      label = "全部",           w = 50 },
	{ key = "dungeon",  label = "地下城",         w = 64 },
	{ key = "leveling", label = "练级套",         w = 64 },
	{ key = "hyjal",    label = "海加尔T1(12/10)", w = 114 },
}

local PVP_SET_CATS = {
	{ key = "all",  label = "全部",       w = 48 },
	{ key = "epic", label = "R12-13紫装", w = 82 },
	{ key = "blue", label = "R7-10蓝装",  w = 76 },
	{ key = "bg",   label = "战场套",     w = 58 },
}

local RANK_MODES = {
	{ key = "ranks", label = "R1-14军衔", w = 78 },
	{ key = "spear", label = "暗矛群岛",  w = 74 },
	{ key = "ab",    label = "阿拉希",    w = 60 },
	{ key = "wsg",   label = "战歌",      w = 52 },
	{ key = "av",    label = "奥山",      w = 52 },
}

local function domainForTab(tabKey)
	if tabKey == "pvp_bis" or tabKey == "pvp_sets" or tabKey == "pvp_rank" then
		return "pvp"
	end
	return "pve"
end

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

local function printLocationInfo(data)
	local loc = data and data.location
	if loc then
		local coordStr = (loc.x and loc.y and (loc.x > 0 or loc.y > 0))
			and string.format(" (%.1f, %.1f)", loc.x, loc.y) or ""
		local sub = loc.subtitle or loc.zoneName or ""
		ns.Print(string.format("【坐标】%s · %s%s", loc.title or (data.itemName or data.name or "目标"), sub, coordStr))
	elseif data then
		ns.Print(string.format("【获取】%s%s", data.itemName or data.name or "装备",
			(data.routeSummary and (" · " .. data.routeSummary)) or (data.note and (" · " .. data.note)) or ""))
	end
end

local function executeAction(actionKind, data)
	if actionKind == "info" then
		printLocationInfo(data)
	elseif actionKind == "ah" then
		local name = data and (data.itemName or data.name)
		if ns.PriceEngine and ns.PriceEngine.IsAHOpen() and data and data.itemID then
			ns.PriceEngine.SearchItemInAH(data.itemID, name)
		elseif name and name ~= "" and MainWindow.ShowCopyPopup then
			MainWindow.ShowCopyPopup(name, data and data.itemID)
		else
			ns.Print("请先打开拍卖行再搜索，或右键装备卡复制名称。")
		end
	elseif actionKind == "open_prof" and data and data.profKey then
		if not ns.Compat.OpenProfession(data.profKey) then
			ns.Print("请先学习或手动打开对应专业窗口。")
		end
	elseif actionKind == "tab_quest" then
		MainWindow.OpenTab("quest")
	elseif actionKind == "tab_ah" then
		MainWindow.OpenTab("ah")
	elseif actionKind == "tab_bis" then
		MainWindow.OpenTab("bis")
	elseif actionKind == "tab_dungeon" then
		MainWindow.OpenTab("dungeon")
	elseif actionKind == "tab_cart" then
		MainWindow.OpenTab("cart")
	elseif actionKind == "tip" and data and data.note then
		ns.Print(data.note)
	end
end

local function printQuestChain(c)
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

		local ctaBtn = T.CreatePrimaryButton(drawer, 240, 24, "打印接取坐标")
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

local function hideUnusedSets(used)
	for i = used + 1, #setPool do setPool[i]:Hide() end
end

local function hideUnusedRanks(used)
	for i = used + 1, #rankPool do rankPool[i]:Hide() end
end

---------------------------------------------------------------------------
-- Pooled Gear Set Card (PVE套装 & PVP套装) + Pooled Rank/BG Card (军衔战场)
---------------------------------------------------------------------------

local MAX_SET_BONUS_LINES = 5
local MAX_SET_PIECE_ROWS = 9

local function acquireSetCard(idx, parent)
	local card = setPool[idx]
	if not card then
		local T = ns.Theme
		card = CreateFrame("Button", nil, parent)
		card:SetSize(386, 58)
		card:RegisterForClicks("LeftButtonUp")
		T.StylePanel(card, T.Colors.bgSubCard, T.Colors.border, { accentBar = true, accentColor = T.Colors.epic })

		local title = T.CreateFontString(card, 12, T.Colors.text, "LEFT")
		title:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -8)
		title:SetWidth(274)
		title:SetWordWrap(false)
		card._title = title

		local progTxt = T.CreateFontString(card, 11, T.Colors.amberBright, "RIGHT")
		progTxt:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -8)
		progTxt:SetWidth(94)
		progTxt:SetWordWrap(false)
		card._progTxt = progTxt

		local sub = T.CreateFontString(card, 10, T.Colors.textSub, "LEFT")
		sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
		sub:SetWidth(362)
		sub:SetWordWrap(false)
		card._sub = sub

		-- Expanded drawer: Set Bonuses (green active vs dim locked) + Piece Rows + TryOn/Print CTAs
		local drawer = CreateFrame("Frame", nil, card)
		drawer:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -54)
		drawer:SetWidth(366)
		T.StylePanel(drawer, T.Colors.bgInset, T.Colors.divider)

		drawer._bonusLines = {}
		for i = 1, MAX_SET_BONUS_LINES do
			local bl = T.CreateFontString(drawer, 10, T.Colors.textDim, "LEFT")
			bl:SetWidth(350)
			bl:SetWordWrap(false)
			bl:Hide()
			drawer._bonusLines[i] = bl
		end

		local sep = T.CreateDivider(drawer)
		sep:SetWidth(350)
		drawer._sep = sep

		drawer._pieceRows = {}
		for i = 1, MAX_SET_PIECE_ROWS do
			local pr = CreateFrame("Button", nil, drawer)
			pr:SetSize(350, 22)
			pr:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			local pBg = pr:CreateTexture(nil, "BACKGROUND")
			pBg:SetAllPoints(pr)
			pBg:SetTexture(T.WHITE)
			pBg:SetVertexColor(0.14, 0.12, 0.11, 0.55)
			pBg:Hide()
			pr._bg = pBg

			local pLeft = T.CreateFontString(pr, 10, T.Colors.text, "LEFT")
			pLeft:SetPoint("LEFT", pr, "LEFT", 4, 0)
			pLeft:SetWidth(274)
			pLeft:SetWordWrap(false)
			pr._left = pLeft

			local pRight = T.CreateFontString(pr, 10, T.Colors.amberBright, "RIGHT")
			pRight:SetPoint("RIGHT", pr, "RIGHT", -4, 0)
			pRight:SetWidth(70)
			pRight:SetWordWrap(false)
			pr._right = pRight

			pr:SetScript("OnEnter", function(self)
				self._bg:Show()
				if GameTooltip and self._itemID then
					GameTooltip:SetOwner(self, "ANCHOR_LEFT")
					if GameTooltip.SetItemByID then
						pcall(GameTooltip.SetItemByID, GameTooltip, self._itemID)
					elseif GameTooltip.SetHyperlink then
						pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. tostring(self._itemID))
					end
					if GameTooltip.AddLine then
						GameTooltip:AddLine(" ")
						GameTooltip:AddLine("左键：在左侧 3D 试穿该部件 | 右键：搜拍卖行 / 复制名称", 0.26, 0.83, 0.77, true)
					end
					GameTooltip:Show()
				end
			end)
			pr:SetScript("OnLeave", function(self)
				self._bg:Hide()
				if GameTooltip then GameTooltip:Hide() end
			end)
			pr:SetScript("OnClick", function(self, btn)
				if btn == "RightButton" then
					handleItemRightClick(self._itemID, self._itemName, 1)
				elseif self._itemID and ns.PaperdollPanel then
					ns.PaperdollPanel.TryOn(self._itemID, self._itemName)
				end
			end)
			pr:Hide()
			drawer._pieceRows[i] = pr
		end

		local trySetBtn = T.CreatePrimaryButton(drawer, 198, 22, "3D 试穿整套")
		trySetBtn:SetPoint("BOTTOMLEFT", drawer, "BOTTOMLEFT", 8, 8)
		drawer._trySetBtn = trySetBtn

		local printBtn = T.CreateGhostButton(drawer, 144, 22, "打印套装清单", T.Colors.jade, true)
		printBtn:SetPoint("LEFT", trySetBtn, "RIGHT", 8, 0)
		drawer._printBtn = printBtn

		drawer:Hide()
		card._drawer = drawer

		card:SetScript("OnEnter", function(self)
			if not self._expanded then self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgHover)) end
		end)
		card:SetScript("OnLeave", function(self)
			self._gfBg:SetVertexColor(T.Unpack(self._expanded and T.Colors.bgCard or T.Colors.bgSubCard))
		end)

		setPool[idx] = card
	end
	card:SetParent(parent)
	return card
end

local MAX_RANK_ITEM_ROWS = 10

local function acquireRankCard(idx, parent)
	local card = rankPool[idx]
	if not card then
		local T = ns.Theme
		card = CreateFrame("Button", nil, parent)
		card:SetSize(386, 52)
		card:RegisterForClicks("LeftButtonUp")
		T.StylePanel(card, T.Colors.bgSubCard, T.Colors.border, { accentBar = true, accentColor = T.Colors.amber })

		local title = T.CreateFontString(card, 12, T.Colors.text, "LEFT")
		title:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -7)
		title:SetWidth(232)
		title:SetWordWrap(false)
		card._title = title

		local metaTxt = T.CreateFontString(card, 10, T.Colors.amberBright, "RIGHT")
		metaTxt:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -8)
		metaTxt:SetWidth(134)
		metaTxt:SetWordWrap(false)
		card._metaTxt = metaTxt

		local sub = T.CreateFontString(card, 10, T.Colors.textSub, "LEFT")
		sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
		sub:SetWidth(362)
		sub:SetWordWrap(false)
		card._sub = sub

		local drawer = CreateFrame("Frame", nil, card)
		drawer:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -48)
		drawer:SetWidth(366)
		T.StylePanel(drawer, T.Colors.bgInset, T.Colors.divider)

		drawer._itemRows = {}
		for i = 1, MAX_RANK_ITEM_ROWS do
			local ir = CreateFrame("Button", nil, drawer)
			ir:SetSize(350, 22)
			ir:SetPoint("TOPLEFT", drawer, "TOPLEFT", 8, -6 - (i - 1) * 22)
			ir:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			local iBg = ir:CreateTexture(nil, "BACKGROUND")
			iBg:SetAllPoints(ir)
			iBg:SetTexture(T.WHITE)
			iBg:SetVertexColor(0.14, 0.12, 0.11, 0.55)
			iBg:Hide()
			ir._bg = iBg

			local iLeft = T.CreateFontString(ir, 10, T.Colors.text, "LEFT")
			iLeft:SetPoint("LEFT", ir, "LEFT", 4, 0)
			iLeft:SetWidth(246)
			iLeft:SetWordWrap(false)
			ir._left = iLeft

			local iRight = T.CreateFontString(ir, 10, T.Colors.jade, "RIGHT")
			iRight:SetPoint("RIGHT", ir, "RIGHT", -4, 0)
			iRight:SetWidth(96)
			iRight:SetWordWrap(false)
			ir._right = iRight

			ir:SetScript("OnEnter", function(self)
				self._bg:Show()
				if GameTooltip and self._itemID then
					GameTooltip:SetOwner(self, "ANCHOR_LEFT")
					if GameTooltip.SetItemByID then
						pcall(GameTooltip.SetItemByID, GameTooltip, self._itemID)
					elseif GameTooltip.SetHyperlink then
						pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. tostring(self._itemID))
					end
					if GameTooltip.AddLine then
						GameTooltip:AddLine(" ")
						GameTooltip:AddLine("左键：左侧 3D 试穿 | 右键：搜拍卖行 / 复制名称", 0.26, 0.83, 0.77, true)
					end
					GameTooltip:Show()
				end
			end)
			ir:SetScript("OnLeave", function(self)
				self._bg:Hide()
				if GameTooltip then GameTooltip:Hide() end
			end)
			ir:SetScript("OnClick", function(self, btn)
				if btn == "RightButton" then
					handleItemRightClick(self._itemID, self._itemName, 1)
				elseif self._itemID and ns.PaperdollPanel then
					ns.PaperdollPanel.TryOn(self._itemID, self._itemName)
				end
			end)
			ir:Hide()
			drawer._itemRows[i] = ir
		end
		drawer:Hide()
		card._drawer = drawer

		card:SetScript("OnEnter", function(self)
			if not self._expanded then self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgHover)) end
		end)
		card:SetScript("OnLeave", function(self)
			self._gfBg:SetVertexColor(T.Unpack(self._expanded and T.Colors.bgCard or T.Colors.bgSubCard))
		end)

		rankPool[idx] = card
	end
	card:SetParent(parent)
	return card
end

---------------------------------------------------------------------------
-- Pooled Per-Slot Ranked BiS Pick Card (2-4 Curated Picks) & Pinned Header
---------------------------------------------------------------------------

local function acquireBisCard(idx, parent)
	local card = bisPool[idx]
	if not card then
		local T = ns.Theme
		card = CreateFrame("Button", nil, parent)
		card:SetSize(386, 84)
		card:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		T.StylePanel(card, T.Colors.bgSubCard, T.Colors.border, { accentBar = true, accentColor = T.Colors.amberBright })

		local icBtn = CreateFrame("Button", nil, card)
		icBtn:SetSize(38, 38)
		icBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -22)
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
						and "左键：选配到左侧 3D 人物 | 右键：直接在拍卖行搜索 | Shift+右键：复制名称"
						or "左键：选配到左侧 3D 人物 | 右键：弹窗复制物品名称", 0.26, 0.83, 0.77, true)
				end
				GameTooltip:Show()
			end
		end)
		icBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
		icBtn:SetScript("OnClick", function(self, btn)
			if btn == "RightButton" then
				handleItemRightClick(self._itemID, self._itemName, 1)
			elseif card._onSelect then
				card._onSelect()
			end
		end)
		card._icBtn = icBtn

		local title = T.CreateFontString(card, 12, T.Colors.text, "LEFT")
		title:SetPoint("TOPLEFT", card, "TOPLEFT", 56, -9)
		title:SetWidth(238)
		title:SetWordWrap(false)
		card._title = title

		local statusTxt = T.CreateFontString(card, 10, T.Colors.amberBright, "RIGHT")
		statusTxt:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -10)
		statusTxt:SetWidth(84)
		statusTxt:SetWordWrap(false)
		card._statusTxt = statusTxt

		local statsLine = T.CreateFontString(card, 10, T.Colors.jade, "LEFT")
		statsLine:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
		statsLine:SetWidth(318)
		statsLine:SetWordWrap(false)
		card._statsLine = statsLine

		local srcLine = T.CreateFontString(card, 10, T.Colors.textSub, "LEFT")
		srcLine:SetPoint("TOPLEFT", statsLine, "BOTTOMLEFT", 0, -6)
		srcLine:SetWidth(202)
		srcLine:SetWordWrap(false)
		card._srcLine = srcLine

		local pickBtn = T.CreateGhostButton(card, 48, 20, "选配", T.Colors.amberBright, true)
		pickBtn:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -10, 8)
		card._pickBtn = pickBtn

		local actBtn = T.CreateGhostButton(card, 64, 20, "查坐标", T.Colors.jade, true)
		actBtn:SetPoint("RIGHT", pickBtn, "LEFT", -4, 0)
		card._actBtn = actBtn

		card:SetScript("OnEnter", function(self)
			if not self._isSelected then
				self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgHover))
			end
		end)
		card:SetScript("OnLeave", function(self)
			self._gfBg:SetVertexColor(T.Unpack(self._isSelected and T.Colors.bgCard or T.Colors.bgSubCard))
		end)
		card:SetScript("OnClick", function(self, btn)
			if btn == "RightButton" then
				handleItemRightClick(self._icBtn._itemID, self._icBtn._itemName, 1)
			elseif self._onSelect then
				self._onSelect()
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
	bisHeaderCard:SetHeight(104)
	T.StylePanel(bisHeaderCard, T.Colors.bgCard, T.Colors.borderAccent, { topSheen = true, accentBar = true, accentColor = T.Colors.amberBright })

	bisHeaderCard._slotBtns = {}
	local bx = 10
	for i = 1, 5 do
		local bw = (i == 5) and 60 or 46
		local b = T.CreateGhostButton(bisHeaderCard, bw, 22, tostring(i * 10 + 10) .. "级", T.Colors.textSub, true)
		b:SetPoint("TOPLEFT", bisHeaderCard, "TOPLEFT", bx, -6)
		bisHeaderCard._slotBtns[i] = b
		bx = bx + bw + 4
	end

	local nextMissBtn = T.CreateGhostButton(bisHeaderCard, 82, 22, "下一缺口", T.Colors.jade, true)
	nextMissBtn:SetPoint("TOPRIGHT", bisHeaderCard, "TOPRIGHT", -10, -6)
	bisHeaderCard._nextMissBtn = nextMissBtn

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

	local div = T.CreateDivider(bisHeaderCard)
	div:SetPoint("TOPLEFT", bisHeaderCard, "TOPLEFT", 10, -59)
	div:SetPoint("TOPRIGHT", bisHeaderCard, "TOPRIGHT", -10, -59)

	local slotTitle = T.CreateFontString(bisHeaderCard, 11, T.Colors.amberBright, "LEFT")
	slotTitle:SetPoint("TOPLEFT", bisHeaderCard, "TOPLEFT", 10, -65)
	slotTitle:SetWidth(220)
	slotTitle:SetWordWrap(false)
	bisHeaderCard._slotTitle = slotTitle

	local eqTxt = T.CreateFontString(bisHeaderCard, 10, T.Colors.textSub, "RIGHT")
	eqTxt:SetPoint("TOPRIGHT", bisHeaderCard, "TOPRIGHT", -10, -66)
	eqTxt:SetWidth(160)
	eqTxt:SetWordWrap(false)
	bisHeaderCard._eqTxt = eqTxt

	local slotSub = T.CreateFontString(bisHeaderCard, 10, T.Colors.jade, "LEFT")
	slotSub:SetPoint("TOPLEFT", slotTitle, "BOTTOMLEFT", 0, -4)
	slotSub:SetWidth(382)
	slotSub:SetWordWrap(false)
	bisHeaderCard._slotSub = slotSub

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

		local navBtn = T.CreatePrimaryButton(drawer, 236, 24, "查看入口坐标")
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

	local goBtn = T.CreatePrimaryButton(cartBar, 246, 26, "打印待购清单")
	goBtn:SetPoint("LEFT", cartBar, "LEFT", 8, 0)
	cartBar._goBtn = goBtn

	local clearBtn = T.CreateGhostButton(cartBar, 116, 26, "清空已购", T.Colors.jade, true)
	clearBtn:SetPoint("LEFT", goBtn, "RIGHT", 8, 0)
	cartBar._clearBtn = clearBtn

	return cartBar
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

	local primaryBtn = T.CreatePrimaryButton(heroCard, 242, 26, "打印接取坐标")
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
	win:SetSize(868, 576)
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

	-- 1. Clean Unified Top Bar (Brand + Character Status/Spec/Budget + Always-On Global Search + Close)
	local header = CreateFrame("Frame", nil, win)
	header:SetHeight(42)
	header:SetPoint("TOPLEFT", win, "TOPLEFT", 1, -1)
	header:SetPoint("TOPRIGHT", win, "TOPRIGHT", -1, -1)
	T.StylePanel(header, T.Colors.bgHeader, T.Colors.divider)

	local logo = T.CreateGlyph(header, "forge", 13, T.Colors.amber)
	logo:SetPoint("LEFT", header, "LEFT", 12, 0)

	local title = T.CreateFontString(header, 13, T.Colors.amberBright, "LEFT")
	title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
	title:SetText("装备工坊")

	local hDiv = header:CreateTexture(nil, "ARTWORK")
	hDiv:SetTexture(T.WHITE)
	hDiv:SetVertexColor(T.Unpack(T.Colors.divider))
	hDiv:SetSize(1, 24)
	hDiv:SetPoint("LEFT", header, "LEFT", 124, 0)

	local charTitle = T.CreateFontString(header, 12, T.Colors.text, "LEFT")
	charTitle:SetPoint("TOPLEFT", header, "TOPLEFT", 134, -5)
	charTitle:SetWidth(202)
	charTitle:SetWordWrap(false)
	win._charTitle = charTitle

	local charSub = T.CreateFontString(header, 10, T.Colors.textSub, "LEFT")
	charSub:SetPoint("TOPLEFT", charTitle, "BOTTOMLEFT", 0, -2)
	charSub:SetWidth(202)
	charSub:SetWordWrap(false)
	win._charSub = charSub

	local specBtn = T.CreateGhostButton(header, 78, 24, "武器战", T.Colors.amberBright, true)
	specBtn:SetPoint("LEFT", header, "LEFT", 340, 0)
	local specChev = T.CreateGlyph(specBtn, "chevron_down", 7, T.Colors.amberBright)
	specChev:SetPoint("RIGHT", specBtn, "RIGHT", -5, 0)
	specBtn:SetScript("OnClick", toggleSpecMenu)
	win._specBtn = specBtn

	local budgetBtn = T.CreateGhostButton(header, 68, 24, "预算40%", T.Colors.jade, true)
	budgetBtn:SetPoint("LEFT", specBtn, "RIGHT", 5, 0)
	budgetBtn:SetScript("OnClick", function()
		local curDb = ns.GetDB()
		local cur = ns.BUDGET_MODES[curDb.budget or "balanced"] or ns.BUDGET_MODES.balanced
		curDb.budget = cur.next
		ns.Print("拍卖行预算守卫已切换为：" .. ns.BUDGET_MODES[curDb.budget].label)
		ns.UpgradeAggregator.RunAudit()
	end)
	win._budgetBtn = budgetBtn

	local closeBtn = T.CreateIconButton(header, 22, "close", T.Colors.textSub, "关闭主窗口（/gf 重新打开）")
	closeBtn:SetPoint("RIGHT", header, "RIGHT", -10, 0)
	closeBtn:SetScript("OnClick", function() MainWindow.Hide() end)

	-- Global All-Item Search Bar embedded cleanly in Top Bar (always 1 click away from ANY view!)
	local searchBar = CreateFrame("Frame", "GearForgeSearchBar", header)
	searchBar:SetSize(324, 26)
	searchBar:SetPoint("RIGHT", closeBtn, "LEFT", -10, 0)
	win._searchBar = searchBar

	local searchWrap = CreateFrame("Frame", nil, searchBar)
	searchWrap:SetPoint("TOPLEFT", searchBar, "TOPLEFT", 0, 0)
	searchWrap:SetPoint("BOTTOMRIGHT", searchBar, "BOTTOMRIGHT", -78, 0)
	T.StylePanel(searchWrap, T.Colors.bgInset, T.Colors.border)
	win._searchWrap = searchWrap

	local searchIcon = T.CreateGlyph(searchWrap, "search", 12, T.Colors.amber)
	searchIcon:SetPoint("LEFT", searchWrap, "LEFT", 8, 0)

	local searchHint = T.CreateFontString(searchWrap, 10, T.Colors.textDim, "LEFT")
	searchHint:SetPoint("LEFT", searchWrap, "LEFT", 24, 0)
	searchHint:SetPoint("RIGHT", searchWrap, "RIGHT", -38, 0)
	searchHint:SetWordWrap(false)
	searchHint:SetText("搜全库：名称 / 副本 / 编号...")
	win._searchHint = searchHint

	local clearSearchBtn = T.CreateGhostButton(searchWrap, 36, 18, "清空", T.Colors.textSub, false)
	clearSearchBtn:SetPoint("RIGHT", searchWrap, "RIGHT", -3, 0)
	clearSearchBtn:Hide()
	win._clearSearchBtn = clearSearchBtn

	local searchBox = CreateFrame("EditBox", "GearForgeSearchBox", searchWrap)
	searchBox:SetPoint("TOPLEFT", searchWrap, "TOPLEFT", 24, -2)
	searchBox:SetPoint("BOTTOMRIGHT", searchWrap, "BOTTOMRIGHT", -40, 2)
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

	local scopeBtn = T.CreateGhostButton(searchBar, 74, 26, "全职业", T.Colors.jade, true)
	scopeBtn:SetPoint("RIGHT", searchBar, "RIGHT", 0, 0)
	scopeBtn:SetScript("OnClick", function()
		searchOnlyUsable = not searchOnlyUsable
		MainWindow.Refresh()
	end)
	win._searchScopeBtn = scopeBtn

	-- 2. Column 1: Left Grouped Navigation Sidebar (ALL PVE / PVP / Cart features visible at a single glance!)
	local sidebar = CreateFrame("Frame", "GearForgeSidebar", win)
	sidebar:SetSize(116, 496)
	sidebar:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 10, -8)
	T.StylePanel(sidebar, T.Colors.bgHeader, T.Colors.border)
	win._sidebar = sidebar

	local function createSidebarBtn(def, yOff, accentCol)
		local btn = CreateFrame("Button", "GearForgeNav_" .. def.key, sidebar)
		btn:SetSize(104, 28)
		btn:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 6, -yOff)
		T.StylePanel(btn, T.Colors.bgHeader, T.Colors.bgHeader)

		local bar = btn:CreateTexture(nil, "OVERLAY")
		bar:SetTexture(T.WHITE)
		bar:SetSize(3, 20)
		bar:SetPoint("LEFT", btn, "LEFT", 2, 0)
		bar:SetVertexColor(T.Unpack(accentCol))
		bar:Hide()
		btn._bar = bar

		local lbl = T.CreateFontString(btn, 11, T.Colors.textSub, "LEFT")
		lbl:SetPoint("LEFT", btn, "LEFT", 11, 0)
		lbl:SetWidth(90)
		lbl:SetWordWrap(false)
		lbl:SetText(def.label)
		btn._label = lbl
		btn._accentCol = accentCol

		function btn:SetLabel(txt) self._label:SetText(txt) end
		function btn:SetActive(active)
			self._active = (active == true)
			if self._active then
				self._bar:Show()
				self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgCard))
				T.SetBorderColor(self, T.Colors.borderAccent)
				self._label:SetTextColor(T.Unpack(T.Colors.amberBright))
			else
				self._bar:Hide()
				self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgHeader))
				T.SetBorderColor(self, T.Colors.bgHeader)
				self._label:SetTextColor(T.Unpack(T.Colors.textSub))
			end
		end

		btn:SetScript("OnEnter", function(self)
			if not self._active then
				self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgHover))
				self._label:SetTextColor(T.Unpack(T.Colors.text))
			end
			if GameTooltip and def.desc then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(def.label, T.Unpack(accentCol))
				GameTooltip:AddLine(def.desc, 0.90, 0.87, 0.84, true)
				GameTooltip:Show()
			end
		end)
		btn:SetScript("OnLeave", function(self)
			if not self._active then
				self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgHeader))
				self._label:SetTextColor(T.Unpack(T.Colors.textSub))
			end
			if GameTooltip then GameTooltip:Hide() end
		end)
		btn:SetScript("OnClick", function() MainWindow.OpenTab(def.key) end)
		tabButtons[def.key] = btn
		return btn
	end

	-- Group 1: PVE 成长
	local pveHdr = T.CreateFontString(sidebar, 10, T.Colors.amberBright, "LEFT")
	pveHdr:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 10, -10)
	pveHdr:SetText("PVE 成长")
	local navY = 28
	for _, def in ipairs(PVE_TABS) do
		createSidebarBtn(def, navY, T.Colors.amberBright)
		navY = navY + 31
	end

	local sep1 = T.CreateDivider(sidebar)
	sep1:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 8, -(navY + 5))
	sep1:SetWidth(100)
	navY = navY + 14

	-- Group 2: PVP 战场
	local pvpHdr = T.CreateFontString(sidebar, 10, T.Colors.orange, "LEFT")
	pvpHdr:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 10, -navY)
	pvpHdr:SetText("PVP 战场")
	navY = navY + 18
	for _, def in ipairs(PVP_TABS) do
		createSidebarBtn(def, navY, T.Colors.orange)
		navY = navY + 31
	end

	local sep2 = T.CreateDivider(sidebar)
	sep2:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 8, -(navY + 5))
	sep2:SetWidth(100)
	navY = navY + 14

	-- Group 3: 采购工具
	local toolHdr = T.CreateFontString(sidebar, 10, T.Colors.jade, "LEFT")
	toolHdr:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 10, -navY)
	toolHdr:SetText("采购工具")
	navY = navY + 18
	local cartBtn = createSidebarBtn(
		{ key = "cart", label = "购物清单", desc = "大号加清单，换小号开拍卖行一键连点买齐" },
		navY,
		T.Colors.jade
	)
	win._cartBtn = cartBtn

	-- Bottom Server Phase Badge (keeps user crystal-clear on WoW: Forever Pre-Raid / Dec 10 P1 schedule!)
	local phaseBox = CreateFrame("Frame", nil, sidebar)
	phaseBox:SetSize(104, 52)
	phaseBox:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMLEFT", 6, 8)
	T.StylePanel(phaseBox, T.Colors.bgInset, T.Colors.divider)
	local ph1 = T.CreateFontString(phaseBox, 10, T.Colors.amberBright, "CENTER")
	ph1:SetPoint("TOPLEFT", phaseBox, "TOPLEFT", 4, -6)
	ph1:SetWidth(96)
	ph1:SetText("当前：团本前")
	local ph2 = T.CreateFontString(phaseBox, 9, T.Colors.textSub, "CENTER")
	ph2:SetPoint("TOPLEFT", ph1, "BOTTOMLEFT", 0, -3)
	ph2:SetWidth(96)
	ph2:SetText("P1 12/10开放")
	local ph3 = T.CreateFontString(phaseBox, 9, T.Colors.jade, "CENTER")
	ph3:SetPoint("TOPLEFT", ph2, "BOTTOMLEFT", 0, -2)
	ph3:SetWidth(96)
	ph3:SetText("深穴/海加尔/黑龙")

	-- 3. Column 2: Center 17-Slot Paperdoll + Tall 3D DressUp Stage (316 x 496)
	local pd = ns.PaperdollPanel.Create(win, function(slotID)
		MainWindow.SelectSlot(slotID)
	end)
	if pd then
		pd:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 8, 0)
	end
	win._paperdoll = pd

	-- 4. Column 3: Focused Right Workspace (408 x 496 — ZERO top search clutter!)
	local rightPane = CreateFrame("Frame", nil, win)
	rightPane:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 332, 0)
	rightPane:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -10, 32)
	win._rightPane = rightPane

	-- Right Pane Title + 1-line Plain-Chinese Purpose Subtitle (starts immediately at y=0!)
	local rHead = CreateFrame("Frame", nil, rightPane)
	rHead:SetHeight(34)
	rHead:SetPoint("TOPLEFT", rightPane, "TOPLEFT", 0, 0)
	rHead:SetPoint("TOPRIGHT", rightPane, "TOPRIGHT", 0, 0)
	win._rHead = rHead

	local rTitle = T.CreateFontString(rHead, 12, T.Colors.amberBright, "LEFT")
	rTitle:SetPoint("TOPLEFT", rHead, "TOPLEFT", 2, -1)
	rTitle:SetWidth(298)
	rTitle:SetWordWrap(false)
	win._rTitle = rTitle

	local rDesc = T.CreateFontString(rHead, 10, T.Colors.textDim, "LEFT")
	rDesc:SetPoint("TOPLEFT", rTitle, "BOTTOMLEFT", 0, -3)
	rDesc:SetWidth(298)
	rDesc:SetWordWrap(false)
	win._rDesc = rDesc

	local modeBtn = T.CreateGhostButton(rHead, 92, 24, "全身总览", T.Colors.jade, true)
	modeBtn:SetPoint("RIGHT", rHead, "RIGHT", 0, 0)
	modeBtn:SetScript("OnClick", function()
		viewOverview = not viewOverview
		MainWindow.Refresh()
	end)
	win._modeBtn = modeBtn

	-- Current Equipped Baseline Card (full-width text — ZERO premature '...' truncation!)
	local baseCard = CreateFrame("Frame", nil, rightPane)
	baseCard:SetHeight(52)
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
	bLine1:SetWidth(332)
	bLine1:SetWordWrap(false)
	baseCard._line1 = bLine1

	local bLine2 = T.CreateFontString(baseCard, 10, T.Colors.textSub, "LEFT")
	bLine2:SetPoint("TOPLEFT", bLine1, "BOTTOMLEFT", 0, -5)
	bLine2:SetWidth(264)
	bLine2:SetWordWrap(false)
	baseCard._line2 = bLine2

	local bEnchBtn = T.CreateGhostButton(baseCard, 66, 20, "看BiS搭配", T.Colors.jade, true)
	bEnchBtn:SetPoint("BOTTOMRIGHT", baseCard, "BOTTOMRIGHT", -8, 6)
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

	local upBtn = T.CreateGhostButton(filterBar, 116, 22, "含+5级前瞻", T.Colors.textSub, true)
	upBtn:SetPoint("RIGHT", filterBar, "RIGHT", 0, 0)
	upBtn:SetScript("OnClick", function()
		includeUpcoming = not includeUpcoming
		MainWindow.Refresh()
	end)
	win._upBtn = upBtn
	win._filterBar = filterBar

	-- 3-Way Acquisition Route Switcher Bar (做任务 | 用钱买 | 下副本) — shown in 获取路线 tab!
	local routeBar = CreateFrame("Frame", nil, rightPane)
	routeBar:SetHeight(26)
	routeBar:SetPoint("TOPLEFT", rHead, "BOTTOMLEFT", 0, -6)
	routeBar:SetPoint("TOPRIGHT", rHead, "BOTTOMRIGHT", 0, -6)

	local rQuestBtn = T.CreateGhostButton(routeBar, 130, 24, "做任务 (0)", T.Colors.green, true)
	rQuestBtn:SetPoint("LEFT", routeBar, "LEFT", 0, 0)
	rQuestBtn:SetScript("OnClick", function()
		routeMode = "quest"
		expandedRouteItemID = nil
		MainWindow.Refresh()
	end)
	routeBar._questBtn = rQuestBtn

	local rAHBtn = T.CreateGhostButton(routeBar, 130, 24, "用钱买 (0)", T.Colors.amberBright, true)
	rAHBtn:SetPoint("LEFT", rQuestBtn, "RIGHT", 6, 0)
	rAHBtn:SetScript("OnClick", function()
		routeMode = "ah"
		expandedRouteItemID = nil
		MainWindow.Refresh()
	end)
	routeBar._ahBtn = rAHBtn

	local rDungBtn = T.CreateGhostButton(routeBar, 130, 24, "下副本 (0)", T.Colors.jade, true)
	rDungBtn:SetPoint("LEFT", rAHBtn, "RIGHT", 6, 0)
	rDungBtn:SetScript("OnClick", function()
		routeMode = "dungeon"
		MainWindow.Refresh()
	end)
	routeBar._dungBtn = rDungBtn

	routeBar:Hide()
	win._routeBar = routeBar

	-- PVE / PVP Sets Category Filter Bar (shown in PVE套装 & PVP套装)
	local setsBar = CreateFrame("Frame", nil, rightPane)
	setsBar:SetHeight(26)
	setsBar:SetPoint("TOPLEFT", rHead, "BOTTOMLEFT", 0, -6)
	setsBar:SetPoint("TOPRIGHT", rHead, "BOTTOMRIGHT", 0, -6)
	setsBar._pveBtns = {}
	local sx = 0
	for _, catDef in ipairs(PVE_SET_CATS) do
		local sb = T.CreateGhostButton(setsBar, catDef.w, 22, catDef.label, T.Colors.textSub, true)
		sb:SetPoint("LEFT", setsBar, "LEFT", sx, 0)
		sb:SetScript("OnClick", function()
			extState.pveSetCat = catDef.key
			extState.selectedPveSetID = nil
			MainWindow.Refresh()
		end)
		setsBar._pveBtns[catDef.key] = sb
		sx = sx + catDef.w + 4
	end
	setsBar._pvpBtns = {}
	local psx = 0
	for _, catDef in ipairs(PVP_SET_CATS) do
		local sb = T.CreateGhostButton(setsBar, catDef.w, 22, catDef.label, T.Colors.textSub, true)
		sb:SetPoint("LEFT", setsBar, "LEFT", psx, 0)
		sb:SetScript("OnClick", function()
			extState.pvpSetCat = catDef.key
			extState.selectedPvpSetID = nil
			MainWindow.Refresh()
		end)
		sb:Hide()
		setsBar._pvpBtns[catDef.key] = sb
		psx = psx + catDef.w + 4
	end
	local facBtn = T.CreateGhostButton(setsBar, 72, 22, "仅本阵营", T.Colors.jade, true)
	facBtn:SetPoint("RIGHT", setsBar, "RIGHT", 0, 0)
	facBtn:SetScript("OnClick", function()
		extState.pvpSetsOnlyMyFaction = not extState.pvpSetsOnlyMyFaction
		extState.selectedPvpSetID = nil
		MainWindow.Refresh()
	end)
	facBtn:Hide()
	setsBar._facBtn = facBtn
	setsBar:Hide()
	win._setsBar = setsBar

	-- PVP Rank & 4 Battlegrounds Sub-Tab Bar (shown in 军衔战场)
	local rankBar = CreateFrame("Frame", nil, rightPane)
	rankBar:SetHeight(26)
	rankBar:SetPoint("TOPLEFT", rHead, "BOTTOMLEFT", 0, -6)
	rankBar:SetPoint("TOPRIGHT", rHead, "BOTTOMRIGHT", 0, -6)
	rankBar._btns = {}
	local rx = 0
	for _, rm in ipairs(RANK_MODES) do
		local rb = T.CreateGhostButton(rankBar, rm.w, 22, rm.label, T.Colors.textSub, true)
		rb:SetPoint("LEFT", rankBar, "LEFT", rx, 0)
		rb:SetScript("OnClick", function()
			extState.rankMode = rm.key
			MainWindow.Refresh()
		end)
		rankBar._btns[rm.key] = rb
		rx = rx + rm.w + 4
	end
	rankBar:Hide()
	win._rankBar = rankBar

	-- Right Scroll List (dynamically anchored below filterBar / routeBar / setsBar / rankBar / rHead!)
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
	if mode ~= "bis" and mode ~= "pvp_bis" then hideUnusedBis(0) end
	if mode ~= "pve_sets" and mode ~= "pvp_sets" then hideUnusedSets(0) end
	if mode ~= "pvp_rank" then hideUnusedRanks(0) end
	if win._setsBar then win._setsBar:Hide() end
	if win._rankBar then win._rankBar:Hide() end

	-- Update plain-Chinese 1-line feature subtitle under rTitle so user ALWAYS knows what this view does
	if win._rDesc then
		local subKey = (mode == true or mode == "slot") and "gear" or (type(mode) == "string" and mode or "cart")
		win._rDesc:SetText(TAB_SUBTITLES[subKey] or TAB_SUBTITLES.gear)
	end

	-- Search bar now lives permanently in the Top Bar, so rHead stays cleanly pinned at TOPLEFT(0,0)!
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
	elseif mode == "bis" or mode == "pvp_bis" then
		win._baseCard:Hide()
		win._filterBar:Hide()
		if win._routeBar then win._routeBar:Hide() end
		local bh = ensureBisHeaderCard(win._rightPane)
		bh:ClearAllPoints()
		bh:SetPoint("TOPLEFT", win._rHead, "BOTTOMLEFT", 0, -6)
		bh:SetPoint("TOPRIGHT", win._rHead, "BOTTOMRIGHT", 0, -6)
		bh:Show()
		win._scroll:ClearAllPoints()
		win._scroll:SetPoint("TOPLEFT", bh, "BOTTOMLEFT", 0, -6)
		win._scroll:SetPoint("BOTTOMRIGHT", win._rightPane, "BOTTOMRIGHT", 0, 0)
	elseif mode == "pve_sets" or mode == "pvp_sets" then
		win._baseCard:Hide()
		win._filterBar:Hide()
		if win._routeBar then win._routeBar:Hide() end
		if win._setsBar then win._setsBar:Show() end
		win._scroll:ClearAllPoints()
		win._scroll:SetPoint("TOPLEFT", win._setsBar, "BOTTOMLEFT", 0, -6)
		win._scroll:SetPoint("BOTTOMRIGHT", win._rightPane, "BOTTOMRIGHT", 0, 0)
	elseif mode == "pvp_rank" then
		win._baseCard:Hide()
		win._filterBar:Hide()
		if win._routeBar then win._routeBar:Hide() end
		if win._rankBar then win._rankBar:Show() end
		win._scroll:ClearAllPoints()
		win._scroll:SetPoint("TOPLEFT", win._rankBar, "BOTTOMLEFT", 0, -6)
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

	-- Update Filter Pill active states (at Lv.60, right toggle switches Dec 10 P1 Raid preview)
	for k, fb in pairs(filterButtons) do fb:SetActive(k == sourceFilter) end
	if playerLv >= 60 then
		win._upBtn:SetLabel("含P1团本(12/10)")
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
		win._baseCard._line1:SetText("当前：|cffE8635D空槽（任意可穿装备均为巨大提升）|r")
	end

	local bisSlot = report.bis and report.bis.slotsByID and report.bis.slotsByID[selectedSlotID]
	if bisSlot and bisSlot.primary then
		win._baseCard._line2:SetText(string.format("%d级 BiS 目标：%s【%s】|r · 右键备选搜AH/复制",
			report.bis.level or 60, T.QualityHex(bisSlot.primary.quality), bisSlot.primary.itemName or ""))
		win._baseCard._enchBtn:SetLabel("看BiS搭配")
		win._baseCard._enchBtn:SetScript("OnClick", function()
			MainWindow.OpenTab("bis")
		end)
		win._baseCard._enchBtn:Show()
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
			and "当前默认展示团本前(Pre-Raid)可刷装备，可点亮右上「含P1团本(12/10)」预览奥妮克希亚掉落。"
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
			local pStr = (c.price and c.price > 0) and ns.Compat.FormatMoneyPlain(c.price)
				or (c.outOfStock and "|cffE8635D当前无货|r" or "待扫价")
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
			dr._ctaBtn:SetLabel(c.actionLabel or "查看获取详情")
			dr._ctaBtn:SetScript("OnClick", function()
				if c.kind == "ah" then
					executeAction("ah", c)
				elseif c.location then
					executeAction("info", c)
				else
					ns.Print(string.format("【%s】%s · %s", c.itemName or "", c.routeSummary or "", c.routeNote or ""))
				end
			end)
			if c.kind == "quest" then
				dr._extraBtn:SetLabel("查看任务链")
				dr._extraBtn:SetScript("OnClick", function() printQuestChain(c) end)
			elseif c.kind == "ah" then
				local queued = ns.ShoppingList and ns.ShoppingList.IsQueued(c.itemID)
				dr._extraBtn:SetLabel(queued and "查看清单" or "加入购物清单")
				dr._extraBtn:SetScript("OnClick", function()
					if ns.ShoppingList and ns.ShoppingList.IsQueued(c.itemID) then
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

	local res = ns.SlotCatalog.SearchAllItems(searchQuery, report, {
		sourceFilter = sourceFilter,
		onlyUsable = searchOnlyUsable,
		onlyUpgrades = searchOnlyUpgrades,
	})

	if res.totalMatched > #(res.candidates) then
		win._rTitle:SetText(string.format("全库搜「%s」（共 %d 件 · 前 %d）", res.query, res.totalMatched, #(res.candidates)))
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
			local pStr = (c.price and c.price > 0) and ns.Compat.FormatMoneyPlain(c.price)
				or (c.outOfStock and "|cffE8635D当前无货|r" or "待扫价")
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
				elseif c.location then
					executeAction("info", c)
				else
					ns.Print(string.format("【%s】(#%d) %s · %s", c.itemName or "", c.itemID or 0, c.routeSummary or "", c.routeNote or ""))
				end
			end)
			if c.kind == "quest" then
				dr._extraBtn:SetLabel("查看任务链")
				dr._extraBtn:SetScript("OnClick", function() printQuestChain(c) end)
			elseif c.kind == "ah" then
				local queued = ns.ShoppingList and ns.ShoppingList.IsQueued(c.itemID)
				dr._extraBtn:SetLabel(queued and "查看清单" or "加入购物清单")
				dr._extraBtn:SetScript("OnClick", function()
					if ns.ShoppingList and ns.ShoppingList.IsQueued(c.itemID) then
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
	return y + 8
end

local function renderOverviewTab(report, child)
	local T = ns.Theme
	if cartBar then cartBar:Hide() end
	hideUnusedCands(0)
	hideUnusedDungeons(0)
	hideUnusedCart(0)
	setRightHeaderChrome("overview")

	win._rTitle:SetText("全身装备总览（里程碑 + 跨部位性价比 Top）")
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
			hc._primaryBtn:SetLabel("打印接取坐标 (" .. (h.zoneName or "任务区") .. ")")
			hc._primaryBtn:SetScript("OnClick", function() executeAction("info", h) end)
			hc._secondaryBtn:SetLabel("查看任务链")
			hc._secondaryBtn:SetScript("OnClick", function() printQuestChain(h) end)
		else
			local ahOpenNow = ns.PriceEngine and ns.PriceEngine.IsAHOpen()
			hc._primaryBtn:SetLabel(ahOpenNow
				and ("在拍卖行搜索 (" .. ns.Compat.FormatMoneyPlain(h.price) .. ")")
				or ("复制名称 (" .. ns.Compat.FormatMoneyPlain(h.price) .. ")"))
			hc._primaryBtn:SetScript("OnClick", function() executeAction("ah", h) end)
			local queued = ns.ShoppingList and ns.ShoppingList.IsQueued(h.itemID)
			hc._secondaryBtn:SetLabel(queued and "查看清单" or "加入购物清单")
			hc._secondaryBtn:SetScript("OnClick", function()
				if ns.ShoppingList and ns.ShoppingList.IsQueued(h.itemID) then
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

local function updateRouteBarBadges(report)
	if not (win and win._routeBar) then return end
	local rb = win._routeBar
	local qCnt = (report.questRoutes and report.questRoutes.totalQuests) or #(report.quests or {})
	local aCnt = (report.ahRoutes and report.ahRoutes.totalSlots) or 0
	local dCnt = (report.dungeons and report.dungeons.totalDungeons) or 0
	rb._questBtn:SetLabel(string.format("做任务 (%d)", qCnt))
	rb._ahBtn:SetLabel(string.format("用钱买 (%d)", aCnt))
	rb._dungBtn:SetLabel(string.format("下副本 (%d)", dCnt))
	rb._questBtn:SetActive(routeMode == "quest")
	rb._ahBtn:SetActive(routeMode == "ah")
	rb._dungBtn:SetActive(routeMode == "dungeon")
end

local function renderBisBuilderTab(report, child, bis, isPvp)
	local T = ns.Theme
	if heroCard then heroCard:Hide() end
	if cartBar then cartBar:Hide() end
	hideUnusedRows(0)
	hideUnusedCands(0)
	hideUnusedDungeons(0)
	hideUnusedCart(0)
	setRightHeaderChrome(isPvp and "pvp_bis" or "bis")

	local defaultLvs = isPvp and { 19, 29, 39, 49, 60 } or { 20, 30, 40, 50, 60 }
	if not bis then
		if isPvp and ns.SlotCatalog and ns.SlotCatalog.GetPvpBisChecklist then
			bis = ns.SlotCatalog.GetPvpBisChecklist(report, extState.pvpBisLevelOverride)
		elseif ns.SlotCatalog and ns.SlotCatalog.GetBisChecklist then
			bis = ns.SlotCatalog.GetBisChecklist(report, bisLevelOverride)
		else
			bis = { mode = isPvp and "pvp" or "pve", level = 60, levels = defaultLvs, slots = {}, slotsByID = {}, totalSlots = 0, ownedCount = 0, equippedCount = 0, bagCount = 0, missingCount = 0, pct = 0, selectedItemIDs = {} }
		end
	end

	local activeSid = selectedSlotID or bis.firstMissingSlotID or 16
	local sl = bis.slotsByID and bis.slotsByID[activeSid]
	local slotName = (sl and sl.slotName) or (ns.GearInspector and ns.GearInspector.SLOT_NAME_BY_ID and ns.GearInspector.SLOT_NAME_BY_ID[activeSid]) or "部位"

	if isPvp then
		local bLbl = bis.bracketLabel or (tostring(bis.level or 60) .. "级PVP")
		win._rTitle:SetText(string.format("PVP BiS · %s（%s）", bis.specName or "专精", bLbl))
	elseif (bis.level or 60) == 60 then
		win._rTitle:SetText(string.format("BiS 搭配 · %s（60级团本前）", bis.specName or "专精"))
	else
		win._rTitle:SetText(string.format("BiS 搭配 · %s（%d级）", bis.specName or "专精", bis.level or 60))
	end
	win._modeBtn:SetLabel("重置全套#1")
	win._modeBtn:SetActive(bis.hasCustomPicks == true)
	win._modeBtn:SetScript("OnClick", function()
		if isPvp then
			if ns.SlotCatalog and ns.SlotCatalog.ResetPvpBisSelections then
				ns.SlotCatalog.ResetPvpBisSelections(bis.specKey, bis.level)
			end
		elseif ns.SlotCatalog and ns.SlotCatalog.ResetBisSelections then
			ns.SlotCatalog.ResetBisSelections(bis.specKey, bis.level)
		end
		MainWindow.Refresh()
	end)
	win._modeBtn:Show()

	local bh = ensureBisHeaderCard(win._rightPane)
	local lvs = bis.levels or defaultLvs
	for i = 1, 5 do
		local lv = lvs[i]
		local btn = bh._slotBtns and bh._slotBtns[i]
		if btn and lv then
			local lbl = ((not isPvp) and lv == 60) and "60团本前" or (tostring(lv) .. "级")
			btn:SetLabel(lbl)
			btn:SetActive(lv == bis.level)
			btn:SetScript("OnClick", function()
				if isPvp then
					MainWindow.SetPvpBisLevel(lv)
				else
					MainWindow.SetBisLevel(lv)
				end
			end)
			btn:Show()
		elseif btn then
			btn:Hide()
		end
	end
	bh._nextMissBtn:SetLabel((bis.missingCount or 0) > 0 and "下一缺口" or "已全齐")
	bh._nextMissBtn:SetScript("OnClick", function()
		MainWindow.JumpNextMissingBisSlot(bis)
	end)

	local pct = (bis.totalSlots and bis.totalSlots > 0) and ((bis.ownedCount or 0) / bis.totalSlots) or 0
	bh._bar._fill:SetWidth(max(2, floor(pct * 380)))
	local progPrefix = isPvp
		and (bis.bracketLabel or (tostring(bis.level or 60) .. "级PVP"))
		or (((bis.level or 60) == 60) and "60级团本前" or (tostring(bis.level or 60) .. "级"))
	bh._bar._txt:SetText(string.format("%s进度：%d/%d (%d%%) · 已穿 %d · 在包 %d · 待获取 %d",
		progPrefix, bis.ownedCount or 0, bis.totalSlots or 0, bis.pct or 0,
		bis.equippedCount or 0, bis.bagCount or 0, bis.missingCount or 0))

	local pickCnt = (sl and sl.picks and #sl.picks) or 0
	bh._slotTitle:SetText(string.format("[%s] %s可选（共 %d 件 · 由最优往下）", slotName, isPvp and "PVP 梯队" or "梯队", pickCnt))
	local curEq = (sl and sl.equippedItem) or (report.snapshot and report.snapshot.slots and report.snapshot.slots[activeSid])
	if curEq and curEq.name then
		bh._eqTxt:SetText(string.format("当前：%s【%s】|r", T.QualityHex(curEq.q), curEq.name))
	else
		bh._eqTxt:SetText("当前：|cff9C9289空槽|r")
	end
	if sl and sl.enchant and sl.enchant ~= "" then
		bh._slotSub:SetText("推荐附魔：" .. sl.enchant .. " · 点卡片换装到左侧3D人物")
		bh._slotSub:SetTextColor(T.Unpack(T.Colors.jade))
	elseif isPvp and (bis.level or 60) < 60 then
		bh._slotSub:SetText(string.format("%d级战场锁经验合法装备（req<=%d）· 点击卡片换装试穿", bis.level, bis.level))
		bh._slotSub:SetTextColor(T.Unpack(T.Colors.amberBright))
	elseif (not isPvp) and (bis.level or 60) == 60 then
		bh._slotSub:SetText("纯团本前(Pre-Raid)可刷方案 · 12月10日开深穴/海加尔/奥妮克希亚")
		bh._slotSub:SetTextColor(T.Unpack(T.Colors.amberBright))
	else
		bh._slotSub:SetText("点击任意备选直接换装到左侧孔位与3D人物 · 右键搜AH/复制")
		bh._slotSub:SetTextColor(T.Unpack(T.Colors.textSub))
	end

	if not (sl and sl.picks and #sl.picks > 0) then
		hideUnusedBis(0)
		local row = acquireRow(1, child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
		T.AddLeftAccentBar(row, T.Colors.jade)
		row._glyph:SetKind("dot")
		row._glyph:SetColor(T.Colors.jade)
		row._glyph:Show()
		row._title:ClearAllPoints()
		row._title:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -8)
		if activeSid == 17 then
			row._title:SetText(string.format("%d级 %s 本阶段推荐双手武器（副手留空）", bis.level or 60, bis.specName or ""))
			row._sub:SetText("点击此处可切回主手查看双手武器 BiS 梯队，或点击左侧其他孔位继续搭配。")
			row._rightTop:SetText("看主手")
			row._onClick = function() MainWindow.SelectSlot(16) end
		else
			row._title:SetText(string.format("当前阶段 [%s] 暂无独立 BiS 条目", slotName))
			row._sub:SetText(isPvp
				and "请点击左侧纸娃娃其他孔位，或切换上方 19/29/39/49/60 级战场分段。"
				or "请点击左侧纸娃娃其他孔位，或切换上方 20/30/40/50/60 级阶段。")
			row._rightTop:SetText("切换槽位")
			row._onClick = nil
		end
		row._rightTop:SetTextColor(T.Unpack(T.Colors.amberBright))
		row._rightSub:SetText("")
		row:Show()
		return 72
	end

	local ahOpen = ns.PriceEngine and ns.PriceEngine.IsAHOpen and ns.PriceEngine.IsAHOpen()
	local y = 0
	local usedB = 0
	for idx, pk in ipairs(sl.picks) do
		usedB = usedB + 1
		local card = acquireBisCard(usedB, child)
		card:ClearAllPoints()
		card:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)

		local isSel = (sl.selectedPick and sl.selectedPick.itemID == pk.itemID)
		card._isSelected = isSel

		local barCol = (pk.status == "equipped" and T.Colors.green)
			or (pk.status == "bag" and T.Colors.jade)
			or (idx == 1 and T.Colors.amberBright)
			or T.Colors.borderAccent
		T.AddLeftAccentBar(card, barCol)
		card._gfBg:SetVertexColor(T.Unpack(isSel and T.Colors.bgCard or T.Colors.bgSubCard))
		T.SetBorderColor(card, isSel and T.Colors.amberBright or T.Colors.border)

		card._icBtn._itemID = pk.itemID
		card._icBtn._itemName = pk.itemName
		card._icBtn._tex:SetTexture(ns.Compat.GetItemIcon(pk.itemID))

		local rankLabel
		if idx == 1 then
			rankLabel = "|cffF2AA61[#1 最优]|r"
		elseif pk.deltaPct and pk.deltaPct < 0 then
			rankLabel = string.format("|cff42D4C4[#%d %d%%]|r", idx, pk.deltaPct)
		else
			rankLabel = string.format("|cffB8ABA0[#%d 备选]|r", idx)
		end
		card._title:SetText(string.format("%s %s【%s】|r 装等%d",
			rankLabel, T.QualityHex(pk.quality), pk.itemName or "装备", pk.ilvl or 0))

		local stLabel, stCol
		if pk.status == "equipped" then
			stLabel, stCol = "已穿戴", T.Colors.green
		elseif pk.status == "bag" then
			stLabel, stCol = "背包已有", T.Colors.jade
		else
			stLabel, stCol = (pk.easy and "易获取" or "待获取"), T.Colors.amberBright
		end
		card._statusTxt:SetText(stLabel)
		card._statusTxt:SetTextColor(T.Unpack(stCol))

		local statParts = {}
		if pk.statsBrief and pk.statsBrief ~= "" then
			statParts[#statParts + 1] = pk.statsBrief
		else
			statParts[#statParts + 1] = string.format("装等 %d · 需 %d 级", pk.ilvl or 0, pk.reqLv or 1)
		end
		if pk.status == "equipped" then
			statParts[#statParts + 1] = "当前已穿戴"
		elseif pk.gainPct and pk.gainPct > 0 then
			statParts[#statParts + 1] = string.format("较当前 +%d%%", pk.gainPct)
		end
		card._statsLine:SetText(table.concat(statParts, " · "))

		card._srcLine:SetText(pk.sourceLine or pk.sourceTag or "")

		local function selectThisPick()
			if isPvp then
				if ns.SlotCatalog and ns.SlotCatalog.SetPvpBisSlotPick then
					ns.SlotCatalog.SetPvpBisSlotPick(bis.specKey, bis.level, activeSid, (idx == 1) and nil or pk.itemID)
				end
			elseif ns.SlotCatalog and ns.SlotCatalog.SetBisSlotPick then
				ns.SlotCatalog.SetBisSlotPick(bis.specKey, bis.level, activeSid, (idx == 1) and nil or pk.itemID)
			end
			MainWindow.Refresh()
		end
		card._onSelect = selectThisPick
		card._pickBtn:SetLabel(isSel and "已选" or "选配")
		card._pickBtn:SetActive(isSel)
		card._pickBtn:SetScript("OnClick", selectThisPick)

		if pk.kind == "ah" then
			if ahOpen then
				card._actBtn:SetLabel("搜AH")
				card._actBtn:SetActive(false)
				card._actBtn:SetScript("OnClick", function() executeAction("ah", pk) end)
			else
				local queued = ns.ShoppingList and ns.ShoppingList.IsQueued(pk.itemID)
				card._actBtn:SetLabel(queued and "看清单" or "+清单")
				card._actBtn:SetActive(queued ~= nil)
				card._actBtn:SetScript("OnClick", function()
					if ns.ShoppingList and ns.ShoppingList.IsQueued(pk.itemID) then
						MainWindow.OpenTab("cart")
					elseif ns.ShoppingList then
						ns.ShoppingList.Add({
							itemID = pk.itemID,
							name = pk.itemName,
							qty = 1,
							kind = "ah",
							slotName = slotName,
							note = string.format("%d级%sBiS #%d", bis.level or 60, isPvp and "PVP " or "", idx),
						})
						MainWindow.Refresh()
					end
				end)
			end
		elseif pk.location then
			card._actBtn:SetLabel("查坐标")
			card._actBtn:SetActive(false)
			card._actBtn:SetScript("OnClick", function() executeAction("info", pk) end)
		else
			card._actBtn:SetLabel("看来源")
			card._actBtn:SetActive(false)
			card._actBtn:SetScript("OnClick", function()
				ns.Print(string.format("%d级%sBiS [%s] #%d【%s】：%s（编号 #%d）",
					bis.level or 60, isPvp and "PVP " or "", slotName, idx, pk.itemName or "", pk.sourceLine or "", pk.itemID or 0))
			end)
		end

		card:Show()
		y = y + 90
	end

	hideUnusedBis(usedB)
	return max(92, y + 6)
end

local function renderSetsTab(report, child, mode, setsData, selectedSet)
	local T = ns.Theme
	local isPvp = (mode == "pvp")
	if heroCard then heroCard:Hide() end
	if cartBar then cartBar:Hide() end
	hideUnusedRows(0)
	hideUnusedCands(0)
	hideUnusedDungeons(0)
	hideUnusedCart(0)
	setRightHeaderChrome(isPvp and "pvp_sets" or "pve_sets")

	local sets = (setsData and setsData.sets) or {}
	local factionZh = (report.snapshot and report.snapshot.faction == "Horde") and "部落" or "联盟"
	if isPvp then
		win._rTitle:SetText(string.format("PVP 套装图鉴（%s · 共 %d 套）",
			extState.pvpSetsOnlyMyFaction and factionZh or "双阵营", #sets))
	else
		win._rTitle:SetText(string.format("PVE 套装图鉴（共 %d 套）", #sets))
	end
	win._modeBtn:SetLabel(extState.setsOnlyMyClass and "仅本职业" or "全职业")
	win._modeBtn:SetActive(extState.setsOnlyMyClass == true)
	win._modeBtn:SetScript("OnClick", function()
		extState.setsOnlyMyClass = not extState.setsOnlyMyClass
		if isPvp then extState.selectedPvpSetID = nil else extState.selectedPveSetID = nil end
		MainWindow.Refresh()
	end)
	win._modeBtn:Show()

	-- Sync PVE vs PVP category bar buttons
	local sb = win._setsBar
	if sb then
		for k, b in pairs(sb._pveBtns) do
			if isPvp then b:Hide() else b:Show(); b:SetActive(k == extState.pveSetCat) end
		end
		for k, b in pairs(sb._pvpBtns) do
			if isPvp then b:Show(); b:SetActive(k == extState.pvpSetCat) else b:Hide() end
		end
		if sb._facBtn then
			if isPvp then
				sb._facBtn:Show()
				sb._facBtn:SetLabel(extState.pvpSetsOnlyMyFaction and "仅本阵营" or "双阵营")
				sb._facBtn:SetActive(extState.pvpSetsOnlyMyFaction == true)
			else
				sb._facBtn:Hide()
			end
		end
	end

	if #sets == 0 then
		hideUnusedSets(0)
		local row = acquireRow(1, child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
		T.AddLeftAccentBar(row, T.Colors.jade)
		row._glyph:SetKind("dot")
		row._glyph:SetColor(T.Colors.jade)
		row._glyph:Show()
		row._title:ClearAllPoints()
		row._title:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -8)
		row._title:SetText("当前筛选下暂无对应套装")
		row._sub:SetText("可点右上切换「全职业」或切回「全部」分类浏览全部无限服套装。")
		row._rightTop:SetText("0 套")
		row._rightTop:SetTextColor(T.Unpack(T.Colors.textDim))
		row._rightSub:SetText("")
		row._onClick = nil
		row:Show()
		return 68
	end

	local selID = selectedSet and selectedSet.id or (sets[1] and sets[1].id)
	local y = 0
	local usedS = 0
	for _, st in ipairs(sets) do
		usedS = usedS + 1
		local card = acquireSetCard(usedS, child)
		card:ClearAllPoints()
		card:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)

		local isExp = (st.id == selID)
		card._expanded = isExp

		local barCol = (st.cat == "hyjal" and T.Colors.epic)
			or (st.cat == "epic" and T.Colors.epic)
			or (st.cat == "raid" and T.Colors.amberBright)
			or (st.cat == "blue" and T.Colors.rare)
			or (st.cat == "dungeon" and T.Colors.jade)
			or (st.cat == "bg" and T.Colors.amber)
			or T.Colors.green
		T.AddLeftAccentBar(card, barCol)
		card._gfBg:SetVertexColor(T.Unpack(isExp and T.Colors.bgCard or T.Colors.bgSubCard))
		T.SetBorderColor(card, isExp and T.Colors.amberBright or T.Colors.border)

		local tierBadge = (st.tierLabel ~= "") and ("|cffF2AA61[" .. st.tierLabel .. "]|r ") or ""
		local specTag = (st.specHint ~= "" and st.specHint ~= "通用" and st.specHint ~= "全专精")
			and ("(" .. st.specHint .. ")") or ""
		card._title:SetText(string.format("%s【%s】%s", tierBadge, st.name or "套装", specTag))

		if (st.equippedCount or 0) > 0 then
			card._progTxt:SetText(string.format("已穿 %d/%d", st.equippedCount, st.totalPieces or 0))
			card._progTxt:SetTextColor(T.Unpack(T.Colors.green))
		elseif (st.ownedCount or 0) > 0 then
			card._progTxt:SetText(string.format("已收 %d/%d", st.ownedCount, st.totalPieces or 0))
			card._progTxt:SetTextColor(T.Unpack(T.Colors.jade))
		else
			card._progTxt:SetText(string.format("0/%d 件", st.totalPieces or 0))
			card._progTxt:SetTextColor(T.Unpack(T.Colors.textSub))
		end

		card._sub:SetText(string.format("%s · 需%d级 · %d件 · %d条套装效果%s",
			st.source or "", st.minLv or 60, st.totalPieces or 0, #(st.bonuses or {}),
			(st.activeBonusCount and st.activeBonusCount > 0) and (" (已激活" .. tostring(st.activeBonusCount) .. "条)") or ""))

		card:SetScript("OnClick", function()
			if isPvp then
				extState.selectedPvpSetID = st.id
			else
				extState.selectedPveSetID = st.id
			end
			MainWindow.Refresh()
		end)

		if isExp then
			local dr = card._drawer
			local dy = 8
			local bCount = math.min(MAX_SET_BONUS_LINES, #(st.bonuses or {}))
			for bi = 1, MAX_SET_BONUS_LINES do
				local bl = dr._bonusLines[bi]
				local b = st.bonuses and st.bonuses[bi]
				if b and bi <= bCount then
					bl:ClearAllPoints()
					bl:SetPoint("TOPLEFT", dr, "TOPLEFT", 8, -dy)
					local mark = b.active and "[已激活] " or ""
					bl:SetText(string.format("%s(%d) 套装：%s", mark, b.count or 2, b.text or ""))
					bl:SetTextColor(T.Unpack(b.active and T.Colors.green or T.Colors.textDim))
					bl:Show()
					dy = dy + 16
				else
					bl:Hide()
				end
			end

			dr._sep:ClearAllPoints()
			dr._sep:SetPoint("TOPLEFT", dr, "TOPLEFT", 8, -dy - 2)
			dy = dy + 8

			local pCount = math.min(MAX_SET_PIECE_ROWS, #(st.pieces or {}))
			for pi = 1, MAX_SET_PIECE_ROWS do
				local pr = dr._pieceRows[pi]
				local pc = st.pieces and st.pieces[pi]
				if pc and pi <= pCount then
					pr:ClearAllPoints()
					pr:SetPoint("TOPLEFT", dr, "TOPLEFT", 8, -dy)
					pr._itemID = pc.itemID
					pr._itemName = pc.itemName
					pr._left:SetText(string.format("[%s] %s【%s】|r",
						pc.slotName or "槽", T.QualityHex(pc.quality), pc.itemName or ""))
					if pc.status == "equipped" then
						pr._right:SetText("已穿戴")
						pr._right:SetTextColor(T.Unpack(T.Colors.green))
					elseif pc.status == "bag" then
						pr._right:SetText("背包已有")
						pr._right:SetTextColor(T.Unpack(T.Colors.jade))
					else
						pr._right:SetText("试穿/复制")
						pr._right:SetTextColor(T.Unpack(T.Colors.amberBright))
					end
					pr:Show()
					dy = dy + 22
				else
					pr:Hide()
				end
			end

			local drawerH = dy + 38
			dr:SetHeight(drawerH)
			dr._trySetBtn:SetScript("OnClick", function()
				if ns.PaperdollPanel and st.pieceItemIDs and #st.pieceItemIDs > 0 then
					ns.PaperdollPanel.TryOnSet(st.pieceItemIDs, st.name)
				end
			end)
			dr._printBtn:SetScript("OnClick", function()
				ns.Print(string.format("=== %s（%s · 已穿 %d/%d）===",
					st.name or "套装", st.source or "", st.equippedCount or 0, st.totalPieces or 0))
				for _, b in ipairs(st.bonuses or {}) do
					ns.Print(string.format("  (%d) 套装：%s%s", b.count or 2, b.text or "", b.active and " [已激活]" or ""))
				end
				for i2, pc in ipairs(st.pieces or {}) do
					ns.Print(string.format("  %d. [%s] 【%s】(#%d) %s",
						i2, pc.slotName or "槽", pc.itemName or "", pc.itemID or 0,
						pc.status == "equipped" and "[已穿]" or (pc.status == "bag" and "[在包]" or "")))
				end
			end)
			dr:Show()
			card:SetHeight(60 + drawerH)
			y = y + 66 + drawerH
		else
			card:SetHeight(56)
			card._drawer:Hide()
			y = y + 62
		end
		card:Show()
	end

	hideUnusedSets(usedS)
	return max(72, y + 8)
end

local function renderPvpRankTab(report, child)
	local T = ns.Theme
	if heroCard then heroCard:Hide() end
	if cartBar then cartBar:Hide() end
	hideUnusedRows(0)
	hideUnusedCands(0)
	hideUnusedDungeons(0)
	hideUnusedCart(0)
	setRightHeaderChrome("pvp_rank")

	local data = ns.SlotCatalog and ns.SlotCatalog.GetPvpRankAndBG
		and ns.SlotCatalog.GetPvpRankAndBG(report, { onlyMyClass = extState.rankOnlyMyClass })
		or { faction = "Alliance", ranks = {}, battlegrounds = {}, bgsByKey = {} }

	local facZh = (data.faction == "Horde") and "部落" or "联盟"
	local rmode = extState.rankMode or "ranks"
	if win._rankBar and win._rankBar._btns then
		for k, b in pairs(win._rankBar._btns) do
			b:SetActive(k == rmode)
		end
	end

	win._modeBtn:SetLabel(extState.rankOnlyMyClass and "仅本职业" or "全职业")
	win._modeBtn:SetActive(extState.rankOnlyMyClass == true)
	win._modeBtn:SetScript("OnClick", function()
		extState.rankOnlyMyClass = not extState.rankOnlyMyClass
		MainWindow.Refresh()
	end)
	win._modeBtn:Show()

	local y = 0
	local usedR = 0

	if rmode == "ranks" then
		win._rTitle:SetText(string.format("无限服 R1-R14 军衔路线（%s）", facZh))
		for _, rk in ipairs(data.ranks or {}) do
			usedR = usedR + 1
			local card = acquireRankCard(usedR, child)
			card:ClearAllPoints()
			card:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)

			local hasItems = #(rk.items or {}) > 0
			local isExp = hasItems and (extState.expandedRankNum == rk.rank)
			card._expanded = isExp

			local barCol = (rk.rank >= 12 and T.Colors.epic)
				or (rk.rank >= 7 and T.Colors.rare)
				or (rk.rank >= 3 and T.Colors.jade)
				or T.Colors.amber
			T.AddLeftAccentBar(card, barCol)
			card._gfBg:SetVertexColor(T.Unpack(isExp and T.Colors.bgCard or T.Colors.bgSubCard))

			local itemTag = hasItems and string.format(" |cff42D4C4(%d件奖励)|r", #rk.items) or ""
			card._title:SetText(string.format("R%d · %s%s", rk.rank or 1, rk.title or "", itemTag))
			card._metaTxt:SetText(string.format("荣誉 %d · 第%d周", rk.pts or 0, rk.week or 0))
			card._metaTxt:SetTextColor(T.Unpack(rk.rank >= 12 and T.Colors.epic or T.Colors.amberBright))

			local markStr = (#(rk.marks or {}) > 0) and (" · 印记槽:" .. table.concat(rk.marks, "/")) or ""
			card._sub:SetText((rk.note or "") .. markStr)

			card:SetScript("OnClick", function()
				if not hasItems then
					ns.Print(string.format("R%d %s：周需荣誉 %d（累计 %d · 约第%d周）- %s",
						rk.rank or 1, rk.title or "", rk.pts or 0, rk.cum or 0, rk.week or 0, rk.note or ""))
					return
				end
				extState.expandedRankNum = (extState.expandedRankNum == rk.rank) and nil or rk.rank
				MainWindow.Refresh()
			end)

			if isExp then
				local dr = card._drawer
				local showN = math.min(MAX_RANK_ITEM_ROWS, #rk.items)
				for i = 1, MAX_RANK_ITEM_ROWS do
					local ir = dr._itemRows[i]
					local it = rk.items[i]
					if it and i <= showN then
						ir._itemID = it.itemID
						ir._itemName = it.itemName
						ir._left:SetText(string.format("%s【%s】|r 装等%d",
							T.QualityHex(it.quality), it.itemName or "", it.ilvl or 0))
						ir._right:SetText(it.status == "equipped" and "|cff58C98F已穿|r"
							or (it.status == "bag" and "|cff42D4C4在包|r" or "试穿/复制"))
						ir:Show()
					else
						ir:Hide()
					end
				end
				local drH = 12 + showN * 22
				dr:SetHeight(drH)
				dr:Show()
				card:SetHeight(54 + drH)
				y = y + 60 + drH
			else
				card:SetHeight(50)
				card._drawer:Hide()
				y = y + 55
			end
			card:Show()
		end
		hideUnusedRanks(usedR)
		return max(72, y + 8)
	end

	-- Battleground Reputation Rewards (暗矛群岛 / 阿拉希 / 战歌 / 奥山)
	local bg = data.bgsByKey and data.bgsByKey[rmode]
	if not bg then
		hideUnusedRanks(0)
		return 72
	end
	win._rTitle:SetText(string.format("%s · %s（%d件）", bg.name or "战场", bg.repName or "", bg.totalItems or 0))

	local anyStanding = false
	for _, st in ipairs(bg.standings or {}) do
		if #(st.items or {}) > 0 then
			anyStanding = true
			usedR = usedR + 1
			local card = acquireRankCard(usedR, child)
			card:ClearAllPoints()
			card:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
			card._expanded = true

			local barCol = (st.key == "exalted" and T.Colors.epic)
				or (st.key == "revered" and T.Colors.rare)
				or (st.key == "honored" and T.Colors.jade)
				or T.Colors.green
			T.AddLeftAccentBar(card, barCol)
			card._gfBg:SetVertexColor(T.Unpack(T.Colors.bgCard))

			card._title:SetText(string.format("%s · %s声望（%d件）", bg.repName or "", st.label or "", #st.items))
			card._metaTxt:SetText(string.format("%d级+ · %dv%d", bg.minLv or 10, bg.size or 15, bg.size or 15))
			card._metaTxt:SetTextColor(T.Unpack(barCol))
			card._sub:SetText("悬停看属性 · 左键在左侧 3D 试穿 · 右键复制名称")
			card:SetScript("OnClick", nil)

			local dr = card._drawer
			local showN = math.min(MAX_RANK_ITEM_ROWS, #st.items)
			for i = 1, MAX_RANK_ITEM_ROWS do
				local ir = dr._itemRows[i]
				local it = st.items[i]
				if it and i <= showN then
					ir._itemID = it.itemID
					ir._itemName = it.itemName
					ir._left:SetText(string.format("%s【%s】|r 需%d级",
						T.QualityHex(it.quality), it.itemName or "", it.reqLv or 1))
					ir._right:SetText(it.status == "equipped" and "|cff58C98F已穿|r"
						or (it.status == "bag" and "|cff42D4C4在包|r" or (it.statsBrief ~= "" and it.statsBrief:sub(1, 14) or "试穿")))
					ir:Show()
				else
					ir:Hide()
				end
			end
			local drH = 12 + showN * 22
			dr:SetHeight(drH)
			dr:Show()
			card:SetHeight(54 + drH)
			card:Show()
			y = y + 60 + drH
		end
	end

	hideUnusedRanks(usedR)
	if not anyStanding then
		local row = acquireRow(1, child)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
		T.AddLeftAccentBar(row, T.Colors.jade)
		row._glyph:SetKind("dot")
		row._glyph:SetColor(T.Colors.jade)
		row._glyph:Show()
		row._title:ClearAllPoints()
		row._title:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -8)
		row._title:SetText("当前职业在本战场暂无专属过滤项")
		row._sub:SetText("点右上切换「全职业」可浏览该战场所有声望装备。")
		row._rightTop:SetText("切换全职业")
		row._rightTop:SetTextColor(T.Unpack(T.Colors.amberBright))
		row._rightSub:SetText("")
		row._onClick = function()
			extState.rankOnlyMyClass = false
			MainWindow.Refresh()
		end
		row:Show()
		return 68
	end
	return max(72, y + 8)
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
		if not expandedZoneKey and zones[1] then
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

			card._gainTxt:SetText(string.format("总提升 +%d%%", z.totalGainPct or 0))
			card._gainTxt:SetTextColor(T.Unpack(T.Colors.amberBright))

			card:SetScript("OnClick", function()
				expandedZoneKey = (expandedZoneKey == z.key) and nil or z.key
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
				dr._navBtn:SetLabel("打印首任务坐标 (" .. (z.zoneName or "任务区") .. ")")
				dr._navBtn:SetScript("OnClick", function()
					if z.topQuest and z.topQuest.location then
						executeAction("info", z.topQuest)
					else
						ns.Print("该任务区暂无起点坐标：" .. (z.zoneName or ""))
					end
				end)
				dr._listBtn:SetLabel(string.format("打印本区任务(%d)", z.count or 0))
				dr._listBtn:SetScript("OnClick", function()
					ns.Print(string.format("=== %s 任务装备（共 %d 件 · 累计 +%d%%）===", z.zoneName or "", z.count or 0, z.totalGainPct or 0))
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
			expandedRouteItemID = (expandedRouteItemID == q.itemID) and nil or q.itemID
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
			dr._line2:SetText(q.note or "点击下方按钮可打印任务起点坐标或完整前置链")
			dr._ctaBtn:SetLabel("打印接取坐标 (" .. (q.zoneName or "任务区") .. ")")
			dr._ctaBtn:SetScript("OnClick", function() executeAction("info", q) end)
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
	win._modeBtn:SetLabel("一键全加清单")
	win._modeBtn:SetScript("OnClick", function()
		if not ns.ShoppingList then return end
		local entries = {}
		local maxN = (ar.pricedCount or 0) > 0 and (ar.pricedCount or 0) or math.min(5, #(ar.items or {}))
		for i = 1, math.min(maxN, #(ar.items or {})) do
			local it = ar.items[i]
			entries[#entries + 1] = {
				itemID = it.itemID,
				name = it.itemName,
				qty = 1,
				kind = "ah",
				slotName = it.slotName,
				note = string.format("装绑 +%d%%", it.gainPct or 0),
			}
		end
		if #entries > 0 then
			local added = ns.ShoppingList.AddMany(entries)
			ns.Print(string.format("已一键将 %d 件推荐装绑加入跨角色购物清单，换小号开拍卖行即可连点买齐！", added))
			MainWindow.Refresh()
		else
			ns.Print("当前预算范围内暂无可加入清单的装绑。")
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
			scard._line2:SetText(string.format("当前钱包 %s · 买齐剩余 %s · 累计 +%d%%",
				ns.Compat.FormatMoneyPlain(money), ns.Compat.FormatMoneyPlain(remain), ar.pricedGainPct or ar.totalGainPct or 0))
		else
			local deficit = est - money
			scard._statusTxt:SetText("差 " .. ns.Compat.FormatMoneyPlain(deficit))
			scard._statusTxt:SetTextColor(T.Unpack(T.Colors.red))
			scard._line2:SetText(string.format("当前钱包 %s · 买齐尚差 %s · 累计 +%d%%",
				ns.Compat.FormatMoneyPlain(money), ns.Compat.FormatMoneyPlain(deficit), ar.pricedGainPct or ar.totalGainPct or 0))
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
			l3Parts[1] = "点右上「一键全加清单」即可换拍卖行小号连点买齐！"
		end
		scard._line3:SetText(table.concat(l3Parts, " · "))
	else
		local pendN = (ar.unpricedCount or 0) + (ar.outOfStockCount or 0)
		scard._line1:SetText(string.format("推荐总花费：|cffF2B653待扫拍卖行物价|r（%d 槽候选）", pendN))
		scard._statusTxt:SetText("未出价")
		scard._statusTxt:SetTextColor(T.Unpack(T.Colors.orange))
		scard._line2:SetText(string.format("当前钱包 %s · 单件预算上限 %s",
			ns.Compat.FormatMoneyPlain(money), ns.Compat.FormatMoneyPlain(ar.maxBudget or 0)))
		scard._line3:SetText("打开拍卖行点「全扫武器+护甲」即可几秒扫全拍卖行武器护甲并算出总花费")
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
			or (it.outOfStock and string.format("|cffE8635D当前无货|r · 需%d级", it.reqLv or 1)
				or string.format("待扫价 · 需%d级", it.reqLv or 1))
		local conflictTxt = it.questConflict and " · 有免费任务替代" or ""
		local statTxt = (it.statsSummary and it.statsSummary ~= "") and (" | " .. it.statsSummary) or ""
		card._sub:SetText(pTxt .. conflictTxt .. statTxt)

		card._tryBtn:SetScript("OnClick", function()
			if ns.PaperdollPanel then ns.PaperdollPanel.TryOn(it.itemID, it.itemName) end
		end)
		local function toggleExp()
			expandedRouteItemID = (expandedRouteItemID == it.itemID) and nil or it.itemID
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
				dr._line1:SetText(string.format("尚未扫价（需 %d 级）· 打开拍卖行点「全扫武器+护甲」即可自动出价", it.reqLv or 1))
			end
			dr._line2:SetText(string.format("钱包预算上限 %s（已过滤超预算 %d 件 · 点左栏预算可切换档位）",
				ns.Compat.FormatMoneyPlain(ar.maxBudget or 0), ar.overBudgetCount or 0))
			dr._ctaBtn:SetLabel(ahOpen and "立即在拍卖行搜索" or "复制名称 (进AH搜)")
			dr._ctaBtn:SetScript("OnClick", function() executeAction("ah", it) end)
			local queued = ns.ShoppingList and ns.ShoppingList.IsQueued(it.itemID)
			dr._extraBtn:SetLabel(queued and "查看清单" or "加入购物清单")
			dr._extraBtn:SetScript("OnClick", function()
				if ns.ShoppingList and ns.ShoppingList.IsQueued(it.itemID) then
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
	if not expandedDungeonKey and list[1] then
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

		card._gainTxt:SetText(string.format("总提升 +%d%%", d.totalGainPct or 0))
		card._gainTxt:SetTextColor(T.Unpack(T.Colors.amberBright))

		card:SetScript("OnClick", function()
			if expandedDungeonKey == d.key then
				expandedDungeonKey = nil
			else
				expandedDungeonKey = d.key
			end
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
			dr._navBtn:SetLabel("查看入口坐标 (" .. (d.zoneName or "入口") .. ")")
			dr._navBtn:SetScript("OnClick", function()
				if d.location then
					executeAction("info", d)
				else
					ns.Print("该副本入口坐标暂未收录：" .. (d.name or ""))
				end
			end)
			dr._listBtn:SetLabel(string.format("打印全掉落(%d)", d.needCount or 0))
			dr._listBtn:SetScript("OnClick", function()
				ns.Print(string.format("=== %s（需求 %d 件 · 累计 +%d%%）===", d.name or "", d.needCount or 0, d.totalGainPct or 0))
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
		row._sub:SetText("在「装备升级」「BiS搭配」「获取路线 -> 用钱买」点加清单，换小号开拍卖行一键买！")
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

		if ahOpen and not it.done then
			local ready = ns.PriceEngine.GetReadyListing and ns.PriceEngine.GetReadyListing(it.itemID)
			row._actBtn:SetLabel(ready and "一键购买" or "去搜价")
			row._actBtn:SetActive(ready ~= nil)
			row._actBtn:SetScript("OnClick", function()
				if ns.PriceEngine.GetReadyListing and ns.PriceEngine.GetReadyListing(it.itemID) then
					ns.PriceEngine.QuickBuyReady(it.itemID, it.remaining)
				else
					ns.PriceEngine.SearchItemInAH(it.itemID, it.name, it.remaining)
				end
			end)
		else
			row._actBtn:SetLabel(it.done and "取消已购" or "标记已购")
			row._actBtn:SetActive(false)
			row._actBtn:SetScript("OnClick", function()
				ns.ShoppingList.ToggleBought(it.key)
				MainWindow.Refresh()
			end)
		end

		row._delBtn:SetScript("OnClick", function()
			ns.ShoppingList.Remove(it.key)
			MainWindow.Refresh()
		end)
		row:SetScript("OnClick", function(_, btn)
			if btn == "RightButton" then
				handleItemRightClick(it.itemID, it.name, it.remaining)
			elseif ahOpen and not it.done then
				ns.PriceEngine.SearchItemInAH(it.itemID, it.name, it.remaining)
			else
				ns.ShoppingList.ToggleBought(it.key)
				MainWindow.Refresh()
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
		cb._goBtn:SetLabel("打印待购清单")
		cb._goBtn:SetScript("OnClick", function()
			local allItems = ns.ShoppingList and ns.ShoppingList.GetAll and ns.ShoppingList.GetAll() or {}
			local printed = 0
			ns.Print(string.format("=== 装备购物清单（待购 %d 项）===", pendingCnt or 0))
			for _, it in ipairs(allItems) do
				if not it.bought then
					printed = printed + 1
					ns.Print(string.format("%d. 【%s】x%d（%s）", printed, it.name or "", it.remaining or it.qty or 1, it.note or it.slotName or "待购"))
				end
			end
			if printed == 0 then ns.Print("所有待购物品均已买齐！") end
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
	local curTab = db.ui.activeTab
	if curTab == "pve_sets" or curTab == "pvp_sets" then
		-- Clicking a lit set slot already tried on that piece in PaperdollPanel; keep set view open!
		MainWindow.Refresh()
		return
	end
	if curTab ~= "gear" and curTab ~= "bis" and curTab ~= "pvp_bis" then
		if db.ui.domain == "pvp" then
			db.ui.activeTab = "pvp_bis"
		else
			db.ui.activeTab = "gear"
		end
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

	-- Sidebar cart count badge
	local cartCnt = ns.ShoppingList and ns.ShoppingList.GetPendingCount and ns.ShoppingList.GetPendingCount() or 0
	if win._cartBtn then
		win._cartBtn:SetLabel(cartCnt > 0 and ("购物清单(" .. tostring(cartCnt) .. ")") or "购物清单")
	end

	-- Character Status Header
	win._charTitle:SetText(string.format("Lv.%d %s%s · %s",
		snap.level or 1, snap.race or "", snap.className or "战士", snap.name or "冒险者"))
	win._charSub:SetText(string.format("钱包 %s · %d 项装备提升",
		ns.Compat.FormatMoneyPlain(snap.money or 0), report.totalHighValue or 0))
	win._specBtn:SetLabel((snap.spec and snap.spec.name) or "默认专精")
	local _, bMode = ns.GetBudgetRatio()
	win._budgetBtn:SetLabel("预算" .. tostring(floor((bMode.ratio or 0.4) * 100)) .. "%")

	local activeTab = db.ui.activeTab or "gear"
	if activeTab == "dungeon" then activeTab = "routes"; routeMode = "dungeon" end
	local validTabs = {
		gear = true, bis = true, pve_sets = true, routes = true,
		pvp_bis = true, pvp_sets = true, pvp_rank = true, cart = true,
	}
	if not validTabs[activeTab] then
		activeTab = "gear"
		db.ui.activeTab = "gear"
	end

	local activeDomain = db.ui.domain or "pve"
	if activeTab ~= "cart" then
		activeDomain = domainForTab(activeTab)
		db.ui.domain = activeDomain
		if activeDomain == "pvp" then
			extState.lastPvpTab = activeTab
		else
			extState.lastPveTab = activeTab
		end
	end

	-- Sync all grouped sidebar nav buttons (ALL visible simultaneously, zero hidden menus!)
	for k, tb in pairs(tabButtons) do
		if tb and tb.SetActive then
			tb:SetActive(k == activeTab)
		end
	end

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

	-- Compute active auxData for Paperdoll (PVE BiS / PVP BiS / PVE Set / PVP Set)
	local activeAuxData = nil
	local setsData = nil
	if activeTab == "bis" and ns.SlotCatalog and ns.SlotCatalog.GetBisChecklist then
		activeAuxData = ns.SlotCatalog.GetBisChecklist(report, bisLevelOverride)
		if not selectedSlotID and activeAuxData then
			selectedSlotID = activeAuxData.firstMissingSlotID or 16
		end
	elseif activeTab == "pvp_bis" and ns.SlotCatalog and ns.SlotCatalog.GetPvpBisChecklist then
		activeAuxData = ns.SlotCatalog.GetPvpBisChecklist(report, extState.pvpBisLevelOverride)
		if not selectedSlotID and activeAuxData then
			selectedSlotID = activeAuxData.firstMissingSlotID or 16
		end
	elseif activeTab == "pve_sets" and ns.SlotCatalog and ns.SlotCatalog.GetGearSets then
		setsData = ns.SlotCatalog.GetGearSets(report, "pve", {
			catFilter = extState.pveSetCat,
			onlyMyClass = extState.setsOnlyMyClass,
		})
		for _, st in ipairs(setsData.sets or {}) do
			if st.id == extState.selectedPveSetID then activeAuxData = st; break end
		end
		if not activeAuxData and setsData.sets and setsData.sets[1] then
			activeAuxData = setsData.sets[1]
			extState.selectedPveSetID = activeAuxData.id
		end
	elseif activeTab == "pvp_sets" and ns.SlotCatalog and ns.SlotCatalog.GetGearSets then
		setsData = ns.SlotCatalog.GetGearSets(report, "pvp", {
			catFilter = extState.pvpSetCat,
			onlyMyClass = extState.setsOnlyMyClass,
			onlyMyFaction = extState.pvpSetsOnlyMyFaction,
		})
		for _, st in ipairs(setsData.sets or {}) do
			if st.id == extState.selectedPvpSetID then activeAuxData = st; break end
		end
		if not activeAuxData and setsData.sets and setsData.sets[1] then
			activeAuxData = setsData.sets[1]
			extState.selectedPvpSetID = activeAuxData.id
		end
	end

	-- Refresh Left Paperdoll Panel (live gear / PVE BiS / PVP BiS / Set Dress-Up!)
	if ns.PaperdollPanel then
		local hlSlot = (activeTab == "bis" or activeTab == "pvp_bis" or (activeTab == "gear" and not viewOverview and searchQuery == "")) and selectedSlotID or nil
		ns.PaperdollPanel.Refresh(report, hlSlot, activeTab, activeAuxData)
	end

	-- Render Right Pane
	local contentH = 120
	if activeTab == "bis" then
		contentH = renderBisBuilderTab(report, win._child, activeAuxData, false)
	elseif activeTab == "pvp_bis" then
		contentH = renderBisBuilderTab(report, win._child, activeAuxData, true)
	elseif activeTab == "pve_sets" then
		contentH = renderSetsTab(report, win._child, "pve", setsData, activeAuxData)
	elseif activeTab == "pvp_sets" then
		contentH = renderSetsTab(report, win._child, "pvp", setsData, activeAuxData)
	elseif activeTab == "pvp_rank" then
		contentH = renderPvpRankTab(report, win._child)
	elseif activeTab == "routes" then
		if routeMode == "quest" then
			contentH = renderQuestRouteTab(report, win._child)
		elseif routeMode == "ah" then
			contentH = renderAHRouteTab(report, win._child)
		else
			contentH = renderDungeonTab(report, win._child)
		end
	elseif activeTab == "cart" then
		contentH = renderCartTab(report, win._child)
	elseif searchQuery ~= "" then
		contentH = renderSearchBrowser(report, win._child)
	elseif viewOverview then
		contentH = renderOverviewTab(report, win._child)
	else
		contentH = renderSlotBrowser(report, win._child)
	end
	win._scroll:SetContentHeight(contentH, false)

	if win._scaleBtn then
		local curScale = ns.GetUIScale and ns.GetUIScale() or 1.0
		win._scaleBtn:SetLabel(string.format("缩放 %d%%", math.floor(curScale * 100 + 0.5)))
	end
	local autoProf = ns.StatScorer and ns.StatScorer.GetAutoProfile and ns.StatScorer.GetAutoProfile(snap)
	win._footLeft:SetText((autoProf and autoProf.summary) or "点左侧孔位查看备选 · 右键装备卡搜AH/复制")
	win._footLeft:SetTextColor(T.Unpack(T.Colors.textSub))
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

function MainWindow.SetDomain(dom, openWin)
	local db = ns.GetDB()
	dom = (dom == "pvp") and "pvp" or "pve"
	db.ui.domain = dom
	if dom == "pvp" then
		db.ui.activeTab = extState.lastPvpTab or "pvp_bis"
	else
		db.ui.activeTab = extState.lastPveTab or "gear"
	end
	if openWin then
		MainWindow.Show()
	else
		MainWindow.Refresh()
	end
end

function MainWindow.GetDomain()
	local db = ns.GetDB()
	return (db and db.ui and db.ui.domain) or "pve"
end

function MainWindow.OpenTab(tabKey)
	if win and win._searchBox and win._searchBox.ClearFocus then win._searchBox:ClearFocus() end
	if tabKey ~= "gear" and searchQuery ~= "" then
		searchQuery = ""
		if win and win._searchBox then win._searchBox:SetText("") end
	end
	local db = ns.GetDB()
	if tabKey == "dungeon" then
		routeMode = "dungeon"
		db.ui.domain = "pve"
		db.ui.activeTab = "routes"
	elseif tabKey == "quest" then
		routeMode = "quest"
		db.ui.domain = "pve"
		db.ui.activeTab = "routes"
	elseif tabKey == "ah" then
		routeMode = "ah"
		db.ui.domain = "pve"
		db.ui.activeTab = "routes"
	elseif tabKey == "pvp_bis" or tabKey == "pvp_sets" or tabKey == "pvp_rank" then
		db.ui.domain = "pvp"
		db.ui.activeTab = tabKey
		extState.lastPvpTab = tabKey
	elseif tabKey == "gear" or tabKey == "bis" or tabKey == "pve_sets" or tabKey == "routes" then
		db.ui.domain = "pve"
		db.ui.activeTab = tabKey
		extState.lastPveTab = tabKey
	elseif tabKey == "cart" then
		db.ui.activeTab = "cart"
	else
		db.ui.domain = "pve"
		db.ui.activeTab = "gear"
	end
	if tabKey == "gear" then viewOverview = false end
	MainWindow.Show()
end

function MainWindow.SetBisLevel(lv)
	if lv == 20 or lv == 30 or lv == 40 or lv == 50 or lv == 60 then
		bisLevelOverride = lv
		MainWindow.Refresh()
	end
end

function MainWindow.GetBisLevel()
	return bisLevelOverride
end

function MainWindow.SetPvpBisLevel(lv)
	if lv == 19 or lv == 29 or lv == 39 or lv == 49 or lv == 60 then
		extState.pvpBisLevelOverride = lv
		MainWindow.Refresh()
	end
end

function MainWindow.GetPvpBisLevel()
	return extState.pvpBisLevelOverride
end

function MainWindow.SetSetsCategory(mode, catKey)
	if mode == "pvp" then
		extState.pvpSetCat = catKey or "all"
		extState.selectedPvpSetID = nil
	else
		extState.pveSetCat = catKey or "all"
		extState.selectedPveSetID = nil
	end
	MainWindow.Refresh()
end

function MainWindow.SetRankMode(modeKey)
	extState.rankMode = modeKey or "ranks"
	MainWindow.Refresh()
end

function MainWindow.JumpNextMissingBisSlot(bis)
	bis = bis or (ns.SlotCatalog and ns.SlotCatalog.GetBisChecklist and ns.SlotCatalog.GetBisChecklist(nil, bisLevelOverride))
	if not (bis and bis.slots and #bis.slots > 0) then return end
	local missing = {}
	for _, sl in ipairs(bis.slots) do
		if not sl.owned then missing[#missing + 1] = sl.slotID end
	end
	if #missing == 0 then
		ns.Print(string.format("恭喜！%d级 %s BiS 全部位均已获取！", bis.level or 60, bis.specName or ""))
		return
	end
	local nextID = missing[1]
	for i, sid in ipairs(missing) do
		if sid == selectedSlotID then
			nextID = missing[(i % #missing) + 1]
			break
		end
	end
	selectedSlotID = nextID
	MainWindow.Refresh()
end

function MainWindow.OpenBis(lv)
	if lv == 20 or lv == 30 or lv == 40 or lv == 50 or lv == 60 then
		bisLevelOverride = lv
	end
	MainWindow.OpenTab("bis")
end

function MainWindow.OpenPvpBis(lv)
	if lv == 19 or lv == 29 or lv == 39 or lv == 49 or lv == 60 then
		extState.pvpBisLevelOverride = lv
	end
	MainWindow.OpenTab("pvp_bis")
end

ns.On("ADDON_READY", createWindow)
ns.On("AUDIT_UPDATED", function()
	if win and win:IsShown() then MainWindow.Refresh() end
end)
ns.On("SHOPPING_LIST_UPDATED", function()
	if win and win:IsShown() then MainWindow.Refresh() end
end)
ns.On("AH_LISTING_READY", function()
	if win and win:IsShown() and ns.GetDB().ui.activeTab == "cart" then MainWindow.Refresh() end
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
