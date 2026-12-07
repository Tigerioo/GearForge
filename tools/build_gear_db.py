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

import json
import os
import re
import subprocess
import sys
from collections import defaultdict

ADDONS = "/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns"
ROOT = "/Users/tigerio/workspaces/wowaddons/GearForge"
OUT_DIR = os.path.join(ROOT, "GearForge", "Data")

sys.path.insert(0, os.path.join(ROOT, "tools"))
from forever_phase_filter import (
    UNRELEASED_RAID_INSTS,
    UNRELEASED_REP_FACTIONS,
    is_unreleased_quest,
    build_blocked_sets_from_codex,
)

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

# Known Classic / Forever 5-man dungeon uiMapIDs / AreaTableIDs
DUNGEON_MAP_IDS = {
    33, 34, 36, 43, 47, 48, 70, 90, 109, 129, 189, 209, 229, 230, 289, 329, 349, 389, 429,
    1459, 1460, 1461, 1463, 1464, 1465, 1466, 1467, 1468, 1469, 1470, 1471,
    1472, 1473, 1474, 1475, 1476, 1477, 1478, 1479, 1480, 1481, 1482, 1483,
    1484, 1485, 1486, 1487, 1488, 1489, 1490, 1491, 1492, 1493, 1494, 1495,
    1496, 1497, 1498, 1499, 1500,
    2959, 2970, 2974, 2994, 2998, 2999, 3001, 3039, 3065,
}

# Raid zone / map IDs (quests inside these are Raid Token / Raid Quests, NEVER solo!)
RAID_MAP_IDS = { 249, 309, 320, 409, 469, 509, 531, 533 }

DUNGEON_KEYWORDS_EN = (
    "scarlet monastery", "deadmines", "wailing caverns", "shadowfang",
    "blackfathom", "gnomeregan", "razorfen", "uldaman", "zul'farrak",
    "maraudon", "sunken temple", "atal'hakkar", "blackrock depths",
    "blackrock spire", "stratholme", "scholomance", "dire maul",
    "stockade", "ragefire", "drakkisath", "baron rivendare", "van cleef",
    "vancleef", "arugal", "thermaplugg", "amnennar", "princess theradras",
    "celebras", "gandling", "barov", "blackmaw", "shaper's terrace", "alcaz prison",
)
DUNGEON_KEYWORDS_ZH = (
    "血色修道院", "死亡矿井", "哀嚎洞穴", "影牙城堡", "黑暗深渊",
    "诺莫瑞根", "剃刀沼泽", "剃刀高地", "奥达曼", "祖尔法拉克",
    "玛拉顿", "神庙", "阿塔哈卡", "黑石深渊", "黑石塔",
    "斯坦索姆", "通灵学院", "厄运之槌", "暴风城监狱", "怒焰裂谷",
    "达基萨斯", "范克里夫", "阿鲁高", "瑟玛普拉格", "瑟莱德丝",
    "黑喉要塞", "造物者平台", "奥卡兹监狱", "沉没之城", "洛丹伦废墟",
)

RAID_QUEST_KEYWORDS_EN = (
    "ahn'qiraj", "naxxramas", "molten core", "blackwing lair", "zul'gurub",
    "onyxia", "nefarian", "cthun", "c'thun", "hakkar", "kel'thuzad",
    "ragnaros", "broodlord", "chromaggus", "vaelastrasz", "ossirian",
)
RAID_QUEST_KEYWORDS_ZH = (
    "奥妮克希亚", "熔火之心", "黑翼之巢", "祖尔格拉布", "安其拉", "纳克萨玛斯",
    "奈法利安", "克苏恩", "拉格纳罗斯", "哈卡", "克尔苏加德",
)

# Chinese names for Forever 1.60.1 custom quests missing from Polestar_zhCN
FOREVER_QUEST_ZH = {
    89228: "边境冬日渔讯",
    91610: "边境冬日渔讯",
    89015: "致命捕捞",
    91611: "致命捕捞",
}

# Verified 5-man Dungeon metadata & entrance coordinates (Classic + ALL 9 Forever 1.60.1 custom dungeons!)
DUNGEON_CATALOG = {
    "怒焰裂谷":          ("RFC",      13, 18, 1454, 52.0, 49.5),
    "领主之厅":          ("HALL",     13, 19, 1455, 28.3, 47.6),
    "洛丹伦废墟":        ("LORD",     15, 22, 1458, 72.8, 11.5),
    "哀嚎洞穴":          ("WC",       15, 25, 1413, 46.6, 35.7),
    "死亡矿井":          ("DM",       17, 26, 1436, 41.9, 72.8),
    "影牙城堡":          ("SFK",      22, 30, 1421, 45.0, 67.9),
    "暴风城监狱":        ("STK",      22, 30, 1453, 50.8, 67.0),
    "黑暗深渊":          ("BFD",      24, 32, 1440, 15.1, 13.2),
    "湿地挖掘场":        ("EXCV",     26, 33, 1437, 50.7, 61.1),
    "达拉然城":          ("DAL",      28, 36, 1416, 14.7, 63.0),
    "诺莫瑞根":          ("GNOM",     29, 38, 1426, 22.0, 38.7),
    "剃刀沼泽":          ("RFK",      29, 38, 1413, 42.5, 90.0),
    "血色修道院 - 墓地":  ("SM_GY",   28, 36, 1420, 85.2, 31.3),
    "血色修道院 - 图书馆":("SM_LIB",  32, 39, 1420, 85.2, 31.3),
    "血色修道院 - 军械库":("SM_ARM",  34, 42, 1420, 85.2, 31.3),
    "血色修道院 - 大教堂":("SM_CAT",  36, 44, 1420, 85.2, 31.3),
    "血色修道院":        ("SM",       28, 44, 1420, 85.2, 31.3),
    "沉没之城":          ("DROWN",    35, 42, 1434, 21.6, 27.7),
    "剃刀高地":          ("RFD",      37, 46, 1413, 49.8, 93.0),
    "克罗多克要塞":      ("KROL",     40, 48, 2548, 37.5, 38.2),
    "奥达曼":            ("ULD",      41, 51, 1418, 67.8, 44.4),
    "祖尔法拉克":        ("ZF",       44, 54, 1446, 39.8, 21.8),
    "玛拉顿":            ("MARA",     46, 55, 1443, 31.0, 60.8),
    "奥卡兹监狱":        ("ALCAZ",    48, 55, 1445, 75.4, 13.9),
    "沉没的神庙":        ("ST",       50, 56, 1435, 69.9, 53.5),
    "黑石深渊":          ("BRD",      52, 60, 1427, 34.8, 85.3),
    "黑喉要塞":          ("BMAW",     55, 60, 1447, 35.0, 23.5),
    "黑石塔下层":        ("LBRS",     55, 60, 1427, 34.8, 85.3),
    "黑石塔上层":        ("UBRS",     58, 60, 1427, 34.8, 85.3),
    "厄运之槌 - 东":     ("DM_E",     55, 60, 1444, 62.3, 25.5),
    "厄运之槌 - 西":     ("DM_W",     57, 60, 1444, 62.3, 25.5),
    "厄运之槌 - 北":     ("DM_N",     57, 60, 1444, 62.3, 25.5),
    "厄运之槌":          ("DM_ALL",   55, 60, 1444, 62.3, 25.5),
    "通灵学院":          ("SCHO",     58, 60, 1422, 69.9, 74.0),
    "斯坦索姆（主门）":  ("STRAT",    58, 60, 1423, 26.3, 18.3),
    "斯坦索姆（后门）":  ("STRAT_UD", 58, 60, 1423, 48.0, 21.8),
    "造物者平台":        ("SHAPER",   58, 60, 1449, 48.2, 5.5),
}

# Map Polestar_Codex 5-man instance slug -> Chinese name in DUNGEON_CATALOG
CODEX_DUNG_ZH = {
    "ragefire-chasm":           "怒焰裂谷",
    "the-hall-of-thanes":       "领主之厅",
    "ruins-of-lordaeron":       "洛丹伦废墟",
    "wailing-caverns":          "哀嚎洞穴",
    "deadmines":                "死亡矿井",
    "shadowfang-keep":          "影牙城堡",
    "stormwind-stockade":       "暴风城监狱",
    "blackfathom-deeps":        "黑暗深渊",
    "excavation-site-wetlands": "湿地挖掘场",
    "city-of-dalaran":          "达拉然城",
    "gnomeregan":               "诺莫瑞根",
    "razorfen-kraul":           "剃刀沼泽",
    "scarlet-monastery":        "血色修道院",
    "the-drowned-city":         "沉没之城",
    "razorfen-downs":           "剃刀高地",
    "kroldok-stronghold":       "克罗多克要塞",
    "uldaman":                  "奥达曼",
    "zulfarrak":                "祖尔法拉克",
    "maraudon":                 "玛拉顿",
    "alcaz-prison":             "奥卡兹监狱",
    "sunken-temple":            "沉没的神庙",
    "blackrock-depths":         "黑石深渊",
    "blackmaw-hold":            "黑喉要塞",
    "blackrock-spire":          "黑石塔下层",
    "dire-maul":                "厄运之槌",
    "scholomance":              "通灵学院",
    "stratholme":               "斯坦索姆（主门）",
    "the-shapers-terrace":      "造物者平台",
}

# Verified Classic Raids (Lv.60 Endgame)
# WoW: Forever 1.60.1 Phase 1 Raids ONLY (opens 2026-12-10 CN: 深穴 10人 / 海加尔峰 20人 / 奥妮克希亚 40人).
# Classic Raid Remake (MC / BWL / ZG / AQ20 / AQ40 / Naxx) does NOT open until Summer 2027!
RAID_CATALOG = {
    "onyxias-lair": ("ONY", "奥妮克希亚的巢穴(12/10)", 40, 1445, 52.6, 76.8),
}

STANDING_ZH = { 4: "中立", 5: "友善", 6: "尊敬", 7: "崇敬", 8: "崇拜" }

# Alliance vs Horde PvP Rank title prefixes (prevents Horde PvP gear ever showing to Alliance & vice-versa!)
ALLIANCE_PVP_PREFIXES = (
    "骑士", "少校", "司令", "元帅", "大元帅", "中尉", "护卫骑士", "士官长", "下士", "中士的",
)
HORDE_PVP_PREFIXES = (
    "军团士兵", "百夫长", "勇士", "血卫士", "石头守卫", "督军", "高阶督军", "将军", "斥候", "步兵",
)

# Chinese translations for all Classic / Forever 5-man boss names that lack zhCN strings in Codex
EN_BOSS_ZH = {
    "Azshir the Sleepless": "永醒的艾希尔",
    "Baelog": "巴尔洛戈",
    "Bannok Grimaxe": "班诺克·巨斧",
    "Blind Hunter": "盲眼猎手",
    "Bruegal Ironknuckle": "布鲁高·铁拳",
    "Burning Felguard": "燃烧地狱卫士",
    "Chest of The Seven": "七贤宝箱",
    "Crystal Fang": "水晶之牙",
    "Dark Iron Ambassador": "黑铁大使",
    "Death Knight Darkreaver": "死亡骑士达克雷尔",
    "Deviate Faerie Dragon": "变异精灵龙",
    "Dragonmaw Saboteur": "龙喉破坏者",
    "Dustwraith": "灰尘怨灵",
    "Earthcaller Halmgar": "唤地者哈穆加",
    "Fallen Champion": "死灵勇士",
    "Ghok Bashguud": "霍克·巴什古德",
    "Goraluk Anvilcrack": "古拉鲁克",
    "Guzzler": "黑铁酒吧",
    "Gyth": "盖斯",
    "Ironspine": "铁脊死灵",
    "Jed Runewatcher": "杰德",
    "Kirtonos the Herald": "传令官基尔图诺斯",
    "Marsh Crocolisk": "沼泽鳄鱼",
    "Meshlok the Harvester": "收割者麦什洛克",
    "Miner Johnson": "矿工约翰森",
    "Ogom the Wretched": "可悲的奥戈姆",
    "Olaf": "奥拉夫",
    "Panzor the Invincible": "无敌的潘佐尔",
    "Ras Frostwhisper": "莱斯·霜语",
    "Scarlet Commander Mograine": "血色指挥官莫格莱尼",
    "Sneed's Shredder": "斯尼德的伐木机",
    "Solakar Flamewreath": "索拉卡·火冠",
    "Spawn of Hakkar": "哈卡的后代",
    "Spider": "副本蜘蛛首领",
    "Spirestone Battle Lord": "尖石统帅",
    "Spirestone Butcher": "尖石屠夫",
    "Spirestone Lord Magus": "尖石首席法师",
    "The Baron": "瑞文戴尔男爵",
    "Tribute": "厄运北贡品箱",
    "Verek": "维雷克",
    "Zerillis": "泽雷利斯",
    "秩序竞技场: Anub'shiah": "秩序竞技场 · 阿努希尔",
    "秩序竞技场: Eviscerator": "秩序竞技场 · 剜眼者",
    "秩序竞技场: Gorosh the Dervish": "秩序竞技场 · 修行者高罗什",
    "秩序竞技场: Grizzle": "秩序竞技场 · 格里兹尔",
    "秩序竞技场: Hedrum the Creeper": "秩序竞技场 · 爬行者赫杜姆",
    "秩序竞技场: Ok'thor the Breaker": "秩序竞技场 · 破坏者奥科索尔",
}


def localize_boss_name(name: str) -> str:
    s = sanitize(name or "")
    if not s:
        return "副本首领"
    return EN_BOSS_ZH.get(s, s)


# Known BoP crafted class-specific epics (never sold on AH)
BOP_CRAFTED_IDS = {
    14152, 14153, 14154, # Robe of the Archmage / Void / Truefaith Vestments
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
    # Forever 1.60.1 Pre-BiS Solo Quest Gems (Lv.50-60)
    260212: {
        "keepUntil": 60, "solo": True, "tag": "治疗/暗牧神帽",
        "note": "无限服艾萨拉两步单人任务【边境冬日渔讯 -> 致命捕捞】必拿神帽，+17智+17精+37治疗+23暗伤，带10条冬鱿鱼即可轻松拿到！",
    },
    16058: {
        "keepUntil": 60, "solo": False, "tag": "治疗准毕业戒",
        "note": "东瘟疫之地经典任务链【爱与家庭】终章奖励，治疗职业团本准毕业戒指。",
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


def is_raid_quest(qid: int, en_title: str, zh_title: str, map_id: int, rewards: list, all_items: dict, cq: dict, codex_npcs: dict) -> bool:
    if map_id in RAID_MAP_IDS:
        return True
    if cq:
        if cq.get("zone") in RAID_MAP_IDS:
            return True
        if cq.get("repFaction") == 910: # Brood of Nozdormu (AQ40 T2.5)
            return True
        for nid in cq.get("startNpcs") or []:
            nrec = codex_npcs.get(str(nid))
            if nrec and nrec.get("instance") in RAID_CATALOG:
                return True
    low = (en_title or "").lower()
    for kw in RAID_QUEST_KEYWORDS_EN:
        if kw in low:
            return True
    for kw in RAID_QUEST_KEYWORDS_ZH:
        if kw in (zh_title or ""):
            return True
    # Naxx T3 / AQ40 T2.5 / AQ20 / ZG epic token turn-ins (ilvl >= 71 epic quest rewards)
    if rewards and all(
        (iid in all_items and all_items[iid]["q"] >= 4 and all_items[iid]["ilvl"] >= 71)
        for iid in rewards
    ):
        return True
    return False


def is_dungeon_quest(en_title: str, zh_title: str, map_id: int, rewards: list, cq: dict = None, codex_npcs: dict = None) -> bool:
    for r in rewards:
        if r in CURATED_MILESTONES and CURATED_MILESTONES[r]["solo"] is False:
            return True
        if r in CURATED_MILESTONES and CURATED_MILESTONES[r]["solo"] is True:
            return False
    if map_id in DUNGEON_MAP_IDS:
        return True
    if cq and codex_npcs:
        for nid in cq.get("startNpcs") or []:
            nrec = codex_npcs.get(str(nid))
            if nrec and nrec.get("instance") in CODEX_DUNG_ZH:
                return True
    low = (en_title or "").lower()
    for kw in DUNGEON_KEYWORDS_EN:
        if kw in low:
            return True
    for kw in DUNGEON_KEYWORDS_ZH:
        if kw in (zh_title or ""):
            return True
    return False


def infer_pvp_side(name: str, fallback_side: int) -> int:
    if fallback_side in (1, 2):
        return fallback_side
    for p in ALLIANCE_PVP_PREFIXES:
        if p in name:
            return 1
    for p in HORDE_PVP_PREFIXES:
        if p in name:
            return 2
    return fallback_side or 3


def is_boe_candidate(iid: int, item: dict, src_map: dict, gear_src: dict, citem: dict) -> bool:
    if item["inv"] not in EQUIP_INV_TYPES:
        return False
    if item["q"] < 2 or item["q"] > 4:
        return False
    if iid in BOP_CRAFTED_IDS:
        return False
    # Never treat quest rewards as AH BOE
    if iid in src_map and src_map[iid].startswith("q"):
        return False

    # Use authoritative Polestar_Codex source truth table first (eliminates ALL PvP/Rep/Raid/Nosource pollution!)
    if citem is not None:
        if citem.get("status") in ("retired", "nosource"):
            return False
        if citem.get("pvp") or citem.get("rep") or citem.get("quest") or citem.get("raidInst") or citem.get("dungInst"):
            return False
        if citem.get("world"):
            return True
        if citem.get("craft"):
            # Crafted class-locked BoP epics (e.g. Robe of the Archmage) are excluded
            if item["q"] >= 4 and item["clsM"] > 0 and item["uniq"]:
                return False
            return True
        if citem.get("vendor"):
            return False

    # Secondary check from DungeonsForeverGear
    gsrc = gear_src.get(iid, "")
    if gsrc:
        prefix = gsrc.split("|")[0]
        if prefix.startswith(("世界掉落", "锻造", "制皮", "裁缝", "工程学", "炼金", "附魔")):
            if item["q"] >= 4 and item["uniq"] and not prefix.startswith("世界掉落"):
                return False
            return True
        if prefix.startswith(("任务奖励", "首领掉落", "多个首领", "Tribute", "商人", "声望", "荣誉")):
            return False
        if prefix in ("瑞文戴尔男爵", "达基萨斯将军", "黑暗院长加丁", "稀有掉落"):
            return False
        if prefix.startswith("怪物掉落") and item["req"] > 0 and item["q"] <= 3 and not item["uniq"]:
            return True
        return False

    # Strict fallback: only non-unique items with explicit req level and no Codex entry
    if citem is not None:
        return False
    if item["req"] <= 0 or (item["q"] == 4 and item["uniq"]):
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


def load_codex_export():
    script = os.path.join(ROOT, "tools", "export_codex.lua")
    raw = subprocess.check_output(["luajit", script])
    return json.loads(raw)


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    print("[build_gear_db] Exporting authoritative Forever 1.60.1 Polestar_Codex...")
    codex = load_codex_export()
    codex_quests = codex.get("quests", {})
    codex_items = codex.get("items", {})
    codex_npcs = codex.get("npcs", {})
    codex_objs = codex.get("objs", {})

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

    web_item_names = {}
    web_names_path = os.path.join(ROOT, "tools", "forever_zh_item_cache.json")
    if os.path.exists(web_names_path):
        try:
            web_item_names = {int(k): v for k, v in json.load(open(web_names_path, encoding="utf-8")).items() if v}
        except Exception:
            web_item_names = {}

    def item_zh_name(iid: int) -> str:
        n = zh_names["item"].get(iid) or gear_zh_names.get(iid) or forever_en_names.get(iid) or web_item_names.get(iid)
        if not n or n.startswith("OLD"):
            n = f"装备 #{iid}"
        return sanitize(n)

    def quest_zh_name(qid: int, fallback: str = "") -> str:
        return sanitize(FOREVER_QUEST_ZH.get(qid) or zh_names["quest"].get(qid) or fallback or f"任务 #{qid}")

    def resolve_starter(eid: int):
        """Return (name, mapID, x, y) for NPC (eid > 0) or Object (eid < 0), checking QuestDB AND Codex."""
        if eid > 0:
            rec = npcs.get(eid)
            crec = codex_npcs.get(str(eid))
            zh = zh_names["npc"].get(eid) or (crec["name"] if crec and crec.get("name") else None) or (rec["name"] if rec else f"NPC #{eid}")
            if rec and rec["pts"]:
                map_id, _frame, x, y = rec["pts"][0]
                return sanitize(zh), map_id, round(x, 1), round(y, 1)
            if crec and crec.get("map", 0) > 0:
                return sanitize(zh), int(crec["map"]), round(float(crec.get("x", 0)), 1), round(float(crec.get("y", 0)), 1)
            return sanitize(zh), 0, 0.0, 0.0
        else:
            oid = -eid
            rec = objs.get(oid)
            crec = codex_objs.get(str(oid))
            zh = zh_names["object"].get(oid) or (crec["name"] if crec and crec.get("name") else None) or (rec["name"] if rec else f"目标物件 #{oid}")
            if rec and rec["pts"]:
                map_id, _frame, x, y = rec["pts"][0]
                return sanitize(zh), map_id, round(x, 1), round(y, 1)
            if crec and crec.get("map", 0) > 0:
                return sanitize(zh), int(crec["map"]), round(float(crec.get("x", 0)), 1), round(float(crec.get("y", 0)), 1)
            return sanitize(zh), 0, 0.0, 0.0

    # Build authoritative Forever 1.60.1 unreleased Classic Raid & Pre-Raid blocked ID sets
    unreleased_ids, preraid_blocked_ids = build_blocked_sets_from_codex(codex_items)
    blocked_cache_path = os.path.join(ROOT, "tools", "forever_blocked_cache.json")
    with open(blocked_cache_path, "w", encoding="utf-8") as bcf:
        json.dump({
            "unreleased_ids": sorted(unreleased_ids),
            "preraid_blocked_ids": sorted(preraid_blocked_ids),
        }, bcf)

    # 1. Merge ALL quests from Polestar_Codex (excl. unreleased MC/BWL/ZG/AQ/Naxx raid quests!) + Forever.lua
    all_quest_ids = sorted(set(leveling_quests.keys()) | {int(k) for k in codex_quests.keys()})
    quest_reward_ids = set()
    kept_quests = {}
    referenced_starters = set()

    for qid in all_quest_ids:
        lq = leveling_quests.get(qid)
        cq = codex_quests.get(str(qid))
        qmeta = qdb.get(qid, {})

        # Union reward choices & fixed rewards from Codex + RegisterLeveling
        choices = list((cq.get("choices") if cq else []) or (lq["choices"] if lq else []))
        fixed = list((cq.get("rewards") if cq else []) or (lq["fixed"] if lq else []))
        if lq:
            for x in lq["choices"]:
                if x not in choices:
                    choices.append(x)
            for x in lq["fixed"]:
                if x not in fixed:
                    fixed.append(x)

        raw_rewards = []
        seen_r = set()
        for iid in choices + fixed:
            if iid in unreleased_ids:
                continue
            if iid not in seen_r and iid in all_items and all_items[iid]["inv"] in EQUIP_INV_TYPES:
                if has_meaningful_stats(all_items[iid]):
                    seen_r.add(iid)
                    raw_rewards.append(iid)
        if not raw_rewards:
            continue

        # Build unified starter list (NPCs positive, Objects negative)
        starts = []
        for s in (qmeta.get("starts") or []):
            if s not in starts:
                starts.append(s)
        if cq:
            for nid in (cq.get("startNpcs") or []):
                if nid not in starts:
                    starts.append(nid)
            for oid in (cq.get("startObjs") or []):
                if -oid not in starts:
                    starts.append(-oid)

        start_npc = starts[0] if starts else 0
        map_id, x, y = 0, 0.0, 0.0
        for s_id in starts:
            _nm, sm, sx, sy = resolve_starter(s_id)
            referenced_starters.add(s_id)
            if map_id == 0 and sm > 0:
                start_npc, map_id, x, y = s_id, sm, sx, sy

        if map_id == 0 and cq and cq.get("zone", 0) > 0:
            map_id = int(cq["zone"])
        if map_id == 0 and qmeta.get("zone", 0) > 0:
            map_id = int(qmeta["zone"])

        en_title = (cq and cq.get("enTitle")) or (lq and lq["enTitle"]) or qmeta.get("title", "")
        zh_title = quest_zh_name(qid, en_title)

        # Skip unreleased Classic Raid quests (MC/BWL/ZG/AQ/Naxx; keep Onyxia Dec 10 P1 quests!)
        if is_unreleased_quest(zh_title, en_title, map_id):
            continue

        raid_q = is_raid_quest(qid, en_title, zh_title, map_id, raw_rewards, all_items, cq, codex_npcs)
        dungeon_q = (not raid_q) and (
            bool(lq and lq["dungeon"]) or is_dungeon_quest(en_title, zh_title, map_id, raw_rewards, cq, codex_npcs)
        )

        # Merge prerequisite list (Codex pre -> QuestDB preAll/pre -> Codex preAny)
        pre_list = []
        for src_p in ((cq.get("pre") if cq else None), qmeta.get("preAll"), qmeta.get("pre"), (cq.get("preAny") if cq else None)):
            if src_p:
                pre_list = list(src_p)
                break

        lvl = (cq and cq.get("lvl")) or (lq and lq["lvl"]) or qmeta.get("lvl", 0)
        req = (cq and cq.get("req")) or (lq and lq["req"]) or qmeta.get("req", 0)
        side = (cq and cq.get("side")) if (cq and cq.get("side") in (1, 2)) else (
            (lq and lq["side"]) if (lq and lq["side"] in (1, 2)) else qmeta.get("side", 3)
        )
        req_cls = (cq and cq.get("classes")) or (lq and lq["reqClass"]) or qmeta.get("classes", 0)

        kept_quests[qid] = {
            "name": zh_title,
            "lvl": int(lvl or 0),
            "req": int(req or 0),
            "side": int(side or 3),
            "reqClass": int(req_cls or 0),
            "dungeon": bool(dungeon_q),
            "raid": bool(raid_q),
            "startNpc": start_npc,
            "startNpcs": starts[:6],
            "mapID": int(map_id or 0),
            "x": x,
            "y": y,
            "pre": pre_list[:4],
            "rewards": raw_rewards,
            "choice": len(choices) > 0,
        }
        quest_reward_ids.update(raw_rewards)

    # 2. Recursively collect prerequisite quests (from BOTH QuestDB & Polestar_Codex, depth 8)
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
        cq = codex_quests.get(str(pq))
        if not qmeta and not cq:
            continue
        starts = []
        for s in ((qmeta.get("starts") if qmeta else None) or []):
            if s not in starts:
                starts.append(s)
        if cq:
            for nid in (cq.get("startNpcs") or []):
                if nid not in starts:
                    starts.append(nid)
            for oid in (cq.get("startObjs") or []):
                if -oid not in starts:
                    starts.append(-oid)

        start_npc = starts[0] if starts else 0
        map_id, x, y = 0, 0.0, 0.0
        for s_id in starts:
            _nm, sm, sx, sy = resolve_starter(s_id)
            referenced_starters.add(s_id)
            if map_id == 0 and sm > 0:
                start_npc, map_id, x, y = s_id, sm, sx, sy
        if map_id == 0 and cq and cq.get("zone", 0) > 0:
            map_id = int(cq["zone"])
        if map_id == 0 and qmeta and qmeta.get("zone", 0) > 0:
            map_id = int(qmeta["zone"])

        sub_pre = []
        for src_p in ((cq.get("pre") if cq else None), (qmeta.get("preAll") if qmeta else None), (qmeta.get("pre") if qmeta else None)):
            if src_p:
                sub_pre = list(src_p)
                break
        en_t = (cq and cq.get("enTitle")) or (qmeta and qmeta.get("title", "")) or ""
        side = (cq and cq.get("side")) if (cq and cq.get("side") in (1, 2)) else (qmeta.get("side", 3) if qmeta else 3)
        req = (cq and cq.get("req")) or (qmeta.get("req", 0) if qmeta else 0)
        prereq_quests[pq] = {
            "name": quest_zh_name(pq, en_t),
            "req": int(req or 0),
            "side": int(side or 3),
            "startNpc": start_npc,
            "startNpcs": starts[:6],
            "mapID": int(map_id or 0),
            "x": x,
            "y": y,
            "pre": sub_pre[:4],
        }
        for next_pq in sub_pre:
            if next_pq not in visited_pre:
                frontier.append((next_pq, depth + 1))

    # 3. Build unified Items + 28 5-Man Dungeons + 7 Raids + Rep/PvP Special Sources + Clean AH BOE!
    selected_items = {}
    boe_by_inv = defaultdict(list)
    dungeon_drops = {}
    dungeon_by_inv = defaultdict(list)
    raid_drops = {}
    raid_by_inv = defaultdict(list)
    special_sources = {}
    special_by_inv = defaultdict(list)

    # Load cached Forever BiS & Sets/PVP item IDs so 100% of BiS/Set/Rank/BG items exist in Items.lua
    bis_item_ids = set()
    bis_cache_path = os.path.join(ROOT, "tools", "forever_bis_cache.json")
    if os.path.exists(bis_cache_path):
        try:
            with open(bis_cache_path, "r", encoding="utf-8") as bf:
                bis_cache = json.load(bf)
                bis_item_ids = {int(x) for x in bis_cache.get("all_bis_item_ids", [])}
        except Exception:
            bis_item_ids = set()

    sets_pvp_synth = {}
    sets_pvp_cache_path = os.path.join(ROOT, "tools", "forever_sets_pvp_cache.json")
    if os.path.exists(sets_pvp_cache_path):
        try:
            with open(sets_pvp_cache_path, "r", encoding="utf-8") as sf:
                sp_cache = json.load(sf)
                bis_item_ids.update(int(x) for x in sp_cache.get("all_extra_item_ids", []))
                sets_pvp_synth = sp_cache.get("synthetic_item_meta", {}) or {}
        except Exception:
            sets_pvp_synth = {}

    for iid, item in sorted(all_items.items()):
        # Hard phase gate: NEVER leak unreleased Classic Raids (MC/BWL/ZG/AQ20/AQ40/Naxx), ZG/AQ rep, or World Bosses!
        if iid in unreleased_ids:
            continue
        citem = codex_items.get(str(iid))
        is_quest_rew = (iid in quest_reward_ids) or (iid in CURATED_MILESTONES)
        is_bis_item = iid in bis_item_ids
        meaningful = has_meaningful_stats(item)
        name = item_zh_name(iid)

        # Skip retired / nosource items unless explicitly awarded by an active quest or in BiS lists
        if not is_quest_rew and not is_bis_item and citem and citem.get("status") in ("retired", "nosource"):
            continue
        if not is_quest_rew and not is_bis_item and (name.startswith("装备 #") or "TEST" in name.upper() or "PH " in name.upper()):
            continue

        # 3a. 5-Man Dungeon Boss Drops (prefer wing-specific DungeonsForeverGear label, enriched with ALL Codex 28 dungeons!)
        dung_rec = None
        if item["inv"] in EQUIP_INV_TYPES and item["q"] >= 2 and meaningful:
            gsrc = gear_src.get(iid, "")
            if "|" in gsrc:
                boss, dzone = gsrc.split("|", 1)
                if dzone in DUNGEON_CATALOG and not boss.startswith(("任务奖励", "商人", "世界掉落")):
                    dkey, dmin, dmax, dmap, dx, dy = DUNGEON_CATALOG[dzone]
                    dung_rec = { "dungeon": dzone, "boss": localize_boss_name(boss), "key": dkey, "minLv": dmin, "maxLv": dmax }
            if not dung_rec and citem and citem.get("dungInst") in CODEX_DUNG_ZH:
                dzone = CODEX_DUNG_ZH[citem["dungInst"]]
                dkey, dmin, dmax, dmap, dx, dy = DUNGEON_CATALOG[dzone]
                dung_rec = { "dungeon": dzone, "boss": localize_boss_name(citem.get("dungBoss") or "副本首领"), "key": dkey, "minLv": dmin, "maxLv": dmax }

        # 3b. 7 Classic Raid Boss Drops (Lv.60 Endgame)
        raid_rec = None
        if not dung_rec and item["inv"] in EQUIP_INV_TYPES and item["q"] >= 3 and meaningful:
            if citem and citem.get("raidInst") in RAID_CATALOG:
                rkey, rname, rsize, rmap, rx, ry = RAID_CATALOG[citem["raidInst"]]
                raid_rec = { "raid": rname, "boss": sanitize(citem.get("raidBoss") or "团本首领"), "key": rkey, "size": rsize }

        # 3c. Reputation & Own-Faction PvP Rank Gear (NEVER mixed into AH BOE!)
        spec_rec = None
        if not is_quest_rew and not dung_rec and not raid_rec and item["inv"] in EQUIP_INV_TYPES and item["q"] >= 2 and meaningful:
            if citem and citem.get("pvp"):
                pinfo = citem["pvp"]
                side = infer_pvp_side(name, int(pinfo.get("side") or 3))
                rk = int(pinfo.get("rank") or 0)
                lbl = f"PvP 军衔{rk}" if rk > 0 else "PvP 荣誉军衔"
                spec_rec = { "kind": "pvp", "side": side, "rank": rk, "label": lbl }
            elif citem and citem.get("rep") and not citem.get("craft"):
                rinfo = citem["rep"]
                st_zh = STANDING_ZH.get(int(rinfo.get("standing") or 5), "友善")
                fname = sanitize(rinfo.get("name") or "阵营声望")
                spec_rec = { "kind": "rep", "side": int(rinfo.get("side") or 3), "faction": fname, "standing": st_zh, "label": f"{fname} · {st_zh}" }
            elif iid in BOP_CRAFTED_IDS or (citem and citem.get("craft") and item["q"] >= 4 and item["clsM"] > 0 and item["uniq"]):
                spec_rec = { "kind": "craft", "side": 3, "label": "专业拾绑制造" }

        # 3d. Clean AH BOE check (zero PvP/Rep/Raid/Quest/Nosource pollution!)
        is_boe = (not is_quest_rew) and (not dung_rec) and (not raid_rec) and (not spec_rec) and meaningful and is_boe_candidate(iid, item, src_map, gear_src, citem)

        # 3e. Keep all remaining valid equippable gear (q>=2, active/non-retired: Legendaries, World Bosses, Vendor & BoP drops)
        #     so Global Gear Search truly covers EVERY real piece of equipment without polluting AH/Dungeon/Raid pools!
        is_searchable_extra = (
            not is_quest_rew and not is_boe and not dung_rec and not raid_rec and not spec_rec
            and item["inv"] in EQUIP_INV_TYPES
            and ((item["q"] >= 2 and meaningful) or is_bis_item)
            and iid not in (13262, 17142, 17782, 17783, 18582, 18583, 18584) # unobtainable GM/cut legendaries
        )

        if not is_quest_rew and not is_boe and not dung_rec and not raid_rec and not spec_rec and not is_searchable_extra:
            continue

        rec = dict(item)
        rec["boe"] = bool(is_boe)
        rec["dung"] = bool(dung_rec)
        rec["raid"] = bool(raid_rec)
        rec["name"] = name
        selected_items[iid] = rec
        if rec["boe"]:
            boe_by_inv[rec["inv"]].append((rec["req"], rec["ilvl"], iid))
        if dung_rec:
            dungeon_drops[iid] = dung_rec
            dungeon_by_inv[rec["inv"]].append((dung_rec["minLv"], rec["ilvl"], iid))
        if raid_rec:
            raid_drops[iid] = raid_rec
            raid_by_inv[rec["inv"]].append((rec["ilvl"], iid))
        if spec_rec:
            special_sources[iid] = spec_rec
            special_by_inv[rec["inv"]].append((rec["ilvl"], iid))

    # 3f. Inject newest Forever 1.60.1 set items (e.g. Hyjal T1 #280xxx) not yet in Polestar_ItemDB
    for iid_s, meta in sets_pvp_synth.items():
        iid = int(iid_s)
        if iid not in selected_items:
            selected_items[iid] = {
                "inv": int(meta.get("inv") or 5),
                "ilvl": int(meta.get("ilvl") or 66),
                "req": int(meta.get("req") or 60),
                "q": int(meta.get("q") or 4),
                "cls": int(meta.get("cls") or 4),
                "sub": int(meta.get("sub") or 0),
                "clsM": int(meta.get("clsM") or 0),
                "uniq": False,
                "boe": False,
                "dung": False,
                "raid": False,
                "name": sanitize(meta.get("name") or f"装备 #{iid}"),
                "stats": {},
            }

    for inv in boe_by_inv:
        boe_by_inv[inv].sort()
    for inv in dungeon_by_inv:
        dungeon_by_inv[inv].sort()
    for inv in raid_by_inv:
        raid_by_inv[inv].sort(reverse=True)
    for inv in special_by_inv:
        special_by_inv[inv].sort(reverse=True)

    # 4. Write GearForge/Data/Items.lua
    items_path = os.path.join(OUT_DIR, "Items.lua")
    with open(items_path, "w", encoding="utf-8") as f:
        f.write("-- Auto-generated by tools/build_gear_db.py from WoW: Forever 1.60.1 local sources + Polestar_Codex.\n")
        f.write("-- Do not hand-edit; run `python3 tools/build_gear_db.py` to rebuild.\n\n")
        f.write("local _, ns = ...\n")
        f.write("local I = {}\n")
        f.write("ns.Items = I\n\n")
        boe_cnt = q_cnt = d_cnt = r_cnt = 0
        for iid in sorted(selected_items.keys()):
            it = selected_items[iid]
            if it["boe"]: boe_cnt += 1
            if iid in quest_reward_ids: q_cnt += 1
            if it.get("dung"): d_cnt += 1
            if it.get("raid"): r_cnt += 1
            extra = []
            if it["clsM"]: extra.append(f"clsM={it['clsM']}")
            if it["uniq"]: extra.append("uniq=true")
            if it["boe"]: extra.append("boe=true")
            if it.get("dung"): extra.append("dung=true")
            if it.get("raid"): extra.append("raid=true")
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
            f"ns.ItemsMeta = {{ total = {len(selected_items)}, questItems = {q_cnt}, boeItems = {boe_cnt}, dungeonItems = {d_cnt}, raidItems = {r_cnt}, specialItems = {len(special_sources)} }}\n"
        )
    print(f"[build_gear_db] Wrote Items.lua: {len(selected_items)} items (quest={q_cnt}, boe={boe_cnt}, dungeon={d_cnt}, raid={r_cnt}, rep/pvp={len(special_sources)})")

    # 4.5 Write GearForge/Data/DungeonDrops.lua (5-Man Dungeons + 7 Raids + Rep/PvP Sources, zero .toc change!)
    dung_path = os.path.join(OUT_DIR, "DungeonDrops.lua")
    with open(dung_path, "w", encoding="utf-8") as f:
        f.write("-- Auto-generated by tools/build_gear_db.py (Classic & Forever 1.60.1 5-Man Dungeons, Raids, Rep & PvP).\n\n")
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

        # Raids (7 Classic Raids)
        f.write("ns.RaidEntrances = {\n")
        for _slug, (rkey, rname, rsize, rmap, rx, ry) in sorted(RAID_CATALOG.items(), key=lambda kv: kv[1][0]):
            f.write(
                f"\t[{lua_str(rkey)}] = {{name={lua_str(rname)},size={rsize},mapID={rmap},x={rx},y={ry}}},\n"
            )
        f.write("}\n\n")
        f.write("local R = {}\n")
        f.write("ns.RaidDrops = R\n\n")
        for iid in sorted(raid_drops.keys()):
            rr = raid_drops[iid]
            f.write(
                f"R[{iid}]={{raid={lua_str(rr['raid'])},boss={lua_str(rr['boss'])},key={lua_str(rr['key'])},size={rr['size']}}}\n"
            )
        f.write("\nns.RaidByInv = {\n")
        for inv in sorted(raid_by_inv.keys()):
            ids_str = ",".join(str(t[1]) for t in raid_by_inv[inv])
            f.write(f"\t[{inv}] = {{{ids_str}}},\n")
        f.write("}\n\n")

        # Reputation & PvP Rank Gear (strictly faction-tagged!)
        f.write("local S = {}\n")
        f.write("ns.SpecialSources = S\n\n")
        for iid in sorted(special_sources.keys()):
            sp = special_sources[iid]
            if sp["kind"] == "pvp":
                f.write(f"S[{iid}]={{kind=\"pvp\",side={sp['side']},rank={sp['rank']},label={lua_str(sp['label'])}}}\n")
            elif sp["kind"] == "craft":
                f.write(f"S[{iid}]={{kind=\"craft\",side={sp['side']},label={lua_str(sp['label'])}}}\n")
            else:
                f.write(f"S[{iid}]={{kind=\"rep\",side={sp['side']},faction={lua_str(sp['faction'])},standing={lua_str(sp['standing'])},label={lua_str(sp['label'])}}}\n")
        f.write("\nns.SpecialByInv = {\n")
        for inv in sorted(special_by_inv.keys()):
            ids_str = ",".join(str(t[1]) for t in special_by_inv[inv])
            f.write(f"\t[{inv}] = {{{ids_str}}},\n")
        f.write("}\n\n")

        f.write(
            f"ns.DungeonDropsMeta = {{ count = {len(dungeon_drops)}, dungeons = {len(DUNGEON_CATALOG)}, raids = {len(raid_drops)}, special = {len(special_sources)} }}\n"
        )
    print(f"[build_gear_db] Wrote DungeonDrops.lua: {len(dungeon_drops)} 5-man drops ({len(DUNGEON_CATALOG)} wings), {len(raid_drops)} raid drops, {len(special_sources)} rep/pvp items")

    # 5. Write GearForge/Data/QuestUpgrades.lua
    quests_path = os.path.join(OUT_DIR, "QuestUpgrades.lua")
    with open(quests_path, "w", encoding="utf-8") as f:
        f.write("-- Auto-generated by tools/build_gear_db.py from WoW: Forever 1.60.1 local sources + Polestar_Codex.\n\n")
        f.write("local _, ns = ...\n")
        f.write("local Q = {}\n")
        f.write("ns.QuestUpgrades = Q\n\n")
        raid_q_cnt = 0
        for qid in sorted(kept_quests.keys()):
            q = kept_quests[qid]
            rew_s = "{" + ",".join(str(r) for r in q["rewards"]) + "}"
            pre_s = "{" + ",".join(str(p) for p in q["pre"]) + "}"
            extras = []
            if q["reqClass"]: extras.append(f"reqClass={q['reqClass']}")
            if q["raid"]:
                extras.append("raid=true")
                raid_q_cnt += 1
            if q["dungeon"]: extras.append("dungeon=true")
            if q["choice"]: extras.append("choice=true")
            if len(q["startNpcs"]) > 1:
                extras.append("startNpcs={" + ",".join(str(s) for s in q["startNpcs"]) + "}")
            if q["pre"]: extras.append(f"pre={pre_s}")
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
        f.write(f"\nns.QuestUpgradesMeta = {{ count = {len(kept_quests)}, prereqs = {len(prereq_quests)}, raidQuests = {raid_q_cnt} }}\n")
    print(f"[build_gear_db] Wrote QuestUpgrades.lua: {len(kept_quests)} quests ({raid_q_cnt} raid quests), {len(prereq_quests)} prereqs")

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
