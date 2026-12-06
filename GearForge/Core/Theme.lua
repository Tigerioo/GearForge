-- GearForge Core/Theme.lua
-- Original Obsidian Forge Design System (黑曜工坊风):
--   * Warm obsidian & charcoal-clay surfaces (#171412 / #221D19 / #1A1613 / #0E0C0B)
--   * Forged amber-copper primary accents (#E08E45 / #F2AA61) + quenched jade nav (#42D4C4)
--   * Signature 3px left vertical forge glow bar (AddLeftAccentBar) + 1px warm inner top bevel
--   * Zero-Tofu pooled vector glyphs & custom 4px smooth scroll container

local _, ns = ...

local Theme = {}
ns.Theme = Theme

local WHITE = "Interface\\Buttons\\WHITE8x8"
Theme.WHITE = WHITE

local max, min, floor = math.max, math.min, math.floor

Theme.Colors = {
	-- Surfaces (Warm Obsidian & Charcoal Clay)
	bg            = { 0.090, 0.078, 0.071, 0.96 }, -- #171412 Obsidian base
	bgHeader      = { 0.063, 0.051, 0.047, 0.98 }, -- #100D0C Forged charcoal header
	bgCard        = { 0.133, 0.114, 0.098, 0.96 }, -- #221D19 Clay-charcoal card
	bgSubCard     = { 0.102, 0.086, 0.075, 0.94 }, -- #1A1613 Sub-row surface
	bgInset       = { 0.055, 0.047, 0.043, 0.95 }, -- #0E0C0B Recessed track/slot
	bgHover       = { 0.200, 0.165, 0.137, 0.88 }, -- #332A23 Warm hover
	bgActive      = { 0.255, 0.165, 0.095, 0.56 }, -- Warm amber-tinted active tab/row
	bgButton      = { 0.125, 0.106, 0.092, 0.84 }, -- Ghost button charcoal fill

	-- Forge Amber Copper Primary Accents
	amber         = { 0.878, 0.557, 0.271, 1.00 }, -- #E08E45 Primary Forge Amber
	amberBright   = { 0.949, 0.667, 0.380, 1.00 }, -- #F2AA61 Hover Amber
	amberMuted    = { 0.620, 0.384, 0.173, 0.85 }, -- #9E622C Muted Copper
	amberPress    = { 0.710, 0.396, 0.133, 1.00 }, -- #B56522 Pressed Copper
	amberSoft     = { 0.878, 0.557, 0.271, 0.18 }, -- Soft amber badge fill

	-- Quenched Jade Route & Navigation Palette
	navRoute      = { 0.259, 0.831, 0.769, 0.96 }, -- #42D4C4 Quenched Jade road route
	navOutline    = { 0.035, 0.145, 0.140, 0.92 }, -- #092524 Deep teal outline
	jade          = { 0.259, 0.831, 0.769, 1.00 }, -- #42D4C4
	jadeBg        = { 0.082, 0.235, 0.220, 0.55 },

	-- Hairline Borders & Dividers
	border        = { 0.541, 0.463, 0.384, 0.32 }, -- Warm bronze-grey border
	borderAccent  = { 0.878, 0.557, 0.271, 0.62 }, -- Forge amber frame border
	borderJade    = { 0.259, 0.831, 0.769, 0.58 },
	topSheen      = { 0.949, 0.667, 0.380, 0.24 }, -- 1px warm inner top bevel
	divider       = { 0.580, 0.490, 0.410, 0.22 },

	-- Typography (Warm Parchment White & Taupe)
	text          = { 0.961, 0.937, 0.910, 1.00 }, -- #F5EFE8
	textSub       = { 0.722, 0.671, 0.627, 1.00 }, -- #B8ABA0
	textDim       = { 0.490, 0.439, 0.400, 1.00 }, -- #7D7066
	textDark      = { 0.102, 0.067, 0.035, 1.00 }, -- #1A1109 CTA button dark ink

	-- Status & Quality Accents
	green         = { 0.345, 0.788, 0.561, 1.00 }, -- #58C98F Quenched Emerald (Quest milestones)
	greenBg       = { 0.100, 0.230, 0.165, 0.60 },
	orange        = { 0.949, 0.714, 0.325, 1.00 }, -- #F2B653 Forge Warn
	red           = { 0.910, 0.388, 0.365, 1.00 }, -- #E8635D Ember Red
	redBg         = { 0.260, 0.100, 0.100, 0.58 },
	rare          = { 0.290, 0.620, 0.980, 1.00 }, -- Blue rare gear highlight
	epic          = { 0.720, 0.420, 0.980, 1.00 }, -- Purple epic gear highlight
	uncommon      = { 0.345, 0.820, 0.440, 1.00 }, -- Green uncommon gear highlight
}

Theme.Hex = {
	amber    = "|cffE08E45",
	amberHi  = "|cffF2AA61",
	jade     = "|cff42D4C4",
	white    = "|cffF5EFE8",
	sub      = "|cffB8ABA0",
	dim      = "|cff7D7066",
	green    = "|cff58C98F",
	orange   = "|cffF2B653",
	red      = "|cffE8635D",
	rare     = "|cff4A9EFA",
	epic     = "|cffB86BFA",
	uncommon = "|cff58D170",
	endc     = "|r",
}

function Theme.QualityHex(q)
	if q == 5 then return "|cffFF8000" end
	if q == 4 then return Theme.Hex.epic end
	if q == 3 then return Theme.Hex.rare end
	if q == 2 then return Theme.Hex.uncommon end
	return Theme.Hex.white
end

local function unpackColor(c, alphaOverride)
	return c[1], c[2], c[3], alphaOverride or c[4] or 1
end
Theme.Unpack = unpackColor

---------------------------------------------------------------------------
-- Panel, Left Forge Accent Bar, Divider & Typography Primitives
---------------------------------------------------------------------------

function Theme.StylePanel(frame, bgColor, borderColor, opts)
	bgColor = bgColor or Theme.Colors.bg
	borderColor = borderColor or Theme.Colors.border

	if not frame._gfBg then
		local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
		bg:SetAllPoints(frame)
		bg:SetTexture(WHITE)
		frame._gfBg = bg
	end
	frame._gfBg:SetVertexColor(unpackColor(bgColor))

	if not frame._gfBorders then
		local borders = {}
		local edges = {
			{ "TOPLEFT", "TOPRIGHT", 0, 0, nil, 1 },
			{ "BOTTOMLEFT", "BOTTOMRIGHT", 0, 0, nil, 1 },
			{ "TOPLEFT", "BOTTOMLEFT", 0, 0, 1, nil },
			{ "TOPRIGHT", "BOTTOMRIGHT", 0, 0, 1, nil },
		}
		for i = 1, 4 do
			local e = edges[i]
			local tex = frame:CreateTexture(nil, "BORDER", nil, 2)
			tex:SetTexture(WHITE)
			tex:SetPoint(e[1], frame, e[1], e[3], e[4])
			tex:SetPoint(e[2], frame, e[2], e[3], e[4])
			if e[5] then tex:SetWidth(e[5]) end
			if e[6] then tex:SetHeight(e[6]) end
			borders[i] = tex
		end
		frame._gfBorders = borders
	end
	for i = 1, 4 do
		frame._gfBorders[i]:SetVertexColor(unpackColor(borderColor))
	end

	if opts and opts.topSheen then
		if not frame._gfTopSheen then
			local sh = frame:CreateTexture(nil, "BORDER", nil, 3)
			sh:SetTexture(WHITE)
			sh:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
			sh:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -1)
			sh:SetHeight(1)
			frame._gfTopSheen = sh
		end
		frame._gfTopSheen:SetVertexColor(unpackColor(Theme.Colors.topSheen))
		frame._gfTopSheen:Show()
	end

	if opts and opts.accentBar then
		Theme.AddLeftAccentBar(frame, opts.accentColor or Theme.Colors.amber)
	end
end

function Theme.SetBorderColor(frame, color)
	if not frame or not frame._gfBorders then return end
	local c = color or Theme.Colors.border
	for i = 1, #frame._gfBorders do
		frame._gfBorders[i]:SetVertexColor(unpackColor(c))
	end
end

function Theme.AddLeftAccentBar(frame, color, insetY)
	insetY = insetY or 1
	if not frame._gfAccentBar then
		local bar = frame:CreateTexture(nil, "OVERLAY", nil, 2)
		bar:SetTexture(WHITE)
		bar:SetWidth(3)
		bar:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -insetY)
		bar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, insetY)
		frame._gfAccentBar = bar
	end
	frame._gfAccentBar:SetVertexColor(unpackColor(color or Theme.Colors.amber))
	frame._gfAccentBar:Show()
	return frame._gfAccentBar
end

function Theme.CreateDivider(parent, width)
	local line = parent:CreateTexture(nil, "ARTWORK")
	line:SetTexture(WHITE)
	line:SetHeight(1)
	if width then line:SetWidth(width) end
	line:SetVertexColor(unpackColor(Theme.Colors.divider))
	return line
end

local function resolveFontSize(size, exactSize)
	size = size or 12
	if exactSize then return size end
	if size <= 9 then
		return 10
	elseif size == 10 then
		return 12
	elseif size == 11 then
		return 13
	elseif size == 12 then
		return 14
	else
		return size + 2
	end
end

function Theme.CreateFontString(parent, size, color, justifyH, exactSize)
	local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	local finalSize = resolveFontSize(size, exactSize)
	if fs.SetFont and STANDARD_TEXT_FONT then
		fs:SetFont(STANDARD_TEXT_FONT, finalSize, "")
	end
	fs._gfFontSize = finalSize
	local c = color or Theme.Colors.text
	fs:SetTextColor(unpackColor(c))
	if justifyH then fs:SetJustifyH(justifyH) end
	fs:SetShadowOffset(1, -1)
	fs:SetShadowColor(0, 0, 0, 0.78)
	return fs
end

---------------------------------------------------------------------------
-- Zero-Tofu Pure Vector / Line Glyphs (pooled & leak-free)
---------------------------------------------------------------------------

local function acquireStroke(holder, idx, x1, y1, x2, y2, thickness, color)
	local ln = holder._pool[idx]
	if not ln then
		ln = holder:CreateLine(nil, "OVERLAY")
		ln:SetTexture(WHITE)
		holder._pool[idx] = ln
	end
	ln:SetStartPoint("CENTER", holder, x1, y1)
	ln:SetEndPoint("CENTER", holder, x2, y2)
	ln:SetThickness(thickness or 1.6)
	ln:SetVertexColor(unpackColor(color or Theme.Colors.textSub))
	ln:Show()
	return ln
end

function Theme.CreateGlyph(parent, kind, size, color)
	size = size or 12
	color = color or Theme.Colors.textSub
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(size, size)
	holder._pool = {}
	holder._used = 0
	holder._kind = nil
	holder._color = color
	local r = size * 0.34

	local function draw(k, col)
		local c = col or holder._color
		local n = 0
		local function line(x1, y1, x2, y2, thick)
			n = n + 1
			acquireStroke(holder, n, x1, y1, x2, y2, thick, c)
		end

		if k == "close" then
			line(-r, -r, r, r, 1.7)
			line(-r, r, r, -r, 1.7)
		elseif k == "minus" then
			line(-r, 0, r, 0, 1.8)
		elseif k == "plus" then
			line(-r, 0, r, 0, 1.8)
			line(0, -r, 0, r, 1.8)
		elseif k == "check" then
			line(-r, 0, -r * 0.25, -r * 0.85, 1.9)
			line(-r * 0.25, -r * 0.85, r, r * 0.85, 1.9)
		elseif k == "bang" then
			line(0, r * 0.9, 0, -r * 0.15, 1.9)
			line(0, -r * 0.65, 0, -r * 0.95, 2.0)
		elseif k == "chevron_right" then
			line(-r * 0.45, r * 0.85, r * 0.45, 0, 1.7)
			line(r * 0.45, 0, -r * 0.45, -r * 0.85, 1.7)
		elseif k == "chevron_down" then
			line(-r * 0.85, r * 0.35, 0, -r * 0.45, 1.7)
			line(0, -r * 0.45, r * 0.85, r * 0.35, 1.7)
		elseif k == "chevron_up" then
			line(-r * 0.85, -r * 0.35, 0, r * 0.45, 1.7)
			line(0, r * 0.45, r * 0.85, -r * 0.35, 1.7)
		elseif k == "forge" then
			-- Crisp square emblem outline for GearForge title mark
			line(-r, r, r, r, 1.6)
			line(-r, -r, r, -r, 1.6)
			line(-r, -r, -r, r, 1.6)
			line(r, -r, r, r, 1.6)
		elseif k == "search" then
			-- Zero-tofu vector magnifying glass (diamond lens + diagonal handle)
			local lr = r * 0.62
			local cx, cy = -r * 0.22, r * 0.22
			line(cx - lr, cy, cx, cy + lr, 1.5)
			line(cx, cy + lr, cx + lr, cy, 1.5)
			line(cx + lr, cy, cx, cy - lr, 1.5)
			line(cx, cy - lr, cx - lr, cy, 1.5)
			line(cx + lr * 0.65, cy - lr * 0.65, r * 0.95, -r * 0.95, 1.8)
		else
			line(-r * 0.4, 0, r * 0.4, 0, size * 0.4)
		end

		for i = n + 1, #holder._pool do
			holder._pool[i]:Hide()
		end
		holder._used = n
		holder._kind = k
		holder._color = c
	end

	draw(kind, color)
	function holder:SetKind(newKind)
		if newKind == self._kind then return end
		draw(newKind, self._color)
	end
	function holder:SetColor(newColor)
		self._color = newColor
		for i = 1, self._used do
			self._pool[i]:SetVertexColor(unpackColor(newColor))
		end
	end
	return holder
end

function Theme.CreateIconButton(parent, size, glyphKind, color, tipText)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(size or 22, size or 22)

	Theme.StylePanel(btn, { 0.13, 0.11, 0.095, 0.42 }, Theme.Colors.border)
	local bg = btn._gfBg
	btn._bg = bg

	local glyph = Theme.CreateGlyph(btn, glyphKind, floor((size or 22) * 0.54), color or Theme.Colors.textSub)
	glyph:SetPoint("CENTER", btn, "CENTER", 0, 0)
	btn._glyph = glyph
	btn._tip = tipText

	btn:SetScript("OnEnter", function(self)
		self._bg:SetVertexColor(unpackColor(Theme.Colors.bgHover))
		if self._tip and GameTooltip then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(self._tip, unpackColor(Theme.Colors.amberBright))
			GameTooltip:Show()
		end
	end)
	btn:SetScript("OnLeave", function(self)
		self._bg:SetVertexColor(0.13, 0.11, 0.095, 0.42)
		if GameTooltip then GameTooltip:Hide() end
	end)

	function btn:SetGlyph(k, c)
		self._glyph:SetKind(k)
		if c then self._glyph:SetColor(c) end
	end
	function btn:SetTip(t) self._tip = t end

	return btn
end

---------------------------------------------------------------------------
-- Buttons, Tags & 4px Smooth Scroll Container
---------------------------------------------------------------------------

function Theme.CreatePrimaryButton(parent, width, height, text)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(width or 140, height or 28)

	local bg = btn:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(btn)
	bg:SetTexture(WHITE)
	bg:SetVertexColor(unpackColor(Theme.Colors.amber))
	btn._bg = bg

	local topEdge = btn:CreateTexture(nil, "BORDER")
	topEdge:SetTexture(WHITE)
	topEdge:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
	topEdge:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
	topEdge:SetHeight(1)
	topEdge:SetVertexColor(1.00, 0.85, 0.65, 0.60)

	local bottomEdge = btn:CreateTexture(nil, "BORDER")
	bottomEdge:SetTexture(WHITE)
	bottomEdge:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
	bottomEdge:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
	bottomEdge:SetHeight(1)
	bottomEdge:SetVertexColor(0.42, 0.22, 0.06, 0.72)

	local label = Theme.CreateFontString(btn, 13, Theme.Colors.textDark, "CENTER", true)
	label:SetAllPoints(btn)
	label:SetShadowOffset(0, 0)
	label:SetText(text or "")
	btn._label = label

	btn:SetScript("OnEnter", function(self)
		if self._disabled then return end
		self._bg:SetVertexColor(unpackColor(Theme.Colors.amberBright))
	end)
	btn:SetScript("OnLeave", function(self)
		if self._disabled then return end
		self._bg:SetVertexColor(unpackColor(Theme.Colors.amber))
	end)
	btn:SetScript("OnMouseDown", function(self)
		if self._disabled then return end
		self._bg:SetVertexColor(unpackColor(Theme.Colors.amberPress))
	end)
	btn:SetScript("OnMouseUp", function(self)
		if self._disabled then return end
		self._bg:SetVertexColor(unpackColor(Theme.Colors.amberBright))
	end)

	function btn:SetLabel(t) self._label:SetText(t or "") end
	function btn:SetDisabled(disabled)
		self._disabled = disabled and true or false
		if self._disabled then
			self._bg:SetVertexColor(0.22, 0.19, 0.17, 0.78)
			self._label:SetTextColor(0.55, 0.50, 0.46, 1)
		else
			self._bg:SetVertexColor(unpackColor(Theme.Colors.amber))
			self._label:SetTextColor(unpackColor(Theme.Colors.textDark))
		end
	end

	return btn
end

function Theme.CreateGhostButton(parent, width, height, text, textColor, bordered)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(width or 84, height or 24)

	local baseAlpha = bordered and 0.84 or 0.0
	btn._baseAlpha = baseAlpha
	btn._textColor = textColor or Theme.Colors.text

	if bordered then
		Theme.StylePanel(btn, Theme.Colors.bgButton, Theme.Colors.border)
		btn._bg = btn._gfBg
	else
		local bg = btn:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints(btn)
		bg:SetTexture(WHITE)
		bg:SetVertexColor(0.125, 0.106, 0.092, 0.0)
		btn._bg = bg
	end

	local label = Theme.CreateFontString(btn, 12, btn._textColor, "CENTER", true)
	label:SetAllPoints(btn)
	label:SetText(text or "")
	btn._label = label

	btn:SetScript("OnEnter", function(self)
		if self._active then return end
		self._bg:SetVertexColor(unpackColor(Theme.Colors.bgHover))
	end)
	btn:SetScript("OnLeave", function(self)
		if self._active then return end
		self._bg:SetVertexColor(0.125, 0.106, 0.092, self._baseAlpha)
	end)

	function btn:SetLabel(t) self._label:SetText(t or "") end
	function btn:SetActive(active)
		self._active = active and true or false
		if self._active then
			self._bg:SetVertexColor(unpackColor(Theme.Colors.bgActive))
			self._label:SetTextColor(unpackColor(Theme.Colors.amberBright))
			if self._gfBorders then
				for i = 1, 4 do self._gfBorders[i]:SetVertexColor(unpackColor(Theme.Colors.borderAccent)) end
			end
		else
			self._bg:SetVertexColor(0.125, 0.106, 0.092, self._baseAlpha)
			self._label:SetTextColor(unpackColor(self._textColor))
			if self._gfBorders then
				for i = 1, 4 do self._gfBorders[i]:SetVertexColor(unpackColor(Theme.Colors.border)) end
			end
		end
	end
	return btn
end

function Theme.CreateBadge(parent, text, bgColor, textColor)
	local f = CreateFrame("Frame", nil, parent)
	f:SetHeight(18)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(f)
	bg:SetTexture(WHITE)
	bg:SetVertexColor(unpackColor(bgColor or Theme.Colors.greenBg))
	f._bg = bg

	local lbl = Theme.CreateFontString(f, 11, textColor or Theme.Colors.green, "CENTER", true)
	lbl:SetPoint("LEFT", f, "LEFT", 5, 0)
	lbl:SetPoint("RIGHT", f, "RIGHT", -5, 0)
	lbl:SetText(text or "")
	f._lbl = lbl

	function f:SetBadge(t, bgc, tc)
		self._lbl:SetText(t or "")
		if bgc then self._bg:SetVertexColor(unpackColor(bgc)) end
		if tc then self._lbl:SetTextColor(unpackColor(tc)) end
		local tw = self._lbl.GetStringWidth and self._lbl:GetStringWidth() or (#(t or "") * 6)
		self:SetWidth(max(36, tw + 12))
	end
	f:SetBadge(text, bgColor, textColor)
	return f
end

function Theme.CreateSmoothScroll(parent)
	local scroll = CreateFrame("ScrollFrame", nil, parent)
	scroll:EnableMouseWheel(true)
	if scroll.SetClipsChildren then scroll:SetClipsChildren(true) end

	local child = CreateFrame("Frame", nil, scroll)
	child:SetSize(320, 1)
	scroll:SetScrollChild(child)

	local track = CreateFrame("Frame", nil, scroll)
	track:SetWidth(4)
	track:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 0, -2)
	track:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 0, 2)

	local trackBg = track:CreateTexture(nil, "BACKGROUND")
	trackBg:SetAllPoints(track)
	trackBg:SetTexture(WHITE)
	trackBg:SetVertexColor(0.36, 0.30, 0.25, 0.25)

	local thumb = track:CreateTexture(nil, "ARTWORK")
	thumb:SetWidth(4)
	thumb:SetTexture(WHITE)
	thumb:SetVertexColor(unpackColor(Theme.Colors.amberMuted, 0.85))

	local scrollOffset = 0
	local contentHeight = 1

	local function updateThumb()
		local w = scroll:GetWidth() or 0
		if w > 12 then child:SetWidth(w - 8) end
		if scroll.UpdateScrollChildRect then pcall(scroll.UpdateScrollChildRect, scroll) end

		local viewH = scroll:GetHeight() or 0
		if viewH < 10 then viewH = 260 end
		local maxScroll = max(0, contentHeight - viewH)
		if scrollOffset > maxScroll then scrollOffset = maxScroll end
		if scrollOffset < 0 then scrollOffset = 0 end
		scroll:SetVerticalScroll(scrollOffset)

		if maxScroll <= 2 then
			track:Hide()
			return
		end
		track:Show()
		local trackH = max(20, (track:GetHeight() or viewH) - 4)
		local thumbH = max(24, floor(trackH * (viewH / contentHeight)))
		local travel = max(1, trackH - thumbH)
		local topOff = floor((scrollOffset / maxScroll) * travel)
		thumb:ClearAllPoints()
		thumb:SetPoint("TOP", track, "TOP", 0, -topOff)
		thumb:SetHeight(thumbH)
	end

	scroll:SetScript("OnMouseWheel", function(_, delta)
		local viewH = scroll:GetHeight() or 260
		if viewH < 10 then viewH = 260 end
		local maxScroll = max(0, contentHeight - viewH)
		scrollOffset = max(0, min(maxScroll, scrollOffset - (delta * 42)))
		updateThumb()
	end)

	scroll:SetScript("OnSizeChanged", updateThumb)
	scroll:SetScript("OnShow", function()
		updateThumb()
		if ns.After then ns.After(0, updateThumb) end
	end)

	function scroll:SetContentHeight(h, resetScroll)
		contentHeight = max(1, h or 1)
		child:SetHeight(contentHeight)
		if resetScroll then scrollOffset = 0 end
		updateThumb()
		if ns.After then ns.After(0, updateThumb) end
	end

	function scroll:GetContent() return child end
	function scroll:GetMaxScroll()
		local viewH = scroll:GetHeight() or 260
		if viewH < 10 then viewH = 260 end
		return max(0, contentHeight - viewH)
	end

	return scroll, child
end
