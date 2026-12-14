> 归档说明：归档日期 2026-12-14 ｜ 状态：superseded ｜ 替代文档：design/gdd/zaodian-v2.2-packaging-addendum.md、design/gdd/zaodian-v3-levels-spec.md

# 《早点》v2.0 实现规格（方向 B：承诺与读街）

- 日期：2026-12-14
- 状态：待评审后实现（本文件只写 drafts/，未改仓库）
- 依据：`drafts/zaodian-gameplay-v2.md` + 主人 2026-12-14 的 6 条决定
- 范围：v2.0 首版；夜班护士与"每天只能主推 2 个品项"放 v2.1
- 读者：实现者（Godot/GDScript）、econ_sim 维护者、内容作者

---

## 0. 已定决策（实现时不要改）

| # | 决策 | 落地方式 |
|---|---|---|
| 1 | 方向 B（承诺与读街） | 本文全部内容 |
| 2 | 先做深 3 天，不扩 7 天 | `days` 保持 3；所有逻辑按 `days` 参数化 |
| 3 | 房租 ¥105 起步，用 econ_sim 调到验收线 | 见 §5 |
| 4 | 首版 4 位街坊；最多 2 条街坊承诺 + 1 条每日承诺 | 见 §2.2 |
| 5 | 删除彩票事件 | 事件池不含 `lottery` |
| 6 | 双蛋肠 + 加料首版做 | 见 §1.3 的 5 品项方案 |
| 7 | 每天只能主推 2 个品项 → v2.1 | 本文不实现 |
| 8 | §7.2 六点实现选择 | 2026-12-14 全部确认，按推荐方案执行 |

---

## 1. 数据模型

### 1.1 文件与加载

新增一个内容表文件，数值仍留在 `balance.json`：

```
data/balance.json      # 调参数值（房租、成本、奖励、概率……）
data/content.json      # 内容表（品项、事件、街坊、承诺、结局、预报）
```

- `main.gd._ready()` 在读完 `balance.json` 后读 `content.json`；解析失败或文件缺失时用代码内默认值（默认值 = 当前 3 品项 / 8 事件 / 4 街坊 / 3 结局），保证竖切片仍能跑。
- `content.json` 顶层带 `"schema_version": 1`；代码只接受版本 1，其他版本回退默认。
- 所有金额在数据里是**分（int）**，显示走 `_yuan()`；所有天数从 1 开始；id 用 snake_case，且全局唯一。
- 内容表只放"内容与结构"，不放"今天的状态"；今天的承诺、预留、预报命中都放运行时变量（§1.10）。

### 1.2 通用 schema 约定

```jsonc
{
  "schema_version": 1,
  "items": [],
  "events": [],
  "guests": [],
  "daily_commitments": [],
  "guest_commitments": [],
  "forecast": {},
  "endings": []
}
```

### 1.3 `items`（品项）

**首版 5 个品项**：把"加料"落成两个双料品项（双蛋肠 / 双肉肠），不做逐单修饰符——避免营业中新增按键与状态；数据里保留 `modifiers: []` 字段给 v2.1。

```jsonc
{
  "id": "egg",                 // 唯一 id
  "name": "蛋肠",
  "cost": {"egg": 1, "meat": 0}, // 每份消耗的原料
  "price_key": "egg_price",    // 存进 balance/运行时的键
  "price_default": 500,        // 分
  "price_min": 100,            // 分
  "price_max": 1000,           // 分
  "price_step": 50,            // 分
  "serve_key": "1",            // 营业中按键
  "available_from_day": 1,     // 从第几天开始可卖
  "menu_weight": 0.32,         // 顾客点单权重（代码内归一化）
  "ui_order": 0,
  "is_new": false
}
```

默认 5 品项：

| id | 名称 | cost | price_key | 默认价 | min/max | key | weight |
|---|---|---|---|---|---|---|---|
| `egg` | 蛋肠 | 1 蛋 | `egg_price` | 500 | 100/1000 | 1 | 0.32 |
| `meat` | 肉肠 | 1 肉 | `meat_price` | 500 | 100/1400 | 2 | 0.28 |
| `mixed` | 蛋肉肠 | 1 蛋 + 1 肉 | `mixed_price` | 600 | 300/1600 | 3 | 0.22 |
| `double_egg` | 双蛋肠 | 2 蛋 | `double_egg_price` | 700 | 300/1600 | 4 | 0.10 |
| `double_meat` | 双肉肠 | 2 肉 | `double_meat_price` | 800 | 400/1800 | 5 | 0.08 |

- 权重和 = 1.00；代码里若和不等于 1，按比例归一化。
- 双蛋肠 / 双肉肠在 `design` 里的定位：高毛利、抢单一原料；`menu_weight` 待验证（§5.3 H2）。
- `modifiers` 字段 v2.0 置空数组；v2.1 若要"任意品项加蛋/加肉"再启用。

### 1.4 `events`（事件）

把现在 `_event_info()` 的硬编码搬进表，并支持一个事件带"备货期二选一"。

```jsonc
{
  "id": "rain",
  "name": "雨",
  "note": "人少 · 进价涨",
  "cust": 0.7,            // 客流乘数
  "cost": 1.2,            // 进价乘数
  "egg_bias": 1.0,        // 订单权重乘数
  "meat_bias": 1.0,
  "mixed_bias": 1.0,
  "double_egg_bias": 1.0,
  "double_meat_bias": 1.0,
  "fee": 0,               // 分，开张即扣
  "bonus": 0,             // 分，开张即得
  "forecastable": true,   // 是否进入明日预报池
  "forecast_text": "明天多半有雨，也可能只是阴。",
  "choice": null          // 备货期二选一，无则 null
}
```

带选择的事件：

```jsonc
{
  "id": "delivery_late",
  "name": "送货车晚到",
  "note": "要么少备一种料，要么加急",
  "cust": 1.0, "cost": 1.0,
  "forecastable": false,
  "choice": [
    {"id": "wait", "label": "等货，今天蛋最多备到 4 份", "effect": {"stock_cap": {"egg": 4}}},
    {"id": "rush", "label": "加急，花 ¥3", "effect": {"cash": -300}}
  ]
}
```

- `stock_cap` 的含义：当天该原料的**可备上限**（覆盖 `max_stock`），在开张前选择时生效。
- 首版事件池：
  - 第 1 天：`friends / exam / cold / rival / clear`
  - 第 2 天：`rain`（保留固定雨，作为"读街"的第一课）
  - 第 3 天：`rival / supply / inspection / friends / cold / exam / delivery_late`
- 删除 `lottery`；`inspection` 保留但可选加一个"认罚/申诉"选择（v2.0 可先不加，v2.1 再说）。

### 1.5 `guests`（街坊）

```jsonc
{
  "id": "wang",
  "name": "王阿姨",
  "appear": {"day": 2, "arrival_index": 2}, // 0 基；-1 表示随机
  "order": {"egg": 1},                       // 固定订单，键为 items.id
  "patience_mul": 1.0,
  "commitment_id": "wang_keep_egg",          // 关联的持续承诺
  "effects_on_fulfill": {"rep": 0.1, "extra_customers_day": 3, "extra_customers": 2, "flag": "wang_promise_done"},
  "effects_on_breach": {"rep": -0.3, "flag": "wang_broken"}
}
```

首版 4 位：

| id | 名称 | 出现 | 订单 | 关联承诺 |
|---|---|---|---|---|
| `wang` | 王阿姨 | 第 2 天第 3 位 | 1 蛋肠 | `wang_keep_egg` |
| `zhou` | 工地老周 | 第 2 天第 7 位 | 1 蛋肉肠（承诺后改为每天 5 份） | `zhou_wholesale` |
| `student` | 学生小妹 | 第 1 天第 5 位、第 2 天起 | 蛋肠 1–2 份 | `student_exam_discount` |
| `li` | 小李 | 第 2 天第 6 位 | 2 肉肠 | `li_credit` |

- `arrival_index` 沿用现有写死位置，保证首版可复现；v2.1 再改为"关系驱动"。
- 第 3 天额外客流：每个已兑现承诺 +2（见 §2.3）。

### 1.6 `daily_commitments`（每日三选一）

```jsonc
{
  "id": "volume",
  "name": "走量",
  "desc": "卖出 {target} 份",
  "metric": "sold",              // sold | gross | stockouts
  "target_source": "day_target", // day_target | balance_key | literal
  "target_key": "",              // metric=gross 时用
  "target_value": 0,             // literal 时用
  "reward": {"cash": 800},       // 分
  "hint": "低价、多备，客人越多越好"
}
```

默认三条：

| id | 名称 | 判定 | 奖励 | 提示 |
|---|---|---|---|---|
| `volume` | 走量 | `sold >= target` | `cash +800`（¥8） | 低价、多备 |
| `margin` | 毛利 | `gross >= commit_margin_target`（默认 ¥25） | `rep +0.3` | 高价、少备 |
| `nostock` | 零断货 | `stockouts == 0` | `rent_cut +800`（房租 −¥8） | 多备，宁可剩不能断 |

- 开张前必选一条；默认选中 `volume`，可改。
- 三者互斥，且最优定价不同（§5.3 H7）。

### 1.7 `guest_commitments`（街坊持续承诺）

```jsonc
{
  "id": "wang_keep_egg",
  "guest_id": "wang",
  "offer_day": 2,
  "title": "给王阿姨的孙子留一份",
  "body": "王阿姨想每天给生病的孙子带一份蛋肠。",
  "options": [
    {
      "id": "accept",
      "label": "答应，每天留 1 份蛋肠",
      "reserve": {"egg": 1},          // 每天开张自动预留
      "duration": "daily"             // daily：每天结算一次
    },
    {"id": "decline", "label": "婉拒，照常卖"}
  ],
  "fulfill": {"type": "reserve_used"},
  "reward": {"rep": 0.1, "flag": "wang_promise_done"},
  "breach": {"rep": -0.3, "flag": "wang_broken"},
  "settle_text_fulfill": "王阿姨的孙子吃上了你留的蛋肠。",
  "settle_text_breach": "王阿姨今天没等到那份蛋肠。"
}
```

首版 4 条：

| id | 街坊 | 触发 | 答应后 | 兑现 | 违约 |
|---|---|---|---|---|---|
| `wang_keep_egg` | 王阿姨 | 第 2 天开张前 | 每天预留 1 蛋 | `rep +0.1`；第 3 天 +2 客流；flag | `rep −0.3`；flag |
| `zhou_wholesale` | 老周 | 第 2 天开张前 | 每天预留 5 蛋 + 5 肉 | 收摊自动按 `mixed_price − 100` 卖 5 份；`rep +0.1`；flag | 不足 5 份按实际卖；`rep −0.2`；flag |
| `student_exam_discount` | 学生 | 第 2 天开张前 | 第 2 天蛋肠价 −100 | 第 3 天 +2 客流；flag | 不生效 |
| `li_credit` | 小李 | 第 2 天开张前 | 借出 600，第 3 天还 800 | 第 3 天入账 800；flag | — |

- 同时最多 2 条生效（主人决定 4）；第 3 条按钮置灰并提示"只能答应 2 件事"。
- 承诺在 v2.0 内**永久有效**（答应后不会自动取消），重开才重置；违约只记状态，不自动解除。
- 不显示好感度数值，只显示三态：`已答应` / `已兑现` / `已违约`。

### 1.8 `forecast`（明日预报）

```jsonc
{
  "accuracy": 0.7,
  "pool": ["rain", "cold", "clear"],
  "texts": {
    "rain": ["明天多半有雨，也可能只是阴。", "收摊时听天气预报说，明天要下雨。"],
    "cold": ["明天要降温，记得多备蛋肠。", "明天可能冷一阵。"],
    "clear": ["明天看着是晴天。", "明天应该是个好天。"]
  }
}
```

- 在第 N 天收摊时生成第 N+1 天的预报：70% 报真实事件，30% 从 `pool` 里随机报一个**不同**的事件。
- 预报只展示文字，不强制玩家做任何选择；玩家自己决定是否据此调价备货。
- 第 3 天没有下一天，不生成预报。

### 1.9 `endings`（结局）

```jsonc
{
  "id": "keep_promise",
  "priority": 40,                 // 数字大者先判
  "title": "守诺的街坊店",
  "conditions": {"rent_paid": true, "commitments_done_min": 2},
  "para": "……",
  "identity": "手艺人",
  "readback_chain": []            // 运行时填 3 条因果链
}
```

首版 5 个（按优先级从高到低判定）：

| priority | id | 标题 | 条件 | 身份标签 |
|---|---|---|---|---|
| 50 | `kept_by_street` | 被街坊留下 | 没交租 + 承诺兑现 ≥2 | 老好人 |
| 40 | `keep_promise` | 守诺的街坊店 | 交租 + 承诺兑现 ≥2 | 手艺人 |
| 30 | `shrewd` | 精明的过客 | 交租 + 承诺违约 ≥2 | 生意人 |
| 20 | `survive` | 撑着 | 交租 | 普通人 |
| 0 | `fold` | 收摊 | 其他 | 普通人 |

- `commitments_done` / `commitments_broken` 只统计**街坊持续承诺的"承诺日"**：一条承诺兑现一天 +1；第 2、3 天各算一次。
- 每日三选一承诺不进入结局阈值，只进结算统计。
- 回读改为 3 条因果链（§3.4），不再只列最近 8 行日志。

### 1.10 运行时新增状态（`main.gd`）

```gdscript
var content: Dictionary = {}          # content.json
var item_ids: Array[String] = []      # 按 ui_order
var daily_commitment_id := "volume"
var daily_commitment_done := false
var guest_commitments: Array = []     # [{id, accepted_day, status, reserve}]
var reserved_egg := 0
var reserved_meat := 0
var sellable_egg := 0
var sellable_meat := 0
var forecast_event_id := ""
var forecast_text := ""
var forecast_hit := false
var commitments_done := 0
var commitments_broken := 0
var identity_tag := ""
```

- `reset_run()` 必须清空以上全部，并重置 `content` 加载结果。
- 订单字典从 `{egg, meat, mixed}` 扩成 `{egg, meat, mixed, double_egg, double_meat}`；所有读取点（`_build_customers`、`_serve_impl`、`_choose_impl`、econ_sim）同步。

---

## 2. 玩法规则细化

### 2.1 一天的新流程

```
TITLE → NAME → PREP → SERVICE → SETTLE → (下一天 | 房租 → ENDING)
```

PREP 内新增两块，顺序固定：

1. **事件与预报**：显示今日主事件；若昨天收摊生成了预报，显示"明日预报"一行（第 3 天无）。
2. **街坊请求**（仅第 2 天）：4 条请求以行内卡片展示，每条有"答应 / 婉拒"；最多同时答应 2 条。
3. **今日承诺（三选一）**：`走量 / 毛利 / 零断货`，默认选中"走量"。
4. **定价与备货**：5 个品项价格 + 2 个原料备货（沿用现有 5 字段的交互，扩成 7 字段）。
5. **承诺预留提示**："已答应：王阿姨 1 蛋 / 老周 5 蛋 5 肉 → 今天可卖 蛋 A · 肉 B"。
6. 开门。

- 若 `stock_egg < reserved_egg` 或 `stock_meat < reserved_meat`：开门按钮不直接禁用，而是弹确认框：
  - "还差 1 份蛋才能兑现王阿姨的承诺。现在开门会违约。"
  - 按钮：`回去补货` / `照常开门（违约）`。
- 这样"预留"是软锁：玩家可以主动违约，但要看见代价。

### 2.2 承诺预留库存（核心规则）

- 每天 `_prepare_day()` 根据已答应的承诺汇总 `reserved_egg / reserved_meat`。
- 备货时 `stock_egg / stock_meat` 是**总数**；开门时计算 `sellable = stock - reserved`。
- 营业中 `_serve_impl()` 只允许卖 `sellable`，预留部分不能卖。
- 收摊按承诺类型结算预留：
  - **王阿姨**：消耗 1 蛋；不发收入（送）；兑现 `rep +0.1`、flag、第 3 天 +2 客流。
  - **老周**：消耗 `min(5, reserved_egg, reserved_meat)` 的蛋和肉；按 `mixed_price − 100` 入账；`sold_mixed += n`；不足 5 份时 `rep −0.2`。
  - **学生**：不占库存，只改第 2 天蛋肠单价（`price_override`）。
  - **小李**：不占库存，借钱时扣现金，第 3 天还钱入账。
- 预留的原料已在开门时付过成本；王阿姨的预留是纯成本，老周的预留有批发收入——这是"关系 vs 现金"的取舍。

### 2.3 结算顺序（`_end_service` / `_after_settle`）

固定顺序，保证账本可回读：

1. 剩货统计（`leftover = stock_egg + stock_meat`，含预留未用的部分）。
2. **老周批发结算**：扣 5 蛋 5 肉，入账，`sold_mixed += n`。
3. **王阿姨预留结算**：扣 1 蛋（若还有），记兑现/违约。
4. **每日承诺判定**：`volume / margin / nostock`，发奖励，记 `daily_commitment_done`。
5. 附加目标（旧的 `bonus`）不再存在，由每日承诺取代。
6. 收摊 UI 显示：收入 / 成本 / 剩货 / 卖出 / 今日承诺 / 街坊承诺 / 手上。
7. 下一天或房租。

> 注意：老周批发在第 2 步入账，会影响第 4 步的 `margin` 判定；这是有意的——它让"接老周"与"毛利承诺"产生联动。

### 2.4 预报

- 第 N 天 `_end_service()` 末尾生成第 N+1 天预报：
  - `true_event = _event_pool(N+1)` 里实际会抽到的事件（需先抽定并缓存，避免预报与次日不一致）。
  - 掷 `accuracy`（默认 0.7）：命中则 `forecast_event_id = true_event`；否则从 `pool` 里随机一个 `!= true_event` 的事件。
  - `forecast_text` 从 `forecast.texts[id]` 随机一行。
- 次日 PREP 显示预报；玩家自行决定是否据此调价/备货。
- 预报不改变任何数值，只改变玩家的信息集——这是"读街"的手感。

### 2.5 品项与订单

- 5 个品项，顾客订单用 5 键字典；`_build_customers` 按 `menu_weight` 归一化后抽取。
- 事件 bias 对 5 个品项都生效（新增 `double_egg_bias / double_meat_bias`）。
- 按键：1 蛋肠 / 2 肉肠 / 3 蛋肉肠 / 4 双蛋肠 / 5 双肉肠。
- 断货判定：`serve` 需要的每种原料都检查 `sellable_*`；缺料时写清"缺蛋/缺肉"。
- 双蛋肠/双肉肠的定价、备货、成本、毛利都走同一套 `_unit_cost` / `_prep_cost`，不写特例。

### 2.6 结局判定

- `_finish()` 按 `endings` 表的 `priority` 从高到低匹配，第一个全条件满足的即结局。
- 先算 `commitments_done / commitments_broken`（街坊承诺日）。
- `rent_paid` 仍由房租逻辑给出；`kept_by_street` 在没交租时优先于 `fold`。
- 回读的 3 条因果链从 `story_log` 里按"承诺相关"优先挑：
  1. 第一条承诺（答应/兑现/违约）
  2. 与该承诺相关的回报或代价
  3. 房租/结局的最后一笔
- 若不足 3 条，用账本事实补（毛利、剩货、客流）。

---

## 3. UI 状态与文案

### 3.1 开张前（PREP）

**新增区块 A：明日预报（第 2、3 天显示）**

- 位置：事件卡下方，一行。
- 文案：`预报：{forecast_text}`（例：`预报：明天多半有雨，也可能只是阴。`）
- 无预报时隐藏（第 1 天）。

**新增区块 B：街坊请求（仅第 2 天）**

- 标题：`街坊的请求（最多答应 2 件）`
- 每条：
  - 王阿姨：`王阿姨想每天给孙子带一份蛋肠。` → 按钮 `答应，每天留 1 蛋` / `婉拒`
  - 老周：`工地想每天订 5 份蛋肉肠，批发价每份少 ¥1。` → `答应，每天留 5 份` / `不接`
  - 学生：`小妹说考试周能不能便宜一块。` → `答应，第 2 天蛋肠 −¥1` / `不便宜`
  - 小李：`小李忘带钱，想赊 ¥6，明天还 ¥8。` → `让他赊` / `介绍他去隔壁`
- 已答应：显示 `已答应` 绿字；已婉拒：显示 `已婉拒` 灰字；第 3 条置灰 + `最多答应 2 件`。
- 承诺状态三态：`已答应` / `已兑现` / `已违约`；**不显示数字好感度**。

**新增区块 C：今日承诺（三选一）**

- 标题：`今日承诺（选一个）`
- 三行单选，每行：名称 + 目标 + 奖励 + 一句提示。
  - `走量 · 卖出 10 份 → 奖 ¥8`　`低价、多备`
  - `毛利 · 今日毛利 ≥ ¥25 → 口碑 +0.3`　`高价、少备`
  - `零断货 · 全天不断货 → 房租 −¥8`　`多备，宁可剩不能断`
- 选中行：朱红左边条（沿用现有 `accent` 样式）。
- 底部：`今日承诺会在收摊结算。`

**新增区块 D：预留提示（有承诺时）**

- 一行：`承诺预留：蛋 6 · 肉 5 ｜ 今天可卖 蛋 2 · 肉 1`
- 若可卖为负：红字 `还差 1 蛋才能兑现王阿姨的承诺`。

**保留/改动**

- 品项行从 3 行扩到 5 行；字段行从 5 个扩到 7 个（5 价 + 2 备）。
- 旧的"附加目标"面板删除，由"今日承诺"取代。
- 房租条保留，数字改为 ¥105（可配置）。

**紧凑模式（手机横屏，`compact == true`）**

- 预报压成一行，街坊请求压成 `王阿姨 ✓ / 老周 —` 一行 chip；今日承诺压成三选一下拉（或三段按钮）。
- 预留提示压成 HUD 上的 `预留 蛋6 肉5`。
- 品项成本说明隐藏（沿用现有 compact 逻辑），只留价格与备货。

### 3.2 营业中（SERVICE）

- HUD 库存改为：
  - `可卖 蛋 3 · 肉 2`（sellable）
  - 下方小字：`预留 蛋 6 · 肉 5`
- 订单气泡显示 5 种品项名；按键提示：`1 蛋肠 · 2 肉肠 · 3 蛋肉肠 · 4 双蛋肠 · 5 双肉肠`
- 断货 toast：`蛋不够，王阿姨走了。`（沿用现有文案结构）
- 今日承诺进度条：显示当前承诺名与进度（如 `毛利 ¥18 / ¥25`）。

### 3.3 收摊（SETTLE）

行顺序（沿用现有 7 行布局，改内容）：

| 行 | 文案 |
|---|---|
| 收入 | `+¥168.00` |
| 成本 | `−¥86.00` |
| 剩货 | `3 份 · 白花 ¥4.20` 或 `0 份` |
| 卖出 | `蛋 4 · 肉 3 · 蛋肉 5 · 双蛋 2 · 双肉 1` |
| 今日承诺 | `走量 · 达成 +¥8` / `毛利 · 未达成（差 ¥3）` / `零断货 · 达成 房租 −¥8` |
| 街坊承诺 | `王阿姨 兑现 · 老周 兑现 5 份` / `王阿姨 违约（没留出蛋）` |
| 手上 | `¥102.00` |

- 日志区（3 行）优先显示当天承诺与街坊结算行。
- 底部提示：`回车 → 下一天` / `回车 → 交房租`（沿用）。
- 印章"对账"保留。

### 3.4 结局回读（ENDING）

- 大标题：结局名（5 个之一）。
- 正文：结局 paragraph（见 §3.6）。
- `回读` 区固定 3 条：
  - `第 2 天：你答应给王阿姨的孙子留一份蛋肠。`
  - `第 3 天：王阿姨带着孙子来，多来了 2 位街坊。`
  - `所以：这条街记住了你。`
- 三轴：
  - `账：毛利 +¥82 · 房租 已交`
  - `街：王阿姨 记得你 · 老周 记得你 · 口碑 3.4`
  - `自己：手艺人`（identity_tag）
- 底部：`R 或回车：重开`。

### 3.5 文案总表（可直接抄）

**每日承诺**

| key | 文案 |
|---|---|
| `commit.volume.title` | 走量 |
| `commit.volume.desc` | 卖出 {target} 份 |
| `commit.volume.reward` | 奖 ¥{cash} |
| `commit.volume.hint` | 低价、多备，客人越多越好 |
| `commit.margin.title` | 毛利 |
| `commit.margin.desc` | 今日毛利 ≥ ¥{margin} |
| `commit.margin.reward` | 口碑 +{rep} |
| `commit.margin.hint` | 高价、少备，卖一份赚一份 |
| `commit.nostock.title` | 零断货 |
| `commit.nostock.desc` | 全天零断货 |
| `commit.nostock.reward` | 房租 −¥{rent_cut} |
| `commit.nostock.hint` | 多备，宁可剩也不能断 |
| `commit.selected` | 已选：{name} |

**街坊请求 / 状态**

| key | 文案 |
|---|---|
| `guest.wang.offer` | 王阿姨想每天给孙子带一份蛋肠。 |
| `guest.wang.accept` | 答应，每天留 1 蛋 |
| `guest.wang.fulfill` | 王阿姨的孙子吃上了你留的蛋肠。 |
| `guest.wang.breach` | 王阿姨今天没等到那份蛋肠。 |
| `guest.zhou.offer` | 工地想每天订 5 份蛋肉肠，批发价每份少 ¥1。 |
| `guest.zhou.accept` | 答应，每天留 5 份 |
| `guest.zhou.fulfill` | 老周拿走了 5 份蛋肉肠。 |
| `guest.zhou.breach` | 老周只拿到 {n}/5 份，脸色不太好。 |
| `guest.student.offer` | 小妹说考试周能不能便宜一块。 |
| `guest.student.accept` | 答应，第 2 天蛋肠 −¥1 |
| `guest.student.fulfill` | 小妹带了两个同学来。 |
| `guest.li.offer` | 小李忘带钱，想赊 ¥6，明天还 ¥8。 |
| `guest.li.accept` | 让他赊 |
| `guest.li.decline` | 介绍他去隔壁修车铺 |
| `guest.state.accepted` | 已答应 |
| `guest.state.done` | 已兑现 |
| `guest.state.broken` | 已违约 |
| `guest.limit` | 最多答应 2 件 |
| `reserve.line` | 承诺预留：蛋 {egg} · 肉 {meat} ｜ 今天可卖 蛋 {sell_egg} · 肉 {sell_meat} |
| `reserve.short` | 还差 {n} 份{料}才能兑现{guest}的承诺 |
| `reserve.confirm` | 现在开门会违约。 |

**预报**

| key | 文案 |
|---|---|
| `forecast.label` | 预报： |
| `forecast.rain` | 明天多半有雨，也可能只是阴。 |
| `forecast.cold` | 明天要降温，记得多备蛋肠。 |
| `forecast.clear` | 明天看着是晴天。 |

**结局**

| id | 标题 | 正文（草案） |
|---|---|---|
| `kept_by_street` | 被街坊留下 | 「{shop}」的房租没交上，可王阿姨、老周他们凑了钱。这条街没让你走。 |
| `keep_promise` | 守诺的街坊店 | 「{shop}」交上了房租，也守住了一个个答应过街坊的小事。你在这条街上有了名字。 |
| `shrewd` | 精明的过客 | 「{shop}」赚到了钱，房租也交上了。只是那些答应过的事，多半没兑现。 |
| `survive` | 撑着 | 「{shop}」撑过来了。房租交上了，但这条街还没真正认识你。 |
| `fold` | 收摊 | 你把「{shop}」的摊子收了。钱不够交房租，这条街还没来得及记住你。 |

**身份标签**

- `守诺 ≥2 且 守诺 > 违约` → `手艺人`
- `违约 ≥2 且 违约 ≥ 守诺` → `生意人`
- 其他 → `普通人`

### 3.6 UI 状态机要点

- `refresh()` 继续只读状态、只写文本；新增 `_refresh_commitments()`，在 PREP/SETTLE 调用。
- 街坊请求用现有 `choice` 系统还是行内卡片？**推荐行内卡片**：4 条请求用 4 个 modal 会打断节奏；行内卡片可一次看完，符合"一屏算账"。
- 承诺预留的确认框复用现有 `choice` 层（`kind = "reserve"`，两个按钮）。
- `--state=` 调试参数要新增 `--state=commit`（显示 PREP 承诺区）与 `--state=ending_good`（守诺结局）。

---

## 4. 验收标准（可测）

### 4.1 功能 AC

| # | 验收标准 | 测试方法 |
|---|---|---|
| AC-1 | PREP 显示"今日承诺（三选一）"，默认选中"走量"；点选其他项后高亮切换，且只有一项选中 | 截图 + 点击；断言 `daily_commitment_id` 变化 |
| AC-2 | 选择"走量"后，PREP 显示目标"卖出 {target} 份"与奖励"¥8"；选择"毛利"显示"≥¥25 / 口碑+0.3"；选择"零断货"显示"房租−¥8" | 截图 + `_refresh_prep()` 文本断言 |
| AC-3 | 第 2 天 PREP 显示 4 条街坊请求；答应第 1、2 条后，第 3 条按钮置灰并显示"最多答应 2 件" | 点击 3 条；断言 `guest_commitments.size() == 2` |
| AC-4 | 答应王阿姨后，每天 PREP 的预留提示显示"蛋 1"，开门后 HUD 显示"预留 蛋 1"；服务中无法卖出这 1 蛋 | 手动服务到 `sellable_egg == 0`；断言断货文案 |
| AC-5 | 若备货 < 预留，点"开门"弹出确认框；选"照常开门"后该承诺当日记为违约，`commitments_broken += 1` | 备 0 蛋 + 答应王阿姨；走确认框 |
| AC-6 | 答应老周后，每天收摊自动卖出 5 份蛋肉肠，收入 = `5 × (mixed_price − 100)`，`sold_mixed += 5`；不足 5 份时按实际份数结算并 `rep −0.2` | 备 5/5 与 3/3 两种；断言收入与日志 |
| AC-7 | 学生承诺答应的当天（第 2 天），蛋肠实际成交价为 `egg_price − 100`；第 3 天额外 +2 客流 | 第 2 天服务 1 单蛋肠；断言账本金额；第 3 天断言 `arrivals.size()` |
| AC-8 | 小李赊账：第 2 天现金 −600、账本一行"借给小李 −¥6"；第 3 天入账 +800、账本一行"小李还钱 +¥8" | 走两天；断言 `money` 与 `day_lines` |
| AC-9 | 第 2 天收摊显示明日预报；第 3 天 PREP 显示同一句预报文本；预报不影响任何数值 | 固定 seed；断言文本一致、`cust` 不变 |
| AC-10 | 双蛋肠（2 蛋 / ¥7）与双肉肠（2 肉 / ¥8）可定价、备货、出餐；成本、库存、毛利、账本均正确 | 各卖 1 份；断言 `stock_*`、`cost`、`income` |
| AC-11 | 5 个结局按 priority 正确判定；`kept_by_street` 在没交租 + 兑现≥2 时优先于 `fold` | 用 `--state` / 测试脚本构造 5 种状态 |
| AC-12 | 结局回读固定 3 条因果链 + 账/街/自己三轴；身份标签按规则正确 | 截图 + 文本断言 |
| AC-13 | 删除彩票后，事件池与 3 天流程中不再出现 `lottery`；`econ_sim` 可跑完 | grep + 跑 sim |
| AC-14 | 房租默认 ¥105；`balance.json` 改回 70 时游戏仍可跑（数值驱动） | 改文件跑一局 |
| AC-15 | 承诺状态在 `reset_run()` 后全部清空；重开不残留上一局承诺 | 重开两次；断言状态 |

### 4.2 回归 AC

| # | 标准 |
|---|---|
| R-1 | 现有 3 天完整流程可走通：起名 → 备货 → 出餐 → 对账 → 房租 → 结局 |
| R-2 | `--state=prep/service/settle/ending` 四个调试参数仍可用（新增的 `commit/ending_good` 不破坏旧的） |
| R-3 | 账本、HUD、收摊卡在 1280×720 与 844×390 横屏下不溢出（紧凑模式） |
| R-4 | 断货、等不及、小费、口碑、新手保护仍按原逻辑工作 |
| R-5 | `content.json` 缺失时用默认内容，游戏不崩 |

### 4.3 经济 AC（见 §5）

| # | 标准 |
|---|---|
| E-1 | 好打法交租率 ≥80% |
| E-2 | 差打法交租率 ≤20% |
| E-3 | 整体破产率（fold）10–30% |
| E-4 | 三种每日承诺各自至少出现在一个"能赢"的策略里（无死选项） |
| E-5 | 没有任何策略交租率 100% |

---

## 5. 调参目标与假设

### 5.1 指标定义

- `rent_pct` = `rent_paid` 的局数 / 总局数（交租率）。
- `fold_pct` = 结局为 `fold` 或流程阻塞的局数 / 总局数（破产率）。
- `protect_pct` = 触发过新手保护的局数 / 总局数。
- 整体破产率 = 三条策略的 `fold` 总和 / 三条策略总局数（各 200 seeds）。

### 5.2 策略矩阵（econ_sim 用）

每条策略是"每天一份配置"，含承诺、价格、备货、街坊选择。

| 策略 | 每日承诺 | 价格（蛋/肉/蛋肉/双蛋/双肉） | 备货（蛋/肉） | 街坊 |
|---|---|---|---|---|
| **好打法** `good` | 第 1 天 `margin`；第 2 天 `nostock`；第 3 天 `margin` | 6/6/7/8/9 | 9/7 | 答应老周 + 王阿姨；学生答应；小李不借 |
| **中间** `mid` | 三天都 `volume` | 5/5/6/7/8 | 12/10 | 答应老周；其余婉拒 |
| **差打法** `bad` | 三天都 `nostock` | 3.5/3.5/4/5/5.5 | 3/2 | 全部婉拒 |

- 三条策略都要跑 200 seeds、人类节奏（2 秒 1 份）。
- `good` 的定价高于当前默认，`bad` 的备货低于需求——用来验证"会输"。

### 5.3 待验证假设

| # | 假设 | 验证方式 | 失败时的动作 |
|---|---|---|---|
| H1 | 房租 ¥105 + 开局 ¥45 能达到 §4.3 的三条线 | 跑 `good/mid/bad` | 调房租（100–120）或开局现金（40–50） |
| H2 | 双蛋肠（权重 0.10）会被点、且好打法靠它提毛利 | 看 `sold_double_egg` 与 `avg_gross` | 调权重 0.06–0.14 或价格 |
| H3 | 老周每天锁 5 蛋 5 肉 ≈ 一天 40% 产能，形成真取舍 | 对比"答应/婉拒老周"的 `good` 毛利 | 调 5 → 4 或 6 |
| H4 | 王阿姨每天 1 蛋是低成本、高情感回报，不构成支配策略 | 对比答应/不答应的 `good` | 调预留 1 → 2 或奖励 |
| H5 | 预报 70% 准让"信"有收益但不支配 | 对比"信/不信"的备货效率 | 调 0.6–0.8 |
| H6 | 毛利目标 ¥25 在雨天可达但不轻松 | 看雨天 `good` 的达成率 | 调 20–30 |
| H7 | 三种承诺各有胜率，没一个支配 | 分别固定 `volume/margin/nostock` 跑 `mid` | 调奖励（¥8 / +0.3 / −¥8） |
| H8 | 新手保护触发率 5–20%，不是 0 也不是滥用 | `protect_pct` | 调房租/保护上限 |

### 5.4 econ_sim 改造要求

- `STRATEGIES` 从"固定价格/备货"升级为"每日配置 + 承诺 + 街坊选择"。
- 新字段：`commit_by_day: ["margin","nostock","margin"]`、`accept: ["zhou","wang","student"]`、`decline: ["li"]`。
- `_apply()` 要设置：`daily_commitment_id`、`double_*_price/stock`；`_build_customers` 前应用承诺预留。
- 服务循环要支持 5 个品项（按 `order` 字典顺序出餐）。
- 输出新增列：`vol_pct / margin_pct / nostock_pct`（承诺达成率）、`commit_done / commit_broken`。
- 命令保持：`godot --headless --path . -s res://tools/econ_sim.gd -- 200`。

### 5.5 调参循环

1. 先只改 `balance.json` 的 `rent`（105 起）跑三条策略。
2. 若 `good < 80%`：降房租 5 或加开局现金 5。
3. 若 `bad > 20%`：升房租 5 或减开局现金 5。
4. 若整体破产不在 10–30%：重复 2–3。
5. 锁定房租后，再调承诺奖励 / 毛利目标 / 双料权重，确保 H7（三承诺各有胜率）。
6. 把最终数字写回本文 §5.6 并报给主人。

### 5.6 最终数值（待填）

| 项 | 值 | 说明 |
|---|---|---|
| `rent` | 待定（105 起） | |
| `start_money` | 待定（45 起） | |
| `commit_margin_target` | 待定（2500） | |
| `commit_volume_cash` | 待定（800） | |
| `commit_nostock_rent_cut` | 待定（800） | |
| `double_egg_weight` | 待定（0.10） | |
| `double_meat_weight` | 待定（0.08） | |
| 好/中/差 交租率 | 待填 | |
| 整体破产率 | 待填 | |

---

## 6. 实现顺序与工作量

| 步骤 | 内容 | 依赖 | 人日（待验证） |
|---|---|---|---|
| 1 | `content.json` + 加载 + 默认回退 | — | 1 |
| 2 | 5 品项（定价/备货/出餐/账本） | 1 | 1 |
| 3 | 每日承诺三选一（PREP + SETTLE） | 1 | 1 |
| 4 | 街坊持续承诺 + 预留库存 | 1、2 | 2 |
| 5 | 预报 | 1 | 0.5 |
| 6 | 5 结局 + 因果回读 + 身份标签 | 3、4 | 1.5 |
| 7 | 文案与紧凑模式 | 3–6 | 1 |
| 8 | econ_sim 改造 + 调参 | 2–6 | 1.5 |
| **合计** | | | **约 9.5 人日** |

- 建议拆成两个可玩里程碑：
  - M-A（步骤 1–3，约 3 天）：承诺可玩、能结算。
  - M-B（步骤 4–8，约 6.5 天）：街坊承诺、预报、结局、调平。
- 每个里程碑结束都跑一次 `econ_sim`，不要等全部做完才调。

---

## 7. 风险与待确认

### 7.1 风险

| 风险 | 影响 | 缓解 |
|---|---|---|
| PREP 过密（5 价 + 2 备 + 3 承诺 + 4 请求 + 预报） | 手机上读不下、操作累 | 承诺行内卡片 + 紧凑模式 + 请求只第 2 天出现 |
| 承诺逻辑分支多，易出状态 bug | 预留/结算错账 | 所有承诺走同一状态机；`reset_run` 清空；单测 15 条 AC |
| 三选一承诺退化成"无脑选毛利" | 深度假象 | H7 验证；奖励互斥；房租压力 |
| 老周批发自动结算让玩家"看不见" | 账本不透明 | 收摊单独一行 + 服务前提示"今天还欠老周 5 份" |
| 预报 70% 被玩家读成"必下雨" | 体验落差 | 文案用"多半/可能"；结算不显示预报对错 |
| 双料品项抢原料导致频繁断货 | 挫败 | 初始权重低（0.10/0.08）；`max_stock` 24 → 30（待验证） |

### 7.2 已确认的六点（2026-12-14）

以下六点主人已确认，按每条的推荐方案执行：

1. **加料落地方式**：首版用"双蛋肠 / 双肉肠"两个品项（推荐，简单）；还是做"任意品项 +¥2/+¥3"的逐单修饰符（更灵活，但多一套营业中状态）？
2. **王阿姨预留**：软锁 + 违约确认（推荐）；还是自动补货、不让违约？
3. **每日承诺是否必选**：推荐必选（默认走量）；还是允许"今天不承诺"？
4. **老周批发**：自动结算（推荐，少按键）；还是每天服务时手动出 5 份？
5. **承诺违约是否永久**：推荐永久到本局结束；还是允许第 3 天补救？
6. **承诺清单位置**：推荐压进账本一屏（不加新面板）；是否可以？

---

## 8. 与现有代码的映射

| 文件 | 改动 |
|---|---|
| `data/balance.json` | `rent` 105；新增 `double_egg_price`、`double_meat_price`、`commit_margin_target`、`commit_volume_cash`、`commit_nostock_rent_cut`、`forecast_accuracy`、`max_stock` 30 |
| `data/content.json`（新） | 本文 §1 的全部表 |
| `src/main.gd` | 加载 `content`；`_event_info`/`_event_pool` 改读表；`_fields()` 扩到 7；`_build_customers` 支持 5 品项；`_prepare_day` 加承诺/预留/预报；`_open_shop` 加 `sellable_*`；`_serve_impl` 检查 `sellable`；`_end_service` 加承诺结算；`_finish` 改 5 结局；`reset_run` 清新状态；`_draw_ending` 改 3 条因果链 + 身份标签 |
| `src/ui/game_ui.gd` | PREP 加承诺/请求/预报/预留区；SERVICE HUD 改可卖/预留；SETTLE 改 7 行内容；新增 `_refresh_commitments()`；紧凑模式 |
| `tools/econ_sim.gd` | 策略矩阵 + 5 品项 + 承诺 + 新指标 |
| `design/game-brief.md` | Features/Challenge 同步 v2（实现后再改） |

---

## 9. 验收清单（实现者提交前自查）

- [ ] `content.json` 缺失可回退，游戏不崩
- [ ] 5 品项定价/备货/出餐/账本正确
- [ ] 三选一承诺可选、可结算、互斥
- [ ] 街坊请求最多 2 条；三态显示正确
- [ ] 预留库存不会被卖出；不足时确认框
- [ ] 老周批发自动入账；不足有代价
- [ ] 预报文案与次日事件一致（70%）
- [ ] 5 结局按优先级判定
- [ ] 3 条因果回读 + 账/街/自己三轴
- [ ] 彩票事件已删除
- [ ] `reset_run` 清空所有新状态
- [ ] 1280×720 与 844×390 横屏不溢出
- [ ] econ_sim 三条策略达标（§4.3）
- [ ] 旧调试参数仍可用
