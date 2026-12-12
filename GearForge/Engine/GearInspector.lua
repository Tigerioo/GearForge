-- GearForge Engine/GearInspector.lua
-- Inspects all player equipment slots (1..18 excluding shirt/tabard), parses itemLink enchantID,
-- and merges C_Item.GetItemStats(itemLink) for 100% accurate random-suffix green item evaluation.

local _, ns = ...

local GearInspector = {}
ns.GearInspector = GearInspector

local ipairs, pairs = ipairs, pairs

GearInspector.SLOT_LIST = {
	{ id = 1,  key = "HEAD",     name = "头部",   enchantSlot = nil },
	{ id = 2,  key = "NECK",     name = "项链",   enchantSlot = "NECK" }, -- Forever 1.60.1 exclusive
	{ id = 3,  key = "SHOULDER", name = "肩部",   enchantSlot = nil },
	{ id = 15, key = "BACK",     name = "披风",   enchantSlot = "BACK" },
	{ id = 5,  key = "CHEST",    name = "胸甲",   enchantSlot = "CHEST" },
	{ id = 9,  key = "WRIST",    name = "护腕",   enchantSlot = "WRIST" },
	{ id = 10, key = "HANDS",    name = "手部",   enchantSlot = "HANDS" },
	{ id = 6,  key = "WAIST",    name = "腰部",   enchantSlot = nil },
	{ id = 7,  key = "LEGS",     name = "腿部",   enchantSlot = nil },
	{ id = 8,  key = "FEET",     name = "脚部",   enchantSlot = "FEET" },
	{ id = 11, key = "FINGER1",  name = "戒指1",  enchantSlot = nil },
	{ id = 12, key = "FINGER2",  name = "戒指2",  enchantSlot = nil },
	{ id = 13, key = "TRINKET1", name = "饰品1",  enchantSlot = nil },
	{ id = 14, key = "TRINKET2", name = "饰品2",  enchantSlot = nil },
	{ id = 16, key = "MAINHAND", name = "主手",   enchantSlot = "WEAPON" },
	{ id = 17, key = "OFFHAND",  name = "副手",   enchantSlot = "OFFHAND" },
	{ id = 18, key = "RANGED",   name = "远程",   enchantSlot = nil },
}

GearInspector.SLOT_NAME_BY_ID = {}
for _, s in ipairs(GearInspector.SLOT_LIST) do
	GearInspector.SLOT_NAME_BY_ID[s.id] = s.name
end

local function mergeStats(staticStats, liveStats)
	local merged = {}
	if type(staticStats) == "table" then
		for k, v in pairs(staticStats) do
			merged[k] = v
		end
	end
	-- Live C_Item.GetItemStats(link) overrides/enriches base stats for random-suffix green items
	if type(liveStats) == "table" then
		for k, v in pairs(liveStats) do
			if k == "dps" then
				-- Keep static dmin/dmax/spd when available; otherwise store live dps directly
				if not (merged.dmin and merged.dmax and merged.spd and merged.spd > 0) then
					merged.dps = v
				end
			else
				merged[k] = v
			end
		end
	end
	return merged
end

function GearInspector.InspectSlot(slotID)
	local C = ns.Compat
	local link = C.GetInventoryItemLink(slotID)
	local itemID, enchantID = nil, 0
	if link then
		itemID, enchantID = C.ParseItemLink(link)
	end
	if not itemID then
		itemID = C.GetInventoryItemID(slotID)
	end
	if not itemID then
		return nil
	end

	local staticItem = ns.Items and ns.Items[itemID]
	local liveInfo = link and C.GetItemInfoSafe(link) or C.GetItemInfoSafe(itemID)
	local liveStats = link and C.ReadLiveItemStats(link) or nil

	local stats = mergeStats(staticItem and staticItem.s, liveStats)
	local name = (liveInfo and liveInfo.name) or (staticItem and staticItem.name) or C.GetItemName(itemID)
	local inv = (staticItem and staticItem.inv) or (liveInfo and liveInfo.inv) or 0
	local ilvl = (staticItem and staticItem.ilvl) or (liveInfo and liveInfo.ilvl) or 0
	local req = (staticItem and staticItem.req) or (liveInfo and liveInfo.req) or 0
	local quality = (liveInfo and liveInfo.quality) or (staticItem and staticItem.q) or 1
	local cls = (staticItem and staticItem.cls) or (liveInfo and liveInfo.cls) or 0
	local sub = (staticItem and staticItem.sub) or (liveInfo and liveInfo.sub) or 0
	local icon = (liveInfo and liveInfo.icon) or C.GetItemIcon(itemID)

	return {
		slotID = slotID,
		slotName = GearInspector.SLOT_NAME_BY_ID[slotID] or "装备",
		itemID = itemID,
		link = link,
		enchantID = enchantID or 0,
		name = name,
		inv = inv,
		ilvl = ilvl,
		req = req,
		q = quality,
		cls = cls,
		sub = sub,
		icon = icon,
		s = stats,
		hasLiveStats = liveStats ~= nil,
	}
end

function GearInspector.BuildSnapshot(overrideOpts)
	local C = ns.Compat
	local _, charDB = ns.GetDB()
	local classFile, className, classID, classBit = C.GetPlayerClass()
	if overrideOpts and overrideOpts.classFile then
		classFile = overrideOpts.classFile
		classBit = C.CLASS_BIT_BY_FILE[classFile] or classBit
	end
	local level = (overrideOpts and overrideOpts.level) or C.GetPlayerLevel()
	local faction = (overrideOpts and overrideOpts.faction) or C.GetPlayerFaction()
	local money, moneyKnown
	if overrideOpts and overrideOpts.money ~= nil then
		money, moneyKnown = overrideOpts.money, true
	else
		money, moneyKnown = C.GetMoney()
	end
	local talents = (overrideOpts and overrideOpts.talents) or C.GetTalentPoints()
	local specOverride = (overrideOpts and overrideOpts.specKey) or (charDB and charDB.specOverride)
	local spec, specAmbiguous = ns.StatScorer.DetectSpec(classFile, talents, specOverride)

	local slots = {}
	local equippedIDs = {}
	if overrideOpts and overrideOpts.slots then
		for sid, it in pairs(overrideOpts.slots) do
			slots[sid] = it
			if it and it.itemID then equippedIDs[it.itemID] = true end
		end
	else
		for _, meta in ipairs(GearInspector.SLOT_LIST) do
			local it = GearInspector.InspectSlot(meta.id)
			if it then
				slots[meta.id] = it
				equippedIDs[it.itemID] = true
			end
		end
	end

	local profs = (overrideOpts and overrideOpts.professions) or C.GetPlayerProfessions()
	local race, raceFile = C.GetPlayerRace()
	if overrideOpts and overrideOpts.race then race = overrideOpts.race end
	if overrideOpts and overrideOpts.raceFile then raceFile = overrideOpts.raceFile end

	-- Automatically aggregate total equipped stats for cap-aware scoring (Hit / SpellHit / Defense)
	local totals = { hit = 0, spellHit = 0, defense = 0, crit = 0, spellCrit = 0 }
	for _, eq in pairs(slots) do
		local st = eq and eq.s
		if type(st) == "table" then
			totals.hit       = totals.hit + (tonumber(st.hit) or 0)
			totals.spellHit  = totals.spellHit + (tonumber(st.spellHit) or 0)
			totals.defense   = totals.defense + (tonumber(st.defense) or 0)
			totals.crit      = totals.crit + (tonumber(st.crit) or 0)
			totals.spellCrit = totals.spellCrit + (tonumber(st.spellCrit) or 0)
		end
	end

	return {
		name = (overrideOpts and overrideOpts.name) or C.GetPlayerName(),
		race = race,
		raceFile = raceFile or "",
		classFile = classFile,
		className = className,
		classID = classID,
		classBit = classBit,
		faction = faction,
		level = level,
		money = money,
		moneyKnown = moneyKnown ~= false and money ~= nil,
		maxArmor = ns.StatScorer.GetMaxArmor(classFile, level),
		specAmbiguous = specAmbiguous == true,
		talents = talents,
		spec = spec,
		slots = slots,
		equippedIDs = equippedIDs,
		professions = profs,
		totals = totals,
	}
end
