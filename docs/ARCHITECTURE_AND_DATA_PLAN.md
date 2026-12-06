# GearForge（战备工坊）— 架构设计、无限服 1.60.1 数据管线与开发规划

> **定位**：面向魔兽世界无限服（WoW: Forever `1.60.1`，`Interface: 16001`，`zhCN`）的**独立姊妹插件**。与专业冲级插件 `CraftForge（匠途工坊）` 共享同一套原创 **Obsidian Forge（黑曜工坊）** 视觉语言与「默认待机零打扰」交互哲学，但代码库、SavedVariables、斜杠命令与核心数据完全解耦。

---

## 1. 产品定位与姊妹插件边界

| 维度 | CraftForge（匠途工坊） | GearForge（战备工坊） |
| --- | --- | --- |
| **核心使命** | 专业冲级（1→300 最省金 DP、采集 TSP、材料购置） | **角色战备全维体检与获取导航**（装备、附魔、食药、露营增益） |
| **解决的核心问题** | “我现在冲哪个配方最省钱？去哪采矿/草最快？” | “我身上哪件装备落后了？AH 有没有高性价比装绑？有没有像 39 级旋风之斧这样的必拿任务神装？附魔、烹饪食物、无限服睡袋/帐篷/营火缺什么？怎么一键导航去拿？” |
| **仓库与目录** | `/Users/tigerio/Workspaces/wowaddons/CraftForge` | `/Users/tigerio/Workspaces/wowaddons/GearForge` |
| **SavedVariables** | `CraftForgeDB` | `GearForgeDB` |
| **斜杠命令** | `/cf` | `/gf`（别名 `/gearforge`） |
| **视觉与交互契约** | 黑曜工坊风 + `navActive = false` 默认待机 | 黑曜工坊风 + `navActive = false` 默认待机（绝不抄袭 Polestar UI） |
| **可选轻量联动** | 独立运行 | 独立运行；检测到 `CraftForge` / `Auctionator` / `TSM` / `Polestar_Nav` 时自动接入实时物价与路网导航 |

---

## 2. 四大战备体检维度与 UI 原型

`GearForge` 围绕玩家练级与满级全周期的四大提升缺口构建闭环：**发现缺口 → 量化提升与成本 → 按性价比排序 → 一键激活获取导航 / 拍卖行直购**。

![GearForge 黑曜工坊 UI 原型](./assets/gearforge_ui_prototype.png)

### 四大核心维度总览

1. **全身 16 槽装备升级体检（任务神装 + AH 装绑）**
   - 自动识别角色职业、专精倾向、当前等级与钱包金币；
   - 将全身 16 个装备槽（含戒指×2、饰品×2、双手/双持/主副手组合）与**当前等级段可接任务奖励**（含必拿里程碑神装，如 Lv.30+ 战士旋风之斧、玛拉顿痛击之刃等）以及 **AH 实时装绑（BOE）最低价** 进行同口径评分对比。
2. **全部位附魔体检（完整支持无限服 10 槽含项链/副手）**
   - 解析 `GetInventoryItemLink("player", slot)` 中的 `enchantID`；
   - 按装备生命周期档次（练级过渡绿装 / 长寿里程碑蓝装 / 满级预毕业与团本紫装）分级推荐高性价比附魔，**绝不劝低级过渡绿装贴天价十字军**。
3. **烹饪食物 & 战斗消耗品体检**
   - 检测当前进食 Buff（`Well Fed`）、战斗药剂/武器磨刀石/法力油状态与背包存货；
   - 自动比价「自己烹饪（原料成本）」与「AH 直购成品」，推荐当前等级段与职业专精的最优食物与战斗补给。
4. **无限服专属：露营 / 睡袋 / 帐篷 / 营火增益体检**
   - 专项体检无限服核心增益体系：`舒适的睡袋（#211527）` 任务链进度、帐篷（`营地帐篷 #279978` / `冒险者帐篷 #288185`）、三阶营火工具包与蓝图解锁、1 小时营地 Buff（`spell:1229741`）激活状态，以及角色对应专业的 10 种专属营地设施。

---

## 3. 无限服 1.60.1 本地真源与离线数据管线

> **核心原则**：绝不手抄过时的 60 级网页攻略！本机 WoW: Forever `_forever_` 客户端中已安装多套官方/社区拆包的 **Forever 1.60.1 实装真源表**，可作为**纯离线编译输入**（只读），由构建脚本编译为 `GearForge` 自包含、轻量化的运行时 Lua 数据表；运行时**零强依赖**外部数据库插件。

### 3.1 已核验本地真源清单（只读源路径）

根目录：`/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns/`

| 本地只读真源文件 | 已核验规模 | 关键字段与用途 |
| --- | --- | --- |
| `Polestar_ItemDB/Items.lua` | **9,483 条** Classic Era 物品 | `"<inv> <ilvl> <req> <quality> <class> <subclass> [str/agi/sta/int/spi/ap/sp/heal/hit/crit/mpr/hpr/armor/dmin/dmax/speed/cls/uniq1]"` — 基础装备属性全量真源 |
| `Polestar_ItemDB/Forever.lua` | **5,652 条** 1.60.1 装备覆写 + **1,871 条**来源映射 + **1,118 条**任务奖励 + **46** 区域 | 1.60.1 魔改与新增装备属性覆盖（如 `[6975]="17 40 0 3 2 1 str16 sta15 dmin102 dmax154 speed3600 cls1"` 旋风之斧）；`src` 给出 `q<quest>` / `d<npc>x<pct*10>z<zone>` / `c<spell>p<prof>s<skill>`；`quests` 给出 `<level> <req> <side> <zone> <reqRace> <reqClass> <dungeon>|<choices>|<items>|<name>` |
| `Polestar_QuestDB/Quests.lua` & `Npcs.lua` | 全量 1.60.1 任务链 & NPC 坐标 | 任务 `minLevel`、前置链 `pre`/`preAll`、互斥 `excl`、起始 NPC `start`、交付 NPC `finish`；NPC 在各 `uiMapID` 下的 `(x, y, radius)` 聚集坐标（用于「带我去接任务」导航） |
| `Polestar_zhCN/Names.lua` | **23,665** 物品名 / **9,052** NPC 名 / **4,758** 任务名 | 100% 标准国服/无限服中文名查表（编译期嵌入所需子集，零英文残留） |
| `DungeonsForeverProf/Core/Data/Data_ProfRecipes.lua` | **172 条** 1.60.1 附魔 + **124 道** 1.60.1 烹饪食谱 | 覆盖 10 个真实附魔部位（护腕 35、武器 24、手套 24、胸甲 19、披风 19、双手 16、盾牌 13、靴子 11、**项链 5**、**副手 3**）；**必须过滤 `ns.ProfEnchantNIP` 与 `ns.ProfRecipeNIP` 标记为「未实装到游戏里」的条目** |
| `Polestar_Guides/Guides.lua` | `forever/professions/camping` & `forever/miscellaneous/cozy-sleeping-bag` | 无限服专属露营/睡袋/帐篷/营火/10 种专业营地设施的精确 ItemID、SpellID、蓝图 ID 与 40+ `露营基础` 任务（`96047`–`98286`）步骤与坐标 |

### 3.2 离线编译管线（3 个确定性构建脚本）

```mermaid
flowchart LR
    A["Polestar_ItemDB\nItems.lua + Forever.lua"] --> B1["tools/build_gear_db.py"]
    C["Polestar_QuestDB\nQuests.lua + Npcs.lua"] --> B1
    D["Polestar_zhCN\nNames.lua"] --> B1
    D --> B2["tools/build_enchant_food_db.lua"]
    E["DungeonsForeverProf\nData_ProfRecipes.lua"] --> B2
    F["Polestar_Guides\nGuides.lua (Camping/Bag)"] --> B3["tools/build_camp_db.lua"]
    C --> B3

    B1 --> O1["GearForge/Data/Items.lua\nQuestUpgrades.lua\nMilestones.lua\nNpcCoords.lua"]
    B2 --> O2["GearForge/Data/Enchants.lua\nConsumables.lua"]
    B3 --> O3["GearForge/Data/CampBuffs.lua"]
```

1. **`tools/build_gear_db.py`（核心装备与任务奖励编译器）**
   - 合并 `Items.lua` + `Forever.lua`（Forever 覆写优先），输出统一结构化装备池：
     - **任务奖励装备池**：覆盖 `RegisterLeveling` 中全部 1,118 条任务奖励装备及其前置链首任务（通过 `Quests.lua` 递归解析最早未完成前置任务和起始 NPC `uiMapID, x, y`）。
     - **AH 装绑（BOE）精选池**：基于装备属性密度、品质（绿/蓝/紫）、可交易性（剔除 `quest`/`bop`/`uniq` 绑定任务装与白灰装），按「装备部位 × 护甲/武器子类 × 等级段」预生成紧凑索引，控制总运行时内存 < 3 MB。
     - **里程碑任务神装表 (`Milestones.lua`)**：在自动解析任务奖励的基础上叠加人工校准的高价值里程碑元数据（如职业核心武器、跨级耐用年限 `keepUntilLevel`、单人可完成 vs 需 5 人副本标签、简要一句话理由）。
   - 同时把引用到的物品/任务/NPC 中文名打包进对应数据表，**避免在运行时再加载 23,665 条全量词典**。

2. **`tools/build_enchant_food_db.lua`（附魔与烹饪/消耗品编译器）**
   - 读取 `Data_ProfRecipes.lua`，首先强制剔除 `ProfEnchantNIP` 和 `ProfRecipeNIP` 中标记为「未实装到游戏里」的条目；
   - 解析每条附魔的 `slot`（10 部位）、`enchantSpellID`、`enchantID`（客户端 `itemLink` 字段 2 匹配键）、属性增量、需求技能等级、材料清单 `{itemID, count}` 以及适用档次 `tier`（`1=练级平价`、`2=中阶长寿`、`3=满级毕业`）；
   - 解析 124 道烹饪食谱的成品 `itemID`、需求等级 `reqLevel`、Buff 属性（耐力/精神/敏捷/力量/法伤/回蓝/抗性）、`buffSpellID`、配方来源与材料表，并补充常用战斗药剂/磨刀石/法力油轻量表。

3. **`tools/build_camp_db.lua`（无限服露营/睡袋/营火编译器）**
   - 提取 `cozy-sleeping-bag` 任务链的完整步骤坐标与任务 ID（西部荒野 `1436` 起步 → 跨大陆交付，顺带标注 12 格 `221498` 老旧工具箱）；
   - 提取 `279981` 基础 / `279961` 中级（蓝图 `273087`）/ `279974` 高级（蓝图 `273101`）营火工具包、`279978` 营地帐篷、`288185` 冒险者帐篷、营地 Buff `spell:1229741`，以及 10 种专业营地设施与对应 `露营基础` 任务起点 NPC 坐标。

### 3.3 紧凑运行时 Schema 示例

```lua
-- GearForge/Data/Items.lua (编译产物示意)
-- [itemID] = { inv, ilvl, req, q, cls, sub, stats = { str=, agi=, sta=, int=, spi=, ap=, sp=, heal=, hit=, crit=, mpr=, armor=, dmin=, dmax=, spd= }, classMask=, boe=true/false, name="" }
ns.Items[6975] = {
    inv = 17, ilvl = 40, req = 0, q = 3, cls = 2, sub = 1, classMask = 1, boe = false,
    name = "旋风之斧",
    stats = { str = 16, sta = 15, dmin = 102, dmax = 154, spd = 3600 },
}

-- GearForge/Data/QuestUpgrades.lua
-- [questID] = { name="", lvl=40, req=30, side=3, zone=1413, reqClass=1, dungeon=false, startNpc=6251, mapID=1413, x=80.6, y=32.1, pre={1718}, rewards={6975,6976,6977}, milestone={ keepUntil=48, note="战士30级职业核心武器，足够用到48+级" } }

-- GearForge/Data/Enchants.lua
-- [enchantID] = { spellID=..., slot="CHEST", tier=1, reqSkill=135, name="附魔胸甲 - 强效生命", stats={ hp=50 }, mats={ {11134, 3} } }
```

---

## 4. 五大核心引擎设计

### 4.1 职业 × 专精属性评分引擎 (`Engine/StatScorer.lua`)

#### 自动专精识别与手动切换
- 读取玩家职业 `UnitClass("player")` 与三大天赋树点数 `GetTalentTabInfo(1..3)` 自动推断默认专精（低级未点天赋时按职业默认高效练级专精兜底，如战士→武器战、法师→冰法、猎人→兽王、牧师→暗影、萨满→增强、德鲁伊→野性猫、圣骑→惩戒、盗贼→战斗、术士→痛苦）；
- 主面板右上角提供专精切换胶囊（如 `武器战`），切换后 50ms 内重算全身 16 槽与推荐列表。

#### 全 9 职业核心专精权重基线（示意，可在 `Data/Weights.lua` 集中微调）

| 职业 / 专精 | 核心主属性与武器权重倾向 | 护甲门槛守卫 |
| --- | --- | --- |
| **战士（武器 / 狂暴 / 防护）** | 武器：2H DPS(×7.5) + 慢速奖励 + 力量(2.2) + 攻强(1.0) + 暴击(22) + 命中(26) + 耐力(1.1)；防护：耐力(2.4) + 护甲/防御 + 力量(1.2) | `<40` 级仅限锁甲及以下；`>=40` 级优先板甲 |
| **圣骑士（惩戒 / 防护 / 神圣）** | 惩戒：2H DPS(×7.0) + 力量(2.0) + 暴击(20) + 耐力(1.1) + 智力(0.8)；神圣：治疗(1.8) + 智力(1.6) + 5回(2.8) + 精神(1.0) | `<40` 级锁甲；`>=40` 级板甲（神圣允许高分跨甲布/皮/锁） |
| **猎人（兽王 / 射击）** | 远程 DPS(×8.0) + 敏捷(2.5) + 攻强(1.0) + 暴击(24) + 命中(24) + 耐力(0.9) + 智力(0.6) | `<40` 级皮甲；`>=40` 级锁甲 |
| **盗贼（战斗 / 刺杀）** | 主手 DPS(×7.5) + 慢速主手奖励 + 敏捷(2.3) + 力量(1.1) + 攻强(1.0) + 命中(28) + 暴击(22) + 耐力(0.9) | 仅限皮甲 |
| **法师（冰霜 / 火焰）** | 法伤(2.0) + 智力(1.6) + 法爆(22) + 法术命中(24) + 耐力(1.0) + 精神(0.7) | 仅限布甲 |
| **术士（痛苦 / 恶魔）** | 法伤(2.0) + 耐力(1.4) + 智力(1.3) + 法术命中(22) + 法爆(18) + 精神(0.5) | 仅限布甲 |
| **牧师（暗影 / 神圣）** | 暗影：法伤(1.9) + 精神(1.3) + 智力(1.3) + 耐力(1.0) + 魔杖 DPS(×4.5)；神圣：治疗(1.9) + 精神(1.6) + 5回(2.8) + 智力(1.5) | 仅限布甲 |
| **萨满（增强 / 元素 / 恢复）** | 增强：武器 DPS(×7.0) + 力量(2.0) + 敏捷(1.5) + 攻强(1.0) + 耐力(1.1) + 智力(0.7)；元素：法伤(2.0) + 智力(1.5)；恢复：治疗(1.9) + 5回(2.8) | `<40` 级皮甲；`>=40` 级锁甲（法系允许跨甲） |
| **德鲁伊（野性猫 / 熊 / 平衡 / 恢复）** | 猫：力量(2.1) + 敏捷(2.2) + 攻强(1.0) + 暴击(20) + 耐力(1.0)（变形不吃武器白字 DPS，仅算绿字/野性攻强）；熊：耐力(2.6) + 护甲(0.18) + 敏捷(1.6) | 仅限皮甲（平衡/恢复可跨布甲） |

#### 槽位对比与防误判规则
- **双手武器 vs 主副手组合**：永远比较 `Score(2H)` 与 `Score(MH) + Score(OH)` 的总分差；绝不拿一把双手武器只对比当前单手主手导致虚高。
- **双槽部位（戒指 11/12、饰品 13/14）**：候选物品只与当前两个槽中**分数较低的那个槽**对比，且校验 `uniq1` 唯一属性防止推荐已佩戴的同名唯一装。
- **动态属性读取兜底**：对于玩家身上带有随机附魔后缀（如「野熊之…」「雄鹰之…」）的绿装，因静态 `Items.lua` 无随机词缀，运行时直接调用 `C_Item.GetItemStats(itemLink)` 读取真实穿戴属性再喂给 `StatScorer` 打分，保证 100% 精准。
- **任务神装里程碑加权**：对满足 `playerLevel >= quest.req` 且 `!IsQuestFlaggedCompleted(questID)` 且符合阵营/种族/职业条件的任务奖励，若评分提升 `>= +15%`，按 `GainPct × (1 + MilestoneBonus)` 排序，并将「单人可完成」优先于「需 5 人副本」。

---

### 4.2 拍卖行装绑（BOE）智能漏斗与扫价引擎 (`Engine/AHUpgradeScanner.lua`)

WoW: Forever 拍卖行接口遵循现代 `C_AuctionHouse` 限流机制，全量遍历数千件装绑既慢又容易触发限流。`GearForge` 采用**三级漏斗架构**：

```mermaid
flowchart TD
    S1["1. 静态候选漏斗 (本地 5ms 内)\n按职业/护甲/等级 L-4..L 筛选\n仅保留相对当前穿戴提升 12% 以上且无近期免费任务替代的 BOE\n压缩为 Top 15~25 件精准候选"] --> S2{"2. 零等待价格源?\nAuctionator / TSM / 12h 本地缓存"}
    S2 -- "命中" --> S4["3. 钱包预算与性价比评分\n过滤超过钱包 40% 的高价装绑\n按 GainPct / log10(Gold+2) 输出 S/A/B 排行"]
    S2 -- "未命中/过期" --> S3["打开拍卖行后点击\n「一键扫描当前等级段精选装绑」\n走 C_AuctionHouse 限流队列逐件查最低一口价"]
    S3 --> S4
```

- **智能防坑规则（避免花冤枉钱）**：
  1. **任务神装防冲突**：若某部位在当前等级或未来 2 级内存在高分免费单人任务奖励（如 30 级战士双手武器有旋风之斧），自动降低该部位 AH 装绑推荐权重并给出提示“该部位可免费拿任务神装，无需破费”。
  2. **预算守卫（Wallet Budget Guard）**：实时读取 `GetMoney()`，提供三档预算策略：保守（单件 `<= 20%` 钱包）、默认平衡（`<= 40%` 钱包）、豪爽（`<= 80%` 钱包）。
  3. **随机后缀绿装处理**：如「野熊之锁甲护手」这类带随机后缀的 BOE，按 `itemID` 扫描拍卖行时解析同底材最低价，并在拍卖行伴随面板中一键跳转至对应搜索页，由玩家一眼核对词缀后一键购买。

---

### 4.3 全部位附魔体检引擎 (`Engine/EnchantAdvisor.lua`)

- **真实附魔识别**：通过 `string.match(itemLink, "item:%d+:(%d*)")` 提取每个装备槽当前的 `enchantID`（0 或空即表示无附魔）。
- **10 槽全覆盖（含无限服独占槽位）**：
  - 经典 8 槽：武器（单手）、双手武器、盾牌、胸甲、护腕、披风、手套、靴子；
  - **无限服专属 2 槽**：**项链（Neck）**、**副手物品（Off-hand Held）**（来自 `Data_ProfRecipes.lua` 已核验实装条目，已自动剔除 `ProfEnchantNIP` 未实装条目）。
- **装备生命周期分级推荐矩阵**：

| 装备档次判定 | 典型场景 | 推荐附魔策略 |
| --- | --- | --- |
| **Tier 0：跳过** | 白/灰装、或 `ilvl` 严重落后（预计 2 级内必换） | 提示「建议先换装备，暂不浪费附魔」 |
| **Tier 1：练级平价过渡** | 15–52 级普通绿/蓝装 | 仅推荐平价实用附魔（如靴子初级速度、胸甲生命+35/+50、护腕初级/次级力/耐、披风护甲），单次材料价受钱包 `<= 15%` 限制 |
| **Tier 2：长寿里程碑装备** | 旋风之斧、痛击之刃等 `keepUntil - level >= 8` 的优质蓝装 | 推荐中阶强力附魔（如武器灼热/屠魔/+5 伤害、手套敏捷/力量） |
| **Tier 3：满级预毕业 / 团本紫装** | Lv.58–60 蓝/紫毕业件 | 推荐毕业级附魔（十字军、武器+15敏/+30法伤、无限服项链/副手高阶附魔等） |

- **获取闭环**：若玩家自身已学附魔且技能足够，显示「自己附魔」+ 缺口材料购买按钮；否则生成「找附魔师代工所需材料清单」+ 拍卖行一键采购。

---

### 4.4 烹饪食物 & 战斗消耗品体检 (`Engine/ConsumableAdvisor.lua`)

- **三维状态扫描**：
  1. **当前 Buff 检测**：通过 `C_UnitAuras` 遍历玩家光环，检查是否处于「进食充分（Well Fed）」及职业匹配药剂/武器临时附魔（磨刀石/平衡石/巫师之油）状态；
  2. **库存检测**：统计背包 + 银行（可选）是否持有当前等级段推荐食物与战斗补给；
  3. **自制 vs 直购自动比价**：结合 `PriceEngine` 计算「自己买食材烹饪」与「拍卖行直接买成品」的单份成本，若玩家会烹饪且自己做更便宜，优先显示「自烹省 X 银 · 打开烹饪」，否则显示「AH 直购更划算 · 去拍卖行」。

---

### 4.5 无限服专属：露营 / 睡袋 / 帐篷 / 营火体检 (`Engine/CampAdvisor.lua`)

无限服（WoW: Forever）的露营与睡袋体系为练级与满级带来巨大的双倍经验与 1 小时常驻增益，但任务分散在跨大陆地图中极易遗漏。`CampAdvisor` 提供一站式体检与带路：

| 体检项目 | 精确 ID（已从 Forever 真源核验） | 检测方式 | 缺失时的一键动作 |
| --- | --- | --- | --- |
| **舒适的睡袋**（+双倍经验核心） | Item `211527`（附带 12 格 `221498` 老旧工具箱） | 检查背包/银行 + 任务链完成标记（Lv.14+ 触发，起点西部荒野 `1436`） | 「带我去西部荒野接第一步」→ 逐步导航跨大陆任务链 |
| **帐篷系列** | `279978` 营地帐篷 / `288185` 冒险者帐篷 | 检查背包/银行持有状态 | 导航至对应获取 NPC / 露营基础任务起点 |
| **营火工具包（三阶升级）** | 基础 `279981` → 中级 `279961`（蓝图 `273087`）→ 高级 `279974`（蓝图 `273101`） | 检查背包/银行 & 角色等级门槛 | 提示下一阶蓝图获取来源并导航 |
| **营地增益 Buff（1 小时）** | Spell `1229741`（Camp Benefits） | `C_UnitAuras.GetPlayerAuraBySpellID(1229741)`（脱战时检查） | 已有工具包但缺少 Buff 时轻提醒「可原地生火吃 1 小时营地增益」 |
| **10 种专业营地设施** | 锻造磨刀轮 `279944`、法力井 `279956`、熏香蜡烛 `279962`、营地椅 `279979`、阵营战旗 `279972`、急救包 `279968`、附魔鲁特琴 `279976`、磁石 `279960`、鱼缸 `279967`、补给机器人 `279950` | 仅筛选匹配玩家当前已学专业的设施，检查背包与 `露营基础` 任务（`96047`–`98286`）状态 | 一键导航至对应露营任务起始 NPC |

---

## 5. 视觉规范与「默认待机零打扰」导航协议

### 5.1 黑曜工坊（Obsidian Forge）视觉 Token（与 CraftForge 同源）
- **背景与层次**：暖黑曜石底 `#171412`、炭陶卡片 `#221D19`、次级行 `#1A1613`、内嵌槽 `#0E0C0B`；
- **主强调色**：锻造琥珀铜 `#E08E45` / `#F2AA61`（行动按钮与焦点边框）；
- **路径与导航色**：淬火青玉 `#42D4C4`（世界地图路网线与小地图导引点，与任务黄/采集橙彻底区分）；
- **状态识别特征**：卡片左侧 **3px 竖向熔炉状态光条**（任务神装翡翠绿 `#58C98F` / AH 性价比琥珀 `#E08E45` / 露营缺口青玉 `#42D4C4`），严禁使用任何 Polestar 藏青底色或圆形徽章弹窗；
- **零豆腐块规则（Zero-Tofu）**：所有 UI 图标、箭头、关闭按钮、折叠三角均采用 `Theme.lua` 矢量 `Line` 绘制，严禁在 Lua 字符串中出现 `− ▾ ▶ ✓ ★ » → – ○ ●` 等中文字体缺字字符。

### 5.2 显式 Opt-In 导航状态机（杜绝无故弹箭头）

```mermaid
stateDiagram-v2
    [*] --> Idle: 默认登录 / 重载 (navActive = false)
    Idle: 待机零打扰\n无浮动箭头 / 无地图画线\n仅在野外脱战时浮现克制的 1~2 行「待机轻提示条」
    Idle --> Navigating: 用户点击轻提示「去获取」\n或主面板「带我去接任务 / 去拍卖行」\n或顶部「开启导航」
    Navigating: 导航激活 (navActive = true)\n开启青玉色浮动箭头 + 地图路网线 + 拍卖行伴随条
    Navigating --> Idle: 点击箭头「×」 / 输入 /gf stop\n或已到达目标/完成购买与接取
```

### 5.3 与 CraftForge 的底层模块复用矩阵

开发阶段可直接移植并独立命名空间（`GearForge`）复用 `/Users/tigerio/Workspaces/wowaddons/CraftForge/CraftForge/` 中已经过 1,126 条单测与实机验证的成熟组件：

| 目标模块 | 复用源（CraftForge） | 改造要点 |
| --- | --- | --- |
| `Core/Compat.lua` | `CraftForge/Core/Compat.lua` | 直接复用 `16001` 兼容层：`UnitGUID` 存档键、`issecretvalue` 保护、背包/银行计数、`C_Map` 安全封装 |
| `Core/Theme.lua` | `CraftForge/Core/Theme.lua` | 直接复用黑曜工坊配色、3px 左光条、Zero-Tofu 矢量字形池、4px 顺滑滚动条 |
| `Engine/PriceEngine.lua` | `CraftForge/Engine/PriceEngine.lua` | 复用 Auctionator / TSM / 原生 `C_AuctionHouse`（含 `SendSearchQuery` + `SendBrowseQuery`）混合读价引擎，新增装绑非堆叠物品（`ITEM_SEARCH_RESULTS_UPDATED`）扫价分支 |
| `Nav/NavBridge.lua`、`Arrow.lua`、`MapOverlay.lua`、`MinimapOverlay.lua` | `CraftForge/Nav/*` | 直接复用 `Polestar_Nav` 路网桥接 + 直线降级 + 箭头 `×` 停止按钮 + `navActive` 严格门控 |

---

## 6. 目标仓库结构与三阶段开发路线图

### 6.1 目标工程目录结构

```text
/Users/tigerio/Workspaces/wowaddons/GearForge/
├── CLAUDE.md                        # 新会话开发守则、无限服 16001 避坑指南与验收门禁
├── README.md                        # 项目总览与快速入口
├── docs/
│   ├── ARCHITECTURE_AND_DATA_PLAN.md # 本架构与数据规划文档
│   ├── USER_MANUAL.md               # （Phase 3 生成）完整操作手册（与代码 100% 校验对齐）
│   └── assets/
│       └── gearforge_ui_prototype.png
├── tools/
│   ├── build_gear_db.py             # 编译 Items / QuestUpgrades / Milestones / NpcCoords
│   ├── build_enchant_food_db.lua    # 编译 Enchants（剔除 NIP）& Consumables
│   ├── build_camp_db.lua            # 编译无限服露营/睡袋/帐篷/营火/10 设施
│   ├── verify.sh                    # 7 项离线硬门禁（TOC/LuaJIT/Zero-Tofu/D-01/品牌/单测/UI冒烟）
│   └── deploy.sh                    # 自动校验 + 备份 + rsync 同步至 _forever_/Interface/AddOns/GearForge
├── tests/
│   ├── run_tests.lua                # 全引擎 LuaJIT 自动化单元测试
│   └── smoke_ui.lua                 # 全 UI / 待机条 / 拍卖行伴随条 / 导航冒烟测试
└── GearForge/                       # 最终部署进 _forever_/Interface/AddOns/ 的插件本体
    ├── GearForge.toc
    ├── Core/        (Init.lua, Compat.lua, Theme.lua)
    ├── Data/        (Weights.lua, Items.lua, QuestUpgrades.lua, Milestones.lua, NpcCoords.lua, Enchants.lua, Consumables.lua, CampBuffs.lua)
    ├── Engine/      (GearInspector.lua, StatScorer.lua, QuestUpgradeEngine.lua, PriceEngine.lua, AHUpgradeScanner.lua, EnchantAdvisor.lua, ConsumableAdvisor.lua, CampAdvisor.lua, UpgradeAggregator.lua)
    ├── Nav/         (NavBridge.lua, Arrow.lua, MapOverlay.lua, MinimapOverlay.lua)
    └── UI/          (MainWindow.lua, HintBanner.lua, AHCompanion.lua, MinimapButton.lua)
```

### 6.2 分阶段实施路线图

- **Phase 1 — 数据基座 + 装备/任务神装 + 无限服露营睡袋 + 导航闭环（MVP）**
  - 完成 3 个离线编译脚本，生成完整 `Data/*.lua` 并写入数据完整性断言；
  - 移植 `Compat.lua`、`Theme.lua`、`Nav/*`（严格 `navActive = false` 默认待机）；
  - 实现 `GearInspector` + `StatScorer` + `QuestUpgradeEngine`（支持 39 级旋风之斧等里程碑任务链起点导航）+ `CampAdvisor`（舒适的睡袋、帐篷、三阶营火与 10 种专业设施）；
  - 实现黑曜工坊主窗体 `MainWindow.lua`（4 Tab 框架）、克制的 `HintBanner.lua`（待机轻提示条）与小地图图标；
  - 建立 `verify.sh` + `deploy.sh` + 首批核心单测与 UI 冒烟测试，实机验收闭环。

- **Phase 2 — AH 装绑智能漏斗扫价 + 全部位 10 槽附魔体检**
  - 实现 `PriceEngine` + `AHUpgradeScanner`（Top 15–25 精选装绑三级漏斗、Auctionator/TSM 瞬读 + 原生 AH 限流扫描、钱包预算守卫、与免费任务神装自动避让）；
  - 实现 `AHCompanion.lua`（在拍卖行打开时侧边停靠展示装绑性价比排行与一键搜索跳转）；
  - 实现 `EnchantAdvisor`（解析 16 槽 `enchantID`、支持无限服项链/副手共 10 槽、Tier 0–3 分级推荐与材料缺口采购）。

- **Phase 3 — 烹饪食物 & 战斗消耗品比价 + 打磨与全维验收**
  - 实现 `ConsumableAdvisor`（进食/药剂 Buff 与背包存货检测、自烹 vs AH 直购自动比价）；
  - 完善斜杠命令集（`/gf`, `/gf scan`, `/gf camp`, `/gf stop`, `/gf nav`, `/gf budget`, `/gf spec`）与 `docs/USER_MANUAL.md` 手册代码一致性审计；
  - 完成 5 维度全量验收与实机压测。

---

## 7. 离线质量与安全门禁（每次部署前强制执行）

1. **TOC 完整引用校验**：`GearForge.toc` 中所有文件 100% 存在且顺序正确；
2. **LuaJIT 5.1 字节码校验**：所有 `.lua` 文件 `luajit -bl` 零语法错误；
3. **Zero-Tofu 审计**：全库 Lua 代码零 `− ▾ ▶ ✓ ★ » → – ○ ●` 缺字字符；
4. **D-01 布局锚点冲突审计**：杜绝换行文本同时混用相对 `TOPLEFT` 与硬编码纵坐标 `TOPRIGHT`；
5. **品牌独立性审计**：确保黑曜工坊色值（`#171412` / `#E08E45` / `#42D4C4`）且无任何旧插件残留引用；
6. **数据真源校验**：验证 `6975`（旋风之斧）、`211527`（舒适的睡袋）、无限服项链/副手附魔存在且 `ProfEnchantNIP` 未实装条目数为 0；
7. **全量自动化单元测试 + UI 冒烟测试**：覆盖 9 职业评分、2H vs 双持、钱包预算裁剪、AH 扫价状态机、10 槽附魔分级、露营体检、默认待机 `navActive=false` 静默保证。
