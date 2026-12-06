-- GearForge Engine/StatScorer.lua
-- Pure deterministic 9-class x 24-spec gear scoring & slot comparison engine.
-- Handles:
--   * Auto spec detection from talent points + manual spec override
--   * Armor level guards (<40 vs >=40) and class weapon/shield proficiencies
--   * 2H vs MH+OH combined comparison (never inflates 2H score against MH alone)
--   * Dual slots (Finger 11/12, Trinket 13/14) lower-slot comparison + unique item guard
--   * Random-suffix live stats compatibility & Feral Druid weapon DPS exclusion

local _, ns = ...

local StatScorer = {}
ns.StatScorer = StatScorer

local ipairs, pairs, max, floor = ipairs, pairs, math.max, math.floor

-- Special iconic proc items whose static stats alone understate their real Classic/Forever power
local PROC_BONUS_BY_ITEM = {
	[17705] = 36, -- 痛击之刃 (extra attack proc)
	[17774] = 42, -- 精英印记 / 天选者印记 (+25 all stats proc)
	[13965] = 18, -- 黑手饰物
	[11815] = 48, -- 正义之手
	[6975]  = 12, -- 旋风之斧 (iconic slow 3.6 Cleave/MS synergy)
}

-- Bitwise AND compatible with Lua 5.1 (without requiring bit32)
local function bitAnd(a, b)
	if bit and bit.band then return bit.band(a, b) end
	local res, p = 0, 1
	while a > 0 and b > 0 do
		local ra, rb = a % 2, b % 2
		if ra == 1 and rb == 1 then res = res + p end
		a = floor(a / 2)
		b = floor(b / 2)
		p = p * 2
	end
	return res
end

function StatScorer.DetectSpec(classFile, talents, overrideKey)
	local W = ns.Weights
	if overrideKey then
		return W.GetSpec(classFile, overrideKey)
	end
	local list = W.GetClassSpecs(classFile)
	if type(talents) == "table" then
		local bestTab, bestPts = 0, 0
		for i = 1, 3 do
			local p = tonumber(talents[i]) or 0
			if p > bestPts then
				bestPts = p
				bestTab = i
			end
		end
		if bestPts >= 5 then
			for _, sp in ipairs(list) do
				if sp.talentTab == bestTab then
					return sp
				end
			end
		end
	end
	return W.GetSpec(classFile, nil)
end

-- Map invType to candidate target slot(s)
local INV_TO_SLOTS = {
	[1]  = { 1 },        -- Head
	[2]  = { 2 },        -- Neck
	[3]  = { 3 },        -- Shoulder
	[5]  = { 5 },        -- Chest
	[6]  = { 6 },        -- Waist
	[7]  = { 7 },        -- Legs
	[8]  = { 8 },        -- Feet
	[9]  = { 9 },        -- Wrist
	[10] = { 10 },       -- Hands
	[11] = { 11, 12 },   -- Finger
	[12] = { 13, 14 },   -- Trinket
	[13] = { 16, 17 },   -- One-Hand Weapon
	[14] = { 17 },       -- Shield
	[15] = { 18 },       -- Ranged (Bow)
	[16] = { 15 },       -- Cloak
	[17] = { 16 },       -- Two-Hand Weapon
	[20] = { 5 },        -- Robe (Chest)
	[21] = { 16 },       -- Main Hand
	[22] = { 17 },       -- Off Hand Weapon
	[23] = { 17 },       -- Held in Off-hand
	[25] = { 18 },       -- Thrown
	[26] = { 18 },       -- RangedRight (Wand/Gun/Crossbow)
	[28] = { 18 },       -- Relic
}
StatScorer.INV_TO_SLOTS = INV_TO_SLOTS

local ARMOR_SLOTS = { [1]=true, [3]=true, [5]=true, [6]=true, [7]=true, [8]=true, [9]=true, [10]=true, [20]=true }

function StatScorer.CanEquipItem(item, classFile, classBit, level, spec)
	if not item or not item.inv or not INV_TO_SLOTS[item.inv] then return false end
	-- Class mask restriction
	if item.clsM and item.clsM > 0 and classBit and bitAnd(item.clsM, classBit) == 0 then
		return false
	end
	local prof = ns.Weights.GetProficiency(classFile)
	local maxArmor = (level and level >= 40) and prof.armorHigh or prof.armorLow

	-- Armor check
	if item.cls == 4 then
		if item.inv == 14 or item.sub == 6 then
			if not prof.canShield then return false end
			-- Don't recommend shields for pure 2H DPS specs
			if spec and (spec.prefer2H or spec.preferDW) then return false end
			return true
		end
		if item.inv == 28 then
			-- Relic: Libram(7)=Paladin, Idol(8)=Druid, Totem(9)=Shaman
			if item.sub == 7 and classFile ~= "PALADIN" then return false end
			if item.sub == 8 and classFile ~= "DRUID" then return false end
			if item.sub == 9 and classFile ~= "SHAMAN" then return false end
			return true
		end
		if ARMOR_SLOTS[item.inv] and item.sub and item.sub >= 1 and item.sub <= 4 then
			if item.sub > maxArmor then return false end
			-- Armor guard: melee/tank physical classes shouldn't wear Cloth, and >=40 plate wearers prefer Mail/Plate
			if not (spec and spec.crossArmor) then
				if maxArmor >= 4 and item.sub <= 2 then return false end -- Lv40+ Warrior/Ret/Prot: Mail/Plate only
				if maxArmor == 3 and item.sub == 1 then return false end -- Mail classes: no Cloth
				if maxArmor == 2 and item.sub == 1 then return false end -- Rogue/Feral/Low Hunter: no Cloth
			end
		end
		return true
	end

	-- Weapon check
	if item.cls == 2 then
		if not prof.weapons[item.sub] then return false end
		-- Fishing poles (20) are never combat upgrades
		if item.sub == 20 then return false end
		-- Off-hand weapon requires Dual Wield unlock level
		if item.inv == 22 and (level or 1) < (prof.dualWieldLv or 99) then return false end
		-- Tank/Shield specs shouldn't get 2H weapon recommendations
		if item.inv == 17 and spec and spec.preferShield then return false end
		-- Pure casters shouldn't get non-wand ranged weapons
		if (item.inv == 15 or item.inv == 25) and spec and (spec.role == "caster" or spec.role == "healer") then
			return false
		end
		return true
	end

	return true
end

-- Auto Racial Weapon-Skill Matching (Classic / Forever +5 racial weapon skill)
local RACIAL_WEAPONS = {
	Human = { label = "人类剑锤专精", subs = { [4] = true, [5] = true, [7] = true, [8] = true }, isMelee = true },
	Orc   = { label = "兽人斧专精",   subs = { [0] = true, [1] = true }, isMelee = true },
	Dwarf = { label = "矮人枪械专精", subs = { [3] = true }, isRanged = true },
	Troll = { label = "巨魔弓专精",   subs = { [2] = true }, isRanged = true },
}

-- Automatic dynamic phase, hit/defense caps, and racial summary (zero player manual input!)
function StatScorer.GetAutoProfile(snapshot)
	local lv = (snapshot and snapshot.level) or 1
	local spec = snapshot and snapshot.spec
	local role = (spec and spec.role) or "melee"
	local raceFile = (snapshot and snapshot.raceFile) or ""
	local totals = (snapshot and snapshot.totals) or {}
	local rw = RACIAL_WEAPONS[raceFile]

	local phaseKey, phaseLabel
	if lv < 50 then
		phaseKey, phaseLabel = "leveling", "练级续航"
	elseif lv < 58 then
		phaseKey, phaseLabel = "prebis", "满级过渡"
	else
		phaseKey, phaseLabel = "endgame", "满级团本"
	end

	-- Automatic Hit / SpellHit / Defense Caps by level bracket & racial weapon skill
	local hasMeleeRacial = (rw and rw.isMelee and (role == "melee" or role == "agility" or role == "tank")) and true or false
	local hitCap = (lv < 58) and 5 or (hasMeleeRacial and 6 or 9)
	local spellHitCap = (lv < 58) and 4 or 16
	local defenseCap = 140 -- +140 bonus defense = 440 total at Lv.60

	local racialTag = nil
	if rw and ((rw.isMelee and (role == "melee" or role == "tank" or snapshot.classFile == "ROGUE"))
		or (rw.isRanged and snapshot.classFile == "HUNTER")) then
		racialTag = rw.label
	end

	local parts = { string.format("自动模型：%s(Lv.%d)", phaseLabel, lv) }
	if racialTag then parts[#parts + 1] = racialTag end
	if role == "caster" then
		parts[#parts + 1] = string.format("法命 %g%%/%d%%", totals.spellHit or 0, spellHitCap)
	elseif role == "tank" then
		parts[#parts + 1] = string.format("防御 +%d/%d", totals.defense or 0, defenseCap)
	elseif role ~= "healer" then
		parts[#parts + 1] = string.format("命中 %g%%/%d%%", totals.hit or 0, hitCap)
	end

	return {
		phaseKey = phaseKey,
		phaseLabel = phaseLabel,
		hitCap = hitCap,
		spellHitCap = spellHitCap,
		defenseCap = defenseCap,
		racialTag = racialTag,
		summary = table.concat(parts, " · "),
	}
end

-- Phase-adaptive multiplier for a stat key at given player level
local function getPhaseStatMult(statKey, level, role)
	if not level then return 1.0 end
	-- Smooth blend factor t: 0 at Lv<=49 (leveling), 1 at Lv>=58 (endgame)
	local t = 0
	if level >= 58 then t = 1
	elseif level > 49 then t = (level - 49) / 9 end

	if statKey == "sta" then
		local low = 1.18
		local high = (role == "tank") and 1.05 or 0.85
		return low + (high - low) * t
	elseif statKey == "spi" then
		local low = (role == "caster" or role == "healer") and 1.28 or 1.0
		local high = (role == "healer") and 1.05 or 0.72
		return low + (high - low) * t
	elseif statKey == "mpr" then
		return 1.18 - 0.10 * t
	elseif statKey == "hit" or statKey == "spellHit" then
		return 0.92 + 0.28 * t
	elseif statKey == "crit" or statKey == "spellCrit" or statKey == "sp" or statKey == "heal" then
		return 0.96 + 0.16 * t
	elseif statKey == "defense" then
		return 0.95 + 0.20 * t
	end
	return 1.0
end

local function applyCapValue(val, existingOther, cap)
	if not (cap and cap > 0 and existingOther ~= nil) then return val end
	local room = max(0, cap - existingOther)
	if val <= room then return val end
	local overflow = val - room
	return room + overflow * 0.25 -- Automatic diminishing returns above cap!
end

function StatScorer.ScoreItem(item, spec, ctx)
	if not (item and spec and spec.w) then return 0 end
	local w = spec.w
	local s = item.s or {}
	local score = 0

	local level = ctx and ctx.level or nil
	local role = spec.role or "melee"
	local raceFile = ctx and ctx.raceFile or nil
	local hitCap = ctx and ctx.hitCap or nil
	local spellHitCap = ctx and ctx.spellHitCap or nil
	local defenseCap = ctx and ctx.defenseCap or nil

	-- 1. Primary & Secondary Stats (with automatic level-phase scaling & cap diminishing returns)
	for k, val in pairs(s) do
		if type(val) == "number" and val ~= 0 and k ~= "dmin" and k ~= "dmax" and k ~= "spd" and k ~= "dps" then
			local wt = w[k]
			if wt then
				local effVal = val
				if k == "hit" and ctx and ctx.otherHit ~= nil then
					effVal = applyCapValue(val, ctx.otherHit, hitCap)
				elseif k == "spellHit" and ctx and ctx.otherSpellHit ~= nil then
					effVal = applyCapValue(val, ctx.otherSpellHit, spellHitCap)
				elseif k == "defense" and ctx and ctx.otherDefense ~= nil then
					effVal = applyCapValue(val, ctx.otherDefense, defenseCap)
				end
				local mult = level and getPhaseStatMult(k, level, role) or 1.0
				score = score + effVal * wt * mult
			end
		end
	end

	-- 2. Weapon DPS, Slow-Weapon Bonus & Automatic Racial Weapon-Skill Synergy
	local isWeapon = (item.cls == 2) or (item.inv == 13 or item.inv == 15 or item.inv == 17 or item.inv == 21 or item.inv == 22 or item.inv == 25 or item.inv == 26)
	if isWeapon and not spec.feralNoWeaponDps then
		local dps = s.dps
		if not dps and s.dmin and s.dmax and s.spd and s.spd > 0 then
			dps = ((s.dmin + s.dmax) * 0.5) / (s.spd / 1000)
		end
		if dps and dps > 0 then
			local dpsWt = 0
			if item.inv == 17 then
				dpsWt = w.dps2H or 0
			elseif item.inv == 13 or item.inv == 21 or item.inv == 22 then
				dpsWt = w.dps1H or 0
			elseif item.inv == 26 and item.sub == 19 then
				dpsWt = w.dpsWand or 0
			elseif item.inv == 15 or item.inv == 25 or item.inv == 26 then
				dpsWt = w.dpsRanged or 0
			end

			local weapScore = dps * dpsWt

			-- Slow weapon bonus for Arms Warrior / Ret Paladin / Enhance Shaman / Combat Rogue / Hunter
			if spec.slowBonus and dpsWt >= 4.0 and s.spd and s.spd > 0 then
				local sec = s.spd / 1000
				if item.inv == 17 and sec > 2.6 then
					weapScore = weapScore + (sec - 2.6) * spec.slowBonus * 3.5
				elseif (item.inv == 13 or item.inv == 21) and sec > 2.0 then
					weapScore = weapScore + (sec - 2.0) * spec.slowBonus * 2.5
				elseif (item.inv == 15 or item.inv == 26) and item.sub ~= 19 and sec > 2.4 then
					weapScore = weapScore + (sec - 2.4) * spec.slowBonus * 2.5
				end
			end

			-- Automatic Racial Weapon-Skill Bonus (+5 sword/mace for Human, axe for Orc, gun for Dwarf, bow for Troll)
			local rw = raceFile and RACIAL_WEAPONS[raceFile]
			if rw and item.sub and rw.subs[item.sub] and dpsWt >= 4.0 then
				local bonusMult = (level and level >= 50) and 1.08 or 1.05
				weapScore = weapScore * bonusMult
			end

			score = score + weapScore
		end
	end

	-- 3. Iconic Proc / Active Trinket Bonus
	local itemID = item.itemID
	if itemID and PROC_BONUS_BY_ITEM[itemID] then
		local bonus = PROC_BONUS_BY_ITEM[itemID]
		if itemID == 17705 and (spec.role == "caster" or spec.role == "healer") then bonus = 0 end
		if itemID == 6975 and spec.role ~= "melee" then bonus = 0 end
		score = score + bonus
	end

	-- 4. Armor-tier preference bonus (gently favors Plate for >=40 plate classes on ties)
	if item.cls == 4 and item.sub and item.sub >= 3 and spec.role == "melee" then
		score = score + item.sub * 0.5
	end

	return floor(score * 10 + 0.5) / 10
end

function StatScorer.BuildSlotContext(snapshot, replacedItem1, replacedItem2)
	local prof = StatScorer.GetAutoProfile(snapshot)
	local totals = (snapshot and snapshot.totals) or {}
	local subHit = ((replacedItem1 and replacedItem1.s and replacedItem1.s.hit) or 0)
		+ ((replacedItem2 and replacedItem2.s and replacedItem2.s.hit) or 0)
	local subSpHit = ((replacedItem1 and replacedItem1.s and replacedItem1.s.spellHit) or 0)
		+ ((replacedItem2 and replacedItem2.s and replacedItem2.s.spellHit) or 0)
	local subDef = ((replacedItem1 and replacedItem1.s and replacedItem1.s.defense) or 0)
		+ ((replacedItem2 and replacedItem2.s and replacedItem2.s.defense) or 0)
	return {
		level = snapshot and snapshot.level or nil,
		raceFile = snapshot and snapshot.raceFile or nil,
		hitCap = prof.hitCap,
		spellHitCap = prof.spellHitCap,
		defenseCap = prof.defenseCap,
		otherHit = max(0, (totals.hit or 0) - subHit),
		otherSpellHit = max(0, (totals.spellHit or 0) - subSpHit),
		otherDefense = max(0, (totals.defense or 0) - subDef),
	}
end

-- Score an enchant's stats table under the same class/spec weights
function StatScorer.ScoreEnchant(enchRec, spec)
	if not (enchRec and enchRec.stats and spec and spec.w) then return 0 end
	local w = spec.w
	local score = 0
	for k, val in pairs(enchRec.stats) do
		if type(val) == "number" and val ~= 0 then
			if w[k] then
				score = score + val * w[k]
			elseif k == "hp" then
				score = score + val * (w.sta or 1.0) * 0.10
			elseif k == "mana" then
				score = score + val * (w.int or 0.5) * 0.06
			elseif k == "allRes" then
				score = score + val * 1.2
			elseif k == "dmg" and (spec.role == "melee" or spec.role == "agility" or spec.role == "tank") then
				score = score + val * 5.2
			elseif k == "haste" and (spec.role == "melee" or spec.role == "agility") then
				score = score + val * 14
			elseif k == "threat" and spec.role == "tank" then
				score = score + val * 18
			elseif k == "speed" then
				score = score + val * (w.speed or 8)
			end
		end
	end
	return floor(score * 10 + 0.5) / 10
end

-- Compare candidate item against currently equipped gear snapshot (with 2H vs MH+OH & dual-slot guards)
function StatScorer.EvaluateCandidate(itemID, item, snapshot)
	if not (item and snapshot and snapshot.spec) then return nil end
	local spec = snapshot.spec
	if not StatScorer.CanEquipItem(item, snapshot.classFile, snapshot.classBit, snapshot.level, spec) then
		return nil
	end

	-- Unique guard: never recommend an already-equipped unique item
	if item.uniq and snapshot.equippedIDs and snapshot.equippedIDs[itemID] then
		return nil
	end
	-- Exact same item already worn
	local candWithId = {
		itemID = itemID, inv = item.inv, ilvl = item.ilvl, req = item.req,
		q = item.q, cls = item.cls, sub = item.sub, s = item.s,
	}

	local slots = snapshot.slots or {}
	local targetSlotID, curItem, curScore, replacesBothHands = nil, nil, 0, false
	local slotCtx = nil

	if item.inv == 17 then
		-- Two-hand weapon: ALWAYS compare against MH + OH combined!
		targetSlotID = 16
		local mh = slots[16]
		local oh = slots[17]
		if mh and mh.itemID == itemID then return nil end
		slotCtx = StatScorer.BuildSlotContext(snapshot, mh, oh)
		local mhScore = mh and StatScorer.ScoreItem(mh, spec, slotCtx) or 0
		local ohScore = oh and StatScorer.ScoreItem(oh, spec, slotCtx) or 0
		curItem = mh
		curScore = mhScore + ohScore
		replacesBothHands = (oh ~= nil)
	elseif item.inv == 11 then
		-- Dual ring slot: compare against the weaker of Finger 1 (11) and Finger 2 (12)
		local r1, r2 = slots[11], slots[12]
		local c1 = StatScorer.BuildSlotContext(snapshot, r1)
		local c2 = StatScorer.BuildSlotContext(snapshot, r2)
		local s1 = r1 and StatScorer.ScoreItem(r1, spec, c1) or 0
		local s2 = r2 and StatScorer.ScoreItem(r2, spec, c2) or 0
		if s1 <= s2 then
			targetSlotID, curItem, curScore, slotCtx = 11, r1, s1, c1
		else
			targetSlotID, curItem, curScore, slotCtx = 12, r2, s2, c2
		end
	elseif item.inv == 12 then
		-- Dual trinket slot: compare against the weaker of Trinket 1 (13) and Trinket 2 (14)
		local t1, t2 = slots[13], slots[14]
		local c1 = StatScorer.BuildSlotContext(snapshot, t1)
		local c2 = StatScorer.BuildSlotContext(snapshot, t2)
		local s1 = t1 and StatScorer.ScoreItem(t1, spec, c1) or 0
		local s2 = t2 and StatScorer.ScoreItem(t2, spec, c2) or 0
		if s1 <= s2 then
			targetSlotID, curItem, curScore, slotCtx = 13, t1, s1, c1
		else
			targetSlotID, curItem, curScore, slotCtx = 14, t2, s2, c2
		end
	elseif item.inv == 13 or item.inv == 21 then
		-- One-hand or Main-hand weapon
		local mh, oh = slots[16], slots[17]
		if mh and mh.itemID == itemID then return nil end
		local prof = ns.Weights.GetProficiency(snapshot.classFile)
		local canDW = (snapshot.level >= (prof.dualWieldLv or 99)) and (spec.preferDW == true)
		if mh and mh.inv == 17 then
			slotCtx = StatScorer.BuildSlotContext(snapshot, mh)
			if spec.prefer2H then
				targetSlotID, curItem, curScore = 16, mh, StatScorer.ScoreItem(mh, spec, slotCtx)
			else
				targetSlotID, curItem, curScore = 16, mh, StatScorer.ScoreItem(mh, spec, slotCtx) * 0.72
			end
		elseif item.inv == 13 and canDW then
			local c1 = StatScorer.BuildSlotContext(snapshot, mh)
			local c2 = StatScorer.BuildSlotContext(snapshot, oh)
			local mhS = mh and StatScorer.ScoreItem(mh, spec, c1) or 0
			local ohS = oh and StatScorer.ScoreItem(oh, spec, c2) or 0
			if mhS <= ohS then
				targetSlotID, curItem, curScore, slotCtx = 16, mh, mhS, c1
			else
				targetSlotID, curItem, curScore, slotCtx = 17, oh, ohS, c2
			end
		else
			slotCtx = StatScorer.BuildSlotContext(snapshot, mh)
			targetSlotID, curItem, curScore = 16, mh, mh and StatScorer.ScoreItem(mh, spec, slotCtx) or 0
		end
	elseif item.inv == 22 or item.inv == 14 or item.inv == 23 then
		-- Off-hand weapon / Shield / Holdable
		local mh, oh = slots[16], slots[17]
		if oh and oh.itemID == itemID then return nil end
		if mh and mh.inv == 17 then
			if spec.prefer2H then return nil end
			slotCtx = StatScorer.BuildSlotContext(snapshot, mh)
			targetSlotID, curItem, curScore = 17, mh, StatScorer.ScoreItem(mh, spec, slotCtx) * 0.45
		else
			slotCtx = StatScorer.BuildSlotContext(snapshot, oh)
			targetSlotID, curItem, curScore = 17, oh, oh and StatScorer.ScoreItem(oh, spec, slotCtx) or 0
		end
	else
		local mapped = INV_TO_SLOTS[item.inv]
		targetSlotID = mapped and mapped[1] or nil
		if not targetSlotID then return nil end
		curItem = slots[targetSlotID]
		if curItem and curItem.itemID == itemID then return nil end
		slotCtx = StatScorer.BuildSlotContext(snapshot, curItem)
		curScore = curItem and StatScorer.ScoreItem(curItem, spec, slotCtx) or 0
	end

	local newScore = StatScorer.ScoreItem(candWithId, spec, slotCtx)
	if newScore <= 0.5 then return nil end

	local delta = newScore - curScore
	if delta <= 0.5 then return nil end

	local isEmpty = (curItem == nil or curScore <= 0.1)
	local gainPct
	if isEmpty then
		gainPct = 100
	else
		gainPct = floor((delta / max(1, curScore)) * 100 + 0.5)
	end

	local slotName = (item.inv == 17 and "双手武器")
		or (ns.GearInspector and ns.GearInspector.SLOT_NAME_BY_ID[targetSlotID])
		or "装备"

	return {
		itemID = itemID,
		item = item,
		slotID = targetSlotID,
		slotName = slotName,
		curItem = curItem,
		curScore = floor(curScore * 10 + 0.5) / 10,
		newScore = newScore,
		delta = floor(delta * 10 + 0.5) / 10,
		gainPct = gainPct,
		isEmptySlot = isEmpty,
		replacesBothHands = replacesBothHands,
	}
end
