-- GearForge UI/MinimapButton.lua
-- Entry Launchers:
--   1. Draggable Obsidian Forge minimap launcher (default angle 172 deg, clear of CraftForge 215 deg).
--   2. Native Character Sheet (CharacterFrame, hotkey C) top-right quick launcher button ("装备工坊").

local _, ns = ...

local MinimapButton = {}
ns.MinimapButton = MinimapButton

local button
local charBtn
local charHooked = false
local cos, sin, rad, deg, atan2 = math.cos, math.sin, math.rad, math.deg, math.atan2

local function updatePosition()
	if not (button and Minimap) then return end
	local db = ns.GetDB()
	local angle = rad(db.ui.minimapAngle or 172)
	local radius = ((Minimap:GetWidth() or 140) * 0.5) + 8
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", cos(angle) * radius, sin(angle) * radius)
end

local function createButton()
	if button or not (Minimap and type(CreateFrame) == "function") then return end
	local db = ns.GetDB()
	local T = ns.Theme

	button = CreateFrame("Button", "GearForgeMinimapButton", Minimap)
	button:SetSize(30, 30)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")

	local bg = button:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(button)
	bg:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	bg:SetVertexColor(0.09, 0.078, 0.071, 0.96)

	local ring = button:CreateTexture(nil, "BORDER")
	ring:SetAllPoints(button)
	ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	ring:SetTexCoord(0.05, 0.60, 0.05, 0.60)
	ring:SetVertexColor(T.Unpack(T.Colors.jade))

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", button, "TOPLEFT", 5, -5)
	icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -5, 5)
	icon:SetTexture("Interface\\Icons\\INV_Sword_04")
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	local dragging = false
	button:SetScript("OnDragStart", function() dragging = true end)
	button:SetScript("OnDragStop", function() dragging = false end)
	button:SetScript("OnUpdate", function()
		if not dragging then return end
		local mx, my = Minimap:GetCenter()
		local cx, cy = GetCursorPosition()
		local scale = Minimap:GetEffectiveScale() or 1
		db.ui.minimapAngle = deg(atan2(cy / scale - my, cx / scale - mx))
		updatePosition()
	end)

	button:SetScript("OnClick", function(_, btn)
		if btn == "RightButton" then
			if ns.MainWindow and ns.MainWindow.OpenBis then
				ns.MainWindow.OpenBis()
			elseif ns.MainWindow then
				ns.MainWindow.OpenTab("bis")
			end
		elseif IsShiftKeyDown and IsShiftKeyDown() then
			if ns.MainWindow then ns.MainWindow.OpenTab("cart") end
		else
			ns.MainWindow.Toggle()
		end
	end)

	button:SetScript("OnEnter", function(self)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("GearForge 装备工坊 v" .. tostring(ns.Version or "2.0.0"), 0.95, 0.67, 0.38)
		local rep = ns.UpgradeAggregator and ns.UpgradeAggregator.GetReport()
		if rep and rep.snapshot then
			local sp = rep.snapshot
			GameTooltip:AddLine(string.format("Lv.%d %s · %s", sp.level or 1, sp.className or "", (sp.spec and sp.spec.name) or ""), 0.96, 0.94, 0.91)
			local bis = rep.bis
			GameTooltip:AddLine(string.format("高价值装备提升：%d 项 · %d级BiS进度：%d/%d",
				rep.totalHighValue or 0, (bis and bis.level) or 60, (bis and bis.ownedCount) or 0, (bis and bis.totalSlots) or 16), 0.72, 0.67, 0.63)
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("左键：打开 / 隐藏装备工坊", 0.35, 0.79, 0.56)
		GameTooltip:AddLine("右键：直达 BiS 搭配 3D 试衣间", 0.88, 0.56, 0.27)
		GameTooltip:AddLine("Shift+左键：打开跨角色购物清单", 0.26, 0.83, 0.77)
		GameTooltip:Show()
	end)

	button:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

	updatePosition()
	if db.ui.minimapHidden then button:Hide() end
end

---------------------------------------------------------------------------
-- Character Sheet (CharacterFrame) Header Quick Launcher Button
---------------------------------------------------------------------------

local function updateCharacterButton()
	if not charBtn then return end
	local rep = ns.UpgradeAggregator and ns.UpgradeAggregator.GetReport()
	local hv = (rep and rep.totalHighValue) or 0
	if hv > 0 then
		charBtn._label:SetText("装备工坊 " .. tostring(hv))
	else
		charBtn._label:SetText("装备工坊")
	end
end

local function attachCharacterButton()
	if charBtn or type(CreateFrame) ~= "function" then return end
	local cf = _G.CharacterFrame
	if not cf then return end

	local T = ns.Theme
	local closeBtn = cf.CloseButton or _G.CharacterFrameCloseButton

	charBtn = CreateFrame("Button", "GearForgeCharFrameBtn", cf)
	charBtn:SetSize(88, 20)
	local baseLvl = (closeBtn and closeBtn.GetFrameLevel and closeBtn:GetFrameLevel())
		or (cf.GetFrameLevel and cf:GetFrameLevel()) or 10
	charBtn:SetFrameLevel(baseLvl + 3)
	charBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

	if closeBtn then
		charBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
	else
		charBtn:SetPoint("TOPRIGHT", cf, "TOPRIGHT", -32, -3)
	end

	T.StylePanel(charBtn, T.Colors.bgCard, T.Colors.borderAccent)

	local glyph = T.CreateGlyph(charBtn, "forge", 10, T.Colors.amber)
	glyph:SetPoint("LEFT", charBtn, "LEFT", 6, 0)

	local lbl = T.CreateFontString(charBtn, 11, T.Colors.amberBright, "LEFT")
	lbl:SetPoint("LEFT", glyph, "RIGHT", 4, 0)
	lbl:SetText("装备工坊")
	charBtn._label = lbl

	charBtn:SetScript("OnClick", function(_, btn)
		-- Close CharacterFrame first so it never covers GearForgeMainWindow!
		if cf and cf.IsShown and cf:IsShown() then
			if type(HideUIPanel) == "function" then
				pcall(HideUIPanel, cf)
			end
			if cf:IsShown() then
				pcall(cf.Hide, cf)
			end
		end
		if btn == "RightButton" then
			ns.MainWindow.OpenTab("dungeon")
		elseif IsShiftKeyDown and IsShiftKeyDown() then
			ns.MainWindow.OpenTab("cart")
		else
			ns.MainWindow.Show()
		end
	end)

	charBtn:SetScript("OnEnter", function(self)
		self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgHover))
		T.SetBorderColor(self, T.Colors.amberBright)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
		GameTooltip:SetText("GearForge 装备工坊", 0.95, 0.67, 0.38)
		local rep = ns.UpgradeAggregator and ns.UpgradeAggregator.GetReport()
		if rep then
			local qCnt = (rep.questRoutes and rep.questRoutes.totalQuests) or #(rep.quests or {})
			local aCnt = (rep.ahRoutes and rep.ahRoutes.totalSlots) or 0
			local dCnt = (rep.dungeons and rep.dungeons.totalDungeons) or 0
			GameTooltip:AddLine(string.format("获取路线：任务 %d件 · 买装绑 %d槽 · 5人本 %d个", qCnt, aCnt, dCnt), 0.96, 0.94, 0.91)
			if rep.bestDungeon then
				GameTooltip:AddLine(string.format("最值得去副本：%s（需求 %d 件）",
					rep.bestDungeon.name or "", rep.bestDungeon.needCount or 0), 0.26, 0.83, 0.77)
			end
		end
		local cartCnt = ns.ShoppingList and ns.ShoppingList.GetPendingCount and ns.ShoppingList.GetPendingCount() or 0
		if cartCnt > 0 then
			GameTooltip:AddLine(string.format("跨角色购物清单：待购 %d 项", cartCnt), 0.95, 0.67, 0.38)
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("左键：打开 / 隐藏装备工坊", 0.35, 0.79, 0.56)
		GameTooltip:AddLine("右键：直达「获取路线 · 下副本」", 0.26, 0.83, 0.77)
		GameTooltip:AddLine("Shift+左键：直达「购物清单」", 0.88, 0.56, 0.27)
		GameTooltip:Show()
	end)

	charBtn:SetScript("OnLeave", function(self)
		self._gfBg:SetVertexColor(T.Unpack(T.Colors.bgCard))
		T.SetBorderColor(self, T.Colors.borderAccent)
		if GameTooltip then GameTooltip:Hide() end
	end)

	if cf.HookScript then
		cf:HookScript("OnShow", updateCharacterButton)
	end
	updateCharacterButton()
end

function MinimapButton.GetCharacterButton()
	return charBtn
end

local function initLaunchers()
	createButton()
	attachCharacterButton()
	if not charHooked and type(hooksecurefunc) == "function" and type(_G.ToggleCharacter) == "function" then
		charHooked = true
		hooksecurefunc("ToggleCharacter", attachCharacterButton)
	end
end

ns.On("ADDON_READY", initLaunchers)
ns.RegisterEvent("ADDON_LOADED", function(_, addonName)
	if addonName == "Blizzard_CharacterFrame" or not charBtn then
		attachCharacterButton()
	end
end)
ns.On("AUDIT_UPDATED", updateCharacterButton)
ns.On("SHOPPING_LIST_UPDATED", updateCharacterButton)
