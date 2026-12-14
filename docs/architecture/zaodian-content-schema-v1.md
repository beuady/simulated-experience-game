# 《早点》内容参数化字段 Schema 与 predicate 注册表（v1 草案）

- 状态：草案，供 P1 实现前评审
- 日期：2026-12-14
- 依赖：P0 的 `--balance=` 覆盖链与 `econ_sim` 对比器先落地
- 原则：**只做"数据表 + 具名 predicate / effect 注册表"，不做通用表达式引擎**；默认数据文件必须与当前写死逻辑逐字节等价
- 单位：金额一律用**分**（int），与现有 `main.gd` 的 `_b_fen`/`*_price` 保持一致；时长用秒（float）

---

## 1. 文件布局

```
data/
  balance.json        # 标量常量（已有）——保持不动，只收编散落的魔法数
  items.json          # 原料 + 品项（菜单）
  events.json         # 每日事件、按天权重、事件效果
  guests.json         # 街坊、订单、主动/被动抉择、承诺（commitments）
  bonus.json          # 每日附加目标
  endings.json        # 结局条件与文案
```

加载顺序：`balance` → `items` → `events` → `guests` → `bonus` → `endings`。启动时一次性校验（见 §8）。

---

## 2. `items.json`

### 2.1 Schema

```jsonc
{
  "ingredients": [                     // 原料：可被品项消耗
    {
      "id": "egg",                     // 稳定 id，代码与存档引用它
      "name": "蛋",                    // 显示名
      "cost_key": "egg_cost",          // → balance 键，原料单价（元，balance 内仍为元）
      "stock_key": "stock_egg",        // → 运行时库存字段名
      "start_key": "start_stock_egg",  // → balance 键，第 1 天初始量
      "max_key": "max_stock"           // → balance 键，备货上限
    }
  ],
  "items": [                           // 品项：菜单上的一行
    {
      "id": "egg",                     // 稳定 id；保持 egg/meat/mixed 以兼容现有数据结构
      "name": "蛋肠",
      "short": "蛋肠价",               // compact 模式短标签（账本 1280×720 宽度紧张）
      "price_key": "egg_price",        // → 运行时价格字段名
      "consumes": { "egg": 1 },        // 原料 id → 份数；混合品项即多项
      "price": { "min": 100, "max": 1000, "step": 50 },  // 备货界面上下限（分）
      "key": "1",                      // 营业中按键
      "order_weight": 0.40,            // 散客点单权重（原代码 0.4/0.35/0.25）
      "visual": { "label": "蛋×%d", "color": "#d8b48e" } // 订单气泡文案模板
    }
  ]
}
```

### 2.2 规则

- `items[].consumes` 的键必须存在于 `ingredients[].id`。
- 品项数量不再限制为 3；UI 必须按 `items.size()` 生成账本行、库存格、按键提示。
- 备货界面字段行 = `ingredients` 的 `stock_key` 行 + `items` 的 `price_key` 行，按数据顺序排列；`prep_field` 导航循环长度随之变化。
- `unit_cost(item) = Σ consumes[i] × balance[ingredient[i].cost_key] × cost_mul`。
- 原料断供判定按"缺哪一项"生成文案，不再有 `short_egg and short_meat` 的二元特判。

### 2.3 现有代码映射

| 现有 | 位置 | 改为 |
|---|---|---|
| `_fields()` 固定 5 行 | `main.gd:321` | 由 `items.json` 生成 |
| `_serve_impl()` 的 `need_egg/need_meat` | `main.gd:615` | 按 `consumes` 通用扣料 |
| `_item_name()` | `main.gd` 尾部 | 查表 `items[].name` |
| `for i in range(3)` ×6、`range(5)` ×1 | `game_ui.gd:238,250,337,474,526,678,718` | 按数据长度循环 |

---

## 3. `events.json`

```jsonc
{
  "events": [
    {
      "id": "rain",
      "name": "雨",
      "note": "人少 · 进价涨",
      "risk": true,                    // 账本事件条是否用警示色（现有 risky 判断）
      "mods": {
        "demand": 0.70,                // 客流乘子（原 cust）
        "cost": 1.20,                  // 进价乘子（原 cost）
        "order_bias": { "egg": 1.0, "meat": 1.0, "mixed": 1.0 }  // 原 *_bias
      },
      "effects": [                      // 开门时一次性效果
        { "op": "money", "value": -500 }
      ],
      "story": "第{d}天：城管来检查，罚了 {¥}。"   // 可选；占位符由代码填充
    }
  ],
  "pools": {                            // 按天权重；缺省 = 当天不出现
    "1": { "friends": 1, "exam": 1, "cold": 1, "lottery": 1, "rival": 1 },
    "2": { "rain": 1 },
    "3": { "rival": 1, "supply": 1, "inspection": 1, "friends": 1, "cold": 1, "exam": 1 }
  },
  "default": "clear"                    // 池为空时的兜底事件 id
}
```

### 规则

- 抽签：`weight` 加权随机（现为 `randi_range` 均匀）；`weight` 缺省 1。
- 第 2 天固定 `rain` 属于**设计决定**，代码不再写死；改 `pools.2` 即可试不同方案。
- `effects` 的 `op` 必须在 §7 注册表中；`money` 为分。
- 事件名/备注/系数全部来自数据，`_event_info()` 与 `_event_pool()` 删除。

---

## 4. `guests.json`

```jsonc
{
  "generic": {
    "name_pool": ["老陈", "阿芳", "..."],
    "rolls": { "base": 1, "extra_chance": 0.40 },   // 原 1 + (randf()<0.4)
    "order_weights_from_items": true,                // 用 items[].order_weight
    "patience_key": "patience"
  },
  "guests": [
    {
      "id": "wang",
      "name": "王阿姨",
      "coat": "#57525e",
      "appears": { "day": [1, 2, 3], "slot": 2 },    // 原 _put_kind(arrivals, 2, "wang")
      "order": { "egg": 1 },
      "on_served": {                                  // 服务完成时触发
        "when": [{ "id": "flag_false", "args": { "name": "wang_asked" } },
                 { "id": "day_is", "args": { "value": 2 } }],
        "choice": {
          "text": "王阿姨想给生病的孙子带一份蛋肠。",
          "options": [
            { "text": "送一份蛋肠（−1 蛋肠）",
              "effects": [
                { "op": "stock", "item": "egg", "value": -1, "require": true },
                { "op": "flag", "name": "memory_gift", "value": true },
                { "op": "rep", "value": 0.3 }
              ] },
            { "text": "照常收钱", "effects": [] }
          ]
        }
      },
      "story": "第2天：你送了王阿姨的孙子一份蛋肠。"
    }
  ],
  "commitments": [                                    // 街坊承诺：赊账、批发单、记住你
    {
      "id": "li_credit",
      "guest": "li",
      "opened_by": "choice:li:0",
      "flag": "credit_given",
      "payoff": { "day": 3, "flag": "credit_returned",
                  "effects": [ { "op": "money", "value": 800 }, { "op": "income", "value": 800 } ],
                  "story": "第3天：小李把赊的账还了。" }
    }
  ]
}
```

### 规则

- `appears.slot` 是当天到店顺序中的位置（从 0 起），不再是数组下标硬编码；`day` 是列表。
- 条件列表 `when` 全部为 AND；谓词见 §6。
- `effects` 里 `{"require": true}` 表示"前置不满足则整条选项失败并闪提示"（复刻现有"蛋肠卖完了，没能送成"）。
- 选项效果可为空数组（照常收钱）。
- 客人角色名、外套颜色、订单、抉择文案全部数据化；`_put_kind`、`_choose_impl` 的 `match` 删除。

---

## 5. `bonus.json` / `endings.json`

### 5.1 `bonus.json`

```jsonc
{
  "bonuses": [
    {
      "day": 1,
      "id": "nostock",
      "text": "今天零断货",
      "reward_text": "奖 ¥5",
      "when": [{ "id": "counter_eq", "args": { "name": "stockouts", "value": 0 } }],
      "effects": [ { "op": "money", "value": 500 } ],
      "story": "第{d}天：今天零断货，奖了 {¥}。"
    },
    {
      "day": 3, "id": "trim", "text": "剩货不超过 2 份", "reward_text": "房租 −¥5",
      "when": [{ "id": "counter_lte", "args": { "name": "leftover", "value": 2 } }],
      "effects": [ { "op": "rent_cut", "value": 500 } ]
    }
  ],
  "empty": { "id": "none", "text": "无", "reward_text": "" }
}
```

### 5.2 `endings.json`

```jsonc
{
  "endings": [
    {
      "id": "belong", "priority": 10, "title": "留下",
      "when": [ { "id": "flag", "args": { "name": "rent_paid" } },
                { "id": "flag", "args": { "name": "memory_gift" } } ],
      "para": "「{shop}」这条街记住了你。……",
      "street": [ { "when": [{ "id": "flag", "args": { "name": "zhou_paid" } }],
                    "text": "工地记得你" } ]
    },
    { "id": "survive", "priority": 20, "title": "撑着",
      "when": [ { "id": "flag", "args": { "name": "rent_paid" } } ],
      "para": "……" },
    { "id": "fold", "priority": 99, "title": "收摊",
      "when": [], "para": "……" }
  ]
}
```

### 规则

- 按 `priority` 升序求值，**第一个满足的生效**；最后一条 `when` 为空 = 兜底（相当于现有 `else`）。
- 文案占位符：`{shop}`、`{d}`、`{¥}`、`{rep}`，只做字符串替换，不允许逻辑。
- `street` 是结局页"街"一行的可选附加片段。

---

## 6. predicate 注册表（必须与代码一一对应）

条件一律写成 `{"id": "<predicate>", "args": {...}}`；列表 = AND。**未注册的 id 在启动时报错**（不允许静默 false）。

| id | args | 语义 | 数据来源 |
|---|---|---|---|
| `flag` | `name` | 布尔标志为真 | `memory_gift / credit_given / credit_returned / wang_asked / zhou_asked / zhou_paid / student_met / rent_paid / goal_done` |
| `flag_false` | `name` | 标志为假 | 同上 |
| `day_is` | `value` | 当前天等于 | `day` |
| `day_gte` | `value` | 当前天 ≥ | `day` |
| `counter_eq / _gte / _lte` | `name`, `value` | 计数比较 | `sold / sold_<item> / stockouts / leftover / protection / rep(浮点用 `rep_*`)` |
| `money_gte / _lte` | `value`（分） | 手头现金比较 | `money` |
| `price_cmp` | `item`, `op`, `value`（分） | 某品项当前价格比较（原 `egg_price <= 400`） | `items[].price_key` |
| `stock_gte` | `ingredient`, `value` | 原料库存 ≥ | `ingredients[].stock_key` |
| `can_make` | `item`, `value` | 能否做出 N 份（按 consumes） | 派生 |
| `credit_outstanding` | — | 有未清偿赊账 | `commitments` |
| `rent_short` | — | 手头 < 房租 | 派生 |
| `any` / `all` | `of: [predicate]` | 组合（避免重复写多条件） | — |

实现方式：`const PREDICATES := {"flag": Callable(...), ...}`，每个签名 `func(state, args) -> bool`。新增谓词 = 一处注册 + 一条单测。

---

## 7. effect 注册表

| op | args | 语义 |
|---|---|---|
| `money` | `value`（分，可负） | 手头现金增减 |
| `income` / `cost` | `value` | 当日账本收入/成本增减 |
| `rep` | `value`（float） | 口碑增减，内部仍按 `rep_clamp` 上限 |
| `stock` | `item`(原料 id), `value`, `require?` | 原料增减；`require` 不足则选项失败 |
| `sold` | `item`, `value` | 销量计数 |
| `flag` | `name`, `value` | 置标志 |
| `rent_cut` | `value` | 房租减免 |
| `queue_customer` | — | 把当前客人放回队列（老周拒绝批发单） |
| `log` | `text` | 写当日账本行（`text` 支持 `{¥}`） |
| `story` | `text` | 写结局回读 |
| `flash` | `text` | Toast |

未注册的 `op` 启动即报错。

---

## 8. 启动校验（必须）

1. **键覆盖**：`balance.json` 中不存在但代码 `_b()` 用到的键 → warning；数据引用了不存在的 balance 键 → error。
2. **引用完整性**：`consumes` / `price_key` / `stock_key` / `guest` / `item` / `event` 的引用都能解析。
3. **注册表完整性**：每个 `predicate.id`、`effect.op` 已注册。
4. **未知字段**：JSON 中出现 schema 未定义的键 → error（防拼写错误静默生效）。
5. **唯一性**：`items[].id`、`events[].id`、`guests[].id`、`bonuses[].id`、`endings[].id` 不重复。
6. 校验失败时退出码非 0，并打印 `文件:路径 → 问题`，便于 CI/脚本直接判定。

---

## 9. 迁移与验收

- **等价性**：用默认数据文件跑 `econ_sim --runs 200`，输出必须与 `production/qa/econ-golden.tsv` **逐字段一致**；6 张界面截图逐像素一致（或允许仅抗锯齿差异）。
- **迁移顺序**：`bonus` → `endings`（条件最少）→ `events` → `guests` → `items`（牵动 UI 最多）。每步都可单独回滚。
- **UI 同步**：`items` 迁移必须同时处理 4 项以上的账本高度与 `compact` 短标签；建议先用"4 品项 + 5 原料"做压力数据。
- **P1 不做**：营业中改价/补货、通用表达式、可视化编辑器。

---

## 10. 与 v2.0 规格的衔接点

Product v2.0 出来后，只需确认以下 5 个设计决策，即可填入数据而不用改 schema：

1. 品项数量与消耗关系（是否出现"一对多"或"赠品"）
2. 街坊在 7 天循环里的排期（`appears.day/slot` 是否够表达）
3. 结局轴（账/街/自己）是否需要"数值阈值"型条件（可能需要新增 2–3 个 predicate）
4. 事件是否要"可预期"（连续多天同一事件是否需要 `cooldown` 字段）
5. 附加目标是否按天固定（当前按天 match；若改为池化，`bonus.json` 加 `pools` 即可）
