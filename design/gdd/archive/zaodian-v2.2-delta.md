> 归档说明：归档日期 2026-12-14 ｜ 状态：superseded ｜ 替代文档：design/gdd/zaodian-v2.2-packaging-addendum.md、design/gdd/zaodian-v3-levels-spec.md

# v2.2 Delta：排期改为 M-E → M-C → M-D

- 日期：2026-12-14
- 状态：已确认（2026-12-14），执行层按此修订
- 依据：`zaodian-v2.2-spec.md` + 主人 2026-12-14 的排期调整
- 结论：**先做 M-E（固定店名 + 蒸笼）可行，且不会让 M-D 返工**，前提是 M-E 把"可点/可蒸集合"抽成 6 个 hook，而不是把 5 个品项写死。

---

## 0. 一句话

M-E 在"无主推"下先跑通蒸笼：**5 个品项全部可蒸、顾客可点任意品项**；主推相关的限制全部推迟到 M-D。M-D 只改 hook 的返回值和 PREP UI，不改蒸笼循环。

---

## 1. M-E 去掉主推依赖的规则修订

### 1.1 可蒸 / 可点集合 = 全部 5 个品项

- 新增单一事实源：

```gdscript
func _orderable_items() -> Array[String]:
    # M-E：返回全部可用品项
    # M-D：返回 main_push
    return ["egg", "meat", "mixed", "double_egg", "double_meat"]
```

- `_can_steam(item_id)` = `_orderable_items().has(item_id)` + 空格 + 原料够。
- `_build_customers()` 的订单池 = `_orderable_items()`。
- PREP 价格行可见性 = `_orderable_items().has(item_id)`。
- 键位提示文本由 `_orderable_items()` 生成。

### 1.2 顾客订单

- M-E：5 个品项都可被点到，按 `menu_weight`（0.32/0.28/0.22/0.10/0.08）归一化抽取。
- 不做"未主推不出现"的过滤；`main_push` 变量在 M-E 不存在或为空，`_orderable_items()` 不读它。

### 1.3 PREP

- M-E 显示 **5 个价格行 + 2 个备货行**（与 v2.0 一致），没有"今日主推"chip 区。
- 不加"承诺-主推冲突"红字（M-D 才有）。
- 蒸笼状态/按键提示在 SERVICE 出现。

### 1.4 键位

- `1–5` 全部可上笼；没有"今天没主推"的 no-op 分支。
- `空格` = 蒸队首缺的下一份；无主推过滤。
- 非主推 toast `今天没主推{item}` 在 M-E 不触发（M-D 才启用）。

### 1.5 AC 标记（哪些推迟到 M-D）

| AC | 生效版本 | 说明 |
|---|---|---|
| AC-F1–F4（固定名） | M-E | |
| AC-S1–S3、S5–S14（蒸笼核心） | M-E | |
| **AC-S4（非主推按键 no-op）** | **M-D** | M-E 无主推 |
| AC-I1–I5（预留/老周/王阿姨/零断货/回收） | M-E | |
| **AC-I6（只有主推能蒸）** | **M-D** | |
| AC-I7（delivery_late 压蛋上限） | M-E（无主推版） | 断言"上笼蛋品项在 4 份后失败"，不提主推 |
| AC-M1–M8（主推） | M-D | 整组推迟 |
| R-1–R-5、E-1–E-4 | M-E 按 §3 调整 | M-D 后再按 v2.2 原表复验 |

---

## 2. 小陈（M-C 接入，规则不变）

- **M-E 不实现小陈**；她在 M-C 才出现。
- M-C 时仍是"无主推"环境：小陈的订单 1 蛋肠 + 1 肉肠永远在可点集合里，**不会因主推缺品项而 lost**。
- 她的 lost 只有两种原因：蒸笼出不来（缺料/满格/来不及）或耐心耗尽。
- v2.2 §2.5⑥ 的"主推里没有她点的品项 → chen_lost"**在 M-D 才生效**；M-C 的 AC-N4 标记为 M-D。
- 她的 1 蛋肠 + 1 肉肠仍必须经蒸笼；第 3 天 +2 客流不变。

---

## 3. M-E 验收口径（无主推版）

无主推时 5 个品项都可被点，蒸笼只有 3 格，预蒸"猜对品项"的难度更高。M-E 的目标区间比 v2.2 原表略放宽：

| 指标 | 好打法（M-E） | 差打法（M-E） | M-D 后回到 |
|---|---|---|---|
| 离开率 `leave_rate` | ≤12% | 30–45% | ≤10% / 25–40% |
| 浪费 `waste_units` | ≤3/天 | 4–8/天 | ≤2 / 3–6 |
| 零断货达成 | 55–75% | 15–35% | 60–80% / 20–40% |
| 蒸笼利用率 | 60–80% | 30–50% | 同左 |
| 平均等待 | ≤4.5s | 6–9s | ≤4s |
| 房租 `rent_pct` | ≥80% | ≤20% | 同左 |
| 整体破产 | 10–30% | — | 同左 |

- 房租仍是总门禁；若 M-E 好打法 <80%，先调耐心/蒸时/格数，不要先动房租。
- M-D 收窄到 2 个主推后，再按 v2.2 原表复验；若复验不过，优先调 `time_by_item` 与 `patience`，不要回退主推。

---

## 4. 顺序与返工判断

### 4.1 结论

**不会返工**，前提是 M-E 现在就按下面 6 个 hook 写；否则 M-D 会把"5 个品项写死"的地方全部翻一遍。

### 4.2 最小预留设计（6 个 hook）

1. `_orderable_items() -> Array[String]`：唯一可点/可蒸集合。
2. `_can_steam(item_id) -> bool`：只调 `_orderable_items()` + 空格 + 原料。
3. `_build_customers()`：订单池用 `_orderable_items()`。
4. PREP 价格行 `visible`：用 `_orderable_items().has(item_id)`。
5. 键位提示文本：由 `_orderable_items()` 生成，不硬编码 `"1–5 上蒸笼"`。
6. `_commitment_item_available(item_id) -> bool`：M-E/M-C 恒 `true`；M-D 改为 `main_push.has(item_id)`，用于承诺-主推冲突警告。

### 4.3 M-D 的改动面（只增不改循环）

- `_orderable_items()` 返回 `main_push`。
- `_commitment_item_available()` 改为查主推。
- PREP 新增"今日主推"chip 区 + 冲突红字 + 一键调整。
- 未主推价格行隐藏（复用已有的 `visible` 绑定）。
- AC-S4 / AC-I6 启用；AC-M1–M8 启用。
- **不改**：蒸笼 3 格、蒸制/自动出餐循环、预留、老周/王阿姨、浪费统计、`stockouts` 原因。

### 4.4 唯一红线

- M-E 不要把 `["egg","meat","mixed","double_egg","double_meat"]` 写死在 `_can_steam`、`_build_customers`、`_refresh_prep` 三处；必须走 `_orderable_items()`。
- 键位提示不要写死；M-D 只换数据源，文案自动收窄。

---

## 5. M-E 可直接用的 AC 子集

- AC-F1–F4：固定店名。
- AC-S1–S3、S5–S14：蒸笼核心（去掉 S4）。
- AC-I1–I5、I7（无主推版）：预留、老周/王阿姨、零断货、回收、delivery_late。
- R-1–R-5、E-1–E-4：按 §3 的无主推目标。
- 小陈、主推相关 AC 全部留给 M-C / M-D。

---

## 6. 已确认（2026-12-14）

两点均已于 2026-12-14 确认：

1. **M-E 的每日承诺奖励**：先用 v2.0 的三选一（走量 ¥8 / 毛利 +0.3 口碑 / 零断货房租 −¥8），M-C 再换成三轨补偿。
2. **M-E 的零断货承诺**：按新的 `stockouts`（客人离开才算）判定，奖励仍用 v2.0 的房租 −¥8；M-C 再加剩货回收。
