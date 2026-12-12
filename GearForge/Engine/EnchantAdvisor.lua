-- GearForge Engine/EnchantAdvisor.lua
-- Full 10-slot Forever 1.60.1 Enchant Auditor (including Neck & Off-hand Held):
--   * Parses real enchantID from equipped itemLink ("item:%d+:(%d*)")
--   * Lifecycle Tier Matrix (Tier 0 Skip / Tier 1 Budget Leveling / Tier 2 Milestone Blue / Tier 3 Endgame)
--   * Never recommends expensive endgame enchants on short-lived leveling greens!
--   * Computes reagent costs, bag counts, and Self-Enchant vs Find-Enchanter shopping list.

local _, ns = ...

local EnchantAdvisor = {}
ns.EnchantAdvisor = EnchantAdvisor

local ipairs, floor = ipairs, math.floor

-- Ordered 10-slot scan map (maps equipped slotID to canonical enchant slot key)
local ENCHANT_SLOTS = {
	{ slotID = 16, defaultKey = "WEAPON",  label = "武器" },
	{ slotID = 17, defaultKey = "OFFHAND", label = "副手/盾牌" },
	{ slotID = 5,  defaultKey = "CHEST",   label = "胸甲" },
	{ slotID = 9,  defaultKey = "WRIST",   label = "护腕" },
	{ slotID = 10, defaultKey = "HANDS",   label = "手套" },
	{ slotID = 8,  defaultKey = "FEET",    label = "靴子" },
	{ slotID = 15, defaultKey = "BACK",    label = "披风" },
	{ slotID = 2,  defaultKey = "NECK",    label = "项链（无限服）" }, -- Forever 1.60.1 exclusive
}

local function resolveEnchantSlotKey(slotID, eqItem)
	if slotID == 16 then
		return (eqItem.inv == 17) and "TWOHAND" or "WEAPON"
	elseif slotID == 17 then
		if eqItem.inv == 14 or eqItem.sub == 6 then return "SHIELD" end
		if eqItem.inv == 23 then return "OFFHAND" end -- Forever 1.60.1 exclusive
		if eqItem.cls == 2 then return "WEAPON" end
		return nil
	elseif slotID == 2 then
		return "NECK" -- Forever 1.60.1 exclusive
	elseif slotID == 5 then
		return "CHEST"
	elseif slotID == 9 then
		return "WRIST"
	elseif slotID == 10 then
		return "HANDS"
	elseif slotID == 8 then
		return "FEET"
	elseif slotID == 15 then
		return "BACK"
	end
	return nil
end

-- Determine equipment lifecycle tier (0..3)
function EnchantAdvisor.ClassifyEquipmentTier(eqItem, playerLevel)
	if not eqItem then return 0, "空槽" end
	local q = eqItem.q or 1
	local ilvl = eqItem.ilvl or 0
	local lv = playerLevel or 1

	-- Tier 0: Grey/White trash, low-level character (<12), or severely outdated item
	if q < 2 or lv < 12 then
		return 0, "建议先换装备，暂不浪费附魔"
	end
	if ilvl > 0 and lv >= 18 and (lv - ilvl) >= 12 then
		return 0, "装等明显落后，建议先换装再附魔"
	end

	-- Tier 3: Endgame 58-60 pre-BiS / Raid gear
	if lv >= 58 and (q >= 4 or (q == 3 and (ilvl == 0 or ilvl >= 54))) then
		return 3, "满级毕业档"
	end

	-- Tier 2: Curated long-lived milestone or strong level-appropriate blue/epic
	local ms = ns.Milestones and ns.Milestones[eqItem.itemID]
	if ms and ms.keepUntil and (ms.keepUntil - lv) >= 6 then
		return 2, "长寿里程碑装备"
	end
	if q >= 4 or (q == 3 and lv >= 24 and (ilvl == 0 or ilvl >= lv - 2)) then
		return 2, "优质蓝装档"
	end

	-- Tier 1: Regular leveling transition gear
	return 1, "练级平价过渡"
end

local function computeMatsCost(mats, priceFn, countFn)
	local totalCopper, shortCopper = 0, 0
	local allPriced, shortagePriced = true, true
	local missing = {}
	local details = {}
	local matNames = ns.EnchantMatNames or {}

	for _, pair in ipairs(mats or {}) do
		local iid, need = pair[1], pair[2]
		local owned = countFn(iid)
		local miss = math.max(0, need - owned)
		local unitP = priceFn(iid)
		if unitP and unitP > 0 then
			totalCopper = totalCopper + unitP * need
			shortCopper = shortCopper + unitP * miss
		else
			allPriced = false
			if miss > 0 then shortagePriced = false end
		end
		local rec = {
			itemID = iid,
			name = matNames[iid] or (ns.Compat and ns.Compat.GetItemName(iid)) or ("材料 #" .. tostring(iid)),
			need = need,
			owned = owned,
			missing = miss,
			unitPrice = unitP,
		}
		details[#details + 1] = rec
		if miss > 0 then missing[#missing + 1] = rec end
	end

	return shortagePriced and shortCopper or nil, details, missing, allPriced and totalCopper or nil
end

function EnchantAdvisor.Audit(snapshot, opts)
	local bySlot = ns.EnchantsBySlot or {}
	local byEnchID = ns.EnchantsByEnchID or {}
	local C = ns.Compat
	local level = snapshot.level or 1
	local money = (opts and opts.money) or snapshot.money
	local moneyKnown = (opts and opts.money ~= nil) or (snapshot.moneyKnown ~= false and money ~= nil)
	local spec = snapshot.spec
	local profs = snapshot.professions or {}
	local enchSkill = profs.enchanting and profs.enchanting.rank or 0

	local priceFn = (opts and opts.getPriceFn) or (ns.PriceEngine and ns.PriceEngine.GetUnitPrice) or function() return nil end
	local countFn = (opts and opts.getItemCountFn) or function(iid)
		local _, total = C.GetItemCounts(iid, true)
		return total
	end

	local results = {}
	local missingCount = 0
	local readyCount = 0
	local tier1BudgetCap = moneyKnown and floor(money * 0.15) or nil

	for _, slotDef in ipairs(ENCHANT_SLOTS) do
		local eq = snapshot.slots and snapshot.slots[slotDef.slotID]
		if eq then
			local slotKey = resolveEnchantSlotKey(slotDef.slotID, eq)
			if slotKey and bySlot[slotKey] and #bySlot[slotKey] > 0 then
				local targetTier, tierLabel = EnchantAdvisor.ClassifyEquipmentTier(eq, level)
				local curEnchID = eq.enchantID or 0
				local curEnchRec = curEnchID > 0 and byEnchID[slotKey] and byEnchID[slotKey][curEnchID] or nil
				local isForeverSlot = (slotKey == "NECK" or slotKey == "OFFHAND")

				if curEnchID > 0 and not curEnchRec then
					results[#results + 1] = {
						slotID = slotDef.slotID, slotKey = slotKey, slotLabel = slotDef.label,
						itemID = eq.itemID, itemName = eq.name, quality = eq.q,
						status = "unknown", statusText = "已附魔，效果待核实",
						tier = targetTier, tierLabel = tierLabel, isForeverSlot = isForeverSlot,
						curEnchantID = curEnchID, curEnchantName = "已附魔 #" .. curEnchID,
						note = "附魔 #" .. curEnchID .. " 暂无法确认效果，请查看装备提示。",
					}
				elseif targetTier == 0 then
					results[#results + 1] = {
						slotID = slotDef.slotID,
						slotKey = slotKey,
						slotLabel = slotDef.label,
						itemID = eq.itemID,
						itemName = eq.name,
						quality = eq.q,
						status = "skip",
						statusText = "暂不附魔",
						tier = 0,
						tierLabel = tierLabel,
						curEnchantID = curEnchID,
						curEnchantName = curEnchRec and curEnchRec.shortName or (curEnchID > 0 and "已附魔" or "无附魔"),
						isForeverSlot = isForeverSlot,
						note = tierLabel,
					}
				else
					-- Pick best enchant in this slot matching <= targetTier (respecting 15% wallet guard for Tier 1)
					local best, bestCost, bestMats, bestMissing, fullCost
					local bestScore = -1
					for _, e in ipairs(bySlot[slotKey]) do
						if e.tier <= targetTier then
							local sc = ns.StatScorer.ScoreEnchant(e, spec)
							if sc > 0 then
								local cost, matsDet, missDet, total = computeMatsCost(e.mats, priceFn, countFn)
								local overCap = targetTier == 1 and cost ~= 0
									and (not tier1BudgetCap or not cost or cost > tier1BudgetCap)
								if not overCap then
									-- Gentle bonus for matching exact tier when score is close
									local effScore = sc + (e.tier == targetTier and 0.5 or 0)
									if effScore > bestScore or (effScore == bestScore and e.spellID < best.spellID) then
										best, bestScore, bestCost, bestMats, bestMissing, fullCost = e, effScore, cost, matsDet, missDet, total
									end
								end
							end
						end
					end

					if not best and targetTier == 1 then
						results[#results + 1] = {
							slotID = slotDef.slotID, slotKey = slotKey, slotLabel = slotDef.label,
							itemID = eq.itemID, itemName = eq.name, quality = eq.q, tier = targetTier,
							status = "skip", statusText = "暂缓附魔", isForeverSlot = isForeverSlot,
							curEnchantID = curEnchID, curEnchantName = curEnchRec and curEnchRec.shortName or "无附魔",
							note = "暂无可确认缺口花费在钱包 15% 以内的过渡附魔。",
						}
					end

					if best then
						local needsEnchant = (curEnchID == 0)
						local canUpgrade = (curEnchID > 0 and curEnchRec and curEnchRec.tier < targetTier and best.tier > curEnchRec.tier)
						local status = (needsEnchant and "missing") or (canUpgrade and "upgrade") or "ok"

						if status == "ok" then
							readyCount = readyCount + 1
						else
							missingCount = missingCount + 1
						end

						local qualified = enchSkill >= (best.reqSkill or 1)
						local known
						if qualified and C.IsRecipeKnown then known = C.IsRecipeKnown(best.spellID) end
						local canSelf = qualified and known == true
						local pending = qualified and known == nil
						local actionLabel = canSelf and "自己附魔" or (pending and "技能足够，配方待确认")
							or (#bestMissing > 0 and "去买材料" or "找附魔师代工")

						results[#results + 1] = {
							slotID = slotDef.slotID,
							slotKey = slotKey,
							slotLabel = slotDef.label,
							itemID = eq.itemID,
							itemName = eq.name,
							quality = eq.q,
							status = status,
							statusText = (status == "missing" and "缺附魔") or (status == "upgrade" and "可升级") or "已附魔",
							tier = targetTier,
							tierLabel = tierLabel,
							curEnchantID = curEnchID,
							curEnchantName = curEnchRec and curEnchRec.shortName or (curEnchID > 0 and ("已附魔 #" .. curEnchID) or "当前无附魔"),
							recommended = best,
							recName = best.name,
							recShort = best.shortName,
							recEffect = best.effect,
							recTier = best.tier,
							matCost = bestCost,
							fullMatCost = fullCost,
							recipePending = pending,
							mats = bestMats or {},
							missingMats = bestMissing or {},
							canSelfEnchant = canSelf,
							actionLabel = actionLabel,
							isForeverSlot = isForeverSlot,
							score = bestScore,
						}
					end
				end
			end
		end
	end

	-- Sort: missing first (higher tier & score first), then upgrade, then ok, then skip
	local rankOrder = { missing = 1, upgrade = 2, unknown = 3, ok = 4, skip = 5 }
	table.sort(results, function(a, b)
		local ra, rb = rankOrder[a.status] or 9, rankOrder[b.status] or 9
		if ra ~= rb then return ra < rb end
		if (a.tier or 0) ~= (b.tier or 0) then return (a.tier or 0) > (b.tier or 0) end
		return (a.score or 0) > (b.score or 0)
	end)

	return {
		items = results,
		missingCount = missingCount,
		readyCount = readyCount,
		totalAudited = #results,
	}
end
