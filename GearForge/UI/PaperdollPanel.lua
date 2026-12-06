-- GearForge UI/PaperdollPanel.lua
-- Obsidian Forge 17-Slot Character Paperdoll + Live 3D DressUpModel Try-On Viewport:
--   * Left 6 slots (Head, Neck, Shoulder, Back, Chest, Wrist)
--   * Right 8 slots (Hands, Waist, Legs, Feet, Finger 1/2, Trinket 1/2)
--   * Bottom 3 slots (MainHand, OffHand, Ranged/Relic)
--   * Center interactive 3D DressUpModel supporting mouse drag rotation, zoom, reset, and live TryOn(itemID)
--   * Zero-Tofu badges showing best upgrade gain % (+42% green=Quest / jade=Dungeon / amber=AH) & enchant gap dot

local _, ns = ...

local PaperdollPanel = {}
ns.PaperdollPanel = PaperdollPanel

local ipairs, pairs, pcall, max, min = ipairs, pairs, pcall, math.max, math.min

local LEFT_SLOTS = {
	{ id = 1,  placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Head" },
	{ id = 2,  placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Neck" },
	{ id = 3,  placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Shoulder" },
	{ id = 15, placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Chest" },
	{ id = 5,  placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Chest" },
	{ id = 9,  placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Wrists" },
}

local RIGHT_SLOTS = {
	{ id = 10, placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Hands" },
	{ id = 6,  placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Waist" },
	{ id = 7,  placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Legs" },
	{ id = 8,  placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Feet" },
	{ id = 11, placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Finger" },
	{ id = 12, placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Finger" },
	{ id = 13, placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Trinket" },
	{ id = 14, placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Trinket" },
}

local BOTTOM_SLOTS = {
	{ id = 16, placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-MainHand" },
	{ id = 17, placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-SecondaryHand" },
	{ id = 18, placeholder = "Interface\\PaperDoll\\UI-PaperDoll-Slot-Ranged" },
}

local QUALITY_COLORS = {
	[0] = { 0.55, 0.55, 0.55, 0.85 },
	[1] = { 0.85, 0.85, 0.85, 0.85 },
	[2] = { 0.12, 0.90, 0.25, 0.95 },
	[3] = { 0.20, 0.58, 0.98, 0.98 },
	[4] = { 0.68, 0.35, 0.96, 1.00 },
	[5] = { 1.00, 0.52, 0.10, 1.00 },
}

local panel
local slotButtons = {}
local modelFrame
local modelFacing = 0
local modelZoom = 1.0
local tryOnItemName = nil
local onSelectCallback = nil
local selectedSlotID = 16

local function setModelUnit()
	if not modelFrame then return end
	if modelFrame.SetUnit then pcall(modelFrame.SetUnit, modelFrame, "player") end
	if modelFrame.SetFacing then pcall(modelFrame.SetFacing, modelFrame, modelFacing) end
	if modelFrame.SetCamDistanceScale then pcall(modelFrame.SetCamDistanceScale, modelFrame, modelZoom) end
end

function PaperdollPanel.ResetModel()
	modelFacing = 0
	modelZoom = 1.0
	tryOnItemName = nil
	if modelFrame then
		if modelFrame.Dress then pcall(modelFrame.Dress, modelFrame) end
		setModelUnit()
	end
	if panel and panel._tryBanner then
		panel._tryBanner:Hide()
	end
end

function PaperdollPanel.TryOn(itemID, itemName)
	if not (modelFrame and itemID) then return false end
	if modelFrame.SetUnit then pcall(modelFrame.SetUnit, modelFrame, "player") end
	local ok = false
	if modelFrame.TryOn then
		ok = pcall(modelFrame.TryOn, modelFrame, "item:" .. tostring(itemID))
		if not ok then
			ok = pcall(modelFrame.TryOn, modelFrame, itemID)
		end
	end
	tryOnItemName = itemName or (ns.Compat and ns.Compat.GetItemName(itemID)) or ("#" .. tostring(itemID))
	if panel and panel._tryBanner then
		panel._tryBanner._txt:SetText("试穿预览：" .. tryOnItemName)
		panel._tryBanner:Show()
	end
	return ok
end

function PaperdollPanel.TryOnSet(itemIDs, setLabel)
	if not (modelFrame and type(itemIDs) == "table" and #itemIDs > 0) then return false end
	if modelFrame.SetUnit then pcall(modelFrame.SetUnit, modelFrame, "player") end
	if modelFrame.Dress then pcall(modelFrame.Dress, modelFrame) end
	local tried = 0
	for _, iid in ipairs(itemIDs) do
		if iid and modelFrame.TryOn then
			local ok = pcall(modelFrame.TryOn, modelFrame, "item:" .. tostring(iid))
			if not ok then
				ok = pcall(modelFrame.TryOn, modelFrame, iid)
			end
			if ok then tried = tried + 1 end
		end
	end
	tryOnItemName = setLabel or string.format("整套 BiS（%d 件）", tried)
	if panel and panel._tryBanner then
		panel._tryBanner._txt:SetText("试穿预览：" .. tryOnItemName)
		panel._tryBanner:Show()
	end
	return tried > 0
end

local function createSlotButton(parent, slotDef, size)
	local T = ns.Theme
	local btn = CreateFrame("Button", "GearForgeSlotBtn" .. tostring(slotDef.id), parent)
	btn:SetSize(size, size)
	btn._slotID = slotDef.id
	btn._placeholder = slotDef.placeholder

	T.StylePanel(btn, T.Colors.bgInset, T.Colors.border)

	-- Outer bright selection glow (2px inner ring, shown only when selected)
	local sel = btn:CreateTexture(nil, "OVERLAY", nil, 4)
	sel:SetAllPoints(btn)
	sel:SetTexture(T.WHITE)
	sel:SetVertexColor(T.Unpack(T.Colors.amberBright, 0.24))
	sel:Hide()
	btn._sel = sel

	local icon = btn:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
	icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	icon:SetTexture(slotDef.placeholder)
	btn._icon = icon

	-- Bottom-right upgrade gain badge (e.g. "+42%")
	local badgeBg = btn:CreateTexture(nil, "OVERLAY", nil, 5)
	badgeBg:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
	badgeBg:SetSize(size - 2, 13)
	badgeBg:SetTexture(T.WHITE)
	badgeBg:SetVertexColor(0.06, 0.16, 0.11, 0.88)
	badgeBg:Hide()
	btn._badgeBg = badgeBg

	local badgeTxt = T.CreateFontString(btn, 9, T.Colors.green, "CENTER")
	badgeTxt:SetAllPoints(badgeBg)
	badgeTxt:SetWordWrap(false)
	badgeTxt:Hide()
	btn._badgeTxt = badgeTxt

	-- Top-right 6x6 quenched jade indicator dot when enchantable slot lacks enchant
	local enchDot = btn:CreateTexture(nil, "OVERLAY", nil, 6)
	enchDot:SetSize(6, 6)
	enchDot:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -2, -2)
	enchDot:SetTexture(T.WHITE)
	enchDot:SetVertexColor(T.Unpack(T.Colors.jade))
	enchDot:Hide()
	btn._enchDot = enchDot

	btn:SetScript("OnClick", function(self)
		selectedSlotID = self._slotID
		if type(onSelectCallback) == "function" then
			onSelectCallback(self._slotID)
		end
	end)

	btn:SetScript("OnEnter", function(self)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		local sum = self._summary
		if sum and sum.equipped and GameTooltip.SetInventoryItem then
			pcall(GameTooltip.SetInventoryItem, GameTooltip, "player", self._slotID)
		else
			GameTooltip:SetText((sum and sum.slotName or "装备槽") .. "（空槽）", T.Unpack(T.Colors.amberBright))
		end
		if sum then
			GameTooltip:AddLine(" ")
			if sum.bestGainPct and sum.bestGainPct > 0 and sum.bestItemName then
				GameTooltip:AddLine(string.format("战备工坊：可换【%s】(+%d%% · 共 %d 件备选)",
					sum.bestItemName, sum.bestGainPct, sum.candidateCount or 1), 0.35, 0.79, 0.56, true)
			else
				GameTooltip:AddLine("战备工坊：当前部位状态良好（点击查看备选）", 0.72, 0.67, 0.63)
			end
			if sum.enchantStatus == "missing" or sum.enchantStatus == "upgrade" then
				GameTooltip:AddLine("附魔体检：当前部位可补附魔（点选查看推荐）", 0.26, 0.83, 0.77)
			end
		end
		GameTooltip:Show()
	end)

	btn:SetScript("OnLeave", function()
		if GameTooltip then GameTooltip:Hide() end
	end)

	slotButtons[slotDef.id] = btn
	return btn
end

function PaperdollPanel.Create(parent, onSelectSlot)
	onSelectCallback = onSelectSlot
	if panel then
		panel:SetParent(parent)
		return panel
	end
	if type(CreateFrame) ~= "function" then return nil end

	local T = ns.Theme
	panel = CreateFrame("Frame", "GearForgePaperdollPanel", parent)
	panel:SetSize(316, 444)
	T.StylePanel(panel, T.Colors.bgCard, T.Colors.border)

	-- Center 3D Model Chamber (between Left 6 slots and Right 8 slots)
	local stage = CreateFrame("Frame", nil, panel)
	stage:SetPoint("TOPLEFT", panel, "TOPLEFT", 52, -32)
	stage:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -52, 74)
	T.StylePanel(stage, T.Colors.bgInset, T.Colors.border)
	panel._stage = stage

	-- Top 3D camera control bar (Rotate Left / Right / Zoom In / Out / Reset)
	local ctrlBar = CreateFrame("Frame", nil, panel)
	ctrlBar:SetHeight(24)
	ctrlBar:SetPoint("TOPLEFT", panel, "TOPLEFT", 52, -5)
	ctrlBar:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -52, -5)

	local ctrlDefs = {
		{ label = "左转", fn = function() modelFacing = modelFacing - 0.55; setModelUnit() end },
		{ label = "右转", fn = function() modelFacing = modelFacing + 0.55; setModelUnit() end },
		{ label = "+",    fn = function() modelZoom = max(0.55, modelZoom - 0.15); setModelUnit() end },
		{ label = "-",    fn = function() modelZoom = min(1.55, modelZoom + 0.15); setModelUnit() end },
		{ label = "重置", fn = function() PaperdollPanel.ResetModel() end },
	}
	local cx = 0
	for _, cd in ipairs(ctrlDefs) do
		local w = (#cd.label <= 1) and 24 or 38
		local b = T.CreateGhostButton(ctrlBar, w, 20, cd.label, T.Colors.amberBright, true)
		b:SetPoint("LEFT", ctrlBar, "LEFT", cx, 0)
		b:SetScript("OnClick", cd.fn)
		cx = cx + w + 4
	end

	-- Live 3D DressUpModel (guarded for Forever 16001 & headless tests)
	local okM, m = pcall(CreateFrame, "DressUpModel", "GearForgeDressUpModel", stage)
	if not okM or not m then
		okM, m = pcall(CreateFrame, "PlayerModel", "GearForgeDressUpModel", stage)
	end
	if okM and m then
		m:SetPoint("TOPLEFT", stage, "TOPLEFT", 2, -2)
		m:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -2, 2)
		m:EnableMouse(true)
		m:EnableMouseWheel(true)
		local dragging = false
		local lastX = 0
		m:SetScript("OnMouseDown", function(_, btn)
			if btn == "LeftButton" and GetCursorPosition then
				dragging = true
				lastX = GetCursorPosition()
			end
		end)
		m:SetScript("OnMouseUp", function() dragging = false end)
		m:SetScript("OnUpdate", function()
			if not dragging or not GetCursorPosition then return end
			local x = GetCursorPosition()
			local dx = x - lastX
			lastX = x
			if dx ~= 0 then
				modelFacing = modelFacing + dx * 0.015
				if modelFrame.SetFacing then pcall(modelFrame.SetFacing, modelFrame, modelFacing) end
			end
		end)
		m:SetScript("OnMouseWheel", function(_, delta)
			modelZoom = max(0.55, min(1.55, modelZoom - delta * 0.12))
			if modelFrame.SetCamDistanceScale then pcall(modelFrame.SetCamDistanceScale, modelFrame, modelZoom) end
		end)
		m:SetScript("OnShow", function() setModelUnit() end)
		modelFrame = m
	end

	-- Try-on preview pill at bottom of 3D stage
	local tryBanner = CreateFrame("Frame", nil, stage)
	tryBanner:SetHeight(20)
	tryBanner:SetPoint("BOTTOMLEFT", stage, "BOTTOMLEFT", 4, 4)
	tryBanner:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -4, 4)
	T.StylePanel(tryBanner, T.Colors.bgHeader, T.Colors.borderAccent)
	local tryTxt = T.CreateFontString(tryBanner, 10, T.Colors.amberBright, "CENTER")
	tryTxt:SetAllPoints(tryBanner)
	tryTxt:SetWordWrap(false)
	tryBanner._txt = tryTxt
	tryBanner:Hide()
	panel._tryBanner = tryBanner

	-- Left column: 6 armor slots (40x40, gap 8px)
	for i, sdef in ipairs(LEFT_SLOTS) do
		local b = createSlotButton(panel, sdef, 40)
		b:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -18 - (i - 1) * 52)
	end

	-- Right column: 8 slots (38x38, gap 5px -> fits cleanly in 344px!)
	for i, sdef in ipairs(RIGHT_SLOTS) do
		local b = createSlotButton(panel, sdef, 38)
		b:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -6, -12 - (i - 1) * 44)
	end

	-- Bottom weapon trio: MainHand / OffHand / Ranged (40x40, centered)
	for i, sdef in ipairs(BOTTOM_SLOTS) do
		local b = createSlotButton(panel, sdef, 40)
		b:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 86 + (i - 1) * 52, 26)
	end

	-- Bottom concise color legend
	local legend = T.CreateFontString(panel, 9, T.Colors.textDim, "CENTER")
	legend:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 6, 7)
	legend:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -6, 7)
	legend:SetText("|cff58C98F绿=任务|r |cff42D4C4青=副本|r |cffE08E45橙=装绑|r |cffB86BFA紫=团本|r |cff42D4C4点=附魔|r")
	panel._legend = legend

	return panel
end

function PaperdollPanel.Refresh(report, activeSlotID, mode)
	if not panel then return end
	selectedSlotID = activeSlotID
	local T = ns.Theme
	local summaries = (report and report.slotSummaries) or {}
	local isEnchantMode = (mode == "enchant")

	if modelFrame and not tryOnItemName then
		setModelUnit()
	end

	for sid, btn in pairs(slotButtons) do
		local sum = summaries[sid]
		btn._summary = sum
		local eq = sum and sum.equipped

		-- Equipment icon (or dim WoW placeholder if slot empty)
		local tex = nil
		if eq then
			if GetInventoryItemTexture then
				local ok, t = pcall(GetInventoryItemTexture, "player", sid)
				if ok and t then tex = t end
			end
			tex = tex or eq.icon or (ns.Compat and ns.Compat.GetItemIcon(eq.itemID))
		end
		if tex then
			btn._icon:SetTexture(tex)
			btn._icon:SetVertexColor(1, 1, 1, 1)
		else
			btn._icon:SetTexture(btn._placeholder)
			btn._icon:SetVertexColor(0.55, 0.50, 0.45, 0.65)
		end

		-- Border color & Selection state
		local isSelected = (activeSlotID ~= nil and sid == activeSlotID)
		if isSelected then
			btn._sel:Show()
		else
			btn._sel:Hide()
		end

		local borderCol = T.Colors.border
		if isSelected then
			borderCol = T.Colors.amberBright
		elseif isEnchantMode then
			local st = sum and sum.enchantStatus
			if st == "ok" then borderCol = T.Colors.green
			elseif st == "missing" or st == "upgrade" then
				borderCol = (sum and sum.isForeverEnchant) and T.Colors.jade or T.Colors.amber
			else
				borderCol = T.Colors.border
			end
		elseif eq and eq.q and QUALITY_COLORS[eq.q] then
			borderCol = QUALITY_COLORS[eq.q]
		end

		if btn._gfBorders then
			for i = 1, 4 do
				btn._gfBorders[i]:SetVertexColor(T.Unpack(borderCol))
			end
		end

		-- Gain badge & Enchant gap dot
		if isEnchantMode then
			btn._enchDot:Hide()
			local st = sum and sum.enchantStatus
			if st == "missing" or st == "upgrade" then
				btn._badgeBg:SetVertexColor(0.24, 0.14, 0.06, 0.90)
				btn._badgeTxt:SetTextColor(T.Unpack((sum and sum.isForeverEnchant) and T.Colors.jade or T.Colors.amberBright))
				btn._badgeTxt:SetText("缺附魔")
				btn._badgeBg:Show()
				btn._badgeTxt:Show()
			elseif st == "ok" then
				btn._badgeBg:SetVertexColor(0.06, 0.20, 0.13, 0.88)
				btn._badgeTxt:SetTextColor(T.Unpack(T.Colors.green))
				btn._badgeTxt:SetText("已附")
				btn._badgeBg:Show()
				btn._badgeTxt:Show()
			else
				btn._badgeBg:Hide()
				btn._badgeTxt:Hide()
			end
		else
			-- Gear mode: show +X% best upgrade badge + top-right jade dot if missing enchant
			if sum and sum.bestGainPct and sum.bestGainPct > 0 then
				local bgC, txtC
				if sum.bestKind == "quest" then
					bgC = { 0.06, 0.20, 0.13, 0.92 }; txtC = T.Colors.green
				elseif sum.bestKind == "dungeon" then
					bgC = { 0.05, 0.19, 0.19, 0.92 }; txtC = T.Colors.jade
				elseif sum.bestKind == "raid" then
					bgC = { 0.18, 0.09, 0.26, 0.92 }; txtC = T.Colors.epic
				elseif sum.bestKind == "rep" then
					bgC = { 0.07, 0.14, 0.26, 0.92 }; txtC = T.Colors.rare
				elseif sum.bestKind == "pvp" then
					bgC = { 0.24, 0.14, 0.06, 0.92 }; txtC = T.Colors.orange
				else
					bgC = { 0.24, 0.14, 0.06, 0.92 }; txtC = T.Colors.amberBright
				end
				btn._badgeBg:SetVertexColor(bgC[1], bgC[2], bgC[3], bgC[4])
				btn._badgeTxt:SetTextColor(T.Unpack(txtC))
				btn._badgeTxt:SetText("+" .. tostring(min(999, sum.bestGainPct)) .. "%")
				btn._badgeBg:Show()
				btn._badgeTxt:Show()
			else
				btn._badgeBg:Hide()
				btn._badgeTxt:Hide()
			end

			if sum and (sum.enchantStatus == "missing" or sum.enchantStatus == "upgrade") then
				btn._enchDot:Show()
			else
				btn._enchDot:Hide()
			end
		end
	end
end

function PaperdollPanel.GetFrame()
	return panel
end

function PaperdollPanel.GetSlotButton(slotID)
	return slotButtons[slotID]
end
