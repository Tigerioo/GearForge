-- GearForge Nav/MapOverlay.lua
-- Obsidian Forge Multi-Step WorldMapFrame Overlay:
--   * Active walking leg drawn in solid Quenched Jade (#42D4C4) along real Polestar_Nav roads
--   * Flight / Boat / Zeppelin / Airship / Tram / Hearthstone legs drawn in dashed Forge Amber (#E08E45)
--   * Numbered step waypoint pins (1, 2, 3...) at every hub/transfer/target on the viewed map
--   * Top route summary legendBar visible on both Zone AND Continent maps!
-- Strictly invisible when ns.Navigator.IsNavActive() == false (default idle zero-disturbance).

local _, ns = ...

local MapOverlay = {}
ns.MapOverlay = MapOverlay

local max, min, sqrt, ipairs = math.max, math.min, math.sqrt, ipairs

local overlay
local linePool = {}
local stepPinPool = {}
local targetPin, pulseRing, legendBar
local pulseT = 0
local lastMapID, lastW, lastH, lastScale, lastVersion = nil, 0, 0, 0, 0
local renderVersion = 1

local function bumpVersion() renderVersion = renderVersion + 1 end

local function acquireLine(index)
	local pair = linePool[index]
	if not pair then
		local outline = overlay:CreateLine(nil, "ARTWORK", nil, -1)
		outline:SetTexture(ns.Theme.WHITE)
		local line = overlay:CreateLine(nil, "ARTWORK", nil, 1)
		line:SetTexture(ns.Theme.WHITE)
		pair = { line = line, outline = outline }
		linePool[index] = pair
	end
	return pair
end

local function acquireStepPin(index)
	local pin = stepPinPool[index]
	if not pin then
		local T = ns.Theme
		pin = CreateFrame("Button", nil, overlay)
		pin:SetSize(18, 18)
		local ring = pin:CreateTexture(nil, "BACKGROUND")
		ring:SetAllPoints(pin)
		ring:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
		pin._ring = ring
		local inner = pin:CreateTexture(nil, "BORDER")
		inner:SetPoint("TOPLEFT", pin, "TOPLEFT", 2, -2)
		inner:SetPoint("BOTTOMRIGHT", pin, "BOTTOMRIGHT", -2, 2)
		inner:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
		inner:SetVertexColor(0.09, 0.078, 0.071, 0.96)
		local num = T.CreateFontString(pin, 10, T.Colors.text, "CENTER")
		num:SetPoint("CENTER", pin, "CENTER", 0, 0)
		pin._num = num
		pin:SetScript("OnEnter", function(self)
			if GameTooltip and self._tipTitle then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(self._tipTitle, T.Unpack(T.Colors.amberBright))
				if self._tipBody then GameTooltip:AddLine(self._tipBody, 0.92, 0.88, 0.84, true) end
				GameTooltip:Show()
			end
		end)
		pin:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
		stepPinPool[index] = pin
	end
	return pin
end

local function hideAll(usedLines, usedPins)
	for i = (usedLines or 0) + 1, #linePool do
		linePool[i].line:Hide()
		linePool[i].outline:Hide()
	end
	for i = (usedPins or 0) + 1, #stepPinPool do
		stepPinPool[i]:Hide()
	end
end

local function drawSegment(lineIdx, x1, y1, x2, y2, width, color, outlineColor)
	local pair = acquireLine(lineIdx)
	local ol, ln = pair.outline, pair.line
	ol:SetStartPoint("TOPLEFT", overlay, x1, -y1)
	ol:SetEndPoint("TOPLEFT", overlay, x2, -y2)
	ol:SetThickness(width + 2.2)
	ol:SetVertexColor(outlineColor[1], outlineColor[2], outlineColor[3], outlineColor[4] or 0.88)
	ol:Show()

	ln:SetStartPoint("TOPLEFT", overlay, x1, -y1)
	ln:SetEndPoint("TOPLEFT", overlay, x2, -y2)
	ln:SetThickness(width)
	ln:SetVertexColor(color[1], color[2], color[3], color[4] or 0.96)
	ln:Show()
end

-- Draw dashed line for flight / boat / zeppelin / tram / hearthstone transit arcs (distinct from solid road paths!)
local function drawDashedSegment(usedLines, x1, y1, x2, y2, width, color, outlineColor, invScale)
	local dx, dy = x2 - x1, y2 - y1
	local len = sqrt(dx * dx + dy * dy)
	if len < 4 then return usedLines end
	local dashLen = max(8, 12 * invScale)
	local gapLen = max(5, 8 * invScale)
	local step = dashLen + gapLen
	local d = 0
	local maxSegs = 28
	local count = 0
	while d < len and count < maxSegs do
		local t0 = d / len
		local t1 = min(1, (d + dashLen) / len)
		usedLines = usedLines + 1
		drawSegment(usedLines, x1 + dx * t0, y1 + dy * t0, x1 + dx * t1, y1 + dy * t1, width, color, outlineColor)
		d = d + step
		count = count + 1
	end
	return usedLines
end

local function render(mapID, w, h)
	local db = ns.GetDB()
	local T = ns.Theme
	local C = ns.Compat
	local usedLines = 0
	local usedPins = 0

	if targetPin then targetPin:Hide() end
	if pulseRing then pulseRing:Hide() end
	if legendBar then legendBar:Hide() end

	-- Opt-in strict gate: never draw anything on WorldMap unless user explicitly activated nav
	if not (mapID and w > 10 and h > 10)
		or not (db.nav and db.nav.showWorldMapRoute)
		or not (ns.Navigator and ns.Navigator.IsNavActive()) then
		hideAll(0, 0)
		return
	end

	local wp = ns.Navigator.GetActiveTarget()
	if not (wp and wp.mapID) then
		hideAll(0, 0)
		return
	end

	local scale = (WorldMapFrame and WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale()) or 1
	if scale <= 0 then scale = 1 end
	local invScale = 1 / scale
	local baseWidth = max(2, ((db.nav and db.nav.routeLineWidth) or 4) * invScale)
	local pinSize = max(14, min(28, 22 * invScale))
	local stepPinSize = max(14, min(22, 18 * invScale))

	local navState = ns.NavBridge and ns.NavBridge.GetState()
	local steps = (navState and navState.steps) or {}
	local stepIdx = (navState and navState.stepIndex) or 1

	-- 1. Draw multi-step transit legs (dashed Forge Amber for flights/boats/trams; subtle solid for future walks)
	if #steps > 1 then
		local prevStep = nil
		for i, st in ipairs(steps) do
			if i >= stepIdx and st.c and st.wx and st.wy then
				local sx1, sy1
				if st.fromWX and st.fromWY then
					sx1, sy1 = C.WorldToMap(st.c, st.fromWX, st.fromWY, mapID)
				elseif prevStep and prevStep.c == st.c and prevStep.wx and prevStep.wy then
					sx1, sy1 = C.WorldToMap(st.c, prevStep.wx, prevStep.wy, mapID)
				end
				local sx2, sy2 = C.WorldToMap(st.c, st.wx, st.wy, mapID)
				local isTransit = (st.kind == "flight" or st.kind == "boat" or st.kind == "zeppelin"
					or st.kind == "airship" or st.kind == "tram" or st.kind == "hearth" or st.kind == "teleport")
				if sx1 and sy1 and sx2 and sy2
					and sx1 >= -5 and sx1 <= 105 and sy1 >= -5 and sy1 <= 105
					and sx2 >= -5 and sx2 <= 105 and sy2 >= -5 and sy2 <= 105 then
					if isTransit then
						usedLines = drawDashedSegment(usedLines, sx1 / 100 * w, sy1 / 100 * h, sx2 / 100 * w, sy2 / 100 * h,
							baseWidth * 0.85, T.Colors.amberBright, T.Colors.navOutline, invScale)
					elseif i > stepIdx then
						-- Future walking leg shown as softer jade dashes until player reaches that step
						usedLines = drawDashedSegment(usedLines, sx1 / 100 * w, sy1 / 100 * h, sx2 / 100 * w, sy2 / 100 * h,
							baseWidth * 0.75, T.Colors.jade, T.Colors.navOutline, invScale)
					end
				end

				-- Place numbered waypoint pin on every step visible on this map (except final step which gets targetPin)
				if not st.isFinal and sx2 and sy2 and sx2 >= 0 and sx2 <= 100 and sy2 >= 0 and sy2 <= 100 then
					usedPins = usedPins + 1
					local sp = acquireStepPin(usedPins)
					sp:SetSize(stepPinSize, stepPinSize)
					sp:ClearAllPoints()
					sp:SetPoint("CENTER", overlay, "TOPLEFT", sx2 / 100 * w, -sy2 / 100 * h)
					local isCur = (i == stepIdx)
					sp._ring:SetVertexColor(T.Unpack(isCur and T.Colors.jade or T.Colors.amberBright))
					sp._num:SetText(tostring(i))
					sp._num:SetTextColor(T.Unpack(isCur and T.Colors.jade or T.Colors.amberBright))
					sp._tipTitle = string.format("第%d步 [%s]：%s", i, st.tag or "前往", st.title or "")
					sp._tipBody = st.detail or ""
					sp:Show()
				end
			end
			prevStep = st
		end
	end

	-- 2. Draw CURRENT active walking leg (solid Quenched Jade along real Polestar_Nav roads!)
	local curStep = (ns.NavBridge and ns.NavBridge.GetActiveStep and ns.NavBridge.GetActiveStep())
	local curIsTransit = curStep and (curStep.kind == "flight" or curStep.kind == "boat" or curStep.kind == "zeppelin"
		or curStep.kind == "airship" or curStep.kind == "tram" or curStep.kind == "hearth" or curStep.kind == "teleport")
	if not curIsTransit and navState and navState.continent and navState.points and #navState.points >= 2 then
		local prevX, prevY = nil, nil
		local stride = (#navState.points > 120) and 2 or 1
		for i = 1, #navState.points, stride do
			local pt = navState.points[i]
			local mx, my = C.WorldToMap(navState.continent, pt.x, pt.y, mapID)
			if mx and my and mx >= -5 and mx <= 105 and my >= -5 and my <= 105 then
				local cx, cy = mx / 100 * w, my / 100 * h
				if prevX and prevY then
					if sqrt((cx - prevX)^2 + (cy - prevY)^2) >= 3 or i == #navState.points then
						usedLines = usedLines + 1
						drawSegment(usedLines, prevX, prevY, cx, cy, baseWidth, T.Colors.navRoute, T.Colors.navOutline)
						prevX, prevY = cx, cy
					end
				else
					prevX, prevY = cx, cy
				end
			else
				prevX, prevY = nil, nil
			end
		end
	end

	-- 3. Target destination pin (visible both on exact target zone map AND continent map!)
	local tmx, tmy
	if wp.mapID == mapID then
		tmx, tmy = wp.x, wp.y
	else
		local tc, twx, twy = C.MapToWorld(wp.mapID, wp.x, wp.y)
		if tc and twx and twy then
			tmx, tmy = C.WorldToMap(tc, twx, twy, mapID)
		end
	end
	if targetPin and tmx and tmy and tmx >= 0 and tmx <= 100 and tmy >= 0 and tmy <= 100 then
		targetPin:SetSize(pinSize, pinSize)
		targetPin:ClearAllPoints()
		targetPin:SetPoint("CENTER", overlay, "TOPLEFT", tmx / 100 * w, -tmy / 100 * h)
		local iconTex = (wp.kind == "ah" and "Interface\\Icons\\INV_Misc_Coin_02")
			or (wp.kind == "camp" and "Interface\\Icons\\Spell_Fire_Fire")
			or (wp.kind == "dungeon" and "Interface\\Icons\\INV_Misc_Head_Dragon_01")
			or "Interface\\Icons\\INV_Sword_04"
		targetPin._icon:SetTexture(iconTex)
		targetPin._tipTitle = wp.title or "战备目标"
		targetPin._tipBody = string.format("%s (%.1f, %.1f)", wp.subtitle or C.GetMapName(wp.mapID), wp.x, wp.y)
		targetPin:Show()

		if pulseRing then
			pulseRing:ClearAllPoints()
			pulseRing:SetPoint("CENTER", targetPin, "CENTER", 0, 0)
			pulseRing:SetSize(pinSize * 1.8, pinSize * 1.8)
			pulseRing:Show()
		end
	end

	-- 4. Multi-step route overview banner at top of WorldMap (visible on BOTH Zone & Continent maps!)
	if legendBar then
		if #steps > 1 then
			local totStr = (navState and navState.totalEstSec and navState.totalEstSec > 0)
				and (" · 约" .. ns.NavBridge.FormatDuration(navState.totalEstSec)) or ""
			legendBar._text:SetText(string.format("路线(%d/%d)：%s%s",
				stepIdx, #steps, (navState and navState.routeSummary) or wp.title or "", totStr))
		else
			legendBar._text:SetText(string.format("战备导航 · %s（%s %.1f, %.1f）",
				wp.title or "目标", C.GetMapName(wp.mapID), wp.x, wp.y))
		end
		legendBar:Show()
	end

	hideAll(usedLines, usedPins)
end

local function attachToWorldMap()
	if overlay or not (WorldMapFrame and WorldMapFrame.GetCanvas) then return end
	local canvas = WorldMapFrame:GetCanvas()
	if not canvas then return end
	local T = ns.Theme

	overlay = CreateFrame("Frame", "GearForgeMapOverlay", canvas)
	overlay:SetAllPoints(canvas)
	overlay:SetFrameLevel((canvas:GetFrameLevel() or 10) + 12)

	pulseRing = overlay:CreateTexture(nil, "OVERLAY")
	pulseRing:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	pulseRing:SetVertexColor(T.Unpack(T.Colors.navRoute, 0.36))
	pulseRing:Hide()

	targetPin = CreateFrame("Button", nil, overlay)
	targetPin:SetSize(22, 22)
	local ring = targetPin:CreateTexture(nil, "BACKGROUND")
	ring:SetAllPoints(targetPin)
	ring:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	ring:SetVertexColor(T.Unpack(T.Colors.navRoute))
	local inner = targetPin:CreateTexture(nil, "BORDER")
	inner:SetPoint("TOPLEFT", targetPin, "TOPLEFT", 2, -2)
	inner:SetPoint("BOTTOMRIGHT", targetPin, "BOTTOMRIGHT", -2, 2)
	inner:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	inner:SetVertexColor(0.09, 0.078, 0.071, 0.96)
	local ic = targetPin:CreateTexture(nil, "ARTWORK")
	ic:SetPoint("TOPLEFT", targetPin, "TOPLEFT", 3, -3)
	ic:SetPoint("BOTTOMRIGHT", targetPin, "BOTTOMRIGHT", -3, 3)
	ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	targetPin._icon = ic
	targetPin:SetScript("OnEnter", function(self)
		if GameTooltip and self._tipTitle then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self._tipTitle, T.Unpack(T.Colors.amberBright))
			if self._tipBody then GameTooltip:AddLine(self._tipBody, 0.92, 0.88, 0.84, true) end
			GameTooltip:Show()
		end
	end)
	targetPin:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
	targetPin:Hide()

	legendBar = CreateFrame("Frame", "GearForgeMapLegend", WorldMapFrame)
	legendBar:SetSize(480, 26)
	legendBar:SetPoint("TOP", WorldMapFrame, "TOP", 0, -30)
	legendBar:SetFrameStrata("HIGH")
	T.StylePanel(legendBar, T.Colors.bgCard, T.Colors.borderJade, { topSheen = true, accentBar = true, accentColor = T.Colors.jade })
	legendBar._text = T.CreateFontString(legendBar, 11, T.Colors.jade, "LEFT")
	legendBar._text:SetPoint("LEFT", legendBar, "LEFT", 10, 0)
	legendBar._text:SetPoint("RIGHT", legendBar, "RIGHT", -28, 0)
	legendBar._text:SetWordWrap(false)
	local stopL = T.CreateIconButton(legendBar, 18, "close", T.Colors.textSub, "停止导航")
	stopL:SetPoint("RIGHT", legendBar, "RIGHT", -4, 0)
	stopL:SetScript("OnClick", function()
		if ns.Navigator then ns.Navigator.StopNav() end
	end)
	legendBar:Hide()

	overlay:SetScript("OnUpdate", function(_, elapsed)
		if not WorldMapFrame:IsShown() then
			if legendBar then legendBar:Hide() end
			return
		end
		local mapID = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
		local w = canvas:GetWidth() or 0
		local h = canvas:GetHeight() or 0
		local curScale = (WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale()) or 1

		if pulseRing and pulseRing:IsShown() then
			pulseT = pulseT + (elapsed or 0.016) * 3.2
			pulseRing:SetAlpha(0.18 + 0.22 * (0.5 + 0.5 * math.sin(pulseT)))
		end

		if mapID ~= lastMapID or w ~= lastW or h ~= lastH or math.abs(curScale - lastScale) > 0.001 or renderVersion ~= lastVersion then
			lastMapID, lastW, lastH, lastScale, lastVersion = mapID, w, h, curScale, renderVersion
			pcall(render, mapID, w, h)
		end
	end)
end

ns.On("ADDON_READY", attachToWorldMap)
ns.On("NAV_CHANGED", bumpVersion)
ns.On("PATH_COMPUTED", bumpVersion)

function MapOverlay.OpenZoneMap(uiMapID)
	if ns.Compat.InCombat() then
		ns.Print("战斗中无法打开世界地图。")
		return
	end
	if type(ToggleWorldMap) == "function" and WorldMapFrame and not WorldMapFrame:IsShown() then
		pcall(ToggleWorldMap)
	end
	if WorldMapFrame and WorldMapFrame.SetMapID and uiMapID then
		pcall(WorldMapFrame.SetMapID, WorldMapFrame, uiMapID)
		bumpVersion()
	end
end
