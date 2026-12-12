-- GearForge Engine/AHUpgradeScanner.lua
-- 3-Stage Smart BOE Upgrade Funnel & Wallet Budget Guard:
--   Stage 1 (Local <5ms): Filter ns.BOEByInv by class/armor/level (L-9..L, matching SlotCatalog!), gain >= 12%, up to 50 active searches
--   Stage 2 (Price): Zero-wait 12h cache / passive browse / external lookup, or throttled C_AuctionHouse scan when AH open
--   Stage 3 (Budget & Value): Wallet budget guard (20%/40%/80%), Quest-conflict anti-waste guard, S/A/B efficiency rank

local _, ns = ...

local AHUpgradeScanner = {}
ns.AHUpgradeScanner = AHUpgradeScanner

local ipairs, pairs, max, min, floor, log = ipairs, pairs, math.max, math.min, math.floor, math.log
local LOG10 = log(10)

local function log10(x)
	return log(max(1, x)) / LOG10
end

local lastFunnelIDs = {}

-- The active queue is bounded, but the local ranking uses every known quote.
-- Historical and third-party prices carry no evidence that an item is listed.
function AHUpgradeScanner.GetQuote(iid, priceFn, outOfStockFn, moneyKnown)
	local amount, source = priceFn(iid)
	if source == "unlisted" then return nil, source, true end
	if amount and amount > 0 then
		if moneyKnown ~= false and (source == "scan" or source == nil) then return amount, source, false end
		return nil, source, false, amount
	end
	return nil, source, outOfStockFn(iid) == true
end

function AHUpgradeScanner.FormatQuote(price, source, outOfStock, estimate)
	if price then return ns.Compat.FormatMoneyPlain(price) end
	if outOfStock then return "当前无货" end
	if estimate then
		local label = source == "stale" and "历史价" or (source == "scan" and "报价" or "参考价")
		return label .. ns.Compat.FormatMoneyPlain(estimate)
	end
	return "待扫价"
end

-- Stage 1 + 2 + 3 unified scan (purely deterministic, safe for unit tests)
function AHUpgradeScanner.Scan(snapshot, coveredSlots, opts)
	local boeByInv = ns.BOEByInv or {}
	local items = ns.Items or {}
	local level = snapshot.level or 1
	local money = (opts and opts.money) or snapshot.money
	local moneyKnown = (opts and opts.money ~= nil) or (money ~= nil and snapshot.moneyKnown ~= false)
	local budgetRatio = (opts and opts.budgetRatio) or (ns.GetBudgetRatio and ns.GetBudgetRatio()) or 0.40
	local maxBudget = floor((money or 0) * budgetRatio)
	local minGainPct = (opts and opts.minGainPct) or 12
	local maxFunnel = (opts and opts.maxFunnel) or 50
	local priceFn = (opts and opts.getPriceFn) or ns.PriceEngine.GetAHPrice or function() return nil end
	local outOfStockFn = (opts and opts.isOutOfStockFn) or (ns.PriceEngine and ns.PriceEngine.IsOutOfStock) or function() return false end

	local minReq = max(1, level - 9)
	local rawCandidates = {}

	for _inv, idList in pairs(boeByInv) do
		for _, iid in ipairs(idList) do
			local it = items[iid]
			if it and it.boe and it.req >= minReq and it.req <= level and it.ilvl <= level + 9 then
				local ev = ns.StatScorer.EvaluateCandidate(iid, it, snapshot)
				if ev and (ev.isEmptySlot or ev.gainPct >= minGainPct) then
					local qConflict = coveredSlots and coveredSlots[ev.slotID] or nil
					if qConflict and qConflict.gainPct < ev.gainPct * 0.75 then
						-- Free quest is noticeably weaker than this BOE -> not a full conflict
						qConflict = nil
					end
					local rankScore = ev.gainPct + (ev.isEmptySlot and 20 or 0) + (it.q or 2) * 2
					if qConflict then
						rankScore = rankScore * 0.35
					end
					rawCandidates[#rawCandidates + 1] = {
						kind = "ah",
						itemID = iid,
						itemName = it.name,
						quality = it.q or 2,
						ilvl = it.ilvl or 0,
						reqLv = it.req or 1,
						slotID = ev.slotID,
						slotName = ev.slotName,
						curItem = ev.curItem,
						curScore = ev.curScore,
						newScore = ev.newScore,
						delta = ev.delta,
						gainPct = ev.gainPct,
						isEmptySlot = ev.isEmptySlot,
						questConflict = qConflict,
						rawRank = rankScore,
						statsSummary = AHUpgradeScanner.FormatStatsBrief(it.s),
					}
				end
			end
		end
	end

	table.sort(rawCandidates, function(a, b)
		if a.rawRank ~= b.rawRank then return a.rawRank > b.rawRank end
		if a.gainPct ~= b.gainPct then return a.gainPct > b.gainPct end
		if a.delta ~= b.delta then return a.delta > b.delta end
		return a.itemID < b.itemID
	end)

	-- Round-Robin by slot (Pass 1 = #1 best BOE of EVERY slot, Pass 2 = #2, Pass 3 = #3, Pass 4 = #4)
	-- so high-gain empty/neck/ring slots NEVER starve Head/Chest/Shoulder/Wrist slots out of the scan queue!
	local bySlot = {}
	local slotOrder = {}
	for _, c in ipairs(rawCandidates) do
		local bucket = bySlot[c.slotID]
		if not bucket then
			bucket = {}
			bySlot[c.slotID] = bucket
			slotOrder[#slotOrder + 1] = c.slotID
		end
		if #bucket < 4 then
			bucket[#bucket + 1] = c
		end
	end
	local funnel = {}
	lastFunnelIDs = {}
	for pass = 1, 4 do
		for _, sid in ipairs(slotOrder) do
			local c = bySlot[sid][pass]
			if c and #funnel < maxFunnel then
				funnel[#funnel + 1] = c
				lastFunnelIDs[#lastFunnelIDs + 1] = c.itemID
			end
		end
	end

	-- Stage 2 & 3: Price resolution, Wallet Budget Guard, and Value Efficiency Ranking
	local affordable = {}
	local unpriced = {}
	local overBudgetCount = 0
	local questSkippedCount = 0

	for _, c in ipairs(rawCandidates) do
		local priceCopper, priceSrc, isOut, estimate = AHUpgradeScanner.GetQuote(c.itemID, priceFn, outOfStockFn, moneyKnown)
		c.estimatePrice = estimate
		c.price = priceCopper
		c.priceSource = priceSrc

		if c.questConflict then
			c.conflictNote = string.format("该部位可免费拿任务装【%s】，无需破费", c.questConflict.itemName)
			questSkippedCount = questSkippedCount + 1
		end

		if priceCopper and priceCopper > 0 then
			local gold = priceCopper / 10000
			local valueScore = c.gainPct / log10(gold + 2)
			if c.questConflict then valueScore = valueScore * 0.40 end
			c.valueScore = floor(valueScore * 10 + 0.5) / 10
			if valueScore >= 36 then
				c.grade = "S"
			elseif valueScore >= 20 then
				c.grade = "A"
			else
				c.grade = "B"
			end

			if priceCopper > maxBudget then
				c.overBudget = true
				overBudgetCount = overBudgetCount + 1
			else
				c.overBudget = false
				affordable[#affordable + 1] = c
			end
		else
			c.grade = "?"
			c.valueScore = 0
			c.overBudget = false
			c.outOfStock = isOut
			unpriced[#unpriced + 1] = c
		end
	end

	table.sort(affordable, function(a, b)
		if a.valueScore ~= b.valueScore then return a.valueScore > b.valueScore end
		if a.gainPct ~= b.gainPct then return a.gainPct > b.gainPct end
		if a.delta ~= b.delta then return a.delta > b.delta end
		if a.price ~= b.price then return a.price < b.price end
		return a.itemID < b.itemID
	end)

	-- Keep best affordable per slot at top, plus remaining unpriced candidates so user knows what can be scanned
	return {
		totalCandidates = #rawCandidates,
		moneyKnown = moneyKnown,
		funnel = funnel,
		funnelIDs = lastFunnelIDs,
		affordable = affordable,
		unpriced = unpriced,
		pricedCount = #affordable + overBudgetCount,
		overBudgetCount = overBudgetCount,
		questSkippedCount = questSkippedCount,
		maxBudget = maxBudget,
		budgetRatio = budgetRatio,
		levelMin = minReq,
		levelMax = level,
	}
end

function AHUpgradeScanner.FormatStatsBrief(s)
	if type(s) ~= "table" then return "" end
	local parts = {}
	local order = {
		{ "str", "力" }, { "agi", "敏" }, { "sta", "耐" }, { "int", "智" }, { "spi", "精" },
		{ "ap", "攻强" }, { "sp", "法伤" }, { "heal", "治疗" }, { "crit", "暴" }, { "hit", "命" },
		{ "spellCrit", "法爆" }, { "spellHit", "法命" }, { "mpr", "5回" }, { "defense", "防" },
	}
	for _, pair in ipairs(order) do
		local v = s[pair[1]]
		if v and v > 0 then
			parts[#parts + 1] = string.format("%s+%s", pair[2], tostring(v))
			if #parts >= 3 then break end
		end
	end
	if #parts == 0 and s.dmin and s.dmax and s.spd and s.spd > 0 then
		local dps = ((s.dmin + s.dmax) * 0.5) / (s.spd / 1000)
		parts[#parts + 1] = string.format("%.1f 秒伤", dps)
	end
	return table.concat(parts, " ")
end

function AHUpgradeScanner.StartFullGearScan()
	if not ns.PriceEngine then return false end
	local rep = ns.UpgradeAggregator and ns.UpgradeAggregator.GetReport()
	local fallbackIDs = (rep and rep.ah and rep.ah.funnelIDs) or lastFunnelIDs
	local weaponCls = (_G.Enum and _G.Enum.ItemClass and _G.Enum.ItemClass.Weapon) or 2
	local armorCls  = (_G.Enum and _G.Enum.ItemClass and _G.Enum.ItemClass.Armor)  or 4
	if ns.PriceEngine.StartBrowseCategoryScan then
		return ns.PriceEngine.StartBrowseCategoryScan({
			{ classID = weaponCls, label = "全部武器" },
			{ classID = armorCls,  label = "全部护甲" },
		}, "全拍卖行武器+护甲", { fallbackIDs = fallbackIDs })
	end
	if not fallbackIDs or #fallbackIDs == 0 then
		ns.Print("当前等级段暂无值得扫价的装绑候选项。")
		return false
	end
	return ns.PriceEngine.StartBatchScan(fallbackIDs, "当前等级精选装绑")
end

function AHUpgradeScanner.StartWeaponsScan()
	if not ns.PriceEngine then return false end
	local rep = ns.UpgradeAggregator and ns.UpgradeAggregator.GetReport()
	local fallbackIDs = (rep and rep.ah and rep.ah.funnelIDs) or lastFunnelIDs
	local weaponCls = (_G.Enum and _G.Enum.ItemClass and _G.Enum.ItemClass.Weapon) or 2
	if ns.PriceEngine.StartBrowseCategoryScan then
		return ns.PriceEngine.StartBrowseCategoryScan({
			{ classID = weaponCls, label = "全部武器" },
		}, "全拍卖行武器", { fallbackIDs = fallbackIDs })
	end
	return AHUpgradeScanner.StartFullGearScan()
end

function AHUpgradeScanner.StartScan()
	return AHUpgradeScanner.StartFullGearScan()
end

-- Scan all visible AH BOE candidates for a specific equipment slot (e.g. Head / Chest)
function AHUpgradeScanner.ScanSlotBOEs(slotID, includeUpcoming)
	if not (ns.PriceEngine and ns.PriceEngine.StartBatchScan and ns.SlotCatalog and ns.SlotCatalog.GetSlotCandidates) then
		return false
	end
	local rep = ns.UpgradeAggregator and ns.UpgradeAggregator.GetReport()
	local cat = ns.SlotCatalog.GetSlotCandidates(slotID, rep, {
		sourceFilter = "ah",
		includeUpcoming = (includeUpcoming ~= false),
	})
	local ids = {}
	for _, c in ipairs((cat and cat.candidates) or {}) do
		if c.kind == "ah" and c.itemID then
			ids[#ids + 1] = c.itemID
		end
	end
	if #ids == 0 then
		ns.Print("该部位当前没有可扫描的拍卖行装绑候选项。")
		return false
	end
	return ns.PriceEngine.StartBatchScan(ids, (cat.slotName or "当前部位") .. "装绑")
end

---------------------------------------------------------------------------
-- Cross-Character Shared Watchlist (Bank Alt Proxy Scanning)
---------------------------------------------------------------------------

local WATCHLIST_TTL_SEC = 7 * 86400 -- Keep other chars' watchlists active for 7 days

function AHUpgradeScanner.SaveCharWatchlist(report)
	if not (report and report.snapshot) then return end
	local db = ns.GetDB and ns.GetDB()
	if not db then return end
	db.sharedWatchlist = db.sharedWatchlist or {}

	local myKey = ns.GetCharKey and ns.GetCharKey()
	if not myKey then return end

	local snap = report.snapshot
	local items = {}
	local seen = {}
	local boeCount, matCount = 0, 0

	local function push(iid, isBoe)
		if iid and not seen[iid] and #items < 64 then
			seen[iid] = true
			items[#items + 1] = iid
			if isBoe then boeCount = boeCount + 1 else matCount = matCount + 1 end
		end
	end

	-- 1. Current character's Top BOE funnel
	for _, iid in ipairs((report.ah and report.ah.funnelIDs) or {}) do
		push(iid, true)
	end
	-- 2. Missing enchant materials
	for _, e in ipairs((report.enchants and report.enchants.items) or {}) do
		if e.status == "missing" or e.status == "upgrade" then
			for _, m in ipairs(e.missingMats or {}) do
				push(m.itemID, false)
			end
		end
	end
	-- 3. Recommended food & combat supplies
	for _, cb in ipairs((report.consumables and report.consumables.items) or {}) do
		if cb.status ~= "ok" then
			push(cb.itemID, false)
		end
	end

	db.sharedWatchlist[myKey] = {
		name = snap.name or "角色",
		className = snap.className or "",
		level = snap.level or 1,
		specName = (snap.spec and snap.spec.name) or "",
		updatedAt = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0,
		items = items,
		boeCount = boeCount,
		matCount = matCount,
	}
end

-- Returns list of other characters' watchlists + merged deduplicated itemIDs
function AHUpgradeScanner.GetOtherCharsWatchlist()
	local db = ns.GetDB and ns.GetDB()
	local wl = db and db.sharedWatchlist
	if type(wl) ~= "table" then return {}, {} end

	local myKey = ns.GetCharKey and ns.GetCharKey()
	local now = (ns.Compat and ns.Compat.Now and ns.Compat.Now()) or 0
	local chars = {}
	local mergedIDs = {}
	local seen = {}

	for guid, rec in pairs(wl) do
		if guid ~= myKey and type(rec) == "table" and type(rec.items) == "table" and #rec.items > 0 then
			local age = (now > 0 and rec.updatedAt and rec.updatedAt > 0) and (now - rec.updatedAt) or 0
			if age <= WATCHLIST_TTL_SEC then
				chars[#chars + 1] = rec
				for _, iid in ipairs(rec.items) do
					if not seen[iid] then
						seen[iid] = true
						mergedIDs[#mergedIDs + 1] = iid
					end
				end
			end
		end
	end

	table.sort(chars, function(a, b)
		if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
		return (a.updatedAt or 0) > (b.updatedAt or 0)
	end)

	return chars, mergedIDs
end

function AHUpgradeScanner.StartSharedAltScan()
	if not (ns.PriceEngine and ns.PriceEngine.StartBatchScan) then return false end
	local chars, mergedIDs = AHUpgradeScanner.GetOtherCharsWatchlist()
	if #chars == 0 or #mergedIDs == 0 then
		ns.Print("暂未检测到其他角色的待扫清单（请先登录大号一次，插件会自动登记其装绑与材料清单）。")
		return false
	end
	local label
	if #chars == 1 then
		label = string.format("替 %s(Lv.%d) 代扫战备", chars[1].name, chars[1].level or 1)
	else
		label = string.format("替 %s 等 %d 名角色代扫战备", chars[1].name, #chars)
	end
	return ns.PriceEngine.StartBatchScan(mergedIDs, label, function(priced, total)
		ns.Print(string.format("跨角色代扫完成（%d/%d 项已写入账号共享物价缓存），切回大号即自动更新性价比！", priced, total))
	end)
end
