-- GearForge Nav/MinimapOverlay.lua
-- Flowing quenched jade (#42D4C4) minimap breadcrumb trail toward active GearForge target.
-- Strictly hidden when ns.Navigator.IsNavActive() == false.

local _, ns = ...

local MinimapOverlay = {}
ns.MinimapOverlay = MinimapOverlay

local sqrt, cos, sin, max = math.sqrt, math.cos, math.sin, math.max

local holder
local trailPool = {}
local visibleDots = 0
local tickAccum = 0
local flowPhase = 0

local MAX_TRAIL_DOTS = 26
local PLAYER_CLEARANCE_PX = 11

function MinimapOverlay.ProjectWorldPoint(pwx, pwy, twx, twy, radiusYards, halfPx, rotateFacing)
	if not (pwx and pwy and twx and twy and radiusYards and radiusYards > 0 and halfPx and halfPx > 0) then
		return nil, nil, false
	end
	local north = twx - pwx
	local west = twy - pwy
	local rx = -west
	local ry = north
	if rotateFacing then
		local cf, sf = cos(rotateFacing), sin(rotateFacing)
		local nx = rx * cf + ry * sf
		local ny = -rx * sf + ry * cf
		rx, ry = nx, ny
	end
	local scale = halfPx / radiusYards
	local sx, sy = rx * scale, ry * scale
	local distPx = sqrt(sx * sx + sy * sy)
	local maxR = halfPx - 5
	if distPx > maxR then
		local k = maxR / distPx
		return sx * k, sy * k, true
	end
	return sx, sy, false
end

local function acquireDot(idx)
	local dot = trailPool[idx]
	if not dot then
		dot = holder:CreateTexture(nil, "OVERLAY", nil, 2)
		dot:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
		trailPool[idx] = dot
	end
	return dot
end

local function hideFrom(idx)
	for i = idx, visibleDots do
		trailPool[i]:Hide()
	end
	visibleDots = idx - 1
end

local function updateRadar(_, elapsed)
	if not (holder and Minimap and Minimap:IsShown()) then return end
	flowPhase = (flowPhase + (elapsed or 0.05) * 0.7) % 1.0
	tickAccum = tickAccum + (elapsed or 0.05)
	if tickAccum < 0.05 then return end
	tickAccum = 0

	local C = ns.Compat
	local T = ns.Theme
	local pc, pwx, pwy = C.GetPlayerWorldPosition()
	if not (pc and pwx and pwy) then
		hideFrom(1)
		return
	end

	local navState = ns.NavBridge and ns.NavBridge.GetState()
	local curStep = ns.NavBridge and ns.NavBridge.GetActiveStep and ns.NavBridge.GetActiveStep()
	if curStep and (curStep.kind == "hearth" or curStep.kind == "teleport" or curStep.kind == "flight"
		or curStep.kind == "boat" or curStep.kind == "zeppelin" or curStep.kind == "airship" or curStep.kind == "tram") then
		hideFrom(1)
		return
	end
	if not (navState and navState.continent == pc and navState.points and #navState.points >= 2) then
		hideFrom(1)
		return
	end

	local halfPx = (Minimap:GetWidth() or 140) * 0.5
	local radiusYards = C.GetMinimapRadiusYards()
	local rotateFacing = C.IsMinimapRotating() and C.GetPlayerFacing() or nil

	local pts = navState.points
	local _, startIdx, projX, projY = ns.NavBridge.ProjectPath(pwx, pwy, pts)
	local spacingYards = max(14, radiusYards * 0.14)
	local carry = spacingYards * (1 - flowPhase)
	local px0, py0 = pwx, pwy
	local used = 0

	for i = startIdx - 1, #pts do
		local ax, ay = px0, py0
		local bx, by = projX, projY
		if i >= startIdx then bx, by = pts[i].x, pts[i].y end
		local seg = sqrt((bx - ax)^2 + (by - ay)^2)
		if seg > 0.5 then
			local dist = carry
			while dist <= seg and used < MAX_TRAIL_DOTS do
				local t = dist / seg
				local wx = ax + (bx - ax) * t
				local wy = ay + (by - ay) * t
				local sx, sy, clipped = MinimapOverlay.ProjectWorldPoint(pwx, pwy, wx, wy, radiusYards, halfPx, rotateFacing)
				if sx and sy and not clipped then
					if sqrt(sx * sx + sy * sy) >= PLAYER_CLEARANCE_PX then
						used = used + 1
						local dot = acquireDot(used)
						dot:SetSize(4.5, 4.5)
						dot:ClearAllPoints()
						dot:SetPoint("CENTER", holder, "CENTER", sx, sy)
						dot:SetVertexColor(T.Unpack(T.Colors.navRoute, 0.92))
						dot:Show()
					end
				elseif clipped then
					hideFrom(used + 1)
					return
				end
				dist = dist + spacingYards
			end
			carry = dist - seg
		end
		px0, py0 = bx, by
		if used >= MAX_TRAIL_DOTS then break end
	end

	hideFrom(used + 1)
end

local function refreshRadar()
	if not holder then return end
	local db = ns.GetDB()
	if db.nav and db.nav.showMinimapRadar and ns.Navigator.IsNavActive() then
		holder:SetScript("OnUpdate", updateRadar)
		holder:Show()
		updateRadar(holder, 0.05)
	else
		holder:SetScript("OnUpdate", nil)
		hideFrom(1)
		holder:Hide()
	end
end

ns.On("ADDON_READY", function()
	if holder or not (Minimap and type(CreateFrame) == "function") then return end
	holder = CreateFrame("Frame", "GearForgeMinimapOverlay", Minimap)
	holder:SetAllPoints(Minimap)
	holder:SetFrameLevel((Minimap:GetFrameLevel() or 2) + 5)
	refreshRadar()
end)
ns.On("NAV_CHANGED", refreshRadar)
