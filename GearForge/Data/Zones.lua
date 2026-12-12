-- GearForge Data/Zones.lua
-- WoW: Forever (1.60.1) zone catalog, auctioneers, and verified multi-modal transport network
-- (67 flight masters, 288 flight hops, 15 boats/zeppelins/airships/tram, portals, teleports, 51 inns).
-- AUTO-GENERATED transport tables by tools/build_transport_db.py.

local _, ns = ...

local Zones = {}
ns.Zones = Zones

-- Continent IDs: 0 = Eastern Kingdoms, 1 = Kalimdor, 2991 = Zephras Isle
Zones.ByID = {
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
}

-- Verified Forever 1.60.1 Zone World Bounds (for exact offline & online distance math)
Zones.Bounds = {
	[1411] = { c = 1, top = 1808.333, bottom = -1716.667, left = -1962.5, right = -7250.0 },
	[1412] = { c = 1, top = 266.666, bottom = -3835.416, left = 2479.167, right = -3675.0 },
	[1413] = { c = 1, top = 1612.5, bottom = -5143.75, left = 2622.917, right = -7510.417 },
	[1416] = { c = 0, top = 1500.0, bottom = -366.667, left = 783.333, right = -2016.667 },
	[1417] = { c = 0, top = -133.333, bottom = -2533.333, left = -866.667, right = -4466.667 },
	[1418] = { c = 0, top = -5889.583, bottom = -7547.917, left = -2079.167, right = -4566.667 },
	[1419] = { c = 0, top = -10566.666, bottom = -12800.0, left = -1241.667, right = -4591.667 },
	[1420] = { c = 0, top = 3837.5, bottom = 825.0, left = 3033.333, right = -1485.417 },
	[1421] = { c = 0, top = 1666.667, bottom = -1133.333, left = 3450.0, right = -750.0 },
	[1422] = { c = 0, top = 3366.667, bottom = 500.0, left = 416.667, right = -3883.333 },
	[1423] = { c = 0, top = 3691.667, bottom = 825.0, left = -2256.25, right = -6558.334 },
	[1424] = { c = 0, top = 400.0, bottom = -1733.333, left = 1066.667, right = -2133.333 },
	[1425] = { c = 0, top = 1466.667, bottom = -1100.0, left = -1575.0, right = -5425.0 },
	[1426] = { c = 0, top = -3877.083, bottom = -7160.417, left = 1802.083, right = -3122.917 },
	[1427] = { c = 0, top = -6100.0, bottom = -7587.5, left = -322.917, right = -2554.167 },
	[1428] = { c = 0, top = -7031.25, bottom = -8983.333, left = -266.667, right = -3195.833 },
	[1429] = { c = 0, top = -7939.583, bottom = -10254.166, left = 1535.417, right = -1935.417 },
	[1430] = { c = 0, top = -9866.666, bottom = -11533.333, left = -833.333, right = -3333.333 },
	[1431] = { c = 0, top = -9716.666, bottom = -11516.666, left = 833.333, right = -1866.667 },
	[1432] = { c = 0, top = -4487.5, bottom = -6327.083, left = -1993.75, right = -4752.083 },
	[1433] = { c = 0, top = -8575.0, bottom = -10022.916, left = -1681.25, right = -3852.084 },
	[1434] = { c = 0, top = -11168.75, bottom = -15422.916, left = 2220.833, right = -4160.417 },
	[1435] = { c = 0, top = -9620.833, bottom = -11150.0, left = -2222.917, right = -4516.667 },
	[1436] = { c = 0, top = -9400.0, bottom = -11733.333, left = 3016.667, right = -483.333 },
	[1437] = { c = 0, top = -2147.917, bottom = -4904.167, left = -389.583, right = -4525.0 },
	[1438] = { c = 1, top = 11831.25, bottom = 8437.5, left = 3814.583, right = -1277.083 },
	[1439] = { c = 1, top = 8333.333, bottom = 3966.667, left = 2941.667, right = -3608.333 },
	[1440] = { c = 1, top = 4672.917, bottom = 829.167, left = 1700.0, right = -4066.667 },
	[1441] = { c = 1, top = -3966.667, bottom = -6900.0, left = -433.333, right = -4833.333 },
	[1442] = { c = 1, top = 2916.667, bottom = -339.583, left = 3245.833, right = -1637.5 },
	[1443] = { c = 1, top = 452.083, bottom = -2545.833, left = 4233.333, right = -262.5 },
	[1444] = { c = 1, top = -2366.667, bottom = -7000.0, left = 5441.667, right = -1508.333 },
	[1445] = { c = 1, top = -2033.333, bottom = -5533.333, left = -975.0, right = -6225.0 },
	[1446] = { c = 1, top = -5875.0, bottom = -10475.0, left = -218.75, right = -7118.75 },
	[1447] = { c = 1, top = 5341.667, bottom = 1960.417, left = -3277.083, right = -8347.916 },
	[1448] = { c = 1, top = 7133.333, bottom = 3300.0, left = 1641.667, right = -4108.333 },
	[1449] = { c = 1, top = -5966.667, bottom = -8433.333, left = 533.333, right = -3166.667 },
	[1450] = { c = 1, top = 8491.666, bottom = 6952.083, left = -1381.25, right = -3689.583 },
	[1451] = { c = 1, top = -5958.334, bottom = -8281.25, left = 2537.5, right = -945.834 },
	[1452] = { c = 1, top = 8533.333, bottom = 3800.0, left = -316.667, right = -7416.667 },
	[1453] = { c = 0, top = -7995.83, bottom = -9154.17, left = 1722.92, right = -14.584 },
	[1454] = { c = 1, top = 2273.877, bottom = 1338.461, left = -3680.601, right = -5083.206 },
	[1455] = { c = 0, top = -4569.241, bottom = -5096.846, left = -713.591, right = -1504.216 },
	[1456] = { c = 1, top = -850.0, bottom = -1545.833, left = 516.667, right = -527.083 },
	[1457] = { c = 1, top = 10238.316, bottom = 9532.587, left = 2938.363, right = 1880.03 },
	[1458] = { c = 0, top = 1877.945, bottom = 1237.841, left = 873.193, right = -86.182 },
	[2521] = { c = 2991, top = 4956.25, bottom = 1247.917, left = 4231.25, right = -1331.25 },
	[2548] = { c = 0, top = -6466.666, bottom = -9700.0, left = -1891.666, right = -6741.666 },
}

-- Verified Forever 1.60.1 Flight Masters (TaxiNodes)
Zones.TaxiNodes = {
	[2] = { id = 2, c = 0, wx = -8840.6, wy = 489.7, mapID = 1453, x = 66.3, y = 62.67, faction = "Alliance", name = "暴风城" },
	[4] = { id = 4, c = 0, wx = -10628.9, wy = 1036.7, mapID = 1436, x = 56.57, y = 52.67, faction = "Alliance", name = "哨兵岭" },
	[5] = { id = 5, c = 0, wx = -9429.1, wy = -2231.4, mapID = 1433, x = 30.43, y = 58.99, faction = "Alliance", name = "湖畔镇" },
	[6] = { id = 6, c = 0, wx = -4821.8, wy = -1155.4, mapID = 1455, x = 55.89, y = 47.87, faction = "Alliance", name = "铁炉堡" },
	[7] = { id = 7, c = 0, wx = -3792.3, wy = -783.3, mapID = 1437, x = 9.52, y = 59.66, faction = "Alliance", name = "米奈希尔港" },
	[8] = { id = 8, c = 0, wx = -5421.9, wy = -2930.0, mapID = 1432, x = 33.94, y = 50.79, faction = "Alliance", name = "塞尔萨玛" },
	[10] = { id = 10, c = 0, wx = 478.9, wy = 1536.6, mapID = 1421, x = 45.56, y = 42.42, faction = "Horde", name = "瑟伯切尔" },
	[11] = { id = 11, c = 0, wx = 1568.6, wy = 268.0, mapID = 1458, x = 63.09, y = 48.32, faction = "Horde", name = "幽暗城" },
	[12] = { id = 12, c = 0, wx = -10515.5, wy = -1261.7, mapID = 1431, x = 77.59, y = 44.38, faction = "Alliance", name = "夜色镇" },
	[13] = { id = 13, c = 0, wx = -0.1, wy = -859.9, mapID = 1424, x = 60.21, y = 18.75, faction = "Horde", name = "塔伦米尔" },
	[14] = { id = 14, c = 0, wx = -711.5, wy = -515.5, mapID = 1424, x = 49.44, y = 52.1, faction = "Alliance", name = "南海镇" },
	[16] = { id = 16, c = 0, wx = -1240.5, wy = -2515.1, mapID = 1417, x = 45.79, y = 46.13, faction = "Alliance", name = "避难谷地" },
	[17] = { id = 17, c = 0, wx = -916.3, wy = -3496.9, mapID = 1417, x = 73.06, y = 32.62, faction = "Horde", name = "落锤镇" },
	[18] = { id = 18, c = 0, wx = -14444.3, wy = 509.6, mapID = 1434, x = 26.82, y = 77.0, faction = "Horde", name = "藏宝海湾" },
	[19] = { id = 19, c = 0, wx = -14473.0, wy = 464.1, mapID = 1434, x = 27.53, y = 77.67, faction = "Alliance", name = "藏宝海湾" },
	[20] = { id = 20, c = 0, wx = -12414.2, wy = 146.3, mapID = 1434, x = 32.51, y = 29.28, faction = "Horde", name = "格罗姆高营地" },
	[21] = { id = 21, c = 0, wx = -6634.0, wy = -2180.1, mapID = 1418, x = 4.06, y = 44.89, faction = "Horde", name = "卡加斯" },
	[22] = { id = 22, c = 1, wx = -1197.2, wy = 29.7, mapID = 1456, x = 46.65, y = 49.9, faction = "Horde", name = "雷霆崖" },
	[23] = { id = 23, c = 1, wx = 1677.6, wy = -4315.7, mapID = 1454, x = 45.28, y = 63.75, faction = "Horde", name = "奥格瑞玛" },
	[25] = { id = 25, c = 1, wx = -441.8, wy = -2596.1, mapID = 1413, x = 51.5, y = 30.41, faction = "Horde", name = "十字路口" },
	[26] = { id = 26, c = 1, wx = 6341.4, wy = 557.7, mapID = 1439, x = 36.4, y = 45.62, faction = "Alliance", name = "奥伯丁" },
	[27] = { id = 27, c = 1, wx = 8643.6, wy = 841.0, mapID = 1438, x = 58.4, y = 93.93, faction = "Alliance", name = "鲁瑟兰村" },
	[28] = { id = 28, c = 1, wx = 2827.3, wy = -289.2, mapID = 1440, x = 34.5, y = 48.02, faction = "Alliance", name = "阿斯特兰纳" },
	[29] = { id = 29, c = 1, wx = 966.6, wy = 1040.3, mapID = 1442, x = 45.16, y = 59.89, faction = "Horde", name = "烈日石居" },
	[30] = { id = 30, c = 1, wx = -5407.7, wy = -2414.3, mapID = 1441, x = 45.02, y = 49.13, faction = "Horde", name = "乱风岗" },
	[31] = { id = 31, c = 1, wx = -4491.9, wy = -775.9, mapID = 1444, x = 89.46, y = 45.87, faction = "Alliance", name = "萨兰纳尔" },
	[32] = { id = 32, c = 1, wx = -3825.4, wy = -4516.6, mapID = 1445, x = 67.46, y = 51.2, faction = "Alliance", name = "塞拉摩" },
	[33] = { id = 33, c = 1, wx = 2681.1, wy = 1461.7, mapID = 1442, x = 36.54, y = 7.23, faction = "Alliance", name = "石爪峰" },
	[37] = { id = 37, c = 1, wx = 139.2, wy = 1325.8, mapID = 1443, x = 64.67, y = 10.44, faction = "Alliance", name = "尼耶尔前哨站" },
	[38] = { id = 38, c = 1, wx = -1767.6, wy = 3263.9, mapID = 1443, x = 21.56, y = 74.04, faction = "Horde", name = "葬影村" },
	[39] = { id = 39, c = 1, wx = -7224.0, wy = -3734.6, mapID = 1446, x = 50.95, y = 29.33, faction = "Alliance", name = "加基森" },
	[40] = { id = 40, c = 1, wx = -7048.9, wy = -3780.4, mapID = 1446, x = 51.62, y = 25.52, faction = "Horde", name = "加基森" },
	[41] = { id = 41, c = 1, wx = -4373.8, wy = 3338.6, mapID = 1444, x = 30.26, y = 43.32, faction = "Alliance", name = "羽月要塞" },
	[42] = { id = 42, c = 1, wx = -4419.9, wy = 199.3, mapID = 1444, x = 75.43, y = 44.31, faction = "Horde", name = "莫沙彻营地" },
	[43] = { id = 43, c = 0, wx = 283.7, wy = -2002.8, mapID = 1425, x = 11.11, y = 46.09, faction = "Alliance", name = "鹰巢山" },
	[44] = { id = 44, c = 1, wx = 3661.5, wy = -4390.4, mapID = 1447, x = 21.95, y = 49.69, faction = "Horde", name = "瓦罗莫克" },
	[45] = { id = 45, c = 0, wx = -11112.2, wy = -3435.7, mapID = 1419, x = 65.49, y = 24.43, faction = "Alliance", name = "守望堡" },
	[48] = { id = 48, c = 1, wx = 5068.4, wy = -337.2, mapID = 1448, x = 34.42, y = 53.87, faction = "Horde", name = "血毒岗哨" },
	[49] = { id = 49, c = 1, wx = 7458.5, wy = -2487.2, mapID = 1450, x = 47.91, y = 67.11, faction = "Alliance", name = "月光林地" },
	[52] = { id = 52, c = 1, wx = 6799.2, wy = -4742.4, mapID = 1452, x = 62.33, y = 36.64, faction = "Alliance", name = "永望镇" },
	[53] = { id = 53, c = 1, wx = 6813.1, wy = -4611.1, mapID = 1452, x = 60.49, y = 36.34, faction = "Horde", name = "永望镇" },
	[55] = { id = 55, c = 1, wx = -3147.4, wy = -2842.2, mapID = 1445, x = 35.57, y = 31.83, faction = "Horde", name = "蕨墙村" },
	[56] = { id = 56, c = 0, wx = -10457.0, wy = -3279.2, mapID = 1435, x = 46.05, y = 54.68, faction = "Horde", name = "斯通纳德" },
	[58] = { id = 58, c = 1, wx = 3374.7, wy = 997.0, mapID = 1440, x = 12.19, y = 33.77, faction = "Horde", name = "佐拉姆加前哨站" },
	[61] = { id = 61, c = 1, wx = 2302.4, wy = -2524.6, mapID = 1440, x = 73.26, y = 61.67, faction = "Horde", name = "碎木岗哨" },
	[62] = { id = 62, c = 1, wx = 7793.6, wy = -2403.5, mapID = 1450, x = 44.28, y = 45.34, faction = "Alliance", name = "永夜港", cls = "DRUID" },
	[63] = { id = 63, c = 1, wx = 7787.7, wy = -2404.1, mapID = 1450, x = 44.31, y = 45.72, faction = "Horde", name = "永夜港", cls = "DRUID" },
	[64] = { id = 64, c = 1, wx = 2722.0, wy = -3880.6, mapID = 1447, x = 11.9, y = 77.48, faction = "Alliance", name = "塔伦迪斯营地" },
	[65] = { id = 65, c = 1, wx = 6205.9, wy = -1949.6, mapID = 1448, x = 62.46, y = 24.19, faction = "Alliance", name = "刺枝林地" },
	[66] = { id = 66, c = 0, wx = 931.3, wy = -1430.1, mapID = 1422, x = 42.95, y = 84.95, faction = "Alliance", name = "冰风岗" },
	[67] = { id = 67, c = 0, wx = 2271.1, wy = -5340.8, mapID = 1423, x = 81.52, y = 59.23, faction = "Alliance", name = "圣光之愿礼拜堂" },
	[68] = { id = 68, c = 0, wx = 2327.4, wy = -5286.9, mapID = 1423, x = 80.12, y = 57.05, faction = "Horde", name = "圣光之愿礼拜堂" },
	[69] = { id = 69, c = 1, wx = 7470.4, wy = -2123.4, mapID = 1450, x = 32.15, y = 66.33, faction = "Horde", name = "月光林地" },
	[70] = { id = 70, c = 0, wx = -7504.0, wy = -2187.5, mapID = 1428, x = 65.58, y = 24.22, faction = "Horde", name = "烈焰峰" },
	[71] = { id = 71, c = 0, wx = -8364.6, wy = -2738.4, mapID = 1428, x = 84.38, y = 68.3, faction = "Alliance", name = "摩根的岗哨" },
	[72] = { id = 72, c = 1, wx = -6811.4, wy = 836.7, mapID = 1451, x = 48.83, y = 36.72, faction = "Horde", name = "塞纳里奥要塞" },
	[73] = { id = 73, c = 1, wx = -6761.8, wy = 772.0, mapID = 1451, x = 50.68, y = 34.59, faction = "Alliance", name = "塞纳里奥要塞" },
	[74] = { id = 74, c = 0, wx = -6552.6, wy = -1168.3, mapID = 1427, x = 37.89, y = 30.43, faction = "Alliance", name = "瑟银哨塔" },
	[75] = { id = 75, c = 0, wx = -6554.9, wy = -1100.1, mapID = 1427, x = 34.83, y = 30.58, faction = "Horde", name = "瑟银哨塔" },
	[76] = { id = 76, c = 0, wx = -635.3, wy = -4720.5, mapID = 1425, x = 81.7, y = 81.89, faction = "Horde", name = "恶齿村" },
	[77] = { id = 77, c = 1, wx = -2380.7, wy = -1882.7, mapID = 1413, x = 44.46, y = 59.1, faction = "Horde", name = "陶拉祖营地" },
	[79] = { id = 79, c = 1, wx = -6113.8, wy = -1142.7, mapID = 1449, x = 45.3, y = 5.97, faction = "Neutral", name = "马绍尔营地" },
	[80] = { id = 80, c = 1, wx = -894.6, wy = -3773.0, mapID = 1413, x = 63.12, y = 37.11, faction = "Neutral", name = "棘齿城" },
	[559] = { id = 559, c = 1, wx = 5283.2, wy = -3306.7, mapID = 2482, x = 68.64, y = 44.11, faction = "Neutral", name = "永恒之巅(海加尔)" },
	[3203] = { id = 3203, c = 0, wx = -7923.7, wy = -4783.0, mapID = 2548, x = 59.61, y = 45.06, faction = "Horde", name = "罗格玛尔(河谷林地)" },
	[3242] = { id = 3242, c = 1, wx = 4393.5, wy = -2836.4, mapID = 2482, x = 55.1, y = 82.55, faction = "Neutral", name = "腐化山麓(海加尔)" },
	[3276] = { id = 3276, c = 0, wx = -9104.1, wy = -4830.5, mapID = 2548, x = 60.59, y = 81.57, faction = "Alliance", name = "法霍德要塞(河谷林地)" },
}

-- Directed Flight Connections: [fromNodeID] = { { toNodeID, yards }, ... }
Zones.FlightEdges = {
	[2] = { {4,2319}, {5,3368}, {6,7748}, {12,3469}, {19,7317}, {45,5268}, {71,4700} },
	[4] = { {2,2565}, {5,3890}, {12,2897}, {19,5561} },
	[5] = { {2,3374}, {4,4003}, {12,1812}, {71,1825}, {3276,3962} },
	[6] = { {2,6307}, {7,3861}, {8,3037}, {14,7938}, {16,7585}, {43,8941}, {66,8816}, {67,10440}, {74,2594} },
	[7] = { {6,2658}, {8,4877}, {14,3215}, {16,3388} },
	[8] = { {6,3266}, {7,4564}, {16,4902}, {3276,5531} },
	[10] = { {11,3345}, {13,2847} },
	[11] = { {10,3180}, {13,4224}, {17,9014}, {21,14630}, {68,7849}, {76,8530} },
	[12] = { {2,2629}, {4,2794}, {5,1787}, {19,5135}, {45,2903} },
	[13] = { {10,2969}, {11,4172}, {17,3532}, {76,5840} },
	[14] = { {6,6174}, {7,3301}, {16,2214}, {43,2139}, {66,2418} },
	[16] = { {6,8109}, {7,3776}, {8,5113}, {14,2596}, {43,2152} },
	[17] = { {11,7763}, {13,3493}, {21,7760}, {76,2705}, {3203,9767} },
	[18] = { {20,3047}, {21,12190}, {56,7986} },
	[19] = { {2,6585}, {4,5439}, {12,5242} },
	[20] = { {18,2422}, {21,9802}, {56,6151} },
	[21] = { {11,14918}, {17,7881}, {18,12493}, {20,9376}, {56,8424}, {70,2593}, {75,1682}, {3203,3821} },
	[22] = { {23,6213}, {25,4752}, {29,5439}, {30,6113}, {38,4772}, {40,8693}, {42,7563}, {44,8070}, {55,7149}, {77,2599} },
	[23] = { {22,6745}, {25,3304}, {40,12500}, {44,2965}, {48,7558}, {53,9582}, {55,6853}, {61,2680} },
	[25] = { {22,5461}, {23,4252}, {29,4495}, {30,5532}, {40,9093}, {42,7547}, {44,5051}, {48,7603}, {55,4878}, {58,6902}, {61,4871}, {77,2705}, {80,1545} },
	[26] = { {27,2525}, {28,5270}, {32,20249}, {33,5432}, {37,8723}, {41,14168}, {49,4525}, {64,8981}, {65,5682} },
	[27] = { {26,2551} },
	[28] = { {26,4426}, {33,4599}, {64,4428} },
	[29] = { {22,5227}, {25,4477}, {38,4297} },
	[30] = { {22,6764}, {25,5810}, {40,2782}, {42,3685}, {77,4111} },
	[31] = { {32,4780}, {39,5122}, {41,5335} },
	[32] = { {26,18600}, {31,4887}, {37,10013}, {39,4694}, {64,7052}, {80,3446} },
	[33] = { {26,5304}, {28,4613}, {37,3803} },
	[37] = { {26,8458}, {32,9220}, {33,3581}, {41,6949} },
	[38] = { {22,5342}, {29,5966}, {42,5873} },
	[39] = { {31,5304}, {32,4606}, {73,5907}, {79,3115} },
	[40] = { {22,9107}, {23,10495}, {25,9008}, {30,2602}, {42,5973}, {55,6647}, {72,6976}, {79,3218} },
	[41] = { {26,14014}, {31,4635}, {37,6797}, {73,4774} },
	[42] = { {22,7777}, {25,7915}, {30,3215}, {38,6016}, {40,6024}, {72,3897} },
	[43] = { {6,7658}, {14,2039}, {16,2267}, {66,1590}, {67,4922} },
	[44] = { {22,7700}, {23,3622}, {25,5163}, {48,6955}, {53,3905}, {61,2795} },
	[45] = { {2,5672}, {12,2748}, {71,6251} },
	[48] = { {23,7747}, {25,7227}, {44,7221}, {53,5700}, {69,4947} },
	[49] = { {26,4247}, {52,3900}, {65,1840} },
	[52] = { {49,3639}, {64,5265}, {65,3670}, {3242,4057} },
	[53] = { {23,9115}, {44,4041}, {48,5853}, {69,4016}, {3242,4078} },
	[55] = { {22,6729}, {23,6496}, {25,4848}, {40,6660} },
	[56] = { {18,7798}, {20,5646}, {21,8555}, {70,5916}, {3203,5085} },
	[58] = { {25,6827}, {61,5013} },
	[61] = { {23,2869}, {25,4806}, {44,2870}, {58,4995} },
	[62] = { {27,4559} },
	[63] = { {22,16313} },
	[64] = { {26,9038}, {28,4578}, {32,7242}, {52,5355}, {65,8502}, {80,4062} },
	[65] = { {26,5622}, {49,2005}, {52,3601}, {64,8465} },
	[66] = { {6,7782}, {14,2559}, {43,1958}, {67,4390} },
	[67] = { {6,11024}, {43,4871}, {66,4484} },
	[68] = { {11,7837}, {76,4232} },
	[69] = { {48,4713}, {53,4256} },
	[70] = { {21,2994}, {56,6376}, {75,2154}, {3203,4113} },
	[71] = { {2,4528}, {5,1884}, {45,6288}, {74,3090}, {3276,3936} },
	[72] = { {40,7224}, {42,3895}, {79,2896} },
	[73] = { {39,5652}, {41,5239}, {79,2745} },
	[74] = { {6,2802}, {71,2865} },
	[75] = { {21,2090}, {70,2297} },
	[76] = { {11,8538}, {13,4767}, {17,2785}, {68,4159} },
	[77] = { {22,3410}, {25,2380}, {30,3750} },
	[79] = { {39,3100}, {40,3396}, {72,3003}, {73,2823} },
	[80] = { {25,2041}, {32,3149}, {64,3960} },
	[559] = { {3242,1866} },
	[3203] = { {17,9845}, {21,3607}, {56,4624}, {70,3993} },
	[3242] = { {52,3745}, {53,3967}, {559,1849} },
	[3276] = { {5,3917}, {8,5193}, {71,3676} },
}

-- Boats, Zeppelins, Forever Airships & Deeprun Tram
Zones.Transports = {
	{ id = "boat-bootybay-ratchet", kind = "boat", faction = "Neutral", ab = 124, ba = 107, waitA = 185, waitB = 185, a = { name = "藏宝海湾", c = 0, wx = -14277.7, wy = 582.9, mapID = 1434, x = 25.67, y = 73.08 }, b = { name = "棘齿城", c = 1, wx = -1005.6, wy = -3841.6, mapID = 1413, x = 63.8, y = 38.75 } },
	{ id = "boat-menethil-theramore", kind = "boat", faction = "Alliance", ab = 104, ba = 106, waitA = 175, waitB = 175, a = { name = "米奈希尔港", c = 0, wx = -3905.2, wy = -585.8, mapID = 1437, x = 4.74, y = 63.76 }, b = { name = "塞拉摩", c = 1, wx = -4016.4, wy = -4740.6, mapID = 1445, x = 71.73, y = 56.66 } },
	{ id = "boat-menethil-southshore", kind = "boat", faction = "Alliance", ab = 142, ba = 224, waitA = 253, waitB = 253, a = { name = "米奈希尔港", c = 0, wx = -3709.5, wy = -575.1, mapID = 1437, x = 4.49, y = 56.66 }, b = { name = "南海镇", c = 0, wx = -1102.6, wy = -554.7, mapID = 1424, x = 50.67, y = 70.44 } },
	{ id = "boat-southshore-auberdine", kind = "boat", faction = "Alliance", ab = 85, ba = 282, waitA = 253, waitB = 253, a = { name = "南海镇", c = 0, wx = -1102.6, wy = -554.7, mapID = 1424, x = 50.67, y = 70.44 }, b = { name = "奥伯丁", c = 1, wx = 6406.2, wy = 823.1, mapID = 1439, x = 32.34, y = 44.13 } },
	{ id = "boat-menethil-auberdine", kind = "boat", faction = "Alliance", ab = 287, ba = 80, waitA = 253, waitB = 253, a = { name = "米奈希尔港", c = 0, wx = -3709.5, wy = -575.1, mapID = 1437, x = 4.49, y = 56.66 }, b = { name = "奥伯丁", c = 1, wx = 6406.2, wy = 823.1, mapID = 1439, x = 32.34, y = 44.13 } },
	{ id = "boat-stormwind-auberdine", kind = "boat", faction = "Alliance", ab = 60, ba = 67, waitA = 134, waitB = 134, a = { name = "暴风城港口", c = 0, wx = -8654.5, wy = 1344.4, mapID = 1453, x = 21.78, y = 56.86 }, b = { name = "奥伯丁", c = 1, wx = 6548.3, wy = 942.2, mapID = 1439, x = 30.53, y = 40.88 } },
	{ id = "boat-tanaris-powderfuse", kind = "boat", faction = "Neutral", ab = 77, ba = 75, waitA = 146, waitB = 146, a = { name = "热砂港", c = 1, wx = -6932.6, wy = -4950.8, mapID = 1446, x = 68.58, y = 22.99 }, b = { name = "粉火港", c = 0, wx = -8232.3, wy = -5800.8, mapID = 2548, x = 80.6, y = 54.61 } },
	{ id = "boat-auberdine-ruttheran", kind = "boat", faction = "Alliance", ab = 92, ba = 105, waitA = 168, waitB = 168, a = { name = "奥伯丁", c = 1, wx = 6594.4, wy = 759.8, mapID = 1439, x = 33.31, y = 39.82 }, b = { name = "鲁瑟兰村", c = 1, wx = 8533.7, wy = 1025.1, mapID = 1438, x = 54.79, y = 97.17 } },
	{ id = "boat-feathermoon", kind = "boat", faction = "Alliance", ab = 60, ba = 137, waitA = 169, waitB = 169, a = { name = "羽月要塞", c = 1, wx = -4197.3, wy = 3286.6, mapID = 1444, x = 31.01, y = 39.51 }, b = { name = "被遗忘的海岸", c = 1, wx = -4347.8, wy = 2444.4, mapID = 1444, x = 43.13, y = 42.76 } },
	{ id = "zeppelin-orgrimmar-undercity", kind = "zeppelin", faction = "Horde", ab = 131, ba = 105, waitA = 188, waitB = 188, a = { name = "奥格瑞玛", c = 1, wx = 1331.0, wy = -4649.6, mapID = 1411, x = 50.82, y = 13.54 }, b = { name = "幽暗城", c = 0, wx = 2064.0, wy = 288.6, mapID = 1420, x = 60.74, y = 58.87 } },
	{ id = "zeppelin-orgrimmar-gromgol", kind = "zeppelin", faction = "Horde", ab = 78, ba = 105, waitA = 162, waitB = 162, a = { name = "奥格瑞玛", c = 1, wx = 1354.0, wy = -4642.7, mapID = 1411, x = 50.69, y = 12.89 }, b = { name = "格罗姆高营地", c = 0, wx = -12441.2, wy = 215.2, mapID = 1434, x = 31.43, y = 29.91 } },
	{ id = "zeppelin-undercity-gromgol", kind = "zeppelin", faction = "Horde", ab = 96, ba = 117, waitA = 177, waitB = 177, a = { name = "幽暗城", c = 0, wx = 2054.7, wy = 241.6, mapID = 1420, x = 61.78, y = 59.18 }, b = { name = "格罗姆高营地", c = 0, wx = -12417.8, wy = 208.2, mapID = 1434, x = 31.54, y = 29.36 } },
	{ id = "airship-zephras-dalaran", kind = "airship", faction = "Alliance", ab = 131, ba = 108, waitA = 189, waitB = 189, a = { name = "瓦拉纳尔空港", c = 2991, wx = 1842.7, wy = 573.9, mapID = 2521, x = 65.75, y = 83.96 }, b = { name = "达拉然", c = 0, wx = 529.1, wy = 422.1, mapID = 1416, x = 12.9, y = 52.01 } },
	{ id = "airship-zephras-mulgore", kind = "airship", faction = "Horde", ab = 147, ba = 84, waitA = 170, waitB = 170, a = { name = "瓦拉纳尔空港", c = 2991, wx = 1953.2, wy = 1003.3, mapID = 2521, x = 58.03, y = 80.98 }, b = { name = "莫高雷", c = 1, wx = -786.7, wy = 371.4, mapID = 1412, x = 34.25, y = 25.68 } },
	{ id = "tram-stormwind-ironforge", kind = "tram", faction = "Alliance", ab = 74, ba = 74, waitA = 68, waitB = 68, a = { name = "暴风城", c = 0, wx = -8346.5, wy = 514.0, mapID = 1453, x = 69.58, y = 30.27 }, b = { name = "铁炉堡", c = 0, wx = -4840.3, wy = -1330.5, mapID = 1455, x = 78.02, y = 51.37 } },
}

-- Walk-in City / Island Portals
Zones.Portals = {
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
}

-- Verified Inns for Hearthstone (GetBindLocation) Matching (zhCN + enUS)
Zones.Inns = {
	{ c = 0, wx = 399.7, wy = -2119.8, mapID = 1425, x = 14.15, y = 41.57, name = "鹰巢山", aliases = { "鹰巢山", "蛮锤城堡", "Aerie Peak", "Wildhammer Keep" } },
	{ c = 1, wx = 2781.0, wy = -433.1, mapID = 1440, x = 36.99, y = 49.22, name = "阿斯特兰纳", aliases = { "阿斯特兰纳", "Astranaar" } },
	{ c = 1, wx = 6406.3, wy = 515.5, mapID = 1439, x = 37.04, y = 44.13, name = "奥伯丁", aliases = { "奥伯丁", "Auberdine" } },
	{ c = 1, wx = -2365.2, wy = -347.4, mapID = 1412, x = 45.93, y = 64.16, name = "血蹄村", aliases = { "血蹄村", "Bloodhoof Village" } },
	{ c = 0, wx = -14457.6, wy = 495.3, mapID = 1434, x = 27.04, y = 77.31, name = "藏宝海湾", aliases = { "藏宝海湾", "Booty Bay" } },
	{ c = 1, wx = -4460.0, wy = 243.1, mapID = 1444, x = 74.8, y = 45.18, name = "莫沙彻营地", aliases = { "莫沙彻营地", "Camp Mojache" } },
	{ c = 1, wx = -2376.4, wy = -1995.9, mapID = 1413, x = 45.58, y = 59.04, name = "陶拉祖营地", aliases = { "陶拉祖营地", "Camp Taurajo" } },
	{ c = 1, wx = -6868.0, wy = 730.0, mapID = 1451, x = 51.89, y = 39.16, name = "塞纳里奥要塞", aliases = { "塞纳里奥要塞", "Cenarion Hold" } },
	{ c = 1, wx = 10127.9, wy = 2224.8, mapID = 1457, x = 67.42, y = 15.65, name = "达纳苏斯", aliases = { "达纳苏斯", "工匠区", "Craftsmen's Terrace", "Darnassus" } },
	{ c = 0, wx = -10516.0, wy = -1161.2, mapID = 1431, x = 73.87, y = 44.41, name = "夜色镇", aliases = { "夜色镇", "Darkshire" } },
	{ c = 0, wx = -3827.9, wy = -832.1, mapID = 1437, x = 10.7, y = 60.95, name = "米奈希尔港", aliases = { "米奈希尔港", "深水旅店", "Deepwater Tavern", "Menethil Harbor" } },
	{ c = 1, wx = 9802.1, wy = 982.6, mapID = 1438, x = 55.62, y = 59.79, name = "多兰纳尔", aliases = { "多兰纳尔", "Dolanaar" } },
	{ c = 1, wx = 6695.4, wy = -4673.2, mapID = 1452, x = 61.36, y = 38.83, name = "永望镇", aliases = { "永望镇", "Everlook" } },
	{ c = 0, wx = -9186.9, wy = -5023.8, mapID = 2548, x = 64.58, y = 84.13, name = "法霍德要塞", aliases = { "法霍德要塞", "Farholde Keep" } },
	{ c = 1, wx = -4381.7, wy = 3289.3, mapID = 1444, x = 30.97, y = 43.49, name = "羽月要塞", aliases = { "羽月要塞", "Feathermoon Stronghold" } },
	{ c = 1, wx = -5477.9, wy = -2460.4, mapID = 1441, x = 46.07, y = 51.52, name = "乱风岗", aliases = { "乱风岗", "Freewind Post" } },
	{ c = 1, wx = -7158.9, wy = -3841.9, mapID = 1446, x = 52.51, y = 27.91, name = "加基森", aliases = { "加基森", "Gadgetzan" } },
	{ c = 0, wx = 2269.5, wy = 244.4, mapID = 1420, x = 61.72, y = 52.05, name = "布瑞尔", aliases = { "布瑞尔", "恐惧之末旅店", "Gallows' End Tavern", "Brill" } },
	{ c = 0, wx = -9462.6, wy = 16.2, mapID = 1429, x = 43.77, y = 65.8, name = "闪金镇", aliases = { "闪金镇", "狮王之傲旅店", "Goldshire" } },
	{ c = 0, wx = -12434.4, wy = 211.4, mapID = 1434, x = 31.49, y = 29.75, name = "格罗姆高营地", aliases = { "格罗姆高营地", "Grom'gol Base Camp" } },
	{ c = 0, wx = -912.4, wy = -3524.9, mapID = 1417, x = 73.84, y = 32.46, name = "落锤镇", aliases = { "落锤镇", "Hammerfall" } },
	{ c = 0, wx = -4840.7, wy = -857.1, mapID = 1455, x = 18.15, y = 51.45, name = "铁炉堡", aliases = { "铁炉堡", "Ironforge" } },
	{ c = 0, wx = -6650.1, wy = -2149.3, mapID = 1418, x = 2.82, y = 45.86, name = "卡加斯", aliases = { "卡加斯", "Kargath" } },
	{ c = 0, wx = -9224.0, wy = -2157.1, mapID = 1433, x = 21.92, y = 44.82, name = "湖畔镇", aliases = { "湖畔镇", "Lakeshire" } },
	{ c = 0, wx = 2300.8, wy = -5345.1, mapID = 1423, x = 71.8, y = 48.52, name = "圣光之愿礼拜堂", aliases = { "圣光之愿礼拜堂", "Light's Hope Chapel" } },
	{ c = 1, wx = 255.7, wy = 1253.9, mapID = 1443, x = 66.27, y = 6.55, name = "尼耶尔前哨站", aliases = { "尼耶尔前哨站", "Nijel's Point" } },
	{ c = 1, wx = 1634.0, wy = -4439.4, mapID = 1454, x = 54.1, y = 68.41, name = "奥格瑞玛", aliases = { "奥格瑞玛", "Orgrimmar" } },
	{ c = 0, wx = -8212.0, wy = -5712.0, mapID = 2548, x = 78.77, y = 53.98, name = "粉火港", aliases = { "粉火港", "Powderfuse Port" } },
	{ c = 1, wx = -1050.1, wy = -3664.8, mapID = 1413, x = 62.05, y = 39.41, name = "棘齿城", aliases = { "棘齿城", "Ratchet" } },
	{ c = 1, wx = 340.5, wy = -4686.1, mapID = 1411, x = 51.51, y = 41.64, name = "剃刀岭", aliases = { "剃刀岭", "Razor Hill" } },
	{ c = 0, wx = -622.1, wy = -4583.4, mapID = 1425, x = 78.14, y = 81.38, name = "恶齿村", aliases = { "恶齿村", "Revantusk Village" } },
	{ c = 0, wx = -7925.5, wy = -4705.2, mapID = 2548, x = 58.01, y = 45.12, name = "罗格玛尔", aliases = { "罗格玛尔", "Rog'mar" } },
	{ c = 0, wx = -10653.2, wy = 1166.6, mapID = 1436, x = 52.86, y = 53.71, name = "哨兵岭", aliases = { "哨兵岭", "Sentinel Hill" } },
	{ c = 1, wx = -1592.8, wy = 3150.3, mapID = 1443, x = 24.09, y = 68.21, name = "葬影村", aliases = { "葬影村", "Shadowprey Village" } },
	{ c = 2991, wx = 3353.1, wy = 1838.8, mapID = 2521, x = 43.01, y = 43.23, name = "申达尔村", aliases = { "申达尔村", "Shen'dar Village" } },
	{ c = 0, wx = -857.2, wy = -570.8, mapID = 1424, x = 51.17, y = 58.93, name = "南海镇", aliases = { "南海镇", "Southshore" } },
	{ c = 1, wx = 2341.7, wy = -2566.8, mapID = 1440, x = 73.99, y = 60.65, name = "碎木岗哨", aliases = { "碎木岗哨", "Splintertree Post" } },
	{ c = 0, wx = -10487.3, wy = -3258.8, mapID = 1435, x = 45.16, y = 56.66, name = "斯通纳德", aliases = { "斯通纳德", "Stonard" } },
	{ c = 1, wx = 2729.8, wy = 1498.1, mapID = 1442, x = 35.79, y = 5.74, name = "石爪峰", aliases = { "石爪峰", "Stonetalon Peak" } },
	{ c = 0, wx = -8867.7, wy = 673.6, mapID = 1453, x = 60.39, y = 75.27, name = "暴风城", aliases = { "暴风城", "贸易区", "Stormwind City" } },
	{ c = 0, wx = -5377.9, wy = -2973.8, mapID = 1432, x = 35.53, y = 48.4, name = "塞尔萨玛", aliases = { "塞尔萨玛", "烈酒旅店", "Stoutlager Inn", "Thelsamar" } },
	{ c = 1, wx = 5111.0, wy = -3384.2, mapID = 2482, x = 70.87, y = 51.55, name = "永恒之巅", aliases = { "永恒之巅", "Summit of Eternity" } },
	{ c = 1, wx = 893.6, wy = 927.7, mapID = 1442, x = 47.47, y = 62.13, name = "烈日石居", aliases = { "烈日石居", "Sun Rock Retreat" } },
	{ c = 0, wx = -6.0, wy = -942.3, mapID = 1424, x = 62.78, y = 19.03, name = "塔伦米尔", aliases = { "塔伦米尔", "Tarren Mill" } },
	{ c = 1, wx = -406.9, wy = -2645.4, mapID = 1413, x = 51.99, y = 29.89, name = "十字路口", aliases = { "十字路口", "The Crossroads", "Crossroads" } },
	{ c = 0, wx = 510.8, wy = 1636.4, mapID = 1421, x = 43.18, y = 41.28, name = "瑟伯切尔", aliases = { "瑟伯切尔", "The Sepulcher" } },
	{ c = 1, wx = -3616.0, wy = -4471.0, mapID = 1445, x = 66.59, y = 45.22, name = "塞拉摩", aliases = { "塞拉摩", "塞拉摩岛", "Theramore Isle" } },
	{ c = 1, wx = -1300.3, wy = 38.5, mapID = 1456, x = 45.81, y = 64.71, name = "雷霆崖", aliases = { "雷霆崖", "Thunder Bluff" } },
	{ c = 0, wx = -5601.5, wy = -531.4, mapID = 1426, x = 47.38, y = 52.52, name = "卡拉诺斯", aliases = { "卡拉诺斯", "雷酒酿制厂", "Thunderbrew Distillery", "Kharanos" } },
	{ c = 0, wx = 1635.4, wy = 223.3, mapID = 1458, x = 67.74, y = 37.89, name = "幽暗城", aliases = { "幽暗城", "Undercity" } },
	{ c = 2991, wx = 2263.6, wy = 771.9, mapID = 2521, x = 62.19, y = 72.61, name = "瓦拉纳尔", aliases = { "瓦拉纳尔", "Valanaar" } },
}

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
