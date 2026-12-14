# v3.0 街坊出现修复证据 — 1-2 王阿姨请求 / 预留

日期：2026-12-14 · 修复：`src/main.gd` 街坊 `appear.days` 的 JSON float 比较

## 根因

`data/content.json` 里 `guests[*].appear.days` 是 `[1, 2, 3]`，Godot 的 JSON 解析把
所有数字读成 **float**（`[1.0, 2.0, 3.0]`）。`_guest_appears()` 与 `_build_customers()`
用 `Array.has(day)`（int）判断，Godot 的 `Array.has()` 对 `2` 与 `2.0` 返回 false，
于是 1-2 的街坊永远不会按 `appear.days` 进入队伍：第 2 天的王阿姨请求行虽由
`enabled_guests` 渲染，但王阿姨本人不会出现，预留承诺也就没有可见的兑现/违约对象。

## 修复

- `_apply_content()` 在数据边界把 `appear.days` 归一化为 int；
- `_guest_appears()` 改为逐项 `int(v) == d` 比较；
- `_build_customers()` 复用 `_guest_appears()`（消除重复的 `days.has(day)`）。

## 证据

| 文件 | 说明 |
|---|---|
| `level-1-2-wang-reserve-1280.png` | 1-2 第 2 天 PREP：王阿姨请求「已答应」，预留行「承诺预留：蛋 1 · 肉 0 ｜ 今天可卖 蛋 11 · 肉 10」，备货 12/10 → 预留 1 蛋不可卖 |

自动化：`godot --headless --path . -s res://tools/level_check.gd` → **149 项通过**，
新增 `_check_level_guests` 覆盖：数据边界 int 归一化、1-2 王阿姨第 2 天出现并进队、
答应后预留 1 蛋（不可蒸/不可卖）、缺预留时的开门确认、兑现计入 guest 记录并满足
`guest_specific_fulfilled(wang)` 与 stamp3、违约路径、1-1 无街坊、1-3 wang+student
请求可见且第 2 天两人都进队。
