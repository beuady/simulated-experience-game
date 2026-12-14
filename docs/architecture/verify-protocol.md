# 验收协议：默认不看图，用状态断言与哈希对比（设计稿）

- 状态：设计稿，**未实现**；只新增本文档，未改代码/资产
- 日期：2026-12-14
- 目标：把每轮验收从"跑游戏 + 截 6 张图 + 模型读图判断"改成"跑脚本 + 读 PASS/FAIL 行"，图片只在脚本无法判断时读 1–2 张
- 基线：`dev/1.0.0`（`--state=` 多状态、`tools/shots.sh`、`tools/golden.sh`、`tools/econ_sim.gd` 均已存在）

---

## 1. 原则

1. **模型默认不接收任何图片**；验收证据是文本（PASS/FAIL 行、数值表、哈希）。
2. **图片可以生成，但模型不读**：`golden` 用字节/哈希对比，变化以"哪个文件、差多少字节、变化区域 bbox"的文本形式报告。
3. 图片只在"脚本无法表达"的视觉问题上读，**每次验收 ≤ 2 张**，且优先读缩略图/局部。
4. 一次运行覆盖多状态，**失败即返回非 0**，失败上下文（期望值/实际值/关键字段）直接打印，不附图片。

---

## 2. 可以完全不走图片的验收

| 验收类型 | 现有能力 | 缺口 | 断言内容 |
|---|---|---|---|
| **状态机/流程** | `--state=prep\|commit\|service\|steamer\|steamer_stockout\|settle\|settle_steamer\|settle_guest\|choice\|zhou\|forecast\|ending_*\|level_select\|level_end\|level_fail…` | 无状态转储 | `phase`、`day`、`level_id`、`level_result` |
| **经济数值** | `tools/econ_sim.gd`（`--strategies/--balance/--content/--gaps/--ai/--out/--scenarios`） | 无 | 交租率、破产率、结局分布、按天毛利 |
| **账本/钱/库存** | 运行时字段（`money`/`prices`/`stock_*`/`reserved_*`） | 无转储 | 开门后 `money` 扣减 = 备货成本 + 出摊费 + 事件费；`stock` 扣减 |
| **营业队列** | `queue`、`arrivals` | 无转储 | 队列长度上限 3、首位耐心递减、断货原因计数 `stockout_reasons` |
| **蒸笼（M-E）** | `steamer_slots`、`packed`、`waste_units`、`steamer_busy_time` | 无转储、无时间推进 | 槽位状态 `empty/steaming/ready`、`t_left`、打包数、浪费数 |
| **承诺/街坊** | `accepted`、`declined`、`commitments_done/broken`、`reserved_egg/meat` | 无转储 | 接受后预留生效、兑现/违约计数、次日追加客流 |
| **关卡框架** | `level_errors`、`level_result`、`campaign` | 无转储 | 配置错误为空、结算字段（星级/评级/是否破产） |
| **输入确定性** | `--seed`、`rng` | 无 | 同 seed 两次运行的状态 JSON 完全一致 |
| **日志/错误** | `push_error` 走 stderr；`level_errors` | 无断言 | stderr 无 `SCRIPT ERROR`/`ERROR:`；预期 warning 白名单 |
| **像素级回归** | `tools/golden.sh check`（PNG 逐字节 + TSV diff） | 报告不够"文本化" | 只输出"一致/某文件差异 + 哈希 + bbox + 变化像素数" |

**结论：除"布局溢出、配色/像素风、动效手感"三类，其余验收都能用文本完成。**

---

## 3. 需要新增的两个小能力（各约 60 行）

### 3.1 `--dump-state=<path>`（建议同时加 `--advance=<秒>`）

在 `_apply_state_args()` 之后：

```
--advance=<秒>   以固定步长 1/60 推进（不依赖真实帧率），可多次；
--dump-state=<path>  写 JSON 后 quit(0)；断言失败由 verify.sh 判定
```

JSON 结构（字段直接取自现有运行时变量）：

```jsonc
{
  "phase": "SERVICE", "day": 2, "seed": 1, "speed": 1.0,
  "money": 3820, "rep": 2.7,
  "prices": {"egg": 600, "meat": 600, "mixed": 700, "double_egg": 800, "double_meat": 900},
  "stock": {"egg": 12, "meat": 10},
  "reserved": {"egg": 1, "meat": 0},
  "queue": [{"name": "王阿姨", "kind": "wang", "patience": 8.4,
             "order": {"egg":1}, "served": {"egg":0}}],
  "arrivals_left": 5,
  "steamer": {"slots": [{"state":"steaming","item":"egg","t_left":2.1,"t_total":4.0},
                        {"state":"ready","item":"mixed","t_left":0,"t_total":4.0}],
              "packed": {"egg": 2}, "waste_units": 0,
              "busy_time": 6.4, "stockout_reasons": {"no_stock":0,"steamer_full":1,"wrong_ready":0,"late":0}},
  "commitments": {"daily_id":"volume","daily_done":false,
                  "accepted":[{"id":"wang_keep_egg","days_done":1,"days_broken":0}],
                  "done":1,"broken":0},
  "choice": {"kind":"zhou","options":[{"id":"accept"},{"id":"decline"}],"selected":0},
  "level": {"id":"l1_1","errors":[],"result":{"stars":2,"bankrupt":false}},
  "stamps": {"stamped": 3, "floaters": 2},
  "stderr": []          // main.gd 收集的 push_error/push_warning 文本，verify.sh 再叠加真实 stderr
}
```

- 字段只读导出，不改玩法；`--dump-state` 与 `--shot` 可同时给（截图 + 状态一起产出，但模型只读 JSON）。
- `--advance` 让"蒸笼 4 秒后 ready""耐心到 0 走人"这类时序可断言，不必真等。

### 3.2 `--dump-ui=<path>`（用于布局溢出检测）

在 `ui.build()` + `refresh()` 之后遍历 Control 树：

```jsonc
{"viewport":[1280,720],
 "controls":[{"name":"ledger","rect":[840,0,1280,720],"text":"","clipped":false},
             {"name":"item_row_4","rect":[860,512,1260,540],"text":"双肉肠价","clipped":true}]}
```

断言规则（文本即可判定）：

- 任一 `rect` 超出 `[0,0,1280,720]` → FAIL（溢出）。
- 含文本控件的 `minimum_size` 大于其 `rect` → `clipped:true` → FAIL（截断）。
- 关键面板（账本/选择框/结算卡）两两相交面积 > 0 → FAIL（重叠）。

这让"排版溢出"不再需要人眼看图。

---

## 4. `tools/verify.sh` 设计

### 4.1 目录

```
tools/
  verify.sh                 # 入口
  verify/
    cases/*.case             # 每个文件一组断言（纯文本，易 diff）
    expected/               # 需要固定输入的夹具（可选）
```

### 4.2 case 格式（TSV，一行一个断言）

```
# case           args                                          assert(python 表达式，s=JSON)
prep-default     --state=prep                                  s["phase"]=="PREP" and s["money"]==4500
service-full     --state=service                               s["phase"]=="SERVICE" and len(s["queue"])<=3
steamer-ready    --state=steamer --advance=4.2                 any(x["state"]=="ready" for x in s["steamer"]["slots"])
steamer-full     --state=steamer_stockout                      s["steamer"]["stockout_reasons"]["steamer_full"]>0
commit-vol       --state=commit  --seed=7                      s["commitments"]["daily_id"]=="volume"
zhou-choice      --state=zhou                                  s["choice"]["kind"]=="zhou" and len(s["choice"]["options"])==2
settle-bonus     --state=settle                                s["phase"]=="SETTLE" and s["money"]>=0
ending-survive   --state=ending                                s["phase"]=="ENDING"
level-fail       --state=level_fail                            s["level"]["result"]["bankrupt"]==True
ui-no-overflow   --state=prep --dump-ui                        all(r[0]>=0 and r[1]>=0 and r[2]<=1280 and r[3]<=720 for r in s["ui"]["rects"])
```

（`--state` 清单以 `src/main.gd` 的 `_apply_state_args()` 为准；新增状态时同步加 case。）

### 4.3 运行流程

```
tools/verify.sh                 # 跑全部 case（默认 headless，不渲染）
tools/verify.sh steamer-ready   # 跑单个 case
tools/verify.sh --golden        # 额外跑 tools/golden.sh check（渲染但不读图）
tools/verify.sh --keep          # 保留 /tmp 产物路径便于排查
```

对每个 case：

1. `GODOT --headless --path . -- --state=… [--advance=…] --dump-state=/tmp/verify-<pid>/<case>.json`
2. 捕获 stderr；断言 `SCRIPT ERROR`/`ERROR:` 不存在（白名单 warning 除外）。
3. 用 `python3 -c` 读 JSON 执行 `assert` 表达式（不依赖 jq）。
4. 打印一行。

### 4.4 输出格式（模型只读这个）

```
PASS  prep-default      phase=PREP money=4500
PASS  steamer-ready     slots=ready:1 steaming:1  (advance=4.2s)
FAIL  service-full      queue_len=4 (want <=3) | json=/tmp/verify-8123/service-full.json
FAIL  ui-no-overflow    clipped: item_row_4 rect=(860,512,1260,540) text="双肉肠价" | json=…/ui-no-overflow.json
3 passed, 1 failed, 1 error  (12.4s)
```

- FAIL 行只带**关键差异字段**，不带整份 JSON、不带图片。
- 退出码：`0` 全过；`1` 有断言失败；`2` 环境/启动错误。

### 4.5 golden 的文本化报告（改 `golden.sh check` 的输出）

```
PASS  econ-golden.tsv    sha256=…  2600 行一致
FAIL  shots/prep.png     变化像素 12480 bbox=(96,412,376,468)  旧=a1b2… 新=c3d4…
```

变化区域 bbox 可由 `python3` + Pillow 计算（未安装时退化为"字节不同"）。**模型读到的是 bbox 与像素数，不是图。**

---

## 5. 仍然必须看图的情形与降级做法

| 情形 | 能否脚本判定 | 做法 |
|---|---|---|
| 新面板/新控件是否溢出、截断 | 能（`--dump-ui`） | 先跑 UI 断言；只在断言无法表达"是否好看"时看图 |
| 配色/像素风/美术资产是否协调 | 不能 | `golden` 哈希保证"不该变的没变"；审美判断由 Art Girl 看 **1 张** |
| 动效节奏/手感 | 半能 | `--advance` 在 0/0.5/1/3 秒取 4 个状态断言蒸笼/队列；手感仍建议人看一次 |
| 文本换行/中文断行 | 半能 | `--dump-ui` 报告 `clipped`；必要时只截该控件区域 |
| 整体"第一眼"观感 | 不能 | **只在最终版读 1 张**（640×360 缩略即可） |

降级顺序：**状态断言 → UI rect 断言 → golden 哈希 → 像素 diff bbox → 单张缩略图 → 全尺寸单图**。能用前者就不用后者。

---

## 6. 执行层验收规范（建议写进团队规则）

1. 每轮改动后第一条命令永远是 `tools/verify.sh`；**只读它的输出**。
2. 逻辑/数值改动：`verify.sh` + `econ_sim` 表格，**不产生也不读图**。
3. UI 改动：`verify.sh --golden`；若只有预期内的界面哈希变化，`golden.sh freeze` 后继续，**不读图**。
4. 需要看图的三个条件同时满足才读：①改动是视觉设计；②`--dump-ui` 无法判定；③没有对应 golden。此时**最多读 1 张受影响状态**，优先 640×360。
5. 一次验收读图上限 2 张（含最终版那张）；超过即视为流程错误。
6. 最终交付：`verify.sh` PASS 摘要 + 至多 1 张主界面图；不附 6 张全套。

---

## 7. Token 估算

Claude 图像 token 约为 `宽×高/750`：1280×720 ≈ **1,229 tokens/张**。

| 场景 | 现在的成本 | 协议后 | 节省 |
|---|---|---|---|
| 单轮验收（6 张图） | ≈ 7.4k tokens + 读图推理 | `verify.sh` 输出 ≈ 200–400 tokens | ≈ 95% |
| 10 轮/天 | ≈ 74k + 推理 | ≈ 3–4k | ≈ 70k/天 |
| 30 轮/天 | ≈ 220k | ≈ 10k | ≈ 210k/天 |
| 最终版（1 张缩略） | 6 张 | 1 张 640×360 ≈ 307 tokens | ≈ 96% |

额外收益：状态断言失败时给出的是**具体字段**（`queue_len=4`、`clipped: item_row_4`），比"看一张图猜哪里错"的定位轮次更少——这通常比 token 本身更省时间。

---

## 8. 实现工作量与顺序

| 步骤 | 内容 | 人日 |
|---|---|---|
| 1 | `--dump-state` + `--advance`（main.gd，约 60–80 行） | 0.3–0.5 |
| 2 | `tools/verify.sh` + `cases/*.case`（先覆盖 10–15 个关键状态） | 0.3–0.5 |
| 3 | `--dump-ui` + 溢出/截断断言 | 0.3–0.5 |
| 4 | `golden.sh check` 文本化报告（bbox / 哈希） | 0.2–0.3 |
| 5 | 写进执行层规则与 README | 0.1 |
| 合计 | | **1.2–1.9 人日** |

**可以立刻做的第 1、2 步**只需要 `--dump-state` 与 10 个 case，就能覆盖日常 80% 的验收；第 3、4 步随后补上视觉相关的文本证据。

---

## 9. 边界

- 本协议不改变任何玩法规则与数值；`--dump-state` 只读导出。
- `--advance` 使用固定步长，和真实帧率的差异只影响动效观感，不影响状态断言；手感验收仍需人看一次。
- 若后续引入多语言/分辨率适配，`--dump-ui` 的断言要按视口参数化（`--shot-size=` 已有）。
