-- GearForge Data/Weights.lua
-- Complete 9-class x 24-spec stat scoring weights, armor level guards (<40 vs >=40),
-- weapon proficiencies, and role tags for WoW: Forever (1.60.1).

local _, ns = ...

local Weights = {}
ns.Weights = Weights

-- Armor subclass IDs: 0=Misc(Ring/Neck/Trinket/Cloak/OH), 1=Cloth, 2=Leather, 3=Mail, 4=Plate, 6=Shield
-- Weapon subclass IDs: 0=1HAxe, 1=2HAxe, 2=Bow, 3=Gun, 4=1HMace, 5=2HMace, 6=Polearm,
--                      7=1HSword, 8=2HSword, 10=Staff, 13=Fist, 15=Dagger, 16=Thrown, 18=Crossbow, 19=Wand

Weights.ClassProficiency = {
	WARRIOR = {
		armorLow = 3, armorHigh = 4, canShield = true, dualWieldLv = 20,
		weapons = { [0]=true, [1]=true, [2]=true, [3]=true, [4]=true, [5]=true, [6]=true, [7]=true, [8]=true, [10]=true, [13]=true, [15]=true, [16]=true, [18]=true },
	},
	PALADIN = {
		armorLow = 3, armorHigh = 4, canShield = true, dualWieldLv = 99,
		weapons = { [0]=true, [1]=true, [4]=true, [5]=true, [6]=true, [7]=true, [8]=true },
	},
	HUNTER = {
		armorLow = 2, armorHigh = 3, canShield = false, dualWieldLv = 20,
		weapons = { [0]=true, [1]=true, [2]=true, [3]=true, [6]=true, [7]=true, [8]=true, [10]=true, [13]=true, [15]=true, [18]=true },
	},
	ROGUE = {
		armorLow = 2, armorHigh = 2, canShield = false, dualWieldLv = 10,
		weapons = { [2]=true, [3]=true, [4]=true, [7]=true, [13]=true, [15]=true, [16]=true, [18]=true },
	},
	PRIEST = {
		armorLow = 1, armorHigh = 1, canShield = false, dualWieldLv = 99,
		weapons = { [4]=true, [10]=true, [15]=true, [19]=true },
	},
	SHAMAN = {
		armorLow = 2, armorHigh = 3, canShield = true, dualWieldLv = 99,
		weapons = { [0]=true, [1]=true, [4]=true, [5]=true, [10]=true, [13]=true, [15]=true },
	},
	MAGE = {
		armorLow = 1, armorHigh = 1, canShield = false, dualWieldLv = 99,
		weapons = { [7]=true, [10]=true, [15]=true, [19]=true },
	},
	WARLOCK = {
		armorLow = 1, armorHigh = 1, canShield = false, dualWieldLv = 99,
		weapons = { [7]=true, [10]=true, [15]=true, [19]=true },
	},
	DRUID = {
		armorLow = 2, armorHigh = 2, canShield = false, dualWieldLv = 99,
		weapons = { [4]=true, [5]=true, [10]=true, [13]=true, [15]=true },
	},
}

-- Per-class spec definitions (ordered: index matches default tab or explicit talentTab)
Weights.Specs = {
	WARRIOR = {
		{
			key = "arms", name = "武器战", talentTab = 1, default = true, role = "melee",
			prefer2H = true, slowBonus = 6.0, crossArmor = false,
			w = { dps2H = 7.5, dps1H = 4.2, dpsRanged = 0.6, str = 2.2, agi = 1.2, sta = 1.1, ap = 1.0, crit = 22, hit = 26, armor = 0.04, dmg = 5.5, speed = 10 },
		},
		{
			key = "fury", name = "狂暴战", talentTab = 2, role = "melee",
			preferDW = true, slowBonus = 4.0, crossArmor = false,
			w = { dps2H = 6.8, dps1H = 7.2, dpsRanged = 0.6, str = 2.2, agi = 1.5, sta = 1.0, ap = 1.0, crit = 24, hit = 28, armor = 0.03, dmg = 6.0, speed = 10 },
		},
		{
			key = "prot", name = "防护战", talentTab = 3, role = "tank",
			preferShield = true, crossArmor = false,
			w = { dps1H = 4.5, dps2H = 2.0, dpsRanged = 0.5, sta = 2.5, str = 1.3, agi = 1.4, defense = 2.6, dodge = 18, parry = 18, block = 12, blockValue = 0.9, armor = 0.14, hit = 18, ap = 0.5, hp = 0.25 },
		},
	},
	PALADIN = {
		{
			key = "ret", name = "惩戒骑", talentTab = 3, default = true, role = "melee",
			prefer2H = true, slowBonus = 5.5, crossArmor = false,
			w = { dps2H = 7.2, dps1H = 4.0, str = 2.1, agi = 1.2, sta = 1.1, int = 0.9, spi = 0.4, ap = 1.0, sp = 0.7, spHoly = 0.7, crit = 21, hit = 24, armor = 0.04, dmg = 5.0, speed = 10 },
		},
		{
			key = "prot_pal", name = "防护骑", talentTab = 2, role = "tank",
			preferShield = true, crossArmor = false,
			w = { dps1H = 4.0, sta = 2.4, str = 1.1, int = 1.1, defense = 2.4, dodge = 16, parry = 16, block = 14, blockValue = 0.9, sp = 1.2, spHoly = 1.2, armor = 0.14, hp = 0.24 },
		},
		{
			key = "holy_pal", name = "神圣骑", talentTab = 1, role = "healer",
			preferShield = true, crossArmor = true,
			w = { heal = 1.9, sp = 0.7, int = 1.7, mpr = 2.9, spellCrit = 20, spi = 0.9, sta = 0.9, armor = 0.03, mana = 0.10 },
		},
	},
	HUNTER = {
		{
			key = "bm", name = "兽王猎", talentTab = 1, default = true, role = "agility",
			preferRanged = true, slowBonus = 3.5, crossArmor = false,
			w = { dpsRanged = 8.2, dps2H = 1.6, dps1H = 1.2, agi = 2.5, rap = 1.1, ap = 1.0, crit = 24, hit = 24, sta = 0.9, int = 0.7, mpr = 1.2, armor = 0.03, speed = 10 },
		},
		{
			key = "mm", name = "射击猎", talentTab = 2, role = "agility",
			preferRanged = true, slowBonus = 4.5, crossArmor = false,
			w = { dpsRanged = 8.5, dps2H = 1.5, dps1H = 1.2, agi = 2.6, rap = 1.15, ap = 1.0, crit = 26, hit = 26, sta = 0.8, int = 0.7, mpr = 1.0, armor = 0.02, speed = 10 },
		},
		{
			key = "surv", name = "生存猎", talentTab = 3, role = "agility",
			preferRanged = true, slowBonus = 3.0, crossArmor = false,
			w = { dpsRanged = 7.6, dps2H = 2.4, dps1H = 1.8, agi = 2.7, rap = 1.0, ap = 1.0, crit = 24, hit = 24, sta = 1.1, int = 0.6, armor = 0.03, speed = 10 },
		},
	},
	ROGUE = {
		{
			key = "combat", name = "战斗贼", talentTab = 2, default = true, role = "agility",
			preferDW = true, slowBonus = 5.0, crossArmor = false,
			w = { dps1H = 7.6, dpsRanged = 0.5, agi = 2.3, str = 1.1, ap = 1.0, hit = 28, crit = 22, sta = 0.9, armor = 0.02, dmg = 6.0, speed = 10 },
		},
		{
			key = "assassination", name = "刺杀贼", talentTab = 1, role = "agility",
			preferDW = true, slowBonus = 3.5, crossArmor = false,
			w = { dps1H = 7.4, dpsRanged = 0.5, agi = 2.4, str = 1.0, ap = 1.0, hit = 26, crit = 24, sta = 0.9, armor = 0.02, dmg = 5.8, speed = 10 },
		},
		{
			key = "sub", name = "敏锐贼", talentTab = 3, role = "agility",
			preferDW = true, slowBonus = 4.5, crossArmor = false,
			w = { dps1H = 7.3, dpsRanged = 0.5, agi = 2.5, str = 1.0, ap = 1.0, hit = 24, crit = 23, sta = 1.0, armor = 0.02, dmg = 5.8, speed = 10 },
		},
	},
	MAGE = {
		{
			key = "frost", name = "冰霜法", talentTab = 3, default = true, role = "caster",
			crossArmor = false,
			w = { sp = 2.0, spFrost = 2.0, int = 1.6, spellCrit = 22, spellHit = 24, sta = 1.0, spi = 0.7, mpr = 1.5, dpsWand = 2.8, mana = 0.10, speed = 8 },
		},
		{
			key = "fire", name = "火焰法", talentTab = 2, role = "caster",
			crossArmor = false,
			w = { sp = 2.1, spFire = 2.1, int = 1.5, spellCrit = 25, spellHit = 24, sta = 0.9, spi = 0.6, mpr = 1.4, dpsWand = 2.6, mana = 0.10, speed = 8 },
		},
		{
			key = "arcane", name = "奥术法", talentTab = 1, role = "caster",
			crossArmor = false,
			w = { sp = 2.0, spArcane = 2.0, int = 1.8, spellCrit = 22, spellHit = 24, sta = 0.9, spi = 0.8, mpr = 1.8, dpsWand = 2.6, mana = 0.12, speed = 8 },
		},
	},
	WARLOCK = {
		{
			key = "affliction", name = "痛苦术", talentTab = 1, default = true, role = "caster",
			crossArmor = false,
			w = { sp = 2.0, spShadow = 2.0, sta = 1.4, int = 1.3, spellHit = 22, spellCrit = 18, spi = 0.5, mpr = 1.0, dpsWand = 3.0, hp = 0.14, speed = 8 },
		},
		{
			key = "demo", name = "恶魔术", talentTab = 2, role = "caster",
			crossArmor = false,
			w = { sp = 1.9, spShadow = 1.8, spFire = 1.5, sta = 1.6, int = 1.3, spellHit = 20, spellCrit = 18, spi = 0.6, dpsWand = 3.0, hp = 0.16, speed = 8 },
		},
		{
			key = "destro", name = "毁灭术", talentTab = 3, role = "caster",
			crossArmor = false,
			w = { sp = 2.1, spFire = 2.0, spShadow = 1.9, int = 1.3, sta = 1.2, spellCrit = 24, spellHit = 24, spi = 0.4, dpsWand = 2.8, speed = 8 },
		},
	},
	PRIEST = {
		{
			key = "shadow", name = "暗影牧", talentTab = 3, default = true, role = "caster",
			crossArmor = false,
			w = { sp = 2.0, spShadow = 2.0, spi = 1.3, int = 1.3, sta = 1.0, spellHit = 22, spellCrit = 18, mpr = 1.8, dpsWand = 4.6, mana = 0.08, speed = 8 },
		},
		{
			key = "holy_priest", name = "神圣牧", talentTab = 2, role = "healer",
			crossArmor = false,
			w = { heal = 2.0, sp = 0.7, spi = 1.6, mpr = 2.8, int = 1.5, sta = 0.9, spellCrit = 16, dpsWand = 2.0, mana = 0.10, speed = 8 },
		},
		{
			key = "disc", name = "戒律牧", talentTab = 1, role = "healer",
			crossArmor = false,
			w = { heal = 1.8, sp = 1.0, int = 1.6, spi = 1.5, mpr = 2.6, sta = 1.0, spellCrit = 16, dpsWand = 2.5, mana = 0.10, speed = 8 },
		},
	},
	SHAMAN = {
		{
			key = "enh", name = "增强萨", talentTab = 2, default = true, role = "melee",
			prefer2H = true, slowBonus = 5.0, crossArmor = false,
			w = { dps2H = 7.0, dps1H = 5.5, str = 2.0, agi = 1.5, sta = 1.1, int = 0.8, ap = 1.0, sp = 0.7, crit = 21, hit = 23, armor = 0.04, dmg = 5.0, speed = 10 },
		},
		{
			key = "ele", name = "元素萨", talentTab = 1, role = "caster",
			preferShield = true, crossArmor = true,
			w = { sp = 2.0, spNature = 2.0, spFire = 1.6, int = 1.6, spellCrit = 23, spellHit = 23, sta = 1.0, mpr = 1.8, spi = 0.6, armor = 0.03, speed = 8 },
		},
		{
			key = "resto_sham", name = "恢复萨", talentTab = 3, role = "healer",
			preferShield = true, crossArmor = true,
			w = { heal = 2.0, sp = 0.6, mpr = 3.0, int = 1.6, spi = 0.9, sta = 0.9, spellCrit = 16, mana = 0.10, armor = 0.03, speed = 8 },
		},
	},
	DRUID = {
		{
			key = "cat", name = "野性猫德", talentTab = 2, default = true, role = "agility",
			feralNoWeaponDps = true, crossArmor = false,
			w = { str = 2.2, agi = 2.3, ap = 1.0, feralAp = 1.0, crit = 22, hit = 24, sta = 1.1, int = 0.5, spi = 0.5, armor = 0.05, speed = 10 },
		},
		{
			key = "bear", name = "野性熊坦", talentTab = 2, role = "tank",
			feralNoWeaponDps = true, crossArmor = false,
			w = { sta = 2.6, armor = 0.18, agi = 1.7, str = 1.3, ap = 0.7, feralAp = 0.8, defense = 2.2, dodge = 20, hit = 18, hp = 0.26 },
		},
		{
			key = "balance", name = "平衡德", talentTab = 1, role = "caster",
			crossArmor = true,
			w = { sp = 2.0, spArcane = 1.9, spNature = 1.9, int = 1.6, spellCrit = 22, spellHit = 22, sta = 1.0, spi = 0.8, mpr = 2.0, mana = 0.10, speed = 8 },
		},
		{
			key = "resto_druid", name = "恢复德", talentTab = 3, role = "healer",
			crossArmor = true,
			w = { heal = 2.0, sp = 0.6, spi = 1.6, mpr = 2.8, int = 1.5, sta = 0.9, spellCrit = 14, mana = 0.10, speed = 8 },
		},
	},
}

function Weights.GetClassSpecs(classFile)
	return Weights.Specs[classFile] or Weights.Specs.WARRIOR
end

function Weights.GetSpec(classFile, specKey)
	local list = Weights.GetClassSpecs(classFile)
	if specKey then
		for _, sp in ipairs(list) do
			if sp.key == specKey then return sp end
		end
	end
	for _, sp in ipairs(list) do
		if sp.default then return sp end
	end
	return list[1]
end

function Weights.GetProficiency(classFile)
	return Weights.ClassProficiency[classFile] or Weights.ClassProficiency.WARRIOR
end
