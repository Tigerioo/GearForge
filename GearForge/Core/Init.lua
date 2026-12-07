-- GearForge Core/Init.lua
-- Addon namespace, GUID-keyed SavedVariables (Forever 16001 safe), event bus,
-- and /gf slash commands.

local ADDON_NAME, ns = ...

local GearForge = {}
ns.AddonName = ADDON_NAME
ns.Version = "2.3.0"
ns.GearForge = GearForge
_G.GearForge = GearForge

local type, pairs, ipairs, pcall, tostring, tonumber = type, pairs, ipairs, pcall, tostring, tonumber
local tremove, floor, max, min = table.remove, math.floor, math.max, math.min

---------------------------------------------------------------------------
-- Default Settings (GUID-Keyed Character Storage + Opt-In Idle Default)
---------------------------------------------------------------------------

local DEFAULT_ACCOUNT = {
	version = 1,
	ui = {
		shown = false, -- Default idle zero-disturbance: open on demand via /gf, minimap button, or hint banner
		locked = false,
		scale = 1.0,
		alpha = 0.96,
		point = { "CENTER", "UIParent", "CENTER", 0, 20 },
		hintPoint = { "TOP", "UIParent", "TOP", 0, -12 },
		minimapAngle = 172, -- distinct default angle from CraftForge (215) so icons never overlap
		minimapHidden = false,
		domain = "pve",     -- "pve" | "pvp"
		activeTab = "gear", -- PVE: "gear"|"bis"|"pve_sets"|"routes" | PVP: "pvp_bis"|"pvp_sets"|"pvp_rank" | Shared: "cart"
		showHintBanner = true,
		soundCues = true,
	},
	budget = "balanced", -- "conservative" (20%) | "balanced" (40%) | "aggressive" (80%)
	prices = {},         -- [itemID] = { price = copper, seenAt = timestamp, unlisted = bool }
	vendorPrices = {},   -- [itemID] = copper
	sharedWatchlist = {}, -- [charGUID] = { name, className, level, specName, updatedAt, items = {id,...}, boeCount, matCount }
	shoppingList = {},    -- array of account-wide queued AH purchases across characters
}

local DEFAULT_CHAR = {
	specOverride = nil,    -- nil = auto-detect from talents / default leveling spec
	bisSelections = {},    -- ["specKey:level"] = { [slotID] = itemID }
	pvpBisSelections = {}, -- ["specKey:level"] = { [slotID] = itemID }
	dismissedHints = {},
	bankCache = {},
}

local function deepCopy(src)
	if type(src) ~= "table" then return src end
	local out = {}
	for k, v in pairs(src) do
		out[k] = deepCopy(v)
	end
	return out
end

local function mergeDefaults(dst, defaults)
	if type(dst) ~= "table" then dst = {} end
	for k, v in pairs(defaults) do
		if dst[k] == nil then
			dst[k] = deepCopy(v)
		elseif type(v) == "table" and type(dst[k]) == "table" then
			mergeDefaults(dst[k], v)
		end
	end
	return dst
end

---------------------------------------------------------------------------
-- Internal Message Bus
---------------------------------------------------------------------------

local listeners = {}

function ns.On(event, fn)
	if type(event) ~= "string" or type(fn) ~= "function" then return end
	local list = listeners[event]
	if not list then
		list = {}
		listeners[event] = list
	end
	for i = 1, #list do
		if list[i] == fn then return end
	end
	list[#list + 1] = fn
end

function ns.Off(event, fn)
	local list = listeners[event]
	if not list then return end
	for i = #list, 1, -1 do
		if list[i] == fn then tremove(list, i) end
	end
end

function ns.Fire(event, ...)
	local list = listeners[event]
	if not list then return end
	for i = 1, #list do
		local ok, err = pcall(list[i], ...)
		if not ok and ns.Debug then
			ns.Debug("Event error [" .. tostring(event) .. "]: " .. tostring(err))
		end
	end
end

---------------------------------------------------------------------------
-- Chat Output & Debug
---------------------------------------------------------------------------

local PREFIX = "|cffE08E45[装备工坊]|r "

function ns.Print(msg)
	if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
		DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
	end
end

ns.debugMode = false
function ns.Debug(msg)
	if ns.debugMode then
		ns.Print("|cffB8ABA0[Debug]|r " .. tostring(msg))
	end
end

---------------------------------------------------------------------------
-- WoW Event Dispatcher & Timer
---------------------------------------------------------------------------

local wowHandlers = {}
local eventFrame

function ns.DispatchEvent(event, ...)
	local list = wowHandlers[event]
	if not list then return end
	for i = 1, #list do
		local ok, err = pcall(list[i], event, ...)
		if not ok then
			ns.Debug("WoW event error [" .. tostring(event) .. "]: " .. tostring(err))
		end
	end
end

if type(CreateFrame) == "function" then
	eventFrame = CreateFrame("Frame")
	eventFrame:SetScript("OnEvent", function(_, event, ...)
		ns.DispatchEvent(event, ...)
	end)
end

function ns.RegisterEvent(event, fn)
	if type(event) ~= "string" or type(fn) ~= "function" then return end
	local list = wowHandlers[event]
	if not list then
		list = {}
		wowHandlers[event] = list
		if eventFrame then
			pcall(eventFrame.RegisterEvent, eventFrame, event)
		end
	end
	list[#list + 1] = fn
end

function ns.After(delay, fn)
	if type(fn) ~= "function" then return end
	if C_Timer and C_Timer.After then
		C_Timer.After(delay or 0, fn)
	else
		fn()
	end
end

---------------------------------------------------------------------------
-- SavedVariables Initialization (STRICT UnitGUID key for Forever 16001)
---------------------------------------------------------------------------

function ns.GetCharKey()
	local C = ns.Compat
	if C and C.GetPlayerGUID then
		local guid = C.GetPlayerGUID()
		if guid then return guid end
	end
	local name = C and C.GetPlayerName and C.GetPlayerName() or "Unknown"
	return "Char:" .. name
end

function ns.InitDB()
	if type(GearForgeDB) ~= "table" then
		GearForgeDB = {}
	end
	mergeDefaults(GearForgeDB, DEFAULT_ACCOUNT)
	-- Migrate untouched legacy default banner position cleanly upward to top-center
	local hp = GearForgeDB.ui and GearForgeDB.ui.hintPoint
	if type(hp) == "table" and hp[1] == "TOP" and hp[3] == "TOP" and hp[4] == 0 and hp[5] == -56 then
		GearForgeDB.ui.hintPoint = { "TOP", "UIParent", "TOP", 0, -12 }
	end
	GearForgeDB.version = 1
	if type(GearForgeDB.chars) ~= "table" then
		GearForgeDB.chars = {}
	end
	local key = ns.GetCharKey()
	GearForgeDB.chars[key] = mergeDefaults(GearForgeDB.chars[key], DEFAULT_CHAR)
	ns.db = GearForgeDB
	ns.charDB = GearForgeDB.chars[key]
end

function ns.GetDB()
	if not ns.db then ns.InitDB() end
	return ns.db, ns.charDB
end

---------------------------------------------------------------------------
-- Budget Guard Configuration
---------------------------------------------------------------------------

ns.BUDGET_MODES = {
	conservative = { key = "conservative", label = "保守 (20%)", ratio = 0.20, next = "balanced" },
	balanced     = { key = "balanced",     label = "平衡 (40%)", ratio = 0.40, next = "aggressive" },
	aggressive   = { key = "aggressive",   label = "豪爽 (80%)", ratio = 0.80, next = "conservative" },
}

function ns.GetBudgetRatio()
	local db = ns.GetDB()
	local m = ns.BUDGET_MODES[db.budget or "balanced"] or ns.BUDGET_MODES.balanced
	return m.ratio, m
end

---------------------------------------------------------------------------
-- Unified Whole-Addon UI & Typography Scale (85% ~ 140%)
---------------------------------------------------------------------------

ns.UI_SCALE_PRESETS = { 1.00, 1.15, 1.30, 0.90 }

function ns.GetUIScale()
	local db = ns.GetDB()
	local s = tonumber(db and db.ui and db.ui.scale) or 1.0
	return max(0.85, min(1.40, floor(s * 100 + 0.5) / 100))
end

function ns.ApplyUIScale(val)
	local num = nil
	if type(val) == "number" then
		num = val
	elseif type(val) == "string" then
		local clean = val:gsub("%%", ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
		if clean == "default" or clean == "reset" then
			num = 1.0
		else
			num = tonumber(clean)
		end
	end
	if not num or num <= 0 then return nil end
	if num >= 50 then num = num / 100 end
	local clamped = max(0.85, min(1.40, floor(num * 100 + 0.5) / 100))
	local db = ns.GetDB()
	db.ui.scale = clamped
	db.ui.arrowScale = clamped
	ns.Fire("UI_SCALE_CHANGED", clamped)
	return clamped
end

function ns.CycleUIScale()
	local cur = ns.GetUIScale()
	local presets = ns.UI_SCALE_PRESETS
	local nextScale = presets[1]
	for i = 1, #presets do
		if math.abs(cur - presets[i]) < 0.03 then
			nextScale = presets[(i % #presets) + 1]
			break
		end
	end
	if math.abs(cur - nextScale) < 0.03 then
		nextScale = (cur < 1.10) and 1.15 or 1.00
	end
	return ns.ApplyUIScale(nextScale)
end

---------------------------------------------------------------------------
-- Addon Compartment & Slash Commands (/gf & /gearforge)
---------------------------------------------------------------------------

function GearForge_OnAddonCompartmentClick()
	if ns.MainWindow and ns.MainWindow.Toggle then
		ns.MainWindow.Toggle()
	end
end

local function handleSlash(msg)
	local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
	cmd = (cmd or ""):lower()
	rest = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")

	if cmd == "" or cmd == "show" or cmd == "toggle" then
		if ns.MainWindow and ns.MainWindow.Toggle then
			ns.MainWindow.Toggle()
		end
	elseif cmd == "scan" then
		if ns.PriceEngine and ns.PriceEngine.IsAHOpen() then
			if (rest == "alt" or rest == "all" or rest == "shared") and ns.AHUpgradeScanner and ns.AHUpgradeScanner.StartSharedAltScan then
				ns.AHUpgradeScanner.StartSharedAltScan()
			elseif (rest == "cart" or rest == "list") and ns.ShoppingList and ns.ShoppingList.ScanAllPrices then
				ns.ShoppingList.ScanAllPrices()
			elseif rest == "weapons" and ns.AHUpgradeScanner and ns.AHUpgradeScanner.StartWeaponsScan then
				ns.AHUpgradeScanner.StartWeaponsScan()
			elseif ns.AHUpgradeScanner and ns.AHUpgradeScanner.StartScan then
				ns.AHUpgradeScanner.StartScan()
			end
		else
			ns.Print("拍卖行未打开，请先与拍卖师对话打开拍卖行后再扫描。")
		end
	elseif cmd == "dungeon" or cmd == "dung" then
		if ns.MainWindow and ns.MainWindow.OpenTab then
			ns.MainWindow.OpenTab("dungeon")
		end
	elseif cmd == "quest" or cmd == "quests" or cmd == "q" then
		if ns.MainWindow and ns.MainWindow.OpenTab then
			ns.MainWindow.OpenTab("quest")
		end
	elseif cmd == "ah" or cmd == "boe" then
		if ns.MainWindow and ns.MainWindow.OpenTab then
			ns.MainWindow.OpenTab("ah")
		end
	elseif cmd == "routes" or cmd == "route" then
		if ns.MainWindow and ns.MainWindow.OpenTab then
			ns.MainWindow.OpenTab("routes")
		end
	elseif cmd == "bis" then
		local lv = tonumber(rest)
		if ns.MainWindow and ns.MainWindow.OpenBis then
			ns.MainWindow.OpenBis(lv)
		elseif ns.MainWindow and ns.MainWindow.OpenTab then
			ns.MainWindow.OpenTab("bis")
		end
	elseif cmd == "pve" then
		if ns.MainWindow and ns.MainWindow.SetDomain then
			ns.MainWindow.SetDomain("pve", true)
		end
	elseif cmd == "pvp" then
		if ns.MainWindow and ns.MainWindow.SetDomain then
			ns.MainWindow.SetDomain("pvp", true)
		end
	elseif cmd == "sets" or cmd == "pvesets" or cmd == "t1" then
		if ns.MainWindow and ns.MainWindow.OpenTab then
			ns.MainWindow.OpenTab("pve_sets")
		end
	elseif cmd == "pvpbis" or cmd == "twink" then
		local lv = tonumber(rest)
		if ns.MainWindow and ns.MainWindow.OpenPvpBis then
			ns.MainWindow.OpenPvpBis(lv)
		elseif ns.MainWindow and ns.MainWindow.OpenTab then
			ns.MainWindow.OpenTab("pvp_bis")
		end
	elseif cmd == "pvpsets" then
		if ns.MainWindow and ns.MainWindow.OpenTab then
			ns.MainWindow.OpenTab("pvp_sets")
		end
	elseif cmd == "rank" or cmd == "ranks" or cmd == "bg" then
		if ns.MainWindow and ns.MainWindow.OpenTab then
			ns.MainWindow.OpenTab("pvp_rank")
		end
	elseif cmd == "cart" or cmd == "list" or cmd == "buy" then
		if ns.MainWindow and ns.MainWindow.OpenTab then
			ns.MainWindow.OpenTab("cart")
		end
	elseif cmd == "find" or cmd == "search" then
		if ns.MainWindow and ns.MainWindow.SetSearchQuery then
			ns.MainWindow.SetSearchQuery(rest, rest == "")
		end
	elseif cmd == "hint" then
		local db = ns.GetDB()
		db.ui.showHintBanner = not (db.ui.showHintBanner ~= false)
		if db.ui.showHintBanner and ns.HintBanner and ns.HintBanner.ResetSessionDismiss then
			ns.HintBanner.ResetSessionDismiss()
		end
		if ns.HintBanner and ns.HintBanner.Refresh then ns.HintBanner.Refresh() end
		ns.Print("待机升级轻提示已" .. (db.ui.showHintBanner and "开启" or "关闭"))
	elseif cmd == "budget" then
		local db = ns.GetDB()
		local key = rest:lower()
		if key == "" then
			local cur = ns.BUDGET_MODES[db.budget or "balanced"] or ns.BUDGET_MODES.balanced
			key = cur.next
		elseif key == "20" or key == "low" then
			key = "conservative"
		elseif key == "40" or key == "mid" or key == "default" then
			key = "balanced"
		elseif key == "80" or key == "high" then
			key = "aggressive"
		end
		local chosen = ns.BUDGET_MODES[key]
		if chosen then
			db.budget = chosen.key
			ns.Print("拍卖行预算守卫已切换为：" .. chosen.label)
			ns.Fire("AUDIT_DIRTY", "budget_changed")
		else
			ns.Print("可选预算档位：/gf budget conservative（20%）| balanced（40%）| aggressive（80%）")
		end
	elseif cmd == "spec" then
		local _, charDB = ns.GetDB()
		local classFile = ns.Compat and ns.Compat.GetPlayerClass and ns.Compat.GetPlayerClass() or "WARRIOR"
		local specs = ns.Weights and ns.Weights.GetClassSpecs and ns.Weights.GetClassSpecs(classFile) or {}
		if rest == "" or rest == "auto" then
			if rest == "auto" then
				charDB.specOverride = nil
				ns.Print("专精已恢复为天赋自动识别。")
				ns.Fire("AUDIT_DIRTY", "spec_auto")
			else
				local names = {}
				for _, sp in ipairs(specs) do
					names[#names + 1] = sp.key .. "(" .. sp.name .. ")"
				end
				ns.Print("当前职业可选专精：" .. table.concat(names, " / ") .. "，输入 /gf spec <标识> 或 /gf spec auto 切换。")
			end
		else
			local matched = nil
			local low = rest:lower()
			for _, sp in ipairs(specs) do
				if sp.key:lower() == low or sp.name == rest then
					matched = sp
					break
				end
			end
			if matched then
				charDB.specOverride = matched.key
				ns.Print("已切换评分专精为：" .. matched.name)
				ns.Fire("AUDIT_DIRTY", "spec_changed")
			else
				ns.Print("未找到匹配专精：" .. rest .. "（输入 /gf spec 查看当前职业列表）")
			end
		end
	elseif cmd == "scale" then
		local applied
		if rest == "" then
			applied = ns.CycleUIScale()
		else
			applied = ns.ApplyUIScale(rest)
		end
		if applied then
			ns.Print(string.format("全局界面缩放已设为 %d%%（支持 /gf scale 85~140 或点主窗口右下角「缩放」循环切换）", floor(applied * 100 + 0.5)))
		else
			ns.Print("用法：/gf scale [85~140 或 0.85~1.40]，例如 /gf scale 115 或 /gf scale 130（直接输入 /gf scale 循环切换）。")
		end
	elseif cmd == "reset" then
		local db, charDB = ns.GetDB()
		charDB.dismissedHints = {}
		charDB.specOverride = nil
		db.ui.showHintBanner = true
		db.ui.scale = 1.0
		db.ui.point = deepCopy(DEFAULT_ACCOUNT.ui.point)
		db.ui.hintPoint = deepCopy(DEFAULT_ACCOUNT.ui.hintPoint)
		ns.ApplyUIScale(1.0)
		if ns.MainWindow and ns.MainWindow.ResetPosition then ns.MainWindow.ResetPosition() end
		if ns.HintBanner and ns.HintBanner.ResetPosition then ns.HintBanner.ResetPosition() end
		ns.Fire("AUDIT_DIRTY", "reset")
		ns.Print("已重置窗口位置、缩放比例与待机提示。")
	elseif cmd == "debug" then
		ns.debugMode = not ns.debugMode
		ns.Print("调试日志：" .. (ns.debugMode and "开启" or "关闭"))
	else
		ns.Print("命令：/gf（开关装备工坊）、/gf pve（PVE板块）、/gf pvp（PVP板块）、/gf bis [20|30|40|50|60]（PVE BiS搭配）、/gf sets（PVE套装图鉴）、/gf pvpbis [19|29|39|49|60]（PVP与小号战场BiS）、/gf pvpsets（PVP套装图鉴）、/gf rank（R1-R14军衔与四大战场）、/gf find <装备名/副本/ID>（全库搜索）、/gf routes（获取路线）、/gf quest（任务装备）、/gf ah（AH装绑）、/gf dungeon（5人本推荐）、/gf cart（购物清单）、/gf scan [alt]（全扫AH）、/gf scale [85~140]（缩放）、/gf budget（预算）、/gf spec（专精）、/gf hint（待机提示）、/gf reset（重置）")
	end
end

if _G.SlashCmdList then
	_G.SLASH_GEARFORGE1 = "/gearforge"
	_G.SLASH_GEARFORGE2 = "/gf"
	_G.SlashCmdList["GEARFORGE"] = handleSlash
end

ns.RegisterEvent("PLAYER_LOGIN", function()
	ns.InitDB()
	ns.Fire("ADDON_READY")
	ns.After(0.9, function()
		ns.Fire("AUDIT_DIRTY", "login")
	end)
end)

-- Refresh audit on key character state changes (debounced by UpgradeAggregator)
for _, ev in ipairs({
	"PLAYER_EQUIPMENT_CHANGED",
	"PLAYER_LEVEL_UP",
	"PLAYER_MONEY",
	"QUEST_TURNED_IN",
	"QUEST_ACCEPTED",
	"BAG_UPDATE_DELAYED",
	"UNIT_AURA",
	"CHARACTER_POINTS_CHANGED",
	"SKILL_LINES_CHANGED",
	"ZONE_CHANGED_NEW_AREA",
	"PLAYER_REGEN_ENABLED",
	"PLAYER_REGEN_DISABLED",
}) do
	ns.RegisterEvent(ev, function(eventName, arg1)
		if eventName == "UNIT_AURA" and arg1 ~= "player" then return end
		ns.Fire("AUDIT_DIRTY", eventName)
	end)
end

local itemLoadPending = false
ns.RegisterEvent("ITEM_DATA_LOAD_RESULT", function(_, itemID, success)
	if not success or not itemID then return end
	if ns.Items and ns.Items[itemID] and ns.Compat and ns.Compat.GetItemName then
		ns.Compat.GetItemName(itemID)
	end
	if not itemLoadPending and ns.MainWindow and ns.MainWindow.IsShown and ns.MainWindow.IsShown() then
		itemLoadPending = true
		ns.After(0.25, function()
			itemLoadPending = false
			if ns.MainWindow and ns.MainWindow.IsShown and ns.MainWindow.IsShown() then
				ns.MainWindow.Refresh()
			end
		end)
	end
end)

ns.RegisterEvent("BANKFRAME_OPENED", function()
	if ns.Compat and ns.Compat.SnapshotBank then
		ns.Compat.SnapshotBank()
		ns.Fire("AUDIT_DIRTY", "bank")
	end
end)

GearForge.ns = ns
GearForge.Version = ns.Version
