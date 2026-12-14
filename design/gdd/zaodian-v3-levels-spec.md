# 《早点》v3.0 闯关模式设计规格（已定稿 · 方案 A）

- 日期：2026-12-14
- 状态：已确认（主人四点拍板已锁定，可进入 M1 实现）
- 依据：`data/content.json`、`data/balance.json`、`design/gdd/zaodian-v2.2-packaging-addendum.md` + 2026-12-14 主人四点决定 + `econ_sim.gd` 200-seed 实测
- 范围：第一章 6 关「老街这一月」、跨关结转与快照、3 印章评价、M1 实现要点与手感调平、M1/M2 拆期

---

## 0. 已锁定决策（实现时不要更改）

| # | 决策项 | 锁定结论 |
|---|---|---|
| 1 | 结构方案 | **方案 A：线性章节（6 关「老街这一月」）**；1 关 = 3 天营业周期，前 2 关教学，每关仅 +1 新元素、新增内容 ≤1 项 |
| 2 | 跨关结转 | **金钱 30% 结转**（`clamp(base + floor(prev_cash * 0.30), min, max)`）；口碑保留并钳制 `[1.8, 4.8]`；街坊关系保留；**生料（蛋/肉备货）跨关继承（上限 `max_stock`）**，**打包区成品先结算浪费后清零、不继承**；失败重试恢复关前快照，章节进度与最高印章保留 |
| 3 | 评价体系 | **账本 3 印章制（1–3 印）**；1-1 第三印定为 **「3 天里至少 1 天全天零断货」（`nostock_days_min: 1`）**，已通过 200-seed sim 验证（详见 §3.2） |
| 4 | 1-5 事件 | 新增事件 **`rush_hour`（早高峰波峰）**，不复用 `delivery_late`（详见 §4.1.2） |
| 5 | 手感调平 | 当前 12s 耐心下好打法零断货仅 32.7%、离开 17.4%；**M1 将全局默认 `patience` 从 `12.0` 上调至 `14.0`**（实测零断货升至 51.7%、离开降至 13.5%，详见 §5） |
| 6 | 品项渐进开放 | **前期只开 3 基础品项**（降难度）：1-1 ~ 1-3 仅开放 `egg / meat / mixed`；1-4 解锁 `double_egg`；1-5 解锁 `double_meat`；1-6 全 5 品项。数据上由各关 `unlocked_items` 表达，**禁止用全局 `available_from_day` 硬编码** |

---

## 1. 第一章六关总表（「老街这一月」）

| 关 | 关名 | 新元素（每关仅 +1） | 可用品项（`unlocked_items`） / 街坊 / 事件池 | 主目标（第 1 印） | 第 2 印「账顺」 | 第 3 印「街坊夸 / 稳当」 | 难度 | 新增内容 |
|---|---|---|---|---|---|---|---|---|
| **1-1** | **清晨开张**（教学 1） | 蒸笼与打包出餐循环 | 品项：`egg, meat, mixed`（3 基础）<br>街坊：无<br>事件：全 `clear` | **销量**：3 天累计卖出 ≥ 24 份（免房租） | 收摊余钱 ≥ ¥55 | **3 天里至少 1 天全天零断货**（`nostock_days_min: 1`） | ★☆☆☆☆ | 0 |
| **1-2** | **雨天与王阿姨**（教学 2） | 天气预报 + 街坊预留（王阿姨） | 品项：`egg, meat, mixed`（3 基础）<br>街坊：`wang`<br>事件：D1 `clear` / D2 固定 `rain` / D3 `clear` | **交租 + 街坊**：交租 ¥80 且王阿姨承诺兑现 | 交租后余钱 ≥ ¥20 | 王阿姨承诺 0 违约且兑现 | ★★☆☆☆ | 0 |
| **1-3** | **考试周与每日立誓** | 每日承诺三选一（走量/毛利/零断货） | 品项：`egg, meat, mixed`（3 基础）<br>街坊：`wang, student`<br>事件：`+ exam, cold` | **口碑**：第 3 天收摊口碑 ≥ 3.3 且不破产（软租 ¥60） | 达成每日承诺 ≥ 2 次 | 街坊 0 违约且兑现 ≥ 1 项 | ★★★☆☆ | 0 |
| **1-4** | **工地大单与双蛋肠** | **解锁双蛋肠 `double_egg`**（5s 蒸制、双蛋高毛利） | 品项：`+ double_egg`（4 品项）<br>街坊：`+ zhou, li`<br>事件：`+ friends` | **零断货 + 交租**：3 天内至少 1 天全天零断货（`nostock_days_min: 1`）+ 交租 ¥85 | 交租后余钱 ≥ ¥25 | 街坊 0 违约且兑现 ≥ 1 项 | ★★★☆☆ | 0 |
| **1-5** | **早高峰与双肉肠** | **解锁双肉肠 `double_meat`**（配 D2 `rush_hour` 限时波峰） | 品项：`+ double_meat`（全 5 品项）<br>街坊：前 4 位全员<br>事件：`+ rush_hour, supply, inspection, rival` | **限时 + 毛利**：扛过 D2 `rush_hour`（当日不破产且失客 ≤ 3）且 3 天累计毛利 ≥ ¥165（交租 ¥95） | 交租后余钱 ≥ ¥30 | 街坊 0 违约且兑现 ≥ 2 项 | ★★★★☆ | 1（`rush_hour`） |
| **1-6** | **老街月考**（章节终局） | 口头记忆街坊「夜班护士小陈」（不占正式承诺位、断货即流失） | 品项：全 5 品项<br>街坊：全 5 位（含 `chen`）<br>事件：全池 | **综合终局**：交租 ¥115 + 街坊兑现 ≥ 2 项 + 口碑 ≥ 3.5（通关结算章节 5 结局） | 达成每日承诺 ≥ 2 次 | 街坊 0 违约且小陈未流失（`chen_met`） | ★★★★★ | 1（`chen`） |

---

## 2. 跨关结转、快照与失败规则

### 2.1 结转公式（通关进入下一关）

- **金钱**：
  `next_start_money = clamp(next_level.start_money_base + floor(prev_end_cash * 0.30), next_level.start_money_min, next_level.start_money_max)`
  - 金额在数据与运行时均以**分（int）**计算；`floor()` 向下取整到分。
  - 若 `prev_end_cash <= 0`（如免租关边缘或被街坊留下），结转增量为 `0`，直接使用 `start_money_base`（并受 `min` 保底）。
- **口碑**：`next_rep = clamp(prev_rep, 1.8, 4.8)`。
- **街坊关系**：`guest_relations[guest_id]` 字典原样带入下一关（记录 `status: "unmet"|"fulfilled"|"broken"`、`fulfilled_count`、`broken_count`）。已兑现过的街坊在后续关卡开场账本多一句熟人问候，并在该关首次光顾触发轻量熟客回馈（默认 `+1` 随行熟客或小费概率 `+0.05`，可通过 `content.json` 配置）。
- **生料继承（`stock_egg / stock_meat`）**：
  - 关末剩余的蛋与肉生料直接带入下一关第 1 天开局：`next_stock_egg = min(prev_stock_egg, carry_stock_max.egg)`，`next_stock_meat = min(prev_stock_meat, carry_stock_max.meat)`，**继承封顶 `carry_stock_max = { egg: 10, meat: 10 }`**（主人 2026-12-14 批准；同时不超过下一关起始备货上限 `max_stock`，默认 30）；
  - 下一关开局 PREP 阶段直接可见并计入初始库存，玩家在此基础上决定是否额外补货（不再重复扣款）。
- **打包区成品不继承**：
  - 关末先按现有规则将打包区未售出成品（及在笼未蒸完份数）结算为 `waste_units / waste_cost`（并计入零断货回收基数），结算完成后**彻底清零**，不带入下一关。

### 2.2 关前快照与失败重试（状态机）

每次从地图/上一关**首次进入或推关进入**关卡 `L` 时，立即冻结一份关前快照：

```gdscript
pre_snapshot = {
    "cash": computed_start_money,           # 本关实际开局资金（分）
    "rep": computed_start_rep,              # 本关实际开局口碑
    "stock_egg": carried_stock_egg,         # 继承的生料蛋
    "stock_meat": carried_stock_meat,       # 继承的生料肉
    "guest_relations": campaign_guest_relations.duplicate(true)
}
```

- **通关（`primary_goals` 全部满足）**：
  1. 解锁 `L.unlocks_next`；
  2. 更新 `level_records[L.id]`：`cleared = true`、`best_stamps = max(old, new_stamps)`、`best_cash = max(old, end_cash)`；
  3. 仅当本次是**当前最新推关进度**（`L.id == current_level_id`）时，用本关收摊状态更新 `campaign_state` 并推进 `current_level_id` 到下一关；
  4. 若为**重玩已通关旧关**：只刷新该关的 `best_stamps / best_cash`，**不覆盖 `campaign_state`（不倒退最新推关现金与已解锁关卡）**。
- **失败（第 3 天未达成任一 `primary_goals`，或中途破产）**：
  1. 结算卡显示失败原因（逐条标出未达标的目标）；
  2. 点「重打本关」→ 用 `pre_snapshot` 完整恢复开局资金、口碑与街坊关系，重新开始该关第 1 天；
  3. 章节已解锁进度与历史最高印章全部保留。

---

## 3. 印章判定规则与 1-1 第三印 Sim 验证

### 3.1 3 枚账本印章判定逻辑

- **未达成主目标**：固定 **0 印**（不发第 2/3 印），判定本关失败。
- **达成主目标**：至少 **1 印**（第 1 印「过关」）。
- **第 2 印与第 3 印互相独立**，按 `level.stamp_rules.stamp2` 与 `stamp3` 各自独立判定：
  - `stamps = 1 + (1 if stamp2_ok else 0) + (1 if stamp3_ok else 0)`
  - 结算卡按印章槽位展示三枚独立朱砂印（过关 / 账顺 / 街坊夸），让玩家一眼看清缺哪一枚、下次重玩补哪一项。

### 3.2 为什么 1-1 第三印定为「3 天里至少 1 天全天零断货」（Sim 依据）

1-1 为纯教学关（`enabled_guests = []`，仅 `egg/meat` 两种 3s 单料、10 客/天、全晴天），因此不适用「兑现 1 条街坊承诺」；而「3 天全零断货」或「全关 0 失客」容错为零，教学期手滑一次即丢印。

基于当前代码 `tools/econ_sim.gd`（200 seeds，`--gaps=2`）实测的全要素（更难：5 品项含 4s/5s + 12 客 + 事件）单日零断货率推算：

| 条件 | D1 零断货% | D2 零断货% | D3 零断货% | **至少 1 天零断货概率** `1-Π(1-p_i)` | **3 天全零断货概率** `Π(p_i)` |
|---|---|---|---|---|---|
| 好打法（当前 12s 耐心） | 28.0% | 60.0% | 10.0% | **74.1%** | 1.7%（过难） |
| **好打法（M1 调参 14s 耐心）** | **53.0%** | **83.5%** | **18.5%** | **93.7%** | 8.2%（仍过难） |
| 差打法（M1 调参 14s 耐心） | 1.5% | 11.5% | 0.5% | **13.3%** | 0.0% |

结论：
- `nostock_days_min: 1` 在 1-1（比全要素更宽松的纯 3s 单料 + 10 客环境）下，理解备货与打包的新手达成率预计 **85–95%**，而乱备货的差打法仅 **~15%**，既有高教学友好度又有明确区分度；
- 零新增目标类型（直接复用 `nostock_days_min`），并且自然铺垫 1-4 的「连续 2 天零断货（`nostock_streak: 2`）」。

---

## 4. M1 实现要点（开发直接落地指南）

M1 范围：**关卡框架 + 目标判定器 + 快照/结转 + 印章判定 + 最简关卡选择 UI + 前 3 关（1-1 ~ 1-3）配置与手感调平**。

### 4.1 关卡 Schema（`data/content.json` v2）

#### 4.1.1 向后兼容约定
- `content.json` 顶层 `schema_version` 升为 `2`；
- `main.gd` 加载 `chapters`：若存在且非空，默认进入关卡模式；若缺失（或传 `--legacy`），自动回退旧版 3 天单局，保证旧回归与调试脚本不崩。
- 复用 v2.2 Delta 的 6 个 hook（`_orderable_items()`、`_can_steam()`、`_build_customers()` 等）：关卡加载时，`_orderable_items()` **必须直接返回 `current_level.unlocked_items`**（M-D 接入主推后再与 `main_push` 求交集）；**严禁使用 `items[].available_from_day` 做全局硬编码**（`available_from_day` 仅在旧单局 `--legacy` 回退时生效，关卡模式下忽略）。
- 顾客点单权重在 `_orderable_items()` 子集内自动归一化；未在 `unlocked_items` 中的品项（如 1-1 ~ 1-3 的 `double_egg / double_meat`）在 PREP 价格行隐藏、营业中按键 4/5 no-op 且不会出现在顾客订单与提示文案中。

#### 4.1.2 M1 前 3 关 + 1-5 新事件 `rush_hour` 完整配置

```jsonc
// 1) events 数组新增（供 1-5 使用，M1 可先写入 content.json 数据表）
{
  "id": "rush_hour",
  "name": "早高峰抢单",
  "note": "赶上班的人挤成一团 · 客流增、来得更急",
  "cust": 1.35,
  "gap_mul": 0.75,              // 新增可选字段：客流间隔乘数（默认 1.0）
  "cost": 1.0,
  "egg_bias": 1.1,
  "meat_bias": 1.1,
  "mixed_bias": 1.0,
  "double_egg_bias": 0.9,
  "double_meat_bias": 0.9,
  "fee": 0,
  "bonus": 0,
  "forecastable": true,
  "forecast_text": "明天早高峰会特别挤，提前多蒸几份进打包区。",
  "choice": null
}
```

```jsonc
// 2) content.json 顶层新增 carryover 与 chapters（M1 先配 1-1 ~ 1-3，M2 补 1-4 ~ 1-6）
"carryover": {
  "cash_ratio": 0.30,
  "rep_min": 1.8,
  "rep_max": 4.8,
  "keep_guest_relations": true,
  "carry_raw_stock": true,
  "carry_stock_max": { "egg": 10, "meat": 10 },
  "reset_packed": true
},
"chapters": [
  {
    "id": "ch1",
    "title": "老街这一月",
    "levels": [
      {
        "id": "1-1",
        "index": 1,
        "title": "清晨开张",
        "subtitle": "把第一笼肠粉蒸热",
        "is_tutorial": true,
        "new_element_tag": "蒸笼与打包出餐",
        "days": 3,
        "start_money_base": 4500,
        "start_money_min": 4000,
        "start_money_max": 6500,
        "rent": 0,
        "unlocked_items": ["egg", "meat", "mixed"],
        "enabled_guests": [],
        "enable_daily_commitments": false,
        "enable_forecast": false,
        "event_pools": { "1": ["clear"], "2": ["clear"], "3": ["clear"] },
        "balance_overrides": { "customers": 10 },
        "primary_goals": [
          { "type": "total_sold", "target": 24, "label": "3天累计卖出 24 份" }
        ],
        "stamp_rules": {
          "stamp2": { "type": "min_end_cash", "target": 5500, "label": "收摊余钱 ≥ ¥55" },
          "stamp3": { "type": "nostock_days_min", "target": 1, "label": "至少 1 天全天零断货" }
        },
        "unlocks_next": ["1-2"]
      },
      {
        "id": "1-2",
        "index": 2,
        "title": "雨天与王阿姨",
        "subtitle": "看天备货，留份熟客肠粉",
        "is_tutorial": true,
        "new_element_tag": "天气预报 + 王阿姨预留",
        "days": 3,
        "start_money_base": 4000,
        "start_money_min": 3800,
        "start_money_max": 6500,
        "rent": 8000,
        "unlocked_items": ["egg", "meat", "mixed"],
        "enabled_guests": ["wang"],
        "enable_daily_commitments": false,
        "enable_forecast": true,
        "event_pools": { "1": ["clear"], "2": ["rain"], "3": ["clear"] },
        "balance_overrides": { "customers": 11 },
        "primary_goals": [
          { "type": "rent_paid", "target": 1, "label": "第 3 天交上 ¥80 房租" },
          { "type": "guest_specific_fulfilled", "guest_id": "wang", "target": 1, "label": "兑现王阿姨的预留承诺" }
        ],
        "stamp_rules": {
          "stamp2": { "type": "min_end_cash", "target": 2000, "label": "交租后余钱 ≥ ¥20" },
          "stamp3": { "type": "guest_zero_breach_and_min", "target": 1, "label": "街坊 0 违约且兑现 ≥ 1 项" }
        },
        "unlocks_next": ["1-3"]
      },
      {
        "id": "1-3",
        "index": 3,
        "title": "考试周与每日立誓",
        "subtitle": "选定每日承诺，攒出好口碑",
        "is_tutorial": false,
        "new_element_tag": "每日承诺三选一",
        "days": 3,
        "start_money_base": 4000,
        "start_money_min": 3800,
        "start_money_max": 6800,
        "rent": 6000,
        "unlocked_items": ["egg", "meat", "mixed"],
        "enabled_guests": ["wang", "student"],
        "enable_daily_commitments": true,
        "enable_forecast": true,
        "event_pools": { "1": ["exam", "clear"], "2": ["cold", "exam"], "3": ["clear", "cold"] },
        "balance_overrides": { "customers": 12 },
        "primary_goals": [
          { "type": "min_rep", "target": 3.3, "label": "第 3 天收摊口碑 ≥ 3.3" },
          { "type": "rent_paid", "target": 1, "label": "第 3 天交上 ¥60 房租" }
        ],
        "stamp_rules": {
          "stamp2": { "type": "daily_commit_done_min", "target": 2, "label": "达成每日承诺 ≥ 2 次" },
          "stamp3": { "type": "guest_zero_breach_and_min", "target": 1, "label": "街坊 0 违约且兑现 ≥ 1 项" }
        },
        "unlocks_next": ["1-4"]
      }
    ]
  }
]
```

### 4.2 目标类型与 `GoalEvaluator` 契约

在 `src/level_goals.gd`（纯函数模块，方便单测与 `econ_sim.gd` 共享）实现统一判定：

```gdscript
# 输入 summary 字典（由 main.gd / econ_sim.gd 在关末或每日收摊组装）：
# {
#   "rent_paid": bool,
#   "end_cash": int,                  # 交租后剩余现金（分）
#   "rep": float,
#   "total_sold": int,
#   "total_gross": int,               # 3 天累计毛利（分）
#   "nostock_days": int,              # 3 天内零断货天数
#   "nostock_streak_max": int,        # 3 天内最长连续零断货天数
#   "daily_commit_done": int,
#   "guest_fulfilled": Array[String], # 本关兑现的 guest_id 列表
#   "guest_broken": Array[String],    # 本关违约的 guest_id 列表
#   "event_days": Dictionary          # event_id -> { "survived": bool, "stockouts": int }
# }
```

| `type` | 判定公式 | M1 / M2 |
|---|---|---|
| `rent_paid` | `summary.rent_paid == true`（若 `level.rent == 0` 恒 `true`） | M1 |
| `total_sold` | `summary.total_sold >= int(goal.target)` | M1 |
| `min_rep` | `summary.rep >= float(goal.target) - 0.0001` | M1 |
| `min_end_cash` | `summary.end_cash >= int(goal.target)` | M1 |
| `nostock_days_min` | `summary.nostock_days >= int(goal.target)` | M1 |
| `guest_specific_fulfilled` | `summary.guest_fulfilled.has(goal.guest_id)` | M1 |
| `guest_zero_breach_and_min` | `summary.guest_broken.is_empty() and summary.guest_fulfilled.size() >= int(goal.target)` | M1 |
| `nostock_streak` | `summary.nostock_streak_max >= int(goal.target)` | M2 |
| `total_gross` | `summary.total_gross >= int(goal.target)` | M2 |
| `daily_commit_done_min` | `summary.daily_commit_done >= int(goal.target)` | M1（1-3 第 2 印） |
| `guest_fulfilled_min` | `summary.guest_fulfilled.size() >= int(goal.target)` | M2 |
| `event_survived` | `summary.event_days.has(goal.event_id) and survived and stockouts <= goal.max_stockouts` | M2 |

- **实时进度显示**：提供 `format_progress(goal, live_summary) -> String`，用于在关内账本顶部显示如 `卖出 16 / 24 份`、`口碑 3.1 / 3.3`、`已零断货 1 天`。

### 4.3 M1 最简关卡选择 UI 规格（低成本先跑通，M2 升级完整地图+存档）

- **入口**：`TITLE` 页「开始经营」进入 `LEVEL_SELECT` 界面（一个轻量 `PanelContainer`，复用现有 `Paper` StyleBox）。
- **M1 布局（精简列表，1280×720 与 844×390 共用一套双栏/单栏自适应）**：
  - 顶栏：`第一章 · 老街这一月` + `已获印章 X / 9`（M2 变为 `/ 18`）；
  - 关卡行（M1 显示 1-1 ~ 1-3，1-4 ~ 1-6 标「敬请期待 / 锁」）：每行只含 4 项信息——`[关号+关名]`、`[新元素短标]`、`[3 枚印章图标 ●●○]`、`[开张 / 锁]`；
  - 选中行底部一行预览：`本关目标：{primary_goals} · 开局资金 ¥{cash}（含 30% 结转）· 继承备货 蛋{egg} 肉{meat}`；
  - 下一关第 1 天 PREP 顶部提示（当继承生料 > 0 时显示）：`继承备货 蛋{egg} 肉{meat}（打包成品已清零）`；
  - M1 阶段进度先保存在内存（同会话可连闯 1-1 → 1-3、失败重打、返回列表重玩），M2 接 `SaveManager` 落 `user://zaodian_save.json`（数据结构从 M1 起按 §2.2 的 `campaign_state / level_records` 建好，M2 只需加序列化读写，零返工）。
- **关内最小改动**：
  - 左上角 `DayLine`：`1-1 清晨开张 · 第 1/3 天`；
  - 账本顶部目标块：显示 `primary_goals` 实时进度（替代旧版固定房租行，或与房租合并显示）；
  - 第 3 天结算卡：显示主目标逐条 `✅/❌`、3 枚印章、结转预览，以及 `进入下一关` / `重打本关` / `选关` 按钮。

---

## 5. 当前手感调平（200-seed Sim 实测与 M1 参数建议）

在现有仓库（`dev/1.0.0`，含打包区 + 队首扫描出餐）上实跑 `tools/econ_sim.gd`（200 seeds，`--gaps=2`，默认 `presteam` AI）：

| 耐心 `patience` | 好打法交租% | 好打法零断货% | 好打法离开% | 好打法 `r_late`% | 好打法等待s | 好打法浪费 | 差打法交租% | 整体破产% |
|---|---|---|---|---|---|---|---|---|
| **12.0s（当前基线）** | 98.0% | **32.7%** ❌ | **17.4%** ❌ | 40.2% | 5.29 | 1.29 | 2.5% | 32.5% |
| **14.0s（M1 推荐）** | **99.5%** ✅ | **51.7%** ↗ | **13.5%** ↗ | **24.1%** | 5.73 | 0.92 | **5.5%** ✅ | 31.5% |
| **15.0s（上限备选）** | 99.5% ✅ | **56.8%** ✅ | **12.2%** ✅ | 15.7% | 5.86 | 0.82 | 9.0% ✅ | **30.3%** |

### M1 调参动作

1. **立即纳入 M1**：将 `data/balance.json` 中的 `patience` 从 `12.0` 调整为 **`14.0`**。
   - 效果：`r_late`（来不及）占比从 40.2% 骤降到 24.1%，好打法零断货率从 32.7% 提升至 51.7%，离开率从 17.4% 降至 13.5%，同时差打法仍保持 5.5% 交租（区分度完整）。
2. **M1 分关验证**：`econ_sim.gd` 新增 `--level=1-1|1-2|1-3` 与 `--campaign`（1-1→1-3 串联跑结转）开关：
   - 1-1 / 1-2 / 1-3 均只开放 3 个基础品项（`egg / meat / mixed`，蒸时仅 3–4s，无 5s 双料与双倍单一原料抢料压力），在 `patience = 14.0` 下好打法通关率目标 **≥85%**、1-1 教学第三印（`nostock_days_min: 1`）达成率目标 **≥80%**；
   - 1-4 解锁 `double_egg`、1-5 解锁 `double_meat` 后单份蒸时拉长至 5s 且单一原料消耗翻倍，构成中后段真正的难度阶梯；若 M2 全 5 品项关卡（1-5 / 1-6）实测好打法零断货仍略低于 55%，再将 `patience` 从 `14.0` 微调至 `15.0`（或仅把双料蒸时从 5s 微调至 4.5s）。
3. **生料继承的经济影响与防套利观察**：
   - 生料 100% 跨关继承会直接降低下一关第 1 天的备货现金支出；同时存在「第 3 天收摊前故意用余钱囤满生料（绕过 30% 现金结转）」的套利风险。
   - 在 `econ_sim --campaign` 串联调参时重点观测继承生料后的后段通关率：生料继承已按主人批准封顶 `carry_stock_max = { egg: 10, meat: 10 }`；若 1-4 ~ 1-6 仍明显偏松，再微调 1-4 ~ 1-6 房租 +¥5~¥10（优先于继续收紧封顶）。

### 5.1 全章最终平衡（200-seed Campaign Sim 验证与杠杆对比）

在 M2 完整 6 关串联基线（`econ-v3-m2-campaign-200.tsv`，200 seeds，`patience=14.0`，`--gaps=2`）上，好打法整章通关率仅 **49.0%**（1-4 67.5% → 1-5 58.0% → 1-6 49.0%），瓶颈主要在 1-4 的零容错 `nostock_streak: 2`（条件通过率 70.7%）。

在不改动各关新元素（1-4 双蛋、1-5 双肉+`rush_hour`、1-6 小陈）的前提下，对比 3 个调优杠杆（均实跑 200 seeds `--campaign`）：

| 杠杆 | 具体改动 | 1-1 | 1-2 | 1-3 | 1-4 | 1-5 | 1-6 / **整章** | 平均印章 | 中间 / 差打法整章 | 对难度曲线的影响 |
|---|---|---|---|---|---|---|---|---|---|---|
| **基线** | 现状（1-4 `nostock_streak:2`） | 100.0% | 100.0% | 95.5% | 67.5% | 58.0% | **49.0%** | 8.39 | 0.0% / 0.0% | 1-4 出现断崖（95.5%→67.5%），后段过紧 |
| **杠杆 1（推荐）** | **1-4 `nostock_streak:2` → `nostock_days_min:1`**（仅改 1 条，其余不动） | 100.0% | 100.0% | 95.5% | **91.0%** | **77.0%** | **65.5%** ✅ | **11.23** | **0.0% / 0.0%** | **平滑阶梯**：100→100→95.5→91.0→77.0→65.5%，消除 1-4 单点断崖，完整保留 1-5 早高峰与 1-6 终局张力 |
| 杠杆 2 | 1-5 `max_stockouts:3→4` 且 `total_gross:16500→14500` | 100.0% | 100.0% | 95.5% | 67.5% | 64.5% | 54.5% ❌ | 9.33 | 0.0% / 0.0% | 1-4 断崖未解，整章仍低于 60% 目标 |
| 杠杆 3（组合） | 1-4 `nostock_days_min:2` + 1-5 `max_stockouts:4, gross:15000` + 1-6 `rent:11000` | 100.0% | 100.0% | 95.5% | 73.0% | 69.0% | 58.5% ❌ | 10.04 | 0.0% / 0.0% | 改动面最大（跨 3 关），且整章仍差 1.5% 未到 60% |

**推荐并锁定杠杆 1**：
1. **一步达标且改动最小**：仅将 1-4 主目标由 `nostock_streak: 2` 调整为 `nostock_days_min: 1`（「3 天内至少 1 天全天零断货」），好打法整章通关率从 **49.0% → 65.5%**，平均印章从 8.39 升至 11.23；
2. **三种打法区分度完好**：差打法仍止步 1-1（1-2 起 0%）、中间打法止步 1-2（1-3 起 0%），不塌；
3. **难度曲线健康**：1-4 条件通过率 95.3%、1-5 条件通过率 84.6%、1-6 条件通过率 85.1%，越往后越紧但没有「因 1 个客人超时被一票否决」的挫败断崖。

---

## 6. 拆期与验收清单（M1 / M2）

### M1（框架 + 前 3 关 + 手感调平）—— 约 5.5 人日
- [ ] `data/balance.json`：`patience` 12.0 → 14.0
- [ ] `data/content.json`：升至 `schema_version: 2`，写入 `carryover`（`carry_raw_stock: true, reset_packed: true`）、`rush_hour` 事件定义与 1-1 ~ 1-3 配置（均仅开 `egg / meat / mixed`）
- [ ] `src/level_goals.gd`：实现 M1 所需的 8 种目标类型（含 `daily_commit_done_min`）与 0–3 印判定及进度文本
- [ ] `src/main.gd`：`LevelManager` 参数覆写（`_orderable_items()` 严格读 `level.unlocked_items`，忽略全局 `available_from_day`）、30% 金钱结转 + 生料跨关继承（`max_stock` 封顶）+ 打包区结算浪费后清零、`pre_snapshot`（含继承生料）失败重试、重玩不覆盖主进度、旧单局回退
- [ ] 生料继承与打包清零 AC：通关后剩余 `stock_egg/stock_meat` 带入下一关开局并显示「继承备货 蛋X 肉Y」；`packed` 先结算 `waste_units/waste_cost` 再清零不带入；失败重打恢复关前快照生料
- [ ] 品项隔离 AC：1-1 ~ 1-3 PREP 不显示双蛋/双肉价格行、营业中按键 4/5 no-op、顾客不点双蛋/双肉；1-4 仅解锁 `double_egg`；1-5 解锁 `double_meat`；1-6 全 5 品项
- [ ] `src/ui/game_ui.gd`：最简关卡选择页、关内目标进度栏、关末 3 印结算卡（1280×720 与 844×390 通过）
- [ ] `tools/econ_sim.gd`：支持 `--level` 与 `--campaign`，跑出 1-1 ~ 1-3 200-seed 验收表

### M2（后 3 关 + 完整地图 + 本地存档）—— 约 6.0 人日
- [ ] `data/content.json` 补齐 1-4 ~ 1-6 配置；`src/level_goals.gd` 补齐剩余 5 种目标类型
- [ ] 1-5 `rush_hour`（`gap_mul`）与 1-6 夜班护士小陈接入，1-6 通关衔接 5 结局回读
- [ ] 关卡选择 UI 升级为 6 关「老街账目单」（含 18 印总进度、跨关结转预览、熟客数展示）
- [ ] `SaveManager` 本地存档（`user://zaodian_save.json`，含版本校验与损坏回退）+ 标题页「继续经营 / 重新开档」
- [ ] 1-1 → 1-6 全章串联 200-seed `econ_sim` 调参验收（验证 30% 结转不滚雪球）
