# CLAUDE.md — GearForge（战备工坊）工程规范与新会话交接指南

> 本文件为 `GearForge` 仓库的最高优先级开发上下文。任何新会话在编写代码前，**必须先通读本文件与 [`docs/ARCHITECTURE_AND_DATA_PLAN.md`](./docs/ARCHITECTURE_AND_DATA_PLAN.md)**。

---

## 1. 目标运行环境与无限服（WoW: Forever `16001`）硬性避坑守则

- **目标客户端**：WoW: Forever `1.60.1`，`.toc` 必须声明 `## Interface: 16001`，本地部署目标为：
  `/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns/GearForge`
- **语言**：`zhCN`（界面文本、物品名、任务名、NPC 名 100% 中文）。
- **已验证 16001 客户端怪癖（务必遵守）**：
  1. **`GetRealmName()` 返回空字符串 `""`**：`GearForgeDB` 的分角色键 **必须使用 `UnitGUID("player")`**，严禁依赖 `Name-Realm` 拼接。
  2. **战斗机密值（`issecretvalue`）**：所有单位光环/状态读取必须经过 `Compat.Readable` 防护，避免在战斗或副本中触发 taint / secret value 报错。
  3. **现代拍卖行接口限流**：优先零等待读取 `Auctionator.API.v1.GetAuctionPriceByItemID` / `TSM_API.GetCustomPriceValue`；兜底走原生 `C_AuctionHouse.SendSearchQuery` + `SendBrowseQuery`，监听 `COMMODITY_SEARCH_RESULTS_UPDATED`、`ITEM_SEARCH_RESULTS_UPDATED`、`AUCTION_HOUSE_BROWSE_RESULTS_UPDATED`、`AUCTION_HOUSE_THROTTLED_SYSTEM_READY`，绝不无节制连发。
  4. **随机后缀绿装真实属性**：静态 `Items.lua` 不含“野熊之/雄鹰之”随机词缀；评估玩家**已穿戴装备**时，必须优先用 `C_Item.GetItemStats(itemLink)` 读取真实属性，再与静态数据库中的任务/装绑候选统一打分。
  5. **SavedVariables / 命令独立**：`## SavedVariables: GearForgeDB`，斜杠命令 `/gf` 与 `/gearforge`，绝不与姊妹插件 `CraftForge`（`CraftForgeDB` / `/cf`）冲突。

---

## 2. 设计契约（不可违背的用户红线）

### 2.1 原创黑曜工坊（Obsidian Forge）视觉系统
- **严禁抄袭 Polestar UI**（禁用藏青底、香槟金边框、居中圆形徽章弹窗）。
- 完整复用与 `CraftForge` 一致的黑曜工坊视觉 Token：
  - 底面 `#171412`（`bg`）、卡片 `#221D19`（`bgCard`）、次级行 `#1A1613`（`bgSubCard`）、内嵌槽 `#0E0C0B`（`bgInset`）
  - 锻造琥珀铜 `#E08E45`（`amber`）/ `#F2AA61`（`amberBright`）
  - 淬火青玉导航线 `#42D4C4`（`navRoute`）/ 深青描边 `#092524`
  - 卡片左侧 **3px 竖向熔炉状态光条**（`AddLeftAccentBar`）
- **Zero-Tofu 零豆腐块铁律**：严禁在任何 `.lua` 代码字符串中写入国服中文字体缺字字符：`− ▾ ▶ ✓ ★ » → – ○ ●`（全部用 `Theme.lua` 的矢量 `Line` 绘制）。
- **D-01 布局锚点铁律**：严禁对同一自动换行 `FontString`/框架同时设置相对 `TOPLEFT(..., "BOTTOMLEFT", ...)` 与硬编码负 Y 值的 `TOPRIGHT(..., y <= -20)`。

### 2.2 「默认待机零打扰」导航协议（Opt-In `navActive`）
- **默认 `charDB.navActive = false`**：登录或 `/reload` 后，**绝不**自动弹出浮动箭头、**绝不**在世界地图或小地图画引导线。
- 待机状态下仅允许在**野外/主城且脱战**时显示克制的 **待机轻提示条（`GearForgeHintBanner`）**（最多 2 行高价值提升，支持单次 `×` 关闭）。
- 只有用户显式点击某项提升的「带我去获取 / 去拍卖行」或顶部「开启导航」时才设置 `navActive = true`；点击浮动箭头上的 `×` 或执行 `/gf stop` 立即静默关闭一切导航元素。

---

## 3. 本机真源路径与姊妹仓库参考（严格只读）

### 3.1 WoW: Forever 1.60.1 本地只读真源
目录：`/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns/`

| 文件 | 用途与注意事项 |
| --- | --- |
| `Polestar_ItemDB/Items.lua` | 9,483 条 Classic 基础装备属性 |
| `Polestar_ItemDB/Forever.lua` | 5,652 条 1.60.1 装备覆写 + 1,871 条来源 + 1,118 条任务奖励 + 46 区域 |
| `Polestar_QuestDB/Quests.lua` & `Npcs.lua` | 任务前置链、接交 NPC 与坐标聚集点 |
| `Polestar_zhCN/Names.lua` | 物品 / NPC / 任务标准 zhCN 中文名 |
| `DungeonsForeverProf/Core/Data/Data_ProfRecipes.lua` | 172 条 1.60.1 附魔（含项链/副手共 10 槽）+ 124 道烹饪食谱。**编译时必须剔除 `ProfEnchantNIP` 与 `ProfRecipeNIP` 标记的未实装条目！** |
| `Polestar_Guides/Guides.lua` | `forever/professions/camping` 与 `forever/miscellaneous/cozy-sleeping-bag` 露营/睡袋/营火/10 种设施真源 |

> **注意**：上述外部插件目录**严禁修改**，只作离线构建脚本的只读输入。

### 3.2 姊妹插件 `CraftForge` 可直接借鉴/移植的成熟模块
路径：`/Users/tigerio/Workspaces/wowaddons/CraftForge/`

- `CraftForge/Core/Compat.lua` — 无限服 `16001` 兼容层（可直接移植并改为 `GearForge` 命名空间）
- `CraftForge/Core/Theme.lua` — 黑曜工坊视觉系统、矢量字形池、4px 顺滑滚动条
- `CraftForge/Engine/PriceEngine.lua` — Auctionator / TSM / 原生 `C_AuctionHouse` 混合扫价引擎
- `CraftForge/Nav/NavBridge.lua`, `Arrow.lua`, `MapOverlay.lua`, `MinimapOverlay.lua` — 路网桥接、带 `×` 停止按钮的箭头与青玉色路径绘制
- `tools/verify.sh` & `tools/deploy.sh` — 离线门禁与安全备份部署脚本模板

---

## 4. 开发与部署硬性工作流

1. **先编译数据，再写引擎，最后写 UI**：确保每个 `tools/build_*.py|.lua` 幂等可重复执行。
2. **禁止在未通过校验前部署**：每次部署必须执行 `bash tools/deploy.sh`（内部先跑 `bash tools/verify.sh`，包含 TOC 检查、LuaJIT 5.1 字节码校验、Zero-Tofu 审计、D-01 审计、品牌审计、数据完整性断言、全量单测 `tests/run_tests.lua` 和 UI 冒烟测试 `tests/smoke_ui.lua`）。
3. **安全边界**：
   - `deploy.sh` **只能**备份并同步到 `/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns/GearForge`；
   - **严禁**修改 `_forever_/WTF/`、**严禁**修改 `CraftForge` 或任何其他插件目录；
   - 未经用户明确指令，**严禁** `git push`。
