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
    "装备工坊", "PVE 成长", "PVP 战场", "采购工具",
    "当前换装", "PVE BiS", "PVE套装", "刷本/任务",
    "PVP BiS", "PVP套装", "军衔战场", "购物清单",
    "当前：团本前", "P1 12/10开放", "深穴/海加尔/黑龙",
    "海加尔T1(12/10)", "地下城", "练级套", "R12-13紫装", "R7-10蓝装", "战场套",
    "R1-14军衔", "暗矛群岛", "阿拉希", "战歌", "奥山",
    "3D 试穿整套", "打印套装清单", "仅本阵营", "60团本前",
    "19级小号战场", "29级小号战场", "39级小号战场", "49级小号战场", "60级满级PVP",
    "做任务", "用钱买", "下副本", "按地区汇总", "一键全加清单",
    "打印接取坐标", "查看任务链", "查看入口坐标", "打印待购清单",
    "全身总览", "试穿", "5人本", "团本", "含+5级前瞻", "含P1团本(12/10)",
    "全职业", "仅本职业", "仅看有提升", "清空", "返回孔位",
    "最值得去的 5 人本", "加入购物清单", "看BiS搭配",
    "重置全套#1", "下一缺口", "选配", "已选", "查坐标",
    "待机轻提示", "装备工坊 · 拍卖行助手", "装绑排行",
    "一键搜索下一待购", "一键购买", "扫描清单物价", "清空已购",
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
    for token in ("ProfStar", "星途", "CreateCircleBadge", "CraftForgeMain", "CraftForgeArrowFrame", "SLASH_CRAFTFORGE", "ns.Navigator", "NavBridge", "EnchantAdvisor", "ConsumableAdvisor", "CampAdvisor", "战备工坊"):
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
for _, fn in ipairs({"Zones.lua", "Items.lua", "DungeonDrops.lua", "BisTags.lua", "GearSets.lua", "PvpBis.lua", "QuestUpgrades.lua", "Milestones.lua", "NpcCoords.lua"}) do
    assert(loadfile("/Users/tigerio/workspaces/wowaddons/GearForge/GearForge/Data/" .. fn))("GearForge", ns)
end
assert(ns.Items[6975] and ns.Items[6975].name == "旋风之斧", "Missing 6975 Whirlwind Axe")
assert(ns.Items[17705] and ns.Items[17705].name == "痛击之刃", "Missing 17705 Thrash Blade")
assert(ns.Items[6686] and ns.Items[6686].q == 3 and ns.Items[6686].s.armor == 308, "Forever.lua override missing on 6686!")
assert(ns.Items[274291] ~= nil, "Forever custom 1.60.1 SM Graveyard helm 274291 missing!")
assert(ns.Items[260212] and ns.Items[260212].name == "坏帽子", "Forever custom 1.60.1 quest helm 260212 坏帽子 missing!")
assert(ns.Items[14154] and ns.Items[14154].name == "信念外衣" and ns.SpecialSources[14154] and ns.SpecialSources[14154].kind == "craft", "Crafted BoP Truefaith Vestments 14154 missing!")
assert(ns.ItemsMeta.total >= 7000, "Expected >=7000 total active Forever Pre-Raid/P1 items")
-- Unreleased Classic Raid items (MC/BWL/ZG/AQ20/AQ40/Naxx -> Summer 2027) MUST NEVER leak into active DB!
for _, badID in ipairs({ 19019, 17182, 23025, 21836, 19140, 19364, 19854, 19683, 22416, 20622 }) do
    assert(ns.Items[badID] == nil, "Unreleased Classic Raid / World Boss item #" .. tostring(badID) .. " leaked into Items.lua!")
end
for iid, rr in pairs(ns.RaidDrops) do
    assert(rr.key == "ONY", "Only Dec 10 P1 Raid (ONY) allowed in RaidDrops, found " .. tostring(rr.key) .. " #" .. tostring(iid))
end
assert(ns.QuestUpgrades[89015] and ns.QuestUpgrades[91611], "Missing Azshara Deadliest Catch quests 89015/91611")
assert(ns.QuestUpgrades[8593] == nil, "Unreleased AQ40 quest 8593 must be excluded until Classic Raid Remake")
assert(ns.Zones and ns.Zones.GetName(320) == "安其拉神殿", "MapID 320 must resolve to 安其拉神殿")
assert(ns.Items[22882] and not ns.Items[22882].boe, "Horde PvP legs 22882 must NEVER be boe")
assert(ns.Items[23302] and not ns.Items[23302].boe, "Alliance PvP legs 23302 must NEVER be boe")
assert(ns.SpecialSources[22882] and ns.SpecialSources[22882].side == 2, "22882 must be Horde-only PvP")
assert(ns.SpecialSources[23302] and ns.SpecialSources[23302].side == 1, "23302 must be Alliance-only PvP")
assert(ns.DungeonDrops[7717] and ns.DungeonDrops[7718], "Missing Scarlet Armory 5-man dungeon drops 7717/7718")
assert(ns.DungeonDropsMeta.count >= 2000, "Expected >=2000 5-man dungeon drops")
assert(ns.DungeonDropsMeta.raids >= 5 and ns.DungeonDropsMeta.raids <= 30, "Expected only P1 Onyxia drops in RaidDrops")
assert(ns.DungeonDropsMeta.special >= 700, "Expected >=700 rep & faction-tagged PvP items")
assert(ns.BisTags and ns.BisTags.Meta and ns.BisTags.Meta.levels == 5 and ns.BisTags.Meta.uniqueItems >= 1500, "Expected 5 phases & >=1500 Forever Pre-Raid BiS items")
assert(ns.GearSets and ns.GearSets.Meta and ns.GearSets.Meta.pveSets >= 70 and ns.GearSets.Meta.pvpSets >= 70 and ns.GearSets.Meta.ranks == 14 and ns.GearSets.Meta.bgs == 4, "Expected >=70 Pre-Raid/P1 PVE sets, >=70 PVP sets, 14 ranks & 4 BGs")
assert(ns.PvpBis and ns.PvpBis.Meta and ns.PvpBis.Meta.levels == 5 and ns.PvpBis.Meta.uniqueItems >= 1500, "Expected 5 PVP BiS brackets (19/29/39/49/60) & >=1500 unique items")
assert(ns.Items[19972] and ns.Items[273298] and ns.Items[274444] and ns.Items[274445], "Twink staples & Forever universal PvP insignias missing from Items.lua!")
local phCount = 0
for _, it in pairs(ns.Items) do
    if it.name and it.name:match("^装备 #") then phCount = phCount + 1 end
end
assert(phCount == 0, "Zero placeholder 装备 # names allowed in Items.lua (found " .. phCount .. ")")
local enBossCount = 0
for _, dr in pairs(ns.DungeonDrops) do
    if dr.boss and dr.boss:match("[A-Za-z][A-Za-z][A-Za-z]") then enBossCount = enBossCount + 1 end
end
assert(enBossCount == 0, "Zero English boss names allowed in DungeonDrops.lua (found " .. enBossCount .. ")")
assert(ns.QuestUpgrades[1792], "Missing quest 1792 Whirlwind Weapon")
print(string.format("    Data OK: %d items, %d quests, %d 5-man drops, %d P1 ONY drops (0 MC/BWL/AQ/Naxx), %d PVE sets, %d PVP sets, %d PVE BiS + %d PVP BiS.",
    ns.ItemsMeta.total, ns.QuestUpgradesMeta.count, ns.DungeonDropsMeta.count, ns.DungeonDropsMeta.raids,
    ns.GearSets.Meta.pveSets, ns.GearSets.Meta.pvpSets,
    ns.BisTags.Meta.uniqueItems, ns.PvpBis.Meta.uniqueItems))
'

echo "==> 8. Running automated unit test suite..."
luajit "$ROOT/tests/run_tests.lua"

echo "==> 9. Running full UI, HintBanner & AHCompanion smoke test..."
luajit "$ROOT/tests/smoke_ui.lua"

echo "==> All 9 verification gates passed!"
