#!/usr/bin/env python3
"""
GearForge offline data compiler #4 (v2): tools/sync_forever_bis.py
Dual-source WoW: Forever 1.60.1 BiS compiler across ALL 5 level phases (20, 30, 40, 50, 60)
and ALL 9 classes x 28 specs:
  1. Lv.20 & Lv.30: Local DungeonsForeverGear/Core/Data/Data_BIS.lua (offline, zhCN, A/H aware)
  2. Lv.40 & Lv.50: ForeverChanges (https://foreverchanges.pro/bis/level-{40,50}/*)
  3. Lv.60:         ForeverDB (https://foreverdb.net/bis/*/* — all 27 specs)
                    + ForeverChanges (https://foreverchanges.pro/bis/level-60/* — A/H & easy alts + bear tank)

Caches raw fetched tables into tools/forever_bis_cache.json so offline rebuilds work deterministically.
Pass --refresh to re-fetch live web data from ForeverChanges & ForeverDB.
Cross-validates every itemID against local WoW: Forever 1.60.1 Polestar_ItemDB + Forever.lua + zhCN sources.

Outputs:
  - tools/forever_bis_cache.json
  - GearForge/Data/BisTags.lua  (backwards-compatible ByLevel + GetTag + new full 16-slot SlotLists & Sources)
"""

import concurrent.futures
import tempfile
from contextlib import contextmanager
import html as html_lib
import json
import os
import re
import subprocess
import sys
import urllib.request
from datetime import date
from itertools import zip_longest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ADDONS = os.environ.get("GEARFORGE_SOURCE_ADDONS") or "/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns"
CACHE_PATH = os.path.join(ROOT, "tools", "forever_bis_cache.json")
OUT_LUA = os.path.join(ROOT, "GearForge", "Data", "BisTags.lua")

TOFU_MAP = {
    "\u2212": "-",
    "\u25be": "v",
    "\u25b6": ">",
    "\u2713": "OK",
    "\u2605": "*",
    "\u00bb": ">>",
    "\u2192": "->",
    "\u2013": "-",
    "\u2014": "-",
    "\u25cb": "o",
    "\u25cf": "*",
    "\u2018": "'",
    "\u2019": "'",
    "\u201c": '"',
    "\u201d": '"',
}


def clean_text(s):
    if not s:
        return ""
    s = html_lib.unescape(str(s))
    for k, v in TOFU_MAP.items():
        s = s.replace(k, v)
    s = re.sub(r"\s+", " ", s).strip()
    return s


def lua_str(s):
    s = clean_text(s)
    s = s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ").replace("\r", "")
    return f'"{s}"'


# Canonical 18 paperdoll slot IDs
SLOT_FROM_SLUG = {
    "head": 1,
    "neck": 2,
    "shoulder": 3,
    "shoulders": 3,
    "back": 15,
    "cloak": 15,
    "chest": 5,
    "wrist": 9,
    "wrists": 9,
    "hands": 10,
    "waist": 6,
    "legs": 7,
    "feet": 8,
    "finger": 11,
    "ring": 11,
    "ring 1": 11,
    "finger 1": 11,
    "finger1": 11,
    "finger2": 12,
    "ring 2": 12,
    "finger 2": 12,
    "trinket": 13,
    "trinket 1": 13,
    "trinket1": 13,
    "trinket2": 14,
    "trinket 2": 14,
    "main-hand": 16,
    "main hand": 16,
    "two-hand": 16,
    "two-hand weapon": 16,
    "weapon": 16,
    "off-hand": 17,
    "off hand": 17,
    "offhand": 17,
    "held": 17,
    "shield": 17,
    "ranged": 18,
    "wand": 18,
    "relic": 18,
    "idol": 18,
    "libram": 18,
    "totem": 18,
}

# ForeverChanges 21 spec paths -> list of GearForge (classFile, specKey) targets
FC_SPEC_ROUTES = [
    ("warrior",              [("WARRIOR", "arms"), ("WARRIOR", "fury")]),
    ("warrior/tank",         [("WARRIOR", "prot")]),
    ("paladin",              [("PALADIN", "ret")]),
    ("paladin/holy",         [("PALADIN", "holy_pal")]),
    ("paladin/tank",         [("PALADIN", "prot_pal")]),
    ("hunter",               [("HUNTER", "bm"), ("HUNTER", "mm"), ("HUNTER", "surv")]),
    ("rogue",                [("ROGUE", "combat"), ("ROGUE", "sub")]),
    ("rogue/assassination",  [("ROGUE", "assassination")]),
    ("priest",               [("PRIEST", "shadow")]),
    ("priest/holy",          [("PRIEST", "holy_priest"), ("PRIEST", "disc")]),
    ("mage",                 [("MAGE", "frost")]),
    ("mage/fire",            [("MAGE", "fire")]),
    ("mage/arcane",          [("MAGE", "arcane")]),
    ("warlock",              [("WARLOCK", "affliction"), ("WARLOCK", "demo"), ("WARLOCK", "destro")]),
    ("shaman",               [("SHAMAN", "ele")]),
    ("shaman/enhancement",   [("SHAMAN", "enh")]),
    ("shaman/restoration",   [("SHAMAN", "resto_sham")]),
    ("druid",                [("DRUID", "cat")]),
    ("druid/tank",           [("DRUID", "bear")]),
    ("druid/balance",        [("DRUID", "balance")]),
    ("druid/restoration",    [("DRUID", "resto_druid")]),
]

# ForeverDB 27 Lv.60 spec paths -> GearForge (classFile, specKey)
FDB_SPEC_ROUTES = [
    ("warrior/arms",          ("WARRIOR", "arms")),
    ("warrior/fury",          ("WARRIOR", "fury")),
    ("warrior/protection",    ("WARRIOR", "prot")),
    ("paladin/retribution",   ("PALADIN", "ret")),
    ("paladin/protection",    ("PALADIN", "prot_pal")),
    ("paladin/holy",          ("PALADIN", "holy_pal")),
    ("hunter/beast-mastery",  ("HUNTER", "bm")),
    ("hunter/marksmanship",   ("HUNTER", "mm")),
    ("hunter/survival",       ("HUNTER", "surv")),
    ("rogue/combat",          ("ROGUE", "combat")),
    ("rogue/assassination",   ("ROGUE", "assassination")),
    ("rogue/subtlety",        ("ROGUE", "sub")),
    ("priest/shadow",         ("PRIEST", "shadow")),
    ("priest/holy",           ("PRIEST", "holy_priest")),
    ("priest/discipline",     ("PRIEST", "disc")),
    ("mage/frost",            ("MAGE", "frost")),
    ("mage/fire",             ("MAGE", "fire")),
    ("mage/arcane",           ("MAGE", "arcane")),
    ("warlock/affliction",    ("WARLOCK", "affliction")),
    ("warlock/demonology",    ("WARLOCK", "demo")),
    ("warlock/destruction",   ("WARLOCK", "destro")),
    ("shaman/enhancement",    ("SHAMAN", "enh")),
    ("shaman/elemental",      ("SHAMAN", "ele")),
    ("shaman/restoration",    ("SHAMAN", "resto_sham")),
    ("druid/feral",           ("DRUID", "cat")),
    ("druid/balance",         ("DRUID", "balance")),
    ("druid/restoration",     ("DRUID", "resto_druid")),
]

# Simple English -> Chinese enchant label normalizer for web-fetched enchants
EN_ENCH_MAP = [
    ("Prophetic Aura", "祖格牧师附魔(回蓝+4/耐+10/治疗+24)"),
    ("Presence of Sight", "祖格法系附魔(法伤+18/法命+1)"),
    ("Presence of Might", "祖格战士附魔(耐+10/防+7/格挡值+15)"),
    ("Falcon's Call", "祖格猎人附魔(耐+10/远程攻强+24/命+1)"),
    ("Death's Embrace", "祖格盗贼附魔(攻强+28/躲闪+1)"),
    ("Syncretist's Sigil", "祖格骑士附魔(耐+10/防+7/治疗+24)"),
    ("Vodouisant's Vigilant Embrace", "祖格萨满附魔(智+15/法伤治疗+13)"),
    ("Hoodoo Hex", "祖格术士附魔(耐+10/法伤+18)"),
    ("Animist's Caress", "祖格德鲁伊附魔(耐+10/智+10/治疗+24)"),
    ("Might of the Scourge", "天灾的威严(攻强+26/暴+1%)"),
    ("Resilience of the Scourge", "天灾的活力(治疗+31/5回5)"),
    ("Power of the Scourge", "天灾的能量(法伤+15/法爆+1%)"),
    ("Fortitude of the Scourge", "天灾的坚韧(耐+16/护甲+100)"),
    ("Zandalar Signet of Might", "赞达拉力量徽记(攻强+30)"),
    ("Zandalar Signet of Mojo", "赞达拉魔精徽记(法伤治疗+18)"),
    ("Zandalar Signet of Serenity", "赞达拉宁静徽记(治疗+33)"),
    ("Crusader", "附魔武器 - 十字军"),
    ("Healing Power", "附魔 - 治疗能量"),
    ("Spell Power", "附魔 - 法术能量"),
    ("Excellent Spirit", "附魔副手 - 卓越精神"),
    ("Superior Impact", "附魔双手 - 超强冲击(+9武伤)"),
    ("Weapon Damage +9", "附魔双手 - 超强冲击(+9武伤)"),
    ("Weapon Damage +7", "附魔双手 - 强效冲击(+7武伤)"),
    ("Weapon Damage +5", "附魔武器 - 强效打击(+5武伤)"),
    ("Greater Stats", "附魔胸甲 - 强效属性(+4全属性)"),
    ("Stats", "附魔胸甲 - 状态(+3全属性)"),
    ("Minor Speed", "附魔靴子 - 初级速度"),
    ("Greater Agility", "附魔 - 强效敏捷"),
    ("Superior Strength", "附魔 - 超强力量"),
    ("Greater Strength", "附魔 - 强效力量"),
    ("Lesser Agility", "附魔 - 次级敏捷"),
    ("Agility", "附魔 - 敏捷"),
    ("Strength", "附魔 - 力量"),
    ("Major Intellect", "附魔 - 特效智力"),
    ("Superior Stamina", "附魔 - 超强耐力"),
    ("Greater Stamina", "附魔 - 强效耐力"),
    ("Stamina", "附魔 - 耐力"),
    ("Mana Regeneration", "附魔 - 法力回复"),
    ("Superior Defense", "附魔披风 - 超强防御"),
    ("Subtlety", "附魔披风 - 狡诈(-2%威胁)"),
    ("Dodge", "附魔披风 - 躲闪(+1%)"),
    ("Shadow Power", "附魔手套 - 暗影能量(+20暗伤)"),
    ("Fire Power", "附魔手套 - 火焰能量(+20火伤)"),
    ("Frost Power", "附魔手套 - 冰霜能量(+20冰伤)"),
    ("Nature Power", "附魔手套 - 自然能量(+20自然伤)"),
    ("Threat", "附魔手套 - 威胁"),
    ("Haste", "附魔手套 - 加速(+1%攻速)"),
    ("Lesser Arcanum of Voracity", "贪婪秘药(+8主属性)"),
    ("Arcanum of Focus", "专注秘药(+8法伤)"),
    ("Arcanum of Rapidity", "急速秘药(+1%急速)"),
    ("Arcanum of Protection", "防护秘药(+1%躲闪)"),
    ("Biznicks", "比兹尼克精确瞄准镜(+3%命中)"),
    ("Sniper Scope", "狙击瞄准镜(+7伤害)"),
    ("Riding Skill", "附魔手套 - 骑乘加速"),
    ("Mithril Spurs", "秘银马刺"),
    ("Epiphany", "附魔武器 - 启示(无限服)"),
    ("Spellsurge", "附魔武器 - 法术涌动(无限服)"),
    ("Battlemaster", "附魔武器 - 作战专家(无限服)"),
]


def localize_enchant(text):
    t = clean_text(text)
    if not t:
        return ""
    # Strip trailing verbose notes like ", where it comes from..." or ", Enchanting 210..."
    t = re.split(r",\s*(?:Enchanting|where it comes|recipe:|Sold by|or use Forever)", t, 1)[0].strip()
    t = re.sub(r"\s*\([^)]*\)\s*$", lambda m: m.group(0) if len(m.group(0)) <= 28 else "", t).strip()
    for en, zh in EN_ENCH_MAP:
        if en.lower() in t.lower():
            return zh
    # Already Chinese (from local Data_BIS.lua)
    if any("\u4e00" <= ch <= "\u9fff" for ch in t):
        return t[:32]
    return t[:34]


def fetch_url(url):
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) GearForge-BiS-Sync/1.4",
            "Accept": "text/html,application/xhtml+xml",
        },
    )
    with urllib.request.urlopen(req, timeout=15) as resp:
        return resp.read().decode("utf-8", "ignore")


def combine_slot_aliases(groups):
    """Keep every weapon type's first choice before filling the four slots with alternatives."""
    primary, alternatives = [], []
    for group in groups:
        n = group.get("primary_count", 1)
        primary.extend(group["picks"][:n])
        alternatives.append(group["picks"][n:])
    # Preserve each source's ranking without letting a long first list crowd out the others.
    picks, seen = [], set()
    for rank in (primary, *zip_longest(*alternatives)):
        for pick in rank:
            if pick and pick["id"] not in seen and len(picks) < 4:
                picks.append(pick)
                seen.add(pick["id"])
    ench = next((g["ench"] for g in groups if g.get("ench")), "")
    if len(groups) == 2 and [g["picks"][0]["side"] for g in groups] == [1, 2]:
        if groups[0]["ench"] != groups[1]["ench"]:
            ench = " / ".join(label + g["ench"] for label, g in zip(("联盟 ", "部落 "), groups) if g["ench"])
    return {"picks": picks, "ench": ench}


def parse_foreverchanges_page(level, slug):
    url = f"https://foreverchanges.pro/bis/level-{level}/{slug}"
    html = fetch_url(url)
    groups = {}

    # Parse each <section class="bis-slot" id="slot-...">
    sec_re = re.compile(
        r'<section[^>]*class="[^"]*bis-slot[^"]*"[^>]*id="slot-([^"]+)"[^>]*>(.*?)</section>',
        re.S,
    )
    for m in sec_re.finditer(html):
        raw_slot = m.group(1).strip().lower()
        body = m.group(2)
        slot_id = SLOT_FROM_SLUG.get(raw_slot)
        if not slot_id:
            continue
        picks = []
        seen = set()
        for row in re.findall(r'<li[^>]*class="[^"]*bis-row[^"]*"[^>]*>(.*?)</li>', body, re.S):
            im = re.search(r'href="/item/(\d+)/[^"]*"[^>]*>([^<]*)</a>', row)
            if not im:
                im = re.search(r'data-tip="(\d+)"', row)
            if not im:
                continue
            iid = int(im.group(1))
            if iid <= 0 or iid in seen:
                continue
            seen.add(iid)
            easy = 1 if 'class="bis-easy"' in row else 0
            # Detect faction-only markers inside bis-from
            from_m = re.search(r'<div[^>]*class="bis-from"[^>]*>(.*?)</div>', row, re.S)
            from_txt = clean_text(re.sub(r"<[^>]+>", " ", from_m.group(1))) if from_m else ""
            low_from = from_txt.lower()
            side = 0
            if "alliance" in low_from and "horde" not in low_from:
                side = 1
            elif "horde" in low_from and "alliance" not in low_from:
                side = 2
            picks.append({
                "id": iid,
                "side": side,
                "easy": easy,
                "src": from_txt[:70],
            })
            if len(picks) >= 5:
                break

        if picks:
            groups.setdefault(slot_id, []).append({"picks": picks, "ench": ""})

    # Only synthesize a second ring/trinket if the page has no explicit second slot.
    for sid in (11, 13):
        if sid in groups and sid + 1 not in groups:
            picks = groups[sid][0]["picks"]
            groups[sid + 1] = [{"picks": picks[1:] + picks[:1], "ench": ""}]
    slots_out = {sid: combine_slot_aliases(parts) for sid, parts in groups.items()}

    # Parse enchants section if present
    em = re.search(r'<section[^>]*id="enchants"[^>]*>(.*?)</section>', html, re.S)
    if em:
        for row in re.findall(r'<li[^>]*>(.*?)</li>', em.group(1), re.S):
            plain = clean_text(re.sub(r"<[^>]+>", " ", row))
            for sk, sid in [
                ("Head", 1), ("Neck", 2), ("Shoulder", 3), ("Back", 15), ("Cloak", 15),
                ("Chest", 5), ("Wrist", 9), ("Hands", 10), ("Legs", 7), ("Feet", 8),
                ("Two-Hand", 16), ("Main Hand", 16), ("Weapon", 16), ("Shield", 17), ("Off-Hand", 17),
            ]:
                if plain.lower().startswith(sk.lower()):
                    rest = plain[len(sk):].lstrip(" :.-")
                    if sid in slots_out and not slots_out[sid]["ench"]:
                        slots_out[sid]["ench"] = localize_enchant(rest)
                    break

    return slots_out


def parse_foreverdb_page(slug):
    url = f"https://foreverdb.net/bis/{slug}"
    html = fetch_url(url)
    m = re.search(r'<h2>Every slot</h2>\s*<ul class="ssr-list">(.*?)</ul>', html, re.S)
    if not m:
        return {}
    groups = {}
    for li in re.findall(r'<li>(.*?)</li>', m.group(1), re.S):
        sm = re.search(r'<b>([^<]+)</b>', li)
        if not sm:
            continue
        raw_slot = sm.group(1).strip().lower()
        slot_id = SLOT_FROM_SLUG.get(raw_slot)
        if not slot_id:
            continue

        # Split primary section vs "Next best:" vs "Enchant or enhancement:"
        ench_txt = ""
        em = re.search(r'Enchant or enhancement:\s*(.*)$', li, re.S)
        if em:
            ench_plain = clean_text(re.sub(r"<[^>]+>", " ", em.group(1)))
            ench_txt = localize_enchant(ench_plain)
            li_items_part = li[:em.start()]
        else:
            li_items_part = li

        # Extract ordered /item/<id> links with optional (-X% vs best)
        picks = []
        seen = set()
        parts = re.split(r'Next best:', li_items_part, maxsplit=1)
        primary_part = parts[0]
        alt_part = parts[1] if len(parts) > 1 else ""

        # Primary item
        pm = re.search(r'href="/item/(\d+)[^"]*"[^>]*>([^<]+)</a>', primary_part)
        if pm:
            iid = int(pm.group(1))
            plain_p = clean_text(re.sub(r"<[^>]+>", " ", primary_part))
            low_p = plain_p.lower()
            side = 0
            if "alliance" in low_p and "horde" not in low_p:
                side = 1
            elif "horde" in low_p and "alliance" not in low_p:
                side = 2
            easy = 1 if "easy:" in low_p else 0
            # Extract concise source text
            src_m = re.search(r'\.\s+((?:Quest reward|Drops from|Sold by|Crafted|Reward|PvP|Vendor)[^.]*)', plain_p)
            src_txt = src_m.group(1).strip() if src_m else ""
            picks.append({"id": iid, "side": side, "easy": easy, "pct": 0, "src": src_txt[:70]})
            seen.add(iid)

        # Next best items with delta %
        for am in re.finditer(r'href="/item/(\d+)[^"]*"[^>]*>([^<]+)</a>\s*(?:\([^)]*?([+-]?\d+)%[^)]*\))?', alt_part):
            iid = int(am.group(1))
            if iid <= 0 or iid in seen:
                continue
            seen.add(iid)
            pct = -abs(int(am.group(3))) if am.group(3) else None
            picks.append({"id": iid, "side": 0, "easy": 0, "pct": pct, "src": ""})
            if len(picks) >= 4:
                break

        if picks:
            groups.setdefault(slot_id, []).append({"picks": picks, "ench": ench_txt})

    return {sid: combine_slot_aliases(parts) for sid, parts in groups.items()}


def export_local_lv20_30():
    """Extract Lv.20 & Lv.30 structured 16-slot BiS directly from local DungeonsForeverGear/Data_BIS.lua."""
    lua_code = f'''
local ADDONS = "{ADDONS}"
_G.DF_NS = {{}}
dofile(ADDONS .. "/DungeonsForeverGear/Core/Data/Data_BIS.lua")
local bis = _G.DF_NS.EnsureBISData()
local CLASS_BY_SLUG = {{
    warrior="WARRIOR", paladin="PALADIN", hunter="HUNTER", rogue="ROGUE",
    priest="PRIEST", mage="MAGE", warlock="WARLOCK", druid="DRUID", shaman="SHAMAN",
}}
local SPEC_MAP = {{
    WARRIOR={{arms="arms", fury="fury", prot="prot"}},
    PALADIN={{ret="ret", holy="holy_pal", prot="prot_pal"}},
    HUNTER={{bm="bm", mm="mm", surv="surv"}},
    ROGUE={{combat="combat", assa="assassination", sub="sub"}},
    PRIEST={{shadow="shadow", holy="holy_priest", disc="disc"}},
    MAGE={{frost="frost", fire="fire", arcane="arcane"}},
    WARLOCK={{affli="affliction", demo="demo", destro="destro"}},
    DRUID={{cat="cat", bear="bear", balance="balance", resto="resto_druid"}},
    SHAMAN={{enh="enh", ele="ele", resto="resto_sham"}},
}}
local function esc(s)
    s = tostring(s or ""):gsub("\\\\", "\\\\\\\\"):gsub('"', '\\\\"'):gsub("\\n", " "):gsub("\\r", "")
    return '"' .. s .. '"'
end
local out = {{}}
for _, lv in ipairs({{20, 30}}) do
    local data = bis.levels and bis.levels[lv]
    if data then
        for _, cls in ipairs(data.classes or {{}}) do
            local cf = CLASS_BY_SLUG[cls.slug]
            if cf then
                local sm = SPEC_MAP[cf] or {{}}
                for _, sp in ipairs(cls.specs or {{}}) do
                    if sp.id ~= "pvp" or (cf == "WARRIOR" and sp.tspec == "fury") then
                        local sk = sm[sp.tspec] or sp.tspec
                        if sk then
                            local slotEntries = {{}}
                            for rawSlot, arr in pairs(sp.slots or {{}}) do
                                -- A and H can use different weapon types. A sparse array with only
                                -- index 2 is valid, and an absent H entry does not imply a shared pick.
                                if type(arr) == "table" and (arr[1] or arr[2]) then
                                    local aId = type(arr[1]) == "table" and tonumber(arr[1][1]) or tonumber(arr[1])
                                    local hId = type(arr[2]) == "table" and tonumber(arr[2][1]) or tonumber(arr[2])
                                    local ench = (type(arr[1]) == "table" and arr[1][3]) or (type(arr[2]) == "table" and arr[2][3]) or ""
                                    local picks = {{}}
                                    local seen = {{}}
                                    if aId and aId > 0 and aId == hId then
                                        picks[#picks+1] = string.format('{{"id":%d,"side":0}}', aId)
                                        seen[aId] = true
                                    else
                                        if aId and aId > 0 then
                                            picks[#picks+1] = string.format('{{"id":%d,"side":1}}', aId)
                                            seen[aId] = true
                                        end
                                        if hId and hId > 0 and not seen[hId] then
                                            picks[#picks+1] = string.format('{{"id":%d,"side":2}}', hId)
                                            seen[hId] = true
                                        end
                                    end
                                    local primaryCount = #picks
                                    local onlySide = (aId and not hId and 1) or (hId and not aId and 2)
                                    -- Add top alternatives from sp.rows[rawSlot]
                                    local rowKey = rawSlot
                                    if rowKey == "finger2" then rowKey = "finger" end
                                    if rowKey == "trinket2" then rowKey = "trinket" end
                                    for _, r in ipairs((sp.rows and sp.rows[rowKey]) or {{}}) do
                                        local rid = tonumber(r.item)
                                        local rside = (r.side == "a" and 1) or (r.side == "h" and 2) or 0
                                        if rid and rid > 0 and not seen[rid] and #picks < 4 and
                                            (not onlySide or rside == 0 or rside == onlySide) then
                                            local rsrc = ""
                                            if type(r.src) == "table" then
                                                if r.src.dung then
                                                    rsrc = r.src.dung .. (r.src.boss and ("(" .. r.src.boss .. ")") or "")
                                                elseif r.src.note then
                                                    rsrc = r.src.note
                                                end
                                            end
                                            picks[#picks+1] = string.format('{{"id":%d,"side":%d,"src":%s}}', rid, rside, esc(rsrc))
                                            seen[rid] = true
                                        end
                                    end
                                    -- Preserve the original key: several categories share a paperdoll ID.
                                    slotEntries[#slotEntries+1] = string.format('%s:{{"picks":[%s],"primary_count":%d,"ench":%s}}',
                                        esc(rawSlot), table.concat(picks, ","), primaryCount, esc(ench))
                                end
                            end
                            out[#out+1] = string.format('{{"lv":%d,"cls":%s,"spec":%s,"slots":{{%s}}}}',
                                lv, esc(cf), esc(sk), table.concat(slotEntries, ","))
                        end
                    end
                end
            end
        end
    end
end
io.write("[" .. table.concat(out, ",") .. "]")
'''
    res = subprocess.run(["luajit", "-e", lua_code], capture_output=True, text=True, check=True)
    records = json.loads(res.stdout)
    for rec in records:
        groups = {}
        # Follow canonical slot order, independent of Lua's randomized table traversal.
        for slug, sid in SLOT_FROM_SLUG.items():
            part = rec["slots"].get(slug)
            if part and part["picks"]:
                groups.setdefault(str(sid), []).append(part)
        for parts in groups.values():
            # DungeonsForeverGear indexes Alliance first, then Horde. Preserve that
            # order when the primaries came from separate main-hand and two-hand lists.
            parts.sort(key=lambda part: part["picks"][0]["side"])
        rec["slots"] = {sid: combine_slot_aliases(parts) for sid, parts in groups.items()}
    return records


def load_local_item_truth():
    """Load valid Forever item IDs & zhCN gear source hints from local Polestar + DungeonsForeverGear."""
    lua_code = f'''
local ADDONS = "{ADDONS}"
_G.Polestar = {{}}
_G.DF_NS = {{}}
local valid = {{}}
local function scan_file(path)
    local f = io.open(path, "r")
    if not f then return end
    local txt = f:read("*a")
    f:close()
    for id in txt:gmatch("%[(%d+)%]%s*=") do
        valid[tonumber(id)] = true
    end
end
scan_file(ADDONS .. "/Polestar_ItemDB/Items.lua")
scan_file(ADDONS .. "/Polestar_ItemDB/Forever.lua")
local gearSrc = {{}}
local f = io.open(ADDONS .. "/DungeonsForeverGear/Core/Data/Data_Gear.lua", "r")
if f then
    local txt = f:read("*a")
    f:close()
    for id, val in txt:gmatch('%[(%d+)%]%s*=%s*"([^"]+)"') do
        gearSrc[tonumber(id)] = val
    end
end
local vlist = {{}}
for id in pairs(valid) do vlist[#vlist+1] = tostring(id) end
local slist = {{}}
for id, val in pairs(gearSrc) do
    local s = val:gsub("\\\\", "\\\\\\\\"):gsub('"', '\\\\"'):gsub("\\n", " ")
    slist[#slist+1] = string.format('"%d":"%s"', id, s)
end
io.write('{{"valid":[' .. table.concat(vlist, ",") .. '],"gearSrc":{{' .. table.concat(slist, ",") .. '}}}}')
'''
    res = subprocess.run(["luajit", "-e", lua_code], capture_output=True, text=True, check=True)
    data = json.loads(res.stdout)
    return set(data["valid"]), {int(k): v for k, v in data["gearSrc"].items()}


def fetch_web_bis():
    print("[sync_forever_bis] Fetching ForeverChanges (Lv.40/50/60) & ForeverDB (Lv.60 x 27 specs)...")
    fc_data = {"40": {}, "50": {}, "60": {}}
    fdb_data = {}

    tasks = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
        for lv in (40, 50, 60):
            for slug, _targets in FC_SPEC_ROUTES:
                tasks.append(("fc", str(lv), slug, ex.submit(parse_foreverchanges_page, lv, slug)))
        for slug, _target in FDB_SPEC_ROUTES:
            tasks.append(("fdb", "60", slug, ex.submit(parse_foreverdb_page, slug)))

        ok_fc, ok_fdb = 0, 0
        for kind, lv, slug, fut in tasks:
            try:
                res = fut.result()
                if kind == "fc":
                    fc_data[lv][slug] = res
                    if res:
                        ok_fc += 1
                else:
                    fdb_data[slug] = res
                    if res:
                        ok_fdb += 1
            except Exception as e:
                print(f"  WARN: Failed {kind} lv={lv} {slug}: {e}", file=sys.stderr)

    print(f"[sync_forever_bis] Fetched ForeverChanges={ok_fc}/63 pages, ForeverDB={ok_fdb}/27 pages")
    return {"updated": date.today().isoformat(), "fc": fc_data, "fdb": fdb_data}


def merge_slot_picks(primary_slot, extra_slot, valid_ids):
    picks = []
    seen = set()

    def add_pick(p, is_primary_source):
        iid = int(p["id"])
        if iid <= 0 or iid in seen:
            return
        if valid_ids and iid not in valid_ids:
            return
        seen.add(iid)
        picks.append({
            "id": iid,
            "side": int(p.get("side") or 0),
            "easy": int(p.get("easy") or 0),
            "pct": p.get("pct"),
            "src": clean_text(p.get("src") or ""),
            "tier": 1 if (len(picks) == 0 or (len(picks) == 1 and picks[0]["side"] != 0 and int(p.get("side") or 0) != 0 and picks[0]["side"] != int(p.get("side") or 0))) else 2,
        })

    if primary_slot:
        for p in primary_slot.get("picks", []):
            if len(picks) < 4:
                add_pick(p, True)
    if extra_slot:
        for p in extra_slot.get("picks", []):
            if len(picks) < 4:
                add_pick(p, False)

    ench = ""
    if primary_slot and primary_slot.get("ench"):
        ench = localize_enchant(primary_slot["ench"])
    elif extra_slot and extra_slot.get("ench"):
        ench = localize_enchant(extra_slot["ench"])
    return {"picks": picks, "ench": ench}


@contextmanager
def atomic_text(path):
    """Only replace the last successful artifact after writing a complete file."""
    handle = tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=os.path.dirname(path), delete=False)
    try:
        with handle as out:
            yield out
        os.chmod(handle.name, 0o644)
        os.replace(handle.name, path)
    finally:
        if os.path.exists(handle.name):
            os.unlink(handle.name)


def validate_sources(data):
    missing = []
    for lv in ("40", "50", "60"):
        for slug, _ in FC_SPEC_ROUTES:
            if not data.get("fc", {}).get(lv, {}).get(slug):
                missing.append(f"fc/{lv}/{slug}")
    for slug, _ in FDB_SPEC_ROUTES:
        if not data.get("fdb", {}).get(slug):
            missing.append(f"fdb/{slug}")
    if missing:
        raise ValueError("Incomplete BiS data, previous cache retained: " + ", ".join(missing))


def main():
    if "--refresh" in sys.argv:
        web_cache = fetch_web_bis()
    else:
        if not os.path.exists(CACHE_PATH):
            raise SystemExit("No local BiS cache. Use --refresh to download it.")
        with open(CACHE_PATH, "r", encoding="utf-8") as f:
            web_cache = json.load(f)
    validate_sources(web_cache)
    print(f"[sync_forever_bis] Complete sources, updated={web_cache.get('updated')}, "
          f"ForeverChanges={len(FC_SPEC_ROUTES) * 3}, ForeverDB={len(FDB_SPEC_ROUTES)}")

    valid_ids, zh_gear_src = load_local_item_truth()
    local_20_30 = export_local_lv20_30()
    print(f"[sync_forever_bis] Local truth: {len(valid_ids)} valid Forever itemIDs, {len(zh_gear_src)} zhCN source hints, {len(local_20_30)} Lv.20/30 spec tables")

    # Assemble unified SlotLists[lv][classFile][specKey][slotID]
    slot_lists = {20: {}, 30: {}, 40: {}, 50: {}, 60: {}}

    def set_spec_slots(lv, cf, sk, raw_slots):
        slot_lists[lv].setdefault(cf, {})
        cleaned = {}
        for sid_str, sdata in raw_slots.items():
            sid = int(sid_str)
            m = merge_slot_picks(sdata, None, valid_ids)
            if m["picks"]:
                cleaned[sid] = m
        if cleaned:
            slot_lists[lv][cf][sk] = cleaned

    # 1. Lv.20 & Lv.30 from local DungeonsForeverGear
    for rec in local_20_30:
        set_spec_slots(int(rec["lv"]), rec["cls"], rec["spec"], rec["slots"])

    # Fill any missing Lv.20/30 sub-specs from sibling spec so ALL 28 specs have data!
    SPEC_FALLBACKS = [
        ("WARRIOR", "fury", "arms"), ("WARRIOR", "arms", "fury"),
        ("HUNTER", "bm", "mm"), ("HUNTER", "surv", "mm"),
        ("ROGUE", "assassination", "combat"), ("ROGUE", "sub", "combat"),
        ("MAGE", "fire", "frost"), ("MAGE", "arcane", "frost"),
        ("WARLOCK", "demo", "affliction"), ("WARLOCK", "destro", "affliction"),
        ("PRIEST", "disc", "holy_priest"),
    ]
    for lv in (20, 30):
        for cf, dst_sk, src_sk in SPEC_FALLBACKS:
            if cf in slot_lists[lv] and dst_sk not in slot_lists[lv][cf] and src_sk in slot_lists[lv][cf]:
                slot_lists[lv][cf][dst_sk] = slot_lists[lv][cf][src_sk]

    # 2. Lv.40 & Lv.50 from ForeverChanges
    for lv in (40, 50):
        fc_lv = web_cache.get("fc", {}).get(str(lv), {})
        for slug, targets in FC_SPEC_ROUTES:
            raw = fc_lv.get(slug, {})
            if raw:
                for cf, sk in targets:
                    set_spec_slots(lv, cf, sk, raw)

    # 3. Lv.60: ForeverDB (all 27 specs) + ForeverChanges Lv.60 enrichment (+ Druid Bear tank!)
    fc_60 = web_cache.get("fc", {}).get("60", {})
    fdb_60 = web_cache.get("fdb", {})

    # Index FC Lv.60 by (cf, sk)
    fc60_by_spec = {}
    for slug, targets in FC_SPEC_ROUTES:
        raw = fc_60.get(slug, {})
        if raw:
            for cf, sk in targets:
                fc60_by_spec[(cf, sk)] = raw

    # Primary Lv.60 from ForeverDB (27 specs) enriched with ForeverChanges alternatives
    for slug, (cf, sk) in FDB_SPEC_ROUTES:
        fdb_raw = fdb_60.get(slug, {})
        fc_raw = fc60_by_spec.get((cf, sk), {})
        all_sids = sorted({int(k) for k in fdb_raw.keys()} | {int(k) for k in fc_raw.keys()})
        merged = {}
        for sid in all_sids:
            m = merge_slot_picks(fdb_raw.get(str(sid)) or fdb_raw.get(sid), fc_raw.get(str(sid)) or fc_raw.get(sid), valid_ids)
            if m["picks"]:
                merged[sid] = m
        if merged:
            slot_lists[60].setdefault(cf, {})[sk] = merged

    # Druid Bear tank at Lv.60: ForeverChanges druid/tank primary, enriched with ForeverDB druid/feral
    bear_fc = fc_60.get("druid/tank", {})
    feral_fdb = fdb_60.get("druid/feral", {})
    if bear_fc:
        all_sids = sorted({int(k) for k in bear_fc.keys()} | {int(k) for k in feral_fdb.keys()})
        merged_bear = {}
        for sid in all_sids:
            m = merge_slot_picks(bear_fc.get(str(sid)) or bear_fc.get(sid), feral_fdb.get(str(sid)) or feral_fdb.get(sid), valid_ids)
            if m["picks"]:
                merged_bear[sid] = m
        slot_lists[60].setdefault("DRUID", {})["bear"] = merged_bear

    # Build flat ByLevel[lv][cf][sk][itemID] = 1|2 + collect all referenced itemIDs & zhCN fallback sources
    by_level = {}
    unique_items = set()
    total_mappings = 0
    item_sources = {}

    for lv in sorted(slot_lists.keys()):
        by_level[lv] = {}
        for cf in sorted(slot_lists[lv].keys()):
            by_level[lv][cf] = {}
            for sk in sorted(slot_lists[lv][cf].keys()):
                bucket = {}
                for sid, sdata in sorted(slot_lists[lv][cf][sk].items()):
                    for p in sdata["picks"]:
                        iid = p["id"]
                        tier = p["tier"]
                        unique_items.add(iid)
                        if iid not in bucket or tier < bucket[iid]:
                            bucket[iid] = tier
                        # Record clean zhCN source hint (prefer DungeonsForeverGear zhCN!)
                        if iid not in item_sources:
                            if iid in zh_gear_src:
                                item_sources[iid] = clean_text(zh_gear_src[iid].replace("|", " · "))
                            elif p.get("src"):
                                item_sources[iid] = clean_text(p["src"])
                by_level[lv][cf][sk] = bucket
                total_mappings += len(bucket)

    # Keep only verified Chinese source strings (runtime SlotCatalog resolves Quest/Dungeon/Raid/Rep/PvP/BOE first!)
    clean_sources = {}
    for iid, sval in item_sources.items():
        if sval and any("\u4e00" <= ch <= "\u9fff" for ch in sval):
            clean_sources[iid] = sval
    item_sources = clean_sources
    # Save unique item IDs list into cache so build_gear_db.py can guarantee 100% of BiS items exist in Items.lua!
    web_cache["all_bis_item_ids"] = sorted(unique_items)
    web_cache["zh_sources"] = {str(k): v for k, v in item_sources.items()}
    if len(unique_items) < 1500 or any(sum(map(len, specs.values())) < 28 for specs in slot_lists.values()):
        raise ValueError("Insufficient phase/spec/item coverage, refusing to overwrite previous BiS data")

    # Emit GearForge/Data/BisTags.lua
    sorted_lvs = sorted(slot_lists.keys())
    with atomic_text(OUT_LUA) as out:
        out.write("-- Auto-generated by tools/sync_forever_bis.py (WoW: Forever 1.60.1 Dual-Source BiS Compiler).\n")
        out.write("-- Sources: Local DungeonsForeverGear (Lv.20/30) + ForeverChanges (Lv.40/50/60) + ForeverDB (Lv.60 x 27 specs).\n")
        out.write("-- Cross-validated against local Polestar_ItemDB / Forever.lua. Re-run `bash tools/update_all.sh --refresh` to refresh.\n\n")
        out.write("local _, ns = ...\n")
        out.write("local BisTags = {}\n")
        out.write("ns.BisTags = BisTags\n\n")
        out.write(f"BisTags.Updated = {lua_str(web_cache.get('updated', date.today().isoformat()))}\n")
        out.write("BisTags.Levels = {" + ",".join(str(x) for x in sorted_lvs) + "}\n\n")

        # 1. Fast O(1) BiS Tag lookup table: ByLevel[lv][classFile][specKey][itemID] = 1|2
        out.write("BisTags.ByLevel = {\n")
        for lv in sorted_lvs:
            out.write(f"\t[{lv}] = {{\n")
            for cf in sorted(by_level[lv].keys()):
                out.write(f"\t\t{cf} = {{\n")
                for sk in sorted(by_level[lv][cf].keys()):
                    pairs_s = ",".join(f"[{iid}]={by_level[lv][cf][sk][iid]}" for iid in sorted(by_level[lv][cf][sk].keys()))
                    out.write(f"\t\t\t{sk} = {{{pairs_s}}},\n")
                out.write("\t\t},\n")
            out.write("\t},\n")
        out.write("}\n\n")

        # 2. Full 16-Slot Structured BiS Checklists: SlotLists[lv][classFile][specKey][slotID] = { p={{id,side,pct,easy},...}, e="..." }
        out.write("BisTags.SlotLists = {\n")
        for lv in sorted_lvs:
            out.write(f"\t[{lv}] = {{\n")
            for cf in sorted(slot_lists[lv].keys()):
                out.write(f"\t\t{cf} = {{\n")
                for sk in sorted(slot_lists[lv][cf].keys()):
                    slot_parts = []
                    for sid in sorted(slot_lists[lv][cf][sk].keys()):
                        sd = slot_lists[lv][cf][sk][sid]
                        p_parts = []
                        for p in sd["picks"]:
                            fields = [str(p["id"])]
                            side = p["side"]
                            pct = p["pct"] if p["pct"] is not None else 0
                            easy = p["easy"]
                            if easy != 0:
                                fields.extend([str(side), str(pct), str(easy)])
                            elif pct != 0:
                                fields.extend([str(side), str(pct)])
                            elif side != 0:
                                fields.append(str(side))
                            p_parts.append("{" + ",".join(fields) + "}")
                        e_part = f",e={lua_str(sd['ench'])}" if sd.get("ench") else ""
                        slot_parts.append(f"[{sid}]={{p={{{','.join(p_parts)}}}{e_part}}}")
                    out.write(f"\t\t\t{sk} = {{{','.join(slot_parts)}}},\n")
                out.write("\t\t},\n")
            out.write("\t},\n")
        out.write("}\n\n")

        # 3. Verified zhCN source fallback strings for token/vendor/custom BiS items
        out.write("BisTags.Sources = {\n")
        for iid in sorted(item_sources.keys()):
            if item_sources[iid]:
                out.write(f"\t[{iid}] = {lua_str(item_sources[iid])},\n")
        out.write("}\n\n")

        out.write("""function BisTags.PickDefaultLevel(playerLevel)
\tlocal lv = playerLevel or 1
\tif lv <= 22 then return 20
\telseif lv <= 32 then return 30
\telseif lv <= 42 then return 40
\telseif lv <= 52 then return 50
\telse return 60
\tend
end

function BisTags.GetSpecList(classFile, specKey, targetLevel)
\tif not (classFile and specKey) then return nil, targetLevel end
\tlocal lv = targetLevel or 60
\tlocal byLv = BisTags.SlotLists and BisTags.SlotLists[lv]
\tlocal byCls = byLv and byLv[classFile]
\tif not byCls then return nil, lv end
\tif byCls[specKey] then return byCls[specKey], lv end
\tfor _, list in pairs(byCls) do
\t\treturn list, lv
\tend
\treturn nil, lv
end

function BisTags.GetTag(itemID, classFile, specKey, playerLevel)
\tif not (itemID and classFile and specKey) then return nil end
\tplayerLevel = playerLevel or 1
\tlocal bestTag = nil
\tfor _, lv in ipairs(BisTags.Levels) do
\t\t-- Match phase BiS when player is approaching or within that bracket (lv-10 .. lv+8)
\t\tif playerLevel >= (lv - 10) and playerLevel <= (lv + 8) then
\t\t\tlocal byCls = BisTags.ByLevel[lv] and BisTags.ByLevel[lv][classFile]
\t\t\tlocal bySpec = byCls and byCls[specKey]
\t\t\tlocal tier = bySpec and bySpec[itemID]
\t\t\tif tier then
\t\t\t\tif not bestTag or lv > bestTag.level or (lv == bestTag.level and tier < bestTag.tier) then
\t\t\t\t\tbestTag = {
\t\t\t\t\t\ttier = tier,
\t\t\t\t\t\tlevel = lv,
\t\t\t\t\t\tlabel = (tier == 1) and (tostring(lv) .. "级BiS") or (tostring(lv) .. "级BiS备选"),
\t\t\t\t\t}
\t\t\t\tend
\t\t\tend
\t\tend
\tend
\treturn bestTag
end
""")
        out.write(f"\nBisTags.Meta = {{ levels = {len(sorted_lvs)}, uniqueItems = {len(unique_items)}, mappings = {total_mappings} }}\n")

    with atomic_text(CACHE_PATH) as f:
        json.dump(web_cache, f, ensure_ascii=False, indent=1)
    spec_cnts = {lv: sum(len(s) for s in slot_lists[lv].values()) for lv in sorted_lvs}
    print(f"[sync_forever_bis] Wrote {OUT_LUA}: {len(sorted_lvs)} phases {spec_cnts}, {len(unique_items)} unique Forever BiS items ({total_mappings} spec mappings)")


if __name__ == "__main__":
    main()
