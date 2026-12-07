#!/usr/bin/env python3
"""
GearForge WoW: Forever 1.60.1 Content-Phase Truth Module
Shared by build_gear_db.py, sync_forever_bis.py & sync_forever_sets_and_pvp.py.

Official Blizzard WoW: Forever 1.60.1 Raid Schedule (verified against blizzard.com & DungeonsForever/RaidUI.lua):
  * Current Live State (before 2026-12-10 CN): Pure Pre-Raid (P0 团本前 — 0 raids open!)
  * Phase 1 First Raids (opens 2026-12-09 US / 2026-12-10 CN):
      - 深穴 (The Barrow Deeps, 10-man)
      - 海加尔峰 (Mount Hyjal, 20-man — drops 18 Hyjal T1 sets)
      - 奥妮克希亚的巢穴 (Onyxia's Lair, 40-man)
  * Classic Raid Remake (MC / BWL / ZG / AQ20 / AQ40 / Naxx):
      - NOT OPEN UNTIL SUMMER 2027! Completely excluded from current live item/set/BiS pools!
"""

import json
import os
import re

ROOT = "/Users/tigerio/workspaces/wowaddons/GearForge"

# Unreleased Classic Raid instances (Summer 2027 Remake — NEVER show in current Pre-Raid / P1!)
UNRELEASED_RAID_INSTS = {
    "molten-core",
    "blackwing-lair",
    "zulgurub",
    "ruins-of-ahnqiraj",
    "ahnqiraj-temple",
    "naxxramas",
}

# Only Phase 1 raid present in Classic Codex (opens 2026-12-10 CN alongside 深穴 & 海加尔峰)
PHASE1_RAID_INSTS = {
    "onyxias-lair",
}

# Unreleased Raid-only Reputation Factions (ZG & AQ40)
UNRELEASED_REP_FACTIONS = {
    "赞达拉部族",
    "诺兹多姆的子嗣",
}

# Unreleased Classic Raid Map/Zone IDs (NOT including 249 Onyxia's Lair)
UNRELEASED_RAID_MAP_IDS = {
    309,  # Zul'Gurub
    320,  # Temple of Ahn'Qiraj
    409,  # Molten Core
    469,  # Blackwing Lair
    509,  # Ruins of Ahn'Qiraj
    531,  # Temple of Ahn'Qiraj
    533,  # Naxxramas
}

UNRELEASED_QUEST_KEYWORDS_EN = (
    "ahn'qiraj", "naxxramas", "molten core", "blackwing lair", "zul'gurub",
    "nefarian", "cthun", "c'thun", "hakkar", "kel'thuzad", "ragnaros",
    "broodlord", "chromaggus", "vaelastrasz", "ossirian", "sapphiron",
    "icebane", "glacial", "polar", "icy scale", "scepter of the shifting sands",
    "lord of blackrock", "savior of kalimdor",
)

UNRELEASED_QUEST_KEYWORDS_ZH = (
    "熔火之心", "黑翼之巢", "祖尔格拉布", "安其拉", "纳克萨玛斯",
    "奈法利安", "克苏恩", "拉格纳罗斯", "哈卡", "克尔苏加德",
    "冰川", "破冰", "北极", "寒鳞", "噩梦显现", "时光之王的财宝", "流沙节杖",
    "我只会唱这一首歌", "赞达拉", "诺兹多姆", "卡利姆多的救世主", "黑石之王",
)

# Unreleased Classic Raid Set IDs (MC T1, BWL T2, ZG, AQ20, AQ40 T2.5, Naxx T3, classic raid weapon/ring sets)
UNRELEASED_CLASSIC_RAID_SET_IDS = {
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
    # Raid minor weapon/ring/craft sets (Dal'Rend is UBRS #261 -> keep #261! Remove ZG/AQ/MC raid sets!)
    461, 462, 463, 464, 465, 466, 489, 441, 442, 443, 444,
}
# Note: Set #261 = Dal'Rend's Arms (UBRS 5/10-man pre-raid!), #441-#444 = Bloodvine/Primal Batskin/Blood Tiger/Bloodsoul (ZG raid mats!)

# Unreleased Classic Raid-Crafted / Legendaries / World Bosses / Scepter / Frozen-Rune IDs
# (Items that require MC/BWL/ZG/AQ/Naxx drops or unreleased World Bosses)
UNRELEASED_SPECIAL_IDS = set().union(
    # Legendaries (Sulfuras / Thunderfury / Atiesh)
    {17182, 19019, 22589, 22630, 22631, 22632},
    # MC / BWL Raid-Core Crafted (Fiery Core, Lava Core, Elementium, Dark Iron Raid smithing)
    set(range(19148, 19179)),
    {17014, 17015, 19140, 19142, 19143, 19144, 19145, 19146, 19147},
    # ZG Rep Necks/Rings, Bloodvine, Primal Batskin, Blood Tiger, Bloodsoul, ZG Quest rewards
    # IMPORTANT: #19578-#19597 are Warsong Gulch (战歌峡谷) PvP bracers (ACTIVE TODAY!) — NEVER block them!
    {19574, 19575, 19576, 19577},
    set(range(19598, 19622)),
    set(range(19682, 19696)),
    set(range(19822, 19849)),
    {20216, 19951, 19952, 19953, 19954, 19955, 19956, 19957, 19958, 19959},
    # BWL Nefarian Head & AQ40 C'Thun Eye quest rewards
    {19366, 19383, 19384, 21709, 21710, 21712},
    # AQ20 / AQ40 Obsidian Crafted, Scepter Quest Chain, Silithus Raid rewards
    set(range(20476, 20482)),
    set(range(21520, 21533)),
    set(range(22191, 22201)),
    # Naxxramas Frozen Rune Crafted (Glacial / Icebane / Polar / Icy Scale) & Naxx Quest rewards
    set(range(22652, 22709)),
    {23069, 23070, 23025, 23027, 23237},
    # Classic World Bosses (Lord Kazzak, Azuregos, 4 Dragons of Nightmare)
    {17070, 17111, 17112, 17113, 18208, 18541, 18542, 18543, 18544, 18545, 18546, 18547},
    set(range(19130, 19136)),
    set(range(20577, 20645)),
)

# Phase 1 Onyxia-only rewards (opens 2026-12-10 CN — allowed in P1 preview, NEVER in Pre-Raid BiS!)
PHASE1_ONYXIA_QUEST_IDS = {
    18403,  # Ring of Binding / Dragonslayer's Signet
    18404,  # Onyxia Tooth Pendant
    18406,  # Onyxia Blood Talisman
}

# Pre-Raid Enchant Replacement Map: never recommend unreleased ZG/Naxx/Zandalar enchants!
UNRELEASED_ENCH_REPLACEMENTS = {
    "祖格牧师附魔": "专注秘药(+8法伤/治疗)",
    "祖格法系附魔": "专注秘药(+8法伤)",
    "祖格战士附魔": "防护秘药(+1%躲闪) / 体质秘药(+100血)",
    "祖格猎人附魔": "贪婪秘药(+8敏捷)",
    "祖格盗贼附魔": "贪婪秘药(+8敏捷)",
    "祖格骑士附魔": "专注秘药(+8法伤) / 体质秘药(+100血)",
    "祖格萨满附魔": "专注秘药(+8法伤) / 贪婪秘药(+8属性)",
    "祖格术士附魔": "专注秘药(+8法伤)",
    "祖格德鲁伊附魔": "专注秘药(+8法伤) / 贪婪秘药(+8属性)",
    "天灾的威严": "银色黎明护肩附魔(+5抗性)",
    "天灾的活力": "银色黎明护肩附魔(+5抗性)",
    "天灾的能量": "银色黎明护肩附魔(+5抗性)",
    "天灾的坚韧": "银色黎明护肩附魔(+5抗性)",
    "赞达拉力量徽记": "银色黎明护肩附魔(+5抗性)",
    "赞达拉魔精徽记": "银色黎明护肩附魔(+5抗性)",
    "赞达拉宁静徽记": "银色黎明护肩附魔(+5抗性)",
}


def sanitize_preraid_enchant(ench_zh: str) -> str:
    """Replace any unreleased ZG/Naxx/Zandalar enchant hint with a Pre-Raid obtainable enchant."""
    if not ench_zh:
        return ""
    for prefix, replacement in UNRELEASED_ENCH_REPLACEMENTS.items():
        if prefix in ench_zh:
            return replacement
    return ench_zh


def is_unreleased_quest(q_name_zh: str, q_title_en: str, zone_id: int) -> bool:
    if zone_id in UNRELEASED_RAID_MAP_IDS:
        return True
    zh = q_name_zh or ""
    en = (q_title_en or "").lower()
    if any(k in zh for k in UNRELEASED_QUEST_KEYWORDS_ZH):
        return True
    if any(k in en for k in UNRELEASED_QUEST_KEYWORDS_EN):
        return True
    return False


def is_unreleased_codex_item(iid: int, citem: dict) -> bool:
    """True if item belongs EXCLUSIVELY to an unreleased Classic Raid (MC/BWL/ZG/AQ20/AQ40/Naxx), raid-rep, or world boss."""
    if iid in UNRELEASED_SPECIAL_IDS:
        return True
    if not citem:
        return False
    # Never block world-drop greens or 5-man dungeon drops that merely share raid trash loot tables!
    if citem.get("raidInst") in UNRELEASED_RAID_INSTS and not citem.get("dungInst") and not citem.get("world"):
        return True
    rep = citem.get("rep")
    if rep and rep.get("name") in UNRELEASED_REP_FACTIONS:
        return True
    return False


def build_blocked_sets_from_codex(codex_items: dict):
    """
    Returns (unreleased_ids, preraid_blocked_ids):
      - unreleased_ids: items exclusively from MC/BWL/ZG/AQ20/AQ40/Naxx + ZG/AQ rep + World Bosses + classic raid sets
      - preraid_blocked_ids: unreleased_ids + Onyxia drops/head rewards (for strict 100% Pre-Raid Lv.60 BiS!)
    """
    unreleased = set(UNRELEASED_SPECIAL_IDS)
    ony_ids = set(PHASE1_ONYXIA_QUEST_IDS)

    for iid_s, citem in (codex_items or {}).items():
        try:
            iid = int(iid_s)
        except Exception:
            continue
        rinst = citem.get("raidInst")
        # Only block items that are EXCLUSIVELY raid drops (not 5-man dungeon drops or world drops)
        if not citem.get("dungInst") and not citem.get("world"):
            if rinst in UNRELEASED_RAID_INSTS:
                unreleased.add(iid)
            elif rinst in PHASE1_RAID_INSTS:
                ony_ids.add(iid)
        rep = citem.get("rep")
        if rep and rep.get("name") in UNRELEASED_REP_FACTIONS:
            unreleased.add(iid)

    # Also include all pieces of UNRELEASED_CLASSIC_RAID_SET_IDS from cached fc_sets
    sets_cache_path = os.path.join(ROOT, "tools", "forever_sets_pvp_cache.json")
    if os.path.exists(sets_cache_path):
        try:
            sc = json.load(open(sets_cache_path, encoding="utf-8"))
            for sid_s, sdata in (sc.get("fc_sets") or {}).items():
                if int(sid_s) in UNRELEASED_CLASSIC_RAID_SET_IDS:
                    for pc in sdata.get("pieces", []):
                        unreleased.add(int(pc["id"]))
        except Exception:
            pass

    preraid_blocked = unreleased | ony_ids
    return unreleased, preraid_blocked
