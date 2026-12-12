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

-- Classic 60 / WoW: Forever 1.60.1 Authoritative Independent Consumable Buff Stacking Channels
-- (Unlike TBC+, Classic 60 has NO 2-elixir Battle/Guardian cap: each channel below stacks simultaneously!)
local BUFF_SLOT_DEFS = {
	{
		key = "well_fed", short = "食物", name = "进食充分（食物位）", cat = "food",
		rule = "同时仅生效 1 种常规烹饪食物；可与朗姆酒、全部药剂、合剂、武器油和营火叠加。",
		keywords = { "进食充分", "Well Fed", "饱腹", "沙漠肉丸", "甜爪", "奇美拉", "神圣太阳果" },
	},
	{
		key = "alcohol", short = "酒饮", name = "可叠酒饮（朗姆/烈酒位）", cat = "food",
		rule = "60级独立酒类增益位！与进食充分食物、坚韧药剂、泰坦合剂完全叠加，同类朗姆酒/克雷格烈酒互斥。",
		keywords = { "朗姆酒", "戈多克绿酒", "克雷格", "Rumsey", "Grog", "Stout" },
	},
	{
		key = "flask", short = "合剂", name = "2小时合剂（合剂位）", cat = "elixir",
		rule = "独立合剂位，死亡不消失！与全部药剂、食物、酒饮、武器油同时叠加；各类合剂之间互斥。",
		keywords = { "合剂", "Flask", "泰坦", "超级能量", "精炼智慧", "多重抗性", "自然精准", "自然侵攻", "自然精确", "自然迅捷" },
	},
	{
		key = "zanza_blasted", short = "赞扎", name = "赞扎 / 诅咒之地（2小时独立位）", cat = "elixir",
		rule = "60级经典团本专属独立位！赞扎之魂（+50耐+50精）与诅咒之地药剂（+25力/敏/智/耐）同槽互斥，但与合剂、全部常规药剂和食物完全叠加（拾取绑定，非AH购买）。",
		keywords = { "赞扎", "肺片", "土狼兴奋", "厚甲蝎", "脑皮层", "砂囊", "Zanza", "R.O.I.D.S", "Lung Juice", "Scorpok", "Cerebral", "Gizzard" },
	},
	{
		key = "elixir_str", short = "力量", name = "力量药剂 / 魂能之力位", cat = "elixir",
		rule = "与敏捷/猫鼬、火酒/攻强、食物、合剂完全叠加；巨人/强效力量/凶猛/灰熊/蛮力/魂能之力/力量卷轴互相覆盖。",
		keywords = { "力量", "巨人", "增长药剂", "蛮力", "凶猛", "灰熊", "魂能之力", "Giants", "Strength", "Juju Power" },
	},
	{
		key = "elixir_agi", short = "敏捷", name = "敏捷 / 猫鼬药剂位", cat = "elixir",
		rule = "与力量药剂、冬泉火酒/攻强、食物、合剂完全叠加；猫鼬/强效敏捷/狡诈/敏捷卷轴互相覆盖。",
		keywords = { "猫鼬", "敏捷", "狡诈", "Mongoose", "Agility" },
	},
	{
		key = "elixir_ap", short = "攻强", name = "攻强 / 火酒 / 魂能之击位", cat = "food",
		rule = "近战必叠独立攻强位！与力量药剂和猫鼬药剂同时生效；冬泉火酒、提纯火酒、魂能之击互相覆盖。",
		keywords = { "火酒", "魂能之击", "威力药剂", "Firewater", "Juju Might" },
	},
	{
		key = "haste_juju", short = "攻速", name = "攻速爆发（魂能之速位）", cat = "food",
		rule = "独立物理攻速位，可与火酒/魂能之击、猫鼬、力量药剂同时叠加（短时爆发）。",
		keywords = { "魂能之速", "Juju Flurry" },
	},
	{
		key = "elixir_sp", short = "法伤", name = "通用法伤（奥法药剂位）", cat = "elixir",
		rule = "可与专系法伤药剂（暗影/火力/冰霜/自然）、超级能量合剂、法伤食物、巫师之油同时叠加！",
		keywords = { "奥法药剂", "奥术能量", "Arcane Elixir" },
	},
	{
		key = "elixir_school", short = "专系", name = "专系法伤药剂位", cat = "elixir",
		rule = "60级法系核心叠加机制：暗影之力/火力/冰霜之力/自然能量/神圣能量可与强效奥法药剂同时生效！",
		keywords = { "暗影之力", "火力", "冰霜之力", "自然能量", "神圣能量", "Shadow Power", "Firepower", "Frost Power" },
	},
	{
		key = "elixir_heal", short = "治疗", name = "治疗能量（牧师/恢复药剂位）", cat = "elixir",
		rule = "独立治疗效果药剂位，与魔血回蓝、智力、精神、治疗食物、卓越法力之油及合剂同时叠加。",
		keywords = { "牧师药剂", "邪恶恢复", "治疗能量" },
	},
	{
		key = "elixir_mpr", short = "回蓝", name = "回蓝药剂（魔血药剂位）", cat = "elixir",
		rule = "独立每5秒回蓝位，与奥法/治疗药剂、智力/精神药剂、鼠尾鱼/夜鳞鱼汤、法力之油全部叠加。",
		keywords = { "魔血", "Mageblood" },
	},
	{
		key = "elixir_int", short = "智力", name = "智力药剂 / 智力卷轴位", cat = "elixir",
		rule = "独立智力位，与奥法/专系法伤、魔血、合剂叠加；强效聪颖/夜枭/先知/智力卷轴互相覆盖。",
		keywords = { "聪颖", "智慧药剂", "智力", "先知药剂", "夜枭", "Intellect", "Sages" },
	},
	{
		key = "elixir_spi", short = "精神", name = "精神药剂 / 精神卷轴位", cat = "elixir",
		rule = "独立精神位（若已喝含精神的夜枭/先知药剂则无需重复）；可与魔血/治疗/食物同时叠加。",
		keywords = { "精神药剂", "精神卷轴", "Spirit" },
	},
	{
		key = "elixir_hp", short = "生命", name = "生命上限（坚韧/巨鲸药剂位）", cat = "elixir",
		rule = "独立生命上限位，与泰坦合剂、朗姆酒、耐力食物全部叠加！各档坚韧药剂之间互相覆盖。",
		keywords = { "坚韧", "巨鲸", "Fortitude" },
	},
	{
		key = "elixir_armor", short = "护甲", name = "护甲防御（防御药剂/保护卷轴位）", cat = "elixir",
		rule = "独立护甲防御位，与坚韧、巨魔之血、攻击药剂全部叠加；强效防御/密集阵/保护卷轴互相覆盖。",
		keywords = { "防御", "密集阵", "保护卷轴", "Defense", "Protection" },
	},
	{
		key = "elixir_hpr", short = "回血", name = "持续回血（巨魔之血药剂位）", cat = "elixir",
		rule = "独立每5秒回血位，与坚韧药剂、防御药剂及全部输出药剂完全叠加。",
		keywords = { "巨魔之血", "Troll's Blood" },
	},
	{
		key = "scroll_sta", short = "耐卷", name = "耐力卷轴位", cat = "weapon",
		rule = "单刷/无牧师时可与坚韧药剂、朗姆酒、食物叠加；团队中有牧师【真言术：韧】时会被覆盖。",
		keywords = { "耐力卷轴", "真言术：韧", "坚韧祷言", "Stamina", "Fortitude" },
	},
	{
		key = "elixir_arthas", short = "光环", name = "阿尔萨斯的礼物（独立光环位）", cat = "elixir",
		rule = "60级独立特殊药剂位，+10暗抗并附带近战反伤易伤光环，不与其他任何药剂冲突！",
		keywords = { "阿尔萨斯的礼物", "Gift of Arthas" },
	},
	{
		key = "weapon_mh", short = "武器", name = "武器临时增益（磨刀石/巫师油位）", cat = "weapon",
		rule = "涂抹在武器上的独立增益，不占 Buff 上限且与全部食药/合剂叠加（双持职业主副手可各涂 1 个！）。",
		keywords = {},
	},
	{
		key = "camp_buff", short = "营火", name = "无限服营火增益（1小时独立位）", cat = "camp",
		rule = "魔兽世界无限服专属 1 小时营地增益，免费获取且与以上全部食物、药剂、合剂、武器油同时叠加！",
		keywords = { "营火", "营地", "露营" },
		spellID = 1229741,
		itemID = 279981,
	},
}

local BUFF_SLOT_BY_KEY = {}
for idx, def in ipairs(BUFF_SLOT_DEFS) do
	def.order = idx
	BUFF_SLOT_BY_KEY[def.key] = def
end

local ALCOHOL_IDS = { [20709] = true, [21114] = true, [21151] = true, [18269] = true, [18284] = true }
local AP_STACK_IDS = { [12820] = true, [12460] = true }
local ZANZA_BLASTED_IDS = { [20079] = true, [20080] = true, [20081] = true, [8410] = true, [8411] = true, [8412] = true, [8423] = true, [8424] = true }

local function classifyBuffSlot(ent)
	local iid = ent.itemID
	local st = ent.stats or {}
	if ZANZA_BLASTED_IDS[iid] then return "zanza_blasted" end
	if ent.group == "food" then
		if ent.stack then
			if ALCOHOL_IDS[iid] then return "alcohol" end
			if AP_STACK_IDS[iid] then return "elixir_ap" end
			if iid == 12451 then return "elixir_str" end
			if iid == 12450 then return "haste_juju" end
			return "alcohol"
		end
		return "well_fed"
	end
	if ent.id == "flask" then return "flask" end
	if ent.id == "weapon_oil" then return "weapon_mh" end
	if ent.id == "scroll" then
		if (st.str or 0) > 0 then return "elixir_str" end
		if (st.agi or 0) > 0 then return "elixir_agi" end
		if (st.int or 0) > 0 then return "elixir_int" end
		if (st.spi or 0) > 0 then return "elixir_spi" end
		if (st.armor or 0) > 0 then return "elixir_armor" end
		if (st.sta or 0) > 0 then return "scroll_sta" end
		return "scroll_sta"
	end
	-- Combat elixirs
	if iid == 9088 then return "elixir_arthas" end
	if (st.spFire or 0) > 0 or (st.spFrost or 0) > 0 or (st.spShadow or 0) > 0 or (st.spNature or 0) > 0 or (st.spHoly or 0) > 0 then
		return "elixir_school"
	end
	if (st.sp or 0) > 0 then return "elixir_sp" end
	if (st.heal or 0) > 0 then return "elixir_heal" end
	if (st.str or 0) > 0 then return "elixir_str" end
	if (st.agi or 0) > 0 then return "elixir_agi" end
	if (st.ap or 0) > 0 then return "elixir_ap" end
	if (st.int or 0) > 0 then return "elixir_int" end
	if (st.mpr or 0) > 0 then return "elixir_mpr" end
	if (st.hp or 0) > 0 or ((st.sta or 0) > 0 and (st.spi or 0) > 0) then return "elixir_hp" end
	if (st.spi or 0) > 0 then return "elixir_spi" end
	if (st.armor or 0) > 0 or (st.defense or 0) > 0 then return "elixir_armor" end
	if (st.hpr or 0) > 0 then return "elixir_hpr" end
	return "elixir_hp"
end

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
	local enoughSkill = fd.reqSkill and fd.reqSkill > 0 and ctx.cookRank >= fd.reqSkill
	local learned = enoughSkill and ctx.recipeKnown(fd.spellID)
	local canCook = learned == true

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


	return {
		id = "food",
		group = "food",
		category = fd.stack and "可叠加酒饮" or "烹饪食物",
		itemID = fd.itemID,
		spellID = fd.spellID,
		auraID = fd.auraID,
		mats = fd.mats,
		recipePending = enoughSkill and learned == nil,
		name = fd.name,
		reqLv = fd.reqLv or 1,
		effect = effDesc .. " (" .. tostring(fd.reqLv or 1) .. "级+)",
		shortEffect = effDesc,
		stats = stats,
		powerScore = power,
		valueScore = vScore,
		bagCount = inBag,
		ahUnitPrice = ahUnit,
		isOutOfStock = isOut,
		craftUnitPrice = cookUnit,
		effectivePrice = effPrice,
		saveCopper = saveCopper,
		canCraft = canCook,
		preferCraft = preferCraft,
		profKey = canCook and "cooking" or nil,
		costNote = costNote .. (enoughSkill and learned == nil and " · 配方待核实" or ""),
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
	local enoughSkill = cb.prof ~= nil and profRank >= (cb.reqSkill or 1)
	local learned = enoughSkill and ctx.recipeKnown(cb.spellID)
	local canCraft = learned == true

	local preferCraft = false
	local saveCopper = 0
	local effPrice = ahUnit
	local costNote = ""

	if cb.bop then
		costNote = "拾取绑定 · 祖格赞扎/诅咒之地兑换"
	elseif canCraft and craftUnit and ahUnit then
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

	local effDesc = (live and live.desc and live.desc ~= "") and live.desc or (cb.desc or "战斗增益")
	local vScore = computeValueScore(power, effPrice)

	return {
		id = (cb.kind == "weapon") and "weapon_oil" or cb.kind,
		group = grp,
		category = catLabel,
		itemID = cb.itemID,
		spellID = cb.spellID,
		auraID = cb.auraID,
		mats = cb.mats,
		recipePending = enoughSkill and learned == nil,
		name = cb.name,
		reqLv = cb.reqLv or 1,
		effect = effDesc .. " (" .. tostring(cb.reqLv or 1) .. "级+)",
		shortEffect = effDesc,
		stats = stats,
		powerScore = power,
		valueScore = vScore,
		bagCount = inBag,
		ahUnitPrice = ahUnit,
		isOutOfStock = isOut,
		craftUnitPrice = craftUnit,
		effectivePrice = effPrice,
		saveCopper = saveCopper,
		canCraft = canCraft,
		preferCraft = preferCraft,
		profKey = canCraft and cb.prof or nil,
		costNote = costNote .. (enoughSkill and learned == nil and " · 配方待核实" or ""),
		actionLabel = preferCraft and "自制更省 · 打开专业" or "去拍卖行购买",
		forever = cb.forever and true or false,
		bop = cb.bop and true or false,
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

	local priceFn = (opts and opts.getPriceFn) or (ns.PriceEngine and ns.PriceEngine.GetUnitPrice) or function() return nil end
	local outOfStockFn = (opts and opts.isOutOfStockFn) or (ns.PriceEngine and ns.PriceEngine.IsOutOfStock) or function() return false end
	local bagCountFn = (opts and opts.getBagCountFn) or function(iid)
		return C.GetItemCounts(iid, false)
	end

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
		recipeKnown = (opts and opts.isRecipeKnownFn) or C.IsRecipeKnown,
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

	-- Summary rows describe the group. Keep item-level status independent.
	local summaryItems = {}
	local function addSummary(entry)
		if not entry then return end
		local copy = {}
		for k,v in pairs(entry) do copy[k] = v end
		summaryItems[#summaryItems + 1] = copy
	end
	addSummary(bestFood)
	addSummary(bestElixir)
	if bestWeapon and bestWeapon.id == "weapon_oil" then addSummary(bestWeapon) end

	local allList = {}
	for _, it in ipairs(foods) do
		it.buffSlot = classifyBuffSlot(it)
		allList[#allList + 1] = it
	end
	for _, it in ipairs(elixirs) do
		it.buffSlot = classifyBuffSlot(it)
		allList[#allList + 1] = it
	end
	for _, it in ipairs(weapons) do
		it.buffSlot = classifyBuffSlot(it)
		allList[#allList + 1] = it
	end

	-- 4. Build Classic 60 / Forever 1.60.1 Simultaneous Stackable Buff Loadout Simulator
	local function isSlotRelevantForSpec(sk)
		local w = (spec and spec.w) or {}
		if sk == "elixir_str" then return (w.str or 0) > 0 end
		if sk == "elixir_agi" then return (w.agi or 0) > 0 end
		if sk == "elixir_ap" or sk == "haste_juju" then
			return (w.ap or 0) > 0 or (w.str or 0) > 0 or (w.agi or 0) > 0
		end
		if sk == "elixir_sp" or sk == "elixir_school" then
			return specRole == "caster" or (w.sp or 0) >= 1.2
		end
		if sk == "elixir_heal" then
			return specRole == "healer" or (w.heal or 0) >= 1.2
		end
		if sk == "elixir_mpr" then
			return (w.mpr or 0) > 0 or specRole == "healer" or specRole == "caster"
		end
		if sk == "elixir_int" then return (w.int or 0) >= 0.7 end
		if sk == "elixir_spi" then return (w.spi or 0) >= 0.6 end
		if sk == "elixir_armor" then return specRole == "tank" or (w.armor or 0) >= 0.02 end
		if sk == "elixir_arthas" then return specRole == "tank" end
		return true
	end

	local bucketItems = {}
	for _, it in ipairs(allList) do
		local sk = it.buffSlot
		if sk and BUFF_SLOT_BY_KEY[sk] and isSlotRelevantForSpec(sk) then
			local b = bucketItems[sk]
			if not b then b = {}; bucketItems[sk] = b end
			b[#b + 1] = it
		end
	end

	local prof = ns.Weights and ns.Weights.GetProficiency and ns.Weights.GetProficiency(snapshot.classFile)
	local canDW = (prof and level >= (prof.dualWieldLv or 99)) and (specRole == "melee" or specRole == "agility")

	local loadoutSlots = {}
	local inBagSlotCount = 0
	for _, def in ipairs(BUFF_SLOT_DEFS) do
		if def.key == "camp_buff" then
			loadoutSlots[#loadoutSlots + 1] = {
				key = def.key,
				short = def.short,
				name = def.name,
				cat = def.cat,
				rule = def.rule,
				itemID = def.itemID,
				itemName = "营火增益（1小时）",
				effect = "无限服 1 小时营地全属性/经验增益",
				stats = {},
				bagCount = 0,
				effectivePrice = nil,
				isFree = true,
				alternatives = {},
			}
		else
			local list = bucketItems[def.key]
			if list and #list > 0 then
				-- Rank alternatives inside this stacking channel by max power first, then value/price
				sort(list, function(a, b)
					if (a.powerScore or 0) ~= (b.powerScore or 0) then
						return (a.powerScore or 0) > (b.powerScore or 0)
					end
					if (a.valueScore or 0) ~= (b.valueScore or 0) then
						return (a.valueScore or 0) > (b.valueScore or 0)
					end
					return (a.itemID or 0) < (b.itemID or 0)
				end)
				local best = list[1]
				-- Check if ANY item in this slot is already in bags
				local bagItem, bagCnt = nil, 0
				for _, alt in ipairs(list) do
					if (alt.bagCount or 0) > 0 then
						bagItem = alt
						bagCnt = alt.bagCount
						break
					end
				end

				if bagCnt > 0 then inBagSlotCount = inBagSlotCount + 1 end

				local alts = {}
				for i = 1, math.min(5, #list) do
					alts[i] = list[i]
				end

				loadoutSlots[#loadoutSlots + 1] = {
					key = def.key,
					short = def.short,
					name = def.name,
					cat = def.cat,
					rule = def.rule,
					item = best,
					itemID = best.itemID,
					itemName = best.name,
					effect = best.shortEffect or best.effect,
					stats = best.stats or {},
					bagCount = bagCnt,
					bagItemName = bagItem and bagItem.name or nil,
					effectivePrice = best.effectivePrice,
					grade = best.grade,
					isFree = best.bop and true or false,
					bop = best.bop and true or false,
					defaultBuyQty = best.defaultBuyQty or 5,
					alternatives = alts,
					altCount = #list,
					isDualWieldSlot = (def.key == "weapon_mh" and canDW) and true or false,
				}
			end
		end
	end

	local buffLoadout = {
		slots = loadoutSlots,
		maxCount = #loadoutSlots,
		activeCount = 0,
		inBagCount = inBagSlotCount,
		canDualWield = canDW and true or false,
		spec = spec,
	}

	local report = {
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
		buffLoadout = buffLoadout,
	}
	ConsumableAdvisor.RefreshBuffs(report, opts)
	return report
end

-- Only this pass depends on UNIT_AURA. Reuse the sorted candidates, bags and prices.
function ConsumableAdvisor.RefreshBuffs(report, opts)
	if not (report and report.buffLoadout) then return false end
	local C = ns.Compat
	local buffs = (opts and opts.buffs) or C.GetPlayerBuffs()
	local mh, oh
	if opts and opts.weaponEnch ~= nil then
		mh, oh = opts.weaponEnch, false
	else
		mh, oh = C.HasWeaponTempEnchant()
	end
	local activeNames, activeIDs, activeSlots = {}, {}, {}
	for _, b in ipairs(buffs) do
		if b.name and b.name ~= "" then activeNames[b.name] = true end
		if b.spellId and b.spellId > 0 then activeIDs[b.spellId] = b.name or "" end
	end
	local changed = false
	local function updateEntry(it, active, name)
		if it.buffActive == active and it.buffName == name then return end
		changed = true
		it.buffActive, it.buffName = active, name
		it.status = active and "ok" or (it.bagCount > 0 and "eat" or "missing")
		it.statusText = active and (name or "增益生效中")
			or (it.bagCount > 0 and ("背包 " .. it.bagCount .. " 个"))
			or (it.ahUnitPrice and ("AH " .. C.FormatMoneyPlain(it.ahUnitPrice)))
			or (it.isOutOfStock and "无货" or "待扫价")
	end

	-- spellID in the profession tables identifies a recipe, not the resulting aura.
	for _, it in ipairs(report.all) do
		local active = (it.auraID and activeIDs[it.auraID] ~= nil) or activeNames[it.name] == true
		updateEntry(it, active, active and it.name or nil)
		if active then activeSlots[it.buffSlot] = it.name end
	end
	local camp = activeIDs[1229741] ~= nil or C.HasAuraBySpellID(1229741)
	if opts and opts.campBuffActive ~= nil then camp = opts.campBuffActive end
	if camp then activeSlots.camp_buff = "营火增益" end
	if mh or oh then activeSlots.weapon_mh = mh and (oh and "主副手已涂抹" or "主手已涂抹") or "副手已涂抹" end
	local activeCount = 0
	for _, sl in ipairs(report.buffLoadout.slots) do
		local name = activeSlots[sl.key]
		if not name and sl.key ~= "camp_buff" then
			local _, matched = hasBuffMatching(buffs, BUFF_SLOT_BY_KEY[sl.key].keywords)
			name = matched
		end
		if sl.activeBuffName ~= name then changed = true end
		sl.activeBuffName, sl.active = name, name ~= nil
		sl.status = name and "active" or (sl.bagCount > 0 and "bag" or "missing")
		if name then activeCount = activeCount + 1 end
	end
	report.buffLoadout.activeCount = activeCount
	report.campBuffActive = camp
	local food, foodName = hasBuffMatching(buffs, FOOD_BUFF_KEYWORDS)
	local elixir, elixirName = hasBuffMatching(buffs, ELIXIR_BUFF_KEYWORDS)
	report.hasFoodBuff = food or activeSlots.well_fed ~= nil
	report.hasElixirBuff = elixir
	report.hasWeaponBuff = mh or oh
	report.missingBuffCount = 0
	for _, row in ipairs(report.items) do
		local name
		if row.group == "food" then name = foodName or activeSlots.well_fed
		elseif row.group == "elixir" then name = elixirName
		else name = activeSlots.weapon_mh end
		updateEntry(row, name ~= nil, name)
		if not name then report.missingBuffCount = report.missingBuffCount + 1 end
	end
	return changed
end

-- Aggregate combined stats, estimated gold cost, and missing shopping entries for the Simulated Buff Bar
function ConsumableAdvisor.SummarizeLoadout(loadout, disabledSlots)
	local slots = (loadout and loadout.slots) or {}
	disabledSlots = disabledSlots or {}

	local totalStats = {}
	local enabledCount, activeEnabled, totalCost, pricedSlots = 0, 0, 0, 0
	local missingEntries = {}

	for _, sl in ipairs(slots) do
		if not disabledSlots[sl.key] then
			enabledCount = enabledCount + 1
			if sl.active then activeEnabled = activeEnabled + 1 end
			for k, v in pairs(sl.stats or {}) do
				if type(v) == "number" and v > 0 then
					totalStats[k] = (totalStats[k] or 0) + v
				end
			end
			if sl.effectivePrice and sl.effectivePrice > 0 then
				totalCost = totalCost + sl.effectivePrice
				pricedSlots = pricedSlots + 1
			end
			if (not sl.isFree) and (not sl.active) and ((sl.bagCount or 0) == 0) and sl.itemID then
				missingEntries[#missingEntries + 1] = {
					itemID = sl.itemID,
					name = sl.itemName,
					qty = sl.defaultBuyQty or 5,
					kind = "food",
					slotName = sl.short,
					note = sl.name,
				}
			end
		end
	end

	-- Format rich compact total stats string (filtered to spec-relevant stats, with unambiguous units!)
	local SUM_STAT_ORDER = {
		{ "str", "力量" }, { "agi", "敏捷" }, { "ap", "攻强" }, { "dmg", "武伤" },
		{ "sp", "法伤" }, { "heal", "治疗" }, { "spShadow", "暗伤" }, { "spFire", "火伤" },
		{ "spFrost", "冰伤" }, { "spNature", "自然伤" }, { "spHoly", "神圣伤" },
		{ "crit", "%暴击" }, { "spellCrit", "%法爆" }, { "hit", "%命中" }, { "spellHit", "%法命" },
		{ "haste", "%攻速" }, { "int", "智力" }, { "spi", "精神" }, { "mpr", "回蓝/5s" },
		{ "sta", "耐力" }, { "hp", "生命" }, { "mana", "法力" }, { "armor", "护甲" },
		{ "defense", "防御" }, { "hpr", "回血/5s" },
	}
	local w = (loadout and loadout.spec and loadout.spec.w) or nil
	local role = (loadout and loadout.spec and loadout.spec.role) or "melee"
	local function statRelevant(k)
		if not w then return true end
		if w[k] and w[k] > 0 then return true end
		if k == "hp" or k == "hpr" then return true end
		if k == "mana" and (w.int or 0) > 0 then return true end
		if k == "haste" and (role == "melee" or role == "agility" or role == "tank") then return true end
		if k == "dmg" and (role == "melee" or role == "tank") then return true end
		return false
	end

	local parts = {}
	for _, pair in ipairs(SUM_STAT_ORDER) do
		local k = pair[1]
		local v = totalStats[k]
		if v and v > 0 and statRelevant(k) then
			parts[#parts + 1] = string.format("+%d%s", v, pair[2])
			if #parts >= 7 then break end
		end
	end

	return {
		enabledCount = enabledCount,
		maxCount = #slots,
		activeEnabled = activeEnabled,
		totalStats = totalStats,
		statsText = (#parts > 0) and table.concat(parts, " ") or "请至少勾选 1 个食药 BUFF 位查看总加成",
		totalCost = totalCost,
		pricedSlots = pricedSlots,
		missingEntries = missingEntries,
	}
end

-- Collect itemIDs ordered by highest stat power first for 1-click AH batch price scanning
-- Price finished goods first, then the ingredients needed for learned recipes.
local function scanIDs(items)
	local ids, seen = {}, {}
	local function add(id)
		if id and not seen[id] then
			seen[id] = true
			ids[#ids + 1] = id
		end
	end
	for _, it in ipairs(items) do if not it.bop then add(it.itemID) end end
	for _, it in ipairs(items) do
		if it.canCraft and not it.bop then
			for _, mat in ipairs(it.mats or {}) do add(mat[1]) end
		end
	end
	return ids
end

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

	return scanIDs(ordered)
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

-- Filter all current-level beneficial consumables belonging to a specific Simulated Buff Bar channel,
-- sorted from best down (default "power" = highest stat upgrade first, or "value" / "cheap").
function ConsumableAdvisor.GetBuffSlotItems(slotKey, report, sortMode)
	local rep = report or (ns.UpgradeAggregator and ns.UpgradeAggregator.GetReport())
	local cons = rep and rep.consumables
	if not (cons and slotKey) then return {}, nil end

	local slotMeta = nil
	for _, sl in ipairs((cons.buffLoadout and cons.buffLoadout.slots) or {}) do
		if sl.key == slotKey then slotMeta = sl; break end
	end

	local filtered = {}
	for _, it in ipairs(cons.all or {}) do
		if it.buffSlot == slotKey then
			filtered[#filtered + 1] = it
		end
	end
	ConsumableAdvisor.SortEntries(filtered, sortMode or "power")
	return filtered, slotMeta
end

function ConsumableAdvisor.StartScanBuffSlot(slotKey, report)
	if not (ns.PriceEngine and ns.PriceEngine.StartBatchScan) then return false end
	local list, slotMeta = ConsumableAdvisor.GetBuffSlotItems(slotKey, report, "power")
	local ids = scanIDs(list)
	if #ids == 0 then return false end
	return ns.PriceEngine.StartBatchScan(ids, (slotMeta and slotMeta.name) or "当前增益槽")
end
