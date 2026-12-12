-- GearForge Core/Compat.lua
-- WoW: Forever (1.60.1 / Interface 16001) safe client API wrappers.
-- Guards against combat secret values (issecretvalue), reads real item stats via C_Item.GetItemStats
-- for random-suffix green items, parses itemLink enchantID, detects buffs/weapon enchants,
-- and provides safe map/world projection helpers.

local _, ns = ...

local Compat = {}
ns.Compat = Compat

local type, tonumber, tostring, pcall, pairs, ipairs = type, tonumber, tostring, pcall, pairs, ipairs
local floor, abs, sqrt = math.floor, math.abs, math.sqrt

---------------------------------------------------------------------------
-- Secret Value & Safety Guards (Forever 16001)
---------------------------------------------------------------------------

local function isSecret(v)
	return v ~= nil and issecretvalue ~= nil and issecretvalue(v) and true or false
end
Compat.IsSecret = isSecret

local function readable(v)
	if isSecret(v) then return nil end
	return v
end
Compat.Readable = readable

local function finite(v)
	return type(v) == "number" and not isSecret(v) and v == v and v > -math.huge and v < math.huge
end
Compat.Finite = finite

function Compat.InCombat()
	if InCombatLockdown and InCombatLockdown() then return true end
	local c = readable(UnitAffectingCombat and UnitAffectingCombat("player"))
	return c and true or false
end

function Compat.Now()
	if GetServerTime then
		local ok, t = pcall(GetServerTime)
		if ok and finite(t) then return t end
	end
	if time then return time() end
	return 0
end

function Compat.GetTime()
	if GetTime then
		local ok, t = pcall(GetTime)
		if ok and finite(t) then return t end
	end
	return os.clock and os.clock() or 0
end

function Compat.PlayCue(soundKit)
	local db = ns.GetDB and ns.GetDB()
	if db and db.ui and db.ui.soundCues == false then return end
	if PlaySound then
		pcall(PlaySound, soundKit or 8959)
	end
end

---------------------------------------------------------------------------
-- Player Identity, Class, Talents & Status
---------------------------------------------------------------------------

local CLASS_ID_BY_FILE = {
	WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5,
	SHAMAN = 7, MAGE = 8, WARLOCK = 9, DRUID = 11,
}

local CLASS_ZH_BY_FILE = {
	WARRIOR = "战士", PALADIN = "圣骑士", HUNTER = "猎人", ROGUE = "盗贼", PRIEST = "牧师",
	SHAMAN = "萨满祭司", MAGE = "法师", WARLOCK = "术士", DRUID = "德鲁伊",
}

local CLASS_BIT_BY_FILE = {
	WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16,
	SHAMAN = 64, MAGE = 128, WARLOCK = 256, DRUID = 1024,
}
Compat.CLASS_BIT_BY_FILE = CLASS_BIT_BY_FILE

function Compat.GetPlayerGUID()
	if not UnitGUID then return nil end
	local ok, g = pcall(UnitGUID, "player")
	if ok and type(g) == "string" and not isSecret(g) and g ~= "" then return g end
	return nil
end

function Compat.GetPlayerName()
	if not UnitName then return "冒险者" end
	local ok, name = pcall(UnitName, "player")
	if ok and type(name) == "string" and not isSecret(name) and name ~= "" then return name end
	return "冒险者"
end

function Compat.GetPlayerClass()
	if UnitClass then
		local ok, locName, fileName, classID = pcall(UnitClass, "player")
		if ok then
			fileName = readable(fileName)
			locName = readable(locName)
			classID = readable(classID)
			if type(fileName) == "string" and CLASS_BIT_BY_FILE[fileName] then
				return fileName, CLASS_ZH_BY_FILE[fileName] or locName or fileName,
					tonumber(classID) or CLASS_ID_BY_FILE[fileName] or 1,
					CLASS_BIT_BY_FILE[fileName]
			end
		end
	end
	return "WARRIOR", "战士", 1, 1
end

function Compat.GetPlayerRace()
	if UnitRace then
		local ok, locRace, raceFile = pcall(UnitRace, "player")
		if ok then
			locRace = readable(locRace)
			raceFile = readable(raceFile)
			if type(locRace) == "string" and locRace ~= "" then
				return locRace, raceFile or ""
			end
		end
	end
	return "人类", "Human"
end

function Compat.GetPlayerFaction()
	if not UnitFactionGroup then return "Alliance" end
	local ok, fac = pcall(UnitFactionGroup, "player")
	fac = ok and readable(fac) or nil
	if fac == "Alliance" or fac == "Horde" then return fac end
	return "Alliance"
end

function Compat.GetPlayerLevel()
	if not UnitLevel then return 1 end
	local ok, lv = pcall(UnitLevel, "player")
	if ok and finite(lv) and lv >= 1 then return floor(lv) end
	return 1
end

function Compat.GetTalentPoints()
	local pts = { 0, 0, 0 }
	if type(GetTalentTabInfo) ~= "function" then return pts end
	for i = 1, 3 do
		local ok, a, b, c, d, e = pcall(GetTalentTabInfo, i)
		if ok then
			-- Classic Era returns: name, texture, pointsSpent, fileName
			-- Modern/Wrath-style clients return: id, name, desc, icon, pointsSpent
			local p = finite(c) and c or (finite(e) and e or 0)
			pts[i] = floor(p)
		end
	end
	return pts
end

function Compat.GetPlayerFacing()
	if not GetPlayerFacing then return nil end
	local ok, f = pcall(GetPlayerFacing)
	if ok and finite(f) then return f end
	return nil
end

function Compat.IsIndoors()
	if not IsIndoors then return false end
	local ok, v = pcall(IsIndoors)
	v = ok and readable(v) or false
	return v and true or false
end

function Compat.IsInInstance()
	if not IsInInstance then return false end
	local ok, inside, kind = pcall(IsInInstance)
	if ok and inside then return true, kind end
	return false
end

function Compat.IsDeadOrGhost()
	if not UnitIsDeadOrGhost then return false end
	local ok, dead = pcall(UnitIsDeadOrGhost, "player")
	dead = ok and readable(dead) or false
	return dead and true or false
end

function Compat.IsOnTaxi()
	if not UnitOnTaxi then return false end
	local ok, v = pcall(UnitOnTaxi, "player")
	v = ok and readable(v) or false
	return v and true or false
end

function Compat.GetBindLocation()
	if not GetBindLocation then return nil end
	local ok, loc = pcall(GetBindLocation)
	if ok and type(loc) == "string" and not isSecret(loc) and loc ~= "" then
		return loc
	end
	return nil
end

function Compat.GetHearthstoneStatus()
	local now = Compat.GetTime()
	-- Check Hearthstone (#6948) in bags first
	local hsCount = Compat.GetItemCounts(6948, false)
	if hsCount > 0 then
		local cdFn = (C_Item and C_Item.GetItemCooldown) or (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
		if type(cdFn) == "function" then
			local ok, start, duration, enable = pcall(cdFn, 6948)
			if ok and finite(start) and finite(duration) then
				local rem = (start > 0 and duration > 1.5) and math.max(0, (start + duration) - now) or 0
				if rem <= 5 then
					return true, 0, "炉石", 6948
				end
				return false, rem, "炉石", 6948
			end
		end
		return true, 0, "炉石", 6948
	end
	-- Shaman Astral Recall (spell 556)
	if Compat.IsSpellKnownSafe(556) then
		local cdFn = (C_Spell and C_Spell.GetSpellCooldown) or GetSpellCooldown
		if type(cdFn) == "function" then
			local ok, a, b = pcall(cdFn, 556)
			if ok then
				local start, duration
				if type(a) == "table" then start, duration = a.startTime, a.duration
				else start, duration = a, b end
				if finite(start) and finite(duration) then
					local rem = (start > 0 and duration > 1.5) and math.max(0, (start + duration) - now) or 0
					return rem <= 5, rem, "星界传送", 556
				end
			end
		end
		return true, 0, "星界传送", 556
	end
	return false, 9999, "炉石", 6948
end

function Compat.GetMoney()
	if not GetMoney then return 0, false end
	local ok, m = pcall(GetMoney)
	if ok and finite(m) and m >= 0 then return m, true end
	return 0, false
end

---------------------------------------------------------------------------
-- Equipment Inspection, EnchantID Parsing & Live Random-Suffix Stats
---------------------------------------------------------------------------

local BLIZZ_STAT_MAP = {
	ITEM_MOD_STRENGTH_SHORT                   = "str",
	ITEM_MOD_AGILITY_SHORT                    = "agi",
	ITEM_MOD_STAMINA_SHORT                    = "sta",
	ITEM_MOD_INTELLECT_SHORT                  = "int",
	ITEM_MOD_SPIRIT_SHORT                     = "spi",
	ITEM_MOD_ATTACK_POWER_SHORT               = "ap",
	ITEM_MOD_RANGED_ATTACK_POWER_SHORT        = "rap",
	ITEM_MOD_FERAL_ATTACK_POWER_SHORT         = "feralAp",
	ITEM_MOD_SPELL_POWER_SHORT                = "sp",
	ITEM_MOD_SPELL_DAMAGE_DONE_SHORT          = "sp",
	ITEM_MOD_SPELL_HEALING_DONE_SHORT         = "heal",
	ITEM_MOD_HIT_RATING_SHORT                 = "hit",
	ITEM_MOD_HIT_MELEE_RATING_SHORT           = "hit",
	ITEM_MOD_HIT_RANGED_RATING_SHORT          = "hit",
	ITEM_MOD_HIT_SPELL_RATING_SHORT           = "spellHit",
	ITEM_MOD_CRIT_RATING_SHORT                = "crit",
	ITEM_MOD_CRIT_MELEE_RATING_SHORT          = "crit",
	ITEM_MOD_CRIT_RANGED_RATING_SHORT         = "crit",
	ITEM_MOD_CRIT_SPELL_RATING_SHORT          = "spellCrit",
	ITEM_MOD_MANA_REGENERATION_SHORT          = "mpr",
	ITEM_MOD_HEALTH_REGENERATION_SHORT        = "hpr",
	ITEM_MOD_DEFENSE_SKILL_RATING_SHORT       = "defense",
	ITEM_MOD_DODGE_RATING_SHORT               = "dodge",
	ITEM_MOD_PARRY_RATING_SHORT               = "parry",
	ITEM_MOD_BLOCK_RATING_SHORT               = "block",
	ITEM_MOD_BLOCK_VALUE_SHORT                = "blockValue",
	ITEM_MOD_DAMAGE_PER_SECOND_SHORT          = "dps",
	RESISTANCE0_NAME                          = "armor",
	ITEM_MOD_EXTRA_ARMOR_SHORT                = "armor",
	ITEM_MOD_FROST_SPELL_DAMAGE_SHORT         = "spFrost",
	ITEM_MOD_FIRE_SPELL_DAMAGE_SHORT          = "spFire",
	ITEM_MOD_SHADOW_SPELL_DAMAGE_SHORT        = "spShadow",
	ITEM_MOD_NATURE_SPELL_DAMAGE_SHORT        = "spNature",
	ITEM_MOD_ARCANE_SPELL_DAMAGE_SHORT        = "spArcane",
	ITEM_MOD_HOLY_SPELL_DAMAGE_SHORT          = "spHoly",
}

local INVTYPE_TO_NUM = {
	INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_CHEST = 5,
	INVTYPE_WAIST = 6, INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9,
	INVTYPE_HAND = 10, INVTYPE_FINGER = 11, INVTYPE_TRINKET = 12,
	INVTYPE_WEAPON = 13, INVTYPE_SHIELD = 14, INVTYPE_RANGED = 15,
	INVTYPE_CLOAK = 16, INVTYPE_2HWEAPON = 17, INVTYPE_ROBE = 20,
	INVTYPE_WEAPONMAINHAND = 21, INVTYPE_WEAPONOFFHAND = 22,
	INVTYPE_HOLDABLE = 23, INVTYPE_THROWN = 25, INVTYPE_RANGEDRIGHT = 26,
	INVTYPE_RELIC = 28,
}
Compat.INVTYPE_TO_NUM = INVTYPE_TO_NUM

function Compat.ParseItemLink(itemLink)
	if type(itemLink) ~= "string" or isSecret(itemLink) then return nil, 0, 0 end
	local idS, enchS = itemLink:match("item:(%d+):(%d*)")
	local itemID = tonumber(idS)
	local enchantID = tonumber(enchS) or 0
	return itemID, enchantID
end

function Compat.ReadLiveItemStats(itemLink)
	if type(itemLink) ~= "string" or isSecret(itemLink) then return nil end
	local fn = (C_Item and C_Item.GetItemStats) or GetItemStats
	if type(fn) ~= "function" then return nil end
	local ok, raw = pcall(fn, itemLink)
	if not (ok and type(raw) == "table") then return nil end
	local out = {}
	local any = false
	for k, v in pairs(raw) do
		local mapped = BLIZZ_STAT_MAP[k]
		if mapped and finite(v) and v ~= 0 then
			out[mapped] = (out[mapped] or 0) + v
			any = true
		end
	end
	return any and out or nil
end

function Compat.GetInventoryItemLink(slotID)
	if not (GetInventoryItemLink and finite(slotID)) then return nil end
	local ok, link = pcall(GetInventoryItemLink, "player", slotID)
	link = ok and readable(link) or nil
	return (type(link) == "string" and link ~= "") and link or nil
end

function Compat.GetInventoryItemID(slotID)
	if not (GetInventoryItemID and finite(slotID)) then return nil end
	local ok, id = pcall(GetInventoryItemID, "player", slotID)
	id = ok and readable(id) or nil
	return finite(id) and id or nil
end

function Compat.GetItemInfoSafe(itemOrLink)
	if not itemOrLink or isSecret(itemOrLink) then return nil end
	local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if type(fn) ~= "function" then return nil end
	local ok, name, link, quality, ilvl, reqLv, _, _, _, equipLoc, icon, _, classID, subClassID = pcall(fn, itemOrLink)
	if not ok then return nil end
	name = readable(name)
	if type(name) ~= "string" or name == "" then return nil end
	return {
		name = name,
		link = readable(link),
		quality = finite(quality) and quality or 1,
		ilvl = finite(ilvl) and ilvl or 0,
		req = finite(reqLv) and reqLv or 0,
		inv = INVTYPE_TO_NUM[readable(equipLoc) or ""] or 0,
		icon = readable(icon),
		cls = finite(classID) and classID or 0,
		sub = finite(subClassID) and subClassID or 0,
	}
end

---------------------------------------------------------------------------
-- Quests, Auras & Temporary Weapon Enchants
---------------------------------------------------------------------------

-- Scope the cache to one synchronous report. Restore it even when a module fails.
local reads
function Compat.WithAuditReads(fn, ...)
	local previous = reads
	reads = { quests = {}, bags = {}, totals = {}, prices = {} }
	local ok, result = pcall(fn, ...)
	reads = previous
	if not ok then error(result, 0) end
	return result
end

function Compat.GetAuditPriceCache()
	return reads and reads.prices
end

local function readQuestCompleted(questID)
	if not finite(questID) or questID <= 0 then return false end
	if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
		local ok, done = pcall(C_QuestLog.IsQuestFlaggedCompleted, questID)
		if ok then return readable(done) == true end
	end
	if IsQuestFlaggedCompleted then
		local ok, done = pcall(IsQuestFlaggedCompleted, questID)
		if ok then return readable(done) == true end
	end
	return false
end

function Compat.IsQuestCompleted(questID)
	if not reads or not finite(questID) then return readQuestCompleted(questID) end
	if reads.quests[questID] == nil then reads.quests[questID] = readQuestCompleted(questID) end
	return reads.quests[questID]
end

function Compat.HasAuraBySpellID(spellID)
	if not finite(spellID) or spellID <= 0 then return false end
	if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
		local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
		if ok and readable(aura) ~= nil then return true end
	end
	if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
		for i = 1, 40 do
			local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
			if not ok or not aura or isSecret(aura) then break end
			if readable(aura.spellId) == spellID then return true end
		end
	end
	if UnitBuff then
		for i = 1, 40 do
			local ok, name, _, _, _, _, _, _, _, _, sid = pcall(UnitBuff, "player", i)
			if not ok or not readable(name) then break end
			if readable(sid) == spellID then return true end
		end
	end
	return false
end

-- Returns list of player helpful aura { name, spellId, icon, duration, expirationTime }
function Compat.GetPlayerBuffs()
	local out = {}
	if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
		for i = 1, 40 do
			local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
			if not ok or not aura or isSecret(aura) then break end
			local nm = readable(aura.name)
			local sid = readable(aura.spellId)
			if nm or sid then
				out[#out + 1] = {
					name = nm or "",
					spellId = finite(sid) and sid or 0,
					icon = readable(aura.icon),
					expirationTime = finite(aura.expirationTime) and aura.expirationTime or 0,
				}
			end
		end
		return out
	end
	if UnitBuff then
		for i = 1, 40 do
			local ok, name, icon, _, _, _, expTime, _, _, _, sid = pcall(UnitBuff, "player", i)
			if not ok or not readable(name) then break end
			out[#out + 1] = {
				name = readable(name) or "",
				spellId = finite(sid) and sid or 0,
				icon = readable(icon),
				expirationTime = finite(expTime) and expTime or 0,
			}
		end
	end
	return out
end

function Compat.HasWeaponTempEnchant()
	if type(GetWeaponEnchantInfo) ~= "function" then return false, false end
	local ok, hasMH, mhExp, _, _, hasOH, ohExp = pcall(GetWeaponEnchantInfo)
	if not ok then return false, false end
	return (readable(hasMH) == true and (finite(mhExp) and mhExp > 0 or true)),
		(readable(hasOH) == true and (finite(ohExp) and ohExp > 0 or true))
end

---------------------------------------------------------------------------
-- Professions & Items / Bags / Bank
---------------------------------------------------------------------------

local SKILL_LINE_BY_KEY = {
	alchemy = 171, blacksmithing = 164, enchanting = 333, engineering = 202,
	leatherworking = 165, tailoring = 197, mining = 186, herbalism = 182,
	skinning = 393, cooking = 185, firstaid = 129, fishing = 356,
}

local KEY_BY_SKILL_LINE = {}
for k, id in pairs(SKILL_LINE_BY_KEY) do KEY_BY_SKILL_LINE[id] = k end
Compat.SKILL_LINE_BY_KEY = SKILL_LINE_BY_KEY
Compat.KEY_BY_SKILL_LINE = KEY_BY_SKILL_LINE

function Compat.GetPlayerProfessions()
	local result = {}
	if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
		local ok, p1, p2, p3, p4, p5, p6 = pcall(GetProfessions)
		if ok then
			local slots = { p1, p2, p3, p4, p5, p6 }
			for i = 1, 6 do
				local idx = readable(slots[i])
				if finite(idx) and idx > 0 then
					local okI, name, icon, rank, maxRank, _, _, skillID, modifier = pcall(GetProfessionInfo, idx)
					skillID = okI and readable(skillID) or nil
					local key = skillID and KEY_BY_SKILL_LINE[skillID]
					if key then
						result[key] = {
							key = key, skillID = skillID,
							name = readable(name) or key,
							icon = readable(icon),
							rank = finite(rank) and rank or 0,
							maxRank = finite(maxRank) and maxRank or 75,
							modifier = finite(modifier) and modifier or 0,
						}
					end
				end
			end
		end
	end
	if C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID then
		for key, skillID in pairs(SKILL_LINE_BY_KEY) do
			if not result[key] then
				local ok, info = pcall(C_SkillInfo.GetSkillLineInfoByID, skillID)
				if ok and type(info) == "table" and not info.isHeader then
					local r = tonumber(readable(info.rank)) or 0
					local m = tonumber(readable(info.maxRank)) or 0
					if r > 0 or m > 0 then
						result[key] = {
							key = key, skillID = skillID,
							name = readable(info.name) or key,
							rank = r, maxRank = m, modifier = 0,
						}
					end
				end
			end
		end
	end
	return result
end

-- A profession rank alone cannot tell us whether a particular recipe was learned.
function Compat.IsRecipeKnown(spellID)
	if not finite(spellID) or spellID <= 0 then return nil end
	if C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
		local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, spellID)
		if ok and type(info) == "table" and not isSecret(info) then
			local learned = readable(info.learned)
			if type(learned) == "boolean" then return learned end
		end
	end
	if IsPlayerSpell then
		local ok, known = pcall(IsPlayerSpell, spellID)
		if ok and readable(known) == true then return true end
	end
	return nil
end

function Compat.IsSpellKnownSafe(spellID)
	if not finite(spellID) or spellID <= 0 then return false end
	if C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
		local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, spellID)
		if ok and type(info) == "table" and readable(info.learned) then return true end
	end
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
		if ok and readable(known) then return true end
	end
	if IsPlayerSpell then
		local ok, known = pcall(IsPlayerSpell, spellID)
		if ok and readable(known) then return true end
	end
	if IsSpellKnown then
		local ok, known = pcall(IsSpellKnown, spellID)
		if ok and readable(known) then return true end
	end
	return false
end

Compat.IsSpellKnown = Compat.IsSpellKnownSafe

function Compat.OpenProfession(profKey)
	if Compat.InCombat() then
		ns.Print("战斗中无法打开专业窗口。")
		return false
	end
	local skillID = SKILL_LINE_BY_KEY[profKey]
	if skillID and C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill then
		local ok = pcall(C_TradeSkillUI.OpenTradeSkill, skillID)
		if ok then return true end
	end
	return false
end

local consumableNameCache = nil
local function getConsumableStaticName(itemID)
	if not consumableNameCache and ns.Consumables then
		consumableNameCache = {}
		for _, fd in ipairs(ns.Consumables.Foods or {}) do
			if fd.itemID and fd.name then consumableNameCache[fd.itemID] = fd.name end
		end
		for _, cb in ipairs(ns.Consumables.Combat or {}) do
			if cb.itemID and cb.name then consumableNameCache[cb.itemID] = cb.name end
		end
	end
	if consumableNameCache and consumableNameCache[itemID] then return consumableNameCache[itemID] end
	if ns.Consumables and ns.Consumables.MatNames and ns.Consumables.MatNames[itemID] then
		return ns.Consumables.MatNames[itemID]
	end
	if ns.EnchantMatNames and ns.EnchantMatNames[itemID] then
		return ns.EnchantMatNames[itemID]
	end
	return nil
end

function Compat.GetItemName(itemID, fallback)
	if not finite(itemID) then return fallback or "?" end
	local staticName = (ns.Items and ns.Items[itemID] and ns.Items[itemID].name) or getConsumableStaticName(itemID)
	-- Return zhCN static name immediately; if static name is ASCII-only (newly added Forever item), ask live zhCN client first!
	if staticName and not staticName:match("^[%w%s%p]+$") then
		return staticName
	end
	if C_Item and C_Item.GetItemNameByID then
		local ok, name = pcall(C_Item.GetItemNameByID, itemID)
		if ok and type(name) == "string" and not isSecret(name) and name ~= "" then
			return name
		end
	end
	if GetItemInfo then
		local ok, name = pcall(GetItemInfo, itemID)
		if ok and type(name) == "string" and not isSecret(name) and name ~= "" then
			return name
		end
	end
	if C_Item and C_Item.RequestLoadItemDataByID then
		pcall(C_Item.RequestLoadItemDataByID, itemID)
	end
	return staticName or fallback or ("物品 #" .. tostring(itemID))
end

function Compat.GetItemIcon(itemID)
	if not finite(itemID) then return 134400 end
	if C_Item and C_Item.GetItemIconByID then
		local ok, icon = pcall(C_Item.GetItemIconByID, itemID)
		if ok and (finite(icon) or type(icon) == "string") then return icon end
	end
	if GetItemIcon then
		local ok, icon = pcall(GetItemIcon, itemID)
		if ok and (finite(icon) or type(icon) == "string") then return icon end
	end
	return 134400
end

function Compat.GetItemCounts(itemID, includeBank)
	if not finite(itemID) then return 0, 0 end
	local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
	if not fn then return 0, 0 end
	local bagN = reads and reads.bags[itemID]
	if bagN == nil then
		local ok, n = pcall(fn, itemID, false)
		bagN = ok and finite(n) and n or 0
		if reads then reads.bags[itemID] = bagN end
	end
	if not includeBank then return bagN, bagN end
	local total = reads and reads.totals[itemID]
	if total == nil then
		local ok, n = pcall(fn, itemID, true)
		if ok and finite(n) and n >= bagN then
			-- An empty bank is valid. Never add a stale snapshot to a live total.
			total = n
		else
			local _, charDB = ns.GetDB()
			local cached = charDB and charDB.bankCache and charDB.bankCache[itemID]
			total = bagN + (finite(cached) and cached or 0)
		end
		if reads then reads.totals[itemID] = total end
	end
	return bagN, total
end

function Compat.GetOwnedCount(itemID)
	local _, total = Compat.GetItemCounts(itemID, true)
	return total
end

function Compat.SnapshotBank()
	local C = C_Container
	if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return end
	local _, charDB = ns.GetDB()
	local cache = {}
	local bankBags = { -1, 5, 6, 7, 8, 9, 10, 11 }
	for _, bag in ipairs(bankBags) do
		local ok, slots = pcall(C.GetContainerNumSlots, bag)
		if not ok or not finite(slots) then return end
		if slots > 0 then
			for slot = 1, slots do
				local okI, info = pcall(C.GetContainerItemInfo, bag, slot)
				if not okI then return end
				if type(info) == "table" and finite(info.itemID) then
					local cnt = finite(info.stackCount) and info.stackCount or 1
					cache[info.itemID] = (cache[info.itemID] or 0) + cnt
				end
			end
		end
	end
	charDB.bankCache = cache
end

---------------------------------------------------------------------------
-- Minimap Radius, Rotation & Map/World Conversions
---------------------------------------------------------------------------

local OUTDOOR_DIAM = { [0] = 466 + 2 / 3, 400, 333 + 1 / 3, 266 + 2 / 3, 200, 133 + 1 / 3 }
local INDOOR_DIAM  = { [0] = 300, 240, 180, 120, 80, 50 }

function Compat.GetMinimapRadiusYards()
	local zoom = (Minimap and Minimap.GetZoom and Minimap:GetZoom()) or 0
	local diam = (Compat.IsIndoors() and INDOOR_DIAM or OUTDOOR_DIAM)[zoom] or OUTDOOR_DIAM[0]
	return diam * 0.5
end

function Compat.IsMinimapRotating()
	if not GetCVar or GetCVar("rotateMinimap") ~= "1" then return false end
	if C_Minimap and C_Minimap.IsRotateMinimapIgnored and C_Minimap.IsRotateMinimapIgnored() then
		return false
	end
	return true
end

local scratchVec
local function makeVec(x, y)
	if not scratchVec then
		scratchVec = (type(CreateVector2D) == "function") and CreateVector2D(0, 0) or {}
	end
	scratchVec.x = x
	scratchVec.y = y
	return scratchVec
end

local function readXY(v)
	if not v or isSecret(v) then return nil, nil end
	if type(v) ~= "table" and type(v) ~= "userdata" then return nil, nil end
	if type(v.GetXY) == "function" then
		local ok, x, y = pcall(v.GetXY, v)
		if ok then return readable(x), readable(y) end
		return nil, nil
	end
	return readable(v.x), readable(v.y)
end

function Compat.GetPlayerMapPosition()
	if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
	local okM, mapID = pcall(C_Map.GetBestMapForUnit, "player")
	mapID = okM and readable(mapID) or nil
	if not finite(mapID) then return nil end
	local okP, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
	if not okP or not pos or isSecret(pos) then return mapID, nil, nil end
	local x, y = readXY(pos)
	if not (finite(x) and finite(y)) or (x == 0 and y == 0) then
		return mapID, nil, nil
	end
	return mapID, x * 100, y * 100
end

function Compat.GetMapName(uiMapID)
	if ns.Zones and ns.Zones.GetName then
		local zh = ns.Zones.GetName(uiMapID)
		if zh then return zh end
	end
	if C_Map and C_Map.GetMapInfo and uiMapID then
		local ok, info = pcall(C_Map.GetMapInfo, uiMapID)
		if ok and info and type(info.name) == "string" and info.name ~= "" then
			return info.name
		end
	end
	return "地图 " .. tostring(uiMapID or "?")
end

function Compat.MapToWorld(uiMapID, xPct, yPct)
	if not (finite(uiMapID) and finite(xPct) and finite(yPct)) then return nil end
	if C_Map and C_Map.GetWorldPosFromMapPos then
		local ok, contID, pos = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, makeVec(xPct / 100, yPct / 100))
		if ok and contID and pos then
			local wx, wy = readXY(pos)
			if finite(contID) and finite(wx) and finite(wy) then
				return contID, wx, wy
			end
		end
	end
	if ns.Zones and ns.Zones.MapToWorldStatic then
		return ns.Zones.MapToWorldStatic(uiMapID, xPct, yPct)
	end
	return nil
end

local boundsCache = {}
local function getMapBounds(uiMapID)
	local b = boundsCache[uiMapID]
	if b ~= nil then return b or nil end
	b = false
	local c1, top, left = Compat.MapToWorld(uiMapID, 0, 0)
	local c2, bottom, right = Compat.MapToWorld(uiMapID, 100, 100)
	if c1 and c1 == c2 and top ~= bottom and left ~= right then
		b = { c = c1, top = top, bottom = bottom, left = left, right = right }
	end
	boundsCache[uiMapID] = b
	return b or nil
end

function Compat.WorldToMap(continentID, wx, wy, uiMapID)
	if not (finite(continentID) and finite(wx) and finite(wy) and finite(uiMapID)) then return nil end
	if C_Map and C_Map.GetMapPosFromWorldPos then
		local ok, map, pos = pcall(C_Map.GetMapPosFromWorldPos, continentID, makeVec(wx, wy), uiMapID)
		if ok and map == uiMapID and pos then
			local x, y = readXY(pos)
			if finite(x) and finite(y) then
				return x * 100, y * 100
			end
		end
	end
	local b = getMapBounds(uiMapID)
	if not b or b.c ~= continentID then return nil end
	return (wy - b.left) / (b.right - b.left) * 100, (wx - b.top) / (b.bottom - b.top) * 100
end

function Compat.GetPlayerWorldPosition()
	if UnitPosition then
		local ok, wx, wy, wz, inst = pcall(UnitPosition, "player")
		if ok and finite(wx) and finite(wy) and finite(inst) then
			return inst, wx, wy, finite(wz) and wz or nil
		end
	end
	local mapID, x, y = Compat.GetPlayerMapPosition()
	if mapID and x and y then
		return Compat.MapToWorld(mapID, x, y)
	end
	return nil
end

function Compat.WorldDistance(c1, wx1, wy1, c2, wx2, wy2)
	if not (c1 and c2 and c1 == c2 and finite(wx1) and finite(wy1) and finite(wx2) and finite(wy2)) then
		return nil
	end
	local dx, dy = wx2 - wx1, wy2 - wy1
	return sqrt(dx * dx + dy * dy)
end

---------------------------------------------------------------------------
-- Formatting & Merchant
---------------------------------------------------------------------------

function Compat.FormatMoney(copper)
	if not finite(copper) or copper <= 0 then return "|cff7D7066未知|r" end
	copper = floor(copper + 0.5)
	local g = floor(copper / 10000)
	local s = floor((copper % 10000) / 100)
	local c = copper % 100
	if g > 0 then
		return string.format("|cffFFD100%d金|r |cffD0D8E8%02d银|r", g, s)
	elseif s > 0 then
		return string.format("|cffD0D8E8%d银|r |cffD99660%02d铜|r", s, c)
	else
		return string.format("|cffD99660%d铜|r", c)
	end
end

function Compat.FormatMoneyPlain(copper)
	if not finite(copper) or copper <= 0 then return "未知" end
	copper = floor(copper + 0.5)
	local g = floor(copper / 10000)
	local s = floor((copper % 10000) / 100)
	local c = copper % 100
	if g > 0 then
		return string.format("%d金 %02d银", g, s)
	elseif s > 0 then
		return string.format("%d银", s)
	else
		return string.format("%d铜", c)
	end
end

function Compat.FormatYards(yards)
	if not finite(yards) then return "--" end
	if yards >= 1000 then
		return string.format("%.1f 公里", yards / 1000)
	end
	return string.format("%d 码", floor(yards + 0.5))
end

function Compat.GetMerchantItemCount()
	if GetMerchantNumItems then
		local ok, n = pcall(GetMerchantNumItems)
		return (ok and finite(n)) and n or 0
	end
	return 0
end

function Compat.GetMerchantItem(index)
	local id = GetMerchantItemID and GetMerchantItemID(index)
	if not finite(id) then return nil end
	local name, price, perStack, numAvail
	if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
		local ok, info = pcall(C_MerchantFrame.GetItemInfo, index)
		if ok and type(info) == "table" then
			name, price, perStack, numAvail = info.name, info.price, info.stackCount, info.numAvailable
		end
	elseif GetMerchantItemInfo then
		local n, _, p, s, a = GetMerchantItemInfo(index)
		name, price, perStack, numAvail = n, p, s, a
	end
	local maxStack = (GetMerchantItemMaxStack and GetMerchantItemMaxStack(index)) or 20
	return {
		index = index, itemID = id, name = name,
		price = tonumber(price) or 0,
		perStack = math.max(1, tonumber(perStack) or 1),
		numAvailable = tonumber(numAvail) or -1,
		maxStack = math.max(1, tonumber(maxStack) or 20),
	}
end
