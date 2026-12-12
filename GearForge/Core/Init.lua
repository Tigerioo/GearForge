-- GearForge Core/Init.lua
-- Addon namespace, GUID-keyed SavedVariables (Forever 16001 safe), event bus,
-- Opt-In navigation default (navActive = false), and /gf slash commands.

local ADDON_NAME, ns = ...

local GearForge = {}
ns.AddonName = ADDON_NAME
ns.Version = "1.6.0"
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
		arrowPoint = { "TOP", "UIParent", "TOP", 0, -76 },
		arrowShown = true,
		arrowCompact = false,
		arrowScale = 1.0,
		minimapAngle = 172, -- distinct default angle from CraftForge (215) so icons never overlap
		minimapHidden = false,
		activeTab = "gear", -- "gear" | "enchant" | "food" | "camp"
		showHintBanner = true,
		soundCues = true,
	},
	nav = {
		usePolestarNav = true,
		showWorldMapRoute = true,
		showMinimapRadar = true,
		arrivalYards = 18,
		routeLineWidth = 4,
	},
	budget = "balanced", -- "conservative" (20%) | "balanced" (40%) | "aggressive" (80%)
	prices = {},         -- [itemID] = { price = copper, seenAt = timestamp, unlisted = bool }
	vendorPrices = {},   -- [itemID] = copper
	sharedWatchlist = {}, -- [charGUID] = { name, className, level, specName, updatedAt, items = {id,...}, boeCount, matCount }
	shoppingList = {},    -- array of account-wide queued AH purchases across characters
}

local DEFAULT_CHAR = {
	specOverride = nil, -- nil = auto-detect from talents / default leveling spec
	navActive = false,  -- Explicit opt-in: NEVER show arrow or map lines on login/reload!
	activeTarget = nil, -- { mapID, x, y, title, subtitle, kind, questID, itemID }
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
		if type(dst[k]) ~= type(v) then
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
		if not ok then
			ns.ReportError(event, err)
		end
	end
end

---------------------------------------------------------------------------
-- Chat Output & Debug
---------------------------------------------------------------------------

local PREFIX = "|cffE08E45[战备工坊]|r "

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

-- Session diagnostics only. Avoid repeated chat spam from high-frequency events.
local recentErrors, warned = {}, false
function ns.ReportError(event, err)
	local text = string.format("v%s [%s] %s", ns.Version, tostring(event), tostring(err):sub(1, 260))
	if recentErrors[#recentErrors] ~= text then
		if #recentErrors == 10 then tremove(recentErrors, 1) end
		recentErrors[#recentErrors + 1] = text
	end
	if not warned then
		warned = true
		ns.Print("部分功能运行异常，请用 /gf errors 查看最近错误。")
	end
	ns.Debug(text)
end

local wowHandlers = {}
local eventFrame

function ns.DispatchEvent(event, ...)
	local list = wowHandlers[event]
	if not list then return end
	for i = 1, #list do
		local ok, err = pcall(list[i], event, ...)
		if not ok then
			ns.ReportError(event, err)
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
	local function run()
		local ok, err = pcall(fn)
		if not ok then ns.ReportError("定时器", err) end
	end
	if C_Timer and C_Timer.After then
		C_Timer.After(delay or 0, run)
	else
		run()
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

-- Keep corrupt orders for inspection, but never guess a purchase quantity.
local function repairAccountData(db)
	for id, price in pairs(db.vendorPrices) do
		if type(price) ~= "number" or price <= 0 then db.vendorPrices[id] = nil end
	end
	for id, rec in pairs(db.prices) do
		if type(rec) ~= "table" then
			db.prices[id] = nil
		else
			if type(rec.price) ~= "number" then rec.price = nil end
			if type(rec.seenAt) ~= "number" then rec.seenAt = nil end
			rec.unlisted = rec.unlisted == true
		end
	end
	local orders, keys, indices = {}, {}, {}
	for i in pairs(db.shoppingList) do
		if type(i) == "number" then indices[#indices + 1] = i end
	end
	table.sort(indices)
	for _, i in ipairs(indices) do
		local row = db.shoppingList[i]
		local valid = type(row) == "table" and type(row.itemID) == "number" and row.itemID > 0
			and type(row.qty) == "number" and row.qty > 0 and row.qty == floor(row.qty)
			and (row.bought == nil or (type(row.bought) == "number" and row.bought >= 0 and row.bought <= row.qty))
			and (row.unverified == nil or (type(row.unverified) == "number" and row.unverified > 0
				and row.unverified <= row.qty - (row.bought or 0)))
		if valid then
			if type(row.forChar) ~= "string" then row.forChar = "账号通用" end
			if type(row.forGUID) ~= "string" then row.forGUID = nil end
			if type(row.forLevel) ~= "number" then row.forLevel = 1 end
			if type(row.name) ~= "string" then row.name = "物品 #" .. row.itemID end
			if type(row.note) ~= "string" then row.note = "" end
			if type(row.slotName) ~= "string" then row.slotName = "" end
			if type(row.key) ~= "string" then row.key = tostring(row.itemID) .. "@" .. (row.forGUID or row.forChar) end
			row.bought = row.bought or 0
			if type(row.targets) ~= "table" then row.targets = nil end
			for source, count in pairs(row.targets or {}) do
				if type(count) ~= "number" or count <= 0 then row.targets[source] = nil end
			end
		end
		if valid and not keys[row.key] then
			keys[row.key] = true
			orders[#orders + 1] = row
		else
			if type(db.invalidShoppingRows) ~= "table" then db.invalidShoppingRows = {} end
			db.invalidShoppingRows[#db.invalidShoppingRows + 1] = row
			ns.ReportError("购物清单", "第 " .. i .. " 行数据异常，已单独保留，请核对。")
		end
	end
	db.shoppingList = orders
end

function ns.InitDB()
	if type(GearForgeDB) ~= "table" then
		GearForgeDB = {}
	end
	mergeDefaults(GearForgeDB, DEFAULT_ACCOUNT)
	repairAccountData(GearForgeDB)
	-- Migrate untouched legacy default banner/arrow positions cleanly upward to top-center
	local hp = GearForgeDB.ui and GearForgeDB.ui.hintPoint
	if type(hp) == "table" and hp[1] == "TOP" and hp[3] == "TOP" and hp[4] == 0 and hp[5] == -56 then
		GearForgeDB.ui.hintPoint = { "TOP", "UIParent", "TOP", 0, -12 }
	end
	local ap = GearForgeDB.ui and GearForgeDB.ui.arrowPoint
	if type(ap) == "table" and ap[1] == "TOP" and ap[3] == "TOP" and ap[4] == 0 and ap[5] == -104 then
		GearForgeDB.ui.arrowPoint = { "TOP", "UIParent", "TOP", 0, -76 }
	end
	GearForgeDB.version = 1
	if type(GearForgeDB.chars) ~= "table" then
		GearForgeDB.chars = {}
	end
	local key = ns.GetCharKey()
	GearForgeDB.chars[key] = mergeDefaults(GearForgeDB.chars[key], DEFAULT_CHAR)
	-- Enforce opt-in idle contract on login / reload: never auto-resume arrows across sessions
	GearForgeDB.chars[key].navActive = false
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
	elseif cmd == "errors" then
		if #recentErrors == 0 then ns.Print("本次登录未记录异常。") end
		for _, msg in ipairs(recentErrors) do ns.Print(msg) end
	elseif cmd == "scan" then
		if ns.PriceEngine and ns.PriceEngine.IsAHOpen() then
			if (rest == "alt" or rest == "all" or rest == "shared") and ns.AHUpgradeScanner and ns.AHUpgradeScanner.StartSharedAltScan then
				ns.AHUpgradeScanner.StartSharedAltScan()
			elseif (rest == "cart" or rest == "list") and ns.ShoppingList and ns.ShoppingList.ScanAllPrices then
				ns.ShoppingList.ScanAllPrices()
			elseif rest == "weapons" and ns.AHUpgradeScanner and ns.AHUpgradeScanner.StartWeaponsScan then
				ns.AHUpgradeScanner.StartWeaponsScan()
			elseif (rest == "food" or rest == "elixir" or rest == "weapon" or rest == "consumables") and ns.ConsumableAdvisor and ns.ConsumableAdvisor.StartScan then
				local cat = (rest == "consumables") and "all" or rest
				ns.ConsumableAdvisor.StartScan(cat)
			elseif ns.AHUpgradeScanner and ns.AHUpgradeScanner.StartScan then
				ns.AHUpgradeScanner.StartScan()
			end
		else
			ns.Print("拍卖行未打开，已为你导航至最近拍卖师。")
			if ns.Navigator and ns.Navigator.NavigateToAuctioneer then
				ns.Navigator.NavigateToAuctioneer()
			end
		end
	elseif cmd == "camp" then
		if ns.MainWindow and ns.MainWindow.OpenTab then
			ns.MainWindow.OpenTab("camp")
		end
		if ns.UpgradeAggregator then
			local rep = ns.UpgradeAggregator.GetReport()
			if rep and rep.camp then
				ns.Print(string.format("露营体检：已就绪 %d/%d 项%s",
					rep.camp.doneCount or 0, rep.camp.totalCount or 0,
					(rep.camp.buffActive and "（1小时营地增益已激活）" or "（未检测到营地增益）")))
			end
		end
	elseif cmd == "enchant" or cmd == "enchants" then
		if ns.MainWindow and ns.MainWindow.OpenTab then
			ns.MainWindow.OpenTab("enchant")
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
	elseif cmd == "cart" or cmd == "list" or cmd == "buy" then
		if ns.MainWindow and ns.MainWindow.OpenTab then
			ns.MainWindow.OpenTab("cart")
		end
	elseif cmd == "food" or cmd == "consumables" then
		if ns.MainWindow and ns.MainWindow.OpenTab then
			ns.MainWindow.OpenTab("food")
		end
	elseif cmd == "find" or cmd == "search" then
		if ns.MainWindow and ns.MainWindow.SetSearchQuery then
			ns.MainWindow.SetSearchQuery(rest, rest == "")
		end
	elseif cmd == "nav" then
		if ns.Navigator then
			if ns.Navigator.IsNavActive() then
				ns.Navigator.StopNav()
			else
				ns.Navigator.StartRecommendedNav()
			end
		end
	elseif cmd == "stop" then
		if ns.Navigator then
			ns.Navigator.StopNav()
		end
	elseif cmd == "arrow" then
		local db = ns.GetDB()
		db.ui.arrowShown = not db.ui.arrowShown
		ns.Fire("NAV_CHANGED")
		ns.Print("方向箭头已" .. (db.ui.arrowShown and "开启" or "关闭"))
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
		charDB.navActive = false
		charDB.activeTarget = nil
		charDB.dismissedHints = {}
		charDB.specOverride = nil
		db.ui.showHintBanner = true
		db.ui.scale = 1.0
		db.ui.arrowScale = 1.0
		db.ui.point = deepCopy(DEFAULT_ACCOUNT.ui.point)
		db.ui.hintPoint = deepCopy(DEFAULT_ACCOUNT.ui.hintPoint)
		db.ui.arrowPoint = deepCopy(DEFAULT_ACCOUNT.ui.arrowPoint)
		ns.ApplyUIScale(1.0)
		if ns.MainWindow and ns.MainWindow.ResetPosition then ns.MainWindow.ResetPosition() end
		if ns.HintBanner and ns.HintBanner.ResetPosition then ns.HintBanner.ResetPosition() end
		if ns.Arrow and ns.Arrow.ResetPosition then ns.Arrow.ResetPosition() end
		ns.Fire("NAV_CHANGED")
		ns.Fire("AUDIT_DIRTY", "reset")
		ns.Print("已重置窗口位置、缩放比例、待机提示与导航状态。")
	elseif cmd == "debug" then
		ns.debugMode = not ns.debugMode
		ns.Print("调试日志：" .. (ns.debugMode and "开启" or "关闭"))
	else
		ns.Print("命令：/gf（开关战备工坊）、/gf scale [85~140]（全局界面/字体缩放）、/gf find <装备名/副本/ID>（全库装备搜索）、/gf bis [20|30|40|50|60]（BiS毕业清单）、/gf routes（获取路线：任务/买/副本/BiS）、/gf quest（任务装备汇总）、/gf ah（AH装绑汇总）、/gf dungeon（最值得去的副本）、/gf cart（跨角色购物清单）、/gf scan [alt]（全扫AH武器护甲/替大号代扫）、/gf camp（露营睡袋体检）、/gf enchant（附魔体检）、/gf food（食药补给）、/gf nav（开启/关闭导航）、/gf stop（停止导航）、/gf budget（切换预算守卫）、/gf spec（切换专精）、/gf arrow（开关箭头）、/gf errors（最近错误）、/gf reset（重置）")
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
	"NEW_RECIPE_LEARNED",
}) do
	ns.RegisterEvent(ev, function(eventName, arg1)
		if eventName == "UNIT_AURA" and arg1 ~= "player" then return end
		ns.Fire("AUDIT_DIRTY", eventName)
	end)
end

local bankOpen = false
local function snapshotOpenBank()
	if bankOpen and ns.Compat and ns.Compat.SnapshotBank then
		ns.Compat.SnapshotBank()
		ns.Fire("AUDIT_DIRTY", "bank")
	end
end
ns.RegisterEvent("BANKFRAME_OPENED", function()
	bankOpen = true
	snapshotOpenBank()
end)
ns.RegisterEvent("PLAYERBANKSLOTS_CHANGED", snapshotOpenBank)
ns.RegisterEvent("BAG_UPDATE_DELAYED", snapshotOpenBank)
ns.RegisterEvent("BANKFRAME_CLOSED", function() bankOpen = false end)

GearForge.ns = ns
GearForge.Version = ns.Version
