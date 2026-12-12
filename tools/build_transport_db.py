#!/usr/bin/env python3
"""
GearForge Transport Network Compiler (WoW: Forever 1.60.1)
Reads read-only Forever 1.60.1 TravelData (67 flight nodes, 288 flight edges, 15 boats/zeppelins/airships/tram,
portals, teleports, 51 inns, and zone bounds) and compiles GearForge/Data/Zones.lua with complete zhCN labels.
"""

import os
import re
from pathlib import Path

ADDONS = os.getenv("GEARFORGE_SOURCE_ADDONS") or "/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns"
SRC = Path(ADDONS) / "Polestar" / "Nav" / "TravelData.lua"
OUT = Path(__file__).resolve().parents[1] / "GearForge" / "Data" / "Zones.lua"

TAXI_ZH = {
    2: "暴风城", 4: "哨兵岭", 5: "湖畔镇", 6: "铁炉堡", 7: "米奈希尔港", 8: "塞尔萨玛",
    10: "瑟伯切尔", 11: "幽暗城", 12: "夜色镇", 13: "塔伦米尔", 14: "南海镇", 16: "避难谷地",
    17: "落锤镇", 18: "藏宝海湾", 19: "藏宝海湾", 20: "格罗姆高营地", 21: "卡加斯", 22: "雷霆崖",
    23: "奥格瑞玛", 25: "十字路口", 26: "奥伯丁", 27: "鲁瑟兰村", 28: "阿斯特兰纳", 29: "烈日石居",
    30: "乱风岗", 31: "萨兰纳尔", 32: "塞拉摩", 33: "石爪峰", 37: "尼耶尔前哨站", 38: "葬影村",
    39: "加基森", 40: "加基森", 41: "羽月要塞", 42: "莫沙彻营地", 43: "鹰巢山", 44: "瓦罗莫克",
    45: "守望堡", 48: "血毒岗哨", 49: "月光林地", 52: "永望镇", 53: "永望镇", 55: "蕨墙村",
    56: "斯通纳德", 58: "佐拉姆加前哨站", 61: "碎木岗哨", 62: "永夜港", 63: "永夜港", 64: "塔伦迪斯营地",
    65: "刺枝林地", 66: "冰风岗", 67: "圣光之愿礼拜堂", 68: "圣光之愿礼拜堂", 69: "月光林地",
    70: "烈焰峰", 71: "摩根的岗哨", 72: "塞纳里奥要塞", 73: "塞纳里奥要塞", 74: "瑟银哨塔",
    75: "瑟银哨塔", 76: "恶齿村", 77: "陶拉祖营地", 79: "马绍尔营地", 80: "棘齿城",
    559: "永恒之巅(海加尔)", 3203: "罗格玛尔(河谷林地)", 3242: "腐化山麓(海加尔)", 3276: "法霍德要塞(河谷林地)",
}

PLACE_ZH = {
    "Booty Bay": "藏宝海湾", "Ratchet": "棘齿城", "Menethil Harbor": "米奈希尔港",
    "Theramore": "塞拉摩", "Southshore": "南海镇", "Auberdine": "奥伯丁",
    "Stormwind Harbor": "暴风城港口", "Steamwheedle Port": "热砂港", "Powderfuse Port": "粉火港",
    "Rut'theran Village": "鲁瑟兰村", "Feathermoon Stronghold": "羽月要塞",
    "The Forgotten Coast": "被遗忘的海岸", "Orgrimmar": "奥格瑞玛", "Undercity": "幽暗城",
    "Grom'gol": "格罗姆高营地", "Valanaar Skydocks": "瓦拉纳尔空港", "Dalaran": "达拉然",
    "Mulgore": "莫高雷", "Stormwind": "暴风城", "Ironforge": "铁炉堡",
    "Darnassus": "达纳苏斯", "Stormwind City": "暴风城", "Gnomeregan": "诺莫瑞根",
    "Shrine of Akir": "阿基尔神殿", "Rohashi Spires": "罗哈什尖塔", "Valanaar": "瓦拉纳尔",
}

INN_ZH = {
    "Aerie Peak": ["鹰巢山", "蛮锤城堡"],
    "Astranaar": ["阿斯特兰纳"],
    "Auberdine": ["奥伯丁"],
    "Bloodhoof Village": ["血蹄村"],
    "Booty Bay": ["藏宝海湾"],
    "Camp Mojache": ["莫沙彻营地"],
    "Camp Taurajo": ["陶拉祖营地"],
    "Cenarion Hold": ["塞纳里奥要塞"],
    "Craftsmen's Terrace": ["达纳苏斯", "工匠区"],
    "Darkshire": ["夜色镇"],
    "Deepwater Tavern": ["米奈希尔港", "深水旅店"],
    "Dolanaar": ["多兰纳尔"],
    "Everlook": ["永望镇"],
    "Farholde Keep": ["法霍德要塞"],
    "Feathermoon Stronghold": ["羽月要塞"],
    "Freewind Post": ["乱风岗"],
    "Gadgetzan": ["加基森"],
    "Gallows' End Tavern": ["布瑞尔", "恐惧之末旅店"],
    "Goldshire": ["闪金镇", "狮王之傲旅店"],
    "Grom'gol Base Camp": ["格罗姆高营地"],
    "Hammerfall": ["落锤镇"],
    "Ironforge": ["铁炉堡"],
    "Kargath": ["卡加斯"],
    "Lakeshire": ["湖畔镇"],
    "Light's Hope Chapel": ["圣光之愿礼拜堂"],
    "Nijel's Point": ["尼耶尔前哨站"],
    "Orgrimmar": ["奥格瑞玛"],
    "Powderfuse Port": ["粉火港"],
    "Ratchet": ["棘齿城"],
    "Razor Hill": ["剃刀岭"],
    "Revantusk Village": ["恶齿村"],
    "Rog'mar": ["罗格玛尔"],
    "Sentinel Hill": ["哨兵岭"],
    "Shadowprey Village": ["葬影村"],
    "Shen'dar Village": ["申达尔村"],
    "Southshore": ["南海镇"],
    "Splintertree Post": ["碎木岗哨"],
    "Stonard": ["斯通纳德"],
    "Stonetalon Peak": ["石爪峰"],
    "Stormwind City": ["暴风城", "贸易区"],
    "Stoutlager Inn": ["塞尔萨玛", "烈酒旅店"],
    "Summit of Eternity": ["永恒之巅"],
    "Sun Rock Retreat": ["烈日石居"],
    "Tarren Mill": ["塔伦米尔"],
    "The Crossroads": ["十字路口"],
    "The Sepulcher": ["瑟伯切尔"],
    "Theramore Isle": ["塞拉摩", "塞拉摩岛"],
    "Thunder Bluff": ["雷霆崖"],
    "Thunderbrew Distillery": ["卡拉诺斯", "雷酒酿制厂"],
    "Undercity": ["幽暗城"],
    "Valanaar": ["瓦拉纳尔"],
}

def fac_str(mask: int) -> str:
    if mask == 1:
        return "Alliance"
    if mask == 2:
        return "Horde"
    return "Neutral"

def main():
    txt = SRC.read_text(encoding="utf-8")

    # 1. Taxi Nodes
    taxi_block = re.search(r"taxi = \{(.*?)\n\t\},", txt, re.S).group(1)
    taxis = []
    for m in re.finditer(r'\{(\d+),(\d+),(-?[\d.]+),(-?[\d.]+),(\d+),([\d.]+),([\d.]+),(\d+),"([^"]+)"(?:,"([^"]+)")?', taxi_block):
        nid = int(m.group(1))
        cont = int(m.group(2))
        wx, wy = float(m.group(3)), float(m.group(4))
        mapid = int(m.group(5))
        x, y = float(m.group(6)), float(m.group(7))
        fmask = int(m.group(8))
        en_name = m.group(9)
        cls = m.group(10) or ""
        zh = TAXI_ZH.get(nid, en_name)
        taxis.append((nid, cont, wx, wy, mapid, x, y, fac_str(fmask), zh, cls))

    # 2. Directed Flight Edges
    fl_block = re.search(r"flights = \{(.*?)\n\t\},", txt, re.S).group(1)
    nums = [int(v) for v in re.findall(r'\d+', fl_block)]
    edges_by_src = {}
    for i in range(0, len(nums) - 2, 3):
        a, b, yds = nums[i], nums[i+1], nums[i+2]
        edges_by_src.setdefault(a, []).append((b, yds))

    # 3. Transports (Boats / Zeppelins / Airships / Deeprun Tram)
    tr_block = re.search(r"transports = \{(.*?)\n\t\},", txt, re.S).group(1)
    transports = []
    for line in tr_block.splitlines():
        line = line.strip()
        if not line.startswith("{a="):
            continue
        ma = re.search(r'a=\{"([^"]+)",(\d+),(-?[\d.]+),(-?[\d.]+),(\d+),([\d.]+),([\d.]+)', line)
        mb = re.search(r'b=\{"([^"]+)",(\d+),(-?[\d.]+),(-?[\d.]+),(\d+),([\d.]+),([\d.]+)', line)
        mab = re.search(r'ab=(\d+)', line)
        mba = re.search(r'ba=(\d+)', line)
        mf = re.search(r'faction=(\d+)', line)
        mid = re.search(r'id="([^"]+)"', line)
        mk = re.search(r'kind="([^"]+)"', line)
        mwa = re.search(r'waitA=(\d+)', line)
        mwb = re.search(r'waitB=(\d+)', line)
        if ma and mb and mid and mk:
            transports.append({
                "id": mid.group(1),
                "kind": mk.group(1),
                "faction": fac_str(int(mf.group(1))) if mf else "Neutral",
                "ab": int(mab.group(1)) if mab else 100,
                "ba": int(mba.group(1)) if mba else 100,
                "waitA": int(mwa.group(1)) if mwa else 150,
                "waitB": int(mwb.group(1)) if mwb else 150,
                "a": (PLACE_ZH.get(ma.group(1), ma.group(1)), int(ma.group(2)), float(ma.group(3)), float(ma.group(4)), int(ma.group(5)), float(ma.group(6)), float(ma.group(7))),
                "b": (PLACE_ZH.get(mb.group(1), mb.group(1)), int(mb.group(2)), float(mb.group(3)), float(mb.group(4)), int(mb.group(5)), float(mb.group(6)), float(mb.group(7))),
            })

    # 4. Inns (for Hearthstone / Astral Recall)
    inn_block = re.search(r"inns = \{(.*?)\n\t\},", txt, re.S).group(1)
    inns = []
    for line in inn_block.splitlines():
        line = line.strip()
        if not line.startswith("{area="):
            continue
        mc = re.search(r'c=(\d+)', line)
        mm = re.search(r'map=(\d+)', line)
        mwx = re.search(r'wx=(-?[\d.]+)', line)
        mwy = re.search(r'wy=(-?[\d.]+)', line)
        mx = re.search(r'\bx\s*=\s*(-?[\d.]+)', line)
        my = re.search(r'\by\s*=\s*(-?[\d.]+)', line)
        mn = re.search(r'names=\{([^}]+)\}', line)
        if mc and mm and mwx and mwy and mx and my and mn:
            en_names = re.findall(r'"([^"]+)"', mn.group(1))
            zh_list = INN_ZH.get(en_names[0], [en_names[0]])
            all_names = list(dict.fromkeys(zh_list + en_names))
            x, y = float(mx.group(1)), float(my.group(1))
            if not (0 <= x <= 100 and 0 <= y <= 100 and (x or y)):
                raise ValueError(f"Invalid map percentages for {zh_list[0]}: {x}, {y}")
            inns.append((int(mc.group(1)), float(mwx.group(1)), float(mwy.group(1)), int(mm.group(1)), x, y, zh_list[0], all_names))
        else:
            raise ValueError(f"Cannot parse inn: {line}")

    # 5. Zone coordinate bounds (for headless/offline accurate world-coord fallback too!)
    zb_block = re.search(r"zones = \{(.*?)\n\t\},", txt, re.S).group(1)
    bounds = []
    for m in re.finditer(r'\[(\d+)\]\s*=\s*\{\s*name\s*=\s*"[^"]+",\s*c\s*=\s*(\d+),\s*top\s*=\s*(-?[\d.]+),\s*bottom\s*=\s*(-?[\d.]+),\s*left\s*=\s*(-?[\d.]+),\s*right\s*=\s*(-?[\d.]+)', zb_block):
        bounds.append((int(m.group(1)), int(m.group(2)), float(m.group(3)), float(m.group(4)), float(m.group(5)), float(m.group(6))))

    lines = []
    lines.append("-- GearForge Data/Zones.lua")
    lines.append("-- WoW: Forever (1.60.1) zone catalog, auctioneers, and verified multi-modal transport network")
    lines.append("-- (67 flight masters, 288 flight hops, 15 boats/zeppelins/airships/tram, portals, teleports, 51 inns).")
    lines.append("-- AUTO-GENERATED transport tables by tools/build_transport_db.py.")
    lines.append("")
    lines.append("local _, ns = ...")
    lines.append("")
    lines.append("local Zones = {}")
    lines.append("ns.Zones = Zones")
    lines.append("")
    lines.append("-- Continent IDs: 0 = Eastern Kingdoms, 1 = Kalimdor, 2991 = Zephras Isle")
    lines.append("""Zones.ByID = {
	[947]  = { name = "艾泽拉斯", cont = -1 },
	[1414] = { name = "卡利姆多", cont = 1 },
	[1415] = { name = "东部王国", cont = 0 },

	-- Capital Cities
	[1453] = { name = "暴风城",   cont = 0, city = true, faction = "Alliance" },
	[1455] = { name = "铁炉堡",   cont = 0, city = true, faction = "Alliance" },
	[1457] = { name = "达纳苏斯", cont = 1, city = true, faction = "Alliance" },
	[1454] = { name = "奥格瑞玛", cont = 1, city = true, faction = "Horde" },
	[1456] = { name = "雷霆崖",   cont = 1, city = true, faction = "Horde" },
	[1458] = { name = "幽暗城",   cont = 0, city = true, faction = "Horde" },

	-- Eastern Kingdoms
	[1429] = { name = "艾尔文森林",       cont = 0, faction = "Alliance" },
	[1426] = { name = "丹莫罗",           cont = 0, faction = "Alliance" },
	[1420] = { name = "提瑞斯法林地",     cont = 0, faction = "Horde" },
	[1436] = { name = "西部荒野",         cont = 0, faction = "Alliance" },
	[1432] = { name = "洛克莫丹",         cont = 0, faction = "Alliance" },
	[1421] = { name = "银松森林",         cont = 0, faction = "Horde" },
	[1433] = { name = "赤脊山",           cont = 0, faction = "Alliance" },
	[1431] = { name = "暮色森林",         cont = 0, faction = "Alliance" },
	[1437] = { name = "湿地",             cont = 0, faction = "Alliance" },
	[1424] = { name = "希尔斯布莱德丘陵", cont = 0 },
	[1416] = { name = "奥特兰克山脉",     cont = 0 },
	[1417] = { name = "阿拉希高地",       cont = 0 },
	[1434] = { name = "荆棘谷",           cont = 0 },
	[1418] = { name = "荒芜之地",         cont = 0 },
	[1435] = { name = "悲伤沼泽",         cont = 0 },
	[1425] = { name = "辛特兰",           cont = 0 },
	[1427] = { name = "灼热峡谷",         cont = 0 },
	[1419] = { name = "诅咒之地",         cont = 0 },
	[1428] = { name = "燃烧平原",         cont = 0 },
	[1422] = { name = "西瘟疫之地",       cont = 0 },
	[1423] = { name = "东瘟疫之地",       cont = 0 },
	[1430] = { name = "逆风小径",         cont = 0 },

	-- Kalimdor
	[1411] = { name = "杜隆塔尔",         cont = 1, faction = "Horde" },
	[1412] = { name = "莫高雷",           cont = 1, faction = "Horde" },
	[1438] = { name = "泰达希尔",         cont = 1, faction = "Alliance" },
	[1439] = { name = "黑海岸",           cont = 1, faction = "Alliance" },
	[1413] = { name = "贫瘠之地",         cont = 1 },
	[1442] = { name = "石爪山脉",         cont = 1 },
	[1440] = { name = "灰谷",             cont = 1 },
	[1441] = { name = "千针石林",         cont = 1 },
	[1443] = { name = "凄凉之地",         cont = 1 },
	[1445] = { name = "尘泥沼泽",         cont = 1 },
	[1444] = { name = "菲拉斯",           cont = 1 },
	[1446] = { name = "塔纳利斯",         cont = 1 },
	[1447] = { name = "艾萨拉",           cont = 1 },
	[1448] = { name = "费伍德森林",       cont = 1 },
	[1449] = { name = "安戈洛环形山",     cont = 1 },
	[1450] = { name = "月光林地",         cont = 1 },
	[1451] = { name = "希利苏斯",         cont = 1 },
	[1452] = { name = "冬泉谷",           cont = 1 },

	-- WoW: Forever Custom Zones
	[2482] = { name = "海加尔山",         cont = 1 },
	[2521] = { name = "泽弗拉斯岛",       cont = 2991 },
	[2524] = { name = "暗矛群岛",         cont = 1, faction = "Horde" },
	[2548] = { name = "河谷林地",         cont = 0 },
	[2652] = { name = "辛德拉",           cont = 1 },
	[2665] = { name = "泽弗拉斯岛",       cont = 2991 },

	-- Classic & Forever Instance / Raid Map IDs (prevents "地图 320" raw fallback!)
	[33]   = { name = "影牙城堡",         cont = 0 },
	[34]   = { name = "暴风城监狱",       cont = 0 },
	[36]   = { name = "死亡矿井",         cont = 0 },
	[43]   = { name = "哀嚎洞穴",         cont = 1 },
	[47]   = { name = "剃刀沼泽",         cont = 1 },
	[48]   = { name = "黑暗深渊",         cont = 1 },
	[70]   = { name = "奥达曼",           cont = 0 },
	[90]   = { name = "诺莫瑞根",         cont = 0 },
	[109]  = { name = "沉没的神庙",       cont = 0 },
	[129]  = { name = "剃刀高地",         cont = 1 },
	[189]  = { name = "血色修道院",       cont = 0 },
	[209]  = { name = "祖尔法拉克",       cont = 1 },
	[229]  = { name = "黑石塔",           cont = 0 },
	[230]  = { name = "黑石深渊",         cont = 0 },
	[234]  = { name = "厄运之槌",         cont = 1 },
	[242]  = { name = "黑石深渊",         cont = 0 },
	[249]  = { name = "奥妮克希亚的巢穴", cont = 1 },
	[253]  = { name = "黑石塔",           cont = 0 },
	[289]  = { name = "通灵学院",         cont = 0 },
	[300]  = { name = "剃刀高地",         cont = 1 },
	[309]  = { name = "祖尔格拉布",       cont = 0 },
	[317]  = { name = "斯坦索姆",         cont = 0 },
	[320]  = { name = "安其拉神殿",       cont = 1 },
	[329]  = { name = "斯坦索姆",         cont = 0 },
	[349]  = { name = "玛拉顿",           cont = 1 },
	[389]  = { name = "怒焰裂谷",         cont = 1 },
	[409]  = { name = "熔火之心",         cont = 0 },
	[429]  = { name = "厄运之槌",         cont = 1 },
	[469]  = { name = "黑翼之巢",         cont = 0 },
	[509]  = { name = "安其拉废墟",       cont = 1 },
	[531]  = { name = "安其拉神殿",       cont = 1 },
	[533]  = { name = "纳克萨玛斯",       cont = 0 },
	[2959] = { name = "达拉然城",         cont = 0 },
	[2970] = { name = "沉没之城",         cont = 0 },
	[2974] = { name = "黑喉要塞",         cont = 1 },
	[2994] = { name = "奥卡兹监狱",       cont = 1 },
	[2998] = { name = "湿地挖掘场",       cont = 0 },
	[2999] = { name = "洛丹伦废墟",       cont = 0 },
	[3001] = { name = "造物者平台",       cont = 1 },
	[3039] = { name = "克罗多克要塞",     cont = 0 },
	[3065] = { name = "领主之厅",         cont = 0 },
}

Zones.Auctioneers = {
	{ mapID = 1453, x = 61.2, y = 71.0, faction = "Alliance", city = "暴风城",     npc = "拍卖师贾克森（贸易区）" },
	{ mapID = 1455, x = 24.0, y = 72.5, faction = "Alliance", city = "铁炉堡",     npc = "拍卖师巴克勒（平民区）" },
	{ mapID = 1457, x = 56.8, y = 53.8, faction = "Alliance", city = "达纳苏斯",   npc = "拍卖师希尔瓦拉斯（工匠平台）" },
	{ mapID = 1454, x = 55.6, y = 63.5, faction = "Horde",    city = "奥格瑞玛",   npc = "拍卖师瓦巴格（力量谷）" },
	{ mapID = 1456, x = 40.4, y = 51.8, faction = "Horde",    city = "雷霆崖",     npc = "拍卖师斯塔姆皮（下层高岗）" },
	{ mapID = 1458, x = 60.5, y = 41.8, faction = "Horde",    city = "幽暗城",     npc = "拍卖师特里克特（贸易区）" },
	{ mapID = 1434, x = 27.8, y = 77.1, faction = "Neutral",  city = "藏宝海湾",   npc = "拍卖师克雷斯基（中立拍卖行）" },
	{ mapID = 1446, x = 52.0, y = 27.9, faction = "Neutral",  city = "加基森",     npc = "中立拍卖师（加基森）" },
	{ mapID = 1452, x = 61.5, y = 37.2, faction = "Neutral",  city = "永望镇",     npc = "拍卖师格里兹林（中立拍卖行）" },
	{ mapID = 2521, x = 57.9, y = 77.1, faction = "Neutral",  city = "泽弗拉斯岛", npc = "拍卖师泽蕾娜" },
}""")

    lines.append("")
    lines.append("-- Verified Forever 1.60.1 Zone World Bounds (for exact offline & online distance math)")
    lines.append("Zones.Bounds = {")
    for mid, c, top, bot, left, right in sorted(bounds):
        lines.append(f"\t[{mid}] = {{ c = {c}, top = {top}, bottom = {bot}, left = {left}, right = {right} }},")
    lines.append("}")

    lines.append("")
    lines.append("-- Verified Forever 1.60.1 Flight Masters (TaxiNodes)")
    lines.append("Zones.TaxiNodes = {")
    for nid, cont, wx, wy, mapid, x, y, fac, zh, cls in taxis:
        cls_s = f', cls = "{cls}"' if cls else ""
        lines.append(f'\t[{nid}] = {{ id = {nid}, c = {cont}, wx = {wx}, wy = {wy}, mapID = {mapid}, x = {x}, y = {y}, faction = "{fac}", name = "{zh}"{cls_s} }},')
    lines.append("}")

    lines.append("")
    lines.append("-- Directed Flight Connections: [fromNodeID] = { { toNodeID, yards }, ... }")
    lines.append("Zones.FlightEdges = {")
    for src_id in sorted(edges_by_src.keys()):
        pairs_str = ", ".join(f"{{{b},{yds}}}" for b, yds in edges_by_src[src_id])
        lines.append(f"\t[{src_id}] = {{ {pairs_str} }},")
    lines.append("}")

    lines.append("")
    lines.append("-- Boats, Zeppelins, Forever Airships & Deeprun Tram")
    lines.append("Zones.Transports = {")
    for tr in transports:
        a, b = tr["a"], tr["b"]
        lines.append(
            f'\t{{ id = "{tr["id"]}", kind = "{tr["kind"]}", faction = "{tr["faction"]}", ab = {tr["ab"]}, ba = {tr["ba"]}, waitA = {tr["waitA"]}, waitB = {tr["waitB"]}, '
            f'a = {{ name = "{a[0]}", c = {a[1]}, wx = {a[2]}, wy = {a[3]}, mapID = {a[4]}, x = {a[5]}, y = {a[6]} }}, '
            f'b = {{ name = "{b[0]}", c = {b[1]}, wx = {b[2]}, wy = {b[3]}, mapID = {b[4]}, x = {b[5]}, y = {b[6]} }} }},'
        )
    lines.append("}")

    lines.append("")
    lines.append("-- Walk-in City / Island Portals")
    lines.append("""Zones.Portals = {
	{ id = "portal-ruttheran", a = { name = "达纳苏斯传送门", c = 1, wx = 9947.5, wy = 2630, mapID = 1457, x = 29.1, y = 41.2 }, b = { name = "鲁瑟兰村", c = 1, wx = 8785.8, wy = 967, mapID = 1438, x = 55.9, y = 89.7 }, sec = 8 },
	{ id = "portal-darnassus", a = { name = "鲁瑟兰村传送门", c = 1, wx = 8799.4, wy = 969.8, mapID = 1438, x = 55.9, y = 89.3 }, b = { name = "达纳苏斯", c = 1, wx = 9946.3, wy = 2613, mapID = 1457, x = 30.8, y = 41.4 }, sec = 8 },
}

-- Class Teleports (checked dynamically via Compat.IsSpellKnown + reagent 17031)
Zones.Teleports = {
	{ spell = 3561, name = "传送：暴风城",   reagent = 17031, faction = "Alliance", dest = { name = "暴风城",   c = 0, wx = -9003.5, wy = 870.0,   mapID = 1453, x = 49.1, y = 87.0 } },
	{ spell = 3562, name = "传送：铁炉堡",   reagent = 17031, faction = "Alliance", dest = { name = "铁炉堡",   c = 0, wx = -4613.6, wy = -915.4,  mapID = 1455, x = 25.5, y = 8.4  } },
	{ spell = 3565, name = "传送：达纳苏斯", reagent = 17031, faction = "Alliance", dest = { name = "达纳苏斯", c = 1, wx = 9664.1,  wy = 2526.4,  mapID = 1457, x = 38.9, y = 81.4 } },
	{ spell = 3563, name = "传送：幽暗城",   reagent = 17031, faction = "Horde",    dest = { name = "幽暗城",   c = 0, wx = 1773.5,  wy = 61.1,    mapID = 1458, x = 84.7, y = 16.3 } },
	{ spell = 3566, name = "传送：雷霆崖",   reagent = 17031, faction = "Horde",    dest = { name = "雷霆崖",   c = 1, wx = -965.0,  wy = 283.4,   mapID = 1456, x = 22.4, y = 16.5 } },
	{ spell = 3567, name = "传送：奥格瑞玛", reagent = 17031, faction = "Horde",    dest = { name = "奥格瑞玛", c = 1, wx = 1469.9,  wy = -4221.5, mapID = 1454, x = 38.6, y = 86.0 } },
	{ spell = 18960, name = "传送：月光林地", reagent = nil,  faction = "Neutral",  dest = { name = "月光林地", c = 1, wx = 7991.9,  wy = -2679.8, mapID = 1450, x = 56.3, y = 32.5 } },
}""")

    lines.append("")
    lines.append("-- Verified Inns for Hearthstone (GetBindLocation) Matching (zhCN + enUS)")
    lines.append("Zones.Inns = {")
    for c, wx, wy, mapid, x, y, zh, all_names in inns:
        al = ", ".join(f'"{n}"' for n in all_names)
        lines.append(f'\t{{ c = {c}, wx = {wx}, wy = {wy}, mapID = {mapid}, x = {x}, y = {y}, name = "{zh}", aliases = {{ {al} }} }},')
    lines.append("}")

    lines.append("""
function Zones.Get(uiMapID) return Zones.ByID[uiMapID] end
function Zones.GetName(uiMapID) local z = Zones.ByID[uiMapID]; return z and z.name or nil end
function Zones.GetContinent(uiMapID) local z = Zones.ByID[uiMapID]; return z and z.cont or nil end
function Zones.IsCity(uiMapID) local z = Zones.ByID[uiMapID]; return z and z.city == true or false end

function Zones.MatchesFaction(entryFaction, playerFaction)
	if not entryFaction or entryFaction == "Neutral" or entryFaction == "Both" then return true end
	return entryFaction == playerFaction
end

function Zones.MapToWorldStatic(uiMapID, xPct, yPct)
	local b = Zones.Bounds[uiMapID]
	if not (b and xPct and yPct) then return nil end
	local wx = b.top + (b.bottom - b.top) * (yPct / 100)
	local wy = b.left + (b.right - b.left) * (xPct / 100)
	return b.c, wx, wy
end

function Zones.FindInnByBindName(bindName)
	if type(bindName) ~= "string" or bindName == "" then return nil end
	local low = bindName:lower()
	for _, inn in ipairs(Zones.Inns) do
		for _, alias in ipairs(inn.aliases) do
			if alias == bindName or alias:lower() == low then
				return inn
			end
		end
	end
	for _, inn in ipairs(Zones.Inns) do
		for _, alias in ipairs(inn.aliases) do
			if bindName:find(alias, 1, true) or low:find(alias:lower(), 1, true) then
				return inn
			end
		end
	end
	return nil
end

-- A map without a point is useful for the zone label only. (0,0) is the
-- placeholder used by older generated quest records for unknown coordinates.
function Zones.IsWaypoint(mapID, x, y)
	return type(mapID) == "number" and mapID > 0 and mapID < math.huge
		and type(x) == "number" and x >= 0 and x <= 100
		and type(y) == "number" and y >= 0 and y <= 100 and (x ~= 0 or y ~= 0)
end

function Zones.FindNearestAuctioneer(playerMapID, px, py, playerFaction)
	playerFaction = playerFaction or "Alliance"
	local toWorld = (ns.Compat and ns.Compat.MapToWorld) or Zones.MapToWorldStatic
	local c, wx, wy = toWorld(playerMapID, px, py)
	local pCont = c or Zones.GetContinent(playerMapID)
	local best, bestScore = nil, math.huge
	for _, ah in ipairs(Zones.Auctioneers) do
		if Zones.MatchesFaction(ah.faction, playerFaction) then
			local ac, ax, ay = toWorld(ah.mapID, ah.x, ah.y)
			local score
			if c and c == ac and wx and wy and ax and ay then
				score = (wx - ax)^2 + (wy - ay)^2
			elseif ah.mapID == playerMapID then
				score = 0
			elseif pCont and Zones.GetContinent(ah.mapID) == pCont then
				score = 1e12
			else
				score = 2e12
			end
			if score < bestScore then bestScore, best = score, ah end
		end
	end
	return best
end
""")

    OUT.write_text("\n".join(lines), encoding="utf-8")
    print(f"Wrote {OUT}: {len(taxis)} taxi nodes, {sum(len(v) for v in edges_by_src.values())} flight edges, {len(transports)} transports, {len(inns)} inns, {len(bounds)} zone bounds.")

if __name__ == "__main__":
    main()
