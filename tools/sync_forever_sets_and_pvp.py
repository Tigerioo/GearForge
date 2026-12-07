#!/usr/bin/env python3
"""
GearForge WoW: Forever 1.60.1 PVE/PVP Sets, Rank/BG Rewards & PVP BiS (Lv.19/29/39/49/60) Compiler

Data Sources (100% verified against local WoW: Forever 1.60.1 client data):
  1. https://foreverchanges.pro/zh-cn/sets (all 235 official zhCN Forever 1.60.1.71309 item sets & bonuses)
  2. Local DungeonsForever/Core/Data/Data_RaidSets.lua (Hyjal T1 18 spec-specific 6-piece sets)
  3. Local DungeonsForeverPvP/Core/Data/Data_PvPSets.lua & Data_PvPRanks.lua
     (Forever 15-spec x Alliance/Horde R7-R10 Blue & R12-R13 Epic PvP 6-piece sets, R1-R14 ranks, Spear/AB BG rep)
  4. https://foreverdb.net/bis/<class>/<spec>?mode=pvp (all 27 Lv.60 PVP BiS specs + faction counterpart mapping)
  5. Local Polestar_ItemDB (Items.lua + Forever.lua) + GearForge QuestUpgrades/DungeonDrops
     -> Strictly legal Lv.19 / 29 / 39 / 49 Twink BG BiS engine across all 9 classes x 28 specs!

Outputs:
  - tools/forever_sets_pvp_cache.json (offline cache for instant rebuilds; pass --refresh to re-fetch web)
  - GearForge/Data/GearSets.lua (PVE Sets + PVP Sets + R1-R14 Ranks + 4 Battlegrounds)
  - GearForge/Data/PvpBis.lua   (Lv.19 / 29 / 39 / 49 / 60 PVP BiS x 28 specs)
"""

import concurrent.futures
import datetime
import html as html_lib
import json
import os
import re
import sys
import urllib.request

ROOT = "/Users/tigerio/workspaces/wowaddons/GearForge"
ADDONS = "/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns"
CACHE_PATH = os.path.join(ROOT, "tools", "forever_sets_pvp_cache.json")
OUT_SETS_LUA = os.path.join(ROOT, "GearForge", "Data", "GearSets.lua")
OUT_PVPBIS_LUA = os.path.join(ROOT, "GearForge", "Data", "PvpBis.lua")

ITEMDB_BASE = os.path.join(ADDONS, "Polestar_ItemDB", "Items.lua")
ITEMDB_FOREVER = os.path.join(ADDONS, "Polestar_ItemDB", "Forever.lua")
ZHCN_NAMES = os.path.join(ADDONS, "Polestar_zhCN", "Names.lua")
DF_RAIDSETS = os.path.join(ADDONS, "DungeonsForever", "Core", "Data", "Data_RaidSets.lua")
DF_PVPSETS = os.path.join(ADDONS, "DungeonsForeverPvP", "Core", "Data", "Data_PvPSets.lua")
DF_PVPRANKS = os.path.join(ADDONS, "DungeonsForeverPvP", "Core", "Data", "Data_PvPRanks.lua")
DF_GEAR_ZH = os.path.join(ADDONS, "DungeonsForeverGear", "Core", "Data", "Data_Gear.lua")
GF_QUESTS = os.path.join(ROOT, "GearForge", "Data", "QuestUpgrades.lua")
GF_DUNGEONS = os.path.join(ROOT, "GearForge", "Data", "DungeonDrops.lua")
GF_WEIGHTS = os.path.join(ROOT, "GearForge", "Data", "Weights.lua")

# Reuse enchant localization map & slot/spec routes from sync_forever_bis.py
sys.path.insert(0, os.path.join(ROOT, "tools"))
from sync_forever_bis import localize_enchant, SLOT_FROM_SLUG, FDB_SPEC_ROUTES, TOFU_MAP
from forever_phase_filter import (
    UNRELEASED_CLASSIC_RAID_SET_IDS,
    UNRELEASED_SPECIAL_IDS,
    PHASE1_ONYXIA_QUEST_IDS,
    sanitize_preraid_enchant,
)


def load_phase_blocked_ids():
    unreleased = set(UNRELEASED_SPECIAL_IDS)
    preraid = set(UNRELEASED_SPECIAL_IDS) | set(PHASE1_ONYXIA_QUEST_IDS)
    bc_path = os.path.join(ROOT, "tools", "forever_blocked_cache.json")
    if os.path.exists(bc_path):
        try:
            bc = json.load(open(bc_path, encoding="utf-8"))
            unreleased.update(int(x) for x in bc.get("unreleased_ids", []))
            preraid.update(int(x) for x in bc.get("preraid_blocked_ids", []))
        except Exception:
            pass
    return unreleased, preraid

CLASS_BIT = {
    "WARRIOR": 1, "PALADIN": 2, "HUNTER": 4, "ROGUE": 8, "PRIEST": 16,
    "SHAMAN": 64, "MAGE": 128, "WARLOCK": 256, "DRUID": 1024,
}
BIT_TO_CLASS = {v: k for k, v in CLASS_BIT.items()}

ALL_SPECS = [
    ("WARRIOR", "arms"), ("WARRIOR", "fury"), ("WARRIOR", "prot"),
    ("PALADIN", "ret"), ("PALADIN", "holy_pal"), ("PALADIN", "prot_pal"),
    ("HUNTER", "bm"), ("HUNTER", "mm"), ("HUNTER", "surv"),
    ("ROGUE", "combat"), ("ROGUE", "assassination"), ("ROGUE", "sub"),
    ("PRIEST", "shadow"), ("PRIEST", "holy_priest"), ("PRIEST", "disc"),
    ("SHAMAN", "enh"), ("SHAMAN", "ele"), ("SHAMAN", "resto_sham"),
    ("MAGE", "frost"), ("MAGE", "fire"), ("MAGE", "arcane"),
    ("WARLOCK", "affliction"), ("WARLOCK", "demo"), ("WARLOCK", "destro"),
    ("DRUID", "cat"), ("DRUID", "bear"), ("DRUID", "balance"), ("DRUID", "resto_druid"),
]

# Armor max subclass by class (<40 vs >=40): 1=Cloth, 2=Leather, 3=Mail, 4=Plate
ARMOR_MAX = {
    "WARRIOR": (3, 4), "PALADIN": (3, 4),
    "HUNTER": (2, 3), "SHAMAN": (2, 3),
    "ROGUE": (2, 2), "DRUID": (2, 2),
    "PRIEST": (1, 1), "MAGE": (1, 1), "WARLOCK": (1, 1),
}

# Allowed weapon subclasses by class (WoW Classic / Forever)
WEAP_SUBS = {
    "WARRIOR": {0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18},
    "PALADIN": {0, 1, 4, 5, 6, 7, 8},
    "HUNTER":  {0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 18},
    "ROGUE":   {2, 3, 4, 7, 13, 15, 16, 18},
    "PRIEST":  {4, 10, 15, 19},
    "SHAMAN":  {0, 1, 4, 5, 10, 13, 15},
    "MAGE":    {7, 10, 15, 19},
    "WARLOCK": {7, 10, 15, 19},
    "DRUID":   {4, 5, 6, 10, 13, 15},
}
SHIELD_CLASSES = {"WARRIOR", "PALADIN", "SHAMAN"}
DUAL_WIELD_MINLV = {"WARRIOR": 20, "ROGUE": 10, "HUNTER": 20, "SHAMAN": 20}

INV_TO_SLOTS = {
    1: [1], 2: [2], 3: [3], 5: [5], 20: [5], 6: [6], 7: [7], 8: [8],
    9: [9], 10: [10], 11: [11, 12], 12: [13, 14], 16: [15],
    17: [16], 13: [16, 17], 21: [16], 14: [17], 22: [17], 23: [17],
    15: [18], 25: [18], 26: [18], 28: [18],
}

SLOT_NAME_EN_TO_ID = {
    "Head": 1, "Neck": 2, "Shoulder": 3, "Back": 15, "Chest": 5,
    "Wrist": 9, "Hands": 10, "Waist": 6, "Legs": 7, "Feet": 8,
    "Finger": 11, "Trinket": 13, "Main Hand": 16, "Two-Hand": 16,
    "One-Hand": 16, "Off Hand": 17, "Held In Off-hand": 17, "Shield": 17,
    "Ranged": 18, "Relic": 18, "Thrown": 18,
}

# Class-specific Alliance / Horde PvP Insignia Trinkets (verified against Forever 1.60.1 Polestar_ItemDB)
# Forever-exclusive Alliance Shaman uses #274445 (强效联盟徽记), Horde Paladin uses #274444 (强效部落徽记)
PVP_INSIGNIA = {
    "WARRIOR": (18854, 18834), "PALADIN": (18864, 274444), "HUNTER": (18856, 18846),
    "ROGUE":   (18857, 18849), "PRIEST":  (18862, 18851), "SHAMAN": (274445, 18845),
    "MAGE":    (18859, 18850), "WARLOCK": (18858, 18852), "DRUID":  (18863, 18853),
}

# Curated Iconic Twink Anchor Boosts (verified in Polestar_ItemDB) so legendary BG staples rank accurately
# { itemID: (max_bracket_or_0_all, bonus_score, side_0_1_2, custom_zh_src) }
TWINK_ANCHORS = {
    # Lv.19 iconic staples (100% Forever 1.60.1 req-legal!)
    19972: (29, 32.0, 0, "荆棘谷钓鱼大赛 · 幸运渔帽（无等级需求）"),
    273298:(29, 30.0, 0, "无限服 18级精良饰品 · 卢基的望远镜"),
    4381:  (19, 20.0, 0, "工程学制作 · 自动净化装置"),
    1482:  (19, 26.0, 0, "影牙城堡 · 稀有装绑（19场神器）"),
    1935:  (19, 24.0, 0, "影牙城堡 · 稀有装绑（19场盗贼神器）"),
    5191:  (19, 20.0, 0, "死亡矿井 · 艾德温·范克里夫"),
    10399: (19, 22.0, 0, "死亡矿井 · 艾德温·范克里夫"),
    10410: (19, 22.0, 0, "哀嚎洞穴 · 尖牙德鲁伊套装"),
    6449:  (19, 18.0, 0, "哀嚎洞穴 · 稀有掉落"),
    5193:  (19, 16.0, 0, "死亡矿井 · 艾德温·范克里夫"),
    20426: (19, 22.0, 2, "战歌峡谷 · 战歌氏族尊敬（18级）"),
    20431: (19, 22.0, 1, "战歌峡谷 · 银翼要塞尊敬（18级）"),
    # Lv.29 iconic staples
    9449:  (29, 20.0, 0, "诺莫瑞根 · 群体打击者"),
    9458:  (29, 18.0, 0, "诺莫瑞根 · 瑟玛普拉格"),
    10762: (29, 16.0, 0, "剃刀沼泽 · 阿加赛罗斯"),
    6686:  (29, 16.0, 0, "剃刀沼泽 · 亡语者贾格巴"),
    21119: (29, 24.0, 1, "阿拉希盆地 · 阿拉索联军友善（28级饰品）"),
    21120: (29, 24.0, 2, "阿拉希盆地 · 污染者友善（28级饰品）"),
    21566: (29, 22.0, 0, "战歌峡谷 · 尊敬饰品（20级）"),
    21568: (29, 22.0, 0, "战歌峡谷 · 尊敬饰品（20级）"),
    # Lv.39 iconic staples
    6975:  (39, 32.0, 0, "战士 30级职业里程碑任务 · 旋风武器"),
    1982:  (39, 28.0, 0, "世界掉落史诗装绑 · 39场神器"),
    7719:  (39, 22.0, 0, "血色修道院 · 赫洛德"),
    7718:  (39, 22.0, 0, "血色修道院 · 赫洛德"),
    7717:  (39, 18.0, 0, "血色修道院 · 赫洛德"),
    10330: (39, 18.0, 0, "血色修道院 · 赫洛德"),
    7724:  (39, 16.0, 0, "血色修道院 · 赫洛德"),
    10504: (39, 18.0, 0, "工程学制造 · 绿色透镜"),
    9425:  (39, 24.0, 0, "世界掉落史诗装绑 · 39场单手神器"),
    17774: (49, 26.0, 0, "凄凉之地任务 · 天选者印记（30级可做）"),
    21118: (39, 24.0, 1, "阿拉希盆地 · 阿拉索联军友善（38级饰品）"),
    21116: (39, 24.0, 2, "阿拉希盆地 · 污染者友善（38级饰品）"),
    18706: (39, 22.0, 0, "荆棘谷古拉巴什竞技场宝箱（35级饰品）"),
    # Lv.49 iconic staples
    17705: (49, 28.0, 0, "玛拉顿任务 · 玛拉顿的传说（45级可接）"),
    17713: (49, 22.0, 0, "玛拉顿 · 瑟莱德丝公主"),
    17710: (49, 20.0, 0, "玛拉顿 · 瑟莱德丝公主"),
    17718: (49, 20.0, 0, "玛拉顿 · 瑟莱德丝公主"),
    19120: (49, 26.0, 2, "辛特兰精英任务 · 卫兵队长符文（45级）"),
    21117: (49, 24.0, 1, "阿拉希盆地 · 阿拉索联军友善（48级饰品）"),
    21115: (49, 24.0, 2, "阿拉希盆地 · 污染者友善（48级饰品）"),
}

# Bracket-legal Forever 1.60.1 secondary trinkets (Note: Forever 1.60.1 sets #19024 AGM to req=50!)
BRACKET_TRINKETS = {
    19: [(273298, 0, 0, "无限服 18级精良饰品 · 卢基的望远镜"), (4381, 0, 1, "工程学制作 · 自动净化装置")],
    29: [(21119, 1, 0, "阿拉希盆地 · 友善饰品（28级）"), (21120, 2, 0, "阿拉希盆地 · 友善饰品（28级）"),
         (21566, 0, 0, "战歌峡谷 · 20级物理饰品"), (21568, 0, 0, "战歌峡谷 · 20级法系饰品"),
         (273298, 0, 0, "无限服 18级精良饰品 · 卢基的望远镜")],
    39: [(17774, 0, 0, "凄凉之地单人任务 · 天选者印记"),
         (21118, 1, 0, "阿拉希盆地 · 友善饰品（38级）"), (21116, 2, 0, "阿拉希盆地 · 友善饰品（38级）"),
         (271904, 1, 0, "暗矛群岛 · 友善饰品（33级）"), (272059, 2, 0, "暗矛群岛 · 友善饰品（33级）"),
         (18706, 0, 0, "荆棘谷古拉巴什竞技场（35级）")],
    49: [(19120, 2, 0, "辛特兰精英任务 · 卫兵队长符文"), (17774, 0, 0, "凄凉之地任务 · 天选者印记"),
         (21117, 1, 0, "阿拉希盆地 · 友善饰品（48级）"), (21115, 2, 0, "阿拉希盆地 · 友善饰品（48级）"),
         (271903, 1, 0, "暗矛群岛 · 友善饰品（48级）"), (272060, 2, 0, "暗矛群岛 · 友善饰品（48级）"),
         (11302, 0, 1, "装绑世界掉落 · 乌瑟尔的力量（47级）")],
}

# Classic / Forever Set Category Classification
HYJAL_SET_IDS = {
    2102, 2103, 2106, 2107, 2108, 2101, 2099, 2104, 2105,
    2109, 2110, 2111, 2098, 2100, 2112, 2113, 2114, 2115,
}
CLASSIC_RAID_SET_IDS = {
    # T1 MC
    201, 202, 203, 204, 205, 206, 207, 208, 209,
    # T2 BWL
    210, 211, 212, 213, 214, 215, 216, 217, 218,
    # ZG 5-piece
    474, 475, 476, 477, 478, 479, 480, 481, 482,
    # AQ20 3-piece
    494, 495, 498, 500, 502, 504, 506, 508, 510,
    # AQ40 T2.5 5-piece
    496, 497, 499, 501, 503, 505, 507, 509, 511,
    # Naxx T3 8/9-piece
    521, 523, 524, 525, 526, 527, 528, 529, 530,
    # Raid minor weapon/ring sets
    261, 461, 462, 463, 464, 465, 466, 489,
}
DUNGEON_T0_SET_IDS = {
    # T0
    181, 182, 183, 184, 185, 186, 187, 188, 189,
    # T0.5 (Classic + Forever IDs)
    512, 513, 514, 515, 516, 517, 518, 519, 520,
    1667, 1668, 1669, 1670, 1671, 1672, 1673, 1674, 1675, 1676,
    # Scholo/Strat/BRD/DM 5-man sets
    121, 122, 123, 124, 1, 221, 441, 442, 443, 444,
}
PVP_BG_SET_IDS = {
    467, 468, 469, 470, 471, 472, 473, 483, 484, 485, 486, 487, 488,
}

RAID_TIER_LABELS = {
    201: "T1 熔火之心", 202: "T1 熔火之心", 203: "T1 熔火之心", 204: "T1 熔火之心", 205: "T1 熔火之心",
    206: "T1 熔火之心", 207: "T1 熔火之心", 208: "T1 熔火之心", 209: "T1 熔火之心",
    210: "T2 黑翼之巢", 211: "T2 黑翼之巢", 212: "T2 黑翼之巢", 213: "T2 黑翼之巢", 214: "T2 黑翼之巢",
    215: "T2 黑翼之巢", 216: "T2 黑翼之巢", 217: "T2 黑翼之巢", 218: "T2 黑翼之巢",
    474: "ZG 祖尔格拉布", 475: "ZG 祖尔格拉布", 476: "ZG 祖尔格拉布", 477: "ZG 祖尔格拉布", 478: "ZG 祖尔格拉布",
    479: "ZG 祖尔格拉布", 480: "ZG 祖尔格拉布", 481: "ZG 祖尔格拉布", 482: "ZG 祖尔格拉布",
    494: "AQ20 废墟", 495: "AQ20 废墟", 498: "AQ20 废墟", 500: "AQ20 废墟", 502: "AQ20 废墟",
    504: "AQ20 废墟", 506: "AQ20 废墟", 508: "AQ20 废墟", 510: "AQ20 废墟",
    496: "T2.5 安其拉神殿", 497: "T2.5 安其拉神殿", 499: "T2.5 安其拉神殿", 501: "T2.5 安其拉神殿",
    503: "T2.5 安其拉神殿", 505: "T2.5 安其拉神殿", 507: "T2.5 安其拉神殿", 509: "T2.5 安其拉神殿", 511: "T2.5 安其拉神殿",
    521: "T3 纳克萨玛斯", 523: "T3 纳克萨玛斯", 524: "T3 纳克萨玛斯", 525: "T3 纳克萨玛斯",
    526: "T3 纳克萨玛斯", 527: "T3 纳克萨玛斯", 528: "T3 纳克萨玛斯", 529: "T3 纳克萨玛斯", 530: "T3 纳克萨玛斯",
}

PVP_SET_NAME_KEYWORDS = (
    "field-marshal", "warlord", "lieutenant-commander", "champion",
    "knight-lieutenant", "blood-guard", "marshal", "general",
    "highlanders", "defilers",
)

# PVP Rank Titles (R1-R14)
RANK_TITLES = {
    1:  ("列兵", "斥候", "解锁战袍与基础军衔"),
    2:  ("下士", "步兵", "解锁各职业 PVP 解控徽记饰品"),
    3:  ("中士", "中士", "解锁阵营主城 10% 折扣与 3 级披风"),
    4:  ("军士长", "高阶军士", "解锁 4 级军衔项链"),
    5:  ("士官长", "一等军士长", "解锁 5 级军衔护腕"),
    6:  ("骑士", "石头守卫", "解锁阵营荣誉军官大厅进入权"),
    7:  ("骑士中尉", "血卫士", "解锁 R7-R10 精良蓝装套（靴子/手套）"),
    8:  ("骑士队长", "军团士兵", "解锁 R8 护腕/腰带印记与蓝装护腿/胸甲"),
    9:  ("护卫骑士", "百夫长", "解锁 R9 战靴印记与荣誉战旗"),
    10: ("少校", "勇士", "解锁 R10 手套印记与蓝装头盔/肩甲（蓝装 6 件全齐）"),
    11: ("司令", "中将", "解锁 100% 移速阵营史诗战争坐骑"),
    12: ("统帅", "将军", "解锁 R12 腿部/肩部印记与史诗紫装手套/靴子/护腿"),
    13: ("元帅", "督军", "解锁 R13 胸甲/头部印记与史诗紫装全套 6 件毕业"),
    14: ("大元帅", "高阶督军", "解锁 R14 史诗毕业武器与副手/盾牌"),
}

PVP_SPEC_ZH = {
    "all": "通用", "holy": "神圣", "retri": "惩戒", "shadow": "暗影", "holydisc": "戒律/神圣",
    "enhance": "增强", "resto": "恢复", "ele": "元素", "feral": "野性", "balance": "平衡",
}

CLASS_ZH = {
    "WARRIOR": "战士", "PALADIN": "圣骑士", "HUNTER": "猎人", "ROGUE": "盗贼", "PRIEST": "牧师",
    "SHAMAN": "萨满", "MAGE": "法师", "WARLOCK": "术士", "DRUID": "德鲁伊",
}


def fetch_url(url, timeout=14):
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) GearForge-Sync/2.1",
            "Accept": "text/html,application/xhtml+xml",
        },
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read().decode("utf-8", "ignore")


def clean_text(s):
    s = html_lib.unescape(s or "")
    for bad, good in TOFU_MAP.items():
        if bad in s:
            s = s.replace(bad, good)
    s = re.sub(r"\s+", " ", s).strip()
    return s


def lua_escape(s):
    s = clean_text(s or "")
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ").replace("\r", "")


def load_polestar_items():
    """Load all ~13,098 live WoW: Forever 1.60.1 items (Classic Era base + Forever.lua overrides)."""
    items = {}
    pat = re.compile(r'\[(\d+)\]\s*=\s*"([^"]+)"')
    for path in (ITEMDB_BASE, ITEMDB_FOREVER):
        if not os.path.exists(path):
            continue
        txt = open(path, encoding="utf-8", errors="ignore").read()
        # IMPORTANT: Split on "DB.RegisterLeveling(" (NOT "RegisterLeveling", which appears in line 10 guard!)
        if "DB.RegisterLeveling(" in txt:
            txt = txt.split("DB.RegisterLeveling(", 1)[0]
        for m in pat.finditer(txt):
            iid = int(m.group(1))
            toks = m.group(2).split()
            if len(toks) < 6 or not toks[0].isdigit():
                continue
            rec = {
                "id": iid,
                "inv": int(toks[0]),
                "ilvl": int(toks[1]),
                "req": int(toks[2]),
                "q": int(toks[3]),
                "cls": int(toks[4]),
                "sub": int(toks[5]),
                "clsMask": 0,
                "uniq": False,
                "s": {},
            }
            for tk in toks[6:]:
                if tk.startswith("cls"):
                    try:
                        rec["clsMask"] = int(tk[3:])
                    except Exception:
                        pass
                elif tk == "uniq1":
                    rec["uniq"] = True
                elif tk.startswith("speed"):
                    try:
                        rec["s"]["spd"] = int(tk[5:]) / 1000.0
                    except Exception:
                        pass
                else:
                    sm = re.match(r"^([a-zA-Z]+)(-?\d+(?:\.\d+)?)$", tk)
                    if sm:
                        k, v = sm.group(1), float(sm.group(2))
                        rec["s"][k] = int(v) if v.is_integer() else v
            items[iid] = rec
    return items


def load_zh_names_and_sources():
    """Load zhCN item names from Polestar_zhCN/Names.lua & zhCN source hints from Data_Gear.lua."""
    names = {}
    if os.path.exists(ZHCN_NAMES):
        txt = open(ZHCN_NAMES, encoding="utf-8", errors="ignore").read()
        for blk in re.finditer(r'R\("item",\s*\d+,\s*\d+,\s*\[\[(.*?)\]\]\)', txt, re.S):
            for line in blk.group(1).splitlines():
                if "\t" in line:
                    p = line.split("\t", 1)
                    if p[0].isdigit():
                        names[int(p[0])] = p[1].strip()
    sources = {}
    if os.path.exists(DF_GEAR_ZH):
        txt = open(DF_GEAR_ZH, encoding="utf-8", errors="ignore").read()
        for m in re.finditer(r'\{(\d+),"([^"]+)"', txt):
            iid = int(m.group(1))
            if iid not in names and not m.group(2).startswith("OLD"):
                names[iid] = m.group(2)
        src_m = re.search(r"src\s*=\s*\{(.*?)\n\s*\}", txt, re.S)
        if src_m:
            for m in re.finditer(r'\[(\d+)\]\s*=\s*"([^"]+)"', src_m.group(1)):
                sources[int(m.group(1))] = m.group(2)
    return names, sources


def load_local_quest_and_dungeon_maps():
    """Load GearForge quest rewards (with quest.req & side), dungeon/raid drops, and special rep/pvp items."""
    quest_by_item = {}  # iid -> (q_req, q_side, q_name, is_raid)
    if os.path.exists(GF_QUESTS):
        txt = open(GF_QUESTS, encoding="utf-8", errors="ignore").read()
        for m in re.finditer(r'Q\[(\d+)\]=\{name="([^"]+)"[^}]*req=(\d+)[^}]*side=(\d+)[^}]*rewards=\{([^}]+)\}', txt):
            qid, qname, qreq, qside, rstr = int(m.group(1)), m.group(2), int(m.group(3)), int(m.group(4)), m.group(5)
            is_raid = "raid=true" in m.group(0)
            for rid_s in re.findall(r"\d+", rstr):
                rid = int(rid_s)
                prev = quest_by_item.get(rid)
                if not prev or qreq < prev[0]:
                    quest_by_item[rid] = (qreq, qside, qname, is_raid)

    dung_by_item = {}   # iid -> (dungeon, boss, minLv, maxLv)
    raid_by_item = {}   # iid -> (raid, boss)
    spec_by_item = {}   # iid -> (kind, side, faction, standing, label)
    if os.path.exists(GF_DUNGEONS):
        txt = open(GF_DUNGEONS, encoding="utf-8", errors="ignore").read()
        for m in re.finditer(r'D\[(\d+)\]=\{key="[^"]+",dungeon="([^"]+)",boss="([^"]+)",minLv=(\d+),maxLv=(\d+)\}', txt):
            dung_by_item[int(m.group(1))] = (m.group(2), m.group(3), int(m.group(4)), int(m.group(5)))
        for m in re.finditer(r'R\[(\d+)\]=\{key="[^"]+",raid="([^"]+)",size=\d+,boss="([^"]+)"\}', txt):
            raid_by_item[int(m.group(1))] = (m.group(2), m.group(3))
        for m in re.finditer(r'S\[(\d+)\]=\{kind="([^"]+)",side=(\d+),faction="([^"]*)",standing="([^"]*)",label="([^"]*)"\}', txt):
            spec_by_item[int(m.group(1))] = (m.group(2), int(m.group(3)), m.group(4), m.group(5), m.group(6))

    return quest_by_item, dung_by_item, raid_by_item, spec_by_item


def parse_local_raid_sets():
    """Parse local DungeonsForever/Core/Data/Data_RaidSets.lua (Hyjal T1 18 sets)."""
    out = {}
    if not os.path.exists(DF_RAIDSETS):
        return out
    txt = open(DF_RAIDSETS, encoding="utf-8", errors="ignore").read()
    # Split by { class = "
    blocks = re.split(r'(?=\{\s*class\s*=\s*")', txt)
    for blk in blocks[1:]:
        cm = re.search(r'class\s*=\s*"(\w+)"', blk)
        im = re.search(r'\bid\s*=\s*(\d+)', blk)
        sm = re.search(r'spec\s*=\s*"([^"]+)"', blk)
        nm = re.search(r'name\s*=\s*"([^"]+)"', blk)
        ids_m = re.search(r'ids\s*=\s*\{([^}]+)\}', blk)
        bm = re.search(r'bonuses\s*=\s*\{(.*?)\}', blk, re.S)
        if not (cm and im and nm and ids_m):
            continue
        sid = int(im.group(1))
        ids = [int(x) for x in re.findall(r"\d+", ids_m.group(1))]
        bonuses = []
        if bm:
            for b in re.finditer(r'\[(\d+)\]\s*=\s*"([^"]+)"', bm.group(1)):
                bonuses.append((int(b.group(1)), b.group(2)))
        out[sid] = {
            "id": sid,
            "class": cm.group(1),
            "spec": sm.group(1) if sm else "",
            "name": nm.group(1),
            "ids": ids,
            "bonuses": sorted(bonuses),
        }
    return out


def parse_local_pvp_data():
    """Parse DungeonsForeverPvP Data_PvPSets.lua & Data_PvPRanks.lua."""
    pvp_sets = []
    spear_rep = {}
    ab_rep = {}
    ranks = []

    if os.path.exists(DF_PVPSETS):
        txt = open(DF_PVPSETS, encoding="utf-8", errors="ignore").read()
        # Extract each class/spec PvP set block
        sets_blk = txt[txt.find("sets = {"):txt.find("spear = {")]
        for blk in re.split(r'(?=\{\s*class\s*=\s*")', sets_blk)[1:]:
            cm = re.search(r'class\s*=\s*"(\w+)"', blk)
            sm = re.search(r'spec\s*=\s*"([^"]+)"', blk)
            if not (cm and sm):
                continue
            entry = {"class": cm.group(1), "spec": sm.group(1), "blue": {"A": [], "H": []}, "epic": {"A": [], "H": []}}
            for tier in ("blue", "epic"):
                tm = re.search(rf'{tier}\s*=\s*\{{(.*?)\n\s*\}},', blk, re.S)
                if tm:
                    for side in ("A", "H"):
                        am = re.search(rf'{side}\s*=\s*\{{([^}}]+)\}}', tm.group(1))
                        if am:
                            entry[tier][side] = [int(x) for x in re.findall(r"\d+", am.group(1))]
            pvp_sets.append(entry)

        # Extract spear & ab battleground rep tables (handles both single-line & multi-line Lua tables)
        def parse_rep_block(block_txt):
            res = {}
            for st in ("friendly", "honored", "revered", "exalted"):
                m = re.search(rf'\b{st}\s*=\s*\{{', block_txt)
                if not m:
                    continue
                depth = 1
                pos = m.end()
                while pos < len(block_txt) and depth > 0:
                    ch = block_txt[pos]
                    if ch == "{":
                        depth += 1
                    elif ch == "}":
                        depth -= 1
                    pos += 1
                inner = block_txt[m.end():pos - 1]
                res[st] = {}
                for side in ("A", "H"):
                    am = re.search(rf'\b{side}\s*=\s*\{{([^}}]+)\}}', inner, re.S)
                    res[st][side] = [int(x) for x in re.findall(r"\d+", am.group(1))] if am else []
            return res

        sp_i = txt.find("spear = {")
        bt_i = txt.find("battle = {")
        if sp_i != -1 and bt_i != -1:
            spear_rep = parse_rep_block(txt[sp_i:bt_i])
            ab_rep = parse_rep_block(txt[bt_i:])

    if os.path.exists(DF_PVPRANKS):
        txt = open(DF_PVPRANKS, encoding="utf-8", errors="ignore").read()
        for m in re.finditer(
            r'\[(\d+)\]\s*=\s*\{\s*pts\s*=\s*(\d+),\s*cum\s*=\s*(\d+),\s*week\s*=\s*(\d+),\s*a\s*=\s*\{([^}]*)\},\s*h\s*=\s*\{([^}]*)\},\s*s\s*=\s*\{([^}]*)\}',
            txt,
        ):
            rnum = int(m.group(1))
            ranks.append({
                "rank": rnum,
                "pts": int(m.group(2)),
                "cum": int(m.group(3)),
                "week": int(m.group(4)),
                "a": [int(x) for x in re.findall(r"\d+", m.group(5))],
                "h": [int(x) for x in re.findall(r"\d+", m.group(6))],
                "s": [int(x) for x in re.findall(r"\d+", m.group(7))],
            })
        ranks.sort(key=lambda r: r["rank"])

    return pvp_sets, spear_rep, ab_rep, ranks


def parse_fc_zh_set_page(sid, slug):
    """Fetch & parse a single zh-cn set page from foreverchanges.pro."""
    url = f"https://foreverchanges.pro/zh-cn/sets/{sid}/{slug}"
    h = fetch_url(url)
    t_m = re.search(r"<h1[^>]*>(.*?)</h1>", h, re.S)
    name = clean_text(re.sub(r"<[^>]+>", "", t_m.group(1))) if t_m else slug

    # Parse bonuses from both HTML <div class="it-bonus"> and RSC JSON \"bonus\":[...]
    bonuses = []
    raw_bonus_texts = re.findall(r'<div class="it-bonus">(.*?)</div>', h, re.S)
    if not raw_bonus_texts:
        bm = re.search(r'\\"bonus\\":\[(.*?)\]', h)
        if bm:
            raw_bonus_texts = re.findall(r'\\"([^\\"]+)\\"', bm.group(1))
    for btxt in raw_bonus_texts:
        bclean = clean_text(re.sub(r"<[^>]+>", "", btxt))
        nm = re.match(r"^\((\d+)\)\s*套装[：:]\s*(.+)$", bclean)
        if nm:
            bonuses.append((int(nm.group(1)), nm.group(2).strip()))
        else:
            nm2 = re.match(r"^\((\d+)\)\s*Set:\s*(.+)$", bclean)
            if nm2:
                bonuses.append((int(nm2.group(1)), nm2.group(2).strip()))
    # Deduplicate bonuses preserving order
    seen_b = set()
    uniq_b = []
    for cnt, desc in bonuses:
        if (cnt, desc) not in seen_b:
            seen_b.add((cnt, desc))
            uniq_b.append([cnt, desc])
    uniq_b.sort(key=lambda x: x[0])

    # Parse pieces: \"pieces\":[[id,\"name\",\"icon\",quality,\"Slot\",cls,sub,req,ilvl,\"enSlug\",...], ...]
    pieces = []
    pm = re.search(r'\\"pieces\\":\[(\[.*?\])\](?:,\s*\\"|\})', h)
    if pm:
        for im in re.finditer(
            r'\[(\d+),\\"([^\\"]+)\\",\\"[^\\"]*\\",(\d+),\\"([^\\"]+)\\",(\d+),(\d+),(\d+),(\d+),\\"([^\\"]*)\\"',
            pm.group(1),
        ):
            pieces.append({
                "id": int(im.group(1)),
                "name": clean_text(im.group(2)),
                "q": int(im.group(3)),
                "slot": im.group(4),
                "cls": int(im.group(5)),
                "sub": int(im.group(6)),
                "req": int(im.group(7)),
                "ilvl": int(im.group(8)),
                "enSlug": im.group(9),
            })

    return {
        "id": sid,
        "slug": slug,
        "name": name,
        "bonuses": uniq_b,
        "pieces": pieces,
    }


def parse_foreverdb_pvp_page(slug):
    """Fetch & parse a Lv.60 PVP BiS page from foreverdb.net."""
    url = f"https://foreverdb.net/bis/{slug}?mode=pvp"
    h = fetch_url(url)
    m = re.search(r'<h2>Every slot</h2>\s*<ul class="ssr-list">(.*?)</ul>', h, re.S)
    if not m:
        return {}
    slots_out = {}
    finger_seen = 0
    trinket_seen = 0
    for li in re.findall(r"<li>(.*?)</li>", m.group(1), re.S):
        sm = re.search(r"<b>([^<]+)</b>", li)
        if not sm:
            continue
        raw_slot = clean_text(sm.group(1)).lower()
        if raw_slot == "ranged or relic":
            slot_id = 18
        elif raw_slot == "finger":
            finger_seen += 1
            slot_id = 11 if finger_seen == 1 else 12
        elif raw_slot == "trinket":
            trinket_seen += 1
            slot_id = 13 if trinket_seen == 1 else 14
        else:
            slot_id = SLOT_FROM_SLUG.get(raw_slot)
        if not slot_id:
            continue

        # Split enchant suffix
        ench_txt = ""
        em = re.search(r"Enchant or enhancement:\s*(.*)$", li, re.S)
        if em:
            ench_plain = clean_text(re.sub(r"<[^>]+>", " ", em.group(1)))
            ench_txt = localize_enchant(ench_plain)
            li_items_part = li[:em.start()]
        else:
            li_items_part = li

        picks = []
        seen = set()
        parts = re.split(r"Next best:", li_items_part, maxsplit=1)
        primary_part = parts[0]
        alt_part = parts[1] if len(parts) > 1 else ""

        # Primary pick + optional (Horde: ...) counterpart
        pm = re.search(r'href="/item/(\d+)[^"]*"[^>]*>([^<]+)</a>', primary_part)
        if pm:
            iid = int(pm.group(1))
            seen.add(iid)
            plain_p = clean_text(re.sub(r"<[^>]+>", " ", primary_part))
            low_p = plain_p.lower()
            hm = re.search(r"\(Horde:\s*([^)]+)\)", plain_p)
            horde_alt_name = hm.group(1).strip() if hm else None
            side = 1 if horde_alt_name else 0
            if not side:
                if "alliance" in low_p and "horde" not in low_p:
                    side = 1
                elif "horde" in low_p and "alliance" not in low_p:
                    side = 2
            easy = 1 if ("easy:" in low_p or "auction house" in low_p) else 0
            picks.append({
                "id": iid, "en": clean_text(pm.group(2)), "side": side,
                "delta": 0, "easy": easy, "hordeEn": horde_alt_name,
            })

        # Next best items with delta %
        for am in re.finditer(r'href="/item/(\d+)[^"]*"[^>]*>([^<]+)</a>([^<;]*)', alt_part):
            aid = int(am.group(1))
            if aid <= 0 or aid in seen:
                continue
            seen.add(aid)
            tail = clean_text(am.group(3))
            dm = re.search(r"([+-]?\d+)\s*%", tail)
            delta = -abs(int(dm.group(1))) if dm else 0
            ahm = re.search(r"\(Horde:\s*([^)]+)\)", tail)
            picks.append({
                "id": aid, "en": clean_text(am.group(2)),
                "side": 1 if ahm else 0, "delta": delta, "easy": 0,
                "hordeEn": ahm.group(1).strip() if ahm else None,
            })
            if len(picks) >= 4:
                break

        if picks:
            if slot_id not in slots_out:
                slots_out[slot_id] = {"picks": picks, "enchant": ench_txt}
            else:
                existing = {p["id"] for p in slots_out[slot_id]["picks"]}
                for p in picks:
                    if p["id"] not in existing and len(slots_out[slot_id]["picks"]) < 4:
                        slots_out[slot_id]["picks"].append(p)
                        existing.add(p["id"])
                if not slots_out[slot_id]["enchant"] and ench_txt:
                    slots_out[slot_id]["enchant"] = ench_txt
    return slots_out


def load_or_fetch_web_cache(force_refresh=False):
    existing = {}
    if not force_refresh and os.path.exists(CACHE_PATH):
        with open(CACHE_PATH, encoding="utf-8") as f:
            existing = json.load(f)
        if existing.get("fc_sets") and existing.get("fdb_pvp"):
            print(f"[sync_sets_pvp] Loaded cache (updated={existing.get('updated')}, sets={len(existing['fc_sets'])}, pvp_specs={len(existing['fdb_pvp'])})")
            return existing

    fc_sets = dict(existing.get("fc_sets") or {}) if not force_refresh else {}
    fdb_pvp = dict(existing.get("fdb_pvp") or {}) if not force_refresh else {}

    set_links = []
    if not fc_sets:
        print("[sync_sets_pvp] Fetching zh-CN sets index from foreverchanges.pro...")
        hl = fetch_url("https://foreverchanges.pro/zh-cn/sets")
        seen_sids = set()
        for m in re.finditer(r'href="/zh-cn/sets/(\d+)/([^"]+)"', hl):
            sid = int(m.group(1))
            if sid not in seen_sids:
                seen_sids.add(sid)
                set_links.append((sid, m.group(2)))

    pvp_routes = [] if fdb_pvp else list(FDB_SPEC_ROUTES)
    print(f"[sync_sets_pvp] Fetching {len(set_links)} zh-CN set detail pages + {len(pvp_routes)} Lv.60 PVP BiS pages...")

    with concurrent.futures.ThreadPoolExecutor(max_workers=12) as ex:
        fut_sets = {ex.submit(parse_fc_zh_set_page, sid, slug): (sid, slug) for sid, slug in set_links}
        fut_pvp = {ex.submit(parse_foreverdb_pvp_page, slug): (cf, sk, slug) for slug, (cf, sk) in pvp_routes}

        ok_s = 0
        for fut in concurrent.futures.as_completed(fut_sets):
            sid, slug = fut_sets[fut]
            try:
                res = fut.result()
                if res and res.get("pieces"):
                    fc_sets[str(sid)] = res
                    ok_s += 1
            except Exception as e:
                print(f"  [WARN] set {sid}/{slug}: {e}")

        ok_p = 0
        for fut in concurrent.futures.as_completed(fut_pvp):
            cf, sk, slug = fut_pvp[fut]
            try:
                res = fut.result()
                if res:
                    fdb_pvp[f"{cf}:{sk}"] = {str(k): v for k, v in res.items()}
                    ok_p += 1
            except Exception as e:
                print(f"  [WARN] pvp {slug}: {e}")

    print(f"[sync_sets_pvp] Fetched {ok_s}/{len(set_links)} zh-CN sets and {ok_p}/{len(pvp_routes)} Lv.60 PVP BiS specs!")
    cache = {
        "updated": datetime.date.today().isoformat(),
        "fc_sets": fc_sets,
        "fdb_pvp": fdb_pvp,
        "all_extra_item_ids": existing.get("all_extra_item_ids", []),
    }
    # Persist immediately so downstream tweaks never lose fetched web data
    with open(CACHE_PATH, "w", encoding="utf-8") as f:
        json.dump(cache, f, ensure_ascii=False)
    return cache


def load_spec_pvp_weights():
    """Build PVP-tuned stat weights (elevated Stamina + Burst + Armor) for every spec from Weights.lua."""
    # Parse Weights.lua base weights per spec
    base = {}
    if os.path.exists(GF_WEIGHTS):
        txt = open(GF_WEIGHTS, encoding="utf-8", errors="ignore").read()
        for m in re.finditer(r'key\s*=\s*"([^"]+)"[^}]*role\s*=\s*"([^"]+)"[^}]*w\s*=\s*\{([^}]+)\}', txt):
            sk, role, wbody = m.group(1), m.group(2), m.group(3)
            w = {}
            for kv in re.finditer(r'([a-zA-Z]+)\s*=\s*(-?\d+(?:\.\d+)?)', wbody):
                w[kv.group(1)] = float(kv.group(2))
            # Apply PVP Twink tuning: Stamina & burst matter massively in 19/29/39/49 BG!
            pw = dict(w)
            pw["sta"] = max(pw.get("sta", 1.0) * 2.1, 2.6 if role in ("melee", "tank", "ranged") else 2.4)
            pw["armor"] = max(pw.get("armor", 0.04) * 1.5, 0.06)
            if role in ("melee", "tank"):
                pw["dps"] = max(pw.get("dps", 6.0), 7.5)
                pw["crit"] = max(pw.get("crit", 12.0), 15.0)
                pw["str"] = max(pw.get("str", 1.8), 2.0) if sk not in ("combat", "assassination", "sub", "cat") else pw.get("str", 1.0)
                pw["agi"] = max(pw.get("agi", 1.5), 2.2) if sk in ("combat", "assassination", "sub", "cat", "bear") else pw.get("agi", 1.2)
            elif role == "ranged":
                pw["dps"] = max(pw.get("dps", 7.0), 8.5)
                pw["agi"] = max(pw.get("agi", 2.2), 2.6)
                pw["crit"] = max(pw.get("crit", 12.0), 15.0)
            elif role == "caster":
                pw["sp"] = max(pw.get("sp", 1.2), 1.6)
                pw["int"] = max(pw.get("int", 1.0), 1.4)
                pw["spellCrit"] = max(pw.get("spellCrit", 10.0), 13.0)
                pw["spi"] = pw.get("spi", 0.4) * 0.45  # Burst > regen in BG
            elif role == "heal":
                pw["heal"] = max(pw.get("heal", 1.0), 1.3)
                pw["sp"] = max(pw.get("sp", 0.5), 0.9)
                pw["int"] = max(pw.get("int", 1.1), 1.5)
            base[sk] = (role, pw)
    return base


def score_twink_item(it, class_file, spec_key, role, pw, bracket, slot_id, is_twink_anchored=False):
    s = it["s"]
    sc = 0.0
    for k, v in s.items():
        if k in ("dmin", "dmax", "spd", "dps"):
            continue
        wt = pw.get(k, 0.0)
        if wt:
            sc += v * wt
    # Weapon DPS + high top-end burst (huge in 19/29/39/49 PVP!)
    dmin, dmax, spd = s.get("dmin", 0), s.get("dmax", 0), s.get("spd", 0)
    if dmin > 0 and dmax > 0 and spd > 0:
        dps = (dmin + dmax) / (2.0 * spd)
        if role in ("melee", "tank") and slot_id in (16, 17):
            sc += dps * pw.get("dps", 7.5)
            # Slow weapon burst bonus for Arms/Ret/Enhance/Subtlety/Combat MH
            if slot_id == 16 and spd >= 2.5:
                sc += (dmax * 0.14)
        elif role == "ranged" and slot_id == 18:
            sc += dps * pw.get("dps", 8.5) + dmax * 0.12
        elif role in ("caster", "heal") and slot_id == 18 and it["sub"] == 19:
            sc += dps * 3.5

    # Prefer higher quality & appropriate armor class (e.g. leather for rogue/druid, mail for warr/pal <40)
    q = it["q"]
    if q >= 4:
        sc += 12.0
    elif q == 3:
        sc += 6.0
    elif q == 2:
        sc += 1.5
    elif q <= 1:
        sc -= 20.0

    # Mild preference for matching highest wearable armor tier in armor slots
    if it["cls"] == 4 and it["sub"] in (1, 2, 3, 4) and slot_id in (1, 3, 5, 6, 7, 8, 9, 10):
        max_sub = ARMOR_MAX[class_file][1 if bracket >= 40 else 0]
        if it["sub"] == max_sub:
            sc += 2.5

    # Curated iconic twink anchor boost
    anc = TWINK_ANCHORS.get(it["id"])
    if anc and bracket <= anc[0]:
        sc += anc[1]

    # Small ilvl tiebreaker
    sc += it["ilvl"] * 0.15
    return sc


def compile_twink_pvp_bis(polestar_items, zh_names, quest_by_item, dung_by_item, spec_by_item, spear_rep, ab_rep, pvp_weights):
    """Compile strictly bracket-legal Lv.19 / 29 / 39 / 49 Twink BG BiS across all 28 specs."""
    # Index BG rep items with their side (1=A, 2=H) & label
    bg_items = {}  # iid -> (side, label)
    for bg_name, rep_tbl in (("暗矛群岛", spear_rep), ("阿拉希盆地", ab_rep)):
        for st_en, st_zh in (("friendly", "友善"), ("honored", "尊敬"), ("revered", "崇敬"), ("exalted", "崇拜")):
            for s_key, side_num in (("A", 1), ("H", 2)):
                for iid in (rep_tbl.get(st_en, {}).get(s_key) or []):
                    bg_items[iid] = (side_num, f"{bg_name} · {st_zh}")
    for iid, (kind, side, fac, st, lbl) in spec_by_item.items():
        if kind in ("rep", "pvp"):
            bg_items.setdefault(iid, (side, lbl))

    # Build obtainable & bracket-legal item pool once per bracket
    twink_slots_out = {}  # bracket -> class -> spec -> slotID -> {p: [...], e: ""}
    twink_sources = {}
    used_ids = set()

    # Pre-bucket items by slot for fast scoring
    slot_pool = {sid: [] for sid in (1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18)}
    for iid, it in polestar_items.items():
        if it["q"] < 2 or it["inv"] not in INV_TO_SLOTS:
            continue
        if iid not in zh_names:
            continue
        # Skip junk items with zero stats unless iconic trinket/insignia
        is_insignia = any(iid in pair for pair in PVP_INSIGNIA.values())
        if not it["s"] and iid not in TWINK_ANCHORS and not is_insignia:
            continue
        # Must have a real obtainable source OR be a known BOE/craftable/world item in bracket
        qinfo = quest_by_item.get(iid)
        dinfo = dung_by_item.get(iid)
        bginfo = bg_items.get(iid)
        anc = TWINK_ANCHORS.get(iid)

        # Compute strict minimum legal character level to obtain & equip this item!
        req = it["req"]
        side = 0
        src_hint = ""
        easy = 0
        if is_insignia:
            req = 10
            src_hint = "军衔 R2 · 阵营军官购买（解控徽章）"
            easy = 1
        elif anc:
            # Iconic twink anchor (e.g., Lucky Fishing Hat #19972, AGM #19024)
            req = max(req, 1)
            side = anc[2]
            src_hint = anc[3]
        elif bginfo:
            if req == 0:
                req = max(18, it["ilvl"] - 5)
            side = bginfo[0]
            src_hint = bginfo[1]
        elif qinfo:
            qreq, qside, qname, is_raid = qinfo
            if is_raid:
                continue
            req = max(req, qreq)
            side = 0 if qside == 3 else qside
            src_hint = f"任务 · {qname}（需{qreq}级）"
        elif dinfo:
            dname, boss, minlv, maxlv = dinfo
            if req == 0:
                req = max(10, minlv)
            src_hint = f"5人本 · {dname} ({boss})"
        else:
            # World drop / BOE / Crafted: MUST have explicit req > 0 (never leak unverified req=0 items!)
            if req <= 0 or it["ilvl"] > req + 14:
                continue
            src_hint = f"装绑 / 专业制作（需{req}级）"
            easy = 1

        if req > 49:
            continue
        # Guard against high-ilvl quest rewards leaking into low brackets (e.g. bad quest req metadata)
        if not anc and not is_insignia and it["ilvl"] > req + 18 and req < 35:
            continue

        for sid in INV_TO_SLOTS[it["inv"]]:
            slot_pool[sid].append((it, req, side, src_hint, easy, is_insignia))

    for bracket in (19, 29, 39, 49):
        twink_slots_out[bracket] = {}
        for cls, sk in ALL_SPECS:
            twink_slots_out[bracket].setdefault(cls, {})
            role, pw = pvp_weights.get(sk, ("melee", {"sta": 2.5, "str": 2.0, "agi": 2.0, "int": 1.5, "sp": 1.5, "dps": 7.5}))
            cls_bit = CLASS_BIT[cls]
            max_arm = ARMOR_MAX[cls][1 if bracket >= 40 else 0]
            allowed_w = WEAP_SUBS[cls]
            can_dw = bracket >= DUAL_WIELD_MINLV.get(cls, 99)
            can_shield = cls in SHIELD_CLASSES
            ins_a, ins_h = PVP_INSIGNIA[cls]

            spec_slots = {}
            chosen_ring1 = None
            chosen_trink1 = None
            chosen_mh_is_2h = False

            for sid in (1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18):
                # Special handling for Trinket 1/2 in Forever 1.60.1 Twink BG (strictly req <= bracket!):
                # Slot 13 = Class PvP Insignia (mandatory #1!) + best bracket trinkets
                # Slot 14 = Best Forever bracket-legal stat/BG trinkets + PvP Insignia fallback
                if sid == 13:
                    picks = [
                        [ins_a, 1, 0, 1],
                        [ins_h, 2, 0, 1],
                    ]
                    twink_sources[ins_a] = "军衔 R2 · 联盟PVP解控徽记"
                    twink_sources[ins_h] = "军衔 R2 · 部落PVP解控徽记"
                    seen_t = {ins_a, ins_h}
                    for tiid, tside, teasy, tsrc in BRACKET_TRINKETS.get(bracket, []):
                        it_t = polestar_items.get(tiid)
                        if it_t and (it_t["req"] or 0) <= bracket and tiid not in seen_t:
                            seen_t.add(tiid)
                            picks.append([tiid, tside, -6, teasy])
                            twink_sources[tiid] = tsrc
                            if len(picks) >= 6:
                                break
                    for p in picks:
                        used_ids.add(p[0])
                    spec_slots[13] = {"p": picks, "e": ""}
                    chosen_trink1 = ins_a
                    continue

                if sid == 14:
                    picks = []
                    seen_t = set()
                    # Prefer caster/melee-matched bracket trinkets first, then general BG/Forever trinkets
                    b_list = list(BRACKET_TRINKETS.get(bracket, []))
                    if bracket == 29 and role in ("caster", "heal"):
                        b_list.sort(key=lambda x: 0 if x[0] == 21568 else 1)
                    elif bracket == 29 and role in ("melee", "ranged", "tank"):
                        b_list.sort(key=lambda x: 0 if x[0] == 21566 else 1)
                    for idx_t, (tiid, tside, teasy, tsrc) in enumerate(b_list):
                        it_t = polestar_items.get(tiid)
                        if it_t and (it_t["req"] or 0) <= bracket and tiid not in seen_t:
                            seen_t.add(tiid)
                            picks.append([tiid, tside, 0 if idx_t == 0 else -5, teasy])
                            twink_sources[tiid] = tsrc
                            if len(picks) >= 5:
                                break
                    # Add any additional scored bracket-legal trinkets from slot_pool
                    cands = []
                    for it, req, side, src, easy, is_ins in slot_pool[14]:
                        if is_ins or req > bracket or (it["req"] or 0) > bracket or it["id"] in seen_t:
                            continue
                        if it["clsMask"] and not (it["clsMask"] & cls_bit):
                            continue
                        sc = score_twink_item(it, cls, sk, role, pw, bracket, 14)
                        cands.append((sc, it["id"], side, easy, src))
                    cands.sort(reverse=True)
                    for sc, iid, side, easy, src in cands:
                        if iid not in seen_t and len(picks) < 6:
                            seen_t.add(iid)
                            picks.append([iid, side, -10, easy])
                            twink_sources[iid] = src
                    for p in picks:
                        used_ids.add(p[0])
                    if picks:
                        spec_slots[14] = {"p": picks, "e": ""}
                    continue

                # Skip off-hand if 2H spec (Arms/Ret/BM/MM/Surv/Cat/Bear) unless shield/caster
                if sid == 17 and chosen_mh_is_2h and sk in ("arms", "ret", "bm", "mm", "surv", "cat", "bear"):
                    continue

                cands = []
                for it, req, side, src, easy, is_ins in slot_pool[sid]:
                    if req > bracket:
                        continue
                    if it["clsMask"] and not (it["clsMask"] & cls_bit):
                        continue
                    # Armor proficiency check
                    if it["cls"] == 4:
                        if it["sub"] in (1, 2, 3, 4) and it["sub"] > max_arm:
                            continue
                        if it["sub"] == 6 and not can_shield:
                            continue
                        # Relic slot check (7=Libram Pal, 8=Idol Dru, 9=Totem Sha)
                        if it["inv"] == 28:
                            if (it["sub"] == 7 and cls != "PALADIN") or (it["sub"] == 8 and cls != "DRUID") or (it["sub"] == 9 and cls != "SHAMAN"):
                                continue
                    elif it["cls"] == 2:
                        if it["sub"] not in allowed_w:
                            continue
                        if sid == 17 and not can_dw:
                            continue
                        # Spec weapon preferences for MainHand
                        if sid == 16:
                            if sk in ("arms", "ret") and it["inv"] != 17:
                                continue
                            if sk in ("prot", "prot_pal") and it["inv"] == 17:
                                continue
                            if sk in ("assassination", "sub") and it["sub"] != 15:
                                continue
                    # Off-hand shield enforcement for tanks
                    if sid == 17 and sk in ("prot", "prot_pal") and not (it["cls"] == 4 and it["sub"] == 6):
                        continue
                    if sid == 17 and role in ("caster", "heal") and it["cls"] == 2:
                        continue
                    # Avoid Ring 2 duplicating Ring 1 if unique
                    if sid == 12 and chosen_ring1 and it["id"] == chosen_ring1 and it["uniq"]:
                        continue
                    # Skip too-low-level items when high-level bracket has plenty
                    if bracket >= 29 and it["id"] not in TWINK_ANCHORS and req < bracket - 16 and it["ilvl"] < bracket - 8:
                        continue

                    sc = score_twink_item(it, cls, sk, role, pw, bracket, sid)
                    if sc <= 0:
                        continue
                    cands.append((sc, it["id"], side, easy, src, it["inv"]))

                cands.sort(key=lambda x: (-x[0], x[1]))
                if not cands:
                    continue

                # Select balanced top picks: up to 4 for Alliance and up to 4 for Horde (deduped)
                picked = []
                seen_ids = set()
                cnt_a, cnt_h = 0, 0
                top_sc = cands[0][0]
                for sc, iid, side, easy, src, inv in cands:
                    if iid in seen_ids:
                        continue
                    need_a = (side in (0, 1)) and cnt_a < 4
                    need_h = (side in (0, 2)) and cnt_h < 4
                    if not (need_a or need_h):
                        if cnt_a >= 4 and cnt_h >= 4:
                            break
                        continue
                    seen_ids.add(iid)
                    delta = 0 if len(picked) == 0 else min(-1, int(round(((sc - top_sc) / max(1.0, top_sc)) * 100)))
                    picked.append([iid, side, delta, easy])
                    twink_sources[iid] = src
                    used_ids.add(iid)
                    if side in (0, 1):
                        cnt_a += 1
                    if side in (0, 2):
                        cnt_h += 1
                    if len(picked) == 1:
                        if sid == 11:
                            chosen_ring1 = iid
                        elif sid == 16 and inv == 17:
                            chosen_mh_is_2h = True
                    if len(picked) >= 6:
                        break

                if picked:
                    spec_slots[sid] = {"p": picked, "e": ""}
            twink_slots_out[bracket][cls][sk] = spec_slots

    return twink_slots_out, twink_sources, used_ids


def build_pve_and_pvp_sets(cache, polestar_items, zh_names, raid_local, pvp_local, dung_by_item, raid_by_item, spec_by_item):
    """Build clean, deduplicated PVE Sets and PVP Sets databases in zhCN."""
    fc_sets = cache.get("fc_sets", {})
    pve_sets = []
    pvp_sets = []
    all_set_item_ids = set()

    # Build itemID -> set bonuses & piece metadata map from fc_sets
    bonuses_by_item = {}
    fc_piece_by_id = {}
    fc_by_id = {}
    for sid_s, sdata in fc_sets.items():
        sid = int(sid_s)
        fc_by_id[sid] = sdata
        for pc in sdata.get("pieces", []):
            fc_piece_by_id.setdefault(pc["id"], pc)
            if sdata.get("bonuses"):
                bonuses_by_item.setdefault(pc["id"], sdata["bonuses"])

    # Also build fallback PvP 6-piece bonuses by class/tier from Classic PvP sets in fc_sets
    pvp_bonus_by_class_tier = {}
    for sid, sdata in fc_by_id.items():
        slug = sdata.get("slug", "").lower()
        if any(kw in slug for kw in ("field-marshal", "warlord", "lieutenant-commander", "champion")):
            tier = "epic" if ("field-marshal" in slug or "warlord" in slug) else "blue"
            for pc in sdata.get("pieces", []):
                it = polestar_items.get(pc["id"])
                if it and it["clsMask"] in BIT_TO_CLASS and sdata.get("bonuses"):
                    pvp_bonus_by_class_tier.setdefault((BIT_TO_CLASS[it["clsMask"]], tier), sdata["bonuses"])

    # 1. Hyjal T1 (Forever Exclusive 18 spec sets — exact local Data_RaidSets.lua + real slotIDs!)
    HYJAL_6_SLOTS = [1, 3, 5, 7, 10, 8]
    HYJAL_SLOT_ZH = {1: "头盔", 3: "护肩", 5: "胸甲", 7: "护腿", 10: "手套", 8: "战靴"}
    SLOT_TO_INV_PRIMARY = {
        1: 1, 2: 2, 3: 3, 5: 5, 6: 6, 7: 7, 8: 8, 9: 9, 10: 10,
        11: 11, 12: 11, 13: 12, 14: 12, 15: 16, 16: 13, 17: 14, 18: 15,
    }
    synthetic_meta = {}
    added_pve_ids = set()
    for sid, rs in sorted(raid_local.items()):
        pieces_out = []
        min_lv = 60
        arm_sub = ARMOR_MAX.get(rs["class"], (1, 1))[1]
        cls_mask = CLASS_BIT.get(rs["class"], 0)
        for idx_p, iid in enumerate(rs["ids"]):
            it = polestar_items.get(iid)
            fpc = fc_piece_by_id.get(iid)
            slot_id = 0
            if it:
                slot_id = INV_TO_SLOTS.get(it["inv"], [0])[0]
            if not slot_id and fpc:
                slot_id = SLOT_NAME_EN_TO_ID.get(fpc.get("slot", ""), 0)
            if not slot_id:
                slot_id = HYJAL_6_SLOTS[idx_p] if idx_p < len(HYJAL_6_SLOTS) else 5
            req = (it["req"] if it else 0) or (fpc.get("req", 60) if fpc else 60)
            pieces_out.append({"id": iid, "slot": slot_id, "req": req})
            all_set_item_ids.add(iid)
            if not it:
                synthetic_meta[str(iid)] = {
                    "name": (fpc["name"] if fpc and fpc.get("name") else f"{rs['name']} · {HYJAL_SLOT_ZH.get(slot_id, '套装')}"),
                    "inv": SLOT_TO_INV_PRIMARY.get(slot_id, 5),
                    "ilvl": (fpc.get("ilvl", 66) if fpc else 66),
                    "req": req,
                    "q": 4,
                    "cls": 4,
                    "sub": arm_sub,
                    "clsM": cls_mask,
                }
        pve_sets.append({
            "id": sid,
            "name": rs["name"],
            "cat": "hyjal",
            "tierLabel": "海加尔T1(12/10)",
            "classFile": rs["class"],
            "armor": arm_sub,
            "specHint": rs["spec"],
            "side": 0,
            "minLv": min_lv,
            "source": "P1团本(12月10日开放) · 海加尔峰",
            "pieces": pieces_out,
            "bonuses": [[b[0], b[1]] for b in rs["bonuses"]],
        })
        added_pve_ids.add(sid)

    # Also capture piece metadata for any fc_sets items not yet in Polestar_ItemDB (excluding unreleased Classic Raid sets!)
    unreleased_ids, _preraid_blocked = load_phase_blocked_ids()
    for iid_fc, fpc in fc_piece_by_id.items():
        if iid_fc in unreleased_ids:
            continue
        if iid_fc not in polestar_items and str(iid_fc) not in synthetic_meta:
            slot_id = SLOT_NAME_EN_TO_ID.get(fpc.get("slot", ""), 5)
            synthetic_meta[str(iid_fc)] = {
                "name": fpc.get("name") or f"装备 #{iid_fc}",
                "inv": SLOT_TO_INV_PRIMARY.get(slot_id, 5),
                "ilvl": max(1, int(fpc.get("ilvl") or fpc.get("req") or 60)),
                "req": int(fpc.get("req") or 1),
                "q": int(fpc.get("q") or 3),
                "cls": int(fpc.get("cls") or 4),
                "sub": int(fpc.get("sub") or 0),
                "clsM": 0,
            }

    # 2. All other zhCN PVE Sets & BG Sets from foreverchanges.pro/zh-cn/sets
    seen_pve_names = set()
    for sid_s, sdata in sorted(fc_sets.items(), key=lambda kv: int(kv[0])):
        sid = int(sid_s)
        if sid in added_pve_ids:
            continue
        slug = sdata.get("slug", "").lower()
        pcs = sdata.get("pieces", [])
        if len(pcs) < 2:
            continue

        # Skip Classic/Forever R7-R13 PvP sets here (handled cleanly with exact 15-spec A/H pairing below!)
        if any(kw in slug for kw in ("field-marshal", "warlord", "lieutenant-commander", "champion", "knight-lieutenant", "blood-guard")):
            continue
        # Hard phase gate: SKIP ALL unreleased Classic Raid sets (MC/BWL/ZG/AQ20/AQ40/Naxx/Bloodvine -> Summer 2027!)
        if sid in UNRELEASED_CLASSIC_RAID_SET_IDS:
            continue
        if any(pc["id"] in unreleased_ids for pc in pcs):
            continue

        # Detect class mask & faction side from pieces
        cls_masks = set()
        max_req = 1
        max_ilvl = 0
        armor_sub = 0
        pieces_out = []
        for pc in pcs:
            iid = pc["id"]
            it = polestar_items.get(iid)
            if it and it["clsMask"] in BIT_TO_CLASS:
                cls_masks.add(BIT_TO_CLASS[it["clsMask"]])
            req = max(pc.get("req", 0), it["req"] if it else 0)
            ilvl = max(pc.get("ilvl", 0), it["ilvl"] if it else 0)
            max_req = max(max_req, req)
            max_ilvl = max(max_ilvl, ilvl)
            if pc.get("cls") == 4 and pc.get("sub") in (1, 2, 3, 4):
                armor_sub = pc["sub"]
            slot_id = SLOT_NAME_EN_TO_ID.get(pc.get("slot", ""), 0)
            if not slot_id and it:
                slot_id = INV_TO_SLOTS.get(it["inv"], [1])[0]
            pieces_out.append({"id": iid, "slot": slot_id or 1, "req": req})
            all_set_item_ids.add(iid)

        class_file = next(iter(cls_masks)) if len(cls_masks) == 1 else "ALL"

        # Battleground 3-piece sets (Highlander's / Defiler's) -> PVP Sets!
        if sid in PVP_BG_SET_IDS or "highlanders" in slug or "defilers" in slug:
            side = 1 if "highlander" in slug else (2 if "defiler" in slug else 0)
            pvp_sets.append({
                "id": sid,
                "name": sdata["name"],
                "cat": "bg",
                "tierLabel": "阿拉希战场套",
                "classFile": class_file,
                "armor": armor_sub,
                "specHint": "战场3件套",
                "side": side,
                "minLv": max_req or 60,
                "source": "阿拉希盆地 · " + ("阿拉索联军声望" if side == 1 else "污染者声望"),
                "pieces": pieces_out,
                "bonuses": sdata.get("bonuses", []),
            })
            continue

        # Classify PVE set cleanly into dungeon / leveling (unreleased Classic Raid sets already gated out above!)
        if sid in CLASSIC_RAID_SET_IDS or (max_ilvl >= 66 and len(pcs) >= 3 and class_file != "ALL" and sid not in DUNGEON_T0_SET_IDS and sid < 1500):
            continue
        elif sid in DUNGEON_T0_SET_IDS or (max_req >= 52 and len(pcs) >= 4):
            cat = "dungeon"
            tier_lbl = "T0.5 地下城" if (512 <= sid <= 520 or 1667 <= sid <= 1676) else ("T0 地下城" if 181 <= sid <= 189 else "5人本套装")
            src = "当前可刷 · 经典 5 人本 / T0.5 任务"
        else:
            cat = "leveling"
            tier_lbl = f"{max_req or max(15, max_ilvl - 5)}级套装"
            src = "当前可刷 · 练级副本 / 专业制造"

        # Deduplicate duplicate Classic + Forever T0.5 set IDs (prefer higher Forever ID >= 1600)
        dedup_key = (cat, sdata["name"], class_file, len(pcs))
        if dedup_key in seen_pve_names and sid < 1600:
            continue
        seen_pve_names.add(dedup_key)

        pve_sets.append({
            "id": sid,
            "name": sdata["name"],
            "cat": cat,
            "tierLabel": tier_lbl,
            "classFile": class_file,
            "armor": armor_sub,
            "specHint": CLASS_ZH.get(class_file, "通用"),
            "side": 0,
            "minLv": max_req or max(10, max_ilvl - 5),
            "source": src,
            "pieces": pieces_out,
            "bonuses": sdata.get("bonuses", []),
        })

    # Sort PVE sets: Today's obtainable Dungeon (T0.5/T0/5-man) -> Leveling -> Dec 10 P1 Hyjal T1 preview!
    cat_order = {"dungeon": 1, "leveling": 2, "hyjal": 3}
    pve_sets.sort(key=lambda s: (cat_order.get(s["cat"], 9), -s["minLv"], -len(s["pieces"]), s["id"]))

    # 3. Forever 1.60.1 PVP 6-Piece Sets (R12-R13 Epic + R7-R10 Blue x 15 specs x Alliance/Horde!)
    synth_id = 90000
    for entry in pvp_local:
        cls = entry["class"]
        spec_code = entry["spec"]
        spec_zh = PVP_SPEC_ZH.get(spec_code, spec_code)
        cls_zh = CLASS_ZH.get(cls, cls)
        for tier in ("epic", "blue"):
            for s_key, side_num in (("A", 1), ("H", 2)):
                ids = entry[tier][s_key]
                if not ids:
                    continue
                synth_id += 1
                pieces_out = []
                bonuses = None
                for iid in ids:
                    it = polestar_items.get(iid)
                    fpc = fc_piece_by_id.get(iid)
                    slot_id = INV_TO_SLOTS.get(it["inv"], [0])[0] if it else 0
                    if not slot_id and fpc:
                        slot_id = SLOT_NAME_EN_TO_ID.get(fpc.get("slot", ""), 0)
                    req = (it["req"] if it else 0) or (fpc.get("req", 60) if fpc else 60)
                    pieces_out.append({"id": iid, "slot": slot_id or 1, "req": req})
                    all_set_item_ids.add(iid)
                    if not bonuses and iid in bonuses_by_item:
                        bonuses = bonuses_by_item[iid]
                if not bonuses:
                    bonuses = pvp_bonus_by_class_tier.get((cls, tier), [])
                if tier == "epic":
                    title_prefix = "大元帅" if side_num == 1 else "高阶督军"
                    tier_lbl = "R12-R13 史诗紫装"
                    src = "军衔 R12-R13 · " + ("暴风城荣誉大厅" if side_num == 1 else "奥格瑞玛荣誉大厅")
                else:
                    title_prefix = "少校" if side_num == 1 else "勇士"
                    tier_lbl = "R7-R10 精良蓝装"
                    src = "军衔 R7-R10 · " + ("暴风城荣誉大厅" if side_num == 1 else "奥格瑞玛荣誉大厅")
                spec_suffix = f"（{spec_zh}）" if spec_code != "all" else ""
                pvp_sets.append({
                    "id": synth_id,
                    "name": f"{title_prefix} · {cls_zh}战甲{spec_suffix}",
                    "cat": tier,
                    "tierLabel": tier_lbl,
                    "classFile": cls,
                    "armor": ARMOR_MAX[cls][1],
                    "specHint": spec_zh,
                    "side": side_num,
                    "minLv": 60,
                    "source": src,
                    "pieces": pieces_out,
                    "bonuses": bonuses,
                })

    pvp_cat_order = {"epic": 1, "blue": 2, "bg": 3}
    pvp_sets.sort(key=lambda s: (pvp_cat_order.get(s["cat"], 9), s["classFile"], s["side"], s["id"]))
    return pve_sets, pvp_sets, all_set_item_ids, synthetic_meta


def resolve_lv60_pvp_bis(cache, polestar_items, pvp_local, zh_sources):
    """Build Lv.60 PVP BiS SlotLists across all 28 specs with Alliance/Horde counterpart pairing."""
    # Map Alliance Forever PvP set piece ID -> exact Horde counterpart ID (and reverse)
    a_to_h = {}
    for entry in pvp_local:
        for tier in ("blue", "epic"):
            a_ids = entry[tier]["A"]
            h_ids = entry[tier]["H"]
            for a, h in zip(a_ids, h_ids):
                a_to_h[a] = h
    # Classic R12-R13 / R10 common A->H pairs
    classic_a_to_h = {
        16478: 16542, 16480: 16544, 16477: 16541, 16479: 16543, 16483: 16545, 16484: 16548, 16481: 16546,
        16455: 16561, 16457: 16562, 16453: 16563, 16456: 16564, 16446: 16558, 16448: 16560,
        16441: 16533, 16444: 16536, 16443: 16535, 16442: 16534, 16440: 16539, 16437: 16540,
        16465: 16566, 16468: 16568, 16466: 16565, 16467: 16567, 16462: 16569, 16463: 16571,
        16451: 16550, 16452: 16551, 16449: 16549, 16450: 16552, 16447: 16554, 16445: 16555,
        16415: 16505, 16416: 16507, 16413: 16509, 16414: 16508, 16419: 16506, 16420: 16504,
        16433: 16525, 16436: 16528, 16434: 16526, 16435: 16527, 16432: 16529, 16431: 16530,
        18854: 18834, 18864: 274444, 18856: 18846, 18857: 18849, 18862: 18851, 274445: 18845,
        18859: 18850, 18858: 18852, 18863: 18853, 19514: 19510, 19522: 19518, 20073: 20068,
    }
    a_to_h.update(classic_a_to_h)

    fdb_pvp = cache.get("fdb_pvp", {})
    _unrel, preraid_blocked = load_phase_blocked_ids()
    # Optional Pre-Raid PVE BiS cache fallback when a PVP slot loses all picks after purging Naxx/AQ40/MC items
    pve_bis_fc60 = {}
    bis_cache_p = os.path.join(ROOT, "tools", "forever_bis_cache.json")
    if os.path.exists(bis_cache_p):
        try:
            bc_j = json.load(open(bis_cache_p, encoding="utf-8"))
            from sync_forever_bis import FC_SPEC_ROUTES
            fc60 = bc_j.get("fc", {}).get("60", {})
            for slug, targets in FC_SPEC_ROUTES:
                if fc60.get(slug):
                    for c_f, s_k in targets:
                        pve_bis_fc60[(c_f, s_k)] = fc60[slug]
        except Exception:
            pass

    lv60_out = {}
    used_ids = set()

    for cls, sk in ALL_SPECS:
        lv60_out.setdefault(cls, {})
        # Bear druid shares feral PVP BiS if no separate bear page
        raw = fdb_pvp.get(f"{cls}:{sk}") or (fdb_pvp.get("DRUID:cat") if (cls == "DRUID" and sk == "bear") else {}) or {}
        fc_fb = pve_bis_fc60.get((cls, sk), {})
        spec_slots = {}
        for sid_s, sdata in raw.items():
            sid = int(sid_s)
            picks = []
            seen = set()
            for pk in sdata.get("picks", []):
                iid = pk["id"]
                if iid in preraid_blocked or iid not in polestar_items:
                    continue
                side = pk.get("side", 0)
                delta = pk.get("delta", 0)
                easy = pk.get("easy", 0)
                if iid not in seen:
                    seen.add(iid)
                    # If we know the exact Horde counterpart, tag primary as side=1 and insert Horde side=2!
                    hid = a_to_h.get(iid)
                    if hid and hid not in preraid_blocked and hid in polestar_items and hid != iid:
                        picks.append([iid, 1, delta, easy])
                        used_ids.add(iid)
                        if hid not in seen:
                            seen.add(hid)
                            picks.append([hid, 2, delta, easy])
                            used_ids.add(hid)
                    else:
                        picks.append([iid, 0 if side == 1 and not hid else side, delta, easy])
                        used_ids.add(iid)
                if len(picks) >= 6:
                    break
            # Backfill from Pre-Raid ForeverChanges Lv.60 if filtering out Naxx/AQ40 left < 2 picks
            if len(picks) < 2:
                fb_slot = fc_fb.get(str(sid)) or fc_fb.get(sid) or {}
                for fp in fb_slot.get("picks", []):
                    fiid = int(fp["id"])
                    if fiid not in seen and fiid not in preraid_blocked and fiid in polestar_items:
                        seen.add(fiid)
                        picks.append([fiid, int(fp.get("side") or 0), -5 if picks else 0, int(fp.get("easy") or 0)])
                        used_ids.add(fiid)
                        if len(picks) >= 4:
                            break
            if picks:
                spec_slots[sid] = {"p": picks, "e": sanitize_preraid_enchant(sdata.get("enchant", ""))}
        lv60_out[cls][sk] = spec_slots

    return lv60_out, used_ids


def build_battlegrounds_data(spear_rep, ab_rep, spec_by_item, polestar_items):
    """Build 4 Battlegrounds reputation reward tables (Spear, AB, WSG, AV)."""
    wsg = {st: {"A": [], "H": []} for st in ("friendly", "honored", "revered", "exalted")}
    av = {st: {"A": [], "H": []} for st in ("friendly", "honored", "revered", "exalted")}
    st_map = {"友善": "friendly", "尊敬": "honored", "崇敬": "revered", "崇拜": "exalted"}

    for iid, (kind, side, fac, standing, lbl) in sorted(spec_by_item.items()):
        if kind != "rep" or iid not in polestar_items:
            continue
        sk = st_map.get(standing)
        if not sk:
            continue
        s_key = "A" if side == 1 else ("H" if side == 2 else None)
        if not s_key:
            continue
        if fac in ("银翼要塞", "战歌氏族"):
            wsg[sk][s_key].append(iid)
        elif fac in ("雷矛卫队", "霜狼氏族"):
            av[sk][s_key].append(iid)

    bgs = [
        {
            "key": "spear", "name": "暗矛群岛（无限服专属）", "minLv": 30, "size": 15,
            "repA": "暗矛远征军", "repH": "暗矛部族", "rep": spear_rep,
        },
        {
            "key": "ab", "name": "阿拉希盆地", "minLv": 20, "size": 15,
            "repA": "阿拉索联军", "repH": "污染者", "rep": ab_rep,
        },
        {
            "key": "wsg", "name": "战歌峡谷", "minLv": 10, "size": 10,
            "repA": "银翼要塞", "repH": "战歌氏族", "rep": wsg,
        },
        {
            "key": "av", "name": "奥特兰克山谷", "minLv": 51, "size": 40,
            "repA": "雷矛卫队", "repH": "霜狼氏族", "rep": av,
        },
    ]
    bg_ids = set()
    for bg in bgs:
        for st in ("friendly", "honored", "revered", "exalted"):
            for s_key in ("A", "H"):
                # Keep only items valid in polestar_items (wearable gear/weapons)
                valid = [iid for iid in (bg["rep"].get(st, {}).get(s_key) or []) if iid in polestar_items]
                bg["rep"].setdefault(st, {})[s_key] = valid
                bg_ids.update(valid)
    return bgs, bg_ids


def write_gear_sets_lua(pve_sets, pvp_sets, ranks, bgs):
    lines = [
        "-- GearForge Data/GearSets.lua",
        "-- AUTO-GENERATED by tools/sync_forever_sets_and_pvp.py — DO NOT HAND-EDIT.",
        "-- WoW: Forever 1.60.1 PVE Sets (Hyjal T1 + Classic Raids + T0/T0.5 + Leveling),",
        "-- PVP Sets (R12-R13 Epic + R7-R10 Blue + BG Sets), R1-R14 Ranks & 4 Battleground Rep Tables.",
        "",
        "local _, ns = ...",
        "local GS = {}",
        "ns.GearSets = GS",
        "",
    ]

    def emit_set_list(var_name, set_list):
        lines.append(f"GS.{var_name} = {{")
        for s in set_list:
            pcs_s = ",".join(f"{{{p['id']},{p['slot']},{p['req']}}}" for p in s["pieces"])
            bon_s = ",".join(f'{{{b[0]},"{lua_escape(b[1])}"}}' for b in s["bonuses"])
            lines.append(
                f'  {{id={s["id"]},name="{lua_escape(s["name"])}",cat="{s["cat"]}",tier="{lua_escape(s["tierLabel"])}",'
                f'cls="{s["classFile"]}",arm={s.get("armor", 0)},spec="{lua_escape(s.get("specHint", ""))}",'
                f'side={s["side"]},minLv={s["minLv"]},src="{lua_escape(s["source"])}",'
                f'p={{{pcs_s}}},b={{{bon_s}}}}},'
            )
        lines.append("}")
        lines.append("")

    emit_set_list("PveSets", pve_sets)
    emit_set_list("PvpSets", pvp_sets)

    # R1-R14 Ranks
    lines.append("GS.PvpRanks = {")
    for r in ranks:
        rt = RANK_TITLES.get(r["rank"], (f"R{r['rank']}", f"R{r['rank']}", ""))
        a_s = ",".join(str(x) for x in r["a"])
        h_s = ",".join(str(x) for x in r["h"])
        s_s = ",".join(str(x) for x in r["s"])
        lines.append(
            f'  {{rank={r["rank"]},aTitle="{rt[0]}",hTitle="{rt[1]}",pts={r["pts"]},cum={r["cum"]},week={r["week"]},'
            f'note="{lua_escape(rt[2])}",a={{{a_s}}},h={{{h_s}}},marks={{{s_s}}}}},'
        )
    lines.append("}")
    lines.append("")

    # 4 Battlegrounds
    lines.append("GS.Battlegrounds = {")
    for bg in bgs:
        rep_parts = []
        for st in ("friendly", "honored", "revered", "exalted"):
            a_s = ",".join(str(x) for x in bg["rep"].get(st, {}).get("A", []))
            h_s = ",".join(str(x) for x in bg["rep"].get(st, {}).get("H", []))
            rep_parts.append(f'{st}={{A={{{a_s}}},H={{{h_s}}}}}')
        lines.append(
            f'  {{key="{bg["key"]}",name="{lua_escape(bg["name"])}",minLv={bg["minLv"]},size={bg["size"]},'
            f'repA="{lua_escape(bg["repA"])}",repH="{lua_escape(bg["repH"])}",rep={{{",".join(rep_parts)}}}}},'
        )
    lines.append("}")
    lines.append("")

    lines.append(
        f"GS.Meta = {{ pveSets = {len(pve_sets)}, pvpSets = {len(pvp_sets)}, ranks = {len(ranks)}, bgs = {len(bgs)} }}"
    )
    with open(OUT_SETS_LUA, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


def write_pvp_bis_lua(twink_slots, lv60_slots, sources):
    all_levels = {19: twink_slots[19], 29: twink_slots[29], 39: twink_slots[39], 49: twink_slots[49], 60: lv60_slots}
    uniq_items = set()
    spec_counts = {}

    lines = [
        "-- GearForge Data/PvpBis.lua",
        "-- AUTO-GENERATED by tools/sync_forever_sets_and_pvp.py — DO NOT HAND-EDIT.",
        "-- WoW: Forever 1.60.1 PVP BiS across 5 Brackets (19/29/39/49 Twink BG + Lv.60 PVP) x 28 Specs.",
        "",
        "local _, ns = ...",
        "local P = {}",
        "ns.PvpBis = P",
        "P.Levels = { 19, 29, 39, 49, 60 }",
        "P.SlotLists = {}",
        "",
    ]

    for lv in (19, 29, 39, 49, 60):
        cmap = all_levels[lv]
        spec_counts[lv] = sum(len(smap) for smap in cmap.values())
        lines.append(f"P.SlotLists[{lv}] = {{")
        for cls in sorted(cmap.keys()):
            lines.append(f"  {cls} = {{")
            for sk in sorted(cmap[cls].keys()):
                sl = cmap[cls][sk]
                slot_chunks = []
                for sid in sorted(sl.keys()):
                    sd = sl[sid]
                    p_str = ",".join(f"{{{p[0]},{p[1]},{p[2]},{p[3]}}}" for p in sd["p"])
                    for p in sd["p"]:
                        uniq_items.add(p[0])
                    ench = lua_escape(sd.get("e", ""))
                    if ench:
                        slot_chunks.append(f'[{sid}]={{p={{{p_str}}},e="{ench}"}}')
                    else:
                        slot_chunks.append(f"[{sid}]={{p={{{p_str}}}}}")
                lines.append(f"    {sk} = {{{','.join(slot_chunks)}}},")
            lines.append("  },")
        lines.append("}")
        lines.append("")

    # Compact zhCN source hints for PVP BiS items
    lines.append("P.Sources = {")
    for iid in sorted(uniq_items):
        src = sources.get(iid)
        if src:
            lines.append(f'  [{iid}]="{lua_escape(src)}",')
    lines.append("}")
    lines.append("")

    lines.extend([
        "function P.PickDefaultLevel(playerLv)",
        "  playerLv = playerLv or 60",
        "  if playerLv <= 19 then return 19",
        "  elseif playerLv <= 29 then return 29",
        "  elseif playerLv <= 39 then return 39",
        "  elseif playerLv <= 49 then return 49",
        "  else return 60 end",
        "end",
        "",
        "function P.GetSpecList(classFile, specKey, level)",
        "  local lv = level or 60",
        "  local byCls = P.SlotLists[lv]",
        "  if not byCls then lv = 60; byCls = P.SlotLists[60] end",
        "  local smap = byCls and byCls[classFile]",
        "  if not smap then return nil, lv end",
        "  if smap[specKey] then return smap[specKey], lv end",
        "  for _, v in pairs(smap) do return v, lv end",
        "  return nil, lv",
        "end",
        "",
        f"P.Meta = {{ levels = 5, uniqueItems = {len(uniq_items)}, specsPerLevel = 28 }}",
    ])

    with open(OUT_PVPBIS_LUA, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    return uniq_items, spec_counts


def main():
    force_refresh = "--refresh" in sys.argv
    polestar_items = load_polestar_items()
    zh_names, zh_sources = load_zh_names_and_sources()
    quest_by_item, dung_by_item, raid_by_item, spec_by_item = load_local_quest_and_dungeon_maps()
    raid_local = parse_local_raid_sets()
    pvp_local, spear_rep, ab_rep, ranks = parse_local_pvp_data()
    pvp_weights = load_spec_pvp_weights()

    print(f"[sync_sets_pvp] Local Forever DB: {len(polestar_items)} items, {len(zh_names)} zhCN names, {len(raid_local)} Hyjal T1 sets, {len(pvp_local)} PvP spec tables")
    cache = load_or_fetch_web_cache(force_refresh=force_refresh)

    pve_sets, pvp_sets, set_item_ids, synthetic_meta = build_pve_and_pvp_sets(
        cache, polestar_items, zh_names, raid_local, pvp_local, dung_by_item, raid_by_item, spec_by_item
    )
    bgs, bg_ids = build_battlegrounds_data(spear_rep, ab_rep, spec_by_item, polestar_items)
    rank_ids = set()
    for r in ranks:
        for iid in (r["a"] + r["h"]):
            if iid in polestar_items:
                rank_ids.add(iid)

    lv60_pvp, lv60_ids = resolve_lv60_pvp_bis(cache, polestar_items, pvp_local, zh_sources)
    twink_pvp, twink_sources, twink_ids = compile_twink_pvp_bis(
        polestar_items, zh_names, quest_by_item, dung_by_item, spec_by_item, spear_rep, ab_rep, pvp_weights
    )

    merged_sources = dict(zh_sources)
    merged_sources.update(twink_sources)
    pvp_bis_ids, spec_counts = write_pvp_bis_lua(twink_pvp, lv60_pvp, merged_sources)
    write_gear_sets_lua(pve_sets, pvp_sets, ranks, bgs)

    all_extra = sorted(set_item_ids | bg_ids | rank_ids | pvp_bis_ids)
    cache["all_extra_item_ids"] = all_extra
    cache["synthetic_item_meta"] = synthetic_meta
    with open(CACHE_PATH, "w", encoding="utf-8") as f:
        json.dump(cache, f, ensure_ascii=False)

    print(f"[sync_sets_pvp] Wrote GearSets.lua: {len(pve_sets)} PVE sets, {len(pvp_sets)} PVP sets, {len(ranks)} ranks, {len(bgs)} battlegrounds")
    print(f"[sync_sets_pvp] Wrote PvpBis.lua: 5 brackets {spec_counts}, {len(pvp_bis_ids)} unique PVP BiS items")
    print(f"[sync_sets_pvp] Cached {len(all_extra)} total PVE/PVP set & PVP BiS itemIDs -> {CACHE_PATH}")


if __name__ == "__main__":
    main()
