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
local lastBisSignature = nil
local lastMode = "gear"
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
	lastBisSignature = nil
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

	btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	btn:SetScript("OnClick", function(self, mouseBtn)
		if mouseBtn == "RightButton" and ns.MainWindow and ns.MainWindow.HandleItemRightClick then
			if self._bisPick then
				ns.MainWindow.HandleItemRightClick(self._bisPick.itemID, self._bisPick.itemName, 1)
				return
			elseif self._setPiece then
				ns.MainWindow.HandleItemRightClick(self._setPiece.itemID, self._setPiece.itemName, 1)
				return
			end
		end
		if self._setPiece and PaperdollPanel.TryOn then
			PaperdollPanel.TryOn(self._setPiece.itemID, self._setPiece.itemName)
		end
		selectedSlotID = self._slotID
		if type(onSelectCallback) == "function" then
			onSelectCallback(self._slotID)
		end
	end)

	btn:SetScript("OnEnter", function(self)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if self._setPiece then
			local pc = self._setPiece
			local st = self._setObj
			if GameTooltip.SetItemByID then
				pcall(GameTooltip.SetItemByID, GameTooltip, pc.itemID)
			elseif GameTooltip.SetHyperlink then
				pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. tostring(pc.itemID))
			else
				GameTooltip:SetText(pc.itemName or "套装部件", T.Unpack(T.Colors.amberBright))
			end
			GameTooltip:AddLine(" ")
			if st then
				GameTooltip:AddLine(string.format("装备工坊 · %s（已穿 %d/%d · 已收集 %d/%d）",
					st.name or "套装", st.equippedCount or 0, st.totalPieces or 0, st.ownedCount or 0, st.totalPieces or 0),
					0.95, 0.67, 0.38, true)
				for _, b in ipairs(st.bonuses or {}) do
					local r, g, bl = 0.56, 0.52, 0.48
					if b.active then r, g, bl = 0.35, 0.79, 0.56 end
					GameTooltip:AddLine(string.format("(%d) 套装：%s", b.count or 2, b.text or ""), r, g, bl, true)
				end
			end
			if pc.sourceLine and pc.sourceLine ~= "" then
				GameTooltip:AddLine("来源：" .. pc.sourceLine, 0.72, 0.67, 0.63, true)
			end
			GameTooltip:AddLine("左键：单独试穿 | 右键：搜拍卖行 / 复制名称", 0.26, 0.83, 0.77, true)
			GameTooltip:Show()
			return
		end
		if self._bisSlot and self._bisPick then
			local pk = self._bisPick
			if GameTooltip.SetItemByID then
				pcall(GameTooltip.SetItemByID, GameTooltip, pk.itemID)
			elseif GameTooltip.SetHyperlink then
				pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. tostring(pk.itemID))
			else
				GameTooltip:SetText(pk.itemName or "BiS装备", T.Unpack(T.Colors.amberBright))
			end
			GameTooltip:AddLine(" ")
			local rankTag = (self._bisSlot.selectedRank == 1) and "#1 最优 BiS" or ("#" .. tostring(self._bisSlot.selectedRank or 2) .. " 备选")
			GameTooltip:AddLine(string.format("装备工坊 · BiS搭配 [%s]（共 %d 件可选）", rankTag, #(self._bisSlot.picks or {})), 0.95, 0.67, 0.38, true)
			if pk.sourceLine and pk.sourceLine ~= "" then
				GameTooltip:AddLine("来源：" .. pk.sourceLine, 0.72, 0.67, 0.63, true)
			end
			GameTooltip:AddLine("左键：右侧查看并切换备选 | 右键：搜拍卖行 / 复制名称", 0.26, 0.83, 0.77, true)
			GameTooltip:Show()
			return
		end
		local sum = self._summary
		if sum and sum.equipped and GameTooltip.SetInventoryItem then
			pcall(GameTooltip.SetInventoryItem, GameTooltip, "player", self._slotID)
		else
			GameTooltip:SetText((sum and sum.slotName or "装备槽") .. "（空槽）", T.Unpack(T.Colors.amberBright))
		end
		if sum then
			GameTooltip:AddLine(" ")
			if sum.bestGainPct and sum.bestGainPct > 0 and sum.bestItemName then
				GameTooltip:AddLine(string.format("装备工坊：可换【%s】(+%d%% · 共 %d 件备选)",
					sum.bestItemName, sum.bestGainPct, sum.candidateCount or 1), 0.35, 0.79, 0.56, true)
			else
				GameTooltip:AddLine("装备工坊：当前部位状态良好（点击查看备选）", 0.72, 0.67, 0.63)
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
	panel:SetSize(316, 496)
	T.StylePanel(panel, T.Colors.bgCard, T.Colors.border)

	-- Center 3D Model Chamber (between Left 6 slots and Right 8 slots)
	local stage = CreateFrame("Frame", nil, panel)
	stage:SetPoint("TOPLEFT", panel, "TOPLEFT", 54, -34)
	stage:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -54, 78)
	T.StylePanel(stage, T.Colors.bgInset, T.Colors.border)
	panel._stage = stage

	-- Top 3D camera control bar (Rotate Left / Right / Zoom In / Out / Reset)
	local ctrlBar = CreateFrame("Frame", nil, panel)
	ctrlBar:SetHeight(24)
	ctrlBar:SetPoint("TOPLEFT", panel, "TOPLEFT", 54, -6)
	ctrlBar:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -54, -6)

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

	-- Left column: 6 armor slots (40x40, generous 18px rhythm)
	for i, sdef in ipairs(LEFT_SLOTS) do
		local b = createSlotButton(panel, sdef, 40)
		b:SetPoint("TOPLEFT", panel, "TOPLEFT", 7, -20 - (i - 1) * 58)
	end

	-- Right column: 8 slots (40x40 symmetrical, 9px gap -> fits cleanly in 404px!)
	for i, sdef in ipairs(RIGHT_SLOTS) do
		local b = createSlotButton(panel, sdef, 40)
		b:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -7, -12 - (i - 1) * 49)
	end

	-- Bottom weapon trio: MainHand / OffHand / Ranged (40x40, centered)
	for i, sdef in ipairs(BOTTOM_SLOTS) do
		local b = createSlotButton(panel, sdef, 40)
		b:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 86 + (i - 1) * 52, 28)
	end

	-- Bottom concise color legend
	local legend = T.CreateFontString(panel, 9, T.Colors.textDim, "CENTER")
	legend:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 6, 8)
	legend:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -6, 8)
	legend:SetText("|cff58C98F绿=任务|r  |cff42D4C4青=副本|r  |cffE08E45橙=装绑|r  |cffB86BFA紫=团本|r")
	panel._legend = legend

	return panel
end

function PaperdollPanel.Refresh(report, activeSlotID, mode, auxData)
	if not panel then return end
	selectedSlotID = activeSlotID
	local T = ns.Theme
	local summaries = (report and report.slotSummaries) or {}
	local isBisMode = (mode == "bis" or mode == "pvp_bis")
	local isSetMode = (mode == "pve_sets" or mode == "pvp_sets" or mode == "set")
	local curKind = isBisMode and "bis" or (isSetMode and "set" or "gear")

	-- Leaving BiS / Set dress-up mode cleanly restores the player's actual live 3D gear
	if (lastMode == "bis" or lastMode == "set") and curKind == "gear" then
		PaperdollPanel.ResetModel()
	elseif lastMode ~= curKind then
		lastBisSignature = nil
	end
	lastMode = curKind

	if isSetMode then
		local setObj = auxData
		local piecesBySlot = (setObj and setObj.piecesBySlotID) or {}
		if panel._legend then
			panel._legend:SetText("|cff58C98F绿=已穿|r  |cff42D4C4青=在包|r  |cffE08E45橙=未获|r  |cff9C9289暗=非套装槽|r")
		end

		local ids = (setObj and setObj.pieceItemIDs) or {}
		local sig = "set:" .. tostring(setObj and setObj.id or 0) .. ":" .. tostring(#ids)
		if sig ~= lastBisSignature then
			lastBisSignature = sig
			if #ids > 0 then
				local setLbl = string.format("%s（%d/%d件）",
					(setObj and setObj.name) or "套装",
					(setObj and setObj.ownedCount) or 0,
					(setObj and setObj.totalPieces) or #ids)
				PaperdollPanel.TryOnSet(ids, setLbl)
			else
				PaperdollPanel.ResetModel()
			end
		end

		for sid, btn in pairs(slotButtons) do
			local pc = piecesBySlot[sid]
			btn._summary = summaries[sid]
			btn._bisSlot = nil
			btn._bisPick = nil
			btn._setPiece = pc
			btn._setObj = setObj
			btn._enchDot:Hide()
			btn._sel:Hide()

			if pc and pc.itemID then
				local tex = ns.Compat and ns.Compat.GetItemIcon(pc.itemID)
				if tex then
					btn._icon:SetTexture(tex)
					btn._icon:SetVertexColor(1, 1, 1, 1)
				else
					btn._icon:SetTexture(btn._placeholder)
					btn._icon:SetVertexColor(0.75, 0.70, 0.65, 0.85)
				end
				local borderCol = (pc.quality and QUALITY_COLORS[pc.quality]) or T.Colors.amberBright
				if btn._gfBorders then
					for i = 1, 4 do btn._gfBorders[i]:SetVertexColor(T.Unpack(borderCol)) end
				end
				if pc.status == "equipped" then
					btn._badgeBg:SetVertexColor(0.06, 0.22, 0.14, 0.92)
					btn._badgeTxt:SetTextColor(T.Unpack(T.Colors.green))
					btn._badgeTxt:SetText("已穿")
				elseif pc.status == "bag" then
					btn._badgeBg:SetVertexColor(0.05, 0.19, 0.20, 0.92)
					btn._badgeTxt:SetTextColor(T.Unpack(T.Colors.jade))
					btn._badgeTxt:SetText("在包")
				else
					btn._badgeBg:SetVertexColor(0.24, 0.14, 0.06, 0.92)
					btn._badgeTxt:SetTextColor(T.Unpack(T.Colors.amberBright))
					btn._badgeTxt:SetText("未获")
				end
				btn._badgeBg:Show()
				btn._badgeTxt:Show()
			else
				btn._icon:SetTexture(btn._placeholder)
				btn._icon:SetVertexColor(0.32, 0.29, 0.27, 0.30)
				if btn._gfBorders then
					for i = 1, 4 do btn._gfBorders[i]:SetVertexColor(T.Unpack(T.Colors.divider)) end
				end
				btn._badgeBg:Hide()
				btn._badgeTxt:Hide()
			end
		end
		return
	end

	if isBisMode then
		local bisData = auxData
		local slotsByID = (bisData and bisData.slotsByID) or {}
		if panel._legend then
			panel._legend:SetText("|cff58C98F绿=已穿戴|r  |cff42D4C4青=背包已有|r  |cffE08E45橙=待获取|r  |cffB8ABA0点孔位选配|r")
		end

		-- Auto-dress 3D character in the full chosen BiS loadout whenever loadout changes!
		local ids = (bisData and bisData.selectedItemIDs) or {}
		local sigParts = {
			tostring(bisData and bisData.mode or "pve"),
			tostring(bisData and bisData.specKey or ""),
			tostring(bisData and bisData.level or 60),
		}
		for i = 1, #ids do sigParts[#sigParts + 1] = tostring(ids[i]) end
		local sig = table.concat(sigParts, ",")
		if sig ~= lastBisSignature and #ids > 0 then
			lastBisSignature = sig
			local prefix = (bisData and bisData.mode == "pvp")
				and ((bisData.bracketLabel or (tostring(bisData.level or 60) .. "级PVP")) .. " · ")
				or (tostring((bisData and bisData.level) or 60) .. "级 ")
			local setLbl = string.format("%s%s %s（%d/%d）",
				prefix,
				(bisData and bisData.specName) or "",
				(bisData and bisData.mode == "pvp") and "PVP BiS" or "BiS 搭配",
				(bisData and bisData.ownedCount) or 0, (bisData and bisData.totalSlots) or 16)
			PaperdollPanel.TryOnSet(ids, setLbl)
		end

		for sid, btn in pairs(slotButtons) do
			local bsl = slotsByID[sid]
			local pk = bsl and bsl.selectedPick or nil
			btn._summary = summaries[sid]
			btn._bisSlot = bsl
			btn._bisPick = pk
			btn._setPiece = nil
			btn._setObj = nil
			btn._enchDot:Hide()

			if pk and pk.itemID then
				local tex = ns.Compat and ns.Compat.GetItemIcon(pk.itemID)
				if tex then
					btn._icon:SetTexture(tex)
					btn._icon:SetVertexColor(1, 1, 1, 1)
				else
					btn._icon:SetTexture(btn._placeholder)
					btn._icon:SetVertexColor(0.55, 0.50, 0.45, 0.65)
				end
			else
				btn._icon:SetTexture(btn._placeholder)
				btn._icon:SetVertexColor(0.45, 0.40, 0.36, 0.55)
			end

			local isSelected = (activeSlotID ~= nil and sid == activeSlotID)
			if isSelected then btn._sel:Show() else btn._sel:Hide() end

			local borderCol = T.Colors.border
			if isSelected then
				borderCol = T.Colors.amberBright
			elseif pk and pk.quality and QUALITY_COLORS[pk.quality] then
				borderCol = QUALITY_COLORS[pk.quality]
			end
			if btn._gfBorders then
				for i = 1, 4 do
					btn._gfBorders[i]:SetVertexColor(T.Unpack(borderCol))
				end
			end

			if bsl and pk then
				local st = pk.status
				if st == "equipped" then
					btn._badgeBg:SetVertexColor(0.06, 0.22, 0.14, 0.92)
					btn._badgeTxt:SetTextColor(T.Unpack(T.Colors.green))
					btn._badgeTxt:SetText("已穿")
				elseif st == "bag" then
					btn._badgeBg:SetVertexColor(0.05, 0.19, 0.20, 0.92)
					btn._badgeTxt:SetTextColor(T.Unpack(T.Colors.jade))
					btn._badgeTxt:SetText("在包")
				else
					btn._badgeBg:SetVertexColor(0.24, 0.14, 0.06, 0.92)
					btn._badgeTxt:SetTextColor(T.Unpack((bsl.selectedRank == 1) and T.Colors.amberBright or T.Colors.jade))
					btn._badgeTxt:SetText("#" .. tostring(bsl.selectedRank or 1))
				end
				btn._badgeBg:Show()
				btn._badgeTxt:Show()
			else
				btn._badgeBg:Hide()
				btn._badgeTxt:Hide()
			end
		end
		return
	end

	-- Pure Gear Upgrade Mode (live equipped gear)
	if panel._legend then
		panel._legend:SetText("|cff58C98F绿=任务|r  |cff42D4C4青=副本|r  |cffE08E45橙=装绑|r  |cffB86BFA紫=团本|r")
	end
	if modelFrame and not tryOnItemName then
		setModelUnit()
	end

	for sid, btn in pairs(slotButtons) do
		local sum = summaries[sid]
		btn._summary = sum
		btn._bisSlot = nil
		btn._bisPick = nil
		btn._setPiece = nil
		btn._setObj = nil
		btn._enchDot:Hide()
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
		if isSelected then btn._sel:Show() else btn._sel:Hide() end

		local borderCol = T.Colors.border
		if isSelected then
			borderCol = T.Colors.amberBright
		elseif eq and eq.q and QUALITY_COLORS[eq.q] then
			borderCol = QUALITY_COLORS[eq.q]
		end
		if btn._gfBorders then
			for i = 1, 4 do
				btn._gfBorders[i]:SetVertexColor(T.Unpack(borderCol))
			end
		end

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
	end
end

function PaperdollPanel.GetFrame()
	return panel
end

function PaperdollPanel.GetSlotButton(slotID)
	return slotButtons[slotID]
end
