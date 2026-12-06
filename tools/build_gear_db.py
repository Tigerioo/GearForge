#!/usr/bin/env python3
"""
GearForge offline data compiler #1: tools/build_gear_db.py
Reads strictly read-only WoW: Forever 1.60.1 local truth tables:
  - Polestar_ItemDB/Items.lua + Forever.lua
  - Polestar_QuestDB/Quests.lua + Npcs.lua + Objects.lua
  - Polestar_zhCN/Names.lua
  - (optional enrichment) DungeonsForeverGear/Core/Data/Data_Gear.lua (for pure BOE vs BoP tagging)

Generates deterministic, self-contained, Zero-Tofu Lua runtime tables:
  - GearForge/Data/Items.lua
  - GearForge/Data/QuestUpgrades.lua
  - GearForge/Data/Milestones.lua
  - GearForge/Data/NpcCoords.lua
"""

import os
import re
import sys
from collections import defaultdict

ADDONS = "/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns"
ROOT = "/Users/tigerio/workspaces/wowaddons/GearForge"
OUT_DIR = os.path.join(ROOT, "GearForge", "Data")

TOFU_MAP = {
    "\u2212": "-",   # minus sign
    "\u25be": "v",   # small down triangle
    "\u25b6": ">",   # right triangle
    "\u2713": "OK",  # check mark
    "\u2605": "*",   # star
    "\u00bb": ">>",  # guillemet
    "\u2192": "->",  # right arrow
    "\u2013": "-",   # en dash
    "\u25cb": "o",   # white circle
    "\u25cf": "*",   # black circle
}

EQUIP_INV_TYPES = {
    1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12,
    13, 14, 15, 16, 17, 20, 21, 22, 23, 25, 26, 28,
}

# Known Classic / Forever dungeon uiMapIDs or AreaTableIDs + dungeon keywords
DUNGEON_MAP_IDS = {
    1459, 1460, 1461, 1463, 1464, 1465, 1466, 1467, 1468, 1469, 1470, 1471,
    1472, 1473, 1474, 1475, 1476, 1477, 1478, 1479, 1480, 1481, 1482, 1483,
    1484, 1485, 1486, 1487, 1488, 1489, 1490, 1491, 1492, 1493, 1494, 1495,
    1496, 1497, 1498, 1499, 1500,
}

DUNGEON_KEYWORDS_EN = (
    "scarlet monastery", "deadmines", "wailing caverns", "shadowfang",
    "blackfathom", "gnomeregan", "razorfen", "uldaman", "zul'farrak",
    "maraudon", "sunken temple", "atal'hakkar", "blackrock depths",
    "blackrock spire", "stratholme", "scholomance", "dire maul",
    "stockade", "ragefire", "onyxia", "molten core", "zul'gurub",
    "ahn'qiraj", "naxxramas", "drakkisath", "baron rivendare", "van cleef",
    "vancleef", "arugal", "thermaplugg", "amnennar", "princess theradras",
    "celebras", "hakkar", "gandling", "barov",
)

DUNGEON_KEYWORDS_ZH = (
    "血色修道院", "死亡矿井", "哀嚎洞穴", "影牙城堡", "黑暗深渊",
    "诺莫瑞根", "剃刀沼泽", "剃刀高地", "奥达曼", "祖尔法拉克",
    "玛拉顿", "神庙", "阿塔哈卡", "黑石深渊", "黑石塔",
    "斯坦索姆", "通灵学院", "厄运之槌", "暴风城监狱", "怒焰裂谷",
    "奥妮克希亚", "熔火之心", "祖尔格拉布", "安其拉", "纳克萨玛斯",
    "达基萨斯", "范克里夫", "阿鲁高", "瑟玛普拉格", "瑟莱德丝",
)

# Verified 5-man Dungeon metadata & entrance coordinates (Classic + Forever 1.60.1)
DUNGEON_CATALOG = {
    "怒焰裂谷":          ("RFC",  13, 18, 1454, 52.8, 49.0),
    "哀嚎洞穴":          ("WC",   15, 25, 1413, 46.1, 35.7),
    "死亡矿井":          ("DM",   17, 26, 1436, 42.6, 71.7),
    "影牙城堡":          ("SFK",  22, 30, 1421, 44.8, 67.8),
    "暴风城监狱":        ("STK",  22, 30, 1453, 50.6, 66.8),
    "黑暗深渊":          ("BFD",  24, 32, 1440, 14.5, 13.8),
    "诺莫瑞根":          ("GNOM", 29, 38, 1426, 24.3, 39.8),
    "剃刀沼泽":          ("RFK",  29, 38, 1413, 42.1, 90.0),
    "血色修道院 - 墓地":  ("SM_GY",  28, 36, 1420, 85.3, 32.2),
    "血色修道院 - 图书馆":("SM_LIB", 32, 39, 1420, 85.3, 32.2),
    "血色修道院 - 军械库":("SM_ARM", 34, 42, 1420, 85.3, 32.2),
    "血色修道院 - 大教堂":("SM_CAT", 36, 44, 1420, 85.3, 32.2),
    "剃刀高地":          ("RFD",  37, 46, 1413, 49.0, 94.0),
    "奥达曼":            ("ULD",  41, 51, 1418, 42.7, 13.4),
    "祖尔法拉克":        ("ZF",   44, 54, 1446, 38.7, 20.0),
    "玛拉顿":            ("MARA", 46, 55, 1443, 29.1, 62.5),
    "沉没的神庙":        ("ST",   50, 56, 1435, 69.9, 53.6),
    "黑石深渊":          ("BRD",  52, 60, 1428, 29.4, 38.3),
    "黑石塔下层":        ("LBRS", 55, 60, 1428, 29.4, 38.3),
    "黑石塔上层":        ("UBRS", 58, 60, 1428, 29.4, 38.3),
    "厄运之槌 - 东":     ("DM_E", 55, 60, 1444, 59.0, 45.0),
    "厄运之槌 - 西":     ("DM_W", 57, 60, 1444, 59.0, 45.0),
    "厄运之槌 - 北":     ("DM_N", 57, 60, 1444, 59.0, 45.0),
    "通灵学院":          ("SCHO", 58, 60, 1422, 69.0, 72.9),
    "斯坦索姆（主门）":  ("STRAT",58, 60, 1423, 31.3, 15.7),
    "斯坦索姆（后门）":  ("STRAT_UD",58, 60, 1423, 48.0, 21.8),
    # WoW: Forever 1.60.1 Custom 5-man dungeons
    "达拉然城":          ("DAL",  32, 42, 1416, 20.0, 84.0),
    "洛丹伦废墟":        ("LORD", 55, 60, 1420, 61.5, 69.0),
    "领主大厅":          ("HALL", 56, 60, 1422, 46.0, 52.0),
}

# Curated high-impact milestone quest rewards (verified against Forever.lua at compile time)
CURATED_MILESTONES = {
    # Warrior Lv.30 Whirlwind Weapons
    6975: {
        "keepUntil": 48, "solo": True, "tag": "职业必拿神装",
        "note": "战士30级职业任务链核心双手斧，102-154伤害与3.6慢速，足够用到48+级。",
    },
    6976: {
        "keepUntil": 47, "solo": True, "tag": "职业必拿神装",
        "note": "战士30级职业任务链双手锤，适合锤专精或人类战士过渡至47+级。",
    },
    6977: {
        "keepUntil": 46, "solo": True, "tag": "职业必拿神装",
        "note": "战士30级职业任务链双手剑，适合剑专精战士过渡。",
    },
    # Maraudon Princess Quest Rewards (Lv.45+)
    17705: {
        "keepUntil": 58, "solo": False, "tag": "副本神装",
        "note": "玛拉顿任务【大地与种子的污染】必拿单手剑，额外攻击特效极强，近战可用到满级前。",
    },
    17743: {
        "keepUntil": 58, "solo": False, "tag": "副本神装",
        "note": "玛拉顿任务奖励法杖，高智力与回蓝，法系与治疗练级毕业级武器。",
    },
    17753: {
        "keepUntil": 58, "solo": False, "tag": "副本神装",
        "note": "玛拉顿任务奖励精良长弓，猎人45-58级极佳免费过渡远程武器。",
    },
    # Scarlet Monastery Quests (Lv.33+)
    6830: {
        "keepUntil": 46, "solo": False, "tag": "副本神装",
        "note": "联盟血色修道院任务【以圣光之名】双手斧，圣骑士与战士中期强力武器。",
    },
    6829: {
        "keepUntil": 46, "solo": False, "tag": "副本神装",
        "note": "联盟血色修道院任务【以圣光之名】单手剑，盗贼与双持战高性价比武器。",
    },
    6802: {
        "keepUntil": 46, "solo": False, "tag": "副本神装",
        "note": "部落血色修道院任务【深入血色修道院】单手剑，盗贼与狂暴战中期核心。",
    },
    6803: {
        "keepUntil": 46, "solo": False, "tag": "副本神装",
        "note": "部落血色修道院任务【深入血色修道院】法系副手，高智精实用。",
    },
    10711: {
        "keepUntil": 48, "solo": False, "tag": "副本神装",
        "note": "血色修道院任务【深入血色修道院】精良戒指，法系物理通用高属性。",
    },
    # Razorfen Downs (Lv.37+)
    10823: {
        "keepUntil": 50, "solo": False, "tag": "副本神装",
        "note": "剃刀高地任务奖励单手剑，高攻强与白字，盗贼与双持战50级前王牌。",
    },
    # Wailing Caverns (Lv.18+)
    6504: {
        "keepUntil": 30, "solo": False, "tag": "前期神装",
        "note": "哀嚎洞穴任务【尖牙德鲁伊】单手剑，近战20级阶段最强任务武器之一。",
    },
    6505: {
        "keepUntil": 32, "solo": False, "tag": "前期神装",
        "note": "哀嚎洞穴任务【尖牙德鲁伊】法杖，全属性+7，法系可用到30+级。",
    },
    # Blackfathom Deeps (Lv.22+)
    7001: {
        "keepUntil": 38, "solo": False, "tag": "法系神杖",
        "note": "黑暗深渊任务必拿精良魔杖，极高DPS，牧师法师术士用到38+级。",
    },
    # Deadmines (Lv.18+)
    2041: {
        "keepUntil": 30, "solo": False, "tag": "前期神装",
        "note": "死亡矿井任务【迪菲亚兄弟会】皮甲胸甲，高敏捷耐力，盗贼猎人德鲁伊必拿。",
    },
    2042: {
        "keepUntil": 30, "solo": False, "tag": "前期神装",
        "note": "死亡矿井任务【迪菲亚兄弟会】精良法杖，高智力精神，联盟法系前期标配。",
    },
    # Stockade / Stormwind
    2933: {
        "keepUntil": 42, "solo": True, "tag": "必拿饰戒",
        "note": "暴风城任务【觐见国王】精良全属性戒指，联盟30级前后性价比极高。",
    },
    # Desolace / Hinterlands Solo Trinkets
    17774: {
        "keepUntil": 58, "solo": True, "tag": "单人必拿饰品",
        "note": "凄凉之地任务【贱民的指引】饰品，受击触发全属性+25，单人可做且用到满级。",
    },
    19120: {
        "keepUntil": 60, "solo": True, "tag": "必拿饰品",
        "note": "辛特兰恶齿村任务【卫兵队长符文】物理饰品，+20攻强+1%命中，部落物理准毕业。",
    },
    # UBRS Pre-BiS Trinkets
    13965: {
        "keepUntil": 60, "solo": False, "tag": "满级毕业饰品",
        "note": "黑石塔上层任务必拿物理饰品，+2%暴击，近战与猎人团本毕业级。",
    },
    13968: {
        "keepUntil": 60, "solo": False, "tag": "满级毕业饰品",
        "note": "黑石塔上层任务必拿法系饰品，+2%法术暴击，法系与治疗准毕业。",
    },
    13966: {
        "keepUntil": 60, "solo": False, "tag": "满级毕业饰品",
        "note": "黑石塔上层任务坦克饰品，高护甲与闪避，防战防骑熊德准毕业。",
    },
    # Searing Gorge / Uldaman / Other Solid Solo Upgrades
    10744: {
        "keepUntil": 55, "solo": True, "tag": "任务武器",
        "note": "灼热峡谷任务奖励单手斧，+9力量高秒伤，单人即可完成。",
    },
    7746: {
        "keepUntil": 50, "solo": False, "tag": "任务项链",
        "note": "奥达曼任务奖励耐精项链，中期项链槽位稀缺时的免费稳健升级。",
    },
    4197: {
        "keepUntil": 48, "solo": False, "tag": "法系肩甲",
        "note": "剃刀沼泽任务奖励高智精布甲肩甲，法系30-48级强力免费肩部。",
    },
}


def sanitize(s: str) -> str:
    if not s:
        return ""
    for bad, good in TOFU_MAP.items():
        if bad in s:
            s = s.replace(bad, good)
    return s.strip()


def unescape_pct(s: str) -> str:
    return re.sub(r"%([0-9A-Fa-f]{2})", lambda m: chr(int(m.group(1), 16)), s)


def lua_str(s: str) -> str:
    s = sanitize(s)
    s = s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ").replace("\r", "")
    return f'"{s}"'


def parse_names_zhcn():
    path = os.path.join(ADDONS, "Polestar_zhCN", "Names.lua")
    txt = open(path, encoding="utf-8").read()
    names = defaultdict(dict)
    for m in re.finditer(r'R\("([^"]+)",\s*\d+,\s*\d+,\s*\[\[(.*?)\]\]\)', txt, re.S):
        kind = m.group(1)
        if kind not in ("item", "quest", "npc", "object"):
            continue
        bucket = names[kind]
        for line in m.group(2).splitlines():
            if "\t" not in line:
                continue
            k, v = line.split("\t", 1)
            try:
                bucket[int(k)] = sanitize(unescape_pct(v))
            except ValueError:
                pass
    return names


def parse_item_entry(raw: str):
    parts = raw.split()
    if len(parts) < 6:
        return None
    inv = int(parts[0])
    ilvl = int(parts[1])
    req = int(parts[2])
    q = int(parts[3])
    cls = int(parts[4])
    sub = int(parts[5])
    stats = {}
    cls_mask = 0
    uniq = False
    for tok in parts[6:]:
        m = re.match(r"^([a-zA-Z]+)(-?\d+(?:\.\d+)?)$", tok)
        if not m:
            continue
        key, val_s = m.group(1), m.group(2)
        val = float(val_s) if "." in val_s else int(val_s)
        if key == "cls":
            cls_mask = int(val)
        elif key == "uniq":
            uniq = bool(int(val))
        elif key == "speed":
            stats["spd"] = int(val)
        else:
            stats[key] = val
    return {
        "inv": inv,
        "ilvl": ilvl,
        "req": req,
        "q": q,
        "cls": cls,
        "sub": sub,
        "clsM": cls_mask,
        "uniq": uniq,
        "stats": stats,
    }


def parse_items_and_forever():
    items = {}
    for rel in ("Polestar_ItemDB/Items.lua", "Polestar_ItemDB/Forever.lua"):
        txt = open(os.path.join(ADDONS, rel), encoding="utf-8").read()
        # IMPORTANT: Split on "DB.RegisterLeveling(" (NOT "DB.RegisterLeveling", which appears in line 10's guard!)
        if "DB.RegisterLeveling(" in txt:
            txt = txt.split("DB.RegisterLeveling(", 1)[0]
        for m in re.finditer(r'\[(\d+)\]="([^"]+)"', txt):
            iid = int(m.group(1))
            parsed = parse_item_entry(m.group(2))
            if parsed:
                items[iid] = parsed

    # Parse Forever.lua RegisterLeveling section
    ftxt = open(os.path.join(ADDONS, "Polestar_ItemDB", "Forever.lua"), encoding="utf-8").read()
    lvl_txt = ftxt.split("DB.RegisterLeveling(", 1)[1]

    en_names = {}
    names_sec = lvl_txt.split("names = {", 1)[1].split("src = {", 1)[0]
    for m in re.finditer(r'\[(\d+)\]="([^"]+)"', names_sec):
        en_names[int(m.group(1))] = sanitize(m.group(2))

    src_map = {}
    src_sec = lvl_txt.split("src = {", 1)[1].split("quests = {", 1)[0]
    for m in re.finditer(r'\[(\d+)\]="([^"]+)"', src_sec):
        src_map[int(m.group(1))] = m.group(2)

    leveling_quests = {}
    q_sec = lvl_txt.split("quests = {", 1)[1].split("zones = {", 1)[0]
    for m in re.finditer(r'\[(\d+)\]="([^"]+)"', q_sec):
        qid = int(m.group(1))
        fields = m.group(2).split("|")
        if len(fields) < 4:
            continue
        meta = fields[0].split()
        if len(meta) < 7:
            continue
        choices = [int(x) for x in fields[1].split(",") if x.strip().isdigit()]
        fixed = [int(x) for x in fields[2].split(",") if x.strip().isdigit()]
        en_title = sanitize(fields[3])
        leveling_quests[qid] = {
            "lvl": int(meta[0]),
            "req": int(meta[1]),
            "side": int(meta[2]),
            "areaID": int(meta[3]),
            "reqRace": int(meta[4]),
            "reqClass": int(meta[5]),
            "dungeon": int(meta[6]) != 0,
            "choices": choices,
            "fixed": fixed,
            "enTitle": en_title,
        }
    return items, en_names, src_map, leveling_quests


def parse_gear_src_optional():
    """Read-only optional enrichment from DungeonsForeverGear/Core/Data/Data_Gear.lua."""
    path = os.path.join(ADDONS, "DungeonsForeverGear", "Core", "Data", "Data_Gear.lua")
    if not os.path.exists(path):
        return {}, {}
    txt = open(path, encoding="utf-8").read()
    zh_names = {}
    items_idx = txt.find("items = {")
    if items_idx >= 0:
        end_idx = txt.find("ns.EnsureGearSrc", items_idx)
        block = txt[items_idx:end_idx if end_idx > 0 else len(txt)]
        for m in re.finditer(r'\{(\d+),"([^"]+)"', block):
            zh_names[int(m.group(1))] = sanitize(m.group(2))
    gear_src = {}
    if "ns.GearSrc = {" in txt:
        sec = txt.split("ns.GearSrc = {", 1)[1].split("return ns.GearSrc", 1)[0]
        for m in re.finditer(r'\[(\d+)\]="([^"]+)"', sec):
            gear_src[int(m.group(1))] = m.group(2)
    return gear_src, zh_names


def parse_id_list(field: str):
    if not field:
        return []
    s = field.lstrip("{").rstrip("}")
    out = []
    for part in s.split(","):
        part = part.strip()
        if not part:
            continue
        try:
            out.append(int(part))
        except ValueError:
            pass
    return out


def parse_questdb():
    path = os.path.join(ADDONS, "Polestar_QuestDB", "Quests.lua")
    txt = open(path, encoding="utf-8").read()
    quests = {}
    for m in re.finditer(r'R\("quests",\s*\d+,\s*\d+,\s*\[\[(.*?)\]\]\)', txt, re.S):
        for line in m.group(1).splitlines():
            if "\t" not in line:
                continue
            qid_s, rest = line.split("\t", 1)
            try:
                qid = int(qid_s)
            except ValueError:
                continue
            cols = rest.split(";")
            # title(0), level(1), minLevel(2), races(3), classes(4), faction(5),
            # start(6), finish(7), startItem(8), pre(9), excl(10), objectives(11),
            # zone(12), events(13), skill(14), holiday(15), preAll(16), ...
            def col(i):
                return cols[i] if i < len(cols) else ""

            title = col(0).lstrip("'")
            lvl = int(col(1)) if col(1).lstrip("-").isdigit() else 0
            min_lvl = int(col(2)) if col(2).lstrip("-").isdigit() else 0
            classes = int(col(4)) if col(4).isdigit() else 0
            faction = int(col(5)) if col(5).isdigit() else 3
            if faction not in (1, 2):
                faction = 3
            starts = parse_id_list(col(6))
            pre = parse_id_list(col(9))
            pre_all = parse_id_list(col(16))
            zone = int(col(12)) if col(12).isdigit() else 0
            quests[qid] = {
                "title": sanitize(unescape_pct(title)),
                "lvl": lvl,
                "req": min_lvl,
                "classes": classes,
                "side": faction,
                "starts": starts,
                "pre": pre,
                "preAll": pre_all,
                "zone": zone,
            }
    return quests


def parse_points_db(rel_path: str, chunk_kind: str):
    """Parses Npcs.lua or Objects.lua -> { id: { name, points: [(mapID, frame, x, y)] } }."""
    path = os.path.join(ADDONS, rel_path)
    txt = open(path, encoding="utf-8").read()
    out = {}
    pat = rf'R\("{chunk_kind}",\s*\d+,\s*\d+,\s*\[\[(.*?)\]\]\)'
    for m in re.finditer(pat, txt, re.S):
        for line in m.group(1).splitlines():
            if "\t" not in line:
                continue
            eid_s, rest = line.split("\t", 1)
            try:
                eid = int(eid_s)
            except ValueError:
                continue
            cols = rest.split(";")
            name = sanitize(unescape_pct(cols[0].lstrip("'")))
            pts = []
            idx = 1
            n = len(cols)
            while idx + 2 < n:
                try:
                    map_id = int(cols[idx])
                    frame = int(cols[idx + 1])
                    cnt = int(cols[idx + 2])
                except ValueError:
                    break
                idx += 3
                first_xy = None
                for _ in range(cnt):
                    if idx + 2 >= n:
                        break
                    try:
                        x = float(cols[idx])
                        y = float(cols[idx + 1])
                        # radius = float(cols[idx + 2])
                    except ValueError:
                        idx += 3
                        continue
                    if first_xy is None:
                        first_xy = (x, y)
                    idx += 3
                if first_xy:
                    pts.append((map_id, frame, first_xy[0], first_xy[1]))
            # Prefer Forever live frame == 1 over Era frame == 0
            pts.sort(key=lambda t: (0 if t[1] == 1 else 1, t[0]))
            out[eid] = {"name": name, "pts": pts}
    return out


def is_dungeon_quest(en_title: str, zh_title: str, map_id: int, rewards: list) -> bool:
    for r in rewards:
        if r in CURATED_MILESTONES and CURATED_MILESTONES[r]["solo"] is False:
            return True
        if r in CURATED_MILESTONES and CURATED_MILESTONES[r]["solo"] is True:
            return False
    if map_id in DUNGEON_MAP_IDS:
        return True
    low = (en_title or "").lower()
    for kw in DUNGEON_KEYWORDS_EN:
        if kw in low:
            return True
    for kw in DUNGEON_KEYWORDS_ZH:
        if kw in (zh_title or ""):
            return True
    return False


def is_boe_candidate(iid: int, item: dict, src_map: dict, gear_src: dict) -> bool:
    if item["inv"] not in EQUIP_INV_TYPES:
        return False
    if item["q"] < 2 or item["q"] > 4:
        return False
    # Never treat quest rewards as AH BOE
    if iid in src_map and src_map[iid].startswith("q"):
        return False
    # Require either level requirement > 0 or explicit crafted/world drop tag
    gsrc = gear_src.get(iid, "")
    if gsrc:
        prefix = gsrc.split("|")[0]
        if prefix.startswith(("世界掉落", "锻造", "制皮", "裁缝", "工程学", "炼金", "附魔")):
            # Exclude a few BoP crafted epics (req>=55 & q==4 & uniq)
            if item["q"] >= 4 and item["uniq"] and not prefix.startswith("世界掉落"):
                return False
            return True
        if prefix.startswith(("任务奖励", "首领掉落", "多个首领", "Tribute")):
            return False
        if prefix in ("瑞文戴尔男爵", "达基萨斯将军", "黑暗院长加丁", "稀有掉落"):
            return False
        # Some outdoor mob drops are BOE greens/blues if req > 0 and not uniq
        if prefix.startswith("怪物掉落") and item["req"] > 0 and item["q"] <= 3 and not item["uniq"]:
            return True
        return False
    # Fallback if DungeonsForeverGear not present
    if item["req"] <= 0:
        return False
    if item["q"] == 4 and item["uniq"]:
        return False
    return True


def has_meaningful_stats(item: dict) -> bool:
    st = item["stats"]
    if st.get("dmin", 0) > 0 and st.get("dmax", 0) > 0:
        return True
    for k, v in st.items():
        if k not in ("armor", "spd") and v and v > 0:
            return True
    # High armor shields/plate/mail random-suffix bases still useful if quality >= 2
    if item["inv"] == 14 and st.get("armor", 0) >= 50:
        return True
    return False


def format_stats_lua(st: dict) -> str:
    keys = [
        "str", "agi", "sta", "int", "spi", "ap", "rap", "sp", "heal",
        "hit", "crit", "spellHit", "spellCrit", "mpr", "hpr",
        "defense", "dodge", "parry", "block", "blockValue",
        "spFrost", "spFire", "spShadow", "spNature", "spArcane", "spHoly",
        "armor", "dmin", "dmax", "spd",
    ]
    parts = []
    for k in keys:
        if k in st and st[k] != 0:
            v = st[k]
            if isinstance(v, float) and v.is_integer():
                v = int(v)
            parts.append(f"{k}={v}")
    return "{" + ",".join(parts) + "}"


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    print("[build_gear_db] Parsing Polestar_zhCN/Names.lua...")
    zh_names = parse_names_zhcn()

    print("[build_gear_db] Parsing Polestar_ItemDB/Items.lua + Forever.lua...")
    all_items, forever_en_names, src_map, leveling_quests = parse_items_and_forever()

    print("[build_gear_db] Parsing optional DungeonsForeverGear source tags...")
    gear_src, gear_zh_names = parse_gear_src_optional()

    print("[build_gear_db] Parsing Polestar_QuestDB/Quests.lua, Npcs.lua, Objects.lua...")
    qdb = parse_questdb()
    npcs = parse_points_db("Polestar_QuestDB/Npcs.lua", "npcs")
    objs = parse_points_db("Polestar_QuestDB/Objects.lua", "objects")

    def item_zh_name(iid: int) -> str:
        n = zh_names["item"].get(iid) or gear_zh_names.get(iid) or forever_en_names.get(iid)
        if not n or n.startswith("OLD"):
            n = f"装备 #{iid}"
        return sanitize(n)

    def quest_zh_name(qid: int, fallback: str = "") -> str:
        return sanitize(zh_names["quest"].get(qid) or fallback or f"任务 #{qid}")

    def resolve_starter(eid: int):
        """Return (name, mapID, x, y) for NPC (eid > 0) or Object (eid < 0)."""
        if eid > 0:
            rec = npcs.get(eid)
            zh = zh_names["npc"].get(eid) or (rec["name"] if rec else f"NPC #{eid}")
        else:
            oid = -eid
            rec = objs.get(oid)
            zh = zh_names["object"].get(oid) or (rec["name"] if rec else f"目标物件 #{oid}")
        if rec and rec["pts"]:
            map_id, _frame, x, y = rec["pts"][0]
            return sanitize(zh), map_id, round(x, 1), round(y, 1)
        return sanitize(zh), 0, 0.0, 0.0

    # 1. Determine all quests with valid equippable rewards & referenced items
    quest_reward_ids = set()
    kept_quests = {}
    referenced_starters = set()

    for qid, lq in sorted(leveling_quests.items()):
        raw_rewards = []
        seen_r = set()
        for iid in lq["choices"] + lq["fixed"]:
            if iid not in seen_r and iid in all_items and all_items[iid]["inv"] in EQUIP_INV_TYPES:
                seen_r.add(iid)
                raw_rewards.append(iid)
        if not raw_rewards:
            continue

        qmeta = qdb.get(qid, {})
        starts = qmeta.get("starts", [])
        start_npc = starts[0] if starts else 0
        map_id, x, y = 0, 0.0, 0.0
        # Prefer a starter that actually has known coordinates
        for s_id in starts:
            _nm, sm, sx, sy = resolve_starter(s_id)
            referenced_starters.add(s_id)
            if map_id == 0 and sm > 0:
                start_npc, map_id, x, y = s_id, sm, sx, sy

        if map_id == 0 and qmeta.get("zone", 0) > 0:
            map_id = qmeta["zone"]

        zh_title = quest_zh_name(qid, lq["enTitle"])
        dungeon = lq["dungeon"] or is_dungeon_quest(lq["enTitle"], zh_title, map_id, raw_rewards)
        pre_list = qmeta.get("preAll") or qmeta.get("pre") or []

        kept_quests[qid] = {
            "name": zh_title,
            "lvl": lq["lvl"] or qmeta.get("lvl", 0),
            "req": lq["req"] or qmeta.get("req", 0),
            "side": lq["side"] if lq["side"] in (1, 2, 3) else qmeta.get("side", 3),
            "reqClass": lq["reqClass"] or qmeta.get("classes", 0),
            "dungeon": dungeon,
            "startNpc": start_npc,
            "startNpcs": starts[:6],
            "mapID": map_id,
            "x": x,
            "y": y,
            "pre": pre_list[:4],
            "rewards": raw_rewards,
            "choice": len(lq["choices"]) > 0,
        }
        quest_reward_ids.update(raw_rewards)

    # 2. Recursively collect prerequisite quests (up to depth 8) so runtime can walk chains
    prereq_quests = {}
    frontier = []
    for q in kept_quests.values():
        for pq in q["pre"]:
            if pq not in kept_quests and pq not in prereq_quests:
                frontier.append((pq, 1))
    visited_pre = set(kept_quests.keys())
    while frontier:
        pq, depth = frontier.pop(0)
        if pq in visited_pre or depth > 8:
            continue
        visited_pre.add(pq)
        qmeta = qdb.get(pq)
        if not qmeta:
            continue
        starts = qmeta.get("starts", [])
        start_npc = starts[0] if starts else 0
        map_id, x, y = 0, 0.0, 0.0
        for s_id in starts:
            _nm, sm, sx, sy = resolve_starter(s_id)
            referenced_starters.add(s_id)
            if map_id == 0 and sm > 0:
                start_npc, map_id, x, y = s_id, sm, sx, sy
        if map_id == 0 and qmeta.get("zone", 0) > 0:
            map_id = qmeta["zone"]
        sub_pre = qmeta.get("preAll") or qmeta.get("pre") or []
        prereq_quests[pq] = {
            "name": quest_zh_name(pq, qmeta["title"]),
            "req": qmeta["req"],
            "side": qmeta["side"],
            "startNpc": start_npc,
            "startNpcs": starts[:6],
            "mapID": map_id,
            "x": x,
            "y": y,
            "pre": sub_pre[:4],
        }
        for next_pq in sub_pre:
            if next_pq not in visited_pre:
                frontier.append((next_pq, depth + 1))

    # 3. Build unified Items table: all quest rewards + milestones + curated BOE pool + 5-man dungeon drops
    selected_items = {}
    boe_by_inv = defaultdict(list)
    dungeon_drops = {}
    dungeon_by_inv = defaultdict(list)

    for iid, item in sorted(all_items.items()):
        is_quest_rew = (iid in quest_reward_ids) or (iid in CURATED_MILESTONES)
        is_boe = is_boe_candidate(iid, item, src_map, gear_src) and has_meaningful_stats(item)

        # Check 5-man dungeon boss/mob drops from DungeonsForeverGear
        dung_rec = None
        gsrc = gear_src.get(iid, "")
        if "|" in gsrc and item["inv"] in EQUIP_INV_TYPES and item["q"] >= 2 and has_meaningful_stats(item):
            boss, dzone = gsrc.split("|", 1)
            if dzone in DUNGEON_CATALOG and not boss.startswith(("任务奖励", "商人", "世界掉落")):
                dkey, dmin, dmax, dmap, dx, dy = DUNGEON_CATALOG[dzone]
                dung_rec = {
                    "dungeon": dzone,
                    "boss": sanitize(boss),
                    "key": dkey,
                    "minLv": dmin,
                    "maxLv": dmax,
                }

        if not is_quest_rew and not is_boe and not dung_rec:
            continue
        name = item_zh_name(iid)
        # Skip obvious placeholder/debug items
        if not is_quest_rew and (name.startswith("装备 #") or "TEST" in name.upper() or "PH " in name.upper()):
            continue
        rec = dict(item)
        rec["boe"] = bool(is_boe and not is_quest_rew)
        rec["dung"] = bool(dung_rec)
        rec["name"] = name
        selected_items[iid] = rec
        if rec["boe"]:
            boe_by_inv[rec["inv"]].append((rec["req"], rec["ilvl"], iid))
        if dung_rec:
            dungeon_drops[iid] = dung_rec
            dungeon_by_inv[rec["inv"]].append((dung_rec["minLv"], rec["ilvl"], iid))

    for inv in boe_by_inv:
        boe_by_inv[inv].sort()
    for inv in dungeon_by_inv:
        dungeon_by_inv[inv].sort()

    # 4. Write GearForge/Data/Items.lua
    items_path = os.path.join(OUT_DIR, "Items.lua")
    with open(items_path, "w", encoding="utf-8") as f:
        f.write("-- Auto-generated by tools/build_gear_db.py from WoW: Forever 1.60.1 local sources.\n")
        f.write("-- Do not hand-edit; run `python3 tools/build_gear_db.py` to rebuild.\n\n")
        f.write("local _, ns = ...\n")
        f.write("local I = {}\n")
        f.write("ns.Items = I\n\n")
        boe_cnt = 0
        q_cnt = 0
        d_cnt = 0
        for iid in sorted(selected_items.keys()):
            it = selected_items[iid]
            if it["boe"]:
                boe_cnt += 1
            if iid in quest_reward_ids:
                q_cnt += 1
            if it.get("dung"):
                d_cnt += 1
            extra = []
            if it["clsM"]:
                extra.append(f"clsM={it['clsM']}")
            if it["uniq"]:
                extra.append("uniq=true")
            if it["boe"]:
                extra.append("boe=true")
            if it.get("dung"):
                extra.append("dung=true")
            extra_s = ("," + ",".join(extra)) if extra else ""
            f.write(
                f"I[{iid}]={{inv={it['inv']},ilvl={it['ilvl']},req={it['req']},q={it['q']},"
                f"cls={it['cls']},sub={it['sub']}{extra_s},name={lua_str(it['name'])},"
                f"s={format_stats_lua(it['stats'])}}}\n"
            )
        f.write("\nns.BOEByInv = {\n")
        for inv in sorted(boe_by_inv.keys()):
            ids_str = ",".join(str(t[2]) for t in boe_by_inv[inv])
            f.write(f"\t[{inv}] = {{{ids_str}}},\n")
        f.write("}\n\n")
        f.write(
            f"ns.ItemsMeta = {{ total = {len(selected_items)}, questItems = {q_cnt}, boeItems = {boe_cnt}, dungeonItems = {d_cnt} }}\n"
        )
    print(f"[build_gear_db] Wrote Items.lua: {len(selected_items)} items (quest={q_cnt}, boe={boe_cnt}, dungeon={d_cnt})")

    # 4.5 Write GearForge/Data/DungeonDrops.lua
    dung_path = os.path.join(OUT_DIR, "DungeonDrops.lua")
    with open(dung_path, "w", encoding="utf-8") as f:
        f.write("-- Auto-generated by tools/build_gear_db.py (Classic & Forever 1.60.1 5-man dungeon drops).\n\n")
        f.write("local _, ns = ...\n")
        f.write("ns.DungeonEntrances = {\n")
        for dzone, (dkey, dmin, dmax, dmap, dx, dy) in sorted(DUNGEON_CATALOG.items(), key=lambda kv: kv[1][0]):
            f.write(
                f"\t[{lua_str(dkey)}] = {{name={lua_str(dzone)},minLv={dmin},maxLv={dmax},mapID={dmap},x={dx},y={dy}}},\n"
            )
        f.write("}\n\n")
        f.write("local D = {}\n")
        f.write("ns.DungeonDrops = D\n\n")
        for iid in sorted(dungeon_drops.keys()):
            dr = dungeon_drops[iid]
            f.write(
                f"D[{iid}]={{dungeon={lua_str(dr['dungeon'])},boss={lua_str(dr['boss'])},"
                f"key={lua_str(dr['key'])},minLv={dr['minLv']},maxLv={dr['maxLv']}}}\n"
            )
        f.write("\nns.DungeonByInv = {\n")
        for inv in sorted(dungeon_by_inv.keys()):
            ids_str = ",".join(str(t[2]) for t in dungeon_by_inv[inv])
            f.write(f"\t[{inv}] = {{{ids_str}}},\n")
        f.write("}\n\n")
        f.write(f"ns.DungeonDropsMeta = {{ count = {len(dungeon_drops)}, dungeons = {len(DUNGEON_CATALOG)} }}\n")
    print(f"[build_gear_db] Wrote DungeonDrops.lua: {len(dungeon_drops)} drops across {len(DUNGEON_CATALOG)} 5-man dungeons")

    # 5. Write GearForge/Data/QuestUpgrades.lua
    quests_path = os.path.join(OUT_DIR, "QuestUpgrades.lua")
    with open(quests_path, "w", encoding="utf-8") as f:
        f.write("-- Auto-generated by tools/build_gear_db.py from WoW: Forever 1.60.1 local sources.\n\n")
        f.write("local _, ns = ...\n")
        f.write("local Q = {}\n")
        f.write("ns.QuestUpgrades = Q\n\n")
        for qid in sorted(kept_quests.keys()):
            q = kept_quests[qid]
            rew_s = "{" + ",".join(str(r) for r in q["rewards"]) + "}"
            pre_s = "{" + ",".join(str(p) for p in q["pre"]) + "}"
            extras = []
            if q["reqClass"]:
                extras.append(f"reqClass={q['reqClass']}")
            if q["dungeon"]:
                extras.append("dungeon=true")
            if q["choice"]:
                extras.append("choice=true")
            if len(q["startNpcs"]) > 1:
                extras.append("startNpcs={" + ",".join(str(s) for s in q["startNpcs"]) + "}")
            if q["pre"]:
                extras.append(f"pre={pre_s}")
            extra_s = ("," + ",".join(extras)) if extras else ""
            f.write(
                f"Q[{qid}]={{name={lua_str(q['name'])},lvl={q['lvl']},req={q['req']},side={q['side']},"
                f"startNpc={q['startNpc']},mapID={q['mapID']},x={q['x']},y={q['y']},"
                f"rewards={rew_s}{extra_s}}}\n"
            )
        f.write("\nlocal P = {}\n")
        f.write("ns.QuestPrereqs = P\n\n")
        for pq in sorted(prereq_quests.keys()):
            p = prereq_quests[pq]
            extras = []
            if len(p["startNpcs"]) > 1:
                extras.append("startNpcs={" + ",".join(str(s) for s in p["startNpcs"]) + "}")
            if p["pre"]:
                extras.append("pre={" + ",".join(str(x) for x in p["pre"]) + "}")
            extra_s = ("," + ",".join(extras)) if extras else ""
            f.write(
                f"P[{pq}]={{name={lua_str(p['name'])},req={p['req']},side={p['side']},"
                f"startNpc={p['startNpc']},mapID={p['mapID']},x={p['x']},y={p['y']}{extra_s}}}\n"
            )
        f.write(f"\nns.QuestUpgradesMeta = {{ count = {len(kept_quests)}, prereqs = {len(prereq_quests)} }}\n")
    print(f"[build_gear_db] Wrote QuestUpgrades.lua: {len(kept_quests)} quests, {len(prereq_quests)} prereqs")

    # 6. Write GearForge/Data/Milestones.lua
    item_to_quests = defaultdict(list)
    for qid, q in kept_quests.items():
        for rid in q["rewards"]:
            item_to_quests[rid].append(qid)

    ms_path = os.path.join(OUT_DIR, "Milestones.lua")
    with open(ms_path, "w", encoding="utf-8") as f:
        f.write("-- Auto-generated by tools/build_gear_db.py (Forever 1.60.1 verified milestone quests).\n\n")
        f.write("local _, ns = ...\n")
        f.write("local M = {}\n")
        f.write("ns.Milestones = M\n\n")
        written_ms = 0
        for iid in sorted(CURATED_MILESTONES.keys()):
            if iid not in selected_items:
                print(f"WARNING: milestone item {iid} missing from Items!", file=sys.stderr)
                continue
            meta = CURATED_MILESTONES[iid]
            qids = sorted(item_to_quests.get(iid, []))
            q_s = "{" + ",".join(str(x) for x in qids) + "}"
            solo_s = "true" if meta["solo"] else "false"
            f.write(
                f"M[{iid}]={{name={lua_str(selected_items[iid]['name'])},quests={q_s},"
                f"keepUntil={meta['keepUntil']},solo={solo_s},tag={lua_str(meta['tag'])},"
                f"note={lua_str(meta['note'])}}}\n"
            )
            written_ms += 1
    print(f"[build_gear_db] Wrote Milestones.lua: {written_ms} curated milestones")

    # 7. Write GearForge/Data/NpcCoords.lua
    npc_path = os.path.join(OUT_DIR, "NpcCoords.lua")
    with open(npc_path, "w", encoding="utf-8") as f:
        f.write("-- Auto-generated by tools/build_gear_db.py (NPCs & Quest Objects referenced by QuestUpgrades).\n\n")
        f.write("local _, ns = ...\n")
        f.write("local N = {}\n")
        f.write("ns.NpcCoords = N\n\n")
        npc_cnt = 0
        for sid in sorted(referenced_starters):
            if sid == 0:
                continue
            nm, mid, x, y = resolve_starter(sid)
            f.write(f"N[{sid}]={{name={lua_str(nm)},mapID={mid},x={x},y={y}}}\n")
            npc_cnt += 1
        f.write(f"\nns.NpcCoordsMeta = {{ count = {npc_cnt} }}\n")
    print(f"[build_gear_db] Wrote NpcCoords.lua: {npc_cnt} starters")


if __name__ == "__main__":
    main()
