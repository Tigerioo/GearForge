#!/usr/bin/env bash
set -euo pipefail

ROOT="/Users/tigerio/workspaces/wowaddons/GearForge"
ADDON="$ROOT/GearForge"

echo "==> 1. Checking GearForge.toc file references & Interface 16001..."
grep -q "^## Interface: 16001$" "$ADDON/GearForge.toc" || { echo "ERROR: Interface must be 16001"; exit 1; }
grep -q "^## SavedVariables: GearForgeDB$" "$ADDON/GearForge.toc" || { echo "ERROR: SavedVariables must be GearForgeDB"; exit 1; }
while IFS= read -r line; do
    line="${line//$'\r'/}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    rel="${line//\\//}"
    if [[ ! -f "$ADDON/$rel" ]]; then
        echo "ERROR: Missing file listed in GearForge.toc: $rel"
        exit 1
    fi
done < "$ADDON/GearForge.toc"
echo "    All TOC files exist and metadata verified."

echo "==> 2. LuaJIT (Lua 5.1) syntax verification across all .lua files..."
count=0
while IFS= read -r lua_file; do
    luajit -bl "$lua_file" > /dev/null
    count=$((count + 1))
done < <(find "$ADDON" -name "*.lua" | sort)
echo "    Syntax OK for $count Lua files."

echo "==> 3. Zero-Tofu Glyph Audit (no broken zhCN Unicode UI symbols)..."
python3 - <<'EOF'
import glob, sys
BAD = ["−", "▾", "▶", "✓", "★", "»", "→", "–", "○", "●"]
hits = []
for path in sorted(glob.glob("/Users/tigerio/workspaces/wowaddons/GearForge/GearForge/**/*.lua", recursive=True)):
    with open(path, encoding="utf-8") as f:
        for i, line in enumerate(f, 1):
            code = line.split("--", 1)[0]
            for ch in BAD:
                if ch in code:
                    hits.append((path, i, ch, code.strip()[:80]))
if hits:
    for h in hits:
        print(f"TOFU RISK {h[0]}:{h[1]} [{h[2]}] -> {h[3]}")
    sys.exit(1)
print("    Zero tofu glyphs found across all Lua files.")
EOF

echo "==> 4. Layout Anchor Conflict Audit (D-01 regression gate)..."
python3 - <<'EOF'
import glob, re, sys
bad = []
for path in sorted(glob.glob("/Users/tigerio/workspaces/wowaddons/GearForge/GearForge/**/*.lua", recursive=True)):
    with open(path, encoding="utf-8") as f:
        lines = f.readlines()
    for i in range(len(lines) - 1):
        a, b = lines[i], lines[i + 1]
        if 'SetPoint("TOPLEFT"' in a and '"BOTTOMLEFT"' in a and 'SetPoint("TOPRIGHT"' in b:
            m = re.search(r',\s*(-?\d+)\s*\)', b)
            if m and int(m.group(1)) <= -20:
                bad.append((path, i + 2, b.strip()))
if bad:
    for p, ln, txt in bad:
        print(f"ANCHOR CONFLICT {p}:{ln} -> {txt}")
    sys.exit(1)
print("    Zero conflicting TOPLEFT+TOPRIGHT vertical anchors.")
EOF

echo "==> 5. User Manual vs Code Parity Audit..."
python3 - <<'EOF'
import glob, re, sys
manual = open("/Users/tigerio/workspaces/wowaddons/GearForge/docs/USER_MANUAL.md", encoding="utf-8").read()
init_lua = open("/Users/tigerio/workspaces/wowaddons/GearForge/GearForge/Core/Init.lua", encoding="utf-8").read()
lua_all = "\n".join(open(p, encoding="utf-8").read() for p in sorted(glob.glob("/Users/tigerio/workspaces/wowaddons/GearForge/GearForge/**/*.lua", recursive=True)))
doc_cmds = sorted(set(re.findall(r"`/gf\s+([a-z]+)", manual)))
assert len(doc_cmds) >= 10, f"Expected >=10 /gf commands in manual, got {doc_cmds}"
missing = [c for c in doc_cmds if f'cmd == "{c}"' not in init_lua]
if missing:
    print(f"MANUAL-CODE MISMATCH: undocumented/unhandled /gf cmds: {missing}")
    sys.exit(1)
promised_labels = [
    "装备升级", "获取路线", "附魔体检", "食药增益", "露营睡袋", "购物清单",
    "做任务", "用钱买", "下副本", "按地区汇总", "一键全加清单",
    "打印接取坐标", "查看任务链", "查看入口坐标", "打印待购清单",
    "全身总览", "试穿", "5人本", "团本", "含+5级前瞻", "含团本/军衔",
    "全职业", "仅本职业", "仅看有提升", "清空", "返回孔位",
    "最值得去的 5 人本", "加入购物清单",
    "待机轻提示", "战备工坊 · 拍卖行助手", "装绑排行", "食药排行",
    "一键搜索下一待购", "一键购买", "扫描清单物价", "清空已购",
    "无限服露营 / 睡袋 / 营火体检", "自己附魔", "去买材料",
    "自烹更省 · 打开烹饪", "去拍卖行购买", "排序:性价比",
    "模拟可叠 BUFF 栏", "一键补缺入清单", "满Buff总加成",
    "BiS清单", "全套3D试穿", "仅看未获取",
]
miss_lbl = [b for b in promised_labels if b not in lua_all]
if miss_lbl:
    print(f"MANUAL-UI MISMATCH: promised labels missing from Lua: {miss_lbl}")
    sys.exit(1)
print(f"    All {len(doc_cmds)} /gf commands & {len(promised_labels)} manual UI labels verified 100% aligned.")
EOF

echo "==> 6. Brand Independence & Obsidian Forge Palette Audit..."
python3 - <<'EOF'
import glob, sys
bad = []
for path in sorted(glob.glob("/Users/tigerio/workspaces/wowaddons/GearForge/GearForge/**/*", recursive=True)):
    if not path.endswith((".lua", ".toc")):
        continue
    txt = open(path, encoding="utf-8").read()
    for token in ("ProfStar", "星途", "CreateCircleBadge", "CraftForgeMain", "CraftForgeArrowFrame", "SLASH_CRAFTFORGE", "ns.Navigator", "NavBridge"):
        if token in txt:
            bad.append((path, token))
if bad:
    for p, t in bad:
        print(f"BRAND LEFTOVER {p}: {t}")
    sys.exit(1)
theme = open("/Users/tigerio/workspaces/wowaddons/GearForge/GearForge/Core/Theme.lua", encoding="utf-8").read()
assert "AddLeftAccentBar" in theme and "#171412" in theme and "#E08E45" in theme and "#42D4C4" in theme
assert "GearForgeHintBanner" in open("/Users/tigerio/workspaces/wowaddons/GearForge/GearForge/UI/HintBanner.lua", encoding="utf-8").read()
print("    Brand 100% independent & Obsidian Forge palette verified.")
EOF

echo "==> 7. Forever 1.60.1 Data Integrity Assertions..."
luajit -e '
local ns = {}
for _, fn in ipairs({"Zones.lua", "Items.lua", "DungeonDrops.lua", "BisTags.lua", "QuestUpgrades.lua", "Milestones.lua", "NpcCoords.lua", "Enchants.lua", "Consumables.lua", "CampBuffs.lua"}) do
    assert(loadfile("/Users/tigerio/workspaces/wowaddons/GearForge/GearForge/Data/" .. fn))("GearForge", ns)
end
assert(ns.Items[6975] and ns.Items[6975].name == "旋风之斧", "Missing 6975 Whirlwind Axe")
assert(ns.Items[17705] and ns.Items[17705].name == "痛击之刃", "Missing 17705 Thrash Blade")
assert(ns.Items[6686] and ns.Items[6686].q == 3 and ns.Items[6686].s.armor == 308, "Forever.lua override missing on 6686!")
assert(ns.Items[274291] ~= nil, "Forever custom 1.60.1 SM Graveyard helm 274291 missing!")
assert(ns.Items[260212] and ns.Items[260212].name == "坏帽子", "Forever custom 1.60.1 quest helm 260212 坏帽子 missing!")
assert(ns.Items[19019] and ns.Items[19019].q == 5, "Legendary Thunderfury 19019 missing from global search DB!")
assert(ns.Items[14154] and ns.Items[14154].name == "信念外衣" and ns.SpecialSources[14154] and ns.SpecialSources[14154].kind == "craft", "Crafted BoP Truefaith Vestments 14154 missing!")
assert(ns.ItemsMeta.total >= 7500, "Expected >=7500 total searchable items")
assert(ns.QuestUpgrades[89015] and ns.QuestUpgrades[91611], "Missing Azshara Deadliest Catch quests 89015/91611")
assert(ns.QuestUpgrades[8593] and ns.QuestUpgrades[8593].raid == true, "AQ40 quest 8593 must be flagged raid=true")
assert(ns.Zones and ns.Zones.GetName(320) == "安其拉神殿", "MapID 320 must resolve to 安其拉神殿")
assert(ns.Items[22882] and not ns.Items[22882].boe, "Horde PvP legs 22882 must NEVER be boe")
assert(ns.Items[23302] and not ns.Items[23302].boe, "Alliance PvP legs 23302 must NEVER be boe")
assert(ns.SpecialSources[22882] and ns.SpecialSources[22882].side == 2, "22882 must be Horde-only PvP")
assert(ns.SpecialSources[23302] and ns.SpecialSources[23302].side == 1, "23302 must be Alliance-only PvP")
assert(ns.DungeonDrops[7717] and ns.DungeonDrops[7718], "Missing Scarlet Armory 5-man dungeon drops 7717/7718")
assert(ns.DungeonDropsMeta.count >= 2000, "Expected >=2000 5-man dungeon drops")
assert(ns.DungeonDropsMeta.raids >= 600, "Expected >=600 Lv.60 raid drops across 7 raids")
assert(ns.DungeonDropsMeta.special >= 700, "Expected >=700 rep & faction-tagged PvP items")
assert(ns.BisTags and ns.BisTags.Meta and ns.BisTags.Meta.levels == 5 and ns.BisTags.Meta.uniqueItems >= 1500, "Expected 5 phases & >=1500 Forever BiS items")
assert(ns.QuestUpgrades[1792], "Missing quest 1792 Whirlwind Weapon")
assert(ns.CampBuffs.SleepingBag.itemID == 211527 and ns.CampBuffs.SleepingBag.name == "舒适的睡袋", "Missing 211527 Sleeping Bag")
assert(ns.CampBuffs.BuffSpellID == 1229741, "Missing camp buff spell 1229741")
assert(#ns.CampBuffs.Facilities == 10, "Expected 10 profession camp facilities")
assert(ns.EnchantsBySlot.NECK and #ns.EnchantsBySlot.NECK >= 4, "Missing Forever NECK enchants")
assert(ns.EnchantsBySlot.OFFHAND and #ns.EnchantsBySlot.OFFHAND >= 3, "Missing Forever OFFHAND enchants")
assert(ns.Enchants[1248645] and ns.Enchants[1248645].stats.spNature == 20 and ns.Enchants[1248645].stats.dmg == nil, "Forever Nature Power glove enchant must parse spNature=20, never dmg!")
assert(ns.Enchants[25086] and ns.Enchants[25086].stats.dodge == 1, "Cloak Dodge enchant 25086 must parse dodge=1!")
assert(ns.Enchants[1248805] and ns.Enchants[1248805].stats.spellCrit == 2, "Forever Epiphany weapon enchant 1248805 must have parsed stats!")
assert(ns.EnchantsMeta.slotCount == 10, "Expected 10 enchant slots")
assert(ns.EnchantsMeta.nipExcluded >= 6, "Expected >=6 ProfEnchantNIP excluded")
-- Assert zero NIP enchant spell/names leaked
for _, e in pairs(ns.Enchants) do
    assert(e.name ~= "附魔项链 - 治疗能量", "NIP neck healing enchant leaked!")
end
assert(ns.Consumables and ns.Consumables.Meta.foods >= 110 and ns.Consumables.Meta.combat >= 100, "Expected >=110 foods & >=100 combat consumables")
print(string.format("    Data OK: %d items, %d quests, %d 5-man drops, %d raid drops, %d rep/pvp, %d enchants, %d foods, %d combat supplies.",
    ns.ItemsMeta.total, ns.QuestUpgradesMeta.count, ns.DungeonDropsMeta.count, ns.DungeonDropsMeta.raids, ns.DungeonDropsMeta.special,
    ns.EnchantsMeta.count, ns.Consumables.Meta.foods, ns.Consumables.Meta.combat))
'

echo "==> 8. Running automated unit test suite..."
luajit "$ROOT/tests/run_tests.lua"

echo "==> 9. Running full UI, HintBanner & AHCompanion smoke test..."
luajit "$ROOT/tests/smoke_ui.lua"

echo "==> All 9 verification gates passed!"
