#!/usr/bin/env luajit
-- GearForge offline data compiler #3: tools/build_camp_db.lua
-- Reads strictly read-only WoW: Forever 1.60.1 local truth tables:
--   * Polestar_Guides/Guides.lua (`forever/miscellaneous/cozy-sleeping-bag` & `forever/professions/camping`)
--   * Polestar_QuestDB/Quests.lua & Npcs.lua & Objects.lua (`Camping 101` quests 96047..98287)
--   * DungeonsForeverProf/Core/Data/Data_ProfRecipes.lua (camp item recipes, campfire kits & blueprints)
--   * Polestar_zhCN/Names.lua (100% zhCN item, quest, NPC & object names)
-- Generates:
--   * GearForge/Data/CampBuffs.lua

local ADDONS = os.getenv("GEARFORGE_SOURCE_ADDONS") or "/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns"
local OUT_DIR = (arg[0]:match("^(.*[/])") or "./") .. "../GearForge/Data"

local function sanitize(s)
	if type(s) ~= "string" then return "" end
	s = s:gsub("\226\136\146", "-")
	s = s:gsub("\226\150\190", "v")
	s = s:gsub("\226\150\182", ">")
	s = s:gsub("\226\156\147", "OK")
	s = s:gsub("\226\152\133", "*")
	s = s:gsub("\194\187", ">>")
	s = s:gsub("\226\134\146", "->")
	s = s:gsub("\226\128\147", "-")
	s = s:gsub("\226\151\139", "o")
	s = s:gsub("\226\151\143", "*")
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

-- 1. Load zhCN names
local names = { item = {}, quest = {}, npc = {}, object = {} }
do
	_G.Polestar = {
		Names = {
			AddChunk = function(locale, kind, _lo, _hi, text)
				if locale ~= "zhCN" or not names[kind] then return end
				local t = names[kind]
				for line in text:gmatch("[^\r\n]+") do
					local idS, nm = line:match("^(%d+)\t(.+)$")
					if idS and nm then
						t[tonumber(idS)] = sanitize(unescapePct(nm))
					end
				end
			end,
		},
	}
	dofile(ADDONS .. "/Polestar_zhCN/Names.lua")
end

-- 2. Load Npcs.lua & Objects.lua coordinates
local function loadPoints(relPath, kind)
	local out = {}
	_G.Polestar = {
		QuestDB = {
			AddChunk = function(k, _lo, _hi, text)
				if k ~= kind then return end
				for line in text:gmatch("[^\r\n]+") do
					local idS, rest = line:match("^(%d+)\t(.+)$")
					if idS and rest then
						local id = tonumber(idS)
						local cols = {}
						for part in (rest .. ";"):gmatch("(.-);") do
							cols[#cols + 1] = part
						end
						local nm = sanitize(unescapePct((cols[1] or ""):gsub("^'", "")))
						local bestMap, bestFrame, bestX, bestY = 0, -1, 0, 0
						local idx = 2
						while idx + 2 <= #cols do
							local mid = tonumber(cols[idx])
							local frm = tonumber(cols[idx + 1])
							local cnt = tonumber(cols[idx + 2])
							if not (mid and frm and cnt) then break end
							idx = idx + 3
							local fx, fy = tonumber(cols[idx]), tonumber(cols[idx + 1])
							idx = idx + cnt * 3
							if fx and fy and (bestMap == 0 or (frm == 1 and bestFrame ~= 1)) then
								bestMap, bestFrame, bestX, bestY = mid, frm, fx, fy
							end
						end
						out[id] = { name = nm, mapID = bestMap, x = bestX, y = bestY }
					end
				end
			end,
		},
	}
	dofile(ADDONS .. "/" .. relPath)
	return out
end

local npcs = loadPoints("Polestar_QuestDB/Npcs.lua", "npcs")
local objs = loadPoints("Polestar_QuestDB/Objects.lua", "objects")

-- 3. Parse Camping 101 quests from Polestar_QuestDB/Quests.lua
local camping101ByProf = {} -- [profKey] = { Alliance = { ... }, Horde = { ... }, Neutral = { ... } }
local PROF_FROM_TITLE = {
	["Alchemy"]        = "alchemy",
	["Blacksmithing"]  = "blacksmithing",
	["Enchanting"]     = "enchanting",
	["Engineering"]    = "engineering",
	["First Aid"]      = "firstaid",
	["Fishing"]        = "fishing",
	["Herbalism"]      = "herbalism",
	["Leatherworking"] = "leatherworking",
	["Mining"]         = "mining",
	["Skinning"]       = "skinning",
	["Tailoring"]      = "tailoring",
}

do
	_G.Polestar = {
		QuestDB = {
			AddChunk = function(k, _lo, _hi, text)
				if k ~= "quests" then return end
				for line in text:gmatch("[^\r\n]+") do
					local idS, rest = line:match("^(%d+)\t(.+)$")
					if idS and rest and rest:find("Camping 101", 1, true) then
						local qid = tonumber(idS)
						local cols = {}
						for part in (rest .. ";"):gmatch("(.-);") do
							cols[#cols + 1] = part
						end
						local rawTitle = unescapePct((cols[1] or ""):gsub("^'", ""))
						local profEn = rawTitle:match("Camping 101:%s*(.+)$")
						local profKey = profEn and PROF_FROM_TITLE[profEn]
						if profKey then
							local fac = tonumber(cols[6]) or 3
							local facKey = (fac == 1 and "Alliance") or (fac == 2 and "Horde") or "Neutral"
							local startField = (cols[7] or ""):gsub("^{", ""):gsub("}$", "")
							local startNpc = tonumber(startField:match("(%-?%d+)")) or 0
							local npcInfo = startNpc > 0 and npcs[startNpc] or nil
							if npcInfo and npcInfo.mapID > 0 then
								camping101ByProf[profKey] = camping101ByProf[profKey] or {}
								-- Prefer capital/starter continent classic zones over Zephras (2521) for general characters
								local existing = camping101ByProf[profKey][facKey]
								if not existing or (existing.mapID == 2521 and npcInfo.mapID ~= 2521) then
									camping101ByProf[profKey][facKey] = {
										questID = qid,
										name = names.quest[qid] or sanitize(rawTitle),
										npcID = startNpc,
										npcName = names.npc[startNpc] or npcInfo.name,
										mapID = npcInfo.mapID,
										x = npcInfo.x,
										y = npcInfo.y,
									}
								end
							end
						end
					end
				end
			end,
		},
	}
	dofile(ADDONS .. "/Polestar_QuestDB/Quests.lua")
end

-- 4. Parse Polestar_Guides/Guides.lua for Cozy Sleeping Bag exact step coordinates
local bagSteps = {}
do
	_G.Polestar = {
		RegisterGuide = function(g)
			if g.id ~= "forever/miscellaneous/cozy-sleeping-bag" then return end
			local fn = loadstring(g.stepsSrc)
			if not fn then return end
			local env = setmetatable({}, {
				__index = function()
					return setmetatable({}, { __index = function() return {} end })
				end,
			})
			setfenv(fn, env)
			local steps = fn()
			for _, st in ipairs(steps or {}) do
				for _, goal in ipairs(st.goals or {}) do
					if (goal.t == "accept" or goal.t == "turnin") and goal.quest and goal.map and goal.x and goal.y then
						bagSteps[goal.t .. ":" .. tostring(goal.quest)] = {
							questID = goal.quest,
							mapID = goal.map,
							x = math.floor(goal.x * 10 + 0.5) / 10,
							y = math.floor(goal.y * 10 + 0.5) / 10,
						}
					end
				end
			end
		end,
		RetireGuides = function() end,
	}
	pcall(dofile, ADDONS .. "/Polestar_Guides/Guides.lua")
end

-- 5. Read Campfire recipes & blueprint drop sources from Data_ProfRecipes.lua
_G.DF_NS = {}
dofile(ADDONS .. "/DungeonsForeverProf/Core/Data/Data_ProfRecipes.lua")
local DF = _G.DF_NS

local campRecipeByItem = {}
for _, pk in ipairs(DF.ProfRecipeKeys or {}) do
	local p = DF.ProfRecipes[pk]
	for _, r in ipairs((p and p.rows) or {}) do
		if r[4] == "Camp" and r[2] then
			local dropNote = ""
			if type(r[14]) == "table" and r[14].drops and #r[14].drops > 0 then
				local d = r[14].drops[1]
				dropNote = sanitize((d.zone or "") .. " " .. (d.npc or ""))
			end
			campRecipeByItem[r[2]] = {
				prof = pk,
				spellID = r[1],
				reqSkill = tonumber(r[7]) or 1,
				mats = r[12] or {},
				blueprint = (type(r[13]) == "table" and tonumber(r[13][1])) or 0,
				dropNote = dropNote,
			}
		end
	end
end

-- Build Sleeping Bag chain steps (Alliance starts at 79008 Westfall 1436, Horde starts at 79007 Barrens 1413)
local function bagCoord(key, fallbackObj, fallbackMap, fx, fy)
	local s = bagSteps[key]
	if s then return s.mapID, s.x, s.y end
	if fallbackObj and objs[fallbackObj] and objs[fallbackObj].mapID > 0 then
		return objs[fallbackObj].mapID, objs[fallbackObj].x, objs[fallbackObj].y
	end
	return fallbackMap, fx, fy
end

local a1Map, a1X, a1Y = bagCoord("accept:79008", 415107, 1436, 37.4, 50.8)
local h1Map, h1X, h1Y = bagCoord("accept:79007", 415106, 1413, 46.3, 73.9)
local s2Map, s2X, s2Y = bagCoord("turnin:79192", 424005, 1442, 40.7, 52.5)
local s3Map, s3X, s3Y = bagCoord("turnin:79980", 424012, 1442, 39.6, 49.9)
local s4Map, s4X, s4Y = bagCoord("turnin:79974", 424007, 1432, 49.4, 13.0)
local s5Map, s5X, s5Y = bagCoord("turnin:79975", 406918, 1417, 22.4, 24.2)

local SLEEPING_BAG_STEPS = {
	Alliance = {
		{ questID = 79008, title = names.quest[79008] or "……以及你找到的那张字条", mapID = a1Map, x = a1X, y = a1Y, note = "西部荒野废弃营地接第一步（14级起）" },
		{ questID = 79192, title = names.quest[79192] or "垫脚石", mapID = h1Map, x = h1X, y = h1Y, note = "前往南贫瘠之地孪生营地交接" },
		{ questID = 79980, title = names.quest[79980] or "攀登探索", mapID = s2Map, x = s2X, y = s2Y, note = "石爪山脉营地拾取线索" },
		{ questID = 79974, title = names.quest[79974] or "肮脏活计", mapID = s3Map, x = s3X, y = s3Y, note = "石爪山脉营地向北土堆交接" },
		{ questID = 79975, title = names.quest[79975] or "鹰拳塑像", mapID = s4Map, x = s4X, y = s4Y, note = "洛克莫丹大坝北侧壁架交接" },
		{ questID = 79976, title = names.quest[79976] or "必是此处", mapID = s5Map, x = s5X, y = s5Y, note = "阿拉希高地隐秘营地领取舒适的睡袋与12格旧工具箱" },
	},
	Horde = {
		{ questID = 79007, title = names.quest[79007] or "……以及你找到的那张字条", mapID = h1Map, x = h1X, y = h1Y, note = "南贫瘠之地废弃营地接第一步（14级起）" },
		{ questID = 79192, title = names.quest[79192] or "垫脚石", mapID = a1Map, x = a1X, y = a1Y, note = "前往西部荒野孪生营地交接" },
		{ questID = 79980, title = names.quest[79980] or "攀登探索", mapID = s2Map, x = s2X, y = s2Y, note = "石爪山脉营地拾取线索" },
		{ questID = 79974, title = names.quest[79974] or "肮脏活计", mapID = s3Map, x = s3X, y = s3Y, note = "石爪山脉营地向北土堆交接" },
		{ questID = 79975, title = names.quest[79975] or "鹰拳塑像", mapID = s4Map, x = s4X, y = s4Y, note = "洛克莫丹大坝北侧壁架交接" },
		{ questID = 79976, title = names.quest[79976] or "必是此处", mapID = s5Map, x = s5X, y = s5Y, note = "阿拉希高地隐秘营地领取舒适的睡袋与12格旧工具箱" },
	},
}

-- 10 Profession Camp Facilities (+ Camp Tent for Leatherworking)
local FACILITIES = {
	{ itemID = 279944, profKey = "blacksmithing", profName = "锻造",   spellID = 1230171, reqSkill = 20, effect = "营地物理伤害与武器保养增益" },
	{ itemID = 279956, profKey = "alchemy",       profName = "炼金术", spellID = 1230564, reqSkill = 20, effect = "营地法力回复与药剂协同增益" },
	{ itemID = 279962, profKey = "herbalism",     profName = "草药学", spellID = 1229515, reqSkill = 20, effect = "营地精神与自然恢复增益" },
	{ itemID = 279979, profKey = "skinning",      profName = "剥皮",   spellID = 1229517, reqSkill = 20, effect = "营地舒适度与休整加速增益" },
	{ itemID = 279972, profKey = "tailoring",     profName = "裁缝",   spellID = 1229504, reqSkill = 20, effect = "营地全队阵营鼓舞增益" },
	{ itemID = 279968, profKey = "firstaid",      profName = "急救",   spellID = 1230117, reqSkill = 20, effect = "营地生命回复与耐力增益" },
	{ itemID = 279976, profKey = "enchanting",    profName = "附魔",   spellID = 1230116, reqSkill = 20, effect = "营地法术与属性微幅增强" },
	{ itemID = 279960, profKey = "mining",        profName = "采矿",   spellID = 1230114, reqSkill = 20, effect = "营地护甲与采集耐久增益" },
	{ itemID = 279967, profKey = "fishing",       profName = "钓鱼",   spellID = 1229745, reqSkill = 20, effect = "营地烹饪与精神回复增益" },
	{ itemID = 279950, profKey = "engineering",   profName = "工程学", spellID = 1230656, reqSkill = 20, effect = "营地便携补给与属性增益" },
}

local function writeQuestRef(out, q)
	if not q then return "nil" end
	return string.format("{questID=%d,name=%s,npcID=%d,npcName=%s,mapID=%d,x=%.1f,y=%.1f}",
		q.questID, luaStr(q.name), q.npcID, luaStr(q.npcName), q.mapID, q.x, q.y)
end

local out = assert(io.open(OUT_DIR .. "/CampBuffs.lua", "w"))
out:write("-- Auto-generated by tools/build_camp_db.lua from WoW: Forever 1.60.1 local sources.\n\n")
out:write("local _, ns = ...\n")
out:write("local B = {}\n")
out:write("ns.CampBuffs = B\n\n")
out:write("B.BuffSpellID = 1229741\n")
out:write("B.BuffName = \"营地增益\"\n\n")

-- Sleeping Bag
out:write("B.SleepingBag = {\n")
out:write(string.format("\titemID = 211527,\n\tname = %s,\n", luaStr(names.item[211527] or "舒适的睡袋")))
out:write(string.format("\tbonusBagItemID = 221498,\n\tbonusBagName = %s,\n", luaStr(names.item[221498] or "旧工具箱")))
out:write("\tminLevel = 14,\n")
out:write("\tfinalQuestID = 79976,\n")
out:write("\tnote = \"无限服必做：+3% 经验叠加与双倍经验，同时白拿 12 格旧工具箱\",\n")
out:write("\tchains = {\n")
for _, fac in ipairs({ "Alliance", "Horde" }) do
	out:write("\t\t" .. fac .. " = {\n")
	for _, st in ipairs(SLEEPING_BAG_STEPS[fac]) do
		out:write(string.format("\t\t\t{questID=%d,title=%s,mapID=%d,x=%.1f,y=%.1f,note=%s},\n",
			st.questID, luaStr(st.title), st.mapID, st.x, st.y, luaStr(st.note)))
	end
	out:write("\t\t},\n")
end
out:write("\t},\n}\n\n")

-- Campfire Kits (3 tiers)
local r2 = campRecipeByItem[279961] or {}
local r3 = campRecipeByItem[279974] or {}
out:write("B.Campfires = {\n")
out:write(string.format(
	"\t{tier=1,itemID=279981,name=%s,spellID=1229737,reqLv=1,reqCooking=1,blueprintID=0,blueprintName=\"\",note=%s},\n",
	luaStr(names.item[279981] or "基础营火工具包"),
	luaStr("烹饪1级自动习得，1根普通木柴可制作，生火后坐1分钟获得1小时营地增益")
))
out:write(string.format(
	"\t{tier=2,itemID=279961,name=%s,spellID=1283400,reqLv=20,reqCooking=90,blueprintID=273087,blueprintName=%s,note=%s},\n",
	luaStr(names.item[279961] or "中级营火工具包"),
	luaStr(names.item[273087] or "蓝图：中级营火"),
	luaStr("需要烹饪90级与【蓝图：中级营火】（哀嚎洞穴等掉落或拍卖行购买），提升营地收益上限")
))
out:write(string.format(
	"\t{tier=3,itemID=279974,name=%s,spellID=1291341,reqLv=40,reqCooking=200,blueprintID=273101,blueprintName=%s,note=%s},\n",
	luaStr(names.item[279974] or "高级营火工具包"),
	luaStr(names.item[273101] or "蓝图：高级营火"),
	luaStr("需要烹饪200级与【蓝图：高级营火】（中后期副本/世界掉落或拍卖行购买），解锁最高阶营地加成")
))
out:write("}\n\n")

-- Tents
local lwQ = camping101ByProf.leatherworking or {}
out:write("B.Tents = {\n")
out:write(string.format(
	"\t{tier=1,itemID=279978,name=%s,profKey=\"leatherworking\",reqSkill=20,reqLv=6,note=%s,quests={Alliance=%s,Horde=%s,Neutral=%s}},\n",
	luaStr(names.item[279978] or "营地帐篷"),
	luaStr("制皮20级制作或拍卖行直购，放在营火旁可获得双倍休息经验与营地增益"),
	writeQuestRef(out, lwQ.Alliance), writeQuestRef(out, lwQ.Horde), writeQuestRef(out, lwQ.Neutral)
))
out:write(string.format(
	"\t{tier=2,itemID=288185,name=%s,profKey=\"leatherworking\",reqSkill=140,reqLv=25,note=%s},\n",
	luaStr(names.item[288185] or "冒险者帐篷"),
	luaStr("进阶帐篷，提供更强的营地休整效率，可通过拍卖行或制皮获取")
))
out:write("}\n\n")

-- 10 Profession Camp Facilities
out:write("B.Facilities = {\n")
for _, fac in ipairs(FACILITIES) do
	local qmap = camping101ByProf[fac.profKey] or {}
	local nm = names.item[fac.itemID] or ("营地设施 #" .. tostring(fac.itemID))
	out:write(string.format(
		"\t{itemID=%d,name=%s,profKey=%s,profName=%s,spellID=%d,reqSkill=%d,effect=%s,quests={Alliance=%s,Horde=%s,Neutral=%s}},\n",
		fac.itemID, luaStr(nm), luaStr(fac.profKey), luaStr(fac.profName),
		fac.spellID, fac.reqSkill, luaStr(fac.effect),
		writeQuestRef(out, qmap.Alliance), writeQuestRef(out, qmap.Horde), writeQuestRef(out, qmap.Neutral)
	))
end
out:write("}\n\n")

out:write(string.format(
	"B.Meta = { campfires = 3, tents = 2, facilities = %d, bagSteps = %d }\n",
	#FACILITIES, #SLEEPING_BAG_STEPS.Alliance
))
out:close()
print(string.format("[build_camp_db] Wrote CampBuffs.lua: sleeping bag (%d steps), 3 campfires, 2 tents, %d facilities",
	#SLEEPING_BAG_STEPS.Alliance, #FACILITIES))
