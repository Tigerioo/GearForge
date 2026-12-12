#!/usr/bin/env luajit
-- GearForge Automated Unit Test Suite (LuaJIT 5.1)
-- Covers Forever 16001 quirks, 9-class scoring, 2H vs MH+OH, dual-slot & uniq guards,
-- random-suffix live stats, Whirlwind Axe prereq chain, AH 3-stage funnel + budget guard,
-- 10-slot Forever enchants, Consumable self-cook vs AH comparison, Camp/Sleeping Bag audit,
-- and Opt-In navigation default (navActive = false).

local TEST_DIR = arg[0]:match("^(.*[/])") or "./"
local ROOT = TEST_DIR .. "../GearForge"

local passed, failed = 0, 0
local function check(cond, msg)
	if cond then
		passed = passed + 1
	else
		failed = failed + 1
		io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
	end
end

local function section(name)
	print("  [Test] " .. name)
end

-- Minimal headless WoW API stubs for pure engine tests
local mockState = {
	guid = "Player-0-00012345",
	name = "陌上猛虎",
	race = "人类",
	classFile = "WARRIOR",
	className = "战士",
	classID = 1,
	faction = "Alliance",
	level = 39,
	money = 254000, -- 25g 40s
	talents = { 30, 0, 0 },
	now = 1765000000,
	inCombat = false,
	completedQuests = {},
	itemCounts = {},
	buffs = {},
	weaponEnch = false,
	equippedLinks = {},
	liveStatsByLink = {},
	profs = { blacksmithing = 180, cooking = 175, enchanting = 0 },
	ahOpen = false,
	auctionatorPrices = {},
	tsmPrices = {},
	secretValues = {},
}

_G.GetRealmName = function() return "" end -- Forever 16001 quirk!
_G.UnitGUID = function() return mockState.guid end
_G.UnitName = function() return mockState.name end
_G.UnitRace = function() return mockState.race, "Human" end
_G.UnitClass = function() return mockState.className, mockState.classFile, mockState.classID end
_G.UnitFactionGroup = function() return mockState.faction end
_G.UnitLevel = function() return mockState.level end
_G.GetMoney = function() return mockState.money end
_G.GetServerTime = function() return mockState.now end
_G.GetTime = function() return mockState.now end
_G.InCombatLockdown = function() return mockState.inCombat end
_G.UnitAffectingCombat = function() return mockState.inCombat end
_G.IsInInstance = function() return false, "none" end
_G.GetTalentTabInfo = function(i) return "Tab" .. i, "", mockState.talents[i] or 0 end
_G.issecretvalue = function(v) return mockState.secretValues[v] == true end
_G.IsQuestFlaggedCompleted = function(qid) return mockState.completedQuests[qid] == true end
_G.GetWeaponEnchantInfo = function() return mockState.weaponEnch, 600000, 1, 0, false, 0, 0, 0 end
_G.GetInventoryItemLink = function(_, slot) return mockState.equippedLinks[slot] end
_G.GetInventoryItemID = function(_, slot)
	local lnk = mockState.equippedLinks[slot]
	return lnk and tonumber(lnk:match("item:(%d+)")) or nil
end
_G.GetItemCount = function(iid) return mockState.itemCounts[iid] or 0 end
_G.C_Item = {
	GetItemStats = function(link) return mockState.liveStatsByLink[link] end,
	GetItemCount = function(iid) return mockState.itemCounts[iid] or 0 end,
}
_G.C_UnitAuras = {
	GetPlayerAuraBySpellID = function(sid)
		for _, b in ipairs(mockState.buffs) do
			if b.spellId == sid then return b end
		end
		return nil
	end,
	GetAuraDataByIndex = function(_, idx) return mockState.buffs[idx] end,
}
_G.C_SkillInfo = {
	GetSkillLineInfoByID = function(sid)
		local map = { [164] = "blacksmithing", [185] = "cooking", [333] = "enchanting", [171] = "alchemy", [165] = "leatherworking", [186] = "mining" }
		local k = map[sid]
		if k and mockState.profs[k] and mockState.profs[k] > 0 then
			return { name = k, rank = mockState.profs[k], maxRank = 300, isHeader = false }
		end
		return nil
	end,
}
local ns = {}
_G.C_Map = {
	GetBestMapForUnit = function() return 1453 end,
	GetPlayerMapPosition = function() return { x = 0.60, y = 0.70 } end,
	GetWorldPosFromMapPos = function(mid, vec)
		if ns.Zones and ns.Zones.MapToWorldStatic then
			local c, wx, wy = ns.Zones.MapToWorldStatic(mid, vec.x * 100, vec.y * 100)
			if c and wx and wy then return c, { x = wx, y = wy } end
		end
		return (mid == 1453 or mid == 1436 or mid == 1416) and 0 or 1, { x = vec.x * 1000, y = vec.y * 1000 }
	end,
}
_G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
_G.GearForgeDB = nil

-- Load Core, Data, Engine, Nav modules
local function loadMod(rel)
	local fn = assert(loadfile(ROOT .. "/" .. rel))
	fn("GearForge", ns)
end

for _, f in ipairs({
	"Core/Init.lua", "Core/Compat.lua", "Core/Theme.lua",
	"Data/Zones.lua", "Data/Weights.lua", "Data/Items.lua", "Data/DungeonDrops.lua", "Data/BisTags.lua",
	"Data/QuestUpgrades.lua", "Data/Milestones.lua", "Data/NpcCoords.lua",
	"Data/Enchants.lua", "Data/Consumables.lua", "Data/CampBuffs.lua",
	"Engine/GearInspector.lua", "Engine/StatScorer.lua", "Engine/QuestUpgradeEngine.lua",
	"Engine/PriceEngine.lua", "Engine/ShoppingList.lua", "Engine/AHUpgradeScanner.lua", "Engine/EnchantAdvisor.lua",
	"Engine/ConsumableAdvisor.lua", "Engine/CampAdvisor.lua", "Engine/SlotCatalog.lua", "Engine/DungeonAdvisor.lua",
	"Engine/UpgradeAggregator.lua",
	"Nav/NavBridge.lua", "Nav/Arrow.lua", "Nav/MinimapOverlay.lua",
}) do
	loadMod(f)
end

ns.InitDB()

-- Isolate the focused regression suites from each other and from legacy fixtures.
if arg[1] == "--review" then
	local suite = assert(arg[2], "expected review suite name")
	assert(suite:match("^%a+$"))
	local run = assert(loadfile(TEST_DIR .. "review_" .. suite .. ".lua"))()
	run(ns, mockState, check)
	print(string.format("==> Review %s: %d passed, %d failed.", suite, passed, failed))
	os.exit(failed == 0 and 0 or 1)
end

---------------------------------------------------------------------------
section("1. Forever 16001 GUID SavedVariables, Secret Values & Opt-In Default")
---------------------------------------------------------------------------
check(GetRealmName() == "", "Realm name is empty on Forever 16001")
check(ns.GetCharKey() == mockState.guid, "CharDB key must use UnitGUID, not Name-Realm")
local db, charDB = ns.GetDB()
check(charDB.navActive == false, "Default navActive MUST be false on login/reload")
check(ns.Navigator.IsNavActive() == false, "Navigator.IsNavActive() MUST be false initially")
check(ns.Navigator.GetActiveTarget() == nil, "No active waypoint when navActive is false")

local secretToken = {}
mockState.secretValues[secretToken] = true
check(ns.Compat.IsSecret(secretToken) == true, "Compat.IsSecret detects secret value")
check(ns.Compat.Readable(secretToken) == nil, "Compat.Readable strips secret value safely")
check(ns.Compat.Readable("safe") == "safe", "Compat.Readable passes non-secret value")

---------------------------------------------------------------------------
section("2. Random-Suffix Green Gear Live Stats & EnchantID Parsing")
---------------------------------------------------------------------------
local bearGlovesLink = "|cff1eff00|Hitem:3840:0:0:0:0:0:1204:0|h[野熊之绿铁护手]|h|r"
local enchantedSwordLink = "|cff0070dd|Hitem:6975:1900:0:0:0:0:0:0|h[旋风之斧]|h|r"
mockState.equippedLinks[10] = bearGlovesLink
mockState.liveStatsByLink[bearGlovesLink] = { ITEM_MOD_STRENGTH_SHORT = 10, ITEM_MOD_STAMINA_SHORT = 10, RESISTANCE0_NAME = 180 }
mockState.equippedLinks[16] = enchantedSwordLink

local id10, ench10 = ns.Compat.ParseItemLink(bearGlovesLink)
check(id10 == 3840 and ench10 == 0, "ParseItemLink extracts itemID=3840 and enchantID=0")
local id16, ench16 = ns.Compat.ParseItemLink(enchantedSwordLink)
check(id16 == 6975 and ench16 == 1900, "ParseItemLink extracts Crusader enchantID=1900")

local insp10 = ns.GearInspector.InspectSlot(10)
check(insp10 and insp10.s.str == 10 and insp10.s.sta == 10 and insp10.hasLiveStats == true,
	"GearInspector merges C_Item.GetItemStats for random-suffix green items")

---------------------------------------------------------------------------
section("3. 9-Class Stat Scoring, Armor Guard, 2H vs MH+OH & Dual-Slot Uniq")
---------------------------------------------------------------------------
local allClasses = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "MAGE", "WARLOCK", "PRIEST", "SHAMAN", "DRUID" }
for _, cls in ipairs(allClasses) do
	local specs = ns.Weights.GetClassSpecs(cls)
	check(specs and #specs >= 3, cls .. " has >= 3 specs")
	local defSpec = ns.StatScorer.DetectSpec(cls, { 0, 0, 0 }, nil)
	check(defSpec ~= nil and defSpec.w ~= nil, cls .. " default spec resolves")
end

-- Armor guard: Lv.39 Warrior CANNOT equip Plate (sub=4), Lv.40 CAN
local plateHelm = { inv = 1, ilvl = 42, req = 40, q = 3, cls = 4, sub = 4, s = { str = 12, sta = 12, armor = 350 } }
local armsSpec = ns.Weights.GetSpec("WARRIOR", "arms")
check(ns.StatScorer.CanEquipItem(plateHelm, "WARRIOR", 1, 39, armsSpec) == false, "Lv.39 Warrior blocked from Plate")
check(ns.StatScorer.CanEquipItem(plateHelm, "WARRIOR", 1, 40, armsSpec) == true, "Lv.40 Warrior allowed Plate")
local clothChest = { inv = 5, ilvl = 35, req = 30, q = 3, cls = 4, sub = 1, s = { int = 12, sp = 15 } }
check(ns.StatScorer.CanEquipItem(clothChest, "WARRIOR", 1, 39, armsSpec) == false, "Warrior blocked from Cloth")
local holyPal = ns.Weights.GetSpec("PALADIN", "holy_pal")
check(ns.StatScorer.CanEquipItem(clothChest, "PALADIN", 2, 45, holyPal) == true, "Holy Paladin allowed cross-armor Cloth")

-- Feral Cat Druid ignores weapon white DPS
local catSpec = ns.Weights.GetSpec("DRUID", "cat")
local highDpsNoStat = { inv = 17, cls = 2, sub = 5, s = { dmin = 120, dmax = 180, spd = 3000 } }
local feralStick = { inv = 17, cls = 2, sub = 5, s = { str = 15, agi = 15, dmin = 20, dmax = 30, spd = 3000 } }
check(ns.StatScorer.ScoreItem(highDpsNoStat, catSpec) == 0, "Feral Cat ignores raw weapon white DPS")
check(ns.StatScorer.ScoreItem(feralStick, catSpec) > 60, "Feral Cat values str/agi on staff/mace")

-- 2H vs MH+OH combined comparison
local mhWeapon = { itemID = 90001, inv = 13, cls = 2, sub = 7, s = { str = 10, dmin = 45, dmax = 80, spd = 2400 } }
local ohShield = { itemID = 90002, inv = 14, cls = 4, sub = 6, s = { str = 12, sta = 15, crit = 2, armor = 1200 } }
local weak2H   = { inv = 17, cls = 2, sub = 1, s = { str = 5, dmin = 50, dmax = 75, spd = 2500 } }
local snap2HCheck = {
	classFile = "WARRIOR", classBit = 1, level = 40, spec = armsSpec,
	slots = { [16] = mhWeapon, [17] = ohShield },
	equippedIDs = { [90001] = true, [90002] = true },
}
local ctx2H = ns.StatScorer.BuildSlotContext(snap2HCheck, mhWeapon, ohShield)
local expectedCombined = ns.StatScorer.ScoreItem(mhWeapon, armsSpec, ctx2H) + ns.StatScorer.ScoreItem(ohShield, armsSpec, ctx2H)
local wwEval = ns.StatScorer.EvaluateCandidate(6975, ns.Items[6975], snap2HCheck)
check(wwEval == nil or math.abs(wwEval.curScore - expectedCombined) < 0.2,
	"2H comparison uses MH + OH combined score, never MH alone")
check(ns.StatScorer.EvaluateCandidate(99999, weak2H, snap2HCheck) == nil,
	"Weak 2H rejected when below MH + OH combined score")

-- Dual ring slot picks weaker ring AND blocks duplicate unique ring
local ringGood = { itemID = 2933, inv = 11, cls = 4, sub = 0, uniq = true, s = { str = 10, sta = 10 } }
local ringWeak = { itemID = 90003, inv = 11, cls = 4, sub = 0, s = { sta = 2 } }
local snapRing = {
	classFile = "WARRIOR", classBit = 1, level = 39, spec = armsSpec,
	slots = { [11] = ringGood, [12] = ringWeak },
	equippedIDs = { [2933] = true, [90003] = true },
}
local dupUniq = { inv = 11, cls = 4, sub = 0, uniq = true, s = { str = 20, sta = 20 } }
check(ns.StatScorer.EvaluateCandidate(2933, dupUniq, snapRing) == nil, "Unique ring already equipped is blocked")
local newRing = { inv = 11, cls = 4, sub = 0, s = { str = 8, sta = 8 } }
local ringEv = ns.StatScorer.EvaluateCandidate(90004, newRing, snapRing)
check(ringEv ~= nil and ringEv.slotID == 12, "Dual ring evaluates against weaker slot (12)")

---------------------------------------------------------------------------
section("4. QuestUpgradeEngine: Lv.39 Warrior Whirlwind Axe & Faction Chain Start")
---------------------------------------------------------------------------
local weakMace = { itemID = 90010, inv = 17, ilvl = 28, q = 2, cls = 2, sub = 5, name = "旧战锤", s = { str = 5, dmin = 45, dmax = 70, spd = 3000 } }
local snapWar39 = ns.GearInspector.BuildSnapshot({
	classFile = "WARRIOR", level = 39, faction = "Alliance", money = 254000,
	specKey = "arms", slots = { [16] = weakMace }, professions = { blacksmithing = { rank = 180 }, cooking = { rank = 175 } },
})
local qList, covered = ns.QuestUpgradeEngine.Scan(snapWar39, {
	isCompletedFn = function() return false end,
	playerMapID = 1453,
})
check(#qList > 0, "Lv.39 Warrior finds quest upgrades")
local foundWW = nil
for _, q in ipairs(qList) do
	if q.itemID == 6975 then foundWW = q; break end
end
check(foundWW ~= nil, "Whirlwind Axe (6975) detected for Lv.39 Warrior")
check(qList[1].itemID == 6975, "Whirlwind Axe ranked #1 Hero milestone upgrade")
check(foundWW.nav and foundWW.nav.stepQuestID == 1718, "Whirlwind chain walks back to earliest prereq 1718 (岛民)")
check(foundWW.nav.mapID == 1453 or foundWW.nav.mapID == 1455, "Alliance warrior navigates to Alliance trainer (Stormwind/Ironforge), NOT Horde Thunder Bluff")

-- Verify Horde warrior resolves to Horde city for 1718!
local hordeNav = ns.QuestUpgradeEngine.ResolveChainStart(1792, "Horde", 1454, function() return false end)
check(hordeNav.mapID == 1454 or hordeNav.mapID == 1456 or hordeNav.mapID == 1458,
	"Horde warrior navigates to Horde city trainer for 1718")

-- Verify completed quest 1792 is excluded
local qListDone = ns.QuestUpgradeEngine.Scan(snapWar39, {
	isCompletedFn = function(qid) return qid == 1792 end,
	playerMapID = 1453,
})
local foundDone = false
for _, q in ipairs(qListDone) do if q.questID == 1792 then foundDone = true end end
check(not foundDone, "Completed quest 1792 is excluded")

---------------------------------------------------------------------------
section("5. AHUpgradeScanner: 3-Stage Funnel, Budget Guard & Quest Conflict Guard")
---------------------------------------------------------------------------
local mockPrices = {
	[3840] = 32000,   -- 3g 20s (within 40% of 25.4g = 10.16g)
}
local ahRep = ns.AHUpgradeScanner.Scan(snapWar39, covered, {
	money = 254000,
	budgetRatio = 0.40,
	getPriceFn = function(iid)
		if mockPrices[iid] then return mockPrices[iid], "scan" end
		-- Make slot 16 BOE super pricey (20g > 10.16g budget) to test overBudget filter!
		local it = ns.Items[iid]
		if it and it.inv == 17 then return 200000, "scan" end
		return 45000, "scan"
	end,
})
check(#ahRep.funnel > 0 and #ahRep.funnel <= 50, "Funnel compresses BOE candidates to 1..50 items (got " .. #ahRep.funnel .. ")")
check(ahRep.maxBudget == math.floor(254000 * 0.40), "Balanced budget guard is 40% of wallet")
check(#ahRep.affordable > 0, "Affordable BOE list populated")
for _, a in ipairs(ahRep.affordable) do
	check(a.price <= ahRep.maxBudget, "Every affordable BOE obeys wallet budget cap")
	check(a.grade == "S" or a.grade == "A" or a.grade == "B", "Valid S/A/B efficiency grade assigned")
end
-- Regression: Lv.34 Warrior Head BOEs down to L-9 (250498 老兵的链甲头盔 req=25) MUST be covered by AHUpgradeScanner!
local snapWar34 = ns.GearInspector.BuildSnapshot({
	classFile = "WARRIOR", level = 34, money = 1127500, specKey = "arms",
	slots = {
		[1] = { slotID = 1, itemID = 3835, name = "绿铁头盔", q = 2, ilvl = 34, inv = 1, cls = 4, sub = 3, s = { sta = 6, str = 5, armor = 165 } },
	},
})
local ahWar34 = ns.AHUpgradeScanner.Scan(snapWar34, {}, { money = 1127500, budgetRatio = 0.80, getPriceFn = function() return nil end })
local foundVetHelm = false
for _, id in ipairs(ahWar34.funnelIDs or {}) do
	if id == 250498 then foundVetHelm = true end
end
check(foundVetHelm, "Lv.34 Warrior BOE scan funnel includes L-9 blue helm 250498 (老兵的链甲头盔, req=25)")

-- Conservative budget (20% = 5.08g) filters a 6g item!
local ahTight = ns.AHUpgradeScanner.Scan(snapWar39, covered, {
	money = 254000,
	budgetRatio = 0.20,
	getPriceFn = function() return 60000, "scan" end, -- 6g > 5.08g
})
check(#ahTight.affordable == 0 and ahTight.overBudgetCount > 0 and ahTight.overBudgetCount == ahTight.pricedCount,
	"Conservative 20% budget filters all 6g items when wallet is 25.4g")

---------------------------------------------------------------------------
section("6. PriceEngine: 5-Tier Resolution, Out-of-Stock & Throttled AH Scan")
---------------------------------------------------------------------------
_G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return mockState.auctionatorPrices[id] end } } }
mockState.auctionatorPrices[3840] = 33000
local pA, srcA = ns.PriceEngine.GetUnitPrice(3840)
check(pA == 33000 and srcA == "auctionator", "PriceEngine resolves Auctionator price zero-wait")
ns.PriceEngine.RecordPrice(3840, 31000)
local pS, srcS = ns.PriceEngine.GetUnitPrice(3840)
check(pS == 31000 and srcS == "scan", "Fresh GearForge scan takes priority over Auctionator")
ns.PriceEngine.RecordUnlisted(250498)
local pU, srcU = ns.PriceEngine.GetUnitPrice(250498)
check(pU == nil and srcU == "unlisted" and ns.PriceEngine.IsOutOfStock(250498) == true,
	"Scanned 0-listing BOE returns nil/'unlisted' & IsOutOfStock == true")
-- SlotCatalog distinguishes confirmed out-of-stock from 待扫价!
local headCat = ns.SlotCatalog.GetSlotCandidates(1, { snapshot = snapWar34, coveredSlots = {} }, { sourceFilter = "ah" })
local vetRow
for _, c in ipairs(headCat.candidates or {}) do
	if c.itemID == 250498 then vetRow = c end
end
check(vetRow and vetRow.outOfStock == true and vetRow.routeSummary:find("无货", 1, true) ~= nil,
	"SlotCatalog marks scanned 0-listing BOE 250498 as 当前无货 instead of 待扫价")
ns.GetDB().vendorPrices[4470] = 38
local pV, srcV = ns.PriceEngine.GetUnitPrice(4470)
check(pV == 38 and srcV == "vendor", "Vendor price has top priority")

---------------------------------------------------------------------------
section("7. EnchantAdvisor: 10 Slots (incl. Forever Neck/Offhand) & Tier 0-3 Guard")
---------------------------------------------------------------------------
-- Case A: Lv.28 green chest + white boots + Lv.35 blue Neck + Lv.60 Caster Offhand
local snapEnchLow = ns.GearInspector.BuildSnapshot({
	classFile = "WARRIOR", level = 28, money = 50000, specKey = "arms",
	slots = {
		[5] = { slotID = 5, itemID = 1001, name = "过渡绿胸", q = 2, ilvl = 28, inv = 5, enchantID = 0 },
		[8] = { slotID = 8, itemID = 1002, name = "白字破靴", q = 1, ilvl = 15, inv = 8, enchantID = 0 },
		[2] = { slotID = 2, itemID = 1003, name = "蓝色项链", q = 3, ilvl = 28, inv = 2, enchantID = 0 },
		[16] = { slotID = 16, itemID = 6975, name = "旋风之斧", q = 3, ilvl = 40, inv = 17, enchantID = 0 },
	},
})
local enchRep = ns.EnchantAdvisor.Audit(snapEnchLow, { getPriceFn = function() return 1500 end, getItemCountFn = function() return 0 end })
local chestE, bootsE, neckE, wwE
for _, e in ipairs(enchRep.items) do
	if e.slotID == 5 then chestE = e end
	if e.slotID == 8 then bootsE = e end
	if e.slotID == 2 then neckE = e end
	if e.slotID == 16 then wwE = e end
end
check(bootsE and bootsE.status == "skip" and bootsE.tier == 0, "Tier 0 white boots skipped (don't waste enchants)")
check(chestE and chestE.tier == 1 and chestE.recTier == 1, "Lv.28 green chest gets Tier 1 budget enchant (never Tier 3)")
check(wwE and wwE.tier == 2, "Milestone Whirlwind Axe gets Tier 2 enchant")
check(neckE and neckE.slotKey == "NECK" and neckE.isForeverSlot == true and neckE.recommended ~= nil,
	"Forever exclusive NECK slot audited with real Forever enchant")

-- Case B: Lv.60 Mage with Off-hand Held (inv=23)
local snapMage60 = ns.GearInspector.BuildSnapshot({
	classFile = "MAGE", level = 60, money = 5000000, specKey = "frost",
	slots = {
		[17] = { slotID = 17, itemID = 2001, name = "团本副手书", q = 4, ilvl = 65, inv = 23, enchantID = 0 },
		[2]  = { slotID = 2,  itemID = 2002, name = "法伤项链", q = 4, ilvl = 65, inv = 2, enchantID = 0 },
	},
})
local enchMage = ns.EnchantAdvisor.Audit(snapMage60, { getPriceFn = function() return 10000 end, getItemCountFn = function() return 0 end })
local ohFound, nkFound = false, false
for _, e in ipairs(enchMage.items) do
	if e.slotKey == "OFFHAND" and e.recommended then ohFound = true end
	if e.slotKey == "NECK" and e.recommended then nkFound = true end
end
check(ohFound and nkFound, "Lv.60 Mage audits BOTH Forever NECK & OFFHAND slots")

---------------------------------------------------------------------------
section("8. ConsumableAdvisor: Buff Detection & Self-Cook vs AH Cost Compare")
---------------------------------------------------------------------------
local consRep = ns.ConsumableAdvisor.Audit(snapWar39, {
	isRecipeKnownFn = function() return true end,
	buffs = {},
	weaponEnch = false,
	getBagCountFn = function() return 0 end,
	getPriceFn = function(iid)
		-- Make food product expensive (50s) and ingredients cheap (5s) -> should recommend Self-Cook!
		for _, fd in ipairs(ns.Consumables.Foods) do
			if fd.itemID == iid then return 5000 end
		end
		return 500
	end,
})
check(#consRep.items >= 2, "ConsumableAdvisor returns top food + elixir + weapon oil/stone summary")
check(consRep.hasFoodBuff == false and consRep.missingBuffCount >= 2, "Detects missing Well Fed & Elixir buffs")
check(consRep.foodTotal >= 35, "Lv.39 Warrior covers ALL beneficial foods (" .. tostring(consRep.foodTotal) .. " foods, not just 1!)")
check(consRep.elixirTotal >= 12, "Lv.39 Warrior covers ALL beneficial elixirs (" .. tostring(consRep.elixirTotal) .. " elixirs)")
check(consRep.weaponTotal >= 15, "Lv.39 Warrior covers ALL weapon stones & stat scrolls (" .. tostring(consRep.weaponTotal) .. " items)")
local foodItem = consRep.items[1]
check(foodItem.id == "food" and foodItem.preferCraft == true and foodItem.saveCopper > 0,
	"Recommends Self-Cook when cooking mats are cheaper than AH finished food")

-- Cost-effectiveness ranking test: cheap Lv.25 Str food (6s) MUST beat overpriced Lv.35 Str food (1g50s)!
local consRank = ns.ConsumableAdvisor.Audit(snapWar39, {
	buffs = {},
	weaponEnch = false,
	getBagCountFn = function() return 0 end,
	getPriceFn = function(iid)
		if iid == 13927 then return 15000 end -- 煮熟的光滑大鱼 (Lv.35 Str) overpriced at 1g50s!
		if iid == 8364 then return 600 end    -- 秘银冠鳟 (Lv.25 Str) bargain at 6s!
		if iid == 13928 then return 2500 end  -- 烤鱿鱼 (Lv.35 Agi) mid price 25s
		return nil
	end,
})
check(consRank.foodPriced == 3, "Tracks exact priced food count (3)")
check(consRank.foods[1] and consRank.foods[1].itemID == 8364 and consRank.foods[1].grade == "S",
	"Bargain Lv.25 Str food (6s) ranks #1 S-grade above overpriced Lv.35 food (1g50s)")
local overpricedRow
for _, f in ipairs(consRank.foods) do if f.itemID == 13927 then overpricedRow = f end end
check(overpricedRow and overpricedRow.rank > 1 and (overpricedRow.grade == "C" or overpricedRow.grade == "B"),
	"Overpriced food drops in rank and gets C/B grade")
-- Verify zero pure-caster food (e.g., 13931 夜鳞鱼汤 +8 mp5) leaks into Warrior food list!
local leakedMp5 = false
for _, f in ipairs(consRank.foods) do if f.itemID == 13931 then leakedMp5 = true end end
check(not leakedMp5, "Pure Mp5 caster food (13931) is excluded for Warrior")
-- Verify sort mode switching: "power" puts strongest food first regardless of price!
local powerCopy = {}
for i, f in ipairs(consRank.foods) do powerCopy[i] = f end
ns.ConsumableAdvisor.SortEntries(powerCopy, "power")
check(powerCopy[1].powerScore >= consRank.foods[1].powerScore, "SortEntries('power') puts highest stat-gain food #1")
-- Verify Lv.60 Mage DOES receive caster/mp5 foods & Frost/Arcane elixirs!
local consMage = ns.ConsumableAdvisor.Audit(snapMage60, { buffs = {}, weaponEnch = false, getBagCountFn = function() return 0 end, getPriceFn = function() return nil end })
local mageHasMp5, mageHasFrostElix = false, false
for _, f in ipairs(consMage.foods) do if f.itemID == 13931 then mageHasMp5 = true end end
for _, e in ipairs(consMage.elixirs) do if e.itemID == 17708 or e.itemID == 13454 then mageHasFrostElix = true end end
check(mageHasMp5 and mageHasFrostElix and consMage.foodTotal >= 40,
	"Lv.60 Frost Mage covers Nightfin Soup, Frost/Arcane elixirs & >=40 beneficial foods")

-- With active Well Fed buff
local consFed = ns.ConsumableAdvisor.Audit(snapWar39, {
	buffs = { { name = "进食充分", spellId = 19705 } },
	weaponEnch = true,
	getBagCountFn = function() return 5 end,
	getPriceFn = function() return 1000 end,
})
check(consFed.hasFoodBuff == true and consFed.items[1].status == "ok", "Detects active Well Fed buff")

---------------------------------------------------------------------------
section("9. CampAdvisor: Cozy Sleeping Bag, Tents, 3-Tier Campfires & 10 Facilities")
---------------------------------------------------------------------------
local campRep = ns.CampAdvisor.Audit(snapWar39, {
	getItemCountFn = function(iid)
		if iid == 279981 or iid == 279978 then return 1 end -- owns Basic Campfire & Camp Tent
		return 0
	end,
	isQuestDoneFn = function() return false end,
	hasAuraFn = function() return false end,
})
check(campRep.ownedFireTier == 1, "Detects Basic Campfire Kit (279981)")
check(campRep.hasSleepingBag == false, "Detects missing Cozy Sleeping Bag (211527)")
check(campRep.buffActive == false, "Detects missing 1h Camp Benefits buff (1229741)")
local foundBag, foundBSFac, foundAlchFac = nil, false, false
for _, it in ipairs(campRep.items) do
	if it.id == "sleeping_bag" then foundBag = it end
	if it.id == "facility_blacksmithing" then foundBSFac = true end
	if it.id == "facility_alchemy" then foundAlchFac = true end
end
check(foundBag ~= nil and foundBag.navTarget and foundBag.navTarget.mapID == 1436,
	"Alliance Lv.39 sleeping bag navigates to Westfall (1436)")
check(foundBSFac == true and foundAlchFac == false,
	"Camp facilities filtered strictly to player's learned professions (Blacksmithing yes, Alchemy no)")

-- Horde Sleeping Bag starts in Barrens (1413)
local snapHorde = ns.GearInspector.BuildSnapshot({
	classFile = "SHAMAN", level = 20, faction = "Horde", professions = {},
})
local campHorde = ns.CampAdvisor.Audit(snapHorde, {
	getItemCountFn = function() return 0 end,
	isQuestDoneFn = function() return false end,
	hasAuraFn = function() return false end,
})
local hBag = nil
for _, it in ipairs(campHorde.items) do if it.id == "sleeping_bag" then hBag = it end end
check(hBag and hBag.navTarget and hBag.navTarget.mapID == 1413,
	"Horde sleeping bag navigates to Barrens (1413)")

---------------------------------------------------------------------------
section("10. Opt-In Navigation State Machine & Arrow / Minimap Math")
---------------------------------------------------------------------------
local started = ns.Navigator.StartNav({ mapID = 1436, x = 37.4, y = 50.8, title = "睡袋起点", kind = "camp" })
check(started == true and ns.Navigator.IsNavActive() == true, "StartNav explicitly enables navActive")
check(ns.Navigator.GetActiveTarget().mapID == 1436, "Active target stored cleanly")
ns.Navigator.StopNav(true)
check(ns.Navigator.IsNavActive() == false and ns.Navigator.GetActiveTarget() == nil, "StopNav resets to idle zero-disturbance")

local ang = ns.Arrow.ComputeRelativeAngle(0, 0, 0, 100, 0)
check(math.abs(ang - math.pi / 2) < 0.01, "Arrow.ComputeRelativeAngle computes exact relative heading")
local sx, sy, clipped = ns.MinimapOverlay.ProjectWorldPoint(0, 0, 50, 0, 200, 70, nil)
check(sx == 0 and sy > 0 and clipped == false, "MinimapOverlay.ProjectWorldPoint projects north to +Y")

---------------------------------------------------------------------------
section("11. SlotCatalog: Per-Slot Multi-Source (Quest + 5-Man Dungeon + AH BOE)")
---------------------------------------------------------------------------
local fullRep = ns.UpgradeAggregator.RunAudit({
	classFile = "WARRIOR", level = 39, faction = "Alliance", money = 254000,
	specKey = "arms", slots = { [16] = weakMace },
	isCompletedFn = function() return false end,
	playerMapID = 1453,
	getPriceFn = function() return 35000, "scan" end,
})
check(fullRep.slotSummaries ~= nil and fullRep.slotSummaries[16] ~= nil, "BuildSlotSummaries populates 17 slots")
check(fullRep.slotSummaries[3] ~= nil and fullRep.slotSummaries[2] ~= nil, "Summaries cover Shoulder(3) and Neck(2)")

local slot16All = ns.SlotCatalog.GetSlotCandidates(16, fullRep, {
	sourceFilter = "all", includeUpcoming = true,
	isCompletedFn = function() return false end,
	getPriceFn = function() return 35000, "scan" end,
})
local hasQ, hasD = false, false
for _, c in ipairs(slot16All.candidates) do
	if c.kind == "quest" then hasQ = true end
	if c.kind == "dungeon" then hasD = true end
end
check(hasQ and hasD, "Slot 16 returns both Quest & 5-Man Dungeon upgrades")

local slot16Dung = ns.SlotCatalog.GetSlotCandidates(16, fullRep, { sourceFilter = "dungeon", includeUpcoming = true })
check(#slot16Dung.candidates > 0, "Dungeon-only filter returns 5-man weapon drops")
local hasRavager = false
for _, c in ipairs(slot16Dung.candidates) do
	check(c.kind == "dungeon" and c.navTarget and c.navTarget.mapID > 0, "Dungeon drop has valid entrance navTarget")
	if c.itemID == 7717 then hasRavager = true end
end
check(hasRavager, "Slot 16 5-man Dungeon list includes Scarlet Armory drop Ravager (7717)")

local slot3Dung = ns.SlotCatalog.GetSlotCandidates(3, fullRep, { sourceFilter = "dungeon", includeUpcoming = true })
local foundHerod = false
for _, c in ipairs(slot3Dung.candidates) do
	if c.itemID == 7718 then foundHerod = true end
end
check(foundHerod, "Shoulder slot (3) includes Herod's Shoulder (7718) from Scarlet Armory")

---------------------------------------------------------------------------
section("12. Cross-Character Shared Watchlist (Bank Alt Proxy AH Scan)")
---------------------------------------------------------------------------
-- Simulate Lv.39 Main saving its watchlist
ns.GetDB().sharedWatchlist = {}
mockState.guid = "Player-0-MAIN39"
ns.AHUpgradeScanner.SaveCharWatchlist(fullRep)
local wlMain = ns.GetDB().sharedWatchlist["Player-0-MAIN39"]
check(wlMain ~= nil and #wlMain.items > 0 and wlMain.level == 39, "Main character watchlist persisted to GearForgeDB.sharedWatchlist")

-- Switch to Lv.1 Bank Alt -> should see Main's watchlist!
mockState.guid = "Player-0-BANKALT1"
local otherChars, mergedIDs = ns.AHUpgradeScanner.GetOtherCharsWatchlist()
check(#otherChars == 1 and otherChars[1].level == 39 and #mergedIDs == #wlMain.items,
	"Lv.1 Bank Alt sees Main character's watchlist cleanly")

-- Bank Alt records a scanned price into account-level GearForgeDB.prices -> Main sees it immediately!
local watchedId = mergedIDs[1]
ns.PriceEngine.RecordPrice(watchedId, 42000)
mockState.guid = "Player-0-MAIN39"
local pShared, srcShared = ns.PriceEngine.GetUnitPrice(watchedId)
check(pShared == 42000 and srcShared == "scan", "Price scanned by Bank Alt is immediately readable on Main character")

---------------------------------------------------------------------------
section("13. Automated Scoring Intelligence (Phase Scaling, Hit Cap, Racial Skill & Forever BiS)")
---------------------------------------------------------------------------
-- A. Level-phase auto adaptation: Lv.30 leveling values Stamina more than Lv.60 DPS endgame
local staItem = { inv = 5, cls = 4, sub = 3, s = { sta = 20 } }
local scLow = ns.StatScorer.ScoreItem(staItem, armsSpec, { level = 30 })
local scEnd = ns.StatScorer.ScoreItem(staItem, armsSpec, { level = 60 })
check(scLow > scEnd, "Leveling phase (Lv.30) automatically weights Stamina higher than Lv.60 DPS endgame")

-- B. Automatic Hit-Cap diminishing returns (Lv.60 Human melee hit cap = 6%)
local hitRing = { inv = 11, cls = 4, sub = 0, s = { hit = 2 } }
local scUnderCap = ns.StatScorer.ScoreItem(hitRing, armsSpec, { level = 60, raceFile = "Human", hitCap = 6, otherHit = 2 })
local scOverCap  = ns.StatScorer.ScoreItem(hitRing, armsSpec, { level = 60, raceFile = "Human", hitCap = 6, otherHit = 6 })
check(scUnderCap > scOverCap * 3.0, "Hit above automatic cap (6%) is automatically discounted to 25% weight")

-- C. Automatic Racial Weapon-Skill Synergy (Human Sword/Mace vs Axe; Orc Axe vs Sword)
local sword2H = { inv = 17, cls = 2, sub = 8, s = { dmin = 100, dmax = 150, spd = 3500 } }
local axe2H   = { inv = 17, cls = 2, sub = 1, s = { dmin = 100, dmax = 150, spd = 3500 } }
local humanSword = ns.StatScorer.ScoreItem(sword2H, armsSpec, { level = 60, raceFile = "Human" })
local humanAxe   = ns.StatScorer.ScoreItem(axe2H, armsSpec, { level = 60, raceFile = "Human" })
local orcAxe     = ns.StatScorer.ScoreItem(axe2H, armsSpec, { level = 60, raceFile = "Orc" })
local orcSword   = ns.StatScorer.ScoreItem(sword2H, armsSpec, { level = 60, raceFile = "Orc" })
check(humanSword > humanAxe, "Human automatically gets racial Sword/Mace bonus over identical Axe")
check(orcAxe > orcSword, "Orc automatically gets racial Axe bonus over identical Sword")

-- D. Automatic Forever 1.60.1 BiS phase tagging (Lv.20 & Lv.30)
local bis20 = ns.BisTags.GetTag(6627, "WARRIOR", "arms", 20)
check(bis20 ~= nil and bis20.tier == 1 and bis20.level == 20, "BisTags auto-identifies Lv.20 Warrior Arms Forever BiS (6627)")
local bisFar = ns.BisTags.GetTag(6627, "WARRIOR", "arms", 55)
check(bisFar == nil, "Lv.20 BiS tag automatically fades out at Lv.55")

-- E. AutoProfile transparent summary
local profSum = ns.StatScorer.GetAutoProfile(snapWar39)
check(profSum and profSum.phaseKey == "leveling" and profSum.hitCap == 5, "AutoProfile builds transparent leveling summary")

-- F. Exact regression test: Lv.33 Human Prot Warrior wearing Green Iron Helm (3836) checking Slot 1 (Head) -> 5-man dungeons
local greenIronHelm = ns.Items[3836]
check(greenIronHelm ~= nil, "Green Iron Helm (3836) present in Items")
local snapProt33 = ns.GearInspector.BuildSnapshot({
	classFile = "WARRIOR", level = 33, faction = "Alliance", raceFile = "Human",
	specKey = "prot", slots = { [1] = { slotID = 1, itemID = 3836, name = greenIronHelm.name, inv = 1, ilvl = 34, q = 2, cls = 4, sub = 3, s = greenIronHelm.s } },
})
local repProt33 = { snapshot = snapProt33, coveredSlots = {}, enchants = { items = {} } }
local headDung = ns.SlotCatalog.GetSlotCandidates(1, repProt33, { sourceFilter = "dungeon", includeUpcoming = true })
check(#headDung.candidates >= 4, "Lv.33 Prot Warrior sees >= 4 5-man dungeon Mail helms (got " .. #headDung.candidates .. ")")
local foundTusk, foundHerodHelm, foundSMGY = false, false, false
for _, c in ipairs(headDung.candidates) do
	if c.itemID == 6686 then foundTusk = true end
	if c.itemID == 7719 then foundHerodHelm = true end
	if c.itemID == 274291 then foundSMGY = true end
end
check(foundTusk and foundHerodHelm and foundSMGY, "Lv.33 Prot Warrior 5-man Head list includes 6686(Forever 308armor), 7719(Herod), and 274291(Forever SM GY)")

---------------------------------------------------------------------------
section("14. Cross-Character Shopping List & 1-Click AH QuickBuy")
---------------------------------------------------------------------------
ns.ShoppingList.ClearAll()
mockState.guid = "Player-0-MAIN39"
mockState.name = "陌上猛虎"
mockState.level = 39
ns.ShoppingList.Add({ itemID = 3840, name = "强击护手", qty = 1, kind = "ah", slotName = "手部" })
ns.ShoppingList.Add({ itemID = 11137, name = "梦境之尘", qty = 4, kind = "enchant", slotName = "武器" })
ns.ShoppingList.Add({ itemID = 11137, name = "梦境之尘", qty = 2, kind = "enchant", slotName = "武器" }) -- merges to 6!

-- Switch to Lv.1 Bank Alt -> full account list visible!
mockState.guid = "Player-0-BANKALT1"
mockState.name = "拍卖小号"
mockState.level = 1
local cartItems, pendingCnt = ns.ShoppingList.GetItems()
check(#cartItems == 2 and pendingCnt == 2, "Bank Alt sees 2 pending items queued by Main character")
local dustRow
for _, ci in ipairs(cartItems) do if ci.itemID == 11137 then dustRow = ci end end
check(dustRow and dustRow.qty == 6 and dustRow.forChar == "陌上猛虎", "Duplicate shopping adds merge qty cleanly (4+2=6) & keep Main name")

check(ns.ShoppingList.ExportToAuctionator == nil, "ExportToAuctionator removed cleanly per user preference")

-- Test 1-Click Buy via C_AuctionHouse.PlaceBid (BOE) & Start/ConfirmCommoditiesPurchase (Commodity)
local bidsPlaced, commStarted, commConfirmed = 0, 0, 0
_G.AuctionHouseFrame = { IsShown = function() return true end, SelectBrowseResult = function() end }
_G.C_AuctionHouse = {
	IsThrottledMessageSystemReady = function() return true end,
	MakeItemKey = function(iid) return { itemID = iid } end,
	GetItemKeyInfo = function(k) return { itemID = k.itemID, isCommodity = (k.itemID == 11137) } end,
	SendSearchQuery = function() end,
	GetNumItemSearchResults = function() return 1 end,
	GetItemSearchResultInfo = function() return { auctionID = 9001, buyoutAmount = 25000 } end,
	GetNumCommoditySearchResults = function() return 1 end,
	GetCommoditySearchResultInfo = function() return { unitPrice = 1500, quantity = 20 } end,
	PlaceBid = function(aid, amt) if aid == 9001 and amt == 25000 then bidsPlaced = bidsPlaced + 1 end end,
	StartCommoditiesPurchase = function(iid, qty) if iid == 11137 and qty == 6 then commStarted = commStarted + 1 end end,
	ConfirmCommoditiesPurchase = function(iid, qty) if iid == 11137 and qty == 6 then commConfirmed = commConfirmed + 1 end end,
}
mockState.money = 500000 -- 50g
do
	local PE, SL, AH = ns.PriceEngine, ns.ShoppingList, _G.C_AuctionHouse
	local oldTimer, timers = _G.C_Timer, {}
	_G.C_Timer = { After = function(delay, fn)
		if delay >= 2 then timers[#timers + 1] = fn else fn() end
	end }
	ns.DispatchEvent("AUCTION_HOUSE_SHOW")
	local boe = SL.GetNextPending()
	ns.DispatchEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3840 })
	check(not PE.GetReadyListing(3840), "Passive results never arm a purchase")
	PE.SearchItemInAH(3840)
	ns.DispatchEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3840 })
	local ready = PE.GetReadyListing(3840)
	check(ready and ready.auctionID == 9001 and ready.buyoutAmount == 25000, "Explicit search selects a priced auction")
	mockState.money = 0
	check(not PE.QuickBuyReady(3840, 1, boe.key) and bidsPlaced == 0, "Empty wallet blocks gear purchase")
	mockState.money = 500000
	check(PE.QuickBuyReady(3840, 1, boe.key) and bidsPlaced == 1, "Gear purchase is submitted once")
	check(not PE.QuickBuyReady(3840, 1, boe.key) and bidsPlaced == 1, "Duplicate submission is blocked")
	ns.DispatchEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 9002)
	check(SL.GetPendingCount() == 2, "Submitting or receiving another auction's receipt does not complete a row")
	ns.DispatchEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 9001)
	check(SL.GetPendingCount() == 1, "Matching auction receipt completes gear row")

	PE.SearchItemInAH(11137, nil, 6)
	ns.DispatchEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 11137)
	check(PE.QuickBuyReady(11137, 6, dustRow.key, 9000) and commStarted == 1, "Commodity quote requested")
	check(not PE.QuickBuyReady(11137, 6, dustRow.key, 9000) and commStarted == 1, "Cannot issue duplicate quote")
	ns.DispatchEvent("COMMODITY_PRICE_UPDATED", 1500, 9000)
	check(commConfirmed == 0 and SL.GetPendingCount() == 1, "No automatic charge on commodity quote")
	check(PE.QuickBuyReady(11137, 6, dustRow.key, 9000) and commConfirmed == 1, "A second click confirms the exact total")
	ns.DispatchEvent("COMMODITY_PURCHASED", 11137, 5)
	ns.DispatchEvent("COMMODITY_PURCHASED", 11138, 6)
	ns.DispatchEvent("COMMODITY_PURCHASE_SUCCEEDED")
	check(SL.GetPendingCount() == 1, "Wrong or unidentifiable receipt cannot advance cart")
	ns.DispatchEvent("COMMODITY_PURCHASED", 11137, 6)
	check(SL.GetPendingCount() == 0 and SL.ClearBought() == 2, "Exact receipt resolves the commodity purchase")

	local z = SL.Add({ itemID = 3840, forChar = "Z", qty = 2 })
	local a = SL.Add({ itemID = 3840, forChar = "A", qty = 2 })
	PE.SearchItemInAH(3840)
	AH.GetNumItemSearchResults = function() return 2 end
	AH.GetItemSearchResultInfo = function(_, i)
		if i == 1 then return { auctionID = 123, minBid = 1 } end
		return { auctionID = 456, buyoutAmount = 20000 }
	end
	ns.DispatchEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3840 })
	check(PE.GetBuyQuote(3840, 2) == 20000 and PE.GetUnitPrice(3840) == 20000, "Bid-only listings never supply the buyout price")
	AH.PlaceBid = function() return false end
	check(not PE.QuickBuyReady(3840, 2, a.key) and not PE.GetPendingPurchase() and a.bought == 0 and z.bought == 0,
		"An explicit false bid result leaves both cart rows pending")
	AH.PlaceBid = function() end
	PE.SearchItemInAH(3840)
	ns.DispatchEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3840 })
	PE.QuickBuyReady(3840, 2, a.key)
	ns.DispatchEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 456)
	ns.DispatchEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 456)
	mockState.itemCounts[3840] = 1
	ns.DispatchEvent("BAG_UPDATE_DELAYED")
	mockState.itemCounts[3840] = nil
	check(a.bought == 1 and z.bought == 0, "Same item, two characters: one matching receipt is applied once, ignoring bag changes")
	PE.SearchItemInAH(3840)
	ns.DispatchEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3840 })
	PE.QuickBuyReady(3840, 2, z.key)
	timers[#timers]()
	check(z.unverified == 1 and z.bought == 0 and not PE.GetPendingPurchase(), "Receipt timeout preserves a manual reconciliation marker")
	check(SL.ResolveUnverified(z.key, true) and z.bought == 1, "Manual reconciliation uses only the submitted quantity")
	SL.ClearAll()
	local row = SL.Add({ itemID = 11137, qty = 5 })
	AH.GetNumCommoditySearchResults = function() return 2 end
	AH.GetCommoditySearchResultInfo = function(_, i)
		if i == 1 then return { unitPrice = 25, quantity = 4 } end
		return { unitPrice = 1, quantity = 1 }
	end
	PE.SearchItemInAH(11137)
	ns.DispatchEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 11137)
	check(PE.GetBuyQuote(11137, 5) == 101 and PE.FormatBuyPrice(101) == "1银1铜", "Tiered total includes exact copper")
	check(not PE.GetBuyQuote(11137, 6) and not PE.QuickBuyReady(11137, 6, row.key), "Insufficient stock rejects the whole order")
	PE.QuickBuyReady(11137, 5, row.key, 101)
	check(not SL.ClearAll() and SL.FindByKey(row.key) == row, "An in-flight quote protects its cart row")
	ns.DispatchEvent("COMMODITY_PRICE_UPDATED", 30, 150)
	check(PE.GetBuyQuote(11137, 5) == 150 and not PE.QuickBuyReady(11137, 5, row.key, 101), "A stale amount does not confirm a higher price")
	mockState.money = 149
	check(not PE.QuickBuyReady(11137, 5, row.key, 150) and row.bought == 0, "Confirm checks current wallet again")
	mockState.money = 500000
	for _, event in ipairs({"COMMODITY_PURCHASE_FAILED", "AUCTION_HOUSE_CLOSED"}) do
		PE.SearchItemInAH(11137, nil, 5)
		ns.DispatchEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 11137)
		PE.QuickBuyReady(11137, 5, row.key, 101)
		ns.DispatchEvent("COMMODITY_PRICE_UPDATED", 30, 150)
		PE.QuickBuyReady(11137, 5, row.key, 150)
		ns.DispatchEvent(event)
		ns.DispatchEvent("COMMODITY_PURCHASED", 11137, 5)
		check(row.bought == 0 and row.unverified == 5 and not PE.GetPendingPurchase(),
			"Ambiguous result retains the submitted quantity and ignores late events: " .. event)
		if event == "AUCTION_HOUSE_CLOSED" then ns.DispatchEvent("AUCTION_HOUSE_SHOW") end
		PE.SearchItemInAH(11137, nil, 5)
		ns.DispatchEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 11137)
		check(not PE.QuickBuyReady(11137, 5, row.key, 101) and SL.ResolveUnverified(row.key, false)
			and row.bought == 0 and not row.unverified, "Manual verification is required before retrying")
	end
	SL.ClearAll()
	local main = SL.Add({ itemID = 11137, qty = 1 })
	mockState.guid = "Player-0-SECOND"
	local other = SL.Add({ itemID = 11137, qty = 2 })
	check(main.key ~= other.key and main.forGUID ~= other.forGUID, "Identical character names on different realms do not merge")
	local updates = 0
	local function onCart() updates = updates + 1 end
	ns.On("SHOPPING_LIST_UPDATED", onCart)
	local mats = { { itemID = 11137, qty = 3, slotName = "胸甲" }, { itemID = 11137, qty = 2, slotName = "项链" } }
	SL.AddMany(mats, { fillMissing = true })
	SL.AddMany(mats, { fillMissing = true })
	check(other.qty == 5 and updates == 1, "Automatic restock is idempotent and emits one update for two sources")
	ns.Off("SHOPPING_LIST_UPDATED", onCart)
	SL.ClearAll()
	mockState.guid = "Player-0-BANKALT1"

	PE.RecordPrice(11137, 100)
	local gotPrice, gotTotal
	PE.StartBatchScan({ 11137, 310000 }, "Test", function(p, t) gotPrice, gotTotal = p, t end)
	ns.DispatchEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 310000)
	local stats = PE.GetScanStatus()
	check(gotPrice == 2 and gotTotal == 2 and stats.cached == 1 and stats.live == 1, "Cached and queried items count toward the same total")
	PE.StartBatchScan({ 320000 })
	timers[#timers]()
	check(not PE.IsOutOfStock(320000) and not PE.IsScanning() and PE.GetScanStatus().failed == 1, "A timeout is not a stock observation")
	PE.RecordPrice(320001, 22)
	PE.RecordUnlisted(320001)
	PE.StartBatchScan({ 320001 })
	check(PE.IsScanning(), "An unlisted record with a prior positive price cannot satisfy a fresh scan")
	AH.GetNumCommoditySearchResults = function() return 0 end
	AH.HasFullCommoditySearchResults = function() return true end
	ns.DispatchEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 320001)
	check(PE.GetScanStatus().empty == 1 and PE.GetScanStatus().priced == 0, "Confirmed empty results are counted separately")
	for i, checkFull in ipairs({false, function() return false end, function() error("unavailable") end}) do
		local id = 320010 + i
		AH.HasFullCommoditySearchResults = checkFull or nil
		PE.RecordPrice(id, 22)
		PE.SearchItemInAH(id)
		ns.DispatchEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
		check(not PE.IsOutOfStock(id) and PE.GetAHPrice(id) == 22 and PE.GetSearchState().status == "error",
			"Unknown or partial empty results keep the last price and allow retry")
	end
	AH.IsThrottledMessageSystemReady = function() return false end
	PE.StartBatchScan({ 320002 })
	timers[#timers]()
	check(not PE.IsScanning() and not PE.IsOutOfStock(320002), "Throttle timeout exits without assigning stock")
	AH.IsThrottledMessageSystemReady = function() return true end
	PE.SearchItemInAH(11137)
	timers[#timers]()
	check(PE.GetSearchState().status == "error", "No reply to manual search allows retry")
	ns.DispatchEvent("AUCTION_HOUSE_CLOSED")
	_G.C_Timer = oldTimer
end
_G.AuctionHouseFrame = nil
_G.C_AuctionHouse = nil

---------------------------------------------------------------------------
section("15. DungeonAdvisor: Best 5-Man Dungeon Ranking (Leveling & Lv.60 Endgame)")
---------------------------------------------------------------------------
-- A. Lv.33 Prot Warrior (wearing Green Iron Helm + weak weapon)
mockState.itemCounts = {}
local rep33Full = ns.UpgradeAggregator.RunAudit({
	classFile = "WARRIOR", level = 33, faction = "Alliance", raceFile = "Human",
	specKey = "prot", money = 168100,
	slots = {
		[1] = { slotID = 1, itemID = 3836, name = greenIronHelm.name, inv = 1, ilvl = 34, q = 2, cls = 4, sub = 3, s = greenIronHelm.s },
		[16] = weakMace,
	},
	isCompletedFn = function() return false end,
})
check(rep33Full.dungeons and rep33Full.bestDungeon ~= nil, "Lv.33 Prot Warrior ranks worthwhile 5-man dungeons")
check(rep33Full.bestDungeon.needCount >= 2 and rep33Full.bestDungeon.totalGainPct > 0, "Top dungeon reports exact remaining needCount & totalGainPct")
check(rep33Full.bestDungeon.navTarget and rep33Full.bestDungeon.navTarget.mapID > 0, "Top dungeon provides valid entrance navigation waypoint")

-- Verify owning a boss drop in bags automatically deducts it from dungeon needCount!
local firstDropID = rep33Full.bestDungeon.drops[1].itemID
local beforeNeed = rep33Full.bestDungeon.needCount
local bestKey = rep33Full.bestDungeon.key
mockState.itemCounts[firstDropID] = 1
local dungAfterLoot = ns.DungeonAdvisor.Rank(rep33Full.snapshot, rep33Full.quests)
local afterBucket
for _, dbk in ipairs(dungAfterLoot.list) do if dbk.key == bestKey then afterBucket = dbk end end
check(not afterBucket or afterBucket.needCount == beforeNeed - 1, "Looting a dungeon drop into bags automatically deducts needCount")
mockState.itemCounts = {}

-- B. Lv.60 Endgame Pre-BiS Warrior -> ranks Lv.55-60 5-man dungeons!
local rep60 = ns.UpgradeAggregator.RunAudit({
	classFile = "WARRIOR", level = 60, faction = "Alliance", raceFile = "Human",
	specKey = "arms", money = 1500000,
	slots = { [16] = weakMace },
	isCompletedFn = function() return false end,
})
check(rep60.dungeons and rep60.dungeons.totalDungeons >= 4 and rep60.bestDungeon ~= nil, "Lv.60 Warrior sees >= 4 endgame 5-man pre-BiS dungeons (got " .. (rep60.dungeons and rep60.dungeons.totalDungeons or 0) .. ")")
check(rep60.bestDungeon.maxLv >= 55 and rep60.bestDungeon.levelFit == "满级必刷", "Lv.60 top dungeon is an endgame 55-60 dungeon labeled 满级必刷")

-- C. showAllLevels returns dungeons across all brackets
local dungAll = ns.DungeonAdvisor.Rank(rep33Full.snapshot, rep33Full.quests, { showAllLevels = true })
check(dungAll.totalDungeons > rep33Full.dungeons.totalDungeons, "showAllLevels expands dungeon advisor across all 5-man brackets")

-- D. 3-Way Route Summaries: Quest Zones + AH Slot-Best Buy Summary
check(fullRep.questRoutes and fullRep.questRoutes.totalQuests > 0 and #(fullRep.questRoutes.zones) > 0,
	"SummarizeQuests builds zone-grouped quest acquisition routes")
check(fullRep.questRoutes.bestZone and fullRep.questRoutes.bestZone.count >= 1 and fullRep.questRoutes.bestZone.totalGainPct > 0,
	"Best quest zone reports count & totalGainPct cleanly")
check(fullRep.ahRoutes and fullRep.ahRoutes.totalSlots > 0,
	"SummarizeAH builds slot-deduplicated gold-buy BOE summary")
local seenAHSlot = {}
local dupSlot = false
for _, ai in ipairs(fullRep.ahRoutes.items) do
	if seenAHSlot[ai.slotID] then dupSlot = true end
	seenAHSlot[ai.slotID] = true
end
check(not dupSlot, "SummarizeAH deduplicates to #1 best BOE candidate per gear slot (no double-buy clutter)")
check(fullRep.ahRoutes.pricedCount > 0 and fullRep.ahRoutes.estimatedCost > 0,
	"SummarizeAH calculates total estimated gold cost across priced best-per-slot BOEs")

---------------------------------------------------------------------------
section("16. Multi-Modal Step-by-Step Route Planner (Flight/Boat/Zeppelin/Hearthstone/Teleport)")
---------------------------------------------------------------------------
-- A. Lv.33 Alliance in North STV -> Scarlet Monastery (Hearthstone on CD): MUST use Flight via Southshore (NEVER straight line or Lv.55 Plaguelands!)
local cSTV, xSTV, ySTV = ns.Zones.MapToWorldStatic(1434, 35, 11)
local stepsSM, secSM, sumSM = ns.NavBridge.PlanJourney(
	{ c = cSTV, wx = xSTV, wy = ySTV, mapID = 1434, x = 35, y = 11 },
	{ mapID = 1420, x = 85.4, y = 32.0, title = "血色修道院入口" },
	{ faction = "Alliance", level = 33, hearthReady = false }
)
check(#stepsSM >= 3 and secSM > 0, "STV -> Scarlet Monastery splits into >= 3 multi-step guidance legs")
local hasFlightStep, usesSouthshore, avoidsWPL = false, false, true
for _, s in ipairs(stepsSM) do
	if s.kind == "flight" then hasFlightStep = true end
	if s.title and s.title:find("南海镇", 1, true) then usesSouthshore = true end
	if s.title and (s.title:find("冰风岗", 1, true) or s.title:find("鹰巢山", 1, true)) then avoidsWPL = false end
end
check(hasFlightStep and usesSouthshore and avoidsWPL, "Lv.33 Alliance STV -> SM uses safe Southshore flight & avoids high-level WPL/Hinterlands (" .. sumSM .. ")")

-- B. Same route with Hearthstone bound in Ironforge READY -> uses Hearthstone as Step 1 & saves major time!
local stepsHS, secHS = ns.NavBridge.PlanJourney(
	{ c = cSTV, wx = xSTV, wy = ySTV, mapID = 1434, x = 35, y = 11 },
	{ mapID = 1420, x = 85.4, y = 32.0, title = "血色修道院入口" },
	{ faction = "Alliance", level = 33, hearthReady = true, bindLoc = "铁炉堡" }
)
check(stepsHS[1] and stepsHS[1].kind == "hearth" and secHS < secSM, "Ready Ironforge Hearthstone becomes Step 1 and reduces travel time")

-- C. Cross-continent Alliance Stormwind -> Razorfen Kraul (Barrens): MUST include Boat leg!
local cSW, xSW, ySW = ns.Zones.MapToWorldStatic(1453, 60, 72)
local stepsRFK = ns.NavBridge.PlanJourney(
	{ c = cSW, wx = xSW, wy = ySW, mapID = 1453, x = 60, y = 72 },
	{ mapID = 1413, x = 42.3, y = 89.6, title = "剃刀沼泽入口" },
	{ faction = "Alliance", level = 33, hearthReady = false }
)
local hasBoat = false
for _, s in ipairs(stepsRFK) do if s.kind == "boat" then hasBoat = true end end
check(hasBoat and #stepsRFK >= 4, "Cross-continent Stormwind -> Razorfen Kraul automatically includes Boat leg")

-- D. Cross-continent Horde Orgrimmar -> Scarlet Monastery: MUST include Undercity Zeppelin!
local cOrg, xOrg, yOrg = ns.Zones.MapToWorldStatic(1454, 52, 65)
local stepsHorde = ns.NavBridge.PlanJourney(
	{ c = cOrg, wx = xOrg, wy = yOrg, mapID = 1454, x = 52, y = 65 },
	{ mapID = 1420, x = 85.4, y = 32.0, title = "血色修道院入口" },
	{ faction = "Horde", level = 33, hearthReady = false }
)
local hasZepp = false
for _, s in ipairs(stepsHorde) do if s.kind == "zeppelin" then hasZepp = true end end
check(hasZepp and #stepsHorde == 3, "Horde Orgrimmar -> Scarlet Monastery plans 3-step Zeppelin route")

-- E. Mage Teleport: Ironforge shortcut (must NOT walk through Dun Morogh -> Wetlands cliff!)
local stepsMage = ns.NavBridge.PlanJourney(
	{ c = cSTV, wx = xSTV, wy = ySTV, mapID = 1434, x = 35, y = 11 },
	{ mapID = 1420, x = 85.4, y = 32.0, title = "血色修道院入口" },
	{ faction = "Alliance", level = 40, classFile = "MAGE", hearthReady = false, knownSpells = { [3562] = true }, hasRune = true }
)
check(stepsMage[1] and stepsMage[1].kind == "teleport" and stepsMage[2] and stepsMage[2].title:find("铁炉堡", 1, true) ~= nil,
	"Mage Teleport: Ironforge routes via Ironforge Flight Master (respects Dun Morogh mountain wall)")

-- F. Local same-zone short walk stays 1 direct road step!
local cWF, xWF, yWF = ns.Zones.MapToWorldStatic(1436, 56, 53)
local stepsLocal = ns.NavBridge.PlanJourney(
	{ c = cWF, wx = xWF, wy = yWF, mapID = 1436, x = 56, y = 53 },
	{ mapID = 1436, x = 42.6, y = 71.8, title = "死亡矿井入口" },
	{ faction = "Alliance", level = 20, hearthReady = false }
)
check(#stepsLocal == 1 and stepsLocal[1].kind == "walk", "Short same-zone walk stays 1 direct road leg")

---------------------------------------------------------------------------
section("17. Lv.60 Endgame & Forever 1.60.1 Codex Regression Suite")
---------------------------------------------------------------------------
;(function()
-- A. Forever 1.60.1 Azshara 2-step solo quest helm: 坏帽子 (260212) for BOTH Alliance & Horde Lv.60 Priests!
local badHat = ns.Items[260212]
check(badHat ~= nil and badHat.name == "坏帽子" and badHat.ilvl == 56, "260212 坏帽子 exists in Items with ilvl 56")
check(ns.QuestUpgrades[89015] ~= nil and ns.QuestUpgrades[91611] ~= nil, "Both Alliance (89015) and Horde (91611) Deadliest Catch quests exist")
check(ns.Milestones[260212] ~= nil, "260212 坏帽子 registered as a curated milestone")

local weakHead = { slotID = 1, itemID = 10025, name = "暗纹面罩", inv = 1, ilvl = 44, q = 2, cls = 4, sub = 1, s = { sp = 14, sta = 6 } }
local weakLegs = { slotID = 7, itemID = 10009, name = "暗纹短裤", inv = 7, ilvl = 45, q = 2, cls = 4, sub = 1, s = { sp = 18, int = 8 } }

-- Alliance Lv.60 Holy Priest & Shadow Priest Head candidates MUST include 260212 坏帽子 with 2-step Azshara chain!
for _, spKey in ipairs({ "holy", "shadow" }) do
	local snapA60 = ns.GearInspector.BuildSnapshot({
		classFile = "PRIEST", level = 60, faction = "Alliance", raceFile = "Human",
		specKey = spKey, money = 4178400,
		slots = { [1] = weakHead, [7] = weakLegs },
	})
	local repA60 = { snapshot = snapA60, coveredSlots = {}, enchants = { items = {} } }
	local headAll = ns.SlotCatalog.GetSlotCandidates(1, repA60, {
		sourceFilter = "quest", includeUpcoming = true, includeEndgame = true,
		isCompletedFn = function() return false end,
	})
	local foundBadHat = nil
	for _, c in ipairs(headAll.candidates) do
		if c.itemID == 260212 then foundBadHat = c; break end
	end
	check(foundBadHat ~= nil and foundBadHat.kind == "quest" and foundBadHat.questID == 89015,
		"Alliance Lv.60 Priest (" .. spKey .. ") sees 260212 坏帽子 via quest 89015")
	check(foundBadHat and foundBadHat.zoneName == "艾萨拉" and foundBadHat.nav and foundBadHat.nav.mapID == 1447 and foundBadHat.nav.npcID == 240482 and foundBadHat.nav.totalSteps == 3 and foundBadHat.nav.chain[2].questID == 89228,
		"Alliance 坏帽子 resolves full Azshara chain (89001 -> 89228 边境冬日渔讯 -> 89015 致命捕捞) at NPC 240482")
end

-- Horde Lv.60 Holy Priest Head candidates MUST also include 260212 坏帽子 via Horde mirror 91488 -> 91610 -> 91611!
local snapH60 = ns.GearInspector.BuildSnapshot({
	classFile = "PRIEST", level = 60, faction = "Horde", raceFile = "Scourge",
	specKey = "holy", money = 4178400,
	slots = { [1] = weakHead, [7] = weakLegs },
})
local repH60 = { snapshot = snapH60, coveredSlots = {}, enchants = { items = {} } }
local hordeHead = ns.SlotCatalog.GetSlotCandidates(1, repH60, {
	sourceFilter = "quest", includeUpcoming = true, includeEndgame = true,
	isCompletedFn = function() return false end,
})
local foundHordeHat = nil
for _, c in ipairs(hordeHead.candidates) do if c.itemID == 260212 then foundHordeHat = c; break end end
check(foundHordeHat ~= nil and foundHordeHat.questID == 91611 and foundHordeHat.nav and foundHordeHat.nav.npcID == 3621 and foundHordeHat.nav.chain[2].questID == 91610,
	"Horde Lv.60 Priest sees 260212 坏帽子 via Horde chain (91488 -> 91610 -> 91611) at NPC 3621")

-- B. Exact Tsinro Lv.60 Alliance Shadow Priest Legs (Slot 7) regression test:
local snapTsinro = ns.GearInspector.BuildSnapshot({
	classFile = "PRIEST", level = 60, faction = "Alliance", raceFile = "Human",
	specKey = "shadow", money = 4178400,
	slots = { [1] = weakHead, [7] = weakLegs },
})
local repTsinro = ns.UpgradeAggregator.RunAudit({
	classFile = "PRIEST", level = 60, faction = "Alliance", raceFile = "Human",
	specKey = "shadow", money = 4178400,
	slots = { [1] = weakHead, [7] = weakLegs },
	isCompletedFn = function() return false end,
})

-- B1. AH BOE filter: Bloodvine Leggings (19683) present; ZERO PvP BoP pollution (neither Horde 22882 nor Alliance 23302)!
local legsAH = ns.SlotCatalog.GetSlotCandidates(7, repTsinro, { sourceFilter = "ah", includeUpcoming = true, includeEndgame = true })
local hasBloodvine, hasHordePvPInAH, hasAlliancePvPInAH = false, false, false
for _, c in ipairs(legsAH.candidates) do
	if c.itemID == 19683 then hasBloodvine = true end
	if c.itemID == 22882 then hasHordePvPInAH = true end
	if c.itemID == 23302 then hasAlliancePvPInAH = true end
end
check(hasBloodvine, "Lv.60 Priest AH BOE legs includes 19683 血藤护腿")
check(not hasHordePvPInAH and not hasAlliancePvPInAH, "AH BOE legs strictly excludes PvP BoP rank gear (22882 & 23302)")

-- B2. Raid/Endgame filter: AQ40/BWL/MC/ZG/Naxx raid drops + own-faction PvP (23302) present; opposite-faction PvP (22882) strictly excluded!
local legsRaid = ns.SlotCatalog.GetSlotCandidates(7, repTsinro, {
	sourceFilter = "raid", includeUpcoming = true, includeEndgame = true,
	isCompletedFn = function() return false end,
})
local hasRaidDrop, hasOracleToken, hasOwnPvP, hasEnemyPvP = false, false, false, false
for _, c in ipairs(legsRaid.candidates) do
	if c.kind == "raid" then hasRaidDrop = true end
	if c.itemID == 21352 then
		hasOracleToken = true
		check(c.raid == true and c.sourceTag == "团本任务" and c.zoneName == "安其拉神殿",
			"21352 神谕者的长裤 is labeled 团本任务 · 安其拉神殿 (NEVER 单人任务 · 地图 320!)")
	end
	if c.itemID == 23302 and c.kind == "pvp" then hasOwnPvP = true end
	if c.itemID == 22882 then hasEnemyPvP = true end
end
check(hasRaidDrop, "Lv.60 Priest Raid filter surfaces Classic 20/40-man raid drops")
check(hasOracleToken, "Lv.60 Priest Raid filter includes AQ40 T2.5 token quest 21352")
check(hasOwnPvP and not hasEnemyPvP, "Alliance Lv.60 Priest sees own-faction PvP 23302 and NEVER Horde 22882")

-- B3. Horde Lv.60 Priest sees Horde PvP 22882 and NEVER Alliance 23302!
local hordeLegsRaid = ns.SlotCatalog.GetSlotCandidates(7, repH60, {
	sourceFilter = "raid", includeUpcoming = true, includeEndgame = true,
	isCompletedFn = function() return false end,
})
local hordeOwnPvP, hordeEnemyPvP = false, false
for _, c in ipairs(hordeLegsRaid.candidates) do
	if c.itemID == 22882 and c.kind == "pvp" then hordeOwnPvP = true end
	if c.itemID == 23302 then hordeEnemyPvP = true end
end
check(hordeOwnPvP and not hordeEnemyPvP, "Horde Lv.60 Priest sees Horde PvP 22882 and NEVER Alliance 23302")

-- B4. Pre-BiS toggle (includeEndgame = false) cleanly filters out raid drops, raid token quests & PvP!
local legsPreBis = ns.SlotCatalog.GetSlotCandidates(7, repTsinro, {
	sourceFilter = "all", includeUpcoming = true, includeEndgame = false,
	isCompletedFn = function() return false end,
})
local leakedEndgame = false
for _, c in ipairs(legsPreBis.candidates) do
	if c.kind == "raid" or c.kind == "pvp" or c.kind == "rep" or c.raid == true then leakedEndgame = true end
end
check(not leakedEndgame and #legsPreBis.candidates > 0, "includeEndgame=false keeps Pre-BiS cleanly free of Raid/Rep/PvP items")

-- B5. Map 320 resolves to 安其拉神殿, raid quests NEVER enter coveredSlots, and SummarizeQuests tracks raidCount separately!
check(ns.Compat.GetMapName(320) == "安其拉神殿", "MapID 320 resolves cleanly to 安其拉神殿 (never 地图 320)")
check(not (repTsinro.coveredSlots[7] and repTsinro.coveredSlots[7].questID == 8593),
	"AQ40 raid token quest 8593 NEVER blocks AH BOE legs via coveredSlots")
check(repTsinro.questRoutes and repTsinro.questRoutes.raidCount ~= nil,
	"SummarizeQuests tracks raidCount separately from soloCount and dungeonCount")
end)()

---------------------------------------------------------------------------
section("18. Global All-Item Gear Search (All 7,600+ Items Across Every Source)")
---------------------------------------------------------------------------
;(function()
local weakHead = { slotID = 1, itemID = 10025, name = "暗纹面罩", inv = 1, ilvl = 44, q = 2, cls = 4, sub = 1, s = { sp = 14, sta = 6 } }
local repPriest60 = ns.UpgradeAggregator.RunAudit({
	classFile = "PRIEST", level = 60, faction = "Alliance", raceFile = "Human",
	specKey = "holy", money = 5000000,
	slots = { [1] = weakHead },
	isCompletedFn = function() return false end,
})

-- A. Exact item name search: 坏帽子 (260212) -> #1 match with full Azshara chain & positive gain!
local rHat = ns.SlotCatalog.SearchAllItems("坏帽子", repPriest60)
check(rHat.totalMatched >= 1 and rHat.candidates[1] and rHat.candidates[1].itemID == 260212,
	"Global search '坏帽子' returns 260212 as #1 match")
check(rHat.candidates[1].kind == "quest" and rHat.candidates[1].zoneName == "艾萨拉" and rHat.candidates[1].canEquip == true and rHat.candidates[1].gainPct > 0,
	"Search result carries full quest route (艾萨拉) and live upgrade gain %")

-- B. Exact ItemID search: #19019 Thunderfury (Legendary q=5) & 14154 Truefaith Vestments (Crafted BoP)
local rTF = ns.SlotCatalog.SearchAllItems("#19019", repPriest60)
check(rTF.totalMatched >= 1 and rTF.candidates[1] and rTF.candidates[1].itemID == 19019 and rTF.candidates[1].quality == 5,
	"Global search '#19019' finds Legendary 雷霆之怒，逐风者的祝福之剑 (q=5)")

local rFaith = ns.SlotCatalog.SearchAllItems("信念外衣", repPriest60)
check(rFaith.totalMatched >= 1 and rFaith.candidates[1] and rFaith.candidates[1].itemID == 14154 and rFaith.candidates[1].kind == "craft",
	"Global search '信念外衣' finds Priest crafted BoP chest 14154 (kind=craft)")

-- C. Cross-class search (全职业 vs 仅本职业): Priest searching Plate '狮心头盔' (12640)
local rLionAll = ns.SlotCatalog.SearchAllItems("狮心头盔", repPriest60, { onlyUsable = false })
check(rLionAll.totalMatched >= 1 and rLionAll.candidates[1].itemID == 12640 and rLionAll.candidates[1].canEquip == false,
	"全职业 mode lets Priest find Plate 12640 狮心头盔 marked canEquip=false")
local rLionUsable = ns.SlotCatalog.SearchAllItems("狮心头盔", repPriest60, { onlyUsable = true })
check(rLionUsable.totalMatched == 0, "仅本职业 mode cleanly filters out Plate 12640 for Priest")

-- D. Multi-keyword AND search across zone + item name / dungeon + weapon type!
local rMulti1 = ns.SlotCatalog.SearchAllItems("艾萨拉 帽子", repPriest60)
local foundHatInMulti = false
for _, c in ipairs(rMulti1.candidates) do if c.itemID == 260212 then foundHatInMulti = true end end
check(foundHatInMulti, "Multi-keyword search '艾萨拉 帽子' finds 260212 坏帽子")

local rMulti2 = ns.SlotCatalog.SearchAllItems("安其拉 腿", repPriest60, { sourceFilter = "raid" })
check(rMulti2.totalMatched >= 1, "Multi-keyword search '安其拉 腿' with sourceFilter=raid finds AQ40 legs")

-- E. Already-equipped item & already-completed quest STILL show up cleanly in global search!
local rEq = ns.SlotCatalog.SearchAllItems("10025", repPriest60)
check(rEq.totalMatched >= 1 and rEq.candidates[1].itemID == 10025 and rEq.candidates[1].alreadyEquipped == true,
	"Currently equipped item 10025 still appears in global search with alreadyEquipped=true")

local rDoneQ = ns.SlotCatalog.SearchAllItems("坏帽子", repPriest60, {
	isCompletedFn = function(qid) return qid == 89015 end,
})
check(rDoneQ.totalMatched >= 1 and rDoneQ.candidates[1].itemID == 260212 and rDoneQ.candidates[1].completed == true,
	"Completed quest reward 260212 still appears in global search tagged completed=true")

-- F. onlyUpgrades filter strictly keeps positive upgrades
local rUpOnly = ns.SlotCatalog.SearchAllItems("头", repPriest60, { onlyUpgrades = true })
local allPos = (#rUpOnly.candidates > 0)
for _, c in ipairs(rUpOnly.candidates) do
	if not (c.canEquip and (c.isEmptySlot or (c.gainPct or 0) > 0)) then allPos = false end
end
check(allPos, "onlyUpgrades=true returns only positive equippable upgrades (" .. #rUpOnly.candidates .. " items)")
end)()

---------------------------------------------------------------------------
section("19. Simulated Classic 60 / Forever 1.60.1 Stackable Buff Bar")
---------------------------------------------------------------------------
;(function()
-- A. Lv.60 Fury Warrior: stacks Well Fed + Alcohol + Flask + Str + Agi + AP + Haste + HP + Armor + HPR + Scroll + Weapon + Camp!
local snapW60 = ns.GearInspector.BuildSnapshot({
	classFile = "WARRIOR", level = 60, faction = "Alliance", raceFile = "Human", specKey = "fury", slots = {},
})
local repW60 = ns.ConsumableAdvisor.Audit(snapW60, {
	buffs = { { name = "进食充分" }, { name = "猫鼬药剂" } },
	weaponEnch = true,
	campBuffActive = true,
	getBagCountFn = function(iid) return (iid == 21151) and 5 or 0 end,
	getPriceFn = function(iid)
		if iid == 13452 then return 45000 end -- Mongoose 4g50s
		if iid == 12460 then return 30000 end -- Juju Might 3g
		return nil
	end,
})
local loW = repW60.buffLoadout
check(loW and loW.maxCount >= 12 and loW.canDualWield == true,
	"Lv.60 Fury Warrior simulates >= 12 simultaneous stackable buff slots with dual-wield note (got " .. tostring(loW and loW.maxCount) .. ")")
check(loW.activeCount == 4,
	"Per-slot live aura detection accurately lights ONLY the 4 active slots (Well Fed + Mongoose + Weapon + Camp; got " .. tostring(loW.activeCount) .. ")")

local slotMapW = {}
for _, sl in ipairs(loW.slots) do slotMapW[sl.key] = sl end
check(slotMapW.well_fed and slotMapW.well_fed.active == true, "well_fed slot marked active")
check(slotMapW.elixir_agi and slotMapW.elixir_agi.active == true, "elixir_agi slot marked active by 猫鼬药剂")
check(slotMapW.elixir_str and slotMapW.elixir_str.active == false, "elixir_str slot stays inactive (independent from Mongoose!)")
check(slotMapW.elixir_ap and slotMapW.elixir_ap.active == false, "elixir_ap slot stays inactive (independent from Str/Agi!)")
check(slotMapW.alcohol and slotMapW.alcohol.status == "bag" and slotMapW.alcohol.bagCount == 5, "alcohol slot shows ready in bags")
check(slotMapW.camp_buff and slotMapW.camp_buff.active == true, "Forever camp_buff slot active")

-- Toggle OFF flask & elixir_ap -> SummarizeLoadout recalculates enabledCount, stats & cost immediately!
local sumAllW = ns.ConsumableAdvisor.SummarizeLoadout(loW, {})
local sumTrimW = ns.ConsumableAdvisor.SummarizeLoadout(loW, { flask = true, elixir_ap = true })
check(sumTrimW.enabledCount == sumAllW.enabledCount - 2, "Disabling 2 buff slots reduces enabledCount by 2")
check(sumTrimW.totalCost < sumAllW.totalCost, "Disabling priced elixir_ap reduces estimated total gold cost")
check((sumTrimW.totalStats.ap or 0) < (sumAllW.totalStats.ap or 0), "Disabling flask/elixir_ap reduces total simulated AP")
check(#(sumAllW.missingEntries) == loW.maxCount - 4 - 1 - 1,
	"missingEntries excludes 4 active slots, 1 in-bag alcohol slot, and 1 BoP Zanza/Blasted slot cleanly")
check(slotMapW.zanza_blasted ~= nil and slotMapW.zanza_blasted.bop == true,
	"Lv.60 Buff Bar includes independent Classic 60 Zanza/Blasted Lands BoP channel")
local scanElixIDs = ns.ConsumableAdvisor.GetScanItemIDs("elixir", { consumables = repW60 })
local scannedZanza = false
for _, iid in ipairs(scanElixIDs) do if iid == 20079 or iid == 8410 then scannedZanza = true end end
check(not scannedZanza, "BoP Zanza / Blasted Lands elixirs are NEVER wasted in AH batch scan queue")

-- B. Lv.60 Shadow Priest: stacks BOTH Arcane Elixir (elixir_sp) AND Shadow Power (elixir_school), NEVER gets Str/Armor/Heal!
local snapSP60 = ns.GearInspector.BuildSnapshot({
	classFile = "PRIEST", level = 60, faction = "Alliance", raceFile = "Human", specKey = "shadow", slots = {},
})
local loSP = ns.ConsumableAdvisor.Audit(snapSP60, { buffs = {}, weaponEnch = false, getBagCountFn = function() return 0 end, getPriceFn = function() return nil end }).buffLoadout
local spMap = {}
for _, sl in ipairs(loSP.slots) do spMap[sl.key] = sl end
check(spMap.elixir_sp ~= nil and spMap.elixir_school ~= nil and spMap.flask ~= nil,
	"Lv.60 Shadow Priest stacks Flask + Arcane Elixir + Shadow Power simultaneously")
check(spMap.elixir_str == nil and spMap.elixir_armor == nil and spMap.elixir_heal == nil,
	"Lv.60 Shadow Priest excludes irrelevant Strength, Armor, and Healing buff slots")
local sumSP = ns.ConsumableAdvisor.SummarizeLoadout(loSP, {})
check((sumSP.totalStats.sp or 0) >= 200 and (sumSP.totalStats.spShadow or 0) >= 40,
	"Lv.60 Shadow Priest full buff sum aggregates >=200 SP & >=40 Shadow Power")

-- C. Lv.60 Holy Priest: gets Healing Elixir + MP5 + Intellect + Spirit + Wisdom Flask, NEVER Arcane/Shadow!
local snapHP60 = ns.GearInspector.BuildSnapshot({
	classFile = "PRIEST", level = 60, faction = "Alliance", raceFile = "Human", specKey = "holy_priest", slots = {},
})
local loHP = ns.ConsumableAdvisor.Audit(snapHP60, { buffs = {}, weaponEnch = false, getBagCountFn = function() return 0 end, getPriceFn = function() return nil end }).buffLoadout
local hpMap = {}
for _, sl in ipairs(loHP.slots) do hpMap[sl.key] = sl end
check(hpMap.elixir_heal ~= nil and hpMap.elixir_mpr ~= nil and hpMap.elixir_int ~= nil and hpMap.elixir_spi ~= nil,
	"Lv.60 Holy Priest includes Healing, MP5, Intellect, and Spirit stackable slots")
check(hpMap.elixir_sp == nil and hpMap.elixir_school == nil and hpMap.elixir_str == nil,
	"Lv.60 Holy Priest excludes Caster Spell Power and Strength slots")

-- D. Buff-slot filtering (GetBuffSlotItems): clicking 力量 / 敏捷 / 攻强 / 食物 returns ONLY that channel sorted best-first!
local repWrapW = { consumables = repW60 }
for _, sk in ipairs({ "well_fed", "elixir_str", "elixir_agi", "elixir_ap" }) do
	local flist, smeta = ns.ConsumableAdvisor.GetBuffSlotItems(sk, repWrapW, "power")
	check(smeta ~= nil and #flist >= 2, "GetBuffSlotItems('" .. sk .. "') returns >= 2 level-appropriate items (got " .. #flist .. ")")
	local okMono, okSlot = true, true
	for i = 1, #flist do
		if flist[i].buffSlot ~= sk then okSlot = false end
		if i > 1 and (flist[i].powerScore or 0) > (flist[i - 1].powerScore or 0) then okMono = false end
	end
	check(okSlot and okMono, "GetBuffSlotItems('" .. sk .. "') strictly matches slot & sorts best-first")
end
end)()

---------------------------------------------------------------------------
section("20. Forever 1.60.1 Dual-Source 16-Slot BiS Checklists (Lv.20/30/40/50/60)")
---------------------------------------------------------------------------
;(function()
check(ns.BisTags and ns.BisTags.Meta and ns.BisTags.Meta.levels == 5 and ns.BisTags.Meta.uniqueItems >= 1500,
	"BisTags covers all 5 Forever phases (20/30/40/50/60) & >=1500 unique BiS items")

-- Every single (phase, class, spec) in Weights.Specs MUST have a populated SlotList & 100% of items MUST exist in ns.Items!
local missingSpecs = 0
local missingItems = 0
for _, lv in ipairs({ 20, 30, 40, 50, 60 }) do
	for classFile, specs in pairs(ns.Weights.Specs) do
		for _, sp in ipairs(specs) do
			local sl = ns.BisTags.GetSpecList(classFile, sp.key, lv)
			local cnt = 0
			if type(sl) == "table" then
				for _sid, sd in pairs(sl) do
					cnt = cnt + 1
					for _, pRec in ipairs(sd.p or {}) do
						if not ns.Items[pRec[1]] then missingItems = missingItems + 1 end
					end
				end
			end
			if cnt < 12 then missingSpecs = missingSpecs + 1 end
		end
	end
end
check(missingSpecs == 0, "All 5 phases x 28 specs (140 BiS checklists) have >=12 populated slots (missing=" .. missingSpecs .. ")")
check(missingItems == 0, "100% of referenced Forever BiS itemIDs exist in GearForge/Data/Items.lua (missing=" .. missingItems .. ")")

-- Lv.60 Holy Priest checklist contains Forever 1.60.1 Bad Hat #260212 (Head) & Truefaith #14154 (Chest) + tracks live equip!
local snapHP60 = ns.GearInspector.BuildSnapshot({
	classFile = "PRIEST", level = 60, faction = "Horde", raceFile = "Undead", specKey = "holy_priest",
	slots = {
		[1] = { slotID = 1, itemID = 260212, name = "坏帽子", q = 3, ilvl = 56, inv = 1, cls = 4, sub = 1, s = { int = 17, spi = 17, heal = 37 } },
	},
})
local bisHP = ns.SlotCatalog.GetBisChecklist({ snapshot = snapHP60 }, 60)
check(bisHP.level == 60 and bisHP.totalSlots >= 16, "Lv.60 Holy Priest BiS checklist renders >=16 slots")
check(bisHP.ownedCount >= 1 and bisHP.equippedCount >= 1, "Wearing #260212 Bad Hat immediately marks Head slot owned & equipped")
local hpHead, hpChest
for _, sl in ipairs(bisHP.slots) do
	if sl.slotID == 1 then hpHead = sl end
	if sl.slotID == 5 then hpChest = sl end
end
check(hpHead and hpHead.primary.itemID == 260212 and hpHead.status == "equipped" and hpHead.primary.kind == "quest",
	"Lv.60 Holy Priest Head BiS resolves #260212 坏帽子 with equipped status & quest source")
check(hpChest and hpChest.primary.itemID == 14154 and #hpChest.alts >= 1,
	"Lv.60 Holy Priest Chest BiS resolves #14154 信念外衣 with ranked alternatives")

-- Lv.40 & Lv.60 Fury Warrior checklists + gold BiS tags light up across phases!
local snapW34 = ns.GearInspector.BuildSnapshot({
	classFile = "WARRIOR", level = 34, faction = "Alliance", raceFile = "Human", specKey = "fury", slots = {},
})
local bisW40 = ns.SlotCatalog.GetBisChecklist({ snapshot = snapW34 }) -- auto PickDefaultLevel(34) -> 40!
check(bisW40.level == 40 and bisW40.totalSlots >= 15 and #bisW40.allPrimaryIDs >= 15,
	"Lv.34 Warrior defaults to Lv.40 BiS checklist with >=15 slots & full-set Try-On IDs")
local tag40 = ns.BisTags.GetTag(7719, "WARRIOR", "fury", 34)
check(tag40 ~= nil and tag40.level == 40 and tag40.label == "40级BiS",
	"BisTags.GetTag lights up [40级BiS] on #7719 狂暴者头盔 for Lv.34 Warrior")
local tag60 = ns.BisTags.GetTag(260212, "PRIEST", "holy_priest", 60)
check(tag60 ~= nil and tag60.level == 60 and tag60.label == "60级BiS",
	"BisTags.GetTag lights up [60级BiS] on #260212 坏帽子 for Lv.60 Holy Priest")
end)()

print(string.format("\n==> Unit Tests Summary: %d passed, %d failed.", passed, failed))
if failed > 0 then os.exit(1) end
