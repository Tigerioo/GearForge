#!/usr/bin/env luajit
-- GearForge offline helper: tools/export_codex.lua
-- Reads strictly read-only WoW: Forever 1.60.1 Polestar_Codex + DungeonsForeverPvP + DungeonsForeverFaction
-- and prints a compact JSON payload to stdout for tools/build_gear_db.py (zero temporary files).

local ADDONS = os.getenv("GEARFORGE_SOURCE_ADDONS")
if not ADDONS or ADDONS == "" then ADDONS = "/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns" end

-- Minimal JSON encoder (strings, numbers, booleans, arrays, objects)
local function jsonEscape(s)
	s = tostring(s or "")
	s = s:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n"):gsub("\r", "\\r"):gsub("\t", "\\t")
	s = s:gsub("[%z\1-\31]", function(c) return string.format("\\u%04x", string.byte(c)) end)
	return '"' .. s .. '"'
end

local function isArray(t)
	local n = 0
	for k in pairs(t) do
		if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then return false end
		if k > n then n = k end
	end
	return n == #t
end

local function toJSON(v)
	local tv = type(v)
	if v == nil then return "null"
	elseif tv == "boolean" then return v and "true" or "false"
	elseif tv == "number" then
		if v ~= v or v == math.huge or v == -math.huge then return "0" end
		return tostring(v)
	elseif tv == "string" then return jsonEscape(v)
	elseif tv == "table" then
		local parts = {}
		if isArray(v) then
			for i = 1, #v do parts[i] = toJSON(v[i]) end
			return "[" .. table.concat(parts, ",") .. "]"
		else
			local keys = {}
			for k in pairs(v) do keys[#keys + 1] = k end
			table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
			for _, k in ipairs(keys) do
				parts[#parts + 1] = jsonEscape(tostring(k)) .. ":" .. toJSON(v[k])
			end
			return "{" .. table.concat(parts, ",") .. "}"
		end
	end
	return "null"
end

-- 1. Load zhCN names from Polestar_zhCN
local zhNames = { item = {}, quest = {}, npc = {}, object = {}, zone = {}, faction = {} }
do
	_G.Polestar = {
		Names = {
			AddChunk = function(loc, kind, _, _, txt)
				if loc ~= "zhCN" or not zhNames[kind] then return end
				local b = zhNames[kind]
				for line in txt:gmatch("[^\r\n]+") do
					local idS, nm = line:match("^(%d+)\t(.+)$")
					if idS and nm then
						b[tonumber(idS)] = nm:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
					end
				end
			end,
		},
	}
	dofile(ADDONS .. "/Polestar_zhCN/Names.lua")
end

-- 2. Load DungeonsForeverPvP & DungeonsForeverFaction for exact Alliance/Horde PvP & Rep metadata
local pvpByItem = {}
local repByItem = {}
local factionInfo = {}
do
	_G.DF_NS = {}
	local pvpPath = ADDONS .. "/DungeonsForeverPvP/Core/Data/Data_PvPSets.lua"
	local f = io.open(pvpPath)
	if f then
		f:close()
		dofile(pvpPath)
		for _, setRec in ipairs((_G.DF_NS.PvPSetData and _G.DF_NS.PvPSetData.sets) or {}) do
			for tier, rankNum in pairs({ blue = 10, epic = 13 }) do
				local td = setRec[tier]
				if td then
					for sideKey, sideNum in pairs({ A = 1, H = 2 }) do
						for _, iid in ipairs(td[sideKey] or {}) do
							pvpByItem[iid] = { side = sideNum, rank = rankNum }
						end
					end
				end
			end
		end
	end

	_G.DF_NS = {}
	local facPath = ADDONS .. "/DungeonsForeverFaction/Core/Data/Data_Factions.lua"
	local ff = io.open(facPath)
	if ff then
		ff:close()
		dofile(facPath)
		local standMap = { neutral = 4, friendly = 5, honored = 6, revered = 7, exalted = 8 }
		for _, fac in ipairs(_G.DF_NS.FactionsData or {}) do
			local sideNum = (fac.side == "alliance" and 1) or (fac.side == "horde" and 2) or 3
			factionInfo[fac.id] = { name = fac.name, side = sideNum }
			if type(fac.rewards) == "table" then
				for stKey, idList in pairs(fac.rewards) do
					local stNum = standMap[stKey] or 5
					for _, iid in ipairs(idList or {}) do
						repByItem[iid] = { faction = fac.id, name = fac.name, standing = stNum, side = sideNum }
					end
				end
			end
		end
	end
end

-- 3. Load Polestar_Codex
local pns = { Compat = { GetItemName = function() return nil end, GetPlayerFaction = function() return "Alliance" end } }
_G.Polestar = pns
assert(loadfile(ADDONS .. "/Polestar/Lookup/Codex.lua"))("Polestar", pns)
local codexFiles = {
	"Meta.lua", "Items1.lua", "Items2.lua", "Items3.lua", "Items4.lua", "Items5.lua", "Items6.lua",
	"Quests1.lua", "Quests2.lua", "Instances1.lua", "Dungeons1.lua", "Zones1.lua",
	"Factions1.lua", "Npcs1.lua", "Npcs2.lua", "Npcs3.lua", "Objects1.lua",
}
for _, fn in ipairs(codexFiles) do
	dofile(ADDONS .. "/Polestar_Codex/" .. fn)
end
local C = pns.Codex

-- 4. Collect Instances & Boss->Item drop lookup directly from Dungeons1.lua (covers ALL 9 Forever custom dungeons & 7 raids!)
local instances = {}
local instKind = {}
local bossDropByItem = {} -- [itemID] = { inst = slug, kind = "dungeon"|"raid", boss = zhBossName }
C.Each("instance", function(k, enName)
	local inst = C.Instance(k)
	if not inst then return end
	instKind[k] = inst.kind
	local ent = inst.entrance
	instances[k] = {
		key = k,
		enName = enName,
		kind = inst.kind or "dungeon",
		minLv = inst.levels and inst.levels[1] or 0,
		maxLv = inst.levels and inst.levels[2] or 0,
		map = inst.map or 0,
		entMap = ent and ent.map or 0,
		entX = ent and ent.x or 0,
		entY = ent and ent.y or 0,
	}
	for _, b in ipairs(inst.bosses or {}) do
		local bName = (b.npc and zhNames.npc[b.npc]) or b.name or "首领"
		for _, iid in ipairs(b.items or {}) do
			if type(iid) == "number" and not bossDropByItem[iid] then
				bossDropByItem[iid] = { inst = k, kind = inst.kind or "dungeon", boss = bName }
			end
		end
	end
end)

-- 5. Collect ALL Quests (and backfill Alliance/Horde mirror pairs where one side has empty rewards!)
local quests = {}
local mirrorBuckets = {}
C.Each("quest", function(qid, enTitle)
	local q = C.Quest(qid)
	if not q then return end
	local side = (q.faction == "A" and 1) or (q.faction == "H" and 2) or 3
	local rec = {
		id = qid,
		enTitle = enTitle or q.title or "",
		lvl = q.level or 0,
		req = q.minLevel or 0,
		side = side,
		classes = q.classes or 0,
		zone = q.zone or 0,
		startNpcs = (q.start and q.start.npc) or {},
		startObjs = (q.start and q.start.object) or {},
		pre = q.pre or {},
		preAny = q.preAny or {},
		rewards = q.rewards or {},
		choices = q.choices or {},
		repFaction = q.repFaction or 0,
		repStanding = q.repStanding or 0,
		repeatable = q.repeatable and true or false,
		unseen = q.unseen and true or false,
	}
	quests[qid] = rec
	if (side == 1 or side == 2) and rec.enTitle ~= "" and rec.zone > 0 and rec.lvl > 0 then
		local mk = rec.enTitle .. "|" .. tostring(rec.lvl) .. "|" .. tostring(rec.zone)
		mirrorBuckets[mk] = mirrorBuckets[mk] or {}
		mirrorBuckets[mk][#mirrorBuckets[mk] + 1] = rec
	end
end)

-- Mirror backfill: if A & H share exact (title, lvl, zone) and one side lacks rewards/pre, copy from twin!
local titleByFactionZone = {}
for qid, q in pairs(quests) do
	if (q.side == 1 or q.side == 2) and q.enTitle ~= "" and q.zone > 0 then
		local k = q.enTitle .. "|" .. tostring(q.side) .. "|" .. tostring(q.zone)
		titleByFactionZone[k] = qid
	end
end
for _, pair in pairs(mirrorBuckets) do
	if #pair == 2 and pair[1].side ~= pair[2].side then
		local a, b = pair[1], pair[2]
		local ra = #a.rewards + #a.choices
		local rb = #b.rewards + #b.choices
		if (ra > 0 and rb == 0) or (rb > 0 and ra == 0) then
			local src = ra > 0 and a or b
			local dst = ra > 0 and b or a
			dst.rewards = src.rewards
			dst.choices = src.choices
			if #dst.pre == 0 and #src.pre > 0 then
				local mappedPre = {}
				for _, pqid in ipairs(src.pre) do
					local pq = quests[pqid]
					if pq and pq.enTitle ~= "" then
						local twinPre = titleByFactionZone[pq.enTitle .. "|" .. tostring(dst.side) .. "|" .. tostring(pq.zone)]
						if twinPre then mappedPre[#mappedPre + 1] = twinPre end
					end
				end
				if #mappedPre > 0 then dst.pre = mappedPre end
			end
		end
	end
end

-- 6. Collect NPC & Object coordinates referenced by quests or boss drops
local npcsOut = {}
local objsOut = {}
local function ensureNpc(nid)
	if not nid or nid <= 0 or npcsOut[nid] then return end
	local npc = C.Npc(nid)
	if not npc then return end
	local sp = npc.spawns and npc.spawns[1]
	npcsOut[nid] = {
		name = zhNames.npc[nid] or npc.name or "",
		enName = npc.name or "",
		faction = npc.faction or "",
		instance = npc.instance or "",
		boss = npc.boss and true or false,
		map = sp and sp.map or 0,
		x = sp and sp.x or 0,
		y = sp and sp.y or 0,
	}
end
local function ensureObj(oid)
	if not oid or oid <= 0 or objsOut[oid] then return end
	local obj = C.Object(oid)
	if not obj then return end
	local sp = obj.spawns and obj.spawns[1]
	objsOut[oid] = {
		name = zhNames.object[oid] or obj.name or "",
		map = sp and sp.map or 0,
		x = sp and sp.x or 0,
		y = sp and sp.y or 0,
	}
end

-- Collect the complete prerequisite graph. outQuests prevents re-expanding cycles.
local outQuests = {}
local needPre = {}
for qid, q in pairs(quests) do
	if (#q.rewards > 0 or #q.choices > 0) and not q.unseen then
		outQuests[tostring(qid)] = q
		for _, nid in ipairs(q.startNpcs) do ensureNpc(nid) end
		for _, oid in ipairs(q.startObjs) do ensureObj(oid) end
		for _, pq in ipairs(q.pre) do needPre[pq] = true end
		for _, pq in ipairs(q.preAny) do needPre[pq] = true end
	end
end
while next(needPre) do
	local nextPre = {}
	for pq in pairs(needPre) do
		if not outQuests[tostring(pq)] and quests[pq] then
			local q = quests[pq]
			outQuests[tostring(pq)] = q
			for _, nid in ipairs(q.startNpcs) do ensureNpc(nid) end
			for _, oid in ipairs(q.startObjs) do ensureObj(oid) end
			for _, p2 in ipairs(q.pre) do if not outQuests[tostring(p2)] then nextPre[p2] = true end end
			for _, p2 in ipairs(q.preAny) do if not outQuests[tostring(p2)] then nextPre[p2] = true end end
		end
	end
	needPre = nextPre
end

-- 7. Collect Item source truth table for EVERY equippable item in Polestar_ItemDB
local equipIDs = {}
local function scanEquipDB(path)
	local txt = io.open(path):read("*a")
	local pos = txt:find("DB.RegisterLeveling(", 1, true)
	if pos then txt = txt:sub(1, pos - 1) end
	for idS, raw in txt:gmatch('%[(%d+)%]="([^"]+)"') do
		local inv, _ilvl, _req, q = raw:match("^(%d+)%s+(%d+)%s+(%d+)%s+(%d+)")
		inv, q = tonumber(inv), tonumber(q)
		if inv and inv > 0 and q and q >= 2 and q <= 4 then
			equipIDs[tonumber(idS)] = true
		end
	end
end
scanEquipDB(ADDONS .. "/Polestar_ItemDB/Items.lua")
scanEquipDB(ADDONS .. "/Polestar_ItemDB/Forever.lua")

local itemsOut = {}
for iid in pairs(equipIDs) do
	local ci = C.Item(iid)
	local rec = {
		status = ci and ci.status or "",
		repFac = ci and ci.repFaction or 0,
		repSt = ci and ci.repStanding or 0,
		pvp = pvpByItem[iid] or nil,
		rep = repByItem[iid] or nil,
		world = false,
		craft = false,
		quest = false,
		vendor = false,
		dungInst = nil,
		dungBoss = nil,
		raidInst = nil,
		raidBoss = nil,
	}
	if ci and ci.sources then
		for _, s in ipairs(ci.sources) do
			if s.type == "world" then
				rec.world = true
			elseif s.type == "craft" then
				rec.craft = true
			elseif s.type == "quest" then
				rec.quest = true
			elseif s.type == "pvp" then
				local side = 3
				if s.npc then
					ensureNpc(s.npc)
					local nf = npcsOut[s.npc] and npcsOut[s.npc].faction
					if nf == "A" then side = 1 elseif nf == "H" then side = 2 end
				end
				if not rec.pvp then rec.pvp = { side = side, rank = s.rank or 0 } end
			elseif s.type == "rep" then
				local fid = s.faction or rec.repFac or 0
				local fi = factionInfo[fid]
				if not rec.rep and fid > 0 then
					rec.rep = {
						faction = fid,
						name = (fi and fi.name) or zhNames.faction[fid] or ("声望 #" .. tostring(fid)),
						standing = s.standing or rec.repSt or 5,
						side = (fi and fi.side) or 3,
					}
				end
			elseif s.type == "vendor" then
				rec.vendor = true
				if s.npc then
					ensureNpc(s.npc)
					local nf = npcsOut[s.npc] and npcsOut[s.npc].faction
					if rec.rep and rec.rep.side == 3 and (nf == "A" or nf == "H") then
						rec.rep.side = (nf == "A") and 1 or 2
					end
				end
			elseif s.type == "drop" then
				local ik = s.instance and instKind[s.instance] or nil
				if not ik and s.npc then
					ensureNpc(s.npc)
					local ni = npcsOut[s.npc] and npcsOut[s.npc].instance
					if ni and ni ~= "" and instKind[ni] then
						s.instance = ni
						ik = instKind[ni]
					end
				end
				if ik == "dungeon" and not rec.dungInst then
					rec.dungInst = s.instance
					if s.npc then
						ensureNpc(s.npc)
						rec.dungBoss = (npcsOut[s.npc] and npcsOut[s.npc].name ~= "" and npcsOut[s.npc].name) or "副本首领"
					else
						rec.dungBoss = "副本首领"
					end
				elseif ik == "raid" and not rec.raidInst then
					rec.raidInst = s.instance
					if s.npc then
						ensureNpc(s.npc)
						rec.raidBoss = (npcsOut[s.npc] and npcsOut[s.npc].name ~= "" and npcsOut[s.npc].name) or "团本首领"
					else
						rec.raidBoss = "团本首领"
					end
				end
			elseif s.type == "object" and s.instance then
				local ik = instKind[s.instance]
				if ik == "dungeon" and not rec.dungInst then
					rec.dungInst = s.instance
					rec.dungBoss = "副本宝箱"
				elseif ik == "raid" and not rec.raidInst then
					rec.raidInst = s.instance
					rec.raidBoss = "团本宝箱"
				end
			end
		end
	end
	-- Enrich from Dungeons1.lua boss loot table (guarantees 100% coverage of all 9 Forever custom dungeons & 7 raids!)
	local bd = bossDropByItem[iid]
	if bd then
		if bd.kind == "dungeon" and not rec.dungInst then
			rec.dungInst = bd.inst
			rec.dungBoss = bd.boss
		elseif bd.kind == "raid" and not rec.raidInst then
			rec.raidInst = bd.inst
			rec.raidBoss = bd.boss
		end
	end
	-- Attach top-level item repFaction if not yet attached via sources
	if not rec.rep and rec.repFac and rec.repFac > 0 then
		local fi = factionInfo[rec.repFac]
		rec.rep = {
			faction = rec.repFac,
			name = (fi and fi.name) or zhNames.faction[rec.repFac] or ("声望 #" .. tostring(rec.repFac)),
			standing = rec.repSt or 5,
			side = (fi and fi.side) or 3,
		}
	end
	itemsOut[tostring(iid)] = rec
end

-- Convert numeric keys for npcsOut/objsOut to strings for valid JSON
local npcsJson, objsJson = {}, {}
for k, v in pairs(npcsOut) do npcsJson[tostring(k)] = v end
for k, v in pairs(objsOut) do objsJson[tostring(k)] = v end

io.write(toJSON({
	instances = instances,
	quests = outQuests,
	items = itemsOut,
	npcs = npcsJson,
	objs = objsJson,
}))
