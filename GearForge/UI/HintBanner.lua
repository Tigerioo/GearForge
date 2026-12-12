-- GearForge UI/HintBanner.lua
-- Discreet Idle Standby Hint Banner (GearForgeHintBanner):
--   * Strictly shown ONLY in idle state (navActive == false), outdoors/city, out of combat,
--     when MainWindow is closed, and when 1-2 ultra-high-value upgrades exist.
--   * Supports 1-click "去获取" to explicitly opt into navigation, and single-click vector close (session dismiss).

local _, ns = ...

local HintBanner = {}
ns.HintBanner = HintBanner

local floor = math.floor

local banner
local rows = {}
local sessionDismissed = false

local function savePosition()
	if not banner then return end
	local db = ns.GetDB()
	local pt, _, relPt, x, y = banner:GetPoint(1)
	if pt and x and y then
		db.ui.hintPoint = { pt, "UIParent", relPt or pt, floor(x + 0.5), floor(y + 0.5) }
	end
end

function HintBanner.ResetSessionDismiss()
	sessionDismissed = false
end

function HintBanner.ResetPosition()
	sessionDismissed = false
	if not banner then return end
	banner:ClearAllPoints()
	banner:SetPoint("TOP", UIParent, "TOP", 0, -12)
	savePosition()
end

function HintBanner.GetFrame()
	return banner
end

local function createBanner()
	if banner or type(CreateFrame) ~= "function" then return end
	local T = ns.Theme
	local db = ns.GetDB()

	banner = CreateFrame("Frame", "GearForgeHintBanner", UIParent)
	banner:SetSize(368, 66)
	banner:SetFrameStrata("HIGH")
	if banner.SetToplevel then banner:SetToplevel(true) end
	banner:SetClampedToScreen(true)
	banner:SetMovable(true)
	banner:EnableMouse(true)
	banner:RegisterForDrag("LeftButton")
	banner:SetScript("OnDragStart", function(self)
		if not ns.GetDB().ui.locked then self:StartMoving() end
	end)
	banner:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		savePosition()
	end)

	T.StylePanel(banner, T.Colors.bg, T.Colors.border, { topSheen = true, accentBar = true, accentColor = T.Colors.jade })

	local p = db.ui.hintPoint or { "TOP", "UIParent", "TOP", 0, -12 }
	banner:SetPoint(p[1], _G[p[2]] or UIParent, p[3], p[4], p[5])
	banner:SetScale(ns.GetUIScale and ns.GetUIScale() or 1.0)

	local hdr = T.CreateFontString(banner, 10, T.Colors.textDim, "LEFT")
	hdr:SetPoint("TOPLEFT", banner, "TOPLEFT", 12, -5)
	hdr:SetText("待机轻提示 · 按住可拖动")

	local closeBtn = T.CreateIconButton(banner, 16, "close", T.Colors.textDim, "左键：本次隐藏 | 右键：永久关闭（/gf hint 可重开）")
	closeBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	closeBtn:SetPoint("TOPRIGHT", banner, "TOPRIGHT", -6, -4)
	closeBtn:SetScript("OnClick", function(_, btn)
		if btn == "RightButton" then
			ns.GetDB().ui.showHintBanner = false
			ns.Print("已关闭待机升级提醒，需要时可输入 /gf hint 重新开启。")
		else
			sessionDismissed = true
		end
		banner:Hide()
	end)

	for i = 1, 2 do
		local r = CreateFrame("Frame", nil, banner)
		r:SetSize(348, 20)
		r:SetPoint("TOPLEFT", banner, "TOPLEFT", 12, -21 - (i - 1) * 21)

		local tag = T.CreateFontString(r, 11, T.Colors.amberBright, "LEFT")
		tag:SetPoint("LEFT", r, "LEFT", 0, 0)
		tag:SetWidth(42)
		r._tag = tag

		local txt = T.CreateFontString(r, 11, T.Colors.text, "LEFT")
		txt:SetPoint("LEFT", tag, "RIGHT", 4, 0)
		txt:SetWidth(240)
		txt:SetWordWrap(false)
		r._txt = txt

		local actBtn = T.CreateGhostButton(r, 54, 18, "去获取", T.Colors.jade, false)
		actBtn:SetPoint("RIGHT", r, "RIGHT", 0, 0)
		r._actBtn = actBtn

		r:Hide()
		rows[i] = r
	end

	banner:Hide()
end

function HintBanner.ShouldShow(report)
	local db = ns.GetDB()
	local C = ns.Compat
	if sessionDismissed then return false end
	if db.ui and db.ui.showHintBanner == false then return false end
	if ns.Navigator and ns.Navigator.IsNavActive() then return false end
	if ns.MainWindow and ns.MainWindow.IsShown() then return false end
	if C and C.InCombat and C.InCombat() then return false end
	if C and C.IsInInstance and C.IsInInstance() then return false end
	if not (report and report.hintItems and #report.hintItems > 0) then return false end
	return true
end

function HintBanner.Refresh(report)
	createBanner()
	if not banner then return end
	report = report or (ns.UpgradeAggregator and ns.UpgradeAggregator.GetReport())
	if not HintBanner.ShouldShow(report) then
		banner:Hide()
		return
	end

	local items = report.hintItems
	local shownCount = math.min(2, #items)
	for i = 1, 2 do
		local r = rows[i]
		local it = items[i]
		if it and i <= shownCount then
			r._tag:SetText(it.tag or "提升")
			r._txt:SetText(it.text or "")
			r._actBtn:SetLabel(it.actionLabel or "去获取")
			r._actBtn:SetScript("OnClick", function()
				if it.actionKind == "nav" and it.navTarget then
					ns.Navigator.StartNav(it.navTarget)
				elseif it.actionKind == "tip" and it.itemID then
					ns.MainWindow.SetSearchQuery(tostring(it.itemID))
				elseif it.actionKind == "ah" then
					ns.Navigator.NavigateToAuctioneer()
				elseif it.actionKind == "tab_camp" then
					ns.MainWindow.OpenTab("camp")
				elseif it.actionKind == "tab_enchant" then
					ns.MainWindow.OpenTab("enchant")
				elseif it.actionKind == "open_prof" and it.profKey then
					ns.Compat.OpenProfession(it.profKey)
				else
					ns.MainWindow.Show()
				end
			end)
			r:Show()
		else
			r:Hide()
		end
	end

	banner:SetHeight(24 + shownCount * 21)
	banner:Show()
end

ns.On("ADDON_READY", createBanner)
ns.On("AUDIT_UPDATED", HintBanner.Refresh)
ns.RegisterEvent("PLAYER_REGEN_DISABLED", function()
	if banner then banner:Hide() end
end)
ns.RegisterEvent("PLAYER_REGEN_ENABLED", function() HintBanner.Refresh() end)
ns.On("NAV_CHANGED", function() HintBanner.Refresh() end)
ns.On("UI_SCALE_CHANGED", function(scale)
	if banner then banner:SetScale(scale or (ns.GetUIScale and ns.GetUIScale()) or 1.0) end
end)
