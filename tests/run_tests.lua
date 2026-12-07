#!/usr/bin/env luajit
-- GearForge Automated Unit Test Suite (LuaJIT 5.1)
-- Covers Forever 16001 quirks, 9-class scoring, 2H vs MH+OH, dual-slot & uniq guards,
-- random-suffix live stats, Whirlwind Axe prereq chain, AH 3-stage funnel + budget guard,
-- 5-man & raid drops, global search, independent 17-slot BiS outfit builder, and zero-bloat focus.

local ROOT = "/Users/tigerio/workspaces/wowaddons/GearForge/GearForge"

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

-- Load Core, Data, Engine modules
local function loadMod(rel)
	local fn = assert(loadfile(ROOT .. "/" .. rel))
	fn("GearForge", ns)
end

for _, f in ipairs({
	"Core/Init.lua", "Core/Compat.lua", "Core/Theme.lua",
	"Data/Zones.lua", "Data/Weights.lua", "Data/Items.lua", "Data/DungeonDrops.lua", "Data/BisTags.lua",
	"Data/GearSets.lua", "Data/PvpBis.lua",
	"Data/QuestUpgrades.lua", "Data/Milestones.lua", "Data/NpcCoords.lua",
	"Engine/GearInspector.lua", "Engine/StatScorer.lua", "Engine/QuestUpgradeEngine.lua",
	"Engine/PriceEngine.lua", "Engine/ShoppingList.lua", "Engine/AHUpgradeScanner.lua",
	"Engine/SlotCatalog.lua", "Engine/DungeonAdvisor.lua",
	"Engine/UpgradeAggregator.lua",
}) do
	loadMod(f)
end

ns.InitDB()

---------------------------------------------------------------------------
section("1. Forever 16001 GUID SavedVariables, Secret Values & Pure-Gear Focus")
---------------------------------------------------------------------------
check(GetRealmName() == "", "Realm name is empty on Forever 16001")
check(ns.GetCharKey() == mockState.guid, "CharDB key must use UnitGUID, not Name-Realm")
local db, charDB = ns.GetDB()
check(db ~= nil and charDB ~= nil and type(charDB.bisSelections) == "table", "Account & character SavedVariables initialized cleanly")
check(ns.Navigator == nil and ns.Arrow == nil and ns.MapOverlay == nil and ns.MinimapOverlay == nil,
	"All navigation modules (Navigator/Arrow/MapOverlay/MinimapOverlay) are fully removed")
check(ns.EnchantAdvisor == nil and ns.ConsumableAdvisor == nil and ns.CampAdvisor == nil,
	"Enchant, Consumable and Camp advisors are fully removed for pure-gear focus")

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
check(#ahTight.affordable == 0 and ahTight.overBudgetCount == #ahTight.funnel,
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
section("7. Location Coordinate Info & Zones Resolution")
---------------------------------------------------------------------------
check(ns.Zones.GetName(1436) == "西部荒野" and ns.Zones.GetName(1413) == "贫瘠之地",
	"Zones table resolves zhCN zone names cleanly for coordinate info")
check(foundWW and foundWW.location and foundWW.location.mapID > 0 and foundWW.location.x > 0,
	"Quest upgrades resolve printable NPC coordinate info without navigation")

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
	check(c.kind == "dungeon" and c.location and c.location.mapID > 0, "Dungeon drop has valid entrance location coordinates")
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
-- Trigger AUCTION_HOUSE_SHOW + ITEM_SEARCH_RESULTS_UPDATED for 3840 -> ReadyListing populated -> QuickBuyReady!
ns.DispatchEvent("AUCTION_HOUSE_SHOW")
ns.DispatchEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3840 })
local readyBOE = ns.PriceEngine.GetReadyListing(3840)
check(readyBOE ~= nil and readyBOE.auctionID == 9001 and readyBOE.buyoutAmount == 25000, "PriceEngine captures ready BOE listing for 1-click buy")
local boughtBOE = ns.PriceEngine.QuickBuyReady(3840, 1)
check(boughtBOE == true and bidsPlaced == 1, "QuickBuyReady places PlaceBid buyout for BOE item")
check(ns.ShoppingList.GetPendingCount() == 1, "Buying BOE automatically decrements pending count via AH_PURCHASE_SENT")

-- Commodity 2-step purchase with safety guard
ns.DispatchEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 11137)
local boughtComm = ns.PriceEngine.QuickBuyReady(11137, 6)
check(boughtComm == true and commStarted == 1, "QuickBuyReady starts commodity purchase for 6x Dream Dust")
ns.DispatchEvent("COMMODITY_PRICE_UPDATED", 1500, 9000)
check(commConfirmed == 1 and ns.ShoppingList.GetPendingCount() == 0, "COMMODITY_PRICE_UPDATED confirms safe purchase & marks cart complete")
local cleared = ns.ShoppingList.ClearBought()
check(cleared == 2 and #ns.ShoppingList.GetItems() == 0, "ClearBought removes completed shopping items cleanly")
ns.DispatchEvent("AUCTION_HOUSE_CLOSED")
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
check(rep33Full.bestDungeon.location and rep33Full.bestDungeon.location.mapID > 0, "Top dungeon provides valid entrance coordinates")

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
section("16. HintBanner Tab-Action Routing (Zero Navigation)")
---------------------------------------------------------------------------
check(fullRep.hintItems and #fullRep.hintItems >= 1, "UpgradeAggregator produces discreet idle hint items")
for _, hi in ipairs(fullRep.hintItems or {}) do
	check(hi.actionKind ~= "nav" and hi.navTarget == nil, "HintBanner items never invoke navigation (" .. tostring(hi.actionKind) .. ")")
end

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
check(not hasBloodvine, "Unreleased ZG Bloodvine 19683 is cleanly excluded from Pre-Raid AH BOE legs")
check(not hasHordePvPInAH and not hasAlliancePvPInAH, "AH BOE legs strictly excludes PvP BoP rank gear (22882 & 23302)")

-- B2. Raid/Endgame filter: Unreleased MC/BWL/ZG/AQ/Naxx strictly absent; own-faction PvP (23302) present; enemy PvP (22882) excluded!
local legsRaid = ns.SlotCatalog.GetSlotCandidates(7, repTsinro, {
	sourceFilter = "raid", includeUpcoming = true, includeEndgame = true,
	isCompletedFn = function() return false end,
})
local hasUnreleasedRaid, hasOwnPvP, hasEnemyPvP = false, false, false
for _, c in ipairs(legsRaid.candidates) do
	if c.itemID == 21352 or c.itemID == 23025 or c.itemID == 19140 then hasUnreleasedRaid = true end
	if c.itemID == 23302 and c.kind == "pvp" then hasOwnPvP = true end
	if c.itemID == 22882 then hasEnemyPvP = true end
end
check(not hasUnreleasedRaid, "Unreleased AQ40/NAXX/MC items NEVER appear in Lv.60 Raid filter")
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

-- B4. Pure Pre-Raid mode (includeEndgame = false) cleanly filters out P1 raid drops & raid quests while keeping Pre-Raid dungeon/quest/PvP/rep!
local legsPreBis = ns.SlotCatalog.GetSlotCandidates(7, repTsinro, {
	sourceFilter = "all", includeUpcoming = true, includeEndgame = false,
	isCompletedFn = function() return false end,
})
local leakedRaid = false
for _, c in ipairs(legsPreBis.candidates) do
	if c.kind == "raid" or c.raid == true then leakedRaid = true end
end
check(not leakedRaid and #legsPreBis.candidates > 0, "includeEndgame=false keeps Pre-Raid cleanly free of Raid drops & raid quests")

-- B5. Map 320 resolves cleanly, unreleased AQ40 quest 8593 purged, and SummarizeQuests tracks raidCount separately!
check(ns.Compat.GetMapName(320) == "安其拉神殿", "MapID 320 resolves cleanly to 安其拉神殿 (never 地图 320)")
check(ns.QuestUpgrades[8593] == nil, "Unreleased AQ40 raid token quest 8593 is purged until Classic Raid Remake")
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

-- B. Exact ItemID search: Unreleased #19019 Thunderfury excluded; 14154 Truefaith Vestments (Crafted BoP) & 17705 Thrash Blade found!
local rTF = ns.SlotCatalog.SearchAllItems("#19019", repPriest60)
check(rTF.totalMatched == 0,
	"Global search '#19019' strictly returns 0 (unreleased MC/BWL Thunderfury purged)")

local rFaith = ns.SlotCatalog.SearchAllItems("信念外衣", repPriest60)
check(rFaith.totalMatched >= 1 and rFaith.candidates[1] and rFaith.candidates[1].itemID == 14154 and rFaith.candidates[1].kind == "craft",
	"Global search '信念外衣' finds Priest crafted BoP chest 14154 (kind=craft)")

-- C. Cross-class search (全职业 vs 仅本职业): Priest searching Plate '狮心头盔' (12640)
local rLionAll = ns.SlotCatalog.SearchAllItems("狮心头盔", repPriest60, { onlyUsable = false })
check(rLionAll.totalMatched >= 1 and rLionAll.candidates[1].itemID == 12640 and rLionAll.candidates[1].canEquip == false,
	"全职业 mode lets Priest find Plate 12640 狮心头盔 marked canEquip=false")
local rLionUsable = ns.SlotCatalog.SearchAllItems("狮心头盔", repPriest60, { onlyUsable = true })
check(rLionUsable.totalMatched == 0, "仅本职业 mode cleanly filters out Plate 12640 for Priest")

-- D. Multi-keyword AND search across zone + item name & P1 Onyxia preview!
local rMulti1 = ns.SlotCatalog.SearchAllItems("艾萨拉 帽子", repPriest60)
local foundHatInMulti = false
for _, c in ipairs(rMulti1.candidates) do if c.itemID == 260212 then foundHatInMulti = true end end
check(foundHatInMulti, "Multi-keyword search '艾萨拉 帽子' finds 260212 坏帽子")

local rMulti2 = ns.SlotCatalog.SearchAllItems("纳克萨玛斯", repPriest60)
check(rMulti2.totalMatched == 0, "Global search '纳克萨玛斯' returns 0 (unreleased Naxxramas purged)")
local rOny = ns.SlotCatalog.SearchAllItems("奥妮克希亚", repPriest60, { sourceFilter = "raid" })
check(rOny.totalMatched >= 1, "Global search '奥妮克希亚' with sourceFilter=raid finds Dec 10 P1 Onyxia drops")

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
section("16. Forever 1.60.1 Independent 17-Slot BiS Builder (Lv.20/30/40/50/60)")
---------------------------------------------------------------------------
;(function()
check(ns.BisTags and ns.BisTags.Meta and ns.BisTags.Meta.levels == 5 and ns.BisTags.Meta.uniqueItems >= 1500,
	"BisTags covers all 5 Forever phases (20/30/40/50/60) & >=1500 unique BiS items")

-- Every single (phase, class, spec) in Weights.Specs MUST have a populated SlotList & 100% of items MUST exist in ns.Items!
local missingSpecs = 0
local missingItems = 0
local englishEnch = 0
for _, lv in ipairs({ 20, 30, 40, 50, 60 }) do
	for classFile, specs in pairs(ns.Weights.Specs) do
		for _, sp in ipairs(specs) do
			local sl = ns.BisTags.GetSpecList(classFile, sp.key, lv)
			local cnt = 0
			if type(sl) == "table" then
				for _sid, sd in pairs(sl) do
					cnt = cnt + 1
					if sd.e and sd.e ~= "" and sd.e:match("[A-Za-z][A-Za-z][A-Za-z]") then
						englishEnch = englishEnch + 1
					end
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
check(englishEnch == 0, "100% of BiS enchant hints are localized in zhCN (english=" .. englishEnch .. ")")

-- Lv.60 PVE BiS MUST be 100% Pure Pre-Raid (0 Raid drops, 0 Onyxia head, 0 ZG/Naxx/Zandalar enchants!)
local pve60RaidLeaks, pve60RaidEnch = 0, 0
for _cls, smap in pairs(ns.BisTags.SlotLists[60] or {}) do
	for _sk, sl in pairs(smap) do
		for _sid, sd in pairs(sl) do
			if sd.e and (sd.e:find("祖格") or sd.e:find("天灾") or sd.e:find("赞达拉")) then pve60RaidEnch = pve60RaidEnch + 1 end
			for _, pRec in ipairs(sd.p or {}) do
				local iid = pRec[1]
				if ns.RaidDrops[iid] or iid == 18403 or iid == 18404 or iid == 18406 then pve60RaidLeaks = pve60RaidLeaks + 1 end
			end
		end
	end
end
check(pve60RaidLeaks == 0, "Lv.60 PVE BiS is 100% Pure Pre-Raid (0 raid drops / Onyxia leaks, got " .. pve60RaidLeaks .. ")")
check(pve60RaidEnch == 0, "Lv.60 PVE BiS has 0 unreleased ZG/Naxx/Zandalar enchants (got " .. pve60RaidEnch .. ")")

-- Lv.60 Holy Priest checklist contains Forever 1.60.1 Bad Hat #260212 (Head) & Truefaith #14154 (Chest) + tracks live equip!
local snapHP60 = ns.GearInspector.BuildSnapshot({
	classFile = "PRIEST", level = 60, faction = "Horde", raceFile = "Undead", specKey = "holy_priest",
	slots = {
		[1] = { slotID = 1, itemID = 260212, name = "坏帽子", q = 3, ilvl = 56, inv = 1, cls = 4, sub = 1, s = { int = 17, spi = 17, heal = 37 } },
	},
})
local bisHP = ns.SlotCatalog.GetBisChecklist({ snapshot = snapHP60 }, 60)
check(bisHP.level == 60 and bisHP.totalSlots >= 16 and bisHP.slotsByID ~= nil, "Lv.60 Holy Priest BiS builder populates >=16 slots & slotsByID map")
check(bisHP.ownedCount >= 1 and bisHP.equippedCount >= 1, "Wearing #260212 Bad Hat immediately marks Head slot owned & equipped")
local hpHead = bisHP.slotsByID[1]
local hpChest = bisHP.slotsByID[5]
check(hpHead and hpHead.primary.itemID == 260212 and hpHead.status == "equipped" and hpHead.primary.kind == "quest",
	"Lv.60 Holy Priest Head BiS resolves #260212 坏帽子 with equipped status & quest source")
check(hpChest and hpChest.primary.itemID == 14154 and #hpChest.picks >= 2 and #hpChest.picks <= 4,
	"Lv.60 Holy Priest Chest BiS resolves #14154 信念外衣 with concise 2-4 ranked picks")

-- Custom alt pick selection persists in charDB.bisSelections & updates selectedPick / selectedItemIDs, Reset restores #1!
local altChestID = hpChest.picks[2].itemID
ns.SlotCatalog.SetBisSlotPick("holy_priest", 60, 5, altChestID)
local bisHPCustom = ns.SlotCatalog.GetBisChecklist({ snapshot = snapHP60 }, 60)
check(bisHPCustom.hasCustomPicks == true and bisHPCustom.slotsByID[5].selectedPick.itemID == altChestID and bisHPCustom.slotsByID[5].selectedRank == 2,
	"SetBisSlotPick persists #2 alternative into BiS builder loadout & updates selectedRank=2")
ns.SlotCatalog.ResetBisSelections("holy_priest", 60)
local bisHPReset = ns.SlotCatalog.GetBisChecklist({ snapshot = snapHP60 }, 60)
check(bisHPReset.hasCustomPicks == false and bisHPReset.slotsByID[5].selectedRank == 1,
	"ResetBisSelections cleanly restores all slots back to #1 optimal BiS")

-- Smart Ring1/Ring2 & Trinket1/Trinket2 dedup + Lv.40 & Lv.60 Fury Warrior gold BiS tags!
local snapW60 = ns.GearInspector.BuildSnapshot({
	classFile = "WARRIOR", level = 60, faction = "Alliance", raceFile = "Human", specKey = "fury", slots = {},
})
local bisW60 = ns.SlotCatalog.GetBisChecklist({ snapshot = snapW60 }, 60)
check(bisW60.slotsByID[11].selectedPick.itemID ~= bisW60.slotsByID[12].selectedPick.itemID,
	"BiS builder defaults Ring1 and Ring2 to two distinct rings")
check(bisW60.slotsByID[13].selectedPick.itemID ~= bisW60.slotsByID[14].selectedPick.itemID,
	"BiS builder defaults Trinket1 and Trinket2 to two distinct trinkets")

local snapW34 = ns.GearInspector.BuildSnapshot({
	classFile = "WARRIOR", level = 34, faction = "Alliance", raceFile = "Human", specKey = "fury", slots = {},
})
local bisW40 = ns.SlotCatalog.GetBisChecklist({ snapshot = snapW34 }) -- auto PickDefaultLevel(34) -> 40!
check(bisW40.level == 40 and bisW40.totalSlots >= 15 and #bisW40.selectedItemIDs >= 15,
	"Lv.34 Warrior defaults to Lv.40 BiS builder with >=15 slots & full-set 3D selectedItemIDs")
local tag40 = ns.BisTags.GetTag(7719, "WARRIOR", "fury", 34)
check(tag40 ~= nil and tag40.level == 40 and tag40.label == "40级BiS",
	"BisTags.GetTag lights up [40级BiS] on #7719 狂暴者头盔 for Lv.34 Warrior")
local tag60 = ns.BisTags.GetTag(260212, "PRIEST", "holy_priest", 60)
check(tag60 ~= nil and tag60.level == 60 and tag60.label == "60级BiS",
	"BisTags.GetTag lights up [60级BiS] on #260212 坏帽子 for Lv.60 Holy Priest")
end)()

---------------------------------------------------------------------------
section("19. PVE & PVP Gear Sets (Hyjal T1, Classic T0-T3, R7-R13 & Alliance Shaman / Horde Paladin)")
---------------------------------------------------------------------------
;(function()
check(ns.GearSets ~= nil and #(ns.GearSets.PveSets or {}) >= 70 and #(ns.GearSets.PvpSets or {}) >= 70,
	"GearSets loads >=70 Pre-Raid/P1 PVE sets (0 unreleased MC/BWL/AQ/Naxx) and >=70 PVP sets")
local classicRaidSets = 0
for _, st in ipairs(ns.GearSets.PveSets or {}) do
	if st.cat == "raid" then classicRaidSets = classicRaidSets + 1 end
end
check(classicRaidSets == 0, "PVE Sets strictly excludes all unreleased Classic Raid sets (MC/BWL/ZG/AQ/Naxx = " .. classicRaidSets .. ")")

-- 100% of PVE/PVP set pieces exist in Items.lua and every set has zhCN bonuses
local missingSetItems, emptyBonuses = 0, 0
for _, list in ipairs({ ns.GearSets.PveSets, ns.GearSets.PvpSets }) do
	for _, st in ipairs(list) do
		if #(st.b or {}) == 0 then emptyBonuses = emptyBonuses + 1 end
		for _, pt in ipairs(st.p or {}) do
			if not ns.Items[pt[1]] then missingSetItems = missingSetItems + 1 end
		end
	end
end
check(missingSetItems == 0, "100% of PVE & PVP set pieces exist in Items.lua (missing=" .. missingSetItems .. ")")
check(emptyBonuses == 0, "100% of PVE & PVP sets carry zhCN set bonuses (empty=" .. emptyBonuses .. ")")

-- Hyjal T1 Warrior live 2-piece activation test
local snapHyjal = ns.GearInspector.BuildSnapshot({
	classFile = "WARRIOR", level = 60, faction = "Alliance", raceFile = "Human", specKey = "arms",
	slots = {
		[1] = { slotID = 1, itemID = 280904, name = "荣耀战甲 · 头盔", q = 4, ilvl = 66, inv = 1, cls = 4, sub = 4, s = {} },
		[3] = { slotID = 3, itemID = 280903, name = "荣耀战甲 · 护肩", q = 4, ilvl = 66, inv = 3, cls = 4, sub = 4, s = {} },
	},
})
local hyjalRes = ns.SlotCatalog.GetGearSets({ snapshot = snapHyjal }, "pve", { catFilter = "hyjal", onlyMyClass = true })
check(#(hyjalRes.sets) == 2, "Warrior sees exactly 2 Hyjal T1 sets (DPS + Tank)")
local dpsSet = hyjalRes.sets[1]
check(dpsSet.id == 2102 and dpsSet.equippedCount == 2 and dpsSet.activeBonusCount == 1
	and dpsSet.bonuses[1].active == true and dpsSet.bonuses[2].active == false,
	"Wearing 2 Hyjal T1 pieces activates (2) bonus green & keeps (3) bonus locked")
check(dpsSet.piecesBySlotID[1] ~= nil and dpsSet.piecesBySlotID[3] ~= nil and dpsSet.piecesBySlotID[5] ~= nil and #dpsSet.pieceItemIDs == 6,
	"Hyjal T1 maps all 6 distinct slots for Paperdoll set mode & 3D full-set TryOn")

-- Forever-exclusive Alliance Shaman & Horde Paladin PVP sets auto-filtered by faction!
local snapAllySham = ns.GearInspector.BuildSnapshot({
	classFile = "SHAMAN", level = 60, faction = "Alliance", raceFile = "Draenei", specKey = "enh", slots = {},
})
local allyShamPvp = ns.SlotCatalog.GetGearSets({ snapshot = snapAllySham }, "pvp", { catFilter = "epic", onlyMyClass = true, onlyMyFaction = true })
check(#(allyShamPvp.sets) >= 3 and allyShamPvp.sets[1].side == 1,
	"Forever-exclusive Alliance Shaman resolves >=3 R12-R13 Alliance epic PvP sets")

local snapHordePal = ns.GearInspector.BuildSnapshot({
	classFile = "PALADIN", level = 60, faction = "Horde", raceFile = "BloodElf", specKey = "ret", slots = {},
})
local hordePalPvp = ns.SlotCatalog.GetGearSets({ snapshot = snapHordePal }, "pvp", { catFilter = "epic", onlyMyClass = true, onlyMyFaction = true })
check(#(hordePalPvp.sets) >= 2 and hordePalPvp.sets[1].side == 2,
	"Forever-exclusive Horde Paladin resolves >=2 R12-R13 Horde epic PvP sets")
end)()

---------------------------------------------------------------------------
section("20. PVP BiS Builder (Lv.19/29/39/49 Twink BG Legal + Lv.60 PVP)")
---------------------------------------------------------------------------
;(function()
check(ns.PvpBis.PickDefaultLevel(15) == 19 and ns.PvpBis.PickDefaultLevel(24) == 29
	and ns.PvpBis.PickDefaultLevel(35) == 39 and ns.PvpBis.PickDefaultLevel(45) == 49
	and ns.PvpBis.PickDefaultLevel(58) == 60,
	"PvpBis.PickDefaultLevel maps player levels accurately to 19/29/39/49/60 brackets")

-- Audit ALL 5 brackets x 28 specs: zero missing items, zero English enchants, strict Twink req <= bracket!
local pvpMissingSpecs, pvpMissingItems, pvpEnglishEnch, illegalTwink = 0, 0, 0, 0
for _, lv in ipairs({ 19, 29, 39, 49, 60 }) do
	for classFile, specs in pairs(ns.Weights.Specs) do
		for _, sp in ipairs(specs) do
			local sl = ns.PvpBis.GetSpecList(classFile, sp.key, lv)
			local cnt = 0
			if type(sl) == "table" then
				for _sid, sd in pairs(sl) do
					cnt = cnt + 1
					if sd.e and sd.e ~= "" and sd.e:match("[A-Za-z][A-Za-z][A-Za-z]") then
						pvpEnglishEnch = pvpEnglishEnch + 1
					end
					for _, pRec in ipairs(sd.p or {}) do
						local it = ns.Items[pRec[1]]
						if not it then
							pvpMissingItems = pvpMissingItems + 1
						elseif lv < 60 and (it.req or 0) > lv then
							illegalTwink = illegalTwink + 1
						end
					end
				end
			end
			if cnt < 12 then pvpMissingSpecs = pvpMissingSpecs + 1 end
		end
	end
end
check(pvpMissingSpecs == 0, "All 5 PVP BiS brackets x 28 specs (140 loadouts) have >=12 slots (missing=" .. pvpMissingSpecs .. ")")
check(pvpMissingItems == 0, "100% of PVP BiS items exist in Items.lua (missing=" .. pvpMissingItems .. ")")
check(pvpEnglishEnch == 0, "100% of PVP BiS enchants are localized in zhCN (english=" .. pvpEnglishEnch .. ")")
check(illegalTwink == 0, "100% of Lv.19/29/39/49 Twink BG BiS items strictly obey req <= bracket (illegal=" .. illegalTwink .. ")")
local pvp60RaidLeaks, pvp60RaidEnch = 0, 0
for _cls, smap in pairs(ns.PvpBis.SlotLists[60] or {}) do
	for _sk, sl in pairs(smap) do
		for _sid, sd in pairs(sl) do
			if sd.e and (sd.e:find("祖格") or sd.e:find("天灾") or sd.e:find("赞达拉")) then pvp60RaidEnch = pvp60RaidEnch + 1 end
			for _, pRec in ipairs(sd.p or {}) do
				local iid = pRec[1]
				if ns.RaidDrops[iid] or iid == 18403 or iid == 18404 or iid == 18406 then pvp60RaidLeaks = pvp60RaidLeaks + 1 end
			end
		end
	end
end
check(pvp60RaidLeaks == 0 and pvp60RaidEnch == 0,
	"Lv.60 PVP BiS has 0 unreleased raid drops & 0 ZG/Naxx enchants")

-- Lv.19 Rogue Combat Twink BG BiS checks iconic staples + independent pvpBisSelections persistence!
local snapR19 = ns.GearInspector.BuildSnapshot({
	classFile = "ROGUE", level = 19, faction = "Alliance", raceFile = "Human", specKey = "combat", slots = {},
})
local pvpR19 = ns.SlotCatalog.GetPvpBisChecklist({ snapshot = snapR19 })
check(pvpR19.mode == "pvp" and pvpR19.level == 19 and pvpR19.bracketLabel == "19级小号战场" and pvpR19.totalSlots >= 15,
	"Lv.19 Rogue defaults to 19级小号战场 PVP BiS with >=15 slots")
check(pvpR19.slotsByID[1].primary.itemID == 19972, "Lv.19 Rogue Head #1 BiS is #19972 幸运渔帽")
check(pvpR19.slotsByID[5].primary.itemID == 10399, "Lv.19 Rogue Chest #1 BiS is #10399 黑暗迪菲亚护甲")
check(pvpR19.slotsByID[13].primary.itemID == 18857 and pvpR19.slotsByID[14].primary.itemID == 273298,
	"Lv.19 Alliance Rogue Trinket1=#18857 联盟徽记 & Trinket2=#273298 卢基的望远镜 (Forever req=18 legal)")

-- Forever-exclusive Alliance Shaman uses #274445 强效联盟徽记, Horde Paladin uses #274444 强效部落徽记
local snapAS19 = ns.GearInspector.BuildSnapshot({ classFile = "SHAMAN", level = 19, faction = "Alliance", specKey = "enh", slots = {} })
local pvpAS19 = ns.SlotCatalog.GetPvpBisChecklist({ snapshot = snapAS19 }, 19)
check(pvpAS19.slotsByID[13].primary.itemID == 274445, "Alliance Shaman Twink Trinket1 uses Forever #274445 强效联盟徽记")
local snapHP19 = ns.GearInspector.BuildSnapshot({ classFile = "PALADIN", level = 19, faction = "Horde", specKey = "ret", slots = {} })
local pvpHP19 = ns.SlotCatalog.GetPvpBisChecklist({ snapshot = snapHP19 }, 19)
check(pvpHP19.slotsByID[13].primary.itemID == 274444, "Horde Paladin Twink Trinket1 uses Forever #274444 强效部落徽记")

-- Independent PVP BiS selection persistence (does not overwrite PVE bisSelections)
local altHead19 = pvpR19.slotsByID[1].picks[2] and pvpR19.slotsByID[1].picks[2].itemID
if altHead19 then
	ns.SlotCatalog.SetPvpBisSlotPick("combat", 19, 1, altHead19)
	local pvpR19Custom = ns.SlotCatalog.GetPvpBisChecklist({ snapshot = snapR19 }, 19)
	check(pvpR19Custom.hasCustomPicks == true and pvpR19Custom.slotsByID[1].selectedRank == 2,
		"SetPvpBisSlotPick persists #2 pick cleanly in charDB.pvpBisSelections")
	ns.SlotCatalog.ResetPvpBisSelections("combat", 19)
	local pvpR19Reset = ns.SlotCatalog.GetPvpBisChecklist({ snapshot = snapR19 }, 19)
	check(pvpR19Reset.hasCustomPicks == false and pvpR19Reset.slotsByID[1].selectedRank == 1,
		"ResetPvpBisSelections restores Lv.19 PVP BiS back to #1")
end
end)()

---------------------------------------------------------------------------
section("21. PVP R1-R14 Rank Roadmap & 4 Battlegrounds (Spear / AB / WSG / AV)")
---------------------------------------------------------------------------
;(function()
local snapA60 = ns.GearInspector.BuildSnapshot({ classFile = "WARRIOR", level = 60, faction = "Alliance", specKey = "arms", slots = {} })
local rbA = ns.SlotCatalog.GetPvpRankAndBG({ snapshot = snapA60 }, { onlyMyClass = true })
check(#(rbA.ranks) == 14 and rbA.ranks[14].title == "大元帅" and #(rbA.ranks[14].items) > 0,
	"Alliance R1-R14 roadmap resolves 14 ranks ending in 大元帅 with wearable R14 weapons")
check(#(rbA.battlegrounds) == 4 and rbA.bgsByKey.spear.totalItems > 0 and rbA.bgsByKey.ab.totalItems > 0
	and rbA.bgsByKey.wsg.totalItems > 0 and rbA.bgsByKey.av.totalItems > 0,
	"All 4 Battlegrounds (暗矛群岛/阿拉希/战歌/奥山) resolve non-empty Alliance Warrior rep rewards")

local snapH60 = ns.GearInspector.BuildSnapshot({ classFile = "WARRIOR", level = 60, faction = "Horde", specKey = "arms", slots = {} })
local rbH = ns.SlotCatalog.GetPvpRankAndBG({ snapshot = snapH60 }, { onlyMyClass = true })
check(rbH.ranks[14].title == "高阶督军" and rbH.bgsByKey.spear.repName == "暗矛部族" and rbH.bgsByKey.spear.totalItems > 0,
	"Horde R1-R14 & Dark Spear BG switch titles/factions cleanly to 高阶督军 & 暗矛部族")
end)()

print(string.format("\n==> Unit Tests Summary: %d passed, %d failed.", passed, failed))
if failed > 0 then os.exit(1) end
