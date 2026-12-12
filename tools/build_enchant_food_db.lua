#!/usr/bin/env luajit
-- GearForge offline data compiler #2: tools/build_enchant_food_db.lua
-- Reads strictly read-only WoW: Forever 1.60.1 local truth tables:
--   * DungeonsForeverProf/Core/Data/Data_ProfRecipes.lua (172 enchants + 124 cooking + elixirs + stones)
--   * Polestar_zhCN/Names.lua (zhCN item names)
-- CRITICAL: Excludes every entry flagged in ns.ProfEnchantNIP or ns.ProfRecipeNIP!
-- Generates:
--   * GearForge/Data/Enchants.lua
--   * GearForge/Data/Consumables.lua

local ADDONS = os.getenv("GEARFORGE_SOURCE_ADDONS") or "/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns"
local scriptDir = (arg[0] or ""):match("^(.*)/[^/]+$") or "."
local OUT_DIR = scriptDir .. "/../GearForge/Data"

local function sanitize(s)
	if type(s) ~= "string" then return "" end
	-- Zero-Tofu sanitization: strip every broken zhCN Unicode symbol
	s = s:gsub("\226\136\146", "-")   -- U+2212 minus
	s = s:gsub("\226\150\190", "v")   -- U+25BE
	s = s:gsub("\226\150\182", ">")   -- U+25B6
	s = s:gsub("\226\156\147", "OK")  -- U+2713
	s = s:gsub("\226\152\133", "*")   -- U+2605
	s = s:gsub("\194\187", ">>")      -- U+00BB
	s = s:gsub("\226\134\146", "->")  -- U+2192
	s = s:gsub("\226\128\147", "-")   -- U+2013 en-dash
	s = s:gsub("\226\151\139", "o")   -- U+25CB
	s = s:gsub("\226\151\143", "*")   -- U+25CF
	s = s:gsub("\r", ""):gsub("\n", " ")
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function unescapePct(s)
	return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function luaStr(s)
	s = sanitize(s)
	s = s:gsub("\\", "\\\\"):gsub('"', '\\"')
	return '"' .. s .. '"'
end

-- Load zhCN item names from Polestar_zhCN/Names.lua
local itemNames = {}
do
	_G.Polestar = {
		Names = {
			AddChunk = function(locale, kind, _lo, _hi, text)
				if locale ~= "zhCN" or kind ~= "item" then return end
				for line in text:gmatch("[^\r\n]+") do
					local idS, nm = line:match("^(%d+)\t(.+)$")
					if idS and nm then
						itemNames[tonumber(idS)] = sanitize(unescapePct(nm))
					end
				end
			end,
		},
	}
	dofile(ADDONS .. "/Polestar_zhCN/Names.lua")
end

-- Load DungeonsForeverProf Data_ProfRecipes.lua
_G.DF_NS = {}
dofile(ADDONS .. "/DungeonsForeverProf/Core/Data/Data_ProfRecipes.lua")
local DF = _G.DF_NS

---------------------------------------------------------------------------
-- 1. Build GearForge/Data/Enchants.lua
---------------------------------------------------------------------------

local SLOT_MAP = {
	["护腕"]     = "WRIST",
	["胸甲"]     = "CHEST",
	["披风"]     = "BACK",
	["手套"]     = "HANDS",
	["靴子"]     = "FEET",
	["武器"]     = "WEAPON",
	["双手武器"] = "TWOHAND",
	["盾牌"]     = "SHIELD",
	["项链"]     = "NECK",     -- Forever 1.60.1 exclusive
	["副手"]     = "OFFHAND",  -- Forever 1.60.1 exclusive
}

-- Known SpellID -> SpellItemEnchantment ID (used to recognize existing enchants on item links)
local KNOWN_ENCH_ID_BY_SPELL = {
	[7418]  = 15,   -- Minor Health (Bracer)
	[7420]  = 15,   -- Minor Health (Chest)
	[7426]  = 44,   -- Minor Absorption
	[7428]  = 16,   -- Minor Deflection
	[7443]  = 24,   -- Minor Mana / Int
	[7454]  = 63,   -- Minor Resistance
	[7457]  = 72,   -- Minor Stamina
	[7745]  = 241,  -- Minor Impact 2H
	[7748]  = 242,  -- Lesser Health
	[7766]  = 243,  -- Minor Spirit
	[7771]  = 246,  -- Minor Protection
	[7776]  = 247,  -- Lesser Mana
	[7779]  = 248,  -- Minor Agility
	[7782]  = 249,  -- Minor Strength
	[7786]  = 250,  -- Minor Beastslayer
	[7788]  = 254,  -- Minor Striking
	[7793]  = 255,  -- Lesser Spirit 2H
	[7857]  = 254,  -- Health
	[7859]  = 255,  -- Lesser Spirit
	[7861]  = 256,  -- Lesser Fire Resistance
	[7863]  = 247,  -- Minor Stamina Boots
	[7867]  = 247,  -- Minor Agility Boots
	[13378] = 724,  -- Minor Stamina Shield
	[13421] = 744,  -- Lesser Protection Cloak
	[13503] = 803,  -- Lesser Striking
	[13529] = 805,  -- Lesser Impact 2H
	[13536] = 823,  -- Lesser Strength Bracer
	[13538] = 843,  -- Lesser Absorption
	[13607] = 847,  -- Mana
	[13612] = 848,  -- Mining
	[13617] = 849,  -- Herbalism
	[13620] = 850,  -- Fishing
	[13622] = 851,  -- Lesser Intellect Bracer
	[13626] = 852,  -- Minor Stats Chest
	[13631] = 853,  -- Lesser Stamina Shield
	[13635] = 854,  -- Defense Cloak
	[13637] = 856,  -- Lesser Agility Boots
	[13640] = 857,  -- Greater Health Chest
	[13642] = 863,  -- Spirit Bracer
	[13644] = 865,  -- Lesser Stamina Boots
	[13646] = 866,  -- Lesser Deflection Shield
	[13648] = 884,  -- Stamina Bracer
	[13653] = 904,  -- Lesser Beastslayer
	[13655] = 905,  -- Lesser Elemental Slayer
	[13657] = 906,  -- Fire Resistance Cloak
	[13659] = 907,  -- Spirit Shield
	[13661] = 908,  -- Strength Bracer
	[13663] = 909,  -- Greater Mana Chest
	[13687] = 910,  -- Lesser Spirit Boots
	[13689] = 911,  -- Lesser Block Shield
	[13693] = 912,  -- Striking Weapon
	[13695] = 913,  -- Impact 2H
	[13698] = 923,  -- Skinning
	[13700] = 924,  -- Lesser Stats Chest
	[13746] = 925,  -- Greater Defense Cloak
	[13815] = 926,  -- Agility Gloves
	[13817] = 927,  -- Stamina Shield
	[13822] = 928,  -- Intellect Bracer
	[13836] = 929,  -- Stamina Boots
	[13841] = 930,  -- Advanced Mining
	[13846] = 931,  -- Greater Spirit Bracer
	[13858] = 943,  -- Superior Health Chest
	[13868] = 963,  -- Advanced Herbalism
	[13882] = 911,  -- Lesser Agility Cloak
	[13887] = 927,  -- Strength Gloves
	[13890] = 911,  -- Minor Speed Boots
	[13898] = 803,  -- Fiery Weapon
	[13905] = 1883, -- Greater Spirit Shield
	[13915] = 912,  -- Demonslaying
	[13917] = 1884, -- Superior Mana Chest
	[13931] = 1885, -- Deflection Bracer
	[13933] = 1886, -- Frost Resistance Shield
	[13935] = 1887, -- Agility Boots
	[13937] = 1894, -- Greater Impact 2H
	[13939] = 1885, -- Greater Strength Bracer
	[13941] = 1891, -- Stats Chest (+3)
	[13943] = 1897, -- Greater Striking
	[13945] = 1886, -- Greater Stamina Bracer
	[13947] = 930,  -- Riding Skill
	[13948] = 931,  -- Minor Haste Gloves
	[20008] = 1883, -- Greater Intellect Bracer
	[20009] = 1884, -- Superior Spirit Bracer
	[20010] = 1885, -- Superior Strength Bracer
	[20011] = 1886, -- Superior Stamina Bracer
	[20012] = 1887, -- Greater Agility Boots
	[20013] = 1888, -- Greater Stamina Boots
	[20014] = 1889, -- Greater Resistance Cloak
	[20015] = 1889, -- Superior Defense Cloak
	[20016] = 1890, -- Superior Spirit Shield
	[20017] = 1890, -- Greater Stamina Shield
	[20020] = 1887, -- Greater Stamina Boots
	[20023] = 1887, -- Greater Agility Boots
	[20024] = 1888, -- Spirit Boots
	[20025] = 1891, -- Greater Stats Chest (+4)
	[20026] = 1892, -- Major Health Chest (+100)
	[20028] = 1893, -- Major Mana Chest (+100)
	[20029] = 1894, -- Icy Chill
	[20030] = 1896, -- Superior Impact 2H (+9)
	[20031] = 1897, -- Superior Striking (+5)
	[20032] = 1898, -- Lifestealing
	[20033] = 1899, -- Unholy Weapon
	[20034] = 1900, -- Crusader
	[20035] = 1903, -- Major Spirit 2H
	[20036] = 1904, -- Major Intellect 2H
	[21931] = 2443, -- Winter's Might
	[22749] = 2504, -- Spell Power Weapon (+30)
	[22750] = 2505, -- Healing Power Weapon (+55)
	[23799] = 2563, -- Strength Weapon (+15)
	[23800] = 2564, -- Agility Weapon (+15)
	[23801] = 2565, -- Mana Regeneration Bracer
	[23802] = 2566, -- Healing Power Bracer
	[23803] = 2567, -- Mighty Spirit Weapon
	[23804] = 2568, -- Mighty Intellect Weapon
	[25072] = 2613, -- Threat Gloves
	[25073] = 2614, -- Shadow Power Gloves
	[25074] = 2615, -- Frost Power Gloves
	[25078] = 2616, -- Fire Power Gloves
	[25079] = 2617, -- Healing Power Gloves
	[25080] = 2618, -- Superior Agility Gloves (+15)
	[25081] = 2619, -- Greater Fire Resistance Cloak
	[25082] = 2620, -- Greater Nature Resistance Cloak
	[25083] = 2621, -- Stealth Cloak
	[25084] = 2622, -- Subtlety Cloak
	[25086] = 2622, -- Dodge Cloak
	[27837] = 2646, -- Agility 2H (+25)
}

local function parseEnchantStats(eff, enName, spellID)
	local s = {}
	eff = sanitize(eff or "")
	-- Normalize Chinese phrasing so Lua 5.1 byte patterns never use '?' after multi-byte UTF-8 chars!
	local norm = eff:gsub("点", ""):gsub("爆击", "暴击"):gsub("生命值", "生命"):gsub("法力值", "法力")
	enName = enName or ""

	local function numOf(p1, p2, p3, p4)
		local n = norm:match(p1)
			or (p2 and norm:match(p2))
			or (p3 and norm:match(p3))
			or (p4 and norm:match(p4))
		return n and tonumber(n) or nil
	end

	-- All stats (+3/+4 全属性 / 所有属性)
	local allS = numOf("所有属性%s*%+(%d+)", "%+(%d+)%s*所有属性", "全属性%s*%+(%d+)", "%+(%d+)%s*全属性")
	if allS then
		s.str = allS; s.agi = allS; s.sta = allS; s.int = allS; s.spi = allS
	end

	local str = numOf("力量%s*%+(%d+)", "%+(%d+)%s*力量")
	if str then s.str = (s.str or 0) + str end

	local agi = numOf("敏捷%s*%+(%d+)", "%+(%d+)%s*敏捷")
	if agi then s.agi = (s.agi or 0) + agi end

	local sta = numOf("耐力%s*%+(%d+)", "%+(%d+)%s*耐力")
	if sta then s.sta = (s.sta or 0) + sta end

	local intel = numOf("智力%s*%+(%d+)", "%+(%d+)%s*智力")
	if intel then s.int = (s.int or 0) + intel end

	local spi = numOf("精神%s*%+(%d+)", "%+(%d+)%s*精神")
	if spi then s.spi = (s.spi or 0) + spi end

	local hp = numOf("生命%s*%+(%d+)", "%+(%d+)%s*生命")
	if hp then s.hp = hp end

	local mana = numOf("法力%s*%+(%d+)", "%+(%d+)%s*法力")
	if mana then s.mana = mana end

	local armor = numOf("护甲%s*%+(%d+)", "%+(%d+)%s*护甲")
	if armor then s.armor = armor end

	local def = numOf("防御%s*%+(%d+)", "%+(%d+)%s*防御")
	if def then s.defense = def end

	local ap = numOf("攻击强度%s*%+(%d+)", "%+(%d+)%s*攻击强度", "攻强%s*%+(%d+)", "%+(%d+)%s*攻强")
	if ap then s.ap = ap end

	local sp = numOf("法术强度%s*%+(%d+)", "%+(%d+)%s*法术强度", "法术伤害%s*%+(%d+)", "%+(%d+)%s*法术伤害")
		or numOf("伤害法术%s*%+(%d+)", "%+(%d+)%s*伤害法术", "法术能量%s*%+(%d+)", "%+(%d+)%s*法术能量")
	if sp then s.sp = sp end

	local heal = numOf("治疗法术%s*%+(%d+)", "%+(%d+)%s*治疗法术", "治疗效果%s*%+(%d+)", "%+(%d+)%s*治疗效果")
		or numOf("治疗能量%s*%+(%d+)", "%+(%d+)%s*治疗能量", "%+(%d+)%s*治疗")
	if heal then s.heal = heal end

	local spFire = numOf("火焰法术.-%+(%d+)", "%+(%d+)%s*火焰法术", "火焰伤害%s*%+(%d+)")
	if spFire then s.spFire = spFire end
	local spFrost = numOf("冰霜法术.-%+(%d+)", "%+(%d+)%s*冰霜法术", "冰霜伤害%s*%+(%d+)")
	if spFrost then s.spFrost = spFrost end
	local spShadow = numOf("暗影法术.-%+(%d+)", "%+(%d+)%s*暗影法术", "暗影伤害%s*%+(%d+)")
	if spShadow then s.spShadow = spShadow end
	local spNature = numOf("自然法术.-%+(%d+)", "%+(%d+)%s*自然法术", "自然伤害%s*%+(%d+)", "%+(%d+)%s*自然伤害")
	if spNature then s.spNature = spNature end

	local mpr = numOf("每%s*5%s*秒恢复%s*(%d+)%s*法力", "%+(%d+)%s*每5秒")
	if mpr then s.mpr = mpr end

	local dmg = numOf("%+(%d+)%s*武器伤害", "武器伤害%s*%+(%d+)", "伤害%s*%+(%d+)", "%+(%d+)%s*伤害")
	local isSpellDmgText = norm:find("法术", 1, true) or norm:find("自然伤害", 1, true) or norm:find("火焰伤害", 1, true)
		or norm:find("冰霜伤害", 1, true) or norm:find("暗影伤害", 1, true) or norm:find("神圣伤害", 1, true)
		or norm:find("奥术伤害", 1, true) or norm:find("伤害吸收", 1, true)
	if dmg and not sp and not spFire and not spFrost and not spShadow and not spNature and not isSpellDmgText then
		s.dmg = dmg
	end

	local crit = numOf("暴击几率%s*%+(%d+)", "暴击.-%+(%d+)", "%+(%d+)%%%s*暴击", "%+(%d+)%s*暴击")
	if crit then s.crit = crit; s.spellCrit = crit end

	local hit = numOf("命中几率%s*%+(%d+)", "命中.-%+(%d+)", "%+(%d+)%%%s*命中", "%+(%d+)%s*命中")
	if hit then s.hit = hit end

	local dodge = numOf("闪避.-%+(%d+)", "躲闪.-%+(%d+)", "%+(%d+)%%%s*闪避", "%+(%d+)%%%s*躲闪")
	if dodge then s.dodge = dodge end

	local block = numOf("格挡.-%+(%d+)", "%+(%d+)%%%s*格挡", "%+(%d+)%s*格挡")
	if block then s.block = block end

	local res = numOf("%+(%d+)%s*全抗性", "%+(%d+)%s*抗性", "所有抗性%s*%+(%d+)")
	if res then s.allRes = res end

	-- Special high-value classic enchants (Crusader, Fiery, Minor Speed, Haste, Threat, Lifestealing)
	if enName:find("Crusader", 1, true) or norm:find("十字军", 1, true) or norm:find("力量提高100", 1, true) or norm:find("力量提高 100", 1, true) then
		s.str = (s.str or 0) + 28
		s.proc = 1
	elseif enName:find("Fiery Weapon", 1, true) or (norm:find("火焰伤害", 1, true) and norm:find("40", 1, true)) then
		s.dmg = (s.dmg or 0) + 6
		s.proc = 1
	elseif enName:find("Minor Speed", 1, true) or norm:find("移动速度", 1, true) then
		s.speed = 8
	elseif enName:find("Minor Haste", 1, true) or norm:find("攻击速度", 1, true) then
		s.haste = 1
	elseif enName:find("Lifestealing", 1, true) or norm:find("吸取", 1, true) then
		s.dmg = (s.dmg or 0) + 5
		s.proc = 1
	elseif spellID == 25084 or enName:find("Subtlety", 1, true) then
		s.threat = -2
	elseif spellID == 25072 then
		s.threat = 2
	elseif enName:find("Threat", 1, true) or norm:find("威胁", 1, true) then
		local amount = tonumber(norm:match("威胁.-(%d+)%%"))
		if amount then
			local negative = norm:find("降低", 1, true) or norm:find("减少", 1, true) or norm:find("-", 1, true)
			s.threat = negative and -amount or amount
		end
	elseif enName:find("Riding", 1, true) or norm:find("坐骑速度", 1, true) then
		s.mountSpeed = 2
	elseif enName:find("Icy Chill", 1, true) then
		s.dmg = (s.dmg or 0) + 3
		s.proc = 1
	elseif norm:find("洞悉", 1, true) and norm:find("精神提高", 1, true) then
		-- Forever 1.60.1 Weapon Enchant: Insight (+100% Spirit proc 10s)
		s.spi = (s.spi or 0) + 22
		s.mpr = (s.mpr or 0) + 6
		s.proc = 1
	elseif norm:find("恢复", 1, true) and norm:find("招架", 1, true) then
		-- Forever 1.60.1 Weapon Enchant: Recovery (5% Max HP heal on parry/dodge)
		s.sta = (s.sta or 0) + 12
		s.defense = (s.defense or 0) + 5
		s.proc = 1
	elseif norm:find("启示", 1, true) and norm:find("100%", 1, true) then
		-- Forever 1.60.1 Weapon Enchant: Epiphany (guaranteed next spell crit proc)
		s.spellCrit = (s.spellCrit or 0) + 2
		s.sp = (s.sp or 0) + 18
		s.proc = 1
	elseif norm:find("伤害吸收", 1, true) then
		-- Classic & Forever Chest Absorption proc (25% -> 50 absorb)
		local ab = tonumber(norm:match("获得%s*(%d+)%s*伤害吸收")) or 25
		s.sta = (s.sta or 0) + math.max(2, math.floor(ab / 6))
		s.armor = (s.armor or 0) + ab * 2
		s.proc = 1
	elseif norm:find("屠兽", 1, true) or norm:find("屠魔", 1, true) then
		local sl = norm:match("%+(%d+)")
		s.dmg = (s.dmg or 0) + (tonumber(sl) or 2) * 0.5
	end

	return s
end

local EXPENSIVE_MATS = {
	[12811] = true, -- Righteous Orb
	[20725] = true, -- Nexus Crystal
	[14344] = true, -- Large Brilliant Shard
	[12803] = true, -- Living Essence
	[7078]  = true, -- Essence of Fire
	[7080]  = true, -- Essence of Water
	[7082]  = true, -- Essence of Air
	[12808] = true, -- Essence of Undeath
	[7076]  = true, -- Essence of Earth
	[12361] = true, -- Blue Sapphire
	[12364] = true, -- Huge Emerald
	[12799] = true, -- Large Opal
	[12800] = true, -- Azerothian Diamond
	[11178] = true, -- Large Radiant Shard
}

local function classifyTier(reqSkill, mats, enName, slotKey)
	local hasEndgameMat = false
	for _, m in ipairs(mats or {}) do
		if EXPENSIVE_MATS[m[1]] then
			hasEndgameMat = true
			break
		end
	end
	if reqSkill >= 285 or hasEndgameMat or enName:find("Crusader", 1, true) or enName:find("Spell Power", 1, true) or enName:find("Healing Power", 1, true) then
		if slotKey == "NECK" and reqSkill <= 220 then
			return 2
		end
		return 3
	end
	if reqSkill >= 175 or enName:find("Fiery", 1, true) or slotKey == "NECK" then
		return 2
	end
	return 1
end

local function serializeStats(s)
	local keys = {}
	for k in pairs(s) do keys[#keys + 1] = k end
	table.sort(keys)
	local parts = {}
	for _, k in ipairs(keys) do
		parts[#parts + 1] = k .. "=" .. tostring(s[k])
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

local function serializeMats(mats, matNamesOut)
	local parts = {}
	for _, m in ipairs(mats or {}) do
		local iid, cnt = m[1], m[2]
		if iid and cnt then
			parts[#parts + 1] = "{" .. tostring(iid) .. "," .. tostring(cnt) .. "}"
			if not matNamesOut[iid] then
				matNamesOut[iid] = itemNames[iid] or ("材料 #" .. tostring(iid))
			end
		end
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

do
	local enchData = DF.ProfRecipes.enchanting
	local nipMap = DF.ProfEnchantNIP or {}
	local list = {}
	local bySlot = {}
	local matNames = {}
	local nipExcluded = 0

	for _, e in ipairs(enchData.enchants or {}) do
		local enName = e[1] or ""
		if e.nip or nipMap[enName] then
			nipExcluded = nipExcluded + 1
		else
			local slotZh = e[3] or ""
			local slotKey = SLOT_MAP[slotZh]
			if slotKey then
				local spellID = tonumber(e[14]) or 0
				local shortZh = sanitize(e[2] or enName)
				local fullName = "附魔" .. slotZh .. " - " .. shortZh
				local effect = sanitize(e[4] or "")
				local reqSkill = tonumber(e[5]) or 1
				local mats = e[9] or {}
				local stats = parseEnchantStats(effect, enName, spellID)
				local tier = classifyTier(reqSkill, mats, enName, slotKey)
				local enchID = KNOWN_ENCH_ID_BY_SPELL[spellID] or 0
				local rec = {
					spellID = spellID,
					enchID = enchID,
					slot = slotKey,
					slotZh = slotZh,
					name = fullName,
					shortName = shortZh,
					effect = effect,
					reqSkill = reqSkill,
					tier = tier,
					mats = mats,
					stats = stats,
					formula = tonumber(e[16]) or 0,
					forever = e[11] and true or false,
				}
				list[#list + 1] = rec
				bySlot[slotKey] = bySlot[slotKey] or {}
				bySlot[slotKey][#bySlot[slotKey] + 1] = rec
			end
		end
	end

	table.sort(list, function(a, b)
		if a.slot ~= b.slot then return a.slot < b.slot end
		if a.tier ~= b.tier then return a.tier < b.tier end
		if a.reqSkill ~= b.reqSkill then return a.reqSkill < b.reqSkill end
		return a.spellID < b.spellID
	end)

	local out = assert(io.open(OUT_DIR .. "/Enchants.lua", "w"))
	out:write("-- Auto-generated by tools/build_enchant_food_db.lua from WoW: Forever 1.60.1 Data_ProfRecipes.lua.\n")
	out:write("-- All ProfEnchantNIP (unimplemented) entries are excluded.\n\n")
	out:write("local _, ns = ...\n")
	out:write("local E = {}\n")
	out:write("ns.Enchants = E\n")
	out:write("ns.EnchantsBySlot = {}\n")
	out:write("ns.EnchantsByEnchID = {}\n\n")

	for _, rec in ipairs(list) do
		local matsStr = serializeMats(rec.mats, matNames)
		local statsStr = serializeStats(rec.stats)
		local extras = {}
		if rec.enchID > 0 then extras[#extras + 1] = "enchID=" .. rec.enchID end
		if rec.formula > 0 then extras[#extras + 1] = "formula=" .. rec.formula end
		if rec.forever then extras[#extras + 1] = "forever=true" end
		local extraS = (#extras > 0) and ("," .. table.concat(extras, ",")) or ""
		out:write(string.format(
			"E[%d]={spellID=%d,slot=%s,slotZh=%s,tier=%d,reqSkill=%d,name=%s,shortName=%s,effect=%s,stats=%s,mats=%s%s}\n",
			rec.spellID, rec.spellID, luaStr(rec.slot), luaStr(rec.slotZh),
			rec.tier, rec.reqSkill, luaStr(rec.name), luaStr(rec.shortName),
			luaStr(rec.effect), statsStr, matsStr, extraS
		))
	end

	out:write("\n")
	out:write([[
-- Index by slot as well as ID. A conflicting effect in the same slot is unverified.
for _, rec in pairs(E) do
	local bucket = ns.EnchantsBySlot[rec.slot]
	if not bucket then bucket = {}; ns.EnchantsBySlot[rec.slot] = bucket end
	bucket[#bucket + 1] = rec
	if rec.enchID and rec.enchID > 0 then
		local ids = ns.EnchantsByEnchID[rec.slot] or {}
		ns.EnchantsByEnchID[rec.slot] = ids
		local prev = ids[rec.enchID]
		if prev == nil then
			ids[rec.enchID] = rec
		elseif prev and (prev.effect ~= rec.effect or prev.tier ~= rec.tier) then
			ids[rec.enchID] = false
		end
	end
end

]])

	out:write("ns.EnchantMatNames = {\n")
	local matKeys = {}
	for k in pairs(matNames) do matKeys[#matKeys + 1] = k end
	table.sort(matKeys)
	for _, k in ipairs(matKeys) do
		out:write(string.format("\t[%d] = %s,\n", k, luaStr(matNames[k])))
	end
	out:write("}\n\n")

	local slotCounts = {}
	local slotKeys = {}
	for k in pairs(bySlot) do slotKeys[#slotKeys + 1] = k end
	table.sort(slotKeys)
	for _, k in ipairs(slotKeys) do
		slotCounts[#slotCounts + 1] = k .. "=" .. tostring(#bySlot[k])
	end
	out:write(string.format(
		"ns.EnchantsMeta = { count = %d, nipExcluded = %d, slotCount = %d, slots = {%s} }\n",
		#list, nipExcluded, #slotKeys, table.concat(slotCounts, ",")
	))
	out:close()
	print(string.format("[build_enchant_food_db] Wrote Enchants.lua: %d enchants across %d slots (excluded %d NIP)", #list, #slotKeys, nipExcluded))
end

---------------------------------------------------------------------------
-- 2. Build GearForge/Data/Consumables.lua (Cooking Food + Elixirs + Weapon Oils/Stones)
---------------------------------------------------------------------------

local function parseReqLevel(str, reqSkill)
	local lv = type(str) == "string" and tonumber(str:match("(%d+)"))
	if lv and lv > 0 then return lv end
	reqSkill = tonumber(reqSkill) or 1
	if reqSkill <= 1 then return 1 end
	if reqSkill <= 50 then return 5 end
	if reqSkill <= 100 then return 15 end
	if reqSkill <= 150 then return 25 end
	if reqSkill <= 200 then return 35 end
	if reqSkill <= 250 then return 45 end
	return 50
end

local FOOD_GROUP_ROLES = {
	Stamina         = { role = "all",     stat = "耐力/精神",     priority = 2 },
	Strength        = { role = "melee",   stat = "力量/攻强",     priority = 3 },
	Agility         = { role = "agility", stat = "敏捷/暴击",     priority = 3 },
	Caster          = { role = "caster",  stat = "智力/法伤/回蓝", priority = 3 },
	Spirit          = { role = "healer",  stat = "精神/治疗",     priority = 2 },
	["Other buffs"] = { role = "all",     stat = "综合战斗增益",  priority = 2 },
}

-- Exclude non-buff fun/toy or instant-restore items from Well Fed buff food catalog
local FOOD_SKIP_IDS = {
	[6657]   = true, -- 美味变异鱼 (transform toy)
	[251525] = true, -- 美味奇想鳍鱼 (transform toy)
	[263507] = true, -- unnamed internal test entry
	[7676]   = true, -- 蓟叶茶 (instant energy restore, not buff)
	[10841]  = true, -- 金棘茶 (instant mana restore, not buff)
}

-- Known exact stat overrides for iconic Classic & Forever foods
-- (Live tooltip scanning in-game will further refine ANY item's exact Forever 1.60.1 stats!)
local FOOD_STAT_OVERRIDES = {
	[13928]  = { role = "agility", stat = "+10 敏捷",         stats = { agi = 10 } },               -- 烤鱿鱼
	[13929]  = { role = "all",     stat = "+10 耐力",         stats = { sta = 10 } },               -- 烟熏鲈鱼
	[13931]  = { role = "caster",  stat = "+8 5回蓝",         stats = { mpr = 8 } },                -- 夜鳞鱼汤
	[18254]  = { role = "caster",  stat = "+10 智力",         stats = { int = 10 } },               -- 洛恩塔姆薯块
	[21072]  = { role = "caster",  stat = "+3 5回蓝",         stats = { mpr = 3 } },                -- 烤鼠尾鱼
	[21217]  = { role = "caster",  stat = "+6 5回蓝",         stats = { mpr = 6 } },                -- 美味鼠尾鱼
	[20452]  = { role = "melee",   stat = "+20 力量",         stats = { str = 20 } },               -- 沙漠肉丸子
	[21023]  = { role = "all",     stat = "+25 耐力",         stats = { sta = 25 } },               -- 迪尔格的超美味奇美拉肉片
	[12217]  = { role = "caster",  stat = "火焰吐息特效",     stats = { sp = 10, sta = 6 } },       -- 龙息红椒
	[267341] = { role = "all",     stat = "+12 全属性",       stats = { str = 12, agi = 12, sta = 12, int = 12, spi = 12 } }, -- 甜爪果酱
}

-- Compute monotonic Forever 1.60.1 baseline stats from cooking group, reqLv & reqSkill
-- (Overridden automatically at runtime by live C_TooltipInfo scanning when item is seen in client!)
local function estimateFoodStats(grp, reqLv, reqSkill)
	-- Scale tier smoothly by level & cooking skill so higher-bracket foods rank above low-level ones
	local tier = 2
	if reqLv >= 55 or reqSkill >= 300 then tier = 18
	elseif reqLv >= 45 or reqSkill >= 270 then tier = 15
	elseif reqLv >= 35 or reqSkill >= 210 then tier = 12
	elseif reqLv >= 25 or reqSkill >= 150 then tier = 8
	elseif reqLv >= 15 or reqSkill >= 90 then tier = 6
	elseif reqLv >= 5 or reqSkill >= 25 then tier = 4
	else tier = 2 end

	if grp == "Strength" then
		return { str = tier, sta = math.max(1, math.floor(tier * 0.5)) }, string.format("+%d 力量/%d 耐力", tier, math.max(1, math.floor(tier * 0.5)))
	elseif grp == "Agility" then
		return { agi = tier, sta = math.max(1, math.floor(tier * 0.5)) }, string.format("+%d 敏捷/%d 耐力", tier, math.max(1, math.floor(tier * 0.5)))
	elseif grp == "Caster" then
		local sp = math.floor(tier * 1.15)
		local mp = math.max(1, math.floor(tier * 0.45))
		return { sp = sp, int = math.max(1, math.floor(tier * 0.6)), mpr = mp }, string.format("+%d 法伤/+%d 智力", sp, math.max(1, math.floor(tier * 0.6)))
	elseif grp == "Spirit" then
		local hl = math.floor(tier * 1.4)
		return { spi = tier, heal = hl }, string.format("+%d 精神/+%d 治疗", tier, hl)
	elseif grp == "Stamina" then
		return { sta = tier, spi = tier }, string.format("+%d 耐力/+%d 精神", tier, tier)
	else
		local s = math.max(2, math.floor(tier * 0.75))
		return { str = s, agi = s, sta = tier, int = s, spi = s }, string.format("综合增益(Lv.%d)", reqLv)
	end
end

-- Non-cooked AH-tradable buff foods, stackable drinks & world consumables
local EXTRA_BUFF_FOODS = {
	{ itemID = 13810, reqLv = 45, group = "Strength", role = "melee",   stat = "+10 力量 (太阳果)",         stats = { str = 10 } },
	{ itemID = 13813, reqLv = 45, group = "Caster",   role = "caster",  stat = "+10 智力 (太阳果汁)",       stats = { int = 10 } },
	{ itemID = 20709, reqLv = 1,  group = "Stamina",  role = "all",     stat = "+5 耐力 (朗姆酒·可叠加)",   stats = { sta = 5 },  stack = true },
	{ itemID = 21114, reqLv = 1,  group = "Stamina",  role = "all",     stat = "+10 耐力 (朗姆酒·可叠加)",  stats = { sta = 10 }, stack = true },
	{ itemID = 21151, reqLv = 1,  group = "Stamina",  role = "all",     stat = "+15 耐力 (黑标酒·可叠加)",  stats = { sta = 15 }, stack = true },
	{ itemID = 18269, reqLv = 45, group = "Stamina",  role = "all",     stat = "+10 耐力 (戈多克绿酒·可叠)", stats = { sta = 10 }, stack = true },
	{ itemID = 18284, reqLv = 45, group = "Spirit",   role = "healer",  stat = "+25 精神 (烈酒·可叠加)",    stats = { spi = 25 }, stack = true },
	{ itemID = 12820, reqLv = 45, group = "Strength", role = "melee",   stat = "+35 攻击强度 (火酒·可叠加)", stats = { ap = 35 },  stack = true },
	{ itemID = 12451, reqLv = 55, group = "Strength", role = "melee",   stat = "+30 力量 (魂能·可叠加)",    stats = { str = 30 }, stack = true },
	{ itemID = 12460, reqLv = 55, group = "Strength", role = "melee",   stat = "+40 攻强 (魂能·可叠加)",    stats = { ap = 40 },  stack = true },
	{ itemID = 12450, reqLv = 55, group = "Strength", role = "melee",   stat = "+3% 攻速 (魂能·可叠加)",    stats = { haste = 3 }, stack = true },
}

-- Exclude non-combat utility potions from Alchemy Elixirs/Flasks
local ELIXIR_SKIP_IDS = {
	[2460]   = true, -- 语言药剂
	[5996]   = true, -- 水下呼吸饮剂
	[18294]  = true, -- 强效水下呼吸饮剂
	[3828]   = true, -- 侦测次级隐形饮剂
	[9154]   = true, -- 侦测亡灵饮剂
	[9233]   = true, -- 侦测恶魔饮剂
	[10592]  = true, -- 猫眼饮剂
	[9197]   = true, -- 梦境饮剂
	[13506]  = true, -- 石化合剂 (emergency invuln, not stat buff)
	[250326] = true, -- unnamed internal entry
	[250327] = true, -- 掠食感知药水 (tracking utility)
}

-- Exact Classic & Forever Elixir / Flask stat metadata keyed by itemID
local ELIXIR_META = {
	-- Classic Physical Elixirs
	[2454]   = { role = "melee",   desc = "+4 力量 (1小时)",          stats = { str = 4 } },
	[6662]   = { role = "melee",   desc = "+8 力量 (1小时)",          stats = { str = 8 } },
	[3391]   = { role = "melee",   desc = "+8 力量 (1小时)",          stats = { str = 8 } }, -- 食人魔力量药剂 (fixed!)
	[9206]   = { role = "melee",   desc = "+25 力量 (1小时)",         stats = { str = 25 } },
	[13453]  = { role = "melee",   desc = "+18 力量/+18 耐力 (1小时)", stats = { str = 18, sta = 18 } },
	[13452]  = { role = "melee",   desc = "+25 敏捷/+2%暴击 (1小时)", stats = { agi = 25, crit = 2 } },
	[2457]   = { role = "agility", desc = "+4 敏捷 (1小时)",          stats = { agi = 4 } },
	[3390]   = { role = "agility", desc = "+8 敏捷 (1小时)",          stats = { agi = 8 } }, -- 次级敏捷药剂 (fixed!)
	[8949]   = { role = "agility", desc = "+15 敏捷 (1小时)",         stats = { agi = 15 } },
	[9187]   = { role = "agility", desc = "+25 敏捷 (1小时)",         stats = { agi = 25 } },
	-- Classic Caster / Healer Elixirs
	[3383]   = { role = "caster",  desc = "+6 智力 (1小时)",          stats = { int = 6 } },
	[9179]   = { role = "caster",  desc = "+25 智力 (1小时)",         stats = { int = 25 } },
	[9155]   = { role = "caster",  desc = "+20 法术强度 (1小时)",     stats = { sp = 20 } },
	[13454]  = { role = "caster",  desc = "+35 法术强度 (1小时)",     stats = { sp = 35 } },
	[6373]   = { role = "caster",  desc = "+10 火焰法伤 (1小时)",     stats = { spFire = 10 } },
	[17708]  = { role = "caster",  desc = "+15 冰霜法伤 (1小时)",     stats = { spFrost = 15 } },
	[9264]   = { role = "caster",  desc = "+40 暗影法伤 (1小时)",     stats = { spShadow = 40 } },
	[21546]  = { role = "caster",  desc = "+40 火焰/神圣法伤 (1小时)", stats = { spFire = 40, spHoly = 40 } },
	[20007]  = { role = "healer",  desc = "+12 5回蓝 (1小时)",        stats = { mpr = 12 } },
	[13447]  = { role = "healer",  desc = "+18 智力/+18 精神 (1小时)", stats = { int = 18, spi = 18 } },
	-- Classic Tank / Survivability Elixirs
	[5997]   = { role = "tank",    desc = "+50 护甲 (1小时)",         stats = { armor = 50 } },
	[3389]   = { role = "tank",    desc = "+150 护甲 (1小时)",        stats = { armor = 150 } },
	[8951]   = { role = "tank",    desc = "+250 护甲 (1小时)",        stats = { armor = 250 } },
	[13445]  = { role = "tank",    desc = "+450 护甲 (1小时)",        stats = { armor = 450 } },
	[2458]   = { role = "all",     desc = "+27 生命上限 (1小时)",     stats = { hp = 27 } },
	[3825]   = { role = "all",     desc = "+120 生命上限 (1小时)",    stats = { hp = 120 } }, -- 次级坚韧药剂 (fixed!)
	[3382]   = { role = "all",     desc = "+2 5回血 (1小时)",         stats = { hpr = 2 } },
	[3388]   = { role = "all",     desc = "+6 5回血 (1小时)",         stats = { hpr = 6 } },
	[3826]   = { role = "all",     desc = "+12 5回血 (1小时)",        stats = { hpr = 12 } },
	[20004]  = { role = "all",     desc = "+20 5回血 (1小时)",        stats = { hpr = 20 } },
	[9088]   = { role = "tank",    desc = "+10 暗抗/易伤光环 (30分)", stats = { sta = 8 } },
	-- Forever 1.60.1 Custom Elixirs
	[247755] = { role = "melee",   desc = "+6 攻击强度 (1小时)",      stats = { ap = 6 } },          -- 初级威力药剂
	[247754] = { role = "caster",  desc = "+6 法术强度 (1小时)",      stats = { sp = 6 } },          -- 初级奥法药剂
	[250342] = { role = "caster",  desc = "+14 法术强度 (1小时)",     stats = { sp = 14 } },         -- 次级奥法药剂
	[250344] = { role = "healer",  desc = "+6 精神 (1小时)",          stats = { spi = 6 } },         -- 初级精神药剂
	[250345] = { role = "healer",  desc = "+12 精神 (1小时)",         stats = { spi = 12 } },        -- 次级精神药剂
	[250346] = { role = "healer",  desc = "+18 精神 (1小时)",         stats = { spi = 18 } },        -- 精神药剂
	[250347] = { role = "healer",  desc = "+25 精神 (1小时)",         stats = { spi = 25 } },        -- 强效精神药剂
	[250339] = { role = "healer",  desc = "+4 5回蓝 (1小时)",         stats = { mpr = 4 } },         -- 初级魔血药剂
	[250340] = { role = "healer",  desc = "+8 5回蓝 (1小时)",         stats = { mpr = 8 } },         -- 次级魔血药剂
	[250341] = { role = "healer",  desc = "+16 5回蓝 (1小时)",        stats = { mpr = 16 } },        -- 强效魔血药剂
	[250330] = { role = "healer",  desc = "+12 治疗效果 (1小时)",     stats = { heal = 12 } },       -- 初级牧师药剂
	[250331] = { role = "healer",  desc = "+24 治疗效果 (1小时)",     stats = { heal = 24 } },       -- 次级牧师药剂
	[250332] = { role = "healer",  desc = "+36 治疗效果 (1小时)",     stats = { heal = 36 } },       -- 牧师药剂
	[250333] = { role = "healer",  desc = "+50 治疗效果 (1小时)",     stats = { heal = 50 } },       -- 强效牧师药剂
	[250353] = { role = "caster",  desc = "+12 智力 (1小时)",         stats = { int = 12 } },        -- 次级智力药剂
	[250354] = { role = "caster",  desc = "+18 智力 (1小时)",         stats = { int = 18 } },        -- 智力药剂
	[250334] = { role = "all",     desc = "+200 生命上限 (1小时)",    stats = { hp = 200 } },        -- 坚韧药剂
	[250335] = { role = "all",     desc = "+350 生命上限 (1小时)",    stats = { hp = 350 } },        -- 强效坚韧药剂
	[250349] = { role = "melee",   desc = "+16 力量 (1小时)",         stats = { str = 16 } },        -- 力量药剂
	[250329] = { role = "tank",    desc = "+15 防御/格挡 (1小时)",    stats = { defense = 15, sta = 10 } }, -- 密集阵药剂
	[246948] = { role = "melee",   desc = "+35 攻击强度 (1小时)",     stats = { ap = 35 } },         -- 提纯火酒
	[250328] = { role = "agility", desc = "+20 敏捷/+1%命中 (1小时)", stats = { agi = 20, hit = 1 } }, -- 狡诈药剂
	[250350] = { role = "melee",   desc = "+25 力量/+1%暴击 (1小时)", stats = { str = 25, crit = 1 } }, -- 凶猛药剂
	[250338] = { role = "caster",  desc = "+20 智力/+10 5回蓝 (1小时)", stats = { int = 20, mpr = 10 } }, -- 先知药剂(Forever)
	[250348] = { role = "all",     desc = "+25 耐力/+25 精神 (1小时)", stats = { sta = 25, spi = 25 } }, -- 巨鲸药剂
	[250337] = { role = "caster",  desc = "+25 智力/+25 精神 (1小时)", stats = { int = 25, spi = 25 } }, -- 夜枭药剂
	[250343] = { role = "caster",  desc = "+40 自然法伤 (1小时)",     stats = { spNature = 40 } },   -- 自然能量药剂
	[250336] = { role = "healer",  desc = "+45 治疗/+10 5回蓝 (1小时)", stats = { heal = 45, mpr = 10 } }, -- 邪恶恢复药剂
	[250351] = { role = "melee",   desc = "+25 力量/+25 耐力 (1小时)", stats = { str = 25, sta = 25 } }, -- 灰熊药剂
	-- Classic & Forever Flasks
	[13510]  = { role = "tank",    desc = "+1200 生命上限 (2小时合剂)", stats = { hp = 1200 }, flask = true }, -- 泰坦合剂
	[13511]  = { role = "healer",  desc = "+2000 法力上限 (2小时合剂)", stats = { mana = 2000 }, flask = true }, -- 精炼智慧合剂
	[13512]  = { role = "caster",  desc = "+150 法术强度 (2小时合剂)",  stats = { sp = 150 }, flask = true }, -- 超级能量合剂
	[13513]  = { role = "tank",    desc = "+25 全抗性 (2小时合剂)",     stats = { sta = 25 }, flask = true }, -- 多重抗性合剂
	[274273] = { role = "melee",   desc = "物理命中/攻强合剂 (2小时)",  stats = { ap = 80, hit = 2 }, flask = true }, -- 自然精准合剂
	[274274] = { role = "melee",   desc = "物理暴击/攻强合剂 (2小时)",  stats = { ap = 80, crit = 2 }, flask = true }, -- 自然侵攻合剂
	[274275] = { role = "caster",  desc = "法术命中/法伤合剂 (2小时)",  stats = { sp = 85, spellHit = 2 }, flask = true }, -- 自然精确合剂
	[274276] = { role = "caster",  desc = "法术急速/法伤合剂 (2小时)",  stats = { sp = 85, spellCrit = 2 }, flask = true }, -- 自然迅捷合剂
}

-- Complete Weapon Stones/Oils + Stat Scrolls (I - IV)
local WEAPON_AND_SCROLL_CONSUMABLES = {
	-- Sharpening Stones (Melee bladed weapons)
	{ kind = "weapon", role = "melee",   itemID = 2862,  reqLv = 1,  desc = "武器伤害 +2 (30分钟)", spellID = 2660,  stats = { dmg = 2 } },
	{ kind = "weapon", role = "melee",   itemID = 2863,  reqLv = 5,  desc = "武器伤害 +3 (30分钟)", spellID = 2665,  stats = { dmg = 3 } },
	{ kind = "weapon", role = "melee",   itemID = 2871,  reqLv = 15, desc = "武器伤害 +4 (30分钟)", spellID = 2674,  stats = { dmg = 4 } },
	{ kind = "weapon", role = "melee",   itemID = 7964,  reqLv = 25, desc = "武器伤害 +6 (30分钟)", spellID = 9918,  stats = { dmg = 6 } },
	{ kind = "weapon", role = "melee",   itemID = 12404, reqLv = 35, desc = "武器伤害 +8 (30分钟)", spellID = 16641, stats = { dmg = 8 } },
	{ kind = "weapon", role = "melee",   itemID = 18262, reqLv = 50, desc = "武器暴击 +2% (30分钟)", spellID = 22757, stats = { crit = 2 } },
	-- Weightstones (Blunt weapons)
	{ kind = "weapon", role = "melee",   itemID = 3239,  reqLv = 1,  desc = "钝器伤害 +2 (30分钟)", spellID = 3115,  stats = { dmg = 2 } },
	{ kind = "weapon", role = "melee",   itemID = 3240,  reqLv = 5,  desc = "钝器伤害 +3 (30分钟)", spellID = 3116,  stats = { dmg = 3 } },
	{ kind = "weapon", role = "melee",   itemID = 3241,  reqLv = 15, desc = "钝器伤害 +4 (30分钟)", spellID = 3117,  stats = { dmg = 4 } },
	{ kind = "weapon", role = "melee",   itemID = 7965,  reqLv = 25, desc = "钝器伤害 +6 (30分钟)", spellID = 9921,  stats = { dmg = 6 } },
	{ kind = "weapon", role = "melee",   itemID = 12643, reqLv = 35, desc = "钝器伤害 +8 (30分钟)", spellID = 16640, stats = { dmg = 8 } },
	-- Wizard / Mana Oils (Caster & Healer)
	{ kind = "weapon", role = "caster",  itemID = 20744, reqLv = 5,  desc = "+8 法伤 (30分钟)",            spellID = 25124, stats = { sp = 8 } },
	{ kind = "weapon", role = "caster",  itemID = 20746, reqLv = 30, desc = "+16 法伤 (30分钟)",           spellID = 25126, stats = { sp = 16 } },
	{ kind = "weapon", role = "caster",  itemID = 20750, reqLv = 40, desc = "+24 法伤 (30分钟)",           spellID = 25128, stats = { sp = 24 } },
	{ kind = "weapon", role = "caster",  itemID = 20749, reqLv = 45, desc = "+36 法伤/+1%法爆 (30分钟)",   spellID = 25129, stats = { sp = 36, spellCrit = 1 } },
	{ kind = "weapon", role = "healer",  itemID = 20745, reqLv = 20, desc = "+4 5回蓝 (30分钟)",           spellID = 25125, stats = { mpr = 4 } },
	{ kind = "weapon", role = "healer",  itemID = 20747, reqLv = 40, desc = "+8 5回蓝 (30分钟)",           spellID = 25127, stats = { mpr = 8 } },
	{ kind = "weapon", role = "healer",  itemID = 20748, reqLv = 45, desc = "+12 5回蓝/+25治疗 (30分钟)", spellID = 25130, stats = { mpr = 12, heal = 25 } },
	-- Stat Scrolls I - IV (Stack with Well Fed food & cheap on AH!)
	{ kind = "scroll", role = "melee",   itemID = 954,   reqLv = 1,  desc = "+5 力量 (30分钟卷轴)",  stats = { str = 5 } },
	{ kind = "scroll", role = "melee",   itemID = 2289,  reqLv = 15, desc = "+9 力量 (30分钟卷轴)",  stats = { str = 9 } },
	{ kind = "scroll", role = "melee",   itemID = 4426,  reqLv = 30, desc = "+13 力量 (30分钟卷轴)", stats = { str = 13 } },
	{ kind = "scroll", role = "melee",   itemID = 10310, reqLv = 45, desc = "+17 力量 (30分钟卷轴)", stats = { str = 17 } },
	{ kind = "scroll", role = "agility", itemID = 3012,  reqLv = 1,  desc = "+5 敏捷 (30分钟卷轴)",  stats = { agi = 5 } },
	{ kind = "scroll", role = "agility", itemID = 1477,  reqLv = 15, desc = "+9 敏捷 (30分钟卷轴)",  stats = { agi = 9 } },
	{ kind = "scroll", role = "agility", itemID = 4425,  reqLv = 30, desc = "+13 敏捷 (30分钟卷轴)", stats = { agi = 13 } },
	{ kind = "scroll", role = "agility", itemID = 10309, reqLv = 45, desc = "+17 敏捷 (30分钟卷轴)", stats = { agi = 17 } },
	{ kind = "scroll", role = "all",     itemID = 1180,  reqLv = 1,  desc = "+4 耐力 (30分钟卷轴)",  stats = { sta = 4 } },
	{ kind = "scroll", role = "all",     itemID = 1711,  reqLv = 15, desc = "+8 耐力 (30分钟卷轴)",  stats = { sta = 8 } },
	{ kind = "scroll", role = "all",     itemID = 4422,  reqLv = 30, desc = "+12 耐力 (30分钟卷轴)", stats = { sta = 12 } },
	{ kind = "scroll", role = "all",     itemID = 10307, reqLv = 45, desc = "+16 耐力 (30分钟卷轴)", stats = { sta = 16 } },
	{ kind = "scroll", role = "caster",  itemID = 955,   reqLv = 1,  desc = "+4 智力 (30分钟卷轴)",  stats = { int = 4 } },
	{ kind = "scroll", role = "caster",  itemID = 2290,  reqLv = 15, desc = "+8 智力 (30分钟卷轴)",  stats = { int = 8 } },
	{ kind = "scroll", role = "caster",  itemID = 4419,  reqLv = 30, desc = "+12 智力 (30分钟卷轴)", stats = { int = 12 } },
	{ kind = "scroll", role = "caster",  itemID = 10308, reqLv = 45, desc = "+16 智力 (30分钟卷轴)", stats = { int = 16 } },
	{ kind = "scroll", role = "healer",  itemID = 1181,  reqLv = 1,  desc = "+3 精神 (30分钟卷轴)",  stats = { spi = 3 } },
	{ kind = "scroll", role = "healer",  itemID = 1712,  reqLv = 15, desc = "+7 精神 (30分钟卷轴)",  stats = { spi = 7 } },
	{ kind = "scroll", role = "healer",  itemID = 4424,  reqLv = 30, desc = "+11 精神 (30分钟卷轴)", stats = { spi = 11 } },
	{ kind = "scroll", role = "healer",  itemID = 10306, reqLv = 45, desc = "+15 精神 (30分钟卷轴)", stats = { spi = 15 } },
	{ kind = "scroll", role = "tank",    itemID = 3013,  reqLv = 1,  desc = "+60 护甲 (30分钟卷轴)",  stats = { armor = 60 } },
	{ kind = "scroll", role = "tank",    itemID = 1478,  reqLv = 15, desc = "+120 护甲 (30分钟卷轴)", stats = { armor = 120 } },
	{ kind = "scroll", role = "tank",    itemID = 4421,  reqLv = 30, desc = "+180 护甲 (30分钟卷轴)", stats = { armor = 180 } },
	{ kind = "scroll", role = "tank",    itemID = 10305, reqLv = 45, desc = "+240 护甲 (30分钟卷轴)", stats = { armor = 240 } },
	-- Classic 60 Raid-Exclusive Unique-1 BoP Elixirs (Zanza & Blasted Lands — stack independently with ALL elixirs/flasks/food!)
	{ kind = "elixir", role = "all",     itemID = 20079, reqLv = 55, desc = "+50 耐力/+50 精神 (2小时·赞扎拾绑)", stats = { sta = 50, spi = 50 }, bop = true },
	{ kind = "elixir", role = "melee",   itemID = 8410,  reqLv = 50, desc = "+25 力量 (1小时·诅咒之地拾绑)",       stats = { str = 25 },          bop = true },
	{ kind = "elixir", role = "all",     itemID = 8411,  reqLv = 50, desc = "+25 耐力 (1小时·诅咒之地拾绑)",       stats = { sta = 25 },          bop = true },
	{ kind = "elixir", role = "agility", itemID = 8412,  reqLv = 50, desc = "+25 敏捷 (1小时·诅咒之地拾绑)",       stats = { agi = 25 },          bop = true },
	{ kind = "elixir", role = "caster",  itemID = 8423,  reqLv = 50, desc = "+25 智力 (1小时·诅咒之地拾绑)",       stats = { int = 25 },          bop = true },
	{ kind = "elixir", role = "healer",  itemID = 8424,  reqLv = 50, desc = "+25 精神 (1小时·诅咒之地拾绑)",       stats = { spi = 25 },          bop = true },
}

do
	local cookData = DF.ProfRecipes.cooking
	local alchData = DF.ProfRecipes.alchemy
	local recipeNip = DF.ProfRecipeNIP or {}
	local foods = {}
	local foodSeen = {}
	local combat = {}
	local combatSeen = {}
	local matNames = {}
	local nipExcluded = 0

	-- Index blacksmithing/enchanting reagents by itemID
	local craftLookup = {}
	for _, pk in ipairs({ "alchemy", "blacksmithing", "enchanting" }) do
		local pd = DF.ProfRecipes[pk]
		for _, r in ipairs((pd and pd.rows) or {}) do
			if not r.nip and not recipeNip[r[1]] and r[2] then
				craftLookup[r[2]] = {
					prof = pk,
					spellID = r[1],
					yield = tonumber(r[3]) or 1,
					reqSkill = tonumber(r[7]) or 1,
					mats = r[12] or {},
				}
			end
		end
	end

	-- 1. All Forever 1.60.1 cooking buff foods
	for _, r in ipairs(cookData.rows or {}) do
		local spellID = tonumber(r[1]) or 0
		if r.nip or recipeNip[spellID] then
			nipExcluded = nipExcluded + 1
		else
			local grp = r[4] or ""
			local gmeta = FOOD_GROUP_ROLES[grp]
			local itemID = tonumber(r[2]) or 0
			local name = itemNames[itemID]
			if gmeta and itemID > 0 and name and not FOOD_SKIP_IDS[itemID] and not foodSeen[itemID] then
				foodSeen[itemID] = true
				local reqSkill = tonumber(r[7]) or 1
				local reqLv = parseReqLevel(r[5], reqSkill)
				local yield = math.max(1, tonumber(r[3]) or 1)
				local ov = FOOD_STAT_OVERRIDES[itemID]
				local st, stLabel = estimateFoodStats(grp, reqLv, reqSkill)
				foods[#foods + 1] = {
					spellID = spellID,
					itemID = itemID,
					name = name,
					yield = yield,
					group = grp,
					role = (ov and ov.role) or gmeta.role,
					statLabel = (ov and ov.stat) or stLabel,
					stats = (ov and ov.stats) or st,
					reqLv = reqLv,
					reqSkill = reqSkill,
					forever = r[11] and true or false,
					mats = r[12] or {},
				}
			end
		end
	end

	-- 2. Iconic non-cooked buff foods / stackable drinks / world consumables
	for _, ex in ipairs(EXTRA_BUFF_FOODS) do
		local nm = itemNames[ex.itemID]
		if nm and not foodSeen[ex.itemID] then
			foodSeen[ex.itemID] = true
			foods[#foods + 1] = {
				spellID = 0,
				itemID = ex.itemID,
				name = nm,
				yield = 1,
				group = ex.group,
				role = ex.role,
				statLabel = ex.stat,
				stats = ex.stats,
				reqLv = ex.reqLv,
				reqSkill = 0,
				stack = ex.stack and true or false,
				mats = {},
			}
		end
	end

	table.sort(foods, function(a, b)
		if a.reqLv ~= b.reqLv then return a.reqLv < b.reqLv end
		if a.reqSkill ~= b.reqSkill then return a.reqSkill < b.reqSkill end
		return a.itemID < b.itemID
	end)

	-- 3. Auto-import ALL combat Elixirs & Flasks from Forever 1.60.1 Alchemy!
	for _, r in ipairs((alchData and alchData.rows) or {}) do
		local spellID = tonumber(r[1]) or 0
		local grp = r[4] or ""
		if (grp == "Elixirs" or grp == "Flasks") then
			if r.nip or recipeNip[spellID] then
				nipExcluded = nipExcluded + 1
			else
				local itemID = tonumber(r[2]) or 0
				local nm = itemNames[itemID]
				local meta = ELIXIR_META[itemID]
				if itemID > 0 and nm and meta and not ELIXIR_SKIP_IDS[itemID] and not combatSeen[itemID] then
					combatSeen[itemID] = true
					local reqSkill = tonumber(r[7]) or 1
					local reqLv = parseReqLevel(r[5], reqSkill)
					combat[#combat + 1] = {
						kind = meta.flask and "flask" or "elixir",
						role = meta.role,
						itemID = itemID,
						spellID = spellID,
						name = nm,
						reqLv = reqLv,
						desc = meta.desc,
						stats = meta.stats,
						prof = "alchemy",
						yield = math.max(1, tonumber(r[3]) or 1),
						reqSkill = reqSkill,
						mats = r[12] or {},
						forever = r[11] and true or false,
					}
				end
			end
		end
	end

	-- 4. Weapon Stones/Oils & Stat Scrolls (I - IV)
	for _, cb in ipairs(WEAPON_AND_SCROLL_CONSUMABLES) do
		local nm = itemNames[cb.itemID]
		if nm and not combatSeen[cb.itemID] then
			combatSeen[cb.itemID] = true
			local cr = craftLookup[cb.itemID]
			combat[#combat + 1] = {
				kind = cb.kind,
				role = cb.role,
				itemID = cb.itemID,
				spellID = cb.spellID or (cr and cr.spellID) or 0,
				name = nm,
				reqLv = cb.reqLv,
				desc = cb.desc,
				stats = cb.stats,
				prof = cr and cr.prof or nil,
				yield = cr and cr.yield or 1,
				reqSkill = cr and cr.reqSkill or 0,
				mats = cr and cr.mats or {},
				bop = cb.bop and true or false,
			}
		end
	end

	table.sort(combat, function(a, b)
		if a.kind ~= b.kind then return a.kind < b.kind end
		if a.reqLv ~= b.reqLv then return a.reqLv < b.reqLv end
		return a.itemID < b.itemID
	end)

	local out = assert(io.open(OUT_DIR .. "/Consumables.lua", "w"))
	out:write("-- Auto-generated by tools/build_enchant_food_db.lua from WoW: Forever 1.60.1 Data_ProfRecipes.lua.\n")
	out:write("-- All ProfRecipeNIP (unimplemented) entries are excluded.\n\n")
	out:write("local _, ns = ...\n")
	out:write("local C = {}\n")
	out:write("ns.Consumables = C\n\n")

	out:write("C.Foods = {\n")
	for _, fd in ipairs(foods) do
		local matsStr = serializeMats(fd.mats, matNames)
		local statsStr = serializeStats(fd.stats)
		local extra = ""
		if fd.forever then extra = extra .. ",forever=true" end
		if fd.stack then extra = extra .. ",stack=true" end
		out:write(string.format(
			"\t{spellID=%d,itemID=%d,name=%s,yield=%d,group=%s,role=%s,stat=%s,stats=%s,reqLv=%d,reqSkill=%d,mats=%s%s},\n",
			fd.spellID, fd.itemID, luaStr(fd.name), fd.yield, luaStr(fd.group),
			luaStr(fd.role), luaStr(fd.statLabel), statsStr, fd.reqLv, fd.reqSkill, matsStr, extra
		))
	end
	out:write("}\n\n")

	out:write("C.Combat = {\n")
	for _, cb in ipairs(combat) do
		local statsStr = serializeStats(cb.stats)
		local craftPart = ""
		if cb.prof then
			local mStr = serializeMats(cb.mats, matNames)
			craftPart = string.format(",prof=%s,yield=%d,reqSkill=%d,mats=%s",
				luaStr(cb.prof), cb.yield, cb.reqSkill, mStr)
		end
		local fev = (cb.forever and ",forever=true" or "") .. (cb.bop and ",bop=true" or "")
		out:write(string.format(
			"\t{kind=%s,role=%s,itemID=%d,spellID=%d,name=%s,reqLv=%d,desc=%s,stats=%s%s%s},\n",
			luaStr(cb.kind), luaStr(cb.role), cb.itemID, cb.spellID,
			luaStr(cb.name), cb.reqLv, luaStr(cb.desc), statsStr, craftPart, fev
		))
	end
	out:write("}\n\n")

	out:write("C.MatNames = {\n")
	local matKeys = {}
	for k in pairs(matNames) do matKeys[#matKeys + 1] = k end
	table.sort(matKeys)
	for _, k in ipairs(matKeys) do
		out:write(string.format("\t[%d] = %s,\n", k, luaStr(matNames[k])))
	end
	out:write("}\n\n")

	out:write(string.format(
		"C.Meta = { foods = %d, combat = %d, nipExcluded = %d }\n",
		#foods, #combat, nipExcluded
	))
	out:close()
	print(string.format("[build_enchant_food_db] Wrote Consumables.lua: %d foods, %d combat supplies (excluded %d NIP)",
		#foods, #combat, nipExcluded))
end
