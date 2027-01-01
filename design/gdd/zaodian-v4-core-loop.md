# 《早点》v4.0 核心循环重构方案（草案 · 待确认）

- 日期：2027-01-01
- 状态：草案（确认后再改代码与数据）
- 适用范围：`overseas/en`（Early Bird 英文版）先行落地；中文 `master` 随后按同一数据同步
- 依据：`design/gdd/game-concept.md`（四大支柱）、`zaodian-v2.2-packaging-addendum.md`（蒸笼/打包出餐）、`data/content.json`、`data/balance.json`、`tools/econ_sim.gd`

---

## 0. 一句话结论

**砍掉「6 关闯关 + 18 枚印章 + 跨关结转 + 每日承诺 + 5 品项 + 10 事件 + 4 种街坊承诺」，回到概念原点的「一局 7 天连续经营」：3 品项、5 种天气/客流、3 位街坊（统一「预留」承诺）、1 个口碑、2 次交租、4 个结局。**

保留的三根支柱不变：**账本说话、街坊会记住、简单的手深的局、结局长出来**。

---

## 1. 现状盘点与诊断

### 1.1 当前堆叠的系统（v3.0，18 天 = 6 关 × 3 天）

| 模块 | 现状 | 问题 |
|---|---|---|
| 关卡结构 | 6 关 × 3 天，选关页 + 3 印章/关（共 18 印）+ 解锁品项 | 同一个 3 天循环重复 6 次；玩家为「拿印」玩，而不是「把日子过好」 |
| 跨关结转 | 30% 现金结转 + 口碑钳制 + 街坊关系 + 生料继承（封顶 10/10）+ 打包清零 + 熟客加成 + 关前快照/失败重试 | 一整套只为关卡衔接服务；每关重新开张，节奏被切碎，玩家感知弱 |
| 目标体系 | 13 种 `goal type`（`rent_paid / total_sold / min_rep / min_end_cash / nostock_days_min / nostock_streak / total_gross / guest_* / daily_commit_done_min / event_survived`） | 与「每日承诺」功能重叠，每关同时看主目标 + 2 印章 + 房租，注意力从做早餐变成填 KPI |
| 每日承诺 | Volume / Margin / No Stockouts 三选一，带现金/口碑/减租奖励 | 同一天内又加一层 KPI + 三套判定 + 奖励结算；与印章重复 |
| 品项 | 5 品项（多出 Double Egg / Double Bacon，5s 蒸时、原料×2，1-4/1-5 逐关解锁） | 双料只是同一原料翻倍，决策差异薄，却带来解锁门控、5 套价格/库存/权重/按键 |
| 事件 | 10 个（rain / rival / friends / exam / cold / supply / inspection / delivery_late / rush_hour / clear），含纯罚款（inspection $5）、纯成本上涨（supply ×1.4）、一次性选择（delivery_late） | 罚钱/加成本事件不可预警也不改变决策，违反反支柱「不做彩票」；rival 与 rain 效果重叠；rush_hour 带独立 `event_survived` 目标 |
| 预报 | accuracy 0.7 + 多套文案 | 70% 准确度让「读街」变成猜谜，备货决策无法复盘 |
| 街坊承诺 | 4 种机制：王阿姨每日预留 1 蛋、老周每日批发 5 BEC、学生限时折扣、老李借款 $6 还 $8；外加小陈「口头承诺」特殊流 | 4 套独立规则引擎（预留 / 折扣 / 借贷 / 口头）+ 各自的 reward/breach/flag/客流附加，代码与 UI 都是特例 |
| 口碑 | start 2.5；每单 +0.05、定价奖惩 ±0.5、断货/失客、奖励、保护（protect_chance 50%）、小费概率 8% | 变动来源太多且多为隐藏微调，玩家看不懂口碑为什么涨跌 |
| 结局 | 5 个条件结局（rent / commitments_done / commitments_broken 排列组合） | 条件与中段系统耦合（折扣/借贷也算承诺），回读复杂 |
| 经济杂项 | 小费、保护金、摊位费、3 天成本系数、day3_cost、price_shock、bonus_* 等 56 个 balance 键 | 多数是旧版单局/关卡遗留杠杆，新结构下用不到 |

### 1.2 诊断

1. **系统在互相补偿**：关卡印章补偿每日承诺，跨关结转补偿关卡割裂，街坊附加奖励补偿承诺玩法太薄——每加一层，可解释性就掉一截。
2. **玩家每 3 天重启一次**：概念里「7 天把日子过好」的累积感被 6 次开张切碎，账本上的因果（第 2 天多进的那筐蛋、第 3 天给街坊留的那份）留不下来。
3. **操作层（蒸→打包→出餐）已经是好核心**：30 秒手感成立，不需要再加系统，反而需要把周围噪音删掉，让账本与街坊重新成为主角。

---

## 2. 新核心循环（v4.0）

### 2.1 三尺度

- **30 秒 · 一份早餐**：看队伍下一单 → 按 `1/2/3`（或空格）上笼 → 蒸好自动进打包区 → 整单匹配自动出餐收钱 → 账本即时记一笔（收入 / 成本 / 口碑）。
- **3 分钟 · 一天**：看今日天气 + 明日预报 + 街坊托付 → 调 3 个品项价格、备蛋/培根 → 开张（高峰期应对、可预蒸进打包区）→ 收摊对账（收入、成本、剩货、承诺、手头现金、房租进度）→ 次日。
- **约 20 分钟 · 一周（7 天）**：Day 3 第一次交租 $60；Day 7 最终交租 $115 → 结算结局（账 × 街，身份由口碑定）→ 回读这一周的三条线（账 / 街 / 自己），一键重开换打法。

### 2.2 一天流程（固定三阶段）

```
PREP（备货）            SERVICE（营业）              SETTLE（收摊）
─────────────────       ─────────────────            ─────────────────
今日天气 + 明日预报      顾客按日客流上限到店          今日收入 / 成本 / 剩货
（街坊托付：接受/婉拒）   3 格蒸笼（1/2/3 上笼）        卖出台账（3 品项）
3 品项定价 ±             打包区不限量，整单出餐         街坊承诺逐条兑现/违约
蛋 / 培根 备货 ±        耐心 14s，断货/超时离开       手头现金 / 房租进度
[Open：摊位费 $3]       按键 / 点击均可               → 次日（或交租 / 结局）
```

- 删掉每日承诺三选一、删掉跨关结转提示、删掉「新元素解锁」说明、删掉选关/印章。
- HUD 左上：`Cash $xx.xx` / `Day 2/7 · Rain`；账本顶部一行目标只显示：`Rent Day 3: $60 (1 day left)` + 当前承诺状态（简明）。

### 2.3 一周节奏表（Day 1–7）

| 天 | 客流基数 | 天气 / 事件 | 当日新内容 | 街坊托付（备货时接受/婉拒） | 房租 |
|---|---|---|---|---|---|
| 1 | 8 | Clear | 教学：蒸笼 → 打包 → 整单出餐 | — | — |
| 2 | 10 | **Rain**（D1 收摊已预报） | 读预报：雨天人少（×0.7）原料贵（×1.2） | **Mrs. Alvarez**：每天留 1 个 Egg Bagel（D2–D7） | — |
| 3 | 10 | Clear | 第一次交租 | （延续 Alvarez） | **$60** |
| 4 | 12 | **Cold Snap**（D3 预报） | 口味偏移：Egg×1.5 / Bacon×0.6 | **Big Mike**：工班每天留 2 个 BEC Bagel（D4–D7） | — |
| 5 | 12 | **Finals Week**（D4 预报） | 口味偏移：BEC×2.2 | — | — |
| 6 | 14 | **Morning Rush**（D5 预报） | 高峰日：客流×1.35、到店间隔×0.75 | **Nurse Chen**：今天留 1 个 BEC Bagel（一次性） | — |
| 7 | 12 | Clear | 最终交租 + 结局 | — | **$115** |

- 天气/事件共 **5** 个：`clear / rain / cold / finals / rush`；全部提前一天 100% 准确预报。
- Day 3 交不上 $60 不立刻结束：账本记欠租（后续天数现金先补租，或按「未交租」处理到 Day 7 结局判定）。规则简化：**交租日收摊时，若手头现金 ≥ 租金则自动扣除并标记 rent1/rent2 paid；不足则欠着，不额外罚息**，结局按最终是否两期都交清判定（也可只按最终 rent2 判定）。

---

## 3. 保留 / 简化 / 删除 总表

| 系统 | 处置 | 说明 |
|---|---|---|
| 蒸笼 3 格 + 打包区不限量 + 队首扫描整单出餐 + 空格补缺 | **保留** | 30 秒手感所在；规则沿用 v2.2 增补 |
| 3 品项（Egg / Bacon / BEC） | **保留** | 蒸时 3 / 3 / 4s，成本 1 蛋 / 1 培根 / 1 蛋+1 培根 |
| 定价 ± + 需求价格弹性（0.8） | **保留** | 定价不再影响口碑 |
| 每日备货（蛋 / 培根）+ 剩货浪费 | **保留** | 生料自然滚存到次日，无封顶/横继承规则 |
| 3D 街景 / 账本 UI / 天气表现 | **保留** | 不改美术与布局骨架，只删模块 |
| 天气/事件 | **10 → 5** | 删 `rival / friends / exam(并入 finals) / supply / inspection / delivery_late / rush_hour` 独立事件；保留 `clear`（基线）+ `rain / cold / finals / rush`；全部 100% 预报 |
| 预报 accuracy 0.7 | **删除** | 预报=明天的确定天气，读街可复盘；文案统一一句 |
| 品项 Double Egg / Double Bacon | **删除** | 5 → 3；按键 4/5、双品项行、解锁门控全部去掉 |
| 街坊承诺 | **4 套 → 1 套「预留」** | 只保留「每天/今天留 N 份给街坊」；删折扣、借贷、批发折扣、小陈口头特殊流 |
| 街坊 | **5 → 3** | Mrs. Alvarez（D2–D7 每日 1 Egg）、Big Mike（D4–D7 每日 2 BEC）、Nurse Chen（D6 一次性 1 BEC）；删 Zoe 折扣与 Leo 借贷 |
| 承诺奖励/违约 | **统一** | 每次兑现：口碑 +0.1、次日客流 +2（可配）；违约：口碑 −0.3、该承诺终止；无 flag 组合判定，只累计 `promises_kept / promises_broken` |
| 口碑 | **简化** | 初始 3.0，范围 1.0–5.0；只由「失客 −0.15/人」「承诺兑现 +0.1」「违约 −0.3」驱动；删每单 +0.05、定价奖惩、小费、保护 |
| 小费 / 保护 / 奖励金 / 摊位费杂项 | **删除** | 小费（随机 $2）、protect_*、bonus_* 全删；`daily_cost` 摊位费 $3 保留 |
| 每日承诺三选一 | **删除** | 与目标重复，且增加每日弹窗与奖励结算 |
| 关卡 / 选关 / 3 印章 / 18 印 | **删除** | 6 关 → 1 个 7 天单局；结算卡只保留结局回读 |
| 跨关结转 / 关前快照 / 失败重试 / 生料封顶 10 | **删除** | 不再有关卡边界；失败=结局「Closed Up」，标题页可重新开档 |
| 13 种 goal type / `level_goals.gd` | **删除** | 不再有 per-level goals；结局判定改为 3 个数：`rent_paid`、`promises_kept`、`rep` |
| 结局 5 个条件组合 | **4 结局 × 3 身份** | `Corner's Word` / `Holding On` / `Saved by the Street` / `Closed Up`；身份由口碑决定（Craftsperson ≥3.8 / Ordinary Joe ≥3.0 / Business Mind <3.0） |
| 存档 | **简化** | 单档 `user://zaodian_save.json`：当前局进度（day、cash、rep、stock、prices、promises、rent_paid）+ 标题页 继续/重新开档 |

---

## 4. 规则细则（v4.0）

### 4.1 品项与价格

| id | 名称（EN） | 原料 | 成本（初始） | 蒸时 | 基础价 | 价格范围 |
|---|---|---|---:|---:|---:|---|
| `egg` | Egg Bagel | 1 egg | $1.20 | 3s | $5.00 | $3.50–$7.00（±$0.50 步进） |
| `meat` | Bacon Bagel | 1 bacon | $2.20 | 3s | $5.00 | $3.50–$7.00 |
| `mixed` | BEC Bagel | 1 egg + 1 bacon | $3.40 | 4s | $6.00 | $4.50–$8.00 |

- 顾客点单权重：按当日天气 bias 归一化（finals：mixed×2.2；cold：egg×1.5、meat×0.6；其余均 1.0）。
- 需求价格弹性：`price_elasticity = 0.8`（沿用现公式：价格高于基础价则客流按弹性下降，反之上升；不再影响口碑）。

### 4.2 天气 / 事件（5 个）

| id | 名称 | 客流 | 原料成本 | 口味 bias | 预报 |
|---|---|---:|---:|---|---|
| `clear` | Clear | ×1.0 | ×1.0 | 全 1.0 | 晴朗 |
| `rain` | Rain | ×0.7 | ×1.2 | 全 1.0 | "Rain tomorrow — fewer people, pricier eggs & bacon." |
| `cold` | Cold Snap | ×1.1 | ×1.0 | egg 1.5 / meat 0.6 | "Cold snap tomorrow — Egg bagels will sell, Bacon slows." |
| `finals` | Finals Week | ×1.0 | ×1.0 | mixed 2.2 | "Finals tomorrow — BEC bagels will be in demand." |
| `rush` | Morning Rush | ×1.35（间隔 ×0.75） | ×1.0 | 全 1.0 | "Morning rush tomorrow — extra commuters, faster queue." |

- 预报：每天收摊自动显示明天的天气文案（100% 准确）；Day 1 开局即显示当日天气。
- 删除事件自带 fee / bonus / choice；`supply / inspection / delivery_late / rival / friends / exam` 全部移除。

### 4.3 街坊承诺（统一「预留」）

- 形态：`{guest, offer_day, duration: daily|today, reserve: {egg, bacon}, until_day}`。
- 规则：备货阶段弹出请求（附「接受 / 婉拒」）；**接受后每天自动从可售库存锁定 `reserve` 份原料**（锁定部分不计入可卖，成本已按备货支付）。当天街坊到店（按固定 arrival_index）时若预留仍在 → 兑现当日承诺：`口碑 +0.1`、次日客流 `+2`（Day 7 不生效）、账单回读一条；若当天因原料不足未能预留 → 违约：`口碑 −0.3`、该承诺终止。
- 名单：

| 街坊 | 请求日 | 内容 | 期限 |
|---|---|---|---|
| Mrs. Alvarez | Day 2 | 每天留 1 个 Egg Bagel 给孙子 | daily，Day 2–7 |
| Big Mike | Day 4 | 工班每天留 2 个 BEC Bagel（无折扣） | daily，Day 4–7 |
| Nurse Chen | Day 6 | 今天留 1 个 BEC Bagel（夜班前吃） | today，一次性 |

- 不占正式承诺上限（原「最多 2 个承诺」的限制取消，最多同时 2 个 daily + 1 个 today，天然受库存约束）。
- 删除：Zoe 折扣、Leo 借贷、小陈口头承诺/流失系统、`guest_relations` 字典、`extra_customers_day` 等字段。结局只读 `promises_kept` / `promises_broken` 计数。

### 4.4 口碑

- 初始 `rep_start = 3.0`，范围 `[1.0, 5.0]`。
- 变化来源仅三条：失客（耐心耗尽）`−0.15/人`；街坊承诺兑现 `+0.1/天`（一次性 +0.1）；街坊承诺违约 `−0.3/次`。
- 口碑用途：结局身份称号；不做客流系数、不做定价奖惩、不参与房租。
- 删除：`serve_rep_base / price_rep_bonus / price_rep_penalty / out_of_stock_rep / leave_rep(旧0.4) / tip_chance / tip_amount / protect_* / bonus_*`。

### 4.5 房租与结局

- 交租节点：Day 3 收摊 `$60`、Day 7 收摊 `$115`。交租日现金足够则自动扣除并记 `rent_paid`；不足记欠租（`rent_paid = false`），不罚息、不立刻结束。
- 结局判定（Day 7 收摊）：

| 条件 | 结局 | 说明 |
|---|---|---|
| rent_paid 且 promises_kept ≥ 2 | **The Corner's Word** | 账过了，街也记住了你 |
| rent_paid 且 promises_kept < 2 | **Holding On** | 账过了，但街还没认识你 |
| !rent_paid 且 promises_kept ≥ 2 | **Saved by the Street** | 差一口气，街坊凑钱把你留下 |
| !rent_paid 且 promises_kept < 2 | **Closed Up** | 收摊，街还没来不及记住你 |

- 身份（回读卡第三行）：`Craftsperson`（rep ≥ 3.8）/ `Ordinary Joe`（3.0 ≤ rep < 3.8）/ `Business Mind`（rep < 3.0）。
- 回读三行：账（`Gross $X · rent paid/unpaid · cash $Y`）、街（`Mrs. Alvarez / Big Mike / Nurse Chen` 逐条结果）、自己（身份 + 口碑）。

### 4.6 存档

- 单档 `user://zaodian_save.json`：`day`、`cash`、`rep`、`stock_egg/stock_bacon`、`prices`、`promises`（列表）、`rent1_paid/rent2_paid`、`promises_kept/broken`、`completed/ending_id`。
- 标题页：有未完成存档时显示 `Enter: Continue · R: New Run`；删掉选关页、关卡解锁、印章记录、跨关快照。

---

## 5. 数值表（balance v4 初始值，待 200-seed 模拟校准）

| 键 | 值 | 说明 |
|---|---:|---|
| start_money | 45.0 | 与现版一致 |
| daily_cost | 3.0 | 每日摊位费 |
| days | 7 | 单局长度 |
| rent_day1 / rent1 | 60.0 | Day 3 交租 |
| rent2 | 115.0 | Day 7 最终交租 |
| egg_cost / egg_price | 1.2 / 5.0 | 沿用 |
| bacon_cost / bacon_price | 2.2 / 5.0 | 沿用（代码字段仍为 meat_* 或重命名） |
| mixed_price | 6.0 | 沿用 |
| start_stock_egg / start_stock_meat | 8 / 6 | 沿用 |
| max_stock | 30 | 沿用 |
| gap | 2.0 | 到店间隔基数（秒） |
| patience | 14.0 | 沿用 v3 调平值 |
| price_elasticity | 0.8 | 沿用 |
| rep_start | 3.0 | 新 |
| leave_rep | 0.15 | 新（原 0.4 + out_of_stock 0.3 分摊） |
| promise_rep_keep / promise_rep_break | 0.1 / 0.3 | 新 |
| promise_extra_customers | 2 | 兑现后次日加客 |
| weather_rain_cust / weather_rain_cost | 0.7 / 1.2 | 沿用事件参数 |
| weather_cold_egg / weather_cold_meat | 1.5 / 0.6 | 沿用 |
| weather_finals_mixed | 2.2 | 沿用 |
| weather_rush_cust / weather_rush_gap | 1.35 / 0.75 | 沿用 rush_hour |
| 日客流表 | D1..D7 = 8,10,10,12,12,14,12 | 写在 content.json 的 `schedule` |
| music_volume / sfx_volume / shop_name | 不变 | |

- 初始预算验算（Day 1 晴天 8 客）：3 品项均价 $5–6，成本约 $1.2–3.4 → 单份毛利约 $2.8–3.8；8 客约卖 7–8 份 → 日毛利约 $20–28，扣摊位费 $3；Day 1 手头约 $45 + $18–25 = $63–70；Day 2 雨（10×0.7=7 客，成本×1.2）约 +$15；Day 3 晴天 10 客约 +$22 → Day 3 交租 $60 后约剩 $40–50；后续 4 天（含 rush 14 客）约 +$80–100 → Day 7 交租 $115 可及但需要定价/备货别犯大错。**具体通关率与结局分布由 `econ_sim` 200 seeds 校准（目标：好打法通关 60–75%，中间/差打法 0–15%）。**

---

## 6. 数据与代码改造清单

### 6.1 `data/content.json`（schema v3，约 1148 行 → 约 350 行）

- 保留：`items`（3 项）、`steamer`、`weather`（5 项，取代 `events`+`event_pools`）、`guests`（3 位 + 3 条预留承诺）、`schedule`（7 天：`{day, customers, weather, rent, promises_offer}`）、`endings`（4 个 + 身份 3 档）、`shop`（店名等）。
- 删除：`daily_commitments`、`forecast`（独立表）、`carryover`、`chapters`、`event_pools`、`events` 中 5 个旧事件、`guest_commitments` 的折扣/借贷/批发字段、`double_egg/double_meat` 品项、`endings` 旧 5 条。

### 6.2 代码

| 文件 | 处置 | 预计 |
|---|---|---|
| `src/level_goals.gd` | **删除**（13 种目标判定 → 结局判定 4 条规则内联到 main） | −256 行 |
| `src/main.gd` | 删关卡模式/结转/快照/重试/每日承诺/折扣/借贷/小费/保护/异事件；保留 3 品项服务逻辑；新增 7 天 schedule、天气、3 街坊预留、结局判定 | 约 −800 行 |
| `src/ui/game_ui.gd` | 删选关页、印章、每日承诺块、结转预览、关卡结算按钮；保留账本/备货/服务/收摊/结局 | 约 −400 行 |
| `src/save_manager.gd` | 简化为单局存档 | 约 −30 行 |
| `tools/econ_sim.gd` | 简化为 7 天单局模拟（好/中/差 3 策略 + 200 seeds），删除 campaign/level 模式 | 约 −400 行 |
| `tools/level_check.gd` | 按 v4 规则重写（约 209 项 → 约 70–90 项） | 重写 |
| `tools/verify/cases/*` | 清理关卡/结转/承诺折扣借贷相关断言，改为 v4 状态断言 | 更新 |
| `production/qa/golden/*` | 重新冻结英文版基线 | 重冻结 |

### 6.3 分阶段实施

1. **数据与模拟**：写 `content.json` v3 + `balance.json` v4 → 改 `econ_sim.gd` → 200 seeds 跑通关率/结局分布，微调租金/客流/耐心（只动 balance，不加规则）。
2. **核心代码**：`main.gd` 7 天 schedule + 天气 + 3 街坊预留 + 结局；删旧系统；`game_ui` 删模块 + 文案。
3. **回归与发布**：重写 `level_check` / verify cases → golden 重冻结 → `tools/verify.sh`、golden check 全绿 → 英文版 Web 重导出发布 CF（减包流程复用）。

---

## 7. 验收标准（待确认后细化）

- 一局 7 天完整可玩，无软锁；Day 3/Day 7 交租与 4 结局均可达。
- 好打法 200-seed 通关（rent_paid）60–75%，中间打法 ≤15%，差打法 ≤5%；4 结局均有出现。
- 「街坊会记住」闭环：接受 Alvarez → 每日预留可见 → 兑现次日 +2 客/口碑 +0.1 → 结局回读出现她的原话；违约 → −0.3 且承诺终止。
- 读街：5 种天气都有 100% 预报，且各自可指导备货/定价（rain 少进、cold 多蛋少肉、finals 多 BEC、rush 提前预蒸）。
- 玩家不看说明能说出「今天赚/亏、为什么、明天怎么办」；单日 60–90s，整局 15–20 分钟。
- 代码/数据删除完成：`level_goals.gd` 删除，`content.json` ≤ 400 行，`balance.json` 键数 ≤ 35；Web 包同步重导并重新发布。

---

## 8. 待确认决策点（默认按推荐项）

1. **结构**：推荐 **7 天单局 + 2 次交租**（回归概念原点）；备选保留 6 关但删印章/承诺/跨关。
2. **品项**：推荐 **3 品项**（Egg / Bacon / BEC），砍掉双蛋/双培根；备选保留 5 品项但全时段开放。
3. **街坊承诺**：推荐 **只保留「预留」单机制** + 3 位街坊（Alvarez / Big Mike / Nurse Chen），砍折扣/借贷/口头小陈；备选保留 5 位但都改成预留。
4. **结局**：推荐 **4 结局（账 × 街）× 3 身份（口碑）**；备选保留 5 结局旧文案。
5. **每日承诺 / 印章 / 跨关结转**：推荐全部删除；如希望保留「每日三选一」，可只保留其中一档（如 Volume）作为可选挑战，不进通关判定，需确认。
