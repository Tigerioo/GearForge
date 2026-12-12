#!/usr/bin/env luajit
-- GearForge Full Headless UI, HintBanner, AHCompanion, Arrow, MapOverlay & Minimap Smoke Test
-- Loads EVERY file in GearForge.toc in exact TOC order under a WoW 16001 Frame/Texture/Event simulator.

local TEST_DIR = arg[0]:match("^(.*[/])") or "./"
local ROOT = TEST_DIR .. "../GearForge"

local passed, failed = 0, 0
local function check(cond, msg)
	if cond then
		passed = passed + 1
	else
		failed = failed + 1
		io.stderr:write("SMOKE FAIL: " .. tostring(msg) .. "\n")
	end
end

-- Mock WoW 16001 UI Widget Engine
local createdFrames = {}
local registeredEvents = {}
local slashCommands = {}

local function makeWidget(kind, name, parent)
	local w = {
		_kind = kind, _name = name, _parent = parent,
		_shown = true, _alpha = 1, _scale = 1, _w = 100, _h = 24,
		_points = {}, _scripts = {}, _text = "", _children = {},
	}
	if name then _G[name] = w end
	if parent and parent._children then parent._children[#parent._children + 1] = w end
	createdFrames[#createdFrames + 1] = w

	function w:Show() self._shown = true; if self._scripts.OnShow then self._scripts.OnShow(self) end end
	function w:Hide() self._shown = false; if self._scripts.OnHide then self._scripts.OnHide(self) end end
	function w:IsShown() return self._shown end
	function w:SetParent(p) self._parent = p end
	function w:GetParent() return self._parent end
	function w:SetSize(a, b) self._w, self._h = a, b end
	function w:SetWidth(a) self._w = a end
	function w:SetHeight(b) self._h = b end
	function w:GetWidth() return self._w end
	function w:GetHeight() return self._h end
	function w:GetRight() return self._right or self._w end
	function w:GetCenter() return 500, 500 end
	function w:GetEffectiveScale() return 1 end
	function w:SetScale(s) self._scale = s end
	function w:SetAlpha(a) self._alpha = a end
	function w:SetFrameStrata(s) self._strata = s end
	function w:GetFrameStrata() return self._strata or "MEDIUM" end
	function w:SetToplevel(v) self._toplevel = v end
	function w:Raise() end
	function w:SetFrameLevel(l) self._level = l end
	function w:GetFrameLevel() return self._level or 1 end
	function w:SetClampedToScreen() end
	function w:SetClipsChildren() end
	function w:SetMovable() end
	function w:EnableMouse() end
	function w:EnableMouseWheel() end
	function w:RegisterForDrag() end
	function w:RegisterForClicks() end
	function w:StartMoving() end
	function w:StopMovingOrSizing() end
	function w:ClearAllPoints() self._points = {} end
	function w:SetAllPoints() end
	function w:SetPoint(pt, rel, relPt, x, y) self._points[#self._points + 1] = { pt, rel, relPt, x or 0, y or 0 } end
	function w:GetPoint(i) local p = self._points[i or 1]; if p then return p[1], p[2], p[3], p[4], p[5] end end
	function w:SetScript(ev, fn) self._scripts[ev] = fn end
	function w:HookScript(ev, fn)
		local prev = self._scripts[ev]
		self._scripts[ev] = function(...)
			if prev then prev(...) end
			fn(...)
		end
	end
	function w:GetScript(ev) return self._scripts[ev] end
	function w:Click(btn) if self._scripts.OnClick then self._scripts.OnClick(self, btn or "LeftButton") end end
	function w:RegisterEvent(ev)
		registeredEvents[ev] = registeredEvents[ev] or {}
		registeredEvents[ev][#registeredEvents[ev] + 1] = self
	end
	function w:SetTexture() end
	function w:SetTexCoord() end
	function w:SetVertexColor() end
	function w:SetRotation() end
	function w:SetThickness() end
	function w:SetStartPoint() end
	function w:SetEndPoint() end
	function w:SetFont() end
	function w:SetTextColor() end
	function w:SetJustifyH() end
	function w:SetShadowOffset() end
	function w:SetShadowColor() end
	function w:SetWordWrap() end
	function w:SetText(t)
		self._text = tostring(t or "")
		if self._kind == "EditBox" and self._scripts.OnTextChanged then
			self._scripts.OnTextChanged(self, false)
		end
	end
	function w:GetText() return self._text end
	function w:SetAutoFocus() end
	function w:SetMaxLetters() end
	function w:SetFocus() self._focused = true; if self._scripts.OnEditFocusGained then self._scripts.OnEditFocusGained(self) end end
	function w:ClearFocus() self._focused = false; if self._scripts.OnEditFocusLost then self._scripts.OnEditFocusLost(self) end end
	function w:HasFocus() return self._focused == true end
	function w:HighlightText() self._highlightedText = true end
	function w:GetStringWidth() return #self._text * 6 end
	function w:SetScrollChild(ch) self._scrollChild = ch end
	function w:SetVerticalScroll(v) self._scroll = v end
	function w:UpdateScrollChildRect() end
	function w:SetUnit() end
	function w:SetFacing() end
	function w:SetCamDistanceScale() end
	function w:TryOn() return true end
	function w:Dress() end
	function w:CreateTexture() return makeWidget("Texture", nil, self) end
	function w:CreateLine() return makeWidget("Line", nil, self) end
	function w:CreateFontString() return makeWidget("FontString", nil, self) end
	return w
end

_G.CreateFrame = function(kind, name, parent) return makeWidget(kind, name, parent) end
_G.UIParent = makeWidget("Frame", "UIParent", nil); _G.UIParent:SetSize(1920, 1080)
_G.Minimap = makeWidget("Frame", "Minimap", _G.UIParent); _G.Minimap:SetSize(140, 140)
_G.Minimap.GetZoom = function() return 2 end
_G.WorldMapFrame = makeWidget("Frame", "WorldMapFrame", _G.UIParent)
local mapCanvas = makeWidget("Frame", "WorldMapCanvas", _G.WorldMapFrame); mapCanvas:SetSize(1000, 668)
_G.WorldMapFrame.GetCanvas = function() return mapCanvas end
_G.WorldMapFrame.GetMapID = function() return 1436 end
_G.WorldMapFrame.GetCanvasScale = function() return 1 end
_G.WorldMapFrame.SetMapID = function() end
_G.WorldMapFrame:Hide()
_G.AuctionHouseFrame = makeWidget("Frame", "AuctionHouseFrame", _G.UIParent); _G.AuctionHouseFrame:Hide()
_G.AuctionHouseFrame.SelectBrowseResult = function() end
_G.AuctionHouseFrame.SearchBar = { SearchBox = makeWidget("EditBox", "MockAHSearchBox", _G.AuctionHouseFrame) }
local simShiftDown = false
_G.IsShiftKeyDown = function() return simShiftDown end
_G.CharacterFrame = makeWidget("Frame", "CharacterFrame", _G.UIParent); _G.CharacterFrame:Hide()
_G.CharacterFrameCloseButton = makeWidget("Button", "CharacterFrameCloseButton", _G.CharacterFrame)
_G.CharacterFrame.CloseButton = _G.CharacterFrameCloseButton
_G.GameTooltip = { SetOwner = function() end, SetText = function() end, AddLine = function() end, Show = function() end, Hide = function() end }
_G.STANDARD_TEXT_FONT = "Fonts\\ARKai_T.ttf"
_G.SlashCmdList = slashCommands
_G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }

local sim = {
	inCombat = false,
	inInstance = false,
	ahOpen = false,
	scanSent = {},
	browseSent = {},
	browseMoreCalls = 0,
	browseResults = {},
	browseFull = true,
	bidsPlaced = 0,
	ahResultCount = 1,
	pendingTimers = {},
}

_G.GetRealmName = function() return "" end
_G.UnitGUID = function() return "Player-0-SMOKE999" end
_G.UnitName = function() return "测试战士" end
_G.UnitRace = function() return "人类", "Human" end
_G.UnitClass = function() return "战士", "WARRIOR", 1 end
_G.UnitFactionGroup = function() return "Alliance" end
_G.UnitLevel = function() return 39 end
_G.GetMoney = function() return 254000 end
_G.GetServerTime = function() return 1765001000 end
_G.GetTime = function() return 100 end
_G.InCombatLockdown = function() return sim.inCombat end
_G.UnitAffectingCombat = function() return sim.inCombat end
_G.IsInInstance = function() return sim.inInstance, sim.inInstance and "party" or "none" end
_G.IsIndoors = function() return false end
_G.GetPlayerFacing = function() return 0.5 end
_G.GetCVar = function() return "0" end
_G.GetTalentTabInfo = function(i) return "Tab" .. i, "", (i == 1 and 30 or 0) end
_G.IsQuestFlaggedCompleted = function() return false end
_G.GetWeaponEnchantInfo = function() return false, 0, 0, 0, false, 0, 0, 0 end
_G.GetInventoryItemLink = function(_, slot)
	if slot == 16 then return "|cff1eff00|Hitem:1264:0:0:0:0:0:0:0|h[碎头者]|h|r" end
	if slot == 5  then return "|cff1eff00|Hitem:1273:0:0:0:0:0:0:0|h[森林链甲]|h|r" end
	if slot == 2  then return "|cff0070dd|Hitem:7746:0:0:0:0:0:0:0|h[泰坦项链]|h|r" end
	return nil
end
_G.GetInventoryItemID = function(_, slot)
	local l = _G.GetInventoryItemLink("player", slot)
	return l and tonumber(l:match("item:(%d+)")) or nil
end
_G.C_Item = {
	GetItemCount = function() return 0 end,
	GetItemStats = function() return nil end,
	GetItemInfo = function() return nil end,
}
_G.C_UnitAuras = { GetPlayerAuraBySpellID = function() return nil end, GetAuraDataByIndex = function() return nil end }
_G.C_SkillInfo = { GetSkillLineInfoByID = function(sid) if sid == 164 or sid == 185 then return { name = "prof", rank = 180, maxRank = 300, isHeader = false } end end }
local ns = {}
_G.C_Map = {
	GetBestMapForUnit = function() return 1436 end,
	GetPlayerMapPosition = function() return { x = 0.45, y = 0.55 } end,
	GetWorldPosFromMapPos = function(mid, vec)
		if ns.Zones and ns.Zones.MapToWorldStatic then
			local c, wx, wy = ns.Zones.MapToWorldStatic(mid, vec.x * 100, vec.y * 100)
			if c and wx and wy then return c, { x = wx, y = wy } end
		end
		return 0, { x = vec.x * 2000, y = vec.y * 2000 }
	end,
	GetMapPosFromWorldPos = function(_, vec, mapID)
		local b = ns.Zones and ns.Zones.Bounds and ns.Zones.Bounds[mapID or 1436]
		if b and b.bottom ~= b.top and b.right ~= b.left then
			return mapID or 1436, { x = (vec.y - b.left) / (b.right - b.left), y = (vec.x - b.top) / (b.bottom - b.top) }
		end
		return mapID or 1436, { x = vec.x / 2000, y = vec.y / 2000 }
	end,
}
_G.C_AuctionHouse = {
	IsThrottledMessageSystemReady = function() return true end,
	MakeItemKey = function(iid) return { itemID = iid } end,
	GetItemKeyInfo = function(k) return { itemID = k.itemID, isCommodity = false } end,
	SendSearchQuery = function(key) sim.scanSent[#sim.scanSent + 1] = key.itemID end,
	SendBrowseQuery = function(query) sim.browseSent[#sim.browseSent + 1] = query end,
	GetNumBrowseResults = function() return #sim.browseResults end,
	GetBrowseResultInfo = function(i) return sim.browseResults[i] end,
	HasFullBrowseResults = function() return sim.browseFull end,
	RequestMoreBrowseResults = function() sim.browseMoreCalls = sim.browseMoreCalls + 1 end,
	GetNumItemSearchResults = function() return sim.ahResultCount end,
	HasFullItemSearchResults = function() return true end,
	GetItemSearchResultInfo = function() return { auctionID = 7777, buyoutAmount = 32000 } end,
	PlaceBid = function(aid, amt) if aid == 7777 and amt == 32000 then sim.bidsPlaced = sim.bidsPlaced + 1 end end,
}
_G.C_Timer = {
	After = function(delay, fn)
		if (delay or 0) >= 2.0 then
			sim.pendingTimers[#sim.pendingTimers + 1] = fn
		else
			fn()
		end
	end,
}
_G.GearForgeDB = nil

local function fireWowEvent(ev, ...)
	for _, f in ipairs(registeredEvents[ev] or {}) do
		if f._scripts.OnEvent then f._scripts.OnEvent(f, ev, ...) end
	end
end

-- 1. Load EVERY file from GearForge.toc in exact TOC order
local loadedCount = 0
for line in io.lines(ROOT .. "/GearForge.toc") do
	line = line:gsub("\r", "")
	if line ~= "" and not line:match("^#") then
		local rel = line:gsub("\\", "/")
		local fn = assert(loadfile(ROOT .. "/" .. rel), "Failed to load " .. rel)
		fn("GearForge", ns)
		loadedCount = loadedCount + 1
	end
end
check(loadedCount >= 24, "Loaded all " .. loadedCount .. " files from GearForge.toc cleanly")

-- Errors from protected event listeners and timers must fail this suite too.
ns.ReportError = function(event, err) check(false, tostring(event) .. " " .. tostring(err)) end

-- 2. Simulate PLAYER_LOGIN -> Verify Opt-In Idle Zero-Disturbance Contract
fireWowEvent("PLAYER_LOGIN")
check(ns.Navigator.IsNavActive() == false, "Post-login navActive == false")
check(_G.GearForgeArrowFrame ~= nil and not _G.GearForgeArrowFrame:IsShown(), "Arrow MUST be hidden after login")
check(_G.GearForgeMainWindow ~= nil and not _G.GearForgeMainWindow:IsShown(), "MainWindow starts hidden (zero disturbance)")
check(_G.GearForgeMinimapButton ~= nil and _G.GearForgeMinimapButton:IsShown(), "Minimap button created and shown")
check(_G.GearForgeCharFrameBtn ~= nil and _G.GearForgeCharFrameBtn:IsShown(), "CharacterFrame header launcher button created and attached")
_G.CharacterFrame:Show()
_G.GearForgeCharFrameBtn:Click("RightButton")
check(not _G.CharacterFrame:IsShown(), "Clicking CharacterFrame button closes CharacterFrame so it never blocks MainWindow")
check(_G.GearForgeMainWindow:IsShown() and ns.GetDB().ui.activeTab == "routes" and ns.MainWindow.GetRouteMode() == "dungeon",
	"Right-clicking CharacterFrame button opens 获取路线 -> 下副本")
_G.CharacterFrame:Show()
_G.GearForgeCharFrameBtn:Click("LeftButton")
check(not _G.CharacterFrame:IsShown() and _G.GearForgeMainWindow:IsShown(),
	"Left-clicking CharacterFrame button closes CharacterFrame and shows MainWindow")
ns.MainWindow.Hide()
check(_G.GearForgeHintBanner ~= nil and _G.GearForgeHintBanner:IsShown(), "Idle HintBanner shown outdoors out of combat with high-value upgrades")

-- Combat hides HintBanner
sim.inCombat = true
fireWowEvent("PLAYER_REGEN_DISABLED")
check(not _G.GearForgeHintBanner:IsShown(), "HintBanner hides during combat")
sim.inCombat = false
fireWowEvent("PLAYER_REGEN_ENABLED")
check(_G.GearForgeHintBanner:IsShown(), "HintBanner returns after leaving combat")

-- Instance hides HintBanner
sim.inInstance = true
ns.HintBanner.Refresh()
check(not _G.GearForgeHintBanner:IsShown(), "HintBanner hides inside dungeons/instances")
sim.inInstance = false
ns.HintBanner.Refresh()

-- 3. Open MainWindow via /gf and exercise ALL 4 tabs
local slash = slashCommands["GEARFORGE"]
check(type(slash) == "function", "/gf slash handler registered")
slash("")
check(_G.GearForgeMainWindow:IsShown(), "/gf opens GearForgeMainWindow")
check(not _G.GearForgeHintBanner:IsShown(), "HintBanner hides while MainWindow is open")

for _, tab in ipairs({ "gear", "routes", "enchant", "food", "camp", "cart" }) do
	ns.MainWindow.OpenTab(tab)
	check(ns.GetDB().ui.activeTab == tab, "Switched cleanly to tab: " .. tab)
end
-- Exercise all 3 Acquisition Route sub-tabs: 做任务 / 用钱买 / 下副本 + mode toggles
ns.MainWindow.OpenTab("quest")
check(ns.MainWindow.GetRouteMode() == "quest", "OpenTab('quest') opens 做任务 route summary")
_G.GearForgeMainWindow._modeBtn:Click("LeftButton") -- switch 按地区汇总 -> 按提升排行
_G.GearForgeMainWindow._modeBtn:Click("LeftButton") -- switch back 按地区汇总
ns.MainWindow.OpenTab("ah")
check(ns.MainWindow.GetRouteMode() == "ah", "OpenTab('ah') opens 用钱买 route summary")
check(_G.GearForgeAHSummaryCard ~= nil and _G.GearForgeAHSummaryCard:IsShown() and _G.GearForgeAHSummaryCard._line1:GetText():find("推荐总花费", 1, true) ~= nil,
	"用钱买 tab displays prominent 推荐总花费 summary card")
ns.MainWindow.OpenTab("dungeon")
check(ns.MainWindow.GetRouteMode() == "dungeon", "OpenTab('dungeon') opens 下副本 route summary")

-- 3.5 Exercise Paperdoll 17 slots, 3D Try-On, and Per-Slot Source Filters
ns.MainWindow.OpenTab("gear")
check(_G.GearForgePaperdollPanel ~= nil and _G.GearForgePaperdollPanel:IsShown(), "PaperdollPanel created and shown inside MainWindow")
check(_G.GearForgeSlotBtn16 ~= nil and _G.GearForgeSlotBtn3 ~= nil and _G.GearForgeSlotBtn2 ~= nil, "Paperdoll creates Head/Neck/Shoulder/MainHand slot buttons")
_G.GearForgeSlotBtn3:Click("LeftButton")
check(ns.MainWindow.GetSelectedSlot() == 3, "Clicking Shoulder Paperdoll slot selects slot 3")
_G.GearForgeSlotBtn16:Click("LeftButton")
check(ns.MainWindow.GetSelectedSlot() == 16, "Clicking MainHand Paperdoll slot selects slot 16")
for _, fk in ipairs({ "all", "quest", "ah", "dungeon", "raid", "all" }) do
	ns.MainWindow.SetSourceFilter(fk)
end
-- Exercise Lv.60 Endgame UI mode (adaptive 含团本/军衔 toggle & raid tab rendering!)
local origUnitLevel = _G.UnitLevel
_G.UnitLevel = function() return 60 end
ns.UpgradeAggregator.RunAudit()
ns.MainWindow.SelectSlot(7)
ns.MainWindow.Refresh()
check(_G.GearForgeMainWindow._upBtn._label:GetText() == "含团本/军衔",
	"At Lv.60, right filter toggle adapts to 含团本/军衔")
ns.MainWindow.SetIncludeEndgame(false)
ns.MainWindow.SetIncludeEndgame(true)
ns.MainWindow.SetSourceFilter("raid")
ns.MainWindow.SetSourceFilter("all")
_G.UnitLevel = origUnitLevel
ns.UpgradeAggregator.RunAudit()
ns.MainWindow.SelectSlot(16)

-- 3.6 Exercise Global All-Item Search Box & /gf find command!
check(_G.GearForgeSearchBar ~= nil and _G.GearForgeSearchBox ~= nil, "Global GearForgeSearchBar & EditBox created inside MainWindow")
slash("find 坏帽子")
check(ns.MainWindow.GetSearchQuery() == "坏帽子" and _G.GearForgeMainWindow:IsShown(), "/gf find 坏帽子 opens MainWindow in global search mode")
check(_G.GearForgeMainWindow._rTitle:GetText():find("坏帽子", 1, true) ~= nil, "Search header displays active query '坏帽子'")
check(_G.GearForgeMainWindow._clearSearchBtn:IsShown(), "Clear search button shows when search query is active")
ns.MainWindow.SetSearchOnlyUsable(true)
check(_G.GearForgeMainWindow._searchScopeBtn._label:GetText() == "仅本职业", "Scope toggle flips cleanly to 仅本职业")
ns.MainWindow.SetSearchOnlyUsable(false)
check(_G.GearForgeMainWindow._searchScopeBtn._label:GetText() == "全职业", "Scope toggle flips cleanly back to 全职业")
ns.MainWindow.SetSearchOnlyUpgrades(true)
ns.MainWindow.SetSearchOnlyUpgrades(false)
ns.MainWindow.SetSourceFilter("quest")
ns.MainWindow.SetSourceFilter("raid")
ns.MainWindow.SetSourceFilter("all")
_G.GearForgeMainWindow._clearSearchBtn:Click("LeftButton")
check(ns.MainWindow.GetSearchQuery() == "" and not _G.GearForgeMainWindow._clearSearchBtn:IsShown(), "Clicking 清空 exits global search cleanly")

check(ns.PaperdollPanel.TryOn(6975, "旋风之斧") == true, "3D DressUpModel TryOn executes cleanly")
ns.PaperdollPanel.ResetModel()

-- 4. Opt-in Navigation activation -> Multi-Step Route, Arrow [下一步], WorldMap & Minimap; /gf stop silences all!
slash("nav")
check(ns.Navigator.IsNavActive() == true, "/gf nav activates navigation")
check(_G.GearForgeArrowFrame:IsShown(), "Arrow shows when navActive == true")

-- Test multi-step long-distance journey UI (Westfall -> Scarlet Monastery) + [下一步] button + WorldMap render!
ns.Navigator.StartNav({ mapID = 1420, x = 85.4, y = 32.0, title = "血色修道院入口", kind = "dungeon" })
local navSt = ns.NavBridge.GetState()
check(navSt and navSt.steps and #navSt.steps >= 2, "Long-distance StartNav generates multi-step route (" .. tostring(navSt and navSt.steps and #navSt.steps or 0) .. " steps)")
ns.Arrow.OnUpdate(0.05)
check(_G.GearForgeArrowFrame._nextBtn:IsShown(), "Arrow HUD displays [下一步] button on multi-step route")
local idxBefore = navSt.stepIndex
_G.GearForgeArrowFrame._nextBtn:Click("LeftButton")
check(ns.NavBridge.GetState().stepIndex == idxBefore + 1, "Clicking Arrow [下一步] advances stepIndex cleanly")

_G.WorldMapFrame:Show()
if _G.GearForgeMapOverlay and _G.GearForgeMapOverlay._scripts.OnUpdate then
	_G.GearForgeMapOverlay._scripts.OnUpdate(_G.GearForgeMapOverlay, 0.05)
end
if _G.GearForgeMinimapOverlay and _G.GearForgeMinimapOverlay._scripts.OnUpdate then
	_G.GearForgeMinimapOverlay._scripts.OnUpdate(_G.GearForgeMinimapOverlay, 0.1)
end

slash("stop")
check(ns.Navigator.IsNavActive() == false, "/gf stop returns to idle standby")
check(not _G.GearForgeArrowFrame:IsShown(), "Arrow hides immediately on /gf stop")

do
	local ticker, radar, arrow = GearForgeNavigationTicker, GearForgeMinimapOverlay, GearForgeArrowFrame
	local oldPos, oldInside, oldShown = _G.UnitPosition, sim.inInstance, ns.GetDB().ui.arrowShown
	local function idle()
		return ticker and not ticker:GetScript("OnUpdate")
			and radar and not radar:GetScript("OnUpdate") and not radar:IsShown()
	end
	check(idle(), "Manual stop detaches both the navigation ticker and minimap radar")
	ns.Navigator.StartNav({mapID=1436, x=50, y=55, title="同区域"})
	check(ticker:GetScript("OnUpdate") and radar:GetScript("OnUpdate") and radar:IsShown(),
		"Starting another route restores both updates")
	sim.inInstance = true
	_G.UnitPosition = function() return 10, 10, 0, 33 end
	fireWowEvent("ZONE_CHANGED_NEW_AREA")
	check(not arrow:IsShown() and ns.Navigator.IsNavActive(), "Instance entry hides only the arrow")
	sim.inInstance, _G.UnitPosition = oldInside, oldPos
	fireWowEvent("PLAYER_ENTERING_WORLD")
	check(arrow:IsShown(), "Leaving an instance restores the arrow on an active walking leg")

	slash("arrow")
	check(not arrow:IsShown() and ns.Navigator.IsNavActive(), "Hiding the arrow keeps navigation running")
	local c, wx, wy = ns.Zones.MapToWorldStatic(1436, 50, 55)
	_G.UnitPosition = function() return wx, wy, 0, c end
	for _ = 1, 10 do
		for _, frame in ipairs({ticker, radar, arrow}) do
			local update = frame:GetScript("OnUpdate")
			if update and frame:IsShown() then update(frame, 0.1) end
		end
	end
	check(not ns.Navigator.IsNavActive() and idle(), "Hidden-arrow arrival stops navigation and removes idle updates")
	_G.UnitPosition, ns.GetDB().ui.arrowShown = oldPos, oldShown
	ns.Navigator.StopNav(true)
end

-- 5. Auction House Companion Panel: Shopping List 1-Click Buy + Throttled BOE Scan Flow
_G.AuctionHouseFrame:Show()
-- Pre-seed another character's watchlist AND a ShoppingList item (Main -> Bank Alt flow!)
ns.GetDB().sharedWatchlist["Player-0-OTHERMAIN"] = {
	name = "陌上猛虎", className = "战士", level = 39, specName = "武器战",
	updatedAt = 1765000900, items = { 3840, 6975 }, boeCount = 1, matCount = 1,
}
ns.ShoppingList.ClearAll()
ns.ShoppingList.Add({ itemID = 3840, name = "强击护手", qty = 1, kind = "ah", slotName = "手部" })
ns.ShoppingList.Add({ itemID = 3841, name = "绿铁护腕", qty = 1, kind = "ah", slotName = "手腕" })
fireWowEvent("AUCTION_HOUSE_SHOW")
check(_G.GearForgeAHCompanion ~= nil and _G.GearForgeAHCompanion:IsShown(), "AHCompanion docks and shows on AUCTION_HOUSE_SHOW")
check(ns.AHCompanion.GetMode() == "cart", "AHCompanion auto-opens in Shopping List (cart) mode when items are pending")

-- Test live searching state + out-of-stock auto-skip!
_G.GearForgeAHCompanion._heroBuyBtn:Click("LeftButton")
check(_G.GearForgeAHCompanion._heroBuyBtn._label:GetText():find("正在拍卖行查询", 1, true) ~= nil, "Hero CTA shows searching state immediately on click")
sim.ahResultCount = 0
fireWowEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3840 })
check(_G.GearForgeAHCompanion._heroBuyBtn._label:GetText():find("暂无货", 1, true) ~= nil, "Hero CTA flips to out-of-stock skip prompt when AH has 0 listings")
-- Click skip -> jumps cleanly to next queued item (3841), receives listing, and 1-click buys!
sim.ahResultCount = 1
_G.GearForgeAHCompanion._heroBuyBtn:Click("LeftButton")
fireWowEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3841 })
check(_G.GearForgeAHCompanion._heroBuyBtn._label:GetText():find("一键购买", 1, true) ~= nil, "Hero CTA flips to 一键购买 on AH_LISTING_READY")
_G.GearForgeAHCompanion._heroBuyBtn:Click("LeftButton")
check(sim.bidsPlaced == 1 and ns.ShoppingList.GetPendingCount() == 2, "Clicking 一键购买 waits for a receipt")
fireWowEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 7777)
check(ns.ShoppingList.GetPendingCount() == 1, "Only the matching auction receipt marks the row bought")

-- Tiered order: display exact copper, reject rapid clicks, require the final amount.
do
	local PE, SL, AH = ns.PriceEngine, ns.ShoppingList, _G.C_AuctionHouse
	SL.ClearAll()
	local row = SL.Add({ itemID = 11137, qty = 5 })
	local hero = _G.GearForgeAHCompanion._heroBuyBtn
	local oldSelect = AuctionHouseFrame.SelectBrowseResult
	AuctionHouseFrame.SelectBrowseResult = function() error("mock selection failed") end
	hero:Click()
	check(PE.GetSearchState().status == "error" and hero:GetScript("OnClick") ~= nil, "Failed native search immediately restores retry")
	AuctionHouseFrame.SelectBrowseResult = oldSelect
	hero:Click()
	local sent, confirmed = 0, 0
	AH.GetNumCommoditySearchResults = function() return 2 end
	AH.GetCommoditySearchResultInfo = function(_, i)
		return i == 1 and { unitPrice = 1, quantity = 1 } or { unitPrice = 25, quantity = 4 }
	end
	AH.StartCommoditiesPurchase = function() sent = sent + 1 end
	AH.ConfirmCommoditiesPurchase = function() confirmed = confirmed + 1 end
	fireWowEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 11137)
	check(hero._label:GetText():find("1银1铜", 1, true), "Hero displays tiered total to the copper")
	hero:Click()
	hero:Click()
	check(sent == 1 and confirmed == 0, "Waiting for a quote locks the hero button")
	fireWowEvent("COMMODITY_PRICE_UPDATED", 30, 150)
	check(confirmed == 0 and hero._label:GetText():find("确认支付 1银50铜", 1, true), "A quote update only presents the exact confirmation price")
	hero:Click()
	hero:Click()
	check(confirmed == 1 and row.bought == 0, "Double clicking confirmation sends one request and waits")
	fireWowEvent("COMMODITY_PURCHASED", 11137, 5)
	check(row.bought == 5, "Matching commodity receipt updates the active cart row")
	SL.ClearAll()
end

-- Verify Cart Tab now exposes BOTH 扫描清单物价 AND 全扫武器+护甲 clearly!
check(_G.GearForgeAHCompanion._cartFullGearBtn ~= nil and _G.GearForgeAHCompanion._cartFullGearBtn._label:GetText() == "全扫武器+护甲",
	"Cart tab displays dedicated 全扫武器+护甲 button alongside 扫描清单物价")

-- Switch to BOE mode, test quick filters & Full AH Category Browse Scan (Weapons + Armor, multi-page!)
ns.AHCompanion.OpenBOE()
check(_G.GearForgeAHCompanion._altScanBtn:IsShown(), "AHCompanion BOE mode displays cross-character proxy scan button")
for _, fk in ipairs({ "priced", "sa", "all" }) do
	ns.AHCompanion.SetBOEFilter(fk)
	check(ns.AHCompanion.GetBOEFilter() == fk, "AHCompanion BOE filter switches cleanly to " .. fk)
end

-- Test /gf scan -> Full AH Browse Scan: Category 1 Weapons (2 pages) -> Category 2 Armor (1 page)
sim.browseSent = {}
sim.browseMoreCalls = 0
sim.browseFull = false
slash("scan")
check(#sim.browseSent == 1 and sim.browseSent[1].itemClassFilters[1].classID == 2,
	"/gf scan starts Full AH Category Browse Scan with Category 1 = Weapons (classID=2)")
check(_G.GearForgeAHCompanion._progBar:IsShown() and _G.GearForgeAHCompanion._progBar._text:GetText():find("全扫", 1, true) ~= nil,
	"Visual scan progress bar clearly shows 全扫 category progress during full browse scan")
sim.browseResults = { { itemKey = { itemID = 11137 }, minPrice = 8 } }
sim.browseFull = true
fireWowEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
check(#sim.browseSent == 1 and ns.PriceEngine.GetScanStatus().page == 0 and not ns.PriceEngine.IsOutOfStock(1982),
	"Unrelated material page cannot complete the active weapons category")
sim.browseFull = false
-- Page 1 of Weapons (not full yet -> triggers RequestMoreBrowseResults!)
sim.browseResults = {
	{ itemKey = { itemID = 1982 }, minPrice = 48000 },
}
fireWowEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
check(sim.browseMoreCalls == 1, "Multi-page browse scan calls RequestMoreBrowseResults when HasFullBrowseResults() is false")
-- Page 2 of Weapons (full -> advances automatically to Category 2 Armor!)
sim.browseFull = true
local addedWeapons = { { itemKey = { itemID = 2877 }, minPrice = 52000 } }
sim.browseResults[2] = addedWeapons[1]
fireWowEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", addedWeapons)
check(#sim.browseSent == 2 and sim.browseSent[2].itemClassFilters[1].classID == 4,
	"After Weapons complete, Full AH Browse Scan automatically advances to Category 2 = Armor (classID=4)")
-- Page 1 of Armor (full -> finishes cleanly, records observed prices without inferring missing stock)
sim.browseResults = {
	{ itemKey = { itemID = 3840 }, minPrice = 29000 },
}
fireWowEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
check(not ns.PriceEngine.IsScanning(), "Full AH Browse Scan completes cleanly after Weapons + Armor")
check(ns.PriceEngine.GetUnitPrice(1982) == 48000 and ns.PriceEngine.GetUnitPrice(2877) == 52000 and ns.PriceEngine.GetUnitPrice(3840) == 29000,
	"Full AH Browse Scan records all multi-page weapon and armor live prices")
check(not ns.PriceEngine.IsOutOfStock(250498),
	"An unauthenticated category page cannot prove unseen armor is out of stock")
check(not _G.GearForgeAHCompanion._progBar:IsShown(), "Visual scan progress bar hides cleanly when browse scan finishes")
check(_G.GearForgeAHCompanion._exportBtn == nil, "Auctionator export button removed cleanly from AHCompanion")

-- Also verify graceful fallback: if SendBrowseQuery returns 0 results across all categories, falls back to SendSearchQuery!
local beforeFallback = #sim.scanSent
sim.browseSent = {}
sim.browseResults = {}
sim.browseFull = true
slash("scan")
fireWowEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") -- Weapons empty
fireWowEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") -- Armor empty -> triggers fallback SendSearchQuery!
check(#sim.scanSent > beforeFallback, "Empty browse scan gracefully falls back to item-by-item SendSearchQuery")
local firstSent = sim.scanSent[#sim.scanSent]
fireWowEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = firstSent })
check(ns.PriceEngine.GetUnitPrice(firstSent) == 32000, "ITEM_SEARCH_RESULTS_UPDATED caches buyout price cleanly")
ns.PriceEngine.CancelScan()
check(not _G.GearForgeAHCompanion._progBar:IsShown(), "Visual scan progress bar hides on scan cancel")

-- Switch to Tab 3 (食药排行): verify full beneficial food scan, category pills & sort switching
ns.AHCompanion.OpenFood("food")
check(ns.AHCompanion.GetMode() == "food" and _G.GearForgeAHCompanion._foodDeck:IsShown(),
	"AHCompanion opens Tab 3 (食药排行) cleanly")
for _, cat in ipairs({ "elixir", "weapon", "food" }) do
	ns.AHCompanion.SetFoodCategory(cat)
	check(ns.AHCompanion.GetFoodCategory() == cat, "AHCompanion food category switches to " .. cat)
end
for _, sm in ipairs({ "power", "cheap", "value" }) do
	ns.AHCompanion.SetFoodSort(sm)
	check(ns.AHCompanion.GetFoodSort() == sm, "AHCompanion food sort switches to " .. sm)
end
local beforeFoodScan = #sim.scanSent
slash("scan food")
check(#sim.scanSent > beforeFoodScan and _G.GearForgeAHCompanion._progBar:IsShown(),
	"/gf scan food triggers full beneficial food batch scan with live progress bar")
ns.PriceEngine.CancelScan()

-- The scan progress bar must not rebuild both food lists per item.
do
	local companion, main = ns.AHCompanion, ns.MainWindow
	main.OpenTab("food")
	local refresh, refreshMain = companion.Refresh, main.Refresh
	local count, countMain = 0, 0
	companion.Refresh = function(...) count = count + 1; return refresh(...) end
	main.Refresh = function(...) countMain = countMain + 1; return refreshMain(...) end
	local ids = {}
	for i = 1, 50 do ids[i] = 300000 + i end
	-- Queue real delays so the audit debounce can expire between early and late
	-- results. Keep the delayed timeout callbacks, including after completion.
	local now, timers, queries = 0, {}, 0
	local after, send = C_Timer.After, C_AuctionHouse.SendSearchQuery
	C_Timer.After = function(delay, fn)
		timers[#timers+1] = { at = now + delay, fn = fn }
	end
	C_AuctionHouse.SendSearchQuery = function(key)
		queries = queries + 1
		C_Timer.After(0.05, function() fireWowEvent("ITEM_SEARCH_RESULTS_UPDATED", key) end)
	end
	local beforeSnapshot = ns.UpgradeAggregator.GetReport().snapshot
	ns.PriceEngine.StartBatchScan(ids)
	for step = 1, 1000 do
		if #timers == 0 then break end
		local first = 1
		for i = 2, #timers do
			if timers[i].at < timers[first].at then first = i end
		end
		local task = table.remove(timers, first)
		now = task.at
		task.fn()
	end
	C_Timer.After, C_AuctionHouse.SendSearchQuery = after, send
	check(#timers == 0 and queries == 50 and ns.PriceEngine.GetScanStatus().live == 50,
		"Fifty live responses complete cleanly despite the intervening timeout callbacks")
	check(ns.UpgradeAggregator.GetReport().snapshot.slots == beforeSnapshot.slots,
		"Price scan reuses the inspected equipment")
	check(count <= 4 and countMain <= 3 and not ns.PriceEngine.IsScanning(),
		string.format("50 background prices refresh only at scan boundaries (assistant %d, main %d)", count, countMain))
	check(not ns.PriceEngine.GetReadyListing(ids[50]), "Background scans never arm the last item for payment")
	local before = count
	ns.Fire("BUFFS_UPDATED")
	check(count == before + 1, "Visible food view repaints on a buff-only update")
	companion.Refresh, main.Refresh = refresh, refreshMain
end

-- Also verify MainWindow Food Tab Simulated Stackable Buff Bar & full ranking deck
ns.MainWindow.OpenTab("food")
check(_G.GearForgeFoodBuffBar ~= nil and _G.GearForgeFoodBuffBar:IsShown(),
	"MainWindow food tab renders pinned Simulated Stackable Buff Bar")
check(_G.GearForgeFoodHeaderCard ~= nil and _G.GearForgeFoodHeaderCard:IsShown(),
	"MainWindow food tab renders pinned Food Header Card below Buff Bar")
check(not _G.GearForgeSearchBar:IsShown(),
	"Global gear search bar hides cleanly on non-gear tabs to maximize buff/list space")
check(_G.GearForgeBuffSimSlot1 ~= nil and _G.GearForgeBuffSimSlot1:IsShown(),
	"Simulated Buff Bar creates clickable buff slot icons")
-- Left-Click filters the list below to THAT exact buff slot (best-first!) & clicking again clears filter
_G.GearForgeBuffSimSlot1:Click("LeftButton")
check(ns.MainWindow.GetSelectedBuffSlot() == "well_fed" and _G.GearForgeMainWindow._rTitle:GetText():find("筛选增益", 1, true) ~= nil,
	"Left-clicking Buff Bar icon filters list below to that exact buff channel")
check(_G.GearForgeMainWindow._modeBtn._label:GetText() == "排序:最高提升",
	"Clicking a buff slot defaults to 排序:最高提升 (best-first)")
_G.GearForgeBuffSimSlot1:Click("LeftButton")
check(ns.MainWindow.GetSelectedBuffSlot() == nil, "Left-clicking selected buff slot again clears filter back to full category")
-- Right-Click toggles slot ON/OFF in simulated Buff Total!
local titleBefore = _G.GearForgeFoodBuffBar._title:GetText()
_G.GearForgeBuffSimSlot1:Click("RightButton")
check(_G.GearForgeFoodBuffBar._title:GetText() ~= titleBefore,
	"Right-clicking a buff slot toggles it in the simulator & updates header count")
_G.GearForgeBuffSimSlot1:Click("RightButton")
ns.ShoppingList.ClearAll()
_G.GearForgeFoodBuffBar._addAllBtn:Click("LeftButton")
check(ns.ShoppingList.GetPendingCount() > 0,
	"Clicking 补缺入清单 adds missing buff consumables to Shopping List in 1 click")
ns.ShoppingList.ClearAll()
ns.MainWindow.SetFoodCategory("elixir")
ns.MainWindow.SetFoodSortMode("cheap")
ns.MainWindow.SetFoodCategory("food")
ns.MainWindow.SetFoodSortMode("value")
ns.MainWindow.Hide()

-- Passive AH browse capture test (outside batch/browse scan: UPDATED + ADDED!)
sim.browseResults = {
	{ itemKey = { itemID = 14753 }, minPrice = 18500 },
	{ itemKey = { itemID = 250498 }, minPrice = 42000 },
}
fireWowEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
check(ns.PriceEngine.GetUnitPrice(14753) == 18500 and ns.PriceEngine.GetUnitPrice(250498) == 42000,
	"Passive AUCTION_HOUSE_BROWSE_RESULTS_UPDATED caches all visible AH prices even outside batch scan")
fireWowEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", { { itemKey = { itemID = 14753 }, minPrice = 16200 } })
check(ns.PriceEngine.GetUnitPrice(14753) == 16200,
	"Passive AUCTION_HOUSE_BROWSE_RESULTS_ADDED caches scrolled/paged AH prices cleanly")

-- Per-slot BOE scan button + Right-Click AH direct search / Shift+Right-Click copy popup test!
local beforeSlotScan = #sim.scanSent
ns.MainWindow.OpenTab("gear")
ns.MainWindow.SelectSlot(1)
ns.MainWindow.SetSourceFilter("ah")
check(_G.GearForgeMainWindow._modeBtn._label:GetText() == "扫本槽装绑",
	"Slot Browser AH filter switches header button to 扫本槽装绑 when AH is open")
-- Find first visible candidate card in scroll child
local firstCand
for _, ch in ipairs(_G.GearForgeMainWindow._child._children or {}) do
	if ch._icBtn and ch._icBtn._itemID and ch:IsShown() then
		firstCand = ch
		break
	end
end
check(firstCand ~= nil, "Slot Browser renders visible candidate cards for Right-Click test")
if firstCand then
	local expID, expName = firstCand._icBtn._itemID, firstCand._icBtn._itemName
	-- Case 1: AH is OPEN -> Right-Click searches item directly in AH & fills SearchBox!
	simShiftDown = false
	firstCand:Click("RightButton")
	check(ns.PriceEngine.GetSearchState().itemID == expID,
		"Right-clicking a gear card while AH is open directly triggers AH search for that item")
	check(_G.AuctionHouseFrame.SearchBar.SearchBox:GetText() == expName,
		"Right-click AH search also fills Blizzard AuctionHouseFrame SearchBox with exact item name")
	-- Case 2: AH is OPEN + Shift+Right-Click -> opens pre-selected Quick Copy Popup!
	simShiftDown = true
	firstCand:Click("RightButton")
	simShiftDown = false
	check(_G.GearForgeCopyPopup ~= nil and _G.GearForgeCopyPopup:IsShown()
		and _G.GearForgeCopyBox:GetText() == expName and _G.GearForgeCopyBox._highlightedText == true,
		"Shift+Right-Click while AH is open shows Quick Copy Popup with pre-highlighted item name")
	_G.GearForgeCopyPopup:Hide()
end
_G.GearForgeMainWindow._modeBtn:Click("LeftButton")
check(#sim.scanSent > beforeSlotScan, "Clicking 扫本槽装绑 scans visible BOEs in selected slot")
ns.PriceEngine.CancelScan()
ns.MainWindow.SetSourceFilter("all")
ns.MainWindow.Hide()

-- Case 3: AH is CLOSED -> Right-clicking a gear card directly opens Quick Copy Popup!
_G.AuctionHouseFrame:Hide()
ns.MainWindow.OpenTab("gear")
ns.MainWindow.SelectSlot(1)
ns.MainWindow.SetSourceFilter("ah")
if firstCand then
	firstCand:Click("RightButton")
	check(_G.GearForgeCopyPopup ~= nil and _G.GearForgeCopyPopup:IsShown()
		and _G.GearForgeCopyBox:GetText() == firstCand._icBtn._itemName,
		"Right-clicking a gear card while AH is closed directly opens Quick Copy Popup")
end
ns.MainWindow.SetSourceFilter("all")
ns.MainWindow.Hide()
check(not (_G.GearForgeCopyPopup and _G.GearForgeCopyPopup:IsShown()), "Quick Copy Popup hides cleanly when MainWindow closes")
_G.AuctionHouseFrame:Show()

local beforeAlt = #sim.scanSent
slash("scan alt")
check(#sim.scanSent > beforeAlt, "/gf scan alt triggers cross-character proxy scan")

_G.AuctionHouseFrame:Hide()
fireWowEvent("AUCTION_HOUSE_CLOSED")
check(not _G.GearForgeAHCompanion:IsShown(), "AHCompanion hides cleanly on AUCTION_HOUSE_CLOSED")
check(not ns.PriceEngine.IsScanning(), "AH scan auto-cancels on AUCTION_HOUSE_CLOSED")

-- 5.5 CraftForge Co-Existence Smart Docking & Compact Switcher Bar Test (Zero Overlap!)
local mockCF = makeWidget("Frame", "CraftForgeAuctionSidebar", _G.UIParent)
mockCF:SetSize(320, 460)
mockCF._right = 1160
mockCF:Show()
_G.AuctionHouseFrame:Show()
-- Case A: Wide screen (1920px -> 1160 + 6 + 336 = 1502 <= 1912) -> side-by-side right of CraftForge!
_G.UIParent._right = 1920
fireWowEvent("AUCTION_HOUSE_SHOW")
local _, relWide = _G.GearForgeAHCompanion:GetPoint(1)
check(relWide == mockCF and _G.GearForgeAHCompanion:IsShown() and mockCF:IsShown(),
	"Wide screen docks GearForge side-by-side right of CraftForgeAuctionSidebar")
check(not (_G.GearForgeAHDockSwitcher and _G.GearForgeAHDockSwitcher:IsShown()),
	"Switcher stays hidden when side-by-side fits")

-- Case B: Compact screen (1280px -> 1502 > 1272) -> compact switcher bar, NEVER both overlapping!
_G.UIParent._right = 1280
ns.AHCompanion.Refresh()
check(_G.GearForgeAHDockSwitcher ~= nil and _G.GearForgeAHDockSwitcher:IsShown(),
	"Compact screen shows CraftForge/GearForge switcher bar above sidebar")
check(_G.GearForgeAHCompanion:IsShown() ~= mockCF:IsShown(),
	"Compact screen guarantees ZERO overlap (exactly one sidebar visible at a time)")
_G.GearForgeAHDockSwitcher._gfBtn:Click("LeftButton")
check(_G.GearForgeAHCompanion:IsShown() and not mockCF:IsShown(), "Clicking 战备工坊 tab switches to GearForge cleanly")
_G.GearForgeAHDockSwitcher._cfBtn:Click("LeftButton")
check(mockCF:IsShown() and not _G.GearForgeAHCompanion:IsShown(), "Clicking 匠途工坊 tab switches back to CraftForge cleanly")

_G.AuctionHouseFrame:Hide()
fireWowEvent("AUCTION_HOUSE_CLOSED")
check(not _G.GearForgeAHDockSwitcher:IsShown(), "Switcher hides cleanly on AUCTION_HOUSE_CLOSED")
_G.CraftForgeAuctionSidebar = nil
_G.UIParent._right = 1920

-- 6. Typography scale upgrade + Unified UI Scale Switcher & /gf scale verification
check(_G.GearForgeMainWindow._charTitle._gfFontSize == 14, "Typography upgrade maps size 12 titles cleanly to 14px")
check(_G.GearForgeMainWindow._charSub._gfFontSize == 12, "Typography upgrade maps size 10 sublines cleanly to 12px")
check(_G.GearForgeScaleBtn ~= nil and _G.GearForgeScaleBtn._label._gfFontSize == 12, "Footer scale switcher button exists with crisp 12px button label")
_G.GearForgeScaleBtn:Click("LeftButton")
check(math.abs(ns.GetUIScale() - 1.15) < 0.001, "Clicking footer 缩放 button cycles 100% -> 115%")
check(math.abs(_G.GearForgeMainWindow._scale - 1.15) < 0.001
	and math.abs(_G.GearForgeAHCompanion._scale - 1.15) < 0.001
	and math.abs(_G.GearForgeHintBanner._scale - 1.15) < 0.001
	and math.abs(_G.GearForgeArrowFrame._scale - 1.15) < 0.001,
	"UI_SCALE_CHANGED synchronizes scale across MainWindow, AHCompanion, HintBanner, and Arrow")
slash("scale 125")
check(math.abs(ns.GetUIScale() - 1.25) < 0.001 and _G.GearForgeScaleBtn._label:GetText() == "缩放 125%",
	"/gf scale 125 sets exact percentage scale and updates footer button label")
slash("scale 200")
check(math.abs(ns.GetUIScale() - 1.40) < 0.001, "/gf scale clamps maximum scale safely to 140%")
slash("scale 50")
check(math.abs(ns.GetUIScale() - 0.85) < 0.001, "/gf scale clamps minimum scale safely to 85%")

-- 6.5 Forever 1.60.1 16-Slot BiS Checklist Tab (/gf bis) + Phase Switcher + Full-Set 3D Try-On!
slash("bis")
check(_G.GearForgeMainWindow:IsShown() and _G.GearForgeBisHeaderCard ~= nil and _G.GearForgeBisHeaderCard:IsShown(),
	"/gf bis opens 获取路线 -> BiS清单 with pinned Phase & Progress Header Card")
check(_G.GearForgeMainWindow._rTitle:GetText():find("40级", 1, true) ~= nil,
	"Lv.39 Warrior /gf bis defaults automatically to 40级 BiS checklist")
check(_G.GearForgeMainWindow._modeBtn._label:GetText() == "全套3D试穿",
	"BiS Checklist view shows 全套3D试穿 button in top-right header")
_G.GearForgeMainWindow._modeBtn:Click("LeftButton")
slash("bis 60")
check(_G.GearForgeMainWindow._rTitle:GetText():find("60级", 1, true) ~= nil,
	"/gf bis 60 switches cleanly to Lv.60 BiS checklist")
_G.GearForgeBisHeaderCard._missBtn:Click("LeftButton")
_G.GearForgeBisHeaderCard._missBtn:Click("LeftButton")
-- Find first visible BiS slot card -> Left-Click expands drawer, Right-Click opens Quick Copy Popup!
local firstBisCard
for _, ch in ipairs(_G.GearForgeMainWindow._child._children or {}) do
	if ch._detailBtn and ch._icBtn and ch:IsShown() then
		firstBisCard = ch
		break
	end
end
check(firstBisCard ~= nil, "BiS Checklist renders visible 16-slot BiS cards")
if firstBisCard then
	firstBisCard:Click("LeftButton")
	check(firstBisCard._drawer:IsShown(), "Left-clicking a BiS card expands alternatives & enchant drawer")
	firstBisCard:Click("RightButton")
	check(_G.GearForgeCopyPopup ~= nil and _G.GearForgeCopyPopup:IsShown(),
		"Right-clicking a BiS card opens Quick Copy Popup cleanly when AH is closed")
	_G.GearForgeCopyPopup:Hide()
	firstBisCard:Click("LeftButton")
	check(not firstBisCard._drawer:IsShown(), "A second click collapses the same BiS card")
end
do
	local W, win, L = ns.MainWindow, _G.GearForgeMainWindow, ns.ShoppingList
	local bisLabel = win._routeBar._bisBtn._label:GetText()
	W.SetRouteMode("quest")
	check(win._routeBar._bisBtn._label:GetText() == bisLabel, "The route badge keeps the selected phase on other tabs")
	slash("bis")
	check(win._rTitle:GetText():find("40级", 1, true), "Opening /gf bis again restores the automatic phase")
	W.SetSourceFilter("all")
	W.SetSearchOnlyUsable(false)
	W.SetSearchOnlyUpgrades(false)
	W.SetSearchQuery("命中")
	check(win._pageNext and win._pageNext:IsShown(), "Large search results expose another page")
	win._pageNext:Click("LeftButton")
	check(win._rTitle:GetText():find("81-",1,true) and win._pagePrev:IsShown(), "The next page starts at item 81")
	win._pagePrev:Click("LeftButton")
	check(not win._pagePrev:IsShown() and win._pageNext:IsShown(), "The previous button returns to page one")
	W.SetSearchQuery("#19019")
	check(not win._pageNext:IsShown() and not win._pagePrev:IsShown(), "Exact item lookup clears previous pagination")
	W.ClearSearch()
	L.ClearAll()
	local getCount = C_Item.GetItemCount
	C_Item.GetItemCount = function(id) return id == 11175 and 3 or 0 end
	ns.UpgradeAggregator.RunAudit()
	W.OpenTab("enchant")
	for _, row in ipairs(createdFrames) do
		if row._onClick and row:IsShown() and row._tipTitle and row._tipTitle:find("附魔项链",1,true) then
			row._onClick()
			row._onClick()
			break
		end
	end
	local dust = L.IsQueued(11175)
	check(dust and dust.qty == 1, "Three owned, four required, repeated enchant click queues just one")
	C_Item.GetItemCount = getCount
	L.ClearAll()
	for _, id in ipairs(ns.UpgradeAggregator.GetReport().ah.funnelIDs) do ns.PriceEngine.RecordPrice(id, 100, true) end
	ns.UpgradeAggregator.RunAudit()
	local picks = ns.UpgradeAggregator.GetReport().ahRoutes.items
	-- Represent one paid upgrade and force all others to have a free alternative.
	for i, it in ipairs(picks) do it.questConflict = i > 1 end
	slash("ah")
	win._modeBtn:Click("LeftButton")
	win._modeBtn:Click("LeftButton")
	local cart = L.GetItems()
	check(#cart == 1 and cart[1].itemID == picks[1].itemID and cart[1].qty == 1,
		"Adding all twice queues only the priced slot with no free alternative, once")
	L.ClearAll()
	ns.UpgradeAggregator.RunAudit()
end
ns.MainWindow.Hide()

-- 7. Exercise all remaining slash commands cleanly
for _, cmd in ipairs({ "scale", "bis", "bis 40", "routes", "quest", "ah", "dungeon", "cart", "camp", "enchant", "food", "budget", "budget conservative", "budget balanced", "spec", "spec fury", "spec auto", "arrow", "arrow", "hint", "hint", "errors", "debug", "debug", "reset" }) do
	slash(cmd)
end
check(ns.Navigator.IsNavActive() == false, "Post-reset navActive remains false")
check(math.abs(ns.GetUIScale() - 1.0) < 0.001 and math.abs(_G.GearForgeMainWindow._scale - 1.0) < 0.001,
	"/gf reset restores UI scale cleanly back to 100%")

print(string.format("\n==> UI Smoke Test Summary: %d passed, %d failed (frames created: %d).", passed, failed, #createdFrames))
if failed > 0 then os.exit(1) end
