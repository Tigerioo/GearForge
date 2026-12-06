-- GearForge Engine/ConsumableAdvisor.lua
-- Complete Food, Elixir/Flask, Weapon Oil/Stone & Scroll Auditor + Live AH Value Ranking Engine:
--   * Covers ALL beneficial foods, stackable buff drinks, combat elixirs/flasks, weapon oils/stones,
--     and stat scrolls usable at the character's current level that improve their spec's weighted stats.
--   * Optionally refines item stats & effect text from live Forever 1.60.1 tooltips (C_TooltipInfo.GetItemByID).
--   * Compares live AH unit price vs Self-Cook / Self-Craft reagent cost automatically.
--   * Computes Marginal Utility Cost-Effectiveness Score: valueScore = (powerScore ^ 1.6) / (costSilver + 1.5),
--     assigns S / A / B / C value grades, and supports sorting by Value (性价比), Power (最高提升), or Price (最便宜).
--   * Provides 1-click AH batch scanning for all beneficial consumables in a category.

local _, ns = ...

local ConsumableAdvisor = {}
ns.ConsumableAdvisor = ConsumableAdvisor

local ipairs, pairs, max, floor, sort = ipairs, pairs, math.max, math.floor, table.sort

local FOOD_BUFF_KEYWORDS = { "进食充分", "Well Fed", "饱腹", "烹饪" }
local ELIXIR_BUFF_KEYWORDS = { "药剂", "Elixir", "合剂", "Flask", "巨人之力", "猫鼬", "强效奥法", "强效敏捷", "坚韧", "魔血", "凶猛", "灰熊", "狡诈" }

local tooltipStatCache = {} -- [itemID] = { stats = {...}, desc = "..." } or false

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

---------------------------------------------------------------------------
-- Live WoW: Forever 1.60.1 Tooltip Stat Parser (cached per itemID)
---------------------------------------------------------------------------

local STAT_ORDER = {
	{ "str", "力量" }, { "agi", "敏捷" }, { "sta", "耐力" }, { "int", "智力" }, { "spi", "精神" },
	{ "ap", "攻强" }, { "rap", "远攻强" }, { "sp", "法伤" }, { "heal", "治疗" },
	{ "spFire", "火伤" }, { "spFrost", "冰伤" }, { "spShadow", "暗伤" }, { "spNature", "自然伤" }, { "spHoly", "神圣伤" },
	{ "crit", "暴击%" }, { "spellCrit", "法爆%" }, { "hit", "命中%" }, { "spellHit", "法命%" },
	{ "mpr", "5回蓝" }, { "hpr", "5回血" }, { "dmg", "武器伤害" }, { "haste", "攻速%" },
	{ "armor", "护甲" }, { "defense", "防御" }, { "hp", "生命" }, { "mana", "法力" },
}

local function formatStatsSummary(st)
	if type(st) ~= "table" then return "" end
	-- Compact all-stats shorthand if str == agi == sta == int == spi > 0
	if st.str and st.str > 0 and st.str == st.agi and st.str == st.sta and st.str == st.int and st.str == st.spi then
		return string.format("+%d 全属性", st.str)
	end
	local parts = {}
	for _, pair in ipairs(STAT_ORDER) do
		local v = st[pair[1]]
		if v and v > 0 then
			parts[#parts + 1] = string.format("+%d %s", v, pair[2])
			if #parts >= 3 then break end
		end
	end
	return table.concat(parts, " / ")
end

local function parseBuffLineToStats(line)
	if type(line) ~= "string" or line == "" then return nil end
	-- Skip pure out-of-combat eating/drinking HP/MP regen sentence ("在24秒内恢复总计...")
	local buffPart = line
	local wellFedPos = line:find("进食充分", 1, true)
	if wellFedPos then
		buffPart = line:sub(wellFedPos)
	elseif line:find("在", 1, true) and line:find("秒内恢复", 1, true) and not line:find("每5秒", 1, true) and not line:find("提高", 1, true) then
		return nil
	end
	if not (buffPart:find("提高", 1, true) or buffPart:find("增加", 1, true) or buffPart:find("每5秒", 1, true) or buffPart:find("每 5 秒", 1, true) or buffPart:find("+", 1, true)) then
		return nil
	end

	local norm = buffPart:gsub("点", ""):gsub("爆击", "暴击"):gsub("生命值", "生命"):gsub("法力值", "法力")
	local st = {}
	local any = false

	local function add(k, v)
		local n = tonumber(v)
		if n and n > 0 then
			st[k] = max(st[k] or 0, n)
			any = true
		end
	end

	local allS = norm:match("所有属性提高(%d+)") or norm:match("全属性提高(%d+)") or norm:match("%+(%d+)所有属性")
	if allS then
		local n = tonumber(allS)
		if n and n > 0 then
			st.str = n; st.agi = n; st.sta = n; st.int = n; st.spi = n; any = true
		end
	end

	-- "耐力和精神提高12" / "力量和耐力提高10"
	local staSpi = norm:match("耐力和精神提高(%d+)") or norm:match("精神和耐力提高(%d+)")
	if staSpi then add("sta", staSpi); add("spi", staSpi) end
	local intSpi = norm:match("智力和精神提高(%d+)") or norm:match("精神和智力提高(%d+)")
	if intSpi then add("int", intSpi); add("spi", intSpi) end
	local strSta = norm:match("力量和耐力提高(%d+)") or norm:match("耐力和力量提高(%d+)")
	if strSta then add("str", strSta); add("sta", strSta) end
	local agiSta = norm:match("敏捷和耐力提高(%d+)") or norm:match("耐力和敏捷提高(%d+)")
	if agiSta then add("agi", agiSta); add("sta", agiSta) end

	add("str", norm:match("力量提高(%d+)") or norm:match("使.-力量提高(%d+)") or norm:match("%+(%d+)%s*力量"))
	add("agi", norm:match("敏捷提高(%d+)") or norm:match("使.-敏捷提高(%d+)") or norm:match("%+(%d+)%s*敏捷"))
	add("sta", norm:match("耐力提高(%d+)") or norm:match("使.-耐力提高(%d+)") or norm:match("%+(%d+)%s*耐力"))
	add("int", norm:match("智力提高(%d+)") or norm:match("使.-智力提高(%d+)") or norm:match("%+(%d+)%s*智力"))
	add("spi", norm:match("精神提高(%d+)") or norm:match("使.-精神提高(%d+)") or norm:match("%+(%d+)%s*精神"))
	add("ap", norm:match("攻击强度提高(%d+)") or norm:match("攻强提高(%d+)") or norm:match("%+(%d+)%s*攻击强度"))
	add("sp", norm:match("法术伤害和治疗.-提高最多(%d+)") or norm:match("法术强度提高(%d+)") or norm:match("法术伤害.-提高(%d+)") or norm:match("%+(%d+)%s*法术"))
	add("heal", norm:match("治疗法术.-提高最多(%d+)") or norm:match("治疗效果提高(%d+)") or norm:match("法术治疗.-提高(%d+)"))
	add("spFire", norm:match("火焰法术.-提高最多(%d+)") or norm:match("火焰法术.-提高(%d+)"))
	add("spFrost", norm:match("冰霜法术.-提高最多(%d+)") or norm:match("冰霜法术.-提高(%d+)"))
	add("spShadow", norm:match("暗影法术.-提高最多(%d+)") or norm:match("暗影法术.-提高(%d+)"))
	add("spNature", norm:match("自然法术.-提高最多(%d+)") or norm:match("自然法术.-提高(%d+)"))
	add("spHoly", norm:match("神圣法术.-提高最多(%d+)") or norm:match("神圣法术.-提高(%d+)"))
	add("mpr", norm:match("每%s*5%s*秒恢复(%d+)法力"))
	add("hpr", norm:match("每%s*5%s*秒恢复(%d+)生命"))
	add("armor", norm:match("护甲提高(%d+)") or norm:match("护甲值提高(%d+)"))
	add("defense", norm:match("防御技能提高(%d+)") or norm:match("防御提高(%d+)"))
	add("hp", norm:match("生命上限提高(%d+)") or norm:match("最大生命提高(%d+)"))
	add("mana", norm:match("法力上限提高(%d+)") or norm:match("最大法力提高(%d+)"))

	local cPct = norm:match("暴击几率提高(%d+)%%") or norm:match("法术暴击.-提高(%d+)%%")
	if cPct then
		if norm:find("法术", 1, true) then add("spellCrit", cPct)
		else add("crit", cPct) end
	end
	local hPct = norm:match("命中几率提高(%d+)%%") or norm:match("法术命中.-提高(%d+)%%")
	if hPct then
		if norm:find("法术", 1, true) then add("spellHit", hPct)
		else add("hit", hPct) end
	end

	return any and st or nil
end

local function getLiveTooltipStats(itemID)
	local cached = tooltipStatCache[itemID]
	if cached ~= nil then return cached or nil end
	local CT = _G.C_TooltipInfo
	if not (CT and CT.GetItemByID) then return nil end

	local ok, data = pcall(CT.GetItemByID, itemID)
	if not (ok and type(data) == "table" and type(data.lines) == "table" and #data.lines > 0) then
		return nil -- item not yet cached by WoW client; try again next audit
	end

	local combined = {}
	local any = false
	for _, ln in ipairs(data.lines) do
		local txt = ln.leftText
		if type(txt) == "string" and (txt:find("使用", 1, true) or txt:find("进食充分", 1, true) or txt:find("提高", 1, true) or txt:find("每5秒", 1, true)) then
			local parsed = parseBuffLineToStats(txt)
			if parsed then
				for k, v in pairs(parsed) do
					combined[k] = max(combined[k] or 0, v)
					any = true
				end
			end
		end
	end

	if any then
		local res = { stats = combined, desc = formatStatsSummary(combined) }
		tooltipStatCache[itemID] = res
		return res
	end
	tooltipStatCache[itemID] = false
	return nil
end

---------------------------------------------------------------------------
-- Class / Spec-Aware Consumable Stat Power & Cost-Effectiveness Scoring
---------------------------------------------------------------------------

local function scoreConsumableStats(stats, spec, level)
	if type(stats) ~= "table" or not (spec and spec.w) then return 0 end
	local w = spec.w
	local role = spec.role or "melee"
	local score = 0

	for k, val in pairs(stats) do
		if type(val) == "number" and val > 0 then
			local wt = w[k]
			if not wt then
				if k == "hp" then
					wt = (w.sta or 1.0) * 0.09
				elseif k == "mana" then
					wt = (w.int or 0) * 0.065
				elseif k == "hpr" then
					-- Out-of-combat / leveling health regen has modest value, higher for solo leveling
					wt = (level and level < 55) and ((w.sta or 1.0) * 0.45) or ((w.sta or 1.0) * 0.15)
				elseif k == "haste" then
					wt = (role == "melee" or role == "agility" or role == "tank") and 16 or 0
				elseif k == "dmg" then
					wt = (role == "melee" or role == "tank") and 5.0 or 0
				elseif k == "spi" and (role == "melee" or role == "agility" or role == "tank") then
					-- Tiny spirit regen during leveling shouldn't make pure spirit food look like DPS food
					wt = 0
				end
			end
			if wt and wt > 0 then
				score = score + val * wt
			end
		end
	end

	return floor(score * 10 + 0.5) / 10
end

local function computeValueScore(powerScore, costCopper)
	if not (powerScore and powerScore > 0 and costCopper and costCopper > 0) then return nil end
	local costSilver = costCopper / 100
	-- Marginal utility formula: rewards meaningful stat gain (power^1.6) per unit cost,
	-- with +1.5s buff-slot floor so tiny Lv.1 +2 trash never outranks fair current-tier food.
	return (powerScore ^ 1.6) / (costSilver + 1.5)
end

local function assignGradesAndRank(list, sortMode)
	sortMode = sortMode or "value"

	-- First determine the best valueScore among priced items for relative S/A/B/C grading
	local maxVal = 0
	for _, it in ipairs(list) do
		if it.valueScore and it.valueScore > maxVal then
			maxVal = it.valueScore
		end
	end

	for _, it in ipairs(list) do
		if it.valueScore and maxVal > 0 then
			local ratio = it.valueScore / maxVal
			if ratio >= 0.72 then
				it.grade = "S"
			elseif ratio >= 0.42 then
				it.grade = "A"
			elseif ratio >= 0.18 then
				it.grade = "B"
			else
				it.grade = "C"
			end
		else
			it.grade = nil
		end
	end

	ConsumableAdvisor.SortEntries(list, sortMode)
	for i, it in ipairs(list) do
		it.rank = i
	end
end

function ConsumableAdvisor.SortEntries(list, sortMode)
	if type(list) ~= "table" then return list end
	sortMode = sortMode or "value"
	sort(list, function(a, b)
		if sortMode == "power" then
			if (a.powerScore or 0) ~= (b.powerScore or 0) then
				return (a.powerScore or 0) > (b.powerScore or 0)
			end
			if (a.effectivePrice or 9e9) ~= (b.effectivePrice or 9e9) then
				return (a.effectivePrice or 9e9) < (b.effectivePrice or 9e9)
			end
			return (a.itemID or 0) < (b.itemID or 0)
		elseif sortMode == "cheap" then
			local aHas = (a.effectivePrice and a.effectivePrice > 0) and 1 or 0
			local bHas = (b.effectivePrice and b.effectivePrice > 0) and 1 or 0
			if aHas ~= bHas then return aHas > bHas end
			if aHas == 1 and a.effectivePrice ~= b.effectivePrice then
				return a.effectivePrice < b.effectivePrice
			end
			if (a.powerScore or 0) ~= (b.powerScore or 0) then
				return (a.powerScore or 0) > (b.powerScore or 0)
			end
			return (a.itemID or 0) < (b.itemID or 0)
		else
			-- Default "value": priced items sorted by valueScore desc, then unpriced by powerScore desc, out-of-stock last
			local aTier = (a.valueScore and 2) or (a.isOutOfStock and 0 or 1)
			local bTier = (b.valueScore and 2) or (b.isOutOfStock and 0 or 1)
			if aTier ~= bTier then return aTier > bTier end
			if aTier == 2 and a.valueScore ~= b.valueScore then
				return a.valueScore > b.valueScore
			end
			if (a.powerScore or 0) ~= (b.powerScore or 0) then
				return (a.powerScore or 0) > (b.powerScore or 0)
			end
			return (a.itemID or 0) < (b.itemID or 0)
		end
	end)
	for i, it in ipairs(list) do
		it.rank = i
	end
	return list
end

local function buildFoodEntry(fd, ctx)
	local C = ns.Compat
	local live = getLiveTooltipStats(fd.itemID)
	local stats = (live and live.stats) or fd.stats
	local power = scoreConsumableStats(stats, ctx.spec, ctx.level)
	if power <= 0 then return nil end

	local inBag = ctx.bagCountFn(fd.itemID)
	local ahUnit = ctx.priceFn(fd.itemID)
	local isOut = (not ahUnit) and ctx.outOfStockFn(fd.itemID)
	local cookUnit = computeCraftCost(fd.mats, fd.yield, ctx.priceFn)
	local canCook = (fd.reqSkill and fd.reqSkill > 0) and (ctx.cookRank >= fd.reqSkill)

	local preferCraft = false
	local saveCopper = 0
	local effPrice = ahUnit
	local costNote = ""

	if canCook and cookUnit and ahUnit then
		if cookUnit < ahUnit then
			preferCraft = true
			saveCopper = ahUnit - cookUnit
			effPrice = cookUnit
			costNote = string.format("自烹 %s vs AH %s (自烹省 %s)",
				C.FormatMoneyPlain(cookUnit), C.FormatMoneyPlain(ahUnit), C.FormatMoneyPlain(saveCopper))
		else
			preferCraft = false
			effPrice = ahUnit
			costNote = string.format("AH %s 更省 (自烹需 %s)",
				C.FormatMoneyPlain(ahUnit), C.FormatMoneyPlain(cookUnit))
		end
	elseif canCook and cookUnit then
		preferCraft = true
		effPrice = cookUnit
		costNote = "自烹单份约 " .. C.FormatMoneyPlain(cookUnit)
	elseif ahUnit then
		effPrice = ahUnit
		costNote = "AH 单份 " .. C.FormatMoneyPlain(ahUnit)
	elseif isOut then
		costNote = "拍卖行当前无货"
	else
		costNote = canCook and "已学会烹饪 · 待扫价" or "待扫 AH 实时价格"
	end

	local effDesc = (live and live.desc and live.desc ~= "") and live.desc or (fd.stat or "战斗增益")
	if fd.stack then
		effDesc = effDesc .. " (可叠加)"
	end

	local vScore = computeValueScore(power, effPrice)
	local active = (not fd.stack) and ctx.hasFoodBuff

	return {
		id = "food",
		group = "food",
		category = fd.stack and "可叠加酒饮" or "烹饪食物",
		itemID = fd.itemID,
		spellID = fd.spellID,
		name = fd.name,
		reqLv = fd.reqLv or 1,
		effect = effDesc .. " (" .. tostring(fd.reqLv or 1) .. "级+)",
		shortEffect = effDesc,
		stats = stats,
		powerScore = power,
		valueScore = vScore,
		buffActive = active,
		buffName = ctx.foodBuffName,
		bagCount = inBag,
		status = active and "ok" or (inBag > 0 and "eat" or "missing"),
		statusText = active and "进食Buff生效" or (inBag > 0 and ("背包 " .. inBag .. " 个") or (ahUnit and ("AH " .. C.FormatMoneyPlain(ahUnit)) or (isOut and "无货" or "待扫价"))),
		ahUnitPrice = ahUnit,
		isOutOfStock = isOut,
		craftUnitPrice = cookUnit,
		effectivePrice = effPrice,
		saveCopper = saveCopper,
		canCraft = canCook,
		preferCraft = preferCraft,
		profKey = canCook and "cooking" or nil,
		costNote = costNote,
		actionLabel = preferCraft and "自烹更省 · 打开烹饪" or "去拍卖行购买",
		stack = fd.stack and true or false,
		forever = fd.forever and true or false,
		defaultBuyQty = 10,
	}
end

local function buildCombatEntry(cb, ctx)
	local C = ns.Compat
	-- Skip weapon stones/oils for Hunters (ranged main DPS) and Feral Druids (feral form ignores weapon stones)
	if cb.kind == "weapon" then
		if ctx.specRole == "agility" and ctx.classFile ~= "ROGUE" then return nil end
		if ctx.spec and ctx.spec.feralNoWeaponDps then return nil end
	end

	local live = getLiveTooltipStats(cb.itemID)
	local stats = (live and live.stats) or cb.stats
	local power = scoreConsumableStats(stats, ctx.spec, ctx.level)
	if power <= 0 then return nil end

	local inBag = ctx.bagCountFn(cb.itemID)
	local ahUnit = ctx.priceFn(cb.itemID)
	local isOut = (not ahUnit) and ctx.outOfStockFn(cb.itemID)
	local craftUnit = computeCraftCost(cb.mats, cb.yield, ctx.priceFn)
	local profRank = (cb.prof and ctx.profs[cb.prof] and ctx.profs[cb.prof].rank) or 0
	local canCraft = (cb.prof ~= nil) and (profRank >= (cb.reqSkill or 1))

	local preferCraft = false
	local saveCopper = 0
	local effPrice = ahUnit
	local costNote = ""

	if canCraft and craftUnit and ahUnit then
		if craftUnit < ahUnit then
			preferCraft = true
			saveCopper = ahUnit - craftUnit
			effPrice = craftUnit
			costNote = string.format("自制 %s vs AH %s (省 %s)",
				C.FormatMoneyPlain(craftUnit), C.FormatMoneyPlain(ahUnit), C.FormatMoneyPlain(saveCopper))
		else
			effPrice = ahUnit
			costNote = string.format("AH %s 更省 (自制需 %s)",
				C.FormatMoneyPlain(ahUnit), C.FormatMoneyPlain(craftUnit))
		end
	elseif canCraft and craftUnit then
		preferCraft = true
		effPrice = craftUnit
		costNote = "自制单份约 " .. C.FormatMoneyPlain(craftUnit)
	elseif ahUnit then
		effPrice = ahUnit
		costNote = "AH 单份 " .. C.FormatMoneyPlain(ahUnit)
	elseif isOut then
		costNote = "拍卖行当前无货"
	else
		costNote = "待扫 AH 实时价格"
	end

	local grp = (cb.kind == "elixir" or cb.kind == "flask") and "elixir" or "weapon"
	local catLabel = (cb.kind == "flask" and "合剂")
		or (cb.kind == "elixir" and "战斗药剂")
		or (cb.kind == "scroll" and "属性卷轴")
		or "武器增益"
	local active = (grp == "elixir" and ctx.hasElixirBuff) or (cb.kind == "weapon" and ctx.hasWeapBuff) or false
	local effDesc = (live and live.desc and live.desc ~= "") and live.desc or (cb.desc or "战斗增益")
	local vScore = computeValueScore(power, effPrice)

	return {
		id = (cb.kind == "weapon") and "weapon_oil" or cb.kind,
		group = grp,
		category = catLabel,
		itemID = cb.itemID,
		spellID = cb.spellID,
		name = cb.name,
		reqLv = cb.reqLv or 1,
		effect = effDesc .. " (" .. tostring(cb.reqLv or 1) .. "级+)",
		shortEffect = effDesc,
		stats = stats,
		powerScore = power,
		valueScore = vScore,
		buffActive = active,
		buffName = (grp == "elixir") and ctx.elixirBuffName or nil,
		bagCount = inBag,
		status = active and "ok" or (inBag > 0 and "eat" or "missing"),
		statusText = active and (grp == "elixir" and "药剂生效中" or "武器已涂抹")
			or (inBag > 0 and ("背包 " .. inBag .. " 个") or (ahUnit and ("AH " .. C.FormatMoneyPlain(ahUnit)) or (isOut and "无货" or "待扫价"))),
		ahUnitPrice = ahUnit,
		isOutOfStock = isOut,
		craftUnitPrice = craftUnit,
		effectivePrice = effPrice,
		saveCopper = saveCopper,
		canCraft = canCraft,
		preferCraft = preferCraft,
		profKey = canCraft and cb.prof or nil,
		costNote = costNote,
		actionLabel = preferCraft and "自制更省 · 打开专业" or "去拍卖行购买",
		forever = cb.forever and true or false,
		defaultBuyQty = (cb.kind == "flask") and 1 or 5,
	}
end

function ConsumableAdvisor.Audit(snapshot, opts)
	local DB = ns.Consumables
	if not DB then
		return {
			items = {}, foods = {}, elixirs = {}, weapons = {}, all = {},
			foodTotal = 0, foodPriced = 0, elixirTotal = 0, elixirPriced = 0,
			weaponTotal = 0, weaponPriced = 0, totalBeneficial = 0, totalPriced = 0,
			missingBuffCount = 0,
		}
	end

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
	local outOfStockFn = (opts and opts.isOutOfStockFn) or (ns.PriceEngine and ns.PriceEngine.IsOutOfStock) or function() return false end
	local bagCountFn = (opts and opts.getBagCountFn) or function(iid)
		return C.GetItemCounts(iid, false)
	end

	local hasFoodBuff, foodBuffName = hasBuffMatching(buffs, FOOD_BUFF_KEYWORDS)
	local hasElixirBuff, elixirBuffName = hasBuffMatching(buffs, ELIXIR_BUFF_KEYWORDS)
	local hasWeapBuff = (hasMH == true) or (hasOH == true)

	local ctx = {
		level = level,
		spec = spec,
		specRole = specRole,
		classFile = snapshot.classFile,
		profs = profs,
		cookRank = (profs.cooking and profs.cooking.rank) or 0,
		priceFn = priceFn,
		outOfStockFn = outOfStockFn,
		bagCountFn = bagCountFn,
		hasFoodBuff = hasFoodBuff,
		foodBuffName = foodBuffName,
		hasElixirBuff = hasElixirBuff,
		elixirBuffName = elixirBuffName,
		hasWeapBuff = hasWeapBuff,
	}

	-- 1. Evaluate ALL beneficial foods & stackable drinks usable at current level
	local foods = {}
	local foodPriced = 0
	for _, fd in ipairs(DB.Foods or {}) do
		if (fd.reqLv or 1) <= level then
			local ent = buildFoodEntry(fd, ctx)
			if ent then
				foods[#foods + 1] = ent
				if ent.effectivePrice and ent.effectivePrice > 0 then
					foodPriced = foodPriced + 1
				end
			end
		end
	end
	assignGradesAndRank(foods, "value")

	-- 2. Evaluate ALL beneficial Elixirs, Flasks, Weapon Oils/Stones & Stat Scrolls
	local elixirs = {}
	local weapons = {}
	local elixirPriced, weaponPriced = 0, 0
	for _, cb in ipairs(DB.Combat or {}) do
		if (cb.reqLv or 1) <= level then
			local ent = buildCombatEntry(cb, ctx)
			if ent then
				if ent.group == "elixir" then
					elixirs[#elixirs + 1] = ent
					if ent.effectivePrice and ent.effectivePrice > 0 then elixirPriced = elixirPriced + 1 end
				else
					weapons[#weapons + 1] = ent
					if ent.effectivePrice and ent.effectivePrice > 0 then weaponPriced = weaponPriced + 1 end
				end
			end
		end
	end
	assignGradesAndRank(elixirs, "value")
	assignGradesAndRank(weapons, "value")

	-- 3. Top summary picks (1 best Well Fed food, 1 best Elixir, 1 best Weapon stone/oil)
	local bestFood, bestElixir, bestWeapon = nil, elixirs[1], nil
	for _, f in ipairs(foods) do
		if not f.stack then bestFood = f; break end
	end
	bestFood = bestFood or foods[1]
	for _, w in ipairs(weapons) do
		if w.id == "weapon_oil" then bestWeapon = w; break end
	end
	bestWeapon = bestWeapon or weapons[1]

	local summaryItems = {}
	local missingBuffCount = 0
	if bestFood then
		summaryItems[#summaryItems + 1] = bestFood
		if not hasFoodBuff then missingBuffCount = missingBuffCount + 1 end
	end
	if bestElixir then
		summaryItems[#summaryItems + 1] = bestElixir
		if not hasElixirBuff then missingBuffCount = missingBuffCount + 1 end
	end
	if bestWeapon and bestWeapon.id == "weapon_oil" then
		summaryItems[#summaryItems + 1] = bestWeapon
		if not hasWeapBuff then missingBuffCount = missingBuffCount + 1 end
	end

	local allList = {}
	for _, it in ipairs(foods) do allList[#allList + 1] = it end
	for _, it in ipairs(elixirs) do allList[#allList + 1] = it end
	for _, it in ipairs(weapons) do allList[#allList + 1] = it end

	return {
		items = summaryItems,
		foods = foods,
		elixirs = elixirs,
		weapons = weapons,
		all = allList,
		bestFood = bestFood,
		bestElixir = bestElixir,
		bestWeapon = bestWeapon,
		foodTotal = #foods,
		foodPriced = foodPriced,
		elixirTotal = #elixirs,
		elixirPriced = elixirPriced,
		weaponTotal = #weapons,
		weaponPriced = weaponPriced,
		totalBeneficial = #allList,
		totalPriced = foodPriced + elixirPriced + weaponPriced,
		hasFoodBuff = hasFoodBuff,
		hasElixirBuff = hasElixirBuff,
		hasWeaponBuff = hasWeapBuff,
		missingBuffCount = missingBuffCount,
	}
end

-- Collect itemIDs ordered by highest stat power first for 1-click AH batch price scanning
function ConsumableAdvisor.GetScanItemIDs(categoryKey, report)
	local rep = report or (ns.UpgradeAggregator and ns.UpgradeAggregator.GetReport())
	local cons = rep and rep.consumables
	if not cons then return {} end

	local src
	if categoryKey == "food" then
		src = cons.foods or {}
	elseif categoryKey == "elixir" then
		src = cons.elixirs or {}
	elseif categoryKey == "weapon" then
		src = cons.weapons or {}
	else
		src = cons.all or {}
	end

	-- Copy & order by powerScore descending so the strongest beneficial items get priced first
	local ordered = {}
	for i = 1, #src do ordered[i] = src[i] end
	sort(ordered, function(a, b)
		if (a.powerScore or 0) ~= (b.powerScore or 0) then
			return (a.powerScore or 0) > (b.powerScore or 0)
		end
		return (a.itemID or 0) < (b.itemID or 0)
	end)

	local ids = {}
	local seen = {}
	for _, it in ipairs(ordered) do
		if it.itemID and not seen[it.itemID] then
			seen[it.itemID] = true
			ids[#ids + 1] = it.itemID
		end
	end
	return ids
end

function ConsumableAdvisor.StartScan(categoryKey)
	if not (ns.PriceEngine and ns.PriceEngine.StartBatchScan) then return false end
	local ids = ConsumableAdvisor.GetScanItemIDs(categoryKey)
	local labelMap = {
		food = "全部有益食物",
		elixir = "全部有益药剂/合剂",
		weapon = "武器油/磨刀石与卷轴",
		all = "全部有益食药",
	}
	return ns.PriceEngine.StartBatchScan(ids, labelMap[categoryKey or "food"] or "有益食药")
end
