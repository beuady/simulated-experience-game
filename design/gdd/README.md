# 《早点》产品设计文档索引

本目录维护《早点》的核心产品与玩法设计文档。阅读与实现以 **`current`** 状态文档为准；历史版本保留在 `archive/` 中供追溯决策脉络。

---

## 当前有效文档（`current`）

| 文档 | 状态 | 版本 | 最后更新 | 一句话说明 |
|---|---|---|---|---|
| [`game-concept.md`](./game-concept.md) | `current` | 概念基线 | 2026-12-13 | 游戏定位、核心幻想、四大设计支柱与视觉锚点「六点钟的光」。 |
| [`zaodian-v2.2-packaging-addendum.md`](./zaodian-v2.2-packaging-addendum.md) | `current` | v2.2 | 2026-12-14 | 蒸笼打包区（不限格数、蒸好即移出）、队首扫描整单出餐、收摊浪费与回收口径。 |
| [`zaodian-v3-levels-spec.md`](./zaodian-v3-levels-spec.md) | `current` | v3.0 | 2026-12-14 | 线性 6 关「老街这一月」闯关模式、30% 金钱结转 + 生料继承（封顶 10 蛋/10 肉）、3 印章评价与 M1/M2 拆期。 |
| [`zaodian-v4-core-loop.md`](./zaodian-v4-core-loop.md) | `superseded`（被 v5 重想替代） | v4.2 | 2027-01-02 | 核心循环重构：7 天单局、做餐参与（烤炉+铁板火候+备餐台）、固定售价+备料方案卡、城市打拼愿望清单取代房租、四条阻碍（街角竞争/现场压力/现金见底/愿望过期）、3 街坊预留承诺。 |
| [`zaodian-v5-reimagined.md`](./zaodian-v5-reimagined.md) | `draft`（待确认） | v5.1 | 2027-01-02 | 全新重想《早点：晨光推车》（肠粉题材）：5 街角城市晨图、三站做肠粉（抽屉蒸炉火候+刮板卷切淋酱+纸盒盖章）、套餐卡替代定价备货、有缘人小剧场+手账、城市心愿取代房租、连锁肠粉店阻碍。 |

---

## 归档历史文档（`superseded`）

| 文档 | 状态 | 版本 | 最后更新 | 一句话说明 |
|---|---|---|---|---|
| [`archive/zaodian-gameplay-v2.md`](./archive/zaodian-gameplay-v2.md) | `superseded` | v2.0 | 2026-12-14 | v2.0 玩法方向探索与「承诺与读街（方向 B）」方案定调。 |
| [`archive/zaodian-v2-spec.md`](./archive/zaodian-v2-spec.md) | `superseded` | v2.0 | 2026-12-14 | v2.0 实现规格：5 品项、8 事件、4 街坊、3 每日承诺与 5 结局数据模型。 |
| [`archive/zaodian-v2.1-spec.md`](./archive/zaodian-v2.1-spec.md) | `superseded` | v2.1 | 2026-12-14 | v2.1 设计增补：三轨承诺补偿、夜班护士小陈口头承诺与每日主推 2 品项。 |
| [`archive/zaodian-v2.2-spec.md`](./archive/zaodian-v2.2-spec.md) | `superseded` | v2.2 | 2026-12-14 | v2.2 初版规格：固定店名「早点」与 3 格蒸笼（现成占格版，已被打包区增补替代）。 |
| [`archive/zaodian-v2.2-delta.md`](./archive/zaodian-v2.2-delta.md) | `superseded` | v2.2 | 2026-12-14 | v2.2 排期调整（M-E → M-C → M-D）与无主推阶段的 6 个解耦 hook 约定。 |

---

## 其他设计入口

| 文档 | 用途 |
|---|---|
| [`design/game-brief.md`](../game-brief.md) | 游戏简介、当前版本控制说明与核心特性速览。 |
| [`design/ux/zaodian-ui-hud.md`](../ux/zaodian-ui-hud.md) | Godot 4.7 UI/HUD 架构、Theme、字体与 1280×720 / 844×390 横屏适配规范。 |
| [`design/registry/entities.yaml`](../registry/entities.yaml) | 游戏实体、品项、街坊与关键标识的统一注册表。 |
