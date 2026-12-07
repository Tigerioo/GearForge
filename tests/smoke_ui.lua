#!/usr/bin/env luajit
-- GearForge Full Headless UI, HintBanner & AHCompanion Smoke Test
-- Loads EVERY file in GearForge.toc in exact TOC order under a WoW 16001 Frame/Texture/Event simulator.

local ROOT = "/Users/tigerio/workspaces/wowaddons/GearForge/GearForge"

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
check(ns.EnchantAdvisor == nil and ns.ConsumableAdvisor == nil and ns.CampAdvisor == nil,
	"Enchant, Consumable and Camp advisors are completely removed")

-- 2. Simulate PLAYER_LOGIN -> Verify Clean Standby & Zero-Nav Baseline
fireWowEvent("PLAYER_LOGIN")
check(ns.Navigator == nil and _G.GearForgeArrowFrame == nil and _G.GearForgeMapOverlay == nil and _G.GearForgeMinimapOverlay == nil,
	"All navigation modules & frames are completely removed")
check(_G.GearForgeMainWindow ~= nil and not _G.GearForgeMainWindow:IsShown(), "MainWindow starts hidden (zero disturbance)")
check(_G.GearForgeMainWindow._navBtn == nil, "MainWindow header has no navigation button")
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

for _, tab in ipairs({ "gear", "bis", "routes", "cart" }) do
	ns.MainWindow.OpenTab(tab)
	check(ns.GetDB().ui.activeTab == tab, "Switched cleanly to pure-gear tab: " .. tab)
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
-- Exercise Lv.60 Pre-Raid / P1 Dec 10 UI mode (adaptive 含P1团本(12/10) toggle!)
local origUnitLevel = _G.UnitLevel
_G.UnitLevel = function() return 60 end
ns.UpgradeAggregator.RunAudit()
ns.MainWindow.SelectSlot(7)
ns.MainWindow.Refresh()
check(_G.GearForgeMainWindow._upBtn._label:GetText() == "含P1团本(12/10)",
	"At Lv.60, right filter toggle adapts to 含P1团本(12/10)")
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

-- 4. MinimapButton Right-Click -> Independent BiS搭配 Tab & HintBanner -> Opens MainWindow Tab (Zero Nav!)
_G.GearForgeMinimapButton:Click("RightButton")
check(_G.GearForgeMainWindow:IsShown() and ns.GetDB().ui.activeTab == "bis",
	"Right-clicking MinimapButton opens independent BiS搭配 tab directly")
ns.MainWindow.Hide()
check(_G.GearForgeHintBanner:IsShown(), "HintBanner reappears cleanly after hiding MainWindow")
if _G.GearForgeHintBanner._rows and _G.GearForgeHintBanner._rows[1] and _G.GearForgeHintBanner._rows[1]._actBtn then
	_G.GearForgeHintBanner._rows[1]._actBtn:Click("LeftButton")
	check(_G.GearForgeMainWindow:IsShown(), "Clicking HintBanner opens MainWindow directly instead of starting navigation")
end
ns.MainWindow.Hide()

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
check(sim.bidsPlaced == 1 and ns.ShoppingList.GetPendingCount() == 1, "Clicking 一键购买 places bid and marks bought cleanly")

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

-- Test /gf scan -> Full AH Browse Scan: Category 1 Weapons (2 pages) -> Category 2 Armor (1 page) + auto-unlisted!
sim.browseSent = {}
sim.browseMoreCalls = 0
sim.browseFull = false
slash("scan")
check(#sim.browseSent == 1 and sim.browseSent[1].itemClassFilters[1].classID == 2,
	"/gf scan starts Full AH Category Browse Scan with Category 1 = Weapons (classID=2)")
check(_G.GearForgeAHCompanion._progBar:IsShown() and _G.GearForgeAHCompanion._progBar._text:GetText():find("全扫", 1, true) ~= nil,
	"Visual scan progress bar clearly shows 全扫 category progress during full browse scan")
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
-- Page 1 of Armor (full -> finishes cleanly, records prices AND marks unseen BOEs unlisted!)
sim.browseResults = {
	{ itemKey = { itemID = 3840 }, minPrice = 29000 },
}
fireWowEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
check(not ns.PriceEngine.IsScanning(), "Full AH Browse Scan completes cleanly after Weapons + Armor")
check(ns.PriceEngine.GetUnitPrice(1982) == 48000 and ns.PriceEngine.GetUnitPrice(2877) == 52000 and ns.PriceEngine.GetUnitPrice(3840) == 29000,
	"Full AH Browse Scan records all multi-page weapon and armor live prices")
check(ns.PriceEngine.IsOutOfStock(250498) == true,
	"Unseen BOE armor (250498) in completed Armor browse scan is automatically marked 当前无货 (not stuck at 待扫价)")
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
check(_G.GearForgeAHCompanion._foodTab == nil, "AHCompanion has pure 2-tab pure-gear layout (购物清单 | 装绑排行)")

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
	and math.abs(_G.GearForgeHintBanner._scale - 1.15) < 0.001,
	"UI_SCALE_CHANGED synchronizes scale across MainWindow, AHCompanion, and HintBanner")
slash("scale 125")
check(math.abs(ns.GetUIScale() - 1.25) < 0.001 and _G.GearForgeScaleBtn._label:GetText() == "缩放 125%",
	"/gf scale 125 sets exact percentage scale and updates footer button label")
slash("scale 200")
check(math.abs(ns.GetUIScale() - 1.40) < 0.001, "/gf scale clamps maximum scale safely to 140%")
slash("scale 50")
check(math.abs(ns.GetUIScale() - 0.85) < 0.001, "/gf scale clamps minimum scale safely to 85%")

-- 6.5 Independent BiS搭配 Module (/gf bis): Left BiS Paperdoll + 3D Full-Set + Right Ranked Slot Picks!
slash("bis")
check(_G.GearForgeMainWindow:IsShown() and ns.GetDB().ui.activeTab == "bis"
	and _G.GearForgeBisHeaderCard ~= nil and _G.GearForgeBisHeaderCard:IsShown(),
	"/gf bis opens independent BiS搭配 tab with pinned Phase/Progress/Slot Header Card")
check(_G.GearForgeMainWindow._rTitle:GetText():find("40级", 1, true) ~= nil,
	"Lv.39 Warrior /gf bis defaults automatically to 40级 BiS outfit")
check(_G.GearForgeMainWindow._modeBtn._label:GetText() == "重置全套#1",
	"BiS搭配 header shows 重置全套#1 button")
check(_G.GearForgeSlotBtn1._bisPick ~= nil and _G.GearForgeSlotBtn1._bisSlot.selectedRank == 1,
	"Left BiS Paperdoll defaults every slot to #1 optimal BiS item")
check(_G.GearForgePaperdollPanel._tryBanner:IsShown(),
	"Center 3D character automatically dresses in full BiS outfit on entering BiS搭配")
-- Clicking Head slot (1) on left Paperdoll stays on BiS搭配 and shows Head's 2-4 ranked picks on right!
_G.GearForgeSlotBtn1:Click("LeftButton")
check(ns.GetDB().ui.activeTab == "bis" and ns.MainWindow.GetSelectedSlot() == 1,
	"Clicking Paperdoll slot 1 in BiS搭配 stays on BiS搭配 and selects Head")
check(_G.GearForgeBisHeaderCard._slotTitle:GetText():find("头部", 1, true) ~= nil,
	"Right BiS header reflects clicked slot [头部]")
-- Switch to Lv.60 Pre-Raid and pick #2 alternative on right -> updates left Paperdoll slot to #2!
slash("bis 60")
check(_G.GearForgeMainWindow._rTitle:GetText():find("60级团本前", 1, true) ~= nil,
	"/gf bis 60 switches cleanly to 60级团本前 (Pre-Raid) BiS builder")
_G.GearForgeSlotBtn1:Click("LeftButton")
local bisCards = {}
for _, ch in ipairs(_G.GearForgeMainWindow._child._children or {}) do
	if ch._pickBtn and ch._icBtn and ch:IsShown() then
		bisCards[#bisCards + 1] = ch
	end
end
check(#bisCards >= 2 and #bisCards <= 4,
	"Clicked Head slot renders concise 2-4 ranked BiS picks on right (got " .. tostring(#bisCards) .. ")")
if bisCards[2] then
	local altID = bisCards[2]._icBtn._itemID
	bisCards[2]:Click("LeftButton")
	check(_G.GearForgeSlotBtn1._bisPick and _G.GearForgeSlotBtn1._bisPick.itemID == altID
		and _G.GearForgeSlotBtn1._bisSlot.selectedRank == 2,
		"Clicking #2 pick updates left BiS Paperdoll slot & 3D character live to #2")
	-- Reset back to #1 via 重置全套#1
	_G.GearForgeMainWindow._modeBtn:Click("LeftButton")
	check(_G.GearForgeSlotBtn1._bisSlot.selectedRank == 1,
		"Clicking 重置全套#1 restores slot back to #1 optimal BiS")
	-- Right-Click on a BiS pick card opens Quick Copy Popup when AH is closed
	bisCards[1]:Click("RightButton")
	check(_G.GearForgeCopyPopup ~= nil and _G.GearForgeCopyPopup:IsShown(),
		"Right-clicking a BiS pick card opens Quick Copy Popup cleanly when AH is closed")
	_G.GearForgeCopyPopup:Hide()
end
-- Jump to next missing slot button works cleanly
_G.GearForgeBisHeaderCard._nextMissBtn:Click("LeftButton")
-- 6.6 PVE Sets (/gf sets) + Paperdoll "set" Mode + 3D Full-Set Dress-Up
slash("sets")
check(_G.GearForgeMainWindow:IsShown() and ns.GetDB().ui.activeTab == "pve_sets" and ns.MainWindow.GetDomain() == "pve",
	"/gf sets opens PVE套装 tab inside PVE domain")
check(_G.GearForgeMainWindow._setsBar:IsShown() and _G.GearForgeMainWindow._rTitle:GetText():find("PVE 套装图鉴", 1, true) ~= nil,
	"PVE套装 shows category filter bar & PVE 套装图鉴 header")
check(_G.GearForgeSlotBtn1._setPiece ~= nil and _G.GearForgeSlotBtn2._setPiece == nil,
	"Paperdoll switches cleanly to set mode (lights up Head set piece, dims non-set Neck)")
ns.MainWindow.SetSetsCategory("pve", "hyjal")
check(_G.GearForgePaperdollPanel._tryBanner:IsShown(),
	"Selecting 海加尔T1 category auto-dresses 3D character in selected Hyjal T1 set")

-- 6.7 PVP Domain (/gf pvp), PVP BiS (19/29/39/49/60 Twink BG + Lv.60), PVP Sets & R1-R14/4-BG Rank Roadmap!
slash("pvp")
check(ns.MainWindow.GetDomain() == "pvp" and ns.GetDB().ui.activeTab == "pvp_bis",
	"/gf pvp switches header to PVP domain & lands on PVP BiS")
slash("pvpbis 19")
check(ns.GetDB().ui.activeTab == "pvp_bis" and _G.GearForgeMainWindow._rTitle:GetText():find("19级小号战场", 1, true) ~= nil,
	"/gf pvpbis 19 opens 19级小号战场 Twink BG BiS builder")
check(_G.GearForgeSlotBtn1._bisPick ~= nil and _G.GearForgeSlotBtn1._bisSlot.selectedRank == 1,
	"PVP BiS Paperdoll defaults every slot to #1 optimal Twink BiS item")
for _, brk in ipairs({ 29, 39, 49, 60 }) do
	ns.MainWindow.SetPvpBisLevel(brk)
	check(_G.GearForgeMainWindow._rTitle:GetText():find(tostring(brk) .. "级", 1, true) ~= nil,
		"Switching PVP BiS bracket updates header cleanly to " .. tostring(brk) .. "级")
end
slash("pvpsets")
check(ns.GetDB().ui.activeTab == "pvp_sets" and _G.GearForgeMainWindow._rTitle:GetText():find("PVP 套装图鉴", 1, true) ~= nil,
	"/gf pvpsets opens PVP套装 tab with faction-matched PvP sets")
check(_G.GearForgeSlotBtn1._setPiece ~= nil, "PVP套装 activates Paperdoll set dress-up mode")
ns.MainWindow.SetSetsCategory("pvp", "blue")
ns.MainWindow.SetSetsCategory("pvp", "bg")
slash("rank")
check(ns.GetDB().ui.activeTab == "pvp_rank" and _G.GearForgeMainWindow._rankBar:IsShown(),
	"/gf rank opens 军衔战场 tab with R1-14 & 4 Battlegrounds switcher")
for _, rm in ipairs({ "spear", "ab", "wsg", "av", "ranks" }) do
	ns.MainWindow.SetRankMode(rm)
end
check(_G.GearForgeMainWindow._rTitle:GetText():find("R1-R14", 1, true) ~= nil,
	"军衔战场 cycles cleanly across all 4 Battlegrounds and back to R1-R14 roadmap")
slash("pve")
check(ns.MainWindow.GetDomain() == "pve", "/gf pve switches cleanly back to PVE domain")
ns.MainWindow.OpenTab("gear")
check(_G.GearForgeSlotBtn1._bisPick == nil and _G.GearForgeSlotBtn1._setPiece == nil,
	"Returning to 装备升级 cleanly restores Paperdoll to live equipped gear")
-- 6.8 Verify 3-Column Obsidian Forge Studio Sidebar (all PVE/PVP/Cart nav items visible simultaneously, zero hidden menus!)
check(_G.GearForgeSidebar ~= nil and _G.GearForgeMainWindow:GetWidth() == 868,
	"MainWindow uses clean 868px 3-Column Studio layout with left GearForgeSidebar")
for _, navKey in ipairs({ "gear", "bis", "pve_sets", "routes", "pvp_bis", "pvp_sets", "pvp_rank", "cart" }) do
	local navBtn = _G["GearForgeNav_" .. navKey]
	check(navBtn ~= nil and navBtn:IsShown(), "Sidebar nav button " .. navKey .. " is always visible without hiding behind submenus")
end
check(_G.GearForgeMainWindow._rDesc ~= nil and _G.GearForgeMainWindow._rDesc:GetText() ~= "",
	"Right workspace header displays 1-line plain-Chinese purpose subtitle (_rDesc)")
-- Clicking a sidebar nav button directly switches view and updates active indicator
_G.GearForgeNav_pvp_bis:Click("LeftButton")
check(ns.GetDB().ui.activeTab == "pvp_bis" and _G.GearForgeNav_pvp_bis._active == true and _G.GearForgeNav_gear._active == false,
	"Clicking sidebar PVP BiS button switches view directly & moves active indicator")
_G.GearForgeNav_gear:Click("LeftButton")
check(ns.GetDB().ui.activeTab == "gear" and _G.GearForgeNav_gear._active == true,
	"Clicking sidebar 当前换装 button returns cleanly to live gear upgrade view")
ns.MainWindow.Hide()

-- 7. Exercise all remaining slash commands cleanly
for _, cmd in ipairs({ "pve", "pvp", "sets", "pvpbis 19", "pvpsets", "rank", "scale", "bis", "bis 40", "routes", "quest", "ah", "dungeon", "cart", "budget", "budget conservative", "budget balanced", "spec", "spec fury", "spec auto", "hint", "hint", "debug", "debug", "reset" }) do
	slash(cmd)
end
check(ns.Navigator == nil, "Navigation stays completely absent after /gf reset")
check(math.abs(ns.GetUIScale() - 1.0) < 0.001 and math.abs(_G.GearForgeMainWindow._scale - 1.0) < 0.001,
	"/gf reset restores UI scale cleanly back to 100%")

print(string.format("\n==> UI Smoke Test Summary: %d passed, %d failed (frames created: %d).", passed, failed, #createdFrames))
if failed > 0 then os.exit(1) end
