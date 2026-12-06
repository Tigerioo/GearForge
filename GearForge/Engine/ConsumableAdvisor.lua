-- GearForge Engine/ConsumableAdvisor.lua
-- Cooking Food & Combat Consumables Auditor:
--   * Scans current Well Fed food buff, battle elixir buff, and temporary weapon enchant (stone/oil)
--   * Counts bag stock for role-appropriate level-bracket food, elixirs, and sharpening stones / wizard oils
--   * Compares Self-Cook / Self-Craft reagent cost vs AH Buy finished price automatically!

local _, ns = ...

local ConsumableAdvisor = {}
ns.ConsumableAdvisor = ConsumableAdvisor

local ipairs, max, floor = ipairs, math.max, math.floor

local FOOD_BUFF_KEYWORDS = { "进食充分", "Well Fed", "饱腹", "烹饪" }
local ELIXIR_BUFF_KEYWORDS = { "药剂", "Elixir", "巨人之力", "猫鼬", "强效奥法", "强效敏捷", "坚韧", "魔血" }

local function hasBuffMatching(buffs, keywords)
	for _, b in ipairs(buffs or {}) do
		local nm = b.name or ""
		for _, kw in ipairs(keywords) do
			if nm:find(kw, 1, true) then return true, nm end
		end
	end
	return false, nil
end

local function computeCraftCost(mats, yield, priceFn)
	if type(mats) ~= "table" or #mats == 0 then return nil end
	local total = 0
	for _, pair in ipairs(mats) do
		local p = priceFn(pair[1])
		if not (p and p > 0) then return nil end
		total = total + p * pair[2]
	end
	return floor(total / max(1, yield or 1) + 0.5)
end

local function roleMatches(entryRole, specRole)
	if entryRole == specRole then return 3 end
	if entryRole == "all" then return 1 end
	if (specRole == "melee" and entryRole == "agility") or (specRole == "agility" and entryRole == "melee") then
		return 2
	end
	if (specRole == "healer" and entryRole == "caster") or (specRole == "caster" and entryRole == "healer") then
		return 2
	end
	return 0
end

local function pickBestFood(foods, level, specRole, cookRank)
	local best, bestScore = nil, -1
	for _, fd in ipairs(foods or {}) do
		if fd.reqLv <= level then
			local rm = roleMatches(fd.role, specRole)
			if rm > 0 then
				-- Favor closest level bracket + role match + craftability when player has Cooking trained
				local craftBonus = (cookRank and cookRank > 0 and (fd.reqSkill or 1) <= cookRank) and 28 or 0
				local lvScore = fd.reqLv * 2.0 + rm * 18 + (fd.reqSkill or 0) * 0.06 + craftBonus
				if lvScore > bestScore then
					bestScore = lvScore
					best = fd
				end
			end
		end
	end
	return best
end

local function pickBestCombat(combatList, kind, level, specRole)
	local best, bestScore = nil, -1
	for _, cb in ipairs(combatList or {}) do
		if cb.kind == kind and cb.reqLv <= level then
			local rm = roleMatches(cb.role, specRole)
			if rm > 0 then
				local sc = cb.reqLv * 2.5 + rm * 20
				if sc > bestScore then
					bestScore = sc
					best = cb
				end
			end
		end
	end
	return best
end

function ConsumableAdvisor.Audit(snapshot, opts)
	local DB = ns.Consumables
	if not DB then return { items = {}, missingBuffCount = 0 } end

	local C = ns.Compat
	local level = snapshot.level or 1
	local spec = snapshot.spec
	local specRole = (spec and spec.role) or "melee"
	local profs = snapshot.professions or {}

	local buffs = (opts and opts.buffs) or (C.GetPlayerBuffs and C.GetPlayerBuffs()) or {}
	local hasMH, hasOH
	if opts and opts.weaponEnch ~= nil then
		hasMH, hasOH = opts.weaponEnch, false
	else
		hasMH, hasOH = C.HasWeaponTempEnchant()
	end
	local priceFn = (opts and opts.getPriceFn) or (ns.PriceEngine and ns.PriceEngine.GetUnitPrice) or function() return nil end
	local bagCountFn = (opts and opts.getBagCountFn) or function(iid)
		local inBag = C.GetItemCounts(iid, false)
		return inBag
	end

	local hasFoodBuff, foodBuffName = hasBuffMatching(buffs, FOOD_BUFF_KEYWORDS)
	local hasElixirBuff, elixirBuffName = hasBuffMatching(buffs, ELIXIR_BUFF_KEYWORDS)
	local hasWeapBuff = (hasMH == true) or (hasOH == true)

	local items = {}
	local missingBuffCount = 0

	-- 1. Cooking Food Audit (with Self-Cook vs AH Buy cost comparison)
	local cookRank = profs.cooking and profs.cooking.rank or 0
	local food = pickBestFood(DB.Foods, level, specRole, cookRank)
	if food then
		local inBag = bagCountFn(food.itemID)
		local ahUnit = priceFn(food.itemID)
		local cookUnit = computeCraftCost(food.mats, food.yield, priceFn)
		local canCook = cookRank >= (food.reqSkill or 1)

		local preferCraft = false
		local saveCopper = 0
		local costNote = ""
		if canCook and cookUnit and ahUnit then
			if cookUnit < ahUnit then
				preferCraft = true
				saveCopper = ahUnit - cookUnit
				costNote = string.format("自烹 %s vs AH %s（自烹省 %s）",
					C.FormatMoneyPlain(cookUnit), C.FormatMoneyPlain(ahUnit), C.FormatMoneyPlain(saveCopper))
			else
				preferCraft = false
				costNote = string.format("AH %s 更省（自烹需 %s）",
					C.FormatMoneyPlain(ahUnit), C.FormatMoneyPlain(cookUnit))
			end
		elseif canCook and cookUnit then
			preferCraft = true
			costNote = "自烹单份约 " .. C.FormatMoneyPlain(cookUnit)
		elseif ahUnit then
			costNote = "AH 单份约 " .. C.FormatMoneyPlain(ahUnit)
		else
			costNote = canCook and "已学会烹饪 · 可查看自烹原料" or "建议拍卖行备货 1 组"
		end

		if not hasFoodBuff then missingBuffCount = missingBuffCount + 1 end

		items[#items + 1] = {
			id = "food",
			category = "烹饪食物",
			itemID = food.itemID,
			spellID = food.spellID,
			name = food.name,
			effect = food.stat .. "（" .. tostring(food.reqLv) .. "级+）",
			buffActive = hasFoodBuff,
			buffName = foodBuffName,
			bagCount = inBag,
			status = hasFoodBuff and "ok" or (inBag > 0 and "eat" or "missing"),
			statusText = hasFoodBuff and "进食Buff生效" or (inBag > 0 and ("背包有 " .. inBag .. " 个 · 记得吃") or "缺Buff且缺货"),
			ahUnitPrice = ahUnit,
			craftUnitPrice = cookUnit,
			saveCopper = saveCopper,
			canCraft = canCook,
			preferCraft = preferCraft,
			profKey = "cooking",
			costNote = costNote,
			actionLabel = preferCraft and "自烹更省 · 打开烹饪" or "去拍卖行购买",
		}
	end

	-- 2. Battle Elixir Audit
	local elixir = pickBestCombat(DB.Combat, "elixir", level, specRole)
	if elixir then
		local inBag = bagCountFn(elixir.itemID)
		local ahUnit = priceFn(elixir.itemID)
		local craftUnit = computeCraftCost(elixir.mats, elixir.yield, priceFn)
		local alchRank = profs.alchemy and profs.alchemy.rank or 0
		local canCraft = (elixir.prof == "alchemy") and (alchRank >= (elixir.reqSkill or 1))
		local preferCraft = canCraft and craftUnit ~= nil and (not ahUnit or craftUnit < ahUnit)
		local saveCopper = (preferCraft and ahUnit and craftUnit) and (ahUnit - craftUnit) or 0

		local costNote = ahUnit and ("AH 单瓶约 " .. C.FormatMoneyPlain(ahUnit)) or "战斗/副本常备药剂"
		if preferCraft and saveCopper > 0 then
			costNote = string.format("炼金自制省 %s（AH %s）", C.FormatMoneyPlain(saveCopper), C.FormatMoneyPlain(ahUnit))
		end

		if not hasElixirBuff then missingBuffCount = missingBuffCount + 1 end

		items[#items + 1] = {
			id = "elixir",
			category = "战斗药剂",
			itemID = elixir.itemID,
			spellID = elixir.spellID,
			name = elixir.name,
			effect = elixir.desc,
			buffActive = hasElixirBuff,
			buffName = elixirBuffName,
			bagCount = inBag,
			status = hasElixirBuff and "ok" or (inBag > 0 and "eat" or "missing"),
			statusText = hasElixirBuff and "药剂生效中" or (inBag > 0 and ("背包 " .. inBag .. " 瓶") or "未携带"),
			ahUnitPrice = ahUnit,
			craftUnitPrice = craftUnit,
			saveCopper = saveCopper,
			canCraft = canCraft,
			preferCraft = preferCraft,
			profKey = elixir.prof,
			costNote = costNote,
			actionLabel = preferCraft and "自制更省 · 打开炼金" or "去拍卖行购买",
		}
	end

	-- 3. Temporary Weapon Enhancement (Sharpening Stone / Weightstone / Wizard Oil / Mana Oil)
	-- Skip for Hunters (ranged main DPS) and Feral Druids (feral form ignores weapon stones)
	if specRole ~= "agility" or snapshot.classFile == "ROGUE" then
		local weap = pickBestCombat(DB.Combat, "weapon", level, specRole)
		if weap then
			local inBag = bagCountFn(weap.itemID)
			local ahUnit = priceFn(weap.itemID)
			local craftUnit = computeCraftCost(weap.mats, weap.yield, priceFn)
			local profRank = (weap.prof and profs[weap.prof] and profs[weap.prof].rank) or 0
			local canCraft = (weap.prof ~= nil) and (profRank >= (weap.reqSkill or 1))
			local preferCraft = canCraft and craftUnit ~= nil and (not ahUnit or craftUnit < ahUnit)
			local saveCopper = (preferCraft and ahUnit and craftUnit) and (ahUnit - craftUnit) or 0

			if not hasWeapBuff then missingBuffCount = missingBuffCount + 1 end

			items[#items + 1] = {
				id = "weapon_oil",
				category = "武器临时增益",
				itemID = weap.itemID,
				spellID = weap.spellID,
				name = weap.name,
				effect = weap.desc,
				buffActive = hasWeapBuff,
				bagCount = inBag,
				status = hasWeapBuff and "ok" or (inBag > 0 and "eat" or "missing"),
				statusText = hasWeapBuff and "武器已涂抹" or (inBag > 0 and ("背包 " .. inBag .. " 个") or "未涂抹/缺货"),
				ahUnitPrice = ahUnit,
				craftUnitPrice = craftUnit,
				saveCopper = saveCopper,
				canCraft = canCraft,
				preferCraft = preferCraft,
				profKey = weap.prof,
				costNote = ahUnit and ("AH 单价约 " .. C.FormatMoneyPlain(ahUnit)) or "30分钟高性价比常驻输出提升",
				actionLabel = preferCraft and "自制更省 · 打开专业" or "去拍卖行购买",
			}
		end
	end

	return {
		items = items,
		hasFoodBuff = hasFoodBuff,
		hasElixirBuff = hasElixirBuff,
		hasWeaponBuff = hasWeapBuff,
		missingBuffCount = missingBuffCount,
	}
end
