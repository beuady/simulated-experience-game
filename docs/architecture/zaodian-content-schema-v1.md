# 《早点》内容参数化字段 Schema 与 predicate 注册表（v1.1）

- 状态：已并入主人在 2026-12-14 做出的 5 项决定；字段名与已落地的 v2 M-A `data/content.json` 对齐
- 基线：`dev/1.0.0` @ `f8dc8fd`（P0 工具链 `68328f0`；P1 schema 初稿 `eabb492`）
- 原则：**数据表 + 具名 predicate / effect 注册表，不做通用表达式引擎**；默认数据必须与当前逻辑等价，靠 `tools/golden.sh` 回归
- 单位：金额一律**分**（int）；时长秒（float）；天从 1 起

---

## 1. 文件布局（v2 已落地形态）

```
data/
  balance.json    # 标量常量（价格基准、口碑、保护、房租……）
  content.json    # 全部内容，分 section：
                  #   items / events / event_pools / daily_commitments /
                  #   guests / guest_commitments / forecast / endings / steamer
```

不再拆成 items.json / events.json 等多文件：v2 M-A 已用单文件 `content.json` + `schema_version`，加载时按 section 校验。新增 section 必须同步 `schema_version` 与加载顺序：`items → events → event_pools → daily_commitments → guests → guest_commitments → forecast → steamer → endings`。

---

## 2. `items`（5 品项，已落地）

字段（与 `data/content.json` 一致）：

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | string | 稳定 id：`egg / meat / mixed / double_egg / double_meat` |
| `name` / `short` | string | 显示名 / compact 短标签 |
| `icon` | string | 图标资源名（`assets/art/items/item.<icon>.png`） |
| `cost` | object | 原料 id → 份数；如 `{"egg":1,"meat":0}`。**仅允许单料或双料同种/各一，不支持一对多或赠品**（2026-12-14 决定） |
| `price_key` | string | 运行时价格字段名（`*_price`） |
| `price_default / price_min / price_max / price_step` | int | 备货界面上下限与步长（分） |
| `serve_key` | string | 营业中按键 `1–5` |
| `available_from_day` | int | 从第几天开始可卖（预留 7 天循环） |
| `menu_weight` | float | 散客点单权重（现为 0.32/0.28/0.22/0.10/0.08） |
| `ui_order` | int | 账本/库存格的展示顺序 |
| `is_new` | bool | 是否标「新」 |
| `modifiers` | array | 品项级修正（预留；默认空） |

规则：
- 品项数量不再写死 3；UI 账本行、库存格、按键行一律按 `items.size()` 生成（`game_ui.gd` 的 `range(3)/range(5)` 已随 v2 泛化）。
- 原料仍为 `egg` / `meat` 两种；`cost` 的键必须是已注册原料。若将来要第三种原料，先在 balance 加 `*_cost`，再扩 `stock_key`。
- 价格上下限来自数据，不再散落在 `_fields()`。

---

## 3. `events` 与 `event_pools`

`events[]` 字段（已落地）：`id / name / note / cust / cost / <item>_bias / fee / bonus / forecastable / forecast_text / choice`。

新增（本次决定）：

| 字段 | 类型 | 默认 | 语义 |
|---|---|---|---|
| `cooldown` | int（天） | `0` | 同一事件在最近 `cooldown` 天内被抽中过，则本次抽签排除；`0` = 不限制。用于避免连续多天同一事件 |

- 抽签：`event_pools[day]` 给出当天候选 id 列表；当前为**等权**。v2 未引入权重，保持等权，除非设计另定。
- 第 2 天固定 `rain` 是**设计决定**，写在 `event_pools["2"]`，不写死在代码。
- `forecastable` / `forecast_text` 控制"明日预报"是否泄露该事件。
- `cooldown` 状态存每局运行时（`event_last_day[id] = day`），不写入 content。

---

## 4. `guests` 与 `guest_commitments`

`guests[]`（已落地）：`id / name / appear{ days:[...], arrival_index } / order / patience_mul / commitment_id`。

本次决定：
- `appear.days` 采用**天列表**表达，已满足 3 天排期；为 7 天循环预留"范围表达"，约定写成 `days:[2,3]` 这样的显式列表即可，**字段先保留、不实现区间简写**（如 `"2-4"`）。解析器只接受整数数组。
- `arrival_index` 是当天到店顺序位置，不是数组下标硬编码。

`guest_commitments[]`（已落地，即"街坊承诺"）：

| 字段 | 说明 |
|---|---|
| `id / guest_id / offer_day` | 承诺 id、归属街坊、提出日 |
| `title / body` | 抉择框标题与正文 |
| `options[]` | `{id,label,reserve{ingredient:份},duration:"daily"|"once",discount{item,amount,day}}` |
| `fulfill{type}` | 兑现判定（现为 `reserve_used`） |
| `reward` | `{rep, flag, cash?, rent_cut?, extra_customers_day, extra_customers}` |
| `breach` | `{rep, flag}` |
| `settle_text_fulfill / settle_text_breach` | 收摊回读文案 |

承诺计数：`commitments_done`（兑现的承诺日数）、`commitments_broken`（违约次数），进入结局判定。

---

## 5. `daily_commitments` 与 `endings`

### 5.1 `daily_commitments`（每日附加目标）

字段（已落地）：`id / name / desc / metric / target_source / target_key / target_value / reward{cash,rent_cut,rep?} / hint`。

- `metric`：`sold`、`stockouts`、`leftover` 等，代码侧注册取值器。
- `target_source`：`day_target`（跟随当日目标）/ `balance_key` / `literal`。
- 结构保持**每日三选一**；不新增按天权重池（2026-12-14 决定：附加目标按天固定，不加 pools）。
- 文案占位符：`{target}`、`{cash}`、`{rent_cut}`，只做字符串替换。

### 5.2 `endings`

字段（已落地）：`id / priority / title / conditions{} / para / identity`。

- 按 `priority` **从高到低**求值，第一个满足的生效；`conditions:{}` 为兜底。
- 文案占位符：`{shop}`（另可扩展 `{rep}`、`{money}`，只做替换）。
- 现有条件键：`rent_paid`、`commitments_done_min`、`commitments_broken_min`。

**本次新增 3 个数值阈值 predicate**（2026-12-14 决定）：

| 条件键 | 类型 | 语义 | 备注 |
|---|---|---|---|
| `money_gte` | int（分） | 结算时手头现金 ≥ 值 | 原计划谓词名，落地为 conditions 键 |
| `rep_gte` | float | 结算时口碑 ≥ 值 | 口碑上限仍由 `balance.rep_max` 控制 |
| `commitments_done_gte` | int | 兑现的承诺日数 ≥ 值 | 与现有 `commitments_done_min` 同义，**统一为 `commitments_done_gte`**，旧键保留一个版本做兼容后删除 |

`_ending_matches()` 扩展为逐键比较，未知键启动报错。

---

## 6. predicate 注册表（条件求值）

条件以 `{键: 值}` 形式写在 `conditions` / `when` 中，代码侧注册求值器；未注册的键 → 启动 error。

| 键 | 值类型 | 语义 |
|---|---|---|
| `rent_paid` | bool | 是否交上房租 |
| `money_gte` | int（分） | 手头现金 ≥ |
| `rep_gte` | float | 口碑 ≥ |
| `commitments_done_gte` | int | 兑现承诺日数 ≥ |
| `commitments_broken_min` | int | 违约次数 ≥（保留旧名） |
| `day_is` / `day_gte` | int | 当前天 |
| `sold_gte` | int | 当日卖出份数 ≥ |
| `stockouts_eq` | int | 当日断货次数 = |
| `leftover_lte` | int | 剩货 ≤ |
| `flag` / `flag_false` | string | 具名布尔标志 |
| `any_of` | array | 任一子条件成立（组合用） |

实现：`const CONDITIONS := {"money_gte": Callable(_cond_money_gte), ...}`，签名 `func(state, value) -> bool`。新增条件 = 一处注册 + 一条单测。

---

## 7. effect / reward 注册表

承诺 reward、事件一次性效果、每日承诺奖励共用一套 key：

| key | 类型 | 语义 |
|---|---|---|
| `cash` | int（分） | 手头现金 +；走 `_b_fen` 覆盖 |
| `rent_cut` | int（分） | 房租减免 |
| `rep` | float | 口碑增减 |
| `flag` | string | 置布尔标志 |
| `extra_customers` / `extra_customers_day` | int / int | 某天追加客流 |
| `reserve` | object | 预留原料（仅承诺 options） |
| `discount` | object | 某天某品项降价（承诺 options） |
| `log` / `story` / `flash` | string | 账本行 / 结局回读 / Toast |

未注册 key → 启动 error。

---

## 8. 启动校验

1. `schema_version` 匹配；section 类型正确（list/dict）。
2. 引用完整性：`items[].cost` 的原料、`price_key` 对应的运行时字段、`guests[].commitment_id`、`events[].id` 在 `event_pools` 中存在。
3. 条件键、reward/effect key 全部已注册。
4. 未知字段 → error（防拼写错误静默生效）。
5. 唯一性：各 section 的 `id` 不重复；`ui_order` / `arrival_index` 不重复。
6. 校验失败退出码非 0，打印 `content.json → 路径 → 问题`。

---

## 9. 验收与回归

P0 工具链已交付（`68328f0`），验收命令：

```
# 同 seed 等价 / 两版对比
tools/econ_sim.gd -- --runs=200 --seed-from=1 --seed-to=200 --out=/tmp/a.tsv
tools/econ_sim.gd -- --runs=200 --balance=data/variants/b.json,data/variants/c.json --out=/tmp/bc.tsv

# 界面 6 状态截图
tools/shots.sh baseline --seed=7
tools/shots.sh variant-b --balance=data/variants/b.json

# golden 回归
tools/golden.sh
```

- **等价性门槛**：默认 `content.json` 下，`econ_sim` 输出与 `production/qa/econ-golden.tsv` 逐字段一致；6 张截图逐像素一致（允许仅抗锯齿差异）。
- **迁移顺序**（若还要继续拆）：`endings`（条件最少）→ `events`（加 cooldown）→ `guests`（days 语义）→ `items`。当前 v2 已完成 items/events/guests/commitments 的数据化，剩余工作主要是 §3/§5 的两处新增。

---

## 10. 已确认的设计决定（2026-12-14）

| # | 决定 | 落地状态 |
|---|---|---|
| 1 | 5 品项，单料/双料消耗，无「一对多/赠品」；现有 `cost` 够用 | v2 M-A 已落地 |
| 2 | 街坊排期 3 天够用；为 7 天预留 `appear.days` 列表表达，字段先加、不实现区间简写 | 字段已在 `guests[].appear.days` |
| 3 | 结局轴加 3 个数值阈值：`money_gte`、`rep_gte`、`commitments_done_gte` | 待实现（§5.2） |
| 4 | 事件加 `cooldown`（天，默认 0），避免连续多天同一事件 | 待实现（§3） |
| 5 | 附加目标按天固定，不加 pools | 保持现状 |

**后续由执行层实现**：§3 的 `cooldown`、§5.2 的 3 个条件键、§8 的校验补全。本文件只定义字段与语义，不含实现。

---

## 11. v2 Schema（v3.0 闯关模式，2026-12-14 M1 落地）

`data/content.json` 顶层 `schema_version` 升至 `2`。新增两个顶层段：

```
carryover  # 跨关结转规则
chapters   # 线性章节与关卡配置（M1 只有第一章 1-1~1-3）
```

`chapters` 缺失或启动参数带 `--legacy` 时回退旧版 3 天单局；关卡模式下
`items[].available_from_day` 不再生效，品项集合严格由 `levels[].unlocked_items` 决定。

### 11.1 `carryover`

| 字段 | 类型 | 默认 | 语义 |
|---|---|---|---|
| `cash_ratio` | float | 0.30 | 下关结转：`clamp(base + floor(prev_cash * ratio), min, max)` |
| `rep_min` / `rep_max` | float | 1.8 / 4.8 | 口碑继承的钳制区间 |
| `keep_guest_relations` | bool | true | 街坊关系是否跨关保留 |
| `carry_raw_stock` | bool | true | 生料（蛋/肉）是否跨关继承到下一关第 1 天 |
| `carry_stock_max` | object | `{egg:10, meat:10}` | 生料继承单独封顶，同时不超过全局 `max_stock` |
| `reset_packed` | bool | true | 打包区成品是否在关末按 waste 结算后清零 |
| `familiar_extra_customers` | int | 1 | 已兑现街坊在本关首次光顾时追加的随行熟客 |
| `familiar_tip_bonus` | float | 0.05 | 该熟客当天的小费概率加成 |

### 11.2 `chapters[]`

| 字段 | 类型 | 语义 |
|---|---|---|
| `id` / `title` | string | 章节 id 与显示名（M1：`ch1` / `老街这一月`） |
| `planned_levels` | int | 章节计划关数；UI 用它补「敬请期待」占位（M1 = 6） |
| `levels[]` | array | 关卡配置，按 `index` 排序；关卡 id 形如 `1-1` |

`levels[]` 字段：

| 字段 | 类型 | 语义 |
|---|---|---|
| `id` / `index` / `title` / `subtitle` | string/int | 关卡标识、顺序、显示名与副标题 |
| `is_tutorial` | bool | 是否教学关（UI 可据此弱化信息） |
| `new_element_tag` | string | 本关唯一新元素短标（关卡列表展示） |
| `days` | int | 本关天数（M1 均为 3） |
| `start_money_base` / `_min` / `_max` | int（分） | 开局资金基准、保底、封顶 |
| `rent` | int（分） | 第 3 天房租；`0` = 免租，`rent_paid` 目标恒真 |
| `unlocked_items` | string[] | 本关可点品项；**关卡模式下这是唯一来源** |
| `enabled_guests` | string[] | 本关出场街坊（含 `level_only` 的 M2 小陈） |
| `enable_daily_commitments` | bool | 是否显示并结算每日承诺三选一 |
| `enable_forecast` | bool | 是否生成明日预报 |
| `event_pools` | object | 天 → 事件 id 数组；单元素池即固定事件 |
| `balance_overrides` | object | 覆盖 `balance.json` 的标量键（如 `customers`）；只对本关生效 |
| `primary_goals` | array | 主目标（第 1 印）；全部达成才过关 |
| `stamp_rules.stamp2` / `.stamp3` | object | 第 2/3 印规则，与主目标独立判定 |
| `unlocks_next` | string[] | 通关后解锁的关卡 id；M1 的 `1-3` 指向 M2 的 `1-4` |

### 11.3 目标类型（`src/level_goals.gd`）

M1 支持 8 种，其余类型在加载关卡时 `push_error` 并拒绝启动：

`rent_paid` / `total_sold` / `min_rep` / `min_end_cash` / `nostock_days_min` /
`guest_specific_fulfilled`（需 `guest_id`）/ `guest_zero_breach_and_min` /
`daily_commit_done_min`。

每条目标必须有 `target`；`guest_specific_fulfilled` 还必须有 `guest_id`。
M2 预留：`nostock_streak` / `total_gross` / `guest_fulfilled_min` /
`event_survived`（`event_id` + `max_stockouts`）。

### 11.4 `rush_hour` 事件（M2 行为，M1 仅数据）

`events[]` 新增可选字段 `gap_mul`（float，默认 1.0）：客流间隔乘数。
M1 已写入 `rush_hour` 定义（`cust` 1.35、`gap_mul` 0.75），但 1-5 与
`gap_mul` 行为留到 M2。

### 11.5 本地存档（`src/save_manager.gd`）

`user://zaodian_save.json`（`--save=<path>` 可覆盖）：

```jsonc
{
  "save_version": 1,
  "updated_at": "2026-12-14T12:00:00Z",
  "current_chapter": "ch1",
  "current_level_id": "1-2",
  "unlocked_levels": ["1-1", "1-2"],
  "campaign_state": {
    "last_end_cash": 4200, "rep": 3.1,
    "guest_relations": {"wang": {"status": "fulfilled", "fulfilled_count": 1, "broken_count": 0}}
  },
  "level_records": {
    "1-1": {"cleared": true, "best_stamps": 3, "best_cash": 7800,
             "pre_snapshot": {"cash": 4500, "rep": 2.5, "guest_relations": {}}}
  }
}
```

- 读档做版本、类型与损坏校验；任何异常回退默认新档并 `push_warning`。
- 写档先写 `.tmp` 再改名，避免半截文件。
- 通关只更新当前推关的 `campaign_state`；重玩旧关只刷新该关 `best_stamps / best_cash`。
- 关前快照在首次/推关进入时冻结；失败重试完整恢复现金、口碑与街坊关系。
