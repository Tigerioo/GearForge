# GearForge · 战备工坊

面向 **魔兽世界无限服（WoW: Forever `1.60.1` / `Interface: 16001` / `zhCN`）** 的全维角色提升体检与获取导航插件。

`GearForge` 是专业冲级插件 **CraftForge（匠途工坊）** 的**独立姊妹插件**：两者代码完全解耦、独立加载，共享同一套原创 **Obsidian Forge（黑曜工坊）** 视觉风格与「**默认待机零打扰**」交互契约。

![GearForge 黑曜工坊 UI 原型](./docs/assets/gearforge_ui_prototype.png)

---

## 核心四大体检维度

1. **全身 16 槽装备升级（任务神装 + AH 装绑）**：按角色职业/专精权重自动对比当前穿戴装备、当前等级可接任务奖励（自动置顶如 30 级战士【旋风之斧】、玛拉顿【痛击之刃】等必拿里程碑神装）以及拍卖行装绑（BOE）实时性价比。
2. **全部位附魔体检（含无限服项链/副手共 10 槽）**：解析装备 `enchantID`，按装备档次（过渡绿装 / 长寿蓝装 / 满级毕业）分级推荐高性价比附魔，不劝低级绿装贴天价附魔。
3. **烹饪食物 & 战斗消耗品体检**：检测进食 Buff、药剂/磨刀石状态与背包库存，自动对比「自己烹饪」与「拍卖行直购」成本。
4. **无限服专属：露营 / 睡袋 / 帐篷 / 营火增益**：一键体检【舒适的睡袋（#211527）】、营地/冒险者帐篷、三阶营火工具包与蓝图、1 小时营地 Buff 以及角色对应专业的 10 种营地设施，点击直接导航至任务起点。

---

## 项目文档索引

- **完整架构与数据规划**：[`docs/ARCHITECTURE_AND_DATA_PLAN.md`](./docs/ARCHITECTURE_AND_DATA_PLAN.md)
- **AI/开发者新会话交接规范与避坑守则**：[`CLAUDE.md`](./CLAUDE.md)
- **黑曜工坊 UI 原型图**：[`docs/assets/gearforge_ui_prototype.png`](./docs/assets/gearforge_ui_prototype.png)

---

## 分阶段开发路线图

- **Phase 1（MVP）**：3 条无限服 1.60.1 离线数据构建脚本 + 9 职业属性评分引擎 + 任务神装与里程碑导航 + 无限服露营/睡袋/营火体检 + 黑曜工坊主窗体 & 待机轻提示条 + 离线验证门禁。
- **Phase 2**：AH 装绑三级智能漏斗扫价（Auctionator/TSM 瞬读 + 原生限流扫描）+ 拍卖行伴随购买条 + 全 10 槽分级附魔体检。
- **Phase 3**：烹饪食物与战斗消耗品自制/直购比价 + 完整操作手册与全维实机验收。

---

## 开启新会话继续开发

将本目录（`/Users/tigerio/Workspaces/wowaddons/GearForge`）设为活跃工作区后，直接对 AI 说：

> “请阅读 `CLAUDE.md` 和 `docs/ARCHITECTURE_AND_DATA_PLAN.md`，按规划开始实施 **Phase 1**。”
