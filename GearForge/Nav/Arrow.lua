-- GearForge Nav/Arrow.lua
-- Obsidian Forge Step-by-Step Floating Direction Arrow HUD (strictly gated by ns.Navigator.IsNavActive()).
-- Guides the player ONE STEP AT A TIME through multi-modal journeys (Hearthstone / Teleport / Flight /
-- Boat / Zeppelin / Airship / Deeprun Tram / Road Walk), auto-advancing on arrival & offering manual [下一步].

local _, ns = ...

local Arrow = {}
ns.Arrow = Arrow

local atan2, pi, sqrt, abs, floor, max = math.atan2, math.pi, math.sqrt, math.abs, math.floor, math.max
local TWO_PI = pi * 2

function Arrow.ComputeRelativeAngle(pwx, pwy, twx, twy, playerFacing)
	if not (pwx and pwy and twx and twy and playerFacing) then return 0 end
	local dx, dy = twx - pwx, twy - pwy
	if dx == 0 and dy == 0 then return 0 end
	local rel = atan2(dy, dx) - playerFacing
	while rel > pi do rel = rel - TWO_PI end
	while rel < -pi do rel = rel + TWO_PI end
	return rel
end

local frame
local curAngle = 0
local lastPosX, lastPosY, lastSampleT, smoothSpeed = nil, nil, 0, 7
local navTickAccum = 0

local function savePosition()
	if not frame then return end
	local db = ns.GetDB()
	local pt, _, relPt, x, y = frame:GetPoint(1)
	if pt and x and y then
		db.ui.arrowPoint = { pt, "UIParent", relPt or pt, floor(x + 0.5), floor(y + 0.5) }
	end
end

function Arrow.ResetPosition()
	if not frame then return end
	frame:ClearAllPoints()
	frame:SetPoint("TOP", UIParent, "TOP", 0, -76)
	savePosition()
end

function Arrow.GetFrame()
	return frame
end

local function applyMode()
	if not frame then return end
	local db = ns.GetDB()
	local compact = db.ui.arrowCompact == true
	local rightAnchor = (frame._nextBtn and frame._nextBtn:IsShown()) and frame._nextBtn or frame._stopBtn
	if compact then
		frame:SetSize(188, 48)
		frame._title:Hide()
		frame._sub:Hide()
		frame._meta:ClearAllPoints()
		frame._meta:SetPoint("LEFT", frame._dial, "RIGHT", 8, 0)
		frame._meta:SetPoint("RIGHT", rightAnchor, "LEFT", -6, 0)
	else
		frame:SetSize(320, 68)
		frame._title:Show()
		frame._sub:Show()
		frame._title:ClearAllPoints()
		frame._title:SetPoint("TOPLEFT", frame._dial, "TOPRIGHT", 10, 2)
		frame._title:SetPoint("RIGHT", rightAnchor, "LEFT", -6, 0)
		frame._meta:ClearAllPoints()
		frame._meta:SetPoint("TOPLEFT", frame._title, "BOTTOMLEFT", 0, -3)
		frame._meta:SetPoint("RIGHT", rightAnchor, "LEFT", -6, 0)
		frame._sub:ClearAllPoints()
		frame._sub:SetPoint("TOPLEFT", frame._meta, "BOTTOMLEFT", 0, -2)
		frame._sub:SetPoint("RIGHT", rightAnchor, "LEFT", -6, 0)
	end
end

local function createFrame()
	if frame or type(CreateFrame) ~= "function" then return end
	local T = ns.Theme

	frame = CreateFrame("Frame", "GearForgeArrowFrame", UIParent)
	frame:SetSize(320, 68)
	frame:SetFrameStrata("HIGH")
	if frame.SetToplevel then frame:SetToplevel(true) end
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self)
		if not ns.GetDB().ui.locked then self:StartMoving() end
	end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		savePosition()
	end)
	frame:SetScript("OnMouseUp", function(_, btn)
		if btn == "RightButton" then
			local db = ns.GetDB()
			db.ui.arrowCompact = not db.ui.arrowCompact
			applyMode()
		end
	end)

	T.StylePanel(frame, T.Colors.bgCard, T.Colors.borderJade, { topSheen = true, accentBar = true, accentColor = T.Colors.jade })

	local db = ns.GetDB()
	local p = db.ui.arrowPoint or { "TOP", "UIParent", "TOP", 0, -76 }
	frame:SetPoint(p[1], _G[p[2]] or UIParent, p[3], p[4], p[5])
	frame:SetScale(ns.GetUIScale and ns.GetUIScale() or db.ui.arrowScale or 1.0)

	local dial = CreateFrame("Frame", nil, frame)
	dial:SetSize(42, 42)
	dial:SetPoint("LEFT", frame, "LEFT", 10, 0)
	frame._dial = dial

	local dialBg = dial:CreateTexture(nil, "BACKGROUND")
	dialBg:SetAllPoints(dial)
	dialBg:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	dialBg:SetVertexColor(0.055, 0.047, 0.043, 0.96)

	local dialRing = dial:CreateTexture(nil, "BORDER")
	dialRing:SetAllPoints(dial)
	dialRing:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	dialRing:SetVertexColor(T.Unpack(T.Colors.jade))
	dialRing:SetTexCoord(0.05, 0.60, 0.05, 0.60)

	local tex = dial:CreateTexture(nil, "ARTWORK")
	tex:SetSize(28, 28)
	tex:SetPoint("CENTER", dial, "CENTER", 0, 0)
	tex:SetTexture("Interface\\Minimap\\MinimapArrow")
	tex:SetVertexColor(T.Unpack(T.Colors.jade))
	frame._arrowTex = tex

	local stopBtn = T.CreateIconButton(frame, 20, "close", T.Colors.textSub, "停止导航并恢复待机状态（/gf stop）")
	stopBtn:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
	stopBtn:SetScript("OnClick", function()
		if ns.Navigator then ns.Navigator.StopNav() end
	end)
	frame._stopBtn = stopBtn

	local nextBtn = T.CreateGhostButton(frame, 48, 20, "下一步", T.Colors.amberBright, true)
	nextBtn:SetPoint("RIGHT", stopBtn, "LEFT", -4, 0)
	nextBtn:SetScript("OnClick", function()
		if ns.NavBridge then
			ns.NavBridge.NextStep()
			Arrow.Refresh()
		end
	end)
	nextBtn:Hide()
	frame._nextBtn = nextBtn

	local title = T.CreateFontString(frame, 12, T.Colors.text, "LEFT")
	title:SetWordWrap(false)
	frame._title = title

	local meta = T.CreateFontString(frame, 11, T.Colors.jade, "LEFT")
	meta:SetWordWrap(false)
	frame._meta = meta

	local sub = T.CreateFontString(frame, 10, T.Colors.textSub, "LEFT")
	sub:SetWordWrap(false)
	frame._sub = sub

	applyMode()
	frame:Hide() -- Opt-in idle guarantee: ALWAYS starts hidden!

	frame:SetScript("OnUpdate", function(_, elapsed)
		Arrow.OnUpdate(elapsed)
	end)
end

function Arrow.OnUpdate(elapsed)
	if not frame then return end
	local db = ns.GetDB()
	local C = ns.Compat
	local T = ns.Theme
	local wp = ns.Navigator and ns.Navigator.GetActiveTarget()

	-- Strictly hidden when idle (navActive == false), indoors instance, or arrow disabled
	if (C and C.IsInInstance and C.IsInInstance()) or not db.ui.arrowShown or not wp or not wp.mapID then
		if frame:IsShown() then frame:Hide() end
		return
	end
	if not frame:IsShown() then frame:Show() end

	navTickAccum = navTickAccum + (elapsed or 0.016)
	if navTickAccum >= 0.35 then
		navTickAccum = 0
		if ns.NavBridge then ns.NavBridge.Update(false) end
	end

	local navState = ns.NavBridge and ns.NavBridge.GetState()
	local steps = (navState and navState.steps) or {}
	local stepIdx = (navState and navState.stepIndex) or 1
	local totalSteps = #steps
	local curStep = (ns.NavBridge and ns.NavBridge.GetActiveStep and ns.NavBridge.GetActiveStep()) or wp
	local nextStep = ns.NavBridge and ns.NavBridge.GetNextStep and ns.NavBridge.GetNextStep()

	-- Show [下一步] button whenever there are remaining steps in a multi-step itinerary
	local wantNext = (totalSteps > 1 and stepIdx < totalSteps)
	if wantNext ~= (frame._nextBtn:IsShown() == true) then
		if wantNext then frame._nextBtn:Show() else frame._nextBtn:Hide() end
		applyMode()
	end

	-- Line 1: Step Badge + Active Instruction
	if totalSteps > 1 then
		frame._title:SetText(string.format("|cffF2AA61[%d/%d %s]|r %s",
			stepIdx, totalSteps, curStep.tag or "前往", curStep.title or wp.title or "战备目标"))
	else
		frame._title:SetText(curStep.title or wp.title or "战备目标")
	end

	-- Line 3: Next step preview or final destination subtitle
	local subLine
	if nextStep then
		local totTxt = (navState and navState.totalEstSec and navState.totalEstSec > 0)
			and (" · 全程约" .. ns.NavBridge.FormatDuration(navState.totalEstSec)) or ""
		subLine = string.format("下一步：[%s] %s%s", nextStep.tag or "前往", nextStep.shortLabel or nextStep.title or "", totTxt)
	else
		subLine = wp.subtitle and wp.subtitle ~= "" and wp.subtitle
			or string.format("最终目的地 · %s (%.1f, %.1f)", C.GetMapName(wp.mapID), wp.x or 0, wp.y or 0)
	end

	local pc, pwx, pwy = C.GetPlayerWorldPosition()
	local tc, twx, twy = curStep.c, curStep.wx, curStep.wy
	if not (tc and twx and twy) and curStep.mapID and curStep.x and curStep.y then
		tc, twx, twy = C.MapToWorld(curStep.mapID, curStep.x, curStep.y)
	end

	-- Final arrival check ONLY on the final step!
	if (curStep.isFinal or stepIdx >= totalSteps) and pc and tc and pc == tc and pwx and twx then
		local dFinal = C.WorldDistance(pc, pwx, pwy, tc, twx, twy)
		if dFinal and dFinal <= ((db.nav and db.nav.arrivalYards) or 18) then
			C.PlayCue(8959)
			ns.Print("已抵达：" .. (wp.title or "目的地"))
			ns.Navigator.StopNav(true)
			return
		end
	end

	-- Special action steps: Hearthstone / Class Teleport / Flight / Boat / Zeppelin / Tram
	local k = curStep.kind
	if k == "hearth" or k == "teleport" then
		frame._meta:SetText(k == "hearth" and "请点击背包【炉石】回城（到位自动切下一步）" or "请施放传送技能（到位自动切下一步）")
		frame._meta:SetTextColor(T.Unpack(T.Colors.amberBright))
		frame._sub:SetText(subLine)
		frame._arrowTex:SetRotation(0)
		frame._arrowTex:SetVertexColor(T.Unpack(T.Colors.amberBright))
		T.AddLeftAccentBar(frame, T.Colors.amberBright)
		return
	elseif k == "flight" then
		local onTaxi = C and C.IsOnTaxi and C.IsOnTaxi()
		frame._meta:SetText(onTaxi
			and ("飞行中 -> " .. (curStep.shortLabel or "目的地") .. "（落地自动切下一步）")
			or (curStep.detail or "与飞行管理员对话起飞"))
		frame._meta:SetTextColor(T.Unpack(onTaxi and T.Colors.green or T.Colors.amberBright))
		frame._sub:SetText(subLine)
		frame._arrowTex:SetRotation(0)
		frame._arrowTex:SetVertexColor(T.Unpack(onTaxi and T.Colors.green or T.Colors.amberBright))
		T.AddLeftAccentBar(frame, onTaxi and T.Colors.green or T.Colors.amberBright)
		return
	elseif k == "boat" or k == "zeppelin" or k == "airship" or k == "tram" then
		frame._meta:SetText(curStep.detail or "登乘交通工具（到达后自动切下一步）")
		frame._meta:SetTextColor(T.Unpack(T.Colors.amberBright))
		frame._sub:SetText(subLine)
		frame._arrowTex:SetRotation(0)
		frame._arrowTex:SetVertexColor(T.Unpack(T.Colors.amberBright))
		T.AddLeftAccentBar(frame, T.Colors.amberBright)
		return
	end

	if not (pc and tc and pc == tc and pwx and pwy and twx and twy) then
		local zoneName = C.GetMapName(curStep.mapID or wp.mapID)
		frame._meta:SetText(string.format("%s (%.1f, %.1f)", zoneName, curStep.x or wp.x or 0, curStep.y or wp.y or 0))
		frame._meta:SetTextColor(T.Unpack(T.Colors.jade))
		frame._sub:SetText(subLine)
		frame._arrowTex:SetRotation(0)
		frame._arrowTex:SetVertexColor(T.Unpack(T.Colors.jade))
		T.AddLeftAccentBar(frame, T.Colors.jade)
		return
	end

	local now = C.GetTime()
	if lastPosX and (now - lastSampleT) >= 0.25 then
		local moved = sqrt((pwx - lastPosX)^2 + (pwy - lastPosY)^2)
		local spd = moved / max(0.05, now - lastSampleT)
		if spd >= 1.0 and spd <= 35.0 then smoothSpeed = smoothSpeed * 0.75 + spd * 0.25 end
		lastPosX, lastPosY, lastSampleT = pwx, pwy, now
	elseif not lastPosX then
		lastPosX, lastPosY, lastSampleT = pwx, pwy, now
	end

	local aimX, aimY, remYards
	if navState and navState.points and #navState.points >= 2 then
		aimX, aimY, remYards = ns.NavBridge.GetAimPoint(pwx, pwy)
	end
	aimX, aimY = aimX or twx, aimY or twy
	remYards = remYards or C.WorldDistance(pc, pwx, pwy, tc, twx, twy) or 0

	local facing = C.GetPlayerFacing()
	if facing then
		local targetAngle = Arrow.ComputeRelativeAngle(pwx, pwy, aimX, aimY, facing)
		local diff = targetAngle - curAngle
		while diff > pi do diff = diff - TWO_PI end
		while diff < -pi do diff = diff + TWO_PI end
		curAngle = curAngle + diff * (1 - math.exp(-14 * (elapsed or 0.016)))
		frame._arrowTex:SetRotation(curAngle)

		local absA = abs(targetAngle)
		if absA < 0.28 then
			frame._arrowTex:SetVertexColor(T.Unpack(T.Colors.green))
			T.AddLeftAccentBar(frame, T.Colors.green)
		elseif absA < 1.35 then
			frame._arrowTex:SetVertexColor(T.Unpack(T.Colors.jade))
			T.AddLeftAccentBar(frame, T.Colors.jade)
		else
			frame._arrowTex:SetVertexColor(T.Unpack(T.Colors.amber))
			T.AddLeftAccentBar(frame, T.Colors.amber)
		end
	end

	local etaSec = (smoothSpeed > 1.5) and floor(remYards / smoothSpeed + 0.5) or 0
	local etaStr = ""
	if etaSec >= 60 then
		etaStr = string.format(" · %d分%02d秒", floor(etaSec / 60), etaSec % 60)
	elseif etaSec > 2 then
		etaStr = string.format(" · %d秒", etaSec)
	end
	local roadTag = (navState and navState.isRoadPath) and " |cff42D4C4[道路]|r" or ""
	frame._meta:SetText(C.FormatYards(remYards) .. etaStr .. roadTag)
	frame._meta:SetTextColor(T.Unpack(T.Colors.jade))
	frame._sub:SetText(subLine)
end

function Arrow.Refresh()
	createFrame()
	applyMode()
	Arrow.OnUpdate(0.016)
end

ns.On("ADDON_READY", createFrame)
ns.On("NAV_CHANGED", Arrow.Refresh)
ns.On("PATH_COMPUTED", Arrow.Refresh)
ns.On("UI_SCALE_CHANGED", function(scale)
	if frame then frame:SetScale(scale or (ns.GetUIScale and ns.GetUIScale()) or 1.0) end
end)
