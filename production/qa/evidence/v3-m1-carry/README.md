# v3.0 M1.1 证据 — 生料跨关继承、打包成品清零

日期：2026-12-14 · 规格 `design/gdd/zaodian-v3-levels-spec.md`（`2f40efd`）
· 截图来自 `--shot`（1280×720 / 640×360）。

## 规则

- 生料（蛋/肉）跨关继承：`next = min(prev_stock, carry_stock_max)`，单独封顶
  **10 蛋 / 10 肉**（`content.json` → `carryover.carry_stock_max`），且不超过全局
  `max_stock`；继承部分已在上一关付过钱，下一关 PREP **不再扣款**。
- 打包区成品不继承：关末先按现有规则计入 `waste_units / waste_cost`，然后清零。
- 金钱 30% 结转、口碑与街坊关系保留不变。
- 继承生料写入 `pre_snapshot`，失败重打恢复到进关前生料；`campaign_state` 与
  `level_records` 落存档，重开游戏保留。

## 截图

| 文件 | 说明 |
|---|---|
| `level-carry-prep-1280.png` / `-640.png` | 1-2 第 1 天 PREP：顶部「继承备货 蛋7 肉3（打包成品已清零）」；蛋备 7 份 · ¥0.00（含继承 7）、肉备 3 份 · ¥0.00（含继承 3）；开门只收出摊费 ¥3.00 |
| `level-carry-select-1280.png` / `-640.png` | 选关预览：「开局资金 ¥63.00（含 30% 结转）· 继承备货 蛋7 肉3 · 继承口碑 3.0」 |
| `level-carry-reload-1280.png` / `-640.png` | 用同一份 `--save` 重开进程后，选关预览仍显示「继承备货 蛋7 肉3」，证明继承库存写入存档并保留 |

## 自动化

- `godot --headless --path . -s res://tools/level_check.gd` → **109 项通过**（原 77 项），
  新增覆盖：首关无继承、通关结转封顶 10/10、打包区关末计入 waste 后清零、
  `campaign` 写入继承生料、下一关开局直接可用且纯继承库存不扣款、
  `pre_snapshot` 含继承生料、失败重打恢复进关前生料、存档往返保留继承字段。
- `tools/golden.sh check` → **通过**：旧单局 `econ-golden.tsv` 与 6 张 1280×720
  截图逐字节一致（生料继承只在关卡模式生效，旧单局 `inherited_* = 0`）。
- `godot --headless --path . -s res://tools/econ_sim.gd -- 5 --campaign` → 正常出表，
  无 SCRIPT ERROR；`--campaign` 串联时第 1 天按「策略备货 + 继承生料」计算，
  只为超出继承的部分扣款。
