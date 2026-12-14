# 《早点》Godot 4.7 UI / HUD 规范 v1.1

引擎：Godot 4.7.2（GL Compatibility）· 基准 1280×720 · `canvas_items` + `expand`
日期：2026-12-13（v1.1：手机方案 A 已定，参数见 §3.2.1）
范围：UI 架构、Theme、字体与资产导入、三态布局、动效、迁移步骤。
不含玩法规则与数值。配色与层级沿用 `web/docs/ui-hud-spec.md` 的结论，本文重写"怎么在 Godot 里做"。

---

## 0. 结论摘要

1. **世界留 `_draw()`，账本 / 结算卡 / 选择框 / Toast 迁到 Control + Theme。** 不是审美问题：`draw_string` + 手算坐标没有悬停、焦点、换行和状态，803 行里大半在补偿这些。
2. **Godot 版的字号其实不小（18–30），小的是层级。** 18/20/22 三档几乎看不出差别，标题只比正文大 6px，红色同时表示成本、目标、主按钮、印章。加固成 5 档 + 3 个语义色就够。
3. **`canvas_items` 会把整个画布等比缩掉**：844×390 手机横屏时 s≈0.54，20px 正文只剩 10.8 设备像素；竖屏 390×844 只剩 6.1。**桌面 ≥960 宽完全够用；手机必须换结构**，见 §3。
4. **字体打包两份**：正文 Noto Sans SC 子集（OFL）、标题/印章/键帽 Fusion Pixel 12（OFL，只允许 12/24/36）。SystemFont 在 macOS 上好看，导出到 Windows/Linux/Web 不保证字面一致。
5. **印章、纸、按钮全用 StyleBoxFlat，不用贴图。** 16×16 图标才用 PNG。4.7 的 `Control.offset_transform_*` 正好用来做按钮按下与印章旋转，容器不会把它重置。

---

## 1. 输入材料核对

- 三张截图（`production/qa/evidence/godot-slice/`）与 `src/main.gd` 一致，数字如下：
  - 账本 `Rect2(840, 0, 440, 720)`，内容区 x 864–1250。
  - 字号：正文 20、次文 18、品名 22、标题 28、收摊标题 30、HUD 26。
  - 行距：账本行 36，流水 30，收摊行 36。
- 当前 Godot 切片与 `web/src` 同步，**不是原型**：只有蛋肠/肉肠两品、豆浆随单送、没有附加目标、营业中不显示蛋/肉余量、没有选择框（王阿姨/小李自动结算）。
  本规格按"要补的三项"写，并把选择框当作**新建组件**；是否恢复玩家选择属于玩法范围，见 §11。
- `_draw_street()` 用常量 `W=1280` 铺背景。`aspect=expand` 在超宽窗口会加宽画布，右侧会露出未绘制区域 —— 改用视口宽度（§3.5）。
- 结算卡绘制后仍调用 `_draw_flash()`，toast 会压在卡片标题上（与 web 版同一个问题）。

---

## 2. 架构：Control + Theme，还是继续 `_draw()`

### 2.1 推荐：混合

| 层 | 用什么 | 内容 |
|---|---|---|
| 世界 | `Node2D._draw()`（保持） | 街景、摊位、人物、订单气泡、金币浮字、蒸汽 |
| UI | `CanvasLayer` → `Control` + `Theme` | 账本、Toast、结算卡、选择框、左上 HUD、起名框 |

理由（按收益排序）：

1. **状态与焦点**：Button 自带 normal/hover/pressed/disabled/focus，4.6 起鼠标焦点与键盘焦点分离；`_draw` 版要自己维护热区、按下态、键盘顺序。
2. **排版**：`Label.autowrap_mode` 处理中文换行，`text_overrun_behavior` 处理截断；容器负责纵向流动。现在的 `_text()` 要 `get_string_size` 自己算右对齐，是因为 `draw_string` 在 `width = -1` 时忽略对齐。
3. **改一次文案不用重算 y**：803 行里最脆弱的就是这个。
4. **可访问性**：4.5 起 Control 接 AccessKit，读屏能读账本；`_draw` 的文字对读屏完全不存在。
5. **主题化**：颜色/字号/StyleBox 集中在一份 `theme`，改一次全站生效；现在颜色是脚本常量，字号散落在 60 个调用点。

代价：多一个 `.tscn`（约 60 个节点）、一份 `theme.tres`，以及数据绑定代码（§2.4）。

### 2.2 场景树

```
Main (Node2D, main.gd)                 ← 玩法状态与输入仍在这里
├── World (Node2D)                     ← 现有 _draw 内容（街景/人物/气泡/浮字）
└── UI (CanvasLayer, layer = 10)
    └── Root (Control, full rect, mouse_filter = IGNORE)
        ├── Hud (VBoxContainer, anchor top-left, offset 32,28)
        │   ├── Money (Label, variation HudBig)
        │   └── DayLine (Label, variation HudSub)
        ├── Ledger (PanelContainer, variation Paper)
        │   │   # anchor_left = anchor_right = 1, offset_left = -440, 上下贴满
        │   └── Margin (MarginContainer, 24,24,24,20)
        │       └── VBox (VBoxContainer, separation = 12)
        │           ├── Header (HBoxContainer)
        │           │   ├── ShopName (Label, Title)
        │           │   ├── Spacer (Control, size_flags_horizontal = EXPAND_FILL)
        │           │   └── Day (Label, Sub)
        │           ├── Rule (HSeparator)
        │           ├── Prep (VBoxContainer, separation = 12)
        │           │   ├── EventBar (HBoxContainer)
        │           │   ├── MenuItem ×3 (VBoxContainer, separation = 4)
        │           │   ├── GoalBlock (VBoxContainer)
        │           │   ├── RentBlock (VBoxContainer)
        │           │   └── OpenButton (Button, variation Primary)
        │           ├── Service (VBoxContainer, separation = 12)
        │           │   ├── SumRow (HBoxContainer)
        │           │   ├── StockRow (HBoxContainer)  ← 3 × StockTile
        │           │   ├── LogList (VBoxContainer)   ← 6 × LogRow（预建，不重建）
        │           │   ├── ProgressBlock (VBoxContainer)
        │           │   └── RentMini (Label, Sub)
        │           └── FooterHint (Label, Micro)
        ├── Toast (PanelContainer, anchor top-center, visible = false)
        ├── Settle (Control, full rect, visible = false)
        │   ├── Scrim (ColorRect, 0.62, mouse_filter = STOP)
        │   ├── PaperShadow (Panel, 偏移 (0,6), 色 paper_edge)   ← 硬阴影
        │   └── Card (PanelContainer, 居中, 宽 760)
        │       └── CardMargin (MarginContainer 40)
        │           └── VBox ... + Stamp (Stamp)
        └── Choice (Control, full rect, visible = false)     ← 新增
            ├── Scrim
            └── Card (PanelContainer, 宽 720)
                └── VBox: Speaker chip / Body(Label) / Options(VBox of Buttons)
```

- `Root` 的 `mouse_filter = IGNORE`，`Ledger` / `Card` / `Scrim` = `STOP`，`Label` 保持默认 `IGNORE`。
- 起名框 `LineEdit` 现在挂在 `Main`（Node2D）下、坐标写死 `(380,330)` —— 移到 `UI/Root` 居中锚点，顺手消掉硬编码。

### 2.3 两方案的账

| 维度 | 继续 `_draw()` | Control + Theme |
|---|---|---|
| 改版工时 | 每加一行改 8 个 y | 改场景/主题 |
| 按钮四态 | 手写 | Theme 免费 |
| 中文换行 | 自己 `get_string_size` 断行 | `autowrap_mode` |
| 键盘/读屏 | 无 | 4.5+ AccessKit，焦点环 |
| 渲染开销 | 极低（一次 `_draw`） | 低（Control 有布局开销，静态 UI 可忽略） |
| 风险 | 继续膨胀 | 输入双重触发、焦点抢键（§9.1） |

### 2.4 数据绑定

- `main.gd` 仍是唯一状态源，不复制到 UI。
- 在**状态改变的 8 个点**调用 `ui.refresh()`：`_prepare_day / _open_shop / _serve / _line / _end_service / _after_settle / _flash / reset_run`。不要每帧刷新。
- 容器里的行**预建固定数量**（流水 6 行、街坊事 3 行），只改 `text` 与 `visible`。不要每帧 `queue_free()` + `instantiate()`。
- `refresh()` 内部只读状态、只写文本，不反写玩法。

---

## 3. 缩放：`canvas_items` + `expand` 下的真实数字

设计基准 1280×720。`canvas_items` 的缩放系数 `s = min(win_w / 1280, win_h / 720)`，**整张画布（含 UI）都乘 s**。

| 窗口 | s | 20px 正文的实际像素 | 结论 |
|---|---|---|---|
| 1920×1080 | 1.50 | 30 | 清晰 |
| 2560×1440 | 2.00 | 40 | 清晰 |
| 1280×720 | 1.00 | 20 | 基准 |
| 1024×768 | 0.80 | 16 | 可读下限附近 |
| 844×390（手机横屏） | 0.542 | **10.8** | 不可读 |
| 390×844（竖屏） | 0.305 | **6.1** | 不可读 |

**可用线：窗口宽 ≥ 960。** 低于这条线，任何字号调整都只是把 10px 变成 12px，救不回来——必须换结构。

> 注：`canvas_items` 会按缩放后的实际字号重新栅格化文本（over-sampling），所以放大是清晰的；但缩小到 0.54 时，字形本身就只有 11 个设备像素，栅格化再好也没用。若发现放大后发虚，检查 `content_scale_factor` 是否为 1.0（不要改它）。

### 3.1 桌面 / 平板：什么都不用改

保持 `canvas_items` + `expand`，UI 用 Control，坐标继续按 1280 逻辑写。≥960 宽的所有窗口都清晰。

### 3.2 手机横屏：三个选项

| 方案 | 做法 | 工时 | 状态 |
|---|---|---|---|
| **A. UI 层反向缩放** | `CanvasLayer.transform = Transform2D.IDENTITY.scaled(Vector2.ONE / s)`，UI 按设备像素排版 | 2–3h | **已定，切片走这条** |
| B. SubViewport 解耦 | 世界渲染进 1280×720 的 `SubViewport`，用 `TextureRect`（NEAREST）显示；UI 在原生像素层 | 1–1.5d | 完整版可换，接口与 A 相同 |
| C. 桌面限定 | 宽度 < 960 时提示并暂停 | 0.5h | 本切片不采用 |

### 3.2.1 方案 A 的落地参数（已定）

**单位**：UI 层反向缩放后，1 个 Control 单位 = 1 个设备像素。世界仍在 1280×720 逻辑坐标里，不动。

```gdscript
const UI_BASE := {"body": 20, "sub": 18, "title": 28, "big": 40,
                  "panel": 440, "pad": 24}

func _apply_ui_scale() -> void:
    var win := Vector2(get_window().size)
    var s := minf(win.x / W, win.y / H)
    var ui := clampf(s, 1.0, 2.0)          # 只放大，不缩小
    $UI.transform = Transform2D.IDENTITY.scaled(Vector2.ONE / s)
    var compact := win.y < 480.0
    var panel := (340.0 if compact else 440.0) * ui
    # 写入 Theme 字号（轮廓字允许小数）：
    theme.set_font_size(&"font_size", &"Body", roundi(UI_BASE["body"] * ui))
    ...
    # 像素字必须落在 12/24/36：
    var px := 12 * clampi(roundi(24.0 * ui / 12.0), 1, 3)
```

| 窗口 | s | ui | 账本宽 | 正文 | 世界可用宽 |
|---|---|---|---|---|---|
| 844×390（手机横屏） | 0.542 | 1.0（compact） | 340 | 20 | 504 设备 px |
| 1280×720 | 1.00 | 1.0 | 440 | 20 | 840 |
| 1920×1080 | 1.50 | 1.5 | 660 | 30 | 1260 |

（"世界可用宽"= 窗口宽 − 账本宽。1280 逻辑宽的世界在 844 窗口里显示为 694 设备 px，账本盖住其中右侧 190 px，即画布 x≈930–1280 —— 那里只有楼和天空，摊位在 x 88–396、队列到 x≈450，不会被遮。）

**compact（窗口高 < 480）的取舍**，按此顺序：

1. 隐藏键位提示（手机上本来用不到）。
2. 豆浆收成一行「豆浆 · 随肠粉送 · 8 份」，不再单独成段。
3. 每个品项用两行：名 + 成本一行（22）、价格与备货同一行（32）。三品项共 162。
4. 行距从 36 收到 32。
5. **最后才降字号**，且不低于 18。

预算（844×390，正文 20）：标题 30 + 事件 28 + 品项 162 + 豆浆 24 + 目标 48 + 房租 30 + CTA 44 + 间距 24 ≈ 390。刚好一屏，所以 compact 下必须执行 1–2 项。

**像素字体**不随 ui 连续缩放：`12 * clamp(round(24*ui/12), 1, 3)` → 12 / 24 / 36。否则 1366 宽的窗口（s≈1.067）会得到 25.6px，网格立刻糊。

**竖屏（可选）**：A 下可以做到——世界保持在顶部（宽 × 0.305 ≈ 219 高），UI 面板从 `y = 世界高` 起全宽、占满剩余高度。但会导致两套布局各要一份截图基线，切片仍建议先锁横屏（§3.3）。

验收：在 844×390、1280×720、1920×1080 各截一张，账本正文的**设备像素高度 ≥18**，且开张前所有字段可见。

### 3.3 竖屏：切片先锁横屏

方案 A 让竖屏堆叠成为可能（世界在顶部、账本全宽在下），但代价是每张截图都要两份基线、行数预算再收紧一次。切片阶段先不摊这份成本：

- **切片**：按宽高比判断（`win.x < win.y`），竖屏显示"请横屏"并暂停玩法输入。
- **完整版**：采用方案 A/B 后，竖屏 = 世界在上（按宽缩放）+ 账本全宽在下，与 web 的 A 堆叠一致。

### 3.4 窗口过小时

`window/size/window_width_override` 不必设；运行时判断 `get_window().size.x < 960`，显示一行"窗口太小 / 请横屏"，并暂停玩法输入（不暂停画面）。

### 3.5 `expand` 的未绘制区域

`_draw_street()` 用 `W` 常量铺底。超宽窗口下画布宽于 1280，右侧会露出未绘制区域。改成：

```gdscript
var vw := get_viewport_rect().size.x
draw_rect(Rect2(0, 0, vw, 440), C_SKY)
```

背景与路面都按视口宽画；建筑与摊位继续按 1280 布局（居中或左对齐），超出部分自然裁掉。

---

## 4. 视觉规范（Godot 版）

### 4.1 Color 常量

放进 `src/ui/palette.gd`（`class_name Palette` 或自动加载），世界与 Theme 共用一份，避免两处漂移。

| 常量 | 值 | 用途 | 对比度 |
|---|---|---|---|
| `INK` | `#2A241C` | 正文、金额、标题 | 12.63:1 对纸 |
| `INK_SOFT` | `#6F6249` | 次级说明 | 4.91:1 |
| `INK_FAINT` | `#8C7D62` | 键位提示、装饰 | 3.31（仅 ≥18px） |
| `SEAL` | `#C8402A` | 印章、图标、≥36px 粗体 | 4.09 |
| `SEAL_TEXT` | `#A83A2E` | 小字红 | 5.22 |
| `SEAL_DEEP` | `#B03A28` | 主按钮底 | 白字 5.70 |
| `GOOD` | `#2A6B47` | 正账、达成 | 5.25（替换 `#2F7A52` 4.29） |
| `BAD` | `#A83A2E` | 负账、断货 | 5.22 |
| `PAPER` | `#F2E8D5` | 纸 | — |
| `PAPER_ALT` | `#E9DDC4` | 行底、悬停 | — |
| `PAPER_EDGE` | `#D8C7A6` | 纸左缘、硬阴影 | — |
| `RULE` | `Color(0.165, 0.141, 0.11, 0.16)` | 账本横线 | — |
| `CREAM` | `#FFF8E8` | 按钮字、气泡底 | — |
| `HUD` | `#1C2634` | 场景文字 | 6.07 对天 |
| `HUD_SOFT` | `#2E3A4A` | 场景次文 | 4.59（替换 `#3F4D60` 3.42） |
| `SCRIM` | `Color(0.047, 0.071, 0.102, 0.62)` | 弹层遮罩 | — |
| `AWNING` | `#C8402A` | 世界遮阳棚 | UI 不用 |

**替换清单**：`C_SEAL` 在负账/成本的 20px 文字上改为 `SEAL_TEXT`；`C_GOOD` 改 `GOOD`；`C_HUD_SOFT` 改 `HUD_SOFT`；9px 级别的红字（现在没有，但 web 版有）一律 `SEAL_TEXT`。

规则：一屏最多一个朱红实底块；语义不只靠颜色（正负带 +/−，断货写「走了」）；纸上小字不用 `SEAL`。

### 4.2 字号与节奏（1280 逻辑单位）

| 用途 | 字号 | 字重 | 颜色 |
|---|---|---|---|
| 收摊「今日毛利」 | 40 | 600 | INK / GOOD / BAD |
| 账本标题、店名、收摊标题 | 28 | 600 | INK |
| 品名、客户名 | 24 | 600 | INK |
| 正文、流水、按钮 | 20 | 400 | INK |
| 次文、标签、说明 | 18 | 400 | INK_SOFT |
| 键位提示、脚注 | 16 | 400 | INK_FAINT / HUD_SOFT |

- 最小 16，不再出现 9–14。
- 行距：账本行 36；流水 30；收摊行 36；18px 说明行 26。
- 间距刻度：8 / 12 / 16 / 24 / 32。
- 金额右对齐到同一条线（内容区右边距 24 → x = 1250）。数字不必换等宽字体：右对齐已经不会跳。

### 4.3 StyleBoxFlat 规则

| 对象 | 设置 |
|---|---|
| 纸面板 | `bg = PAPER`，`border_width_left = 6`，`border_color = PAPER_EDGE`，圆角 0，无阴影 |
| 结算卡 / 选择卡 | `bg = PAPER`，`border_width_all = 2`，`border_color = Color(0.165,0.141,0.11,0.30)`，圆角 2，**无 shadow** |
| 卡片硬阴影 | 不用 `shadow_size`（那是模糊半径）。在卡下放一张错位 `(0,6)`、色 `PAPER_EDGE` 的同尺寸 Panel，或给卡加 `border_width_bottom = 6` 同色 |
| 分隔线 | `HSeparator` + `StyleBoxLine`，`thickness = 2`，色 `RULE` |
| 进度条 | 背景 `PAPER_ALT`，填充 `SEAL`；`show_percentage = false`，高 8 |
| Toast | `bg = Color(0.047,0.071,0.102,0.78)`，圆角 2，内边距 16/10，字 CREAM |

### 4.4 按钮：四态 + 双焦点 + 按下动效

| 变体 | normal | hover | pressed | disabled | focus |
|---|---|---|---|---|---|
| Primary（开门 / 对账） | 底 `SEAL_DEEP`，字 `CREAM` | 底提亮 8% | 底压暗 6%，`offset_transform_position.y = 2` | 不透明度 0.4 | 2px `CREAM` 外框 |
| Secondary（不赊 / 照常收） | 底 `PAPER`，1px `rgba(42,36,28,.45)` | 底 `PAPER_ALT` | 同 Primary | 同上 | 2px `SEAL` |
| Stepper（− / +） | 同上 Secondary，48×40 | `PAPER_ALT` | 同 Primary | — | 2px `SEAL` |
| KeyCap（1 蛋肠…） | 底 `rgba(18,26,38,.82)`，字 `CREAM`，1px `rgba(214,223,233,.35)` | 亮 6% | 亮 12% | — | 2px `SEAL` |

- 四态都要写；4.6 起鼠标与键盘焦点是两套，`hover` 与 `focus` 会**同时**出现在不同控件上——两者必须都能单独辨认。
- 键盘焦点环只在键盘操作时出现（4.6 自动区分）；不要用 `modulate` 冒充焦点。
- 按下/悬停动效用 4.7 的 `offset_transform_*`，容器不会重置它：

```gdscript
func _pop(b: Button) -> void:
    b.offset_transform_enabled = true
    var tw := b.create_tween()
    tw.tween_property(b, "offset_transform_scale", Vector2(0.97, 0.97), 0.06)
    tw.tween_property(b, "offset_transform_scale", Vector2.ONE, 0.12)\
      .set_trans(Tween.TRANS_BACK)
```

- 触屏热区 ≥ 44 设备像素：桌面 1280 下 Stepper 视觉 48×40、热区用 `custom_minimum_size` 撑到 48×48；手机方案 A 下按设备像素写 44×44。

---

## 5. 账本三态布局（Control）

面板：右贴边，宽 440，内边距 24/24/24/20，内容区 392。
状态切换用 `Prep.visible` / `Service.visible`，不要重建节点。

### 5.1 开张前

| 顺序 | 区块 | 节点 | 规格 |
|---|---|---|---|
| 1 | 事件条 | `HBox`：`TextureRect` 24×24 + `VBox`(事件名 20/600 + 说明 18/SOFT) | 高 48；负面事件左侧 4px `BAD` 竖条（`ColorRect`），**不做红底** |
| 2 | 品名行 ×3 | `HBox`：品名 24/600 + Spacer + 「成本 ¥1.20 · 每份赚 ¥3.30」18/SOFT | 高 32，间距 16 |
| 3 | 字段行 ×5 | `HBox`：标签 18/SOFT + Spacer + 值 20/600 + `Stepper` 48×40 | 高 44；选中行 `PAPER_ALT` 底 + 左 2px `SEAL` 竖条 |
| 4 | 目标区 | `GoalRow`（勾选框 20×20 + 「卖出 10 份肠粉」20 + `0/10` 20/600）+ `ProgressBar` 高 8 | 高 52 |
| 5 | 附加目标 | `PanelContainer` variation `Ticket`：左 4px `SEAL`、虚线边、`PAPER_ALT` 底、字 20/INK、奖励 `SEAL_TEXT` | 高 44 |
| 6 | 房租 | `HBox` 标签 + 右侧「还差 ¥26」20/600（负时 `BAD`）+ `ProgressBar` | 高 52 |
| 7 | 开门按钮 | `Button` variation Primary，全宽，高 52 | |
| 8 | 键位提示 | 16/FAINT | 仅键盘/鼠标可用时显示 |

「房租 第 3 天 ¥70 · 还差 ¥26」替代现在的「还有 N 天」。差额是玩家真正在算的数。

### 5.2 营业中

| 顺序 | 区块 | 规格 |
|---|---|---|
| 1 | 汇总 | `HBox`：收入 / 成本（标签 18 + 值 20），毛利单独一行 24/600 |
| 2 | **库存**（新增） | `HBox` 三块 `StockTile`（各 120×76：图标 24 + `×8` 24/600 + 名称 16/SOFT）；下一行 18/SOFT「还能做 6 单」= `min(蛋, 肉)` |
| 3 | 流水 | 6 × `LogRow`：客户名 20/600 + 品项 18/SOFT + 金额 20 右对齐；行高 30 |
| 4 | 进度 | 「今日 7/10」20/600 + `ProgressBar` 8；口碑 5 格星条（替代现在的连续条） |
| 5 | 房租 | 18/SOFT 一行 |

- 库存 ≤2：数字转 `BAD`，tile 左上 8px 圆点；为 0 时 tile 底 `PAPER_ALT`。
- 断货/等不及：`BAD` 文字 + 前导 8px 圆点，金额位「—」。
- 层级：**库存 > 流水 > 汇总 > 进度**。营业中第一问是"够不够出这一单"。

### 5.3 收摊卡

- 位置：场景区居中（x 40–800），宽 760；打开时 `Scrim` 0.62，**不绘制 toast**。
- 内容：标题 28 + 「对账」章（右上，40×40，旋转 −4°）→ 今日毛利 40/600 → 明细 6 行（36 行距，20/18）→ 分隔线 → 街坊事 1–3 行（18/SOFT，最多 2 行 × 3 条）→ 「回车 → 第 2 天」20/SEAL_TEXT。
- 附加目标：达成才盖章（28×28 小章），未达成只写文字、不用红。

### 5.4 选择框（新增组件）

当前 Godot 版没有选择框（王阿姨/小李自动结算）。要恢复"玩家选择"需要玩法侧加一个暂停态；组件规格：

- 卡宽 720，居中、垂直偏下（底部 16%）；`Scrim` 0.62，账本 `modulate.a = 0.4`。
- 顶部 `HBox`：说话人 chip（`PanelContainer` variation `Chip`，字 18/600）+ 事件图标 24。
- 正文 20，`autowrap_mode = TextServer.AUTOWRAP_WORD_SMART`，最多 3 行。
- 按钮：全宽，高 56，主选项 `Primary`、次选项 `Secondary`；编号 chip 32×32 与数字键 1/2/3 对应。
- 场景里被询问的顾客加 2px `SEAL` 描边（世界层绘制，画在遮罩之上）。
- 打开时 `grab_focus()` 到第一个选项；关闭时把焦点交回（`focus_mode` 设回 NONE 的控件不需要）。

---

## 6. 字体

### 6.1 结论

| 用途 | 字体 | 来源 |
|---|---|---|
| 正文、标签、金额 | **Noto Sans SC**（Regular + `FontVariation` 加粗） | 本地子集，OFL |
| 账本标题、店名、印章、键帽 | **Fusion Pixel 12** | 本地，OFL，仅 12/24/36 |
| 招牌上的手写感 | 暂不做 | — |

不继续用 `SystemFont` 的原因：
- macOS 走 PingFang、Windows 走微软雅黑，字面宽度与行高不同，同一份布局在两端换行位置会漂。
- Web 导出没有系统中文可用，`SystemFont` 会变成方框或空白。
- 但**如果只出 macOS 桌面切片**，`SystemFont` 可以保留，只是要把 `font_names` 收成真实存在的三档。

### 6.2 导入设置

**Noto Sans SC（轮廓字）**
- `Antialiasing = Grayscale`
- `Hinting = Light`
- `Subpixel Positioning = Auto`
- `MSDF = false`
- `Fallbacks = []`（不要把像素字体当 fallback）
- 子集只包含本作用字（约 400–600 字），单字重几十 KB；用 `fonttools` 的 `pyftsubset` 离线裁，裁完放进 `assets/fonts/` 并在 `assets/provenance.yaml` 登记许可。

**Fusion Pixel 12（像素字）**
- `Antialiasing = None`
- `Hinting = None`
- `Subpixel Positioning = Disabled`
- `MSDF = false`
- `Mipmaps = false`
- `Allow System Fallback = false`（缺字会破坏网格；确保子集覆盖全部用字）
- 字号**只能 12 / 24 / 36**。20、22 会让它糊。

**Theme**
- `default_font` = Noto Sans SC，`default_font_size = 20`
- type variation：`Title`(28/Fusion) `Item`(24/600) `Body`(20) `Sub`(18) `MoneyBig`(40/600) `HudBig`(26/600) `HudSub`(20) `Micro`(16)
- 加粗用 `FontVariation.variation_embolden = 0.35`，不要再导一份 Bold（CJK 加粗过度会糊）。

> 4.7 的导入面板比 4.3 多了 `Oversampling` 一类选项；以编辑器实际显示为准。原则只有一条：**像素字体关掉一切平滑与取整抖动；轮廓字保留自动 oversampling。**

### 6.3 Compatibility 渲染器注意

- 2D 下文本走 TextServer，Compatibility 与 Forward+ 的字体栅格化一致，无需 MSDF。
- 4.7 起 `CanvasItem` 的线条不再有抗锯齿羽化，看起来更细——**1px 分隔线不要用 `draw_line`，用 `draw_rect`**（现有代码已经这样，保持）。
- 像素字体在非整数缩放下会抖：桌面 `canvas_items` 的 s 可能是 1.5（1920×1080），24px 像素字变成 36 设备像素 —— 正好是 12 的倍数，没问题；但 1.25 这类缩放会破坏网格。**若追求严格像素网格，把窗口缩放限制在 1 / 1.5 / 2 / 3 倍**，或接受像素字只在界面上"半像素"抖动（截图里看不出来，动起来会）。
- `default_texture_filter` 保持 Linear 给字体，图标单独设 `texture_filter = NEAREST`（不要把项目全局改成 Nearest，纸纹理会变硬）。

---

## 7. 像素资产

### 7.1 清单（`assets/ui/`）

| 文件 | 尺寸 | 用途 |
|---|---|---|
| `icon.ing.egg.png` | 16×16（内容 12×10） | 蛋 |
| `icon.ing.meat.png` | 16×16 | 肉 |
| `icon.ing.soy.png` | 16×16 | 豆浆 |
| `icon.dish.egg_roll.png` | 16×16 | 蛋肠 |
| `icon.dish.meat_roll.png` | 16×16 | 肉肠 |
| `icon.dish.mixed_roll.png` | 16×16 | 蛋肉肠 |
| `icon.weather.{sun,rain}.png` | 16×16 | 天气 |
| `icon.evt.*.png`（9 种） | 16×16 | 事件 |
| `icon.ui.minus/plus.png` | 16×16 | 步进字形（也可用字体里的 − +） |
| `icon.status.low.png` | 8×8 | 库存告警点 |
| `icon.goal.check/uncheck.png` | 16×16 | 今日目标 |
| `tex.paper.png` | 64×64 平铺 | 纸纤维，不透明度 ≤6% |

调色板 8 色封闭：`#2A241C` `#6F6249` `#F2E8D5` `#FFF8E8` `#C8402A` `#6A4A30` `#E0B23A` `#2F7A52`。1px 深色轮廓，无抗锯齿，无半透明。

### 7.2 导入设置

- `Compress = Lossless`（不要 VRAM 压缩，像素边缘会出现色块）
- `Mipmaps = off`
- `Fix Alpha Border = off`（防止描边溢出）
- `Detect 3D = off`
- 节点上 `texture_filter = NEAREST`；显示尺寸取整数（24 / 32 / 48）。

### 7.3 印章：不要交给图像模型

用 `PanelContainer` + `StyleBoxFlat`（`border_width_all = 3`，`border_color = SEAL_DEEP`，`bg = transparent`）+ `Label`（Fusion Pixel 12 的 24px，字距 +2）+ 4.7 的旋转：

```gdscript
stamp.offset_transform_enabled = true
stamp.offset_transform_rotation = deg_to_rad(-4.0)
```

做旧感优先用半透明内描边（第二个 StyleBoxFlat，`border_color = SEAL_DEEP`，alpha 0.35），不要用模糊阴影。中文交给图像模型会写错字，得不偿失。

### 7.4 AI 提示词

> 图像模型适合纸纹理与图标草图；12–16px 成品图标请人工按网格重画，中文印章不要用 AI。

**纸纹理**
```
seamless tileable paper texture 64x64, warm off-white #F2E8D5, very subtle
cotton fiber, 2-3 tiny dark specks, flat even light, no shadows, no vignette,
no text, no folds, pixel art, 1x
neg: gradient, glossy, photo, bokeh, vignette, letters, watermark
```

**图标草图**
```
16x16 pixel art icon sheet, 9 icons on white, 1px margin per cell: sunny, rain,
rival stall, friend, exam, cold snap, supply shortage, officer, lottery ticket.
exactly 8 colors #2A241C #6F6249 #F2E8D5 #FFF8E8 #C8402A #6A4A30 #E0B23A #2F7A52.
1px dark outline, flat fill, no anti-aliasing, no gradients, no shadow, no text
neg: 3d, render, blur, gradient, text, letters, chinese characters, glow
```

---

## 8. `_draw()` / StyleBox / NinePatch / 动效

| 内容 | 用什么 | 理由 |
|---|---|---|
| 街景、摊位、人物、气泡、浮字、蒸汽 | `Node2D._draw()` | 跟世界坐标与相机一起动 |
| 纸面板、卡片、按钮、进度条、分隔线、Toast 底 | `StyleBoxFlat` | 分辨率无关、可换主题、无贴图 |
| 纸纤维、做旧边框（可选） | `NinePatchRect` | 有纹理且要拉伸时 |
| 图标 | `TextureRect`（NEAREST，整数尺寸） | 像素网格 |
| 印章 | `PanelContainer` + StyleBoxFlat + 旋转 | 见 §7.3 |
| 焦点环 | Theme 的 `focus` StyleBox | 4.6 双焦点 |

**动效**

| 场景 | 用 Tween 还是 AnimationPlayer |
|---|---|
| 按钮按下回弹 | Tween（局部、一次性） |
| 印章落下（1.4→1.0 + 旋转 −10°→−4° + alpha 0→1，180ms，`EASE_OUT` + `TRANS_BACK`） | Tween |
| Toast 进出（alpha 120ms 入、停 1.4s、200ms 出） | Tween |
| 收摊卡整套（卡滑入 → 数字逐行出现 → 盖章 → 允许回车） | **AnimationPlayer**（多轨、可回看、可跳帧），或 4.7 的 `Tween.tween_await()` 串起来 |

- 收摊卡在盖章动画结束前不要响应回车，避免玩家跳到下一张时错过盖章。
- `prefers-reduced-motion` 在 Godot 没有系统开关；给一个 `reduce_motion` 设置项，开了就只保留 120ms 内的透明度变化。

---

## 9. 迁移步骤（每步都能跑、能截图对比）

1. **基线与资源**：保留 `--state=prep|service|ending` 截图脚本；新建 `assets/fonts/`、`src/ui/palette.gd`、`ui/theme/zaodian.tres`。画面不变。
2. **建 UI 层**：`CanvasLayer → Root(Control)`；把 `name_edit` 移进来并居中锚点（顺手去掉写死的 380/330）。画面不变。
3. **迁收摊卡**：Scrim + 卡 + 行 + 印章 + 回车提示；删 `_draw_settle()`。此时 toast 一并移进 UI，解决压标题的问题。
4. **迁账本（prep）**：静态内容先对齐截图，再接 Stepper 与开门按钮；删 `_draw_ledger_prep()`。
5. **迁账本（service）**：汇总、流水（预建 6 行）、进度；删 `_draw_ledger_day()`。然后加库存块、房租缺口。
6. **迁移 HUD 与键位**：左上「手头 / 第 N 天」进 UI；键位提示进账本 Footer；删 `_draw_hud()`、`_draw_service_keys()`。
7. **新组件**：附加目标票券、（若玩法侧恢复）选择框；补蛋肉肠。
8. **缩放决策**：按 §3 落地桌面/移动策略。

保留在 `_draw()` 的：`_draw_street`、`_draw_cart`、`_draw_customers`、`_draw_person`、订单气泡、浮字、`_draw_title` 里的街景部分。

### 9.1 输入陷阱（迁移最常见的事故）

- **Space 会双重触发**：Button 默认把 `ui_accept`（Enter/Space）当按下；账本里只要有一个 Button 持有焦点，按空格既点按钮又开门。
  - 账本内的按钮（开门、步进）设 `focus_mode = FOCUS_NONE`；玩法键继续在 `main.gd` 里处理。
  - 或把玩法输入移到 `_unhandled_input()`，并让 UI 先消费事件。
- **`mouse_filter`**：`Root` 用 `IGNORE`，`Ledger` / `Scrim` / `Card` 用 `STOP`，Label 用 `IGNORE`；否则点空白处会被 Root 吃掉，点卡片会穿透到世界。
- **选择框打开时**：给世界层加一个全屏 `Scrim(mouse_filter = STOP)`，并让 `main.gd` 在 `Phase.CHOICE` 下不处理玩法键。
- **焦点顺序**：选择框只有两个按钮，`focus_neighbor_*` 交给默认的纵向顺序即可；但要把 Tab 顺序限定在卡内（卡外的隐藏控件设 `focus_mode = NONE`）。
- **删除手写命中区**：`_gui_input` 接管后，删掉 `main.gd` 里按 `Rect2` 判断点击的代码；否则一次点击会被执行两次。

---

## 10. 验收清单

- [ ] 1280×720 与 1920×1080 截图：正文 20 逻辑单位，最小字 16，没有 18/20/22 三档混排。
- [ ] 纸上正文对比度 ≥4.5:1；成本/负账不再用 `SEAL`（4.09）而用 `SEAL_TEXT`（5.22）；正账用 `#2A6B47`（5.25）。
- [ ] 任意一屏只有一个朱红实底块。
- [ ] 营业中 1 秒内读到蛋/肉余量与「还能做 N 单」。
- [ ] 开张前显示「房租还差 ¥N」，负数用 BAD。
- [ ] 结算卡打开时 toast 不再压标题。
- [ ] 按钮四态可见；鼠标 hover 与键盘 focus 能同时辨认（4.6 双焦点）。
- [ ] 按空格只触发一件事；点击按钮不穿透到世界。
- [ ] 844×390 下开张前所有字段可见、正文 ≥18 设备像素；1280×720 与 1920×1080 下正文分别为 20 / 30。
- [ ] 图标 `NEAREST` 无 mipmap；像素字体只出现在 12/24/36。
- [ ] `_draw()` 里只剩世界与气泡类元素，账本/卡片不再有 `draw_string`。

---

## 11. 待确认

1. **手机（已定）**：是发布目标，切片走方案 A 反向缩放，参数见 §3.2.1。
2. **字体打包**：只出 macOS 切片可以继续 `SystemFont`；要出 Web/Windows 必须打包 Noto Sans SC 子集。
3. **选择框是否恢复玩家选择**（王阿姨送不送、小李赊不赊）：这是玩法改动，需要 `Phase.CHOICE` 暂停态，不是纯 UI。
4. **附品项与附加目标是否补进 Godot 版**（蛋肉肠、附加目标、在库显示）：与 web 侧的决定一致的话，一并补。
5. **印章用 Fusion Pixel 的 24px 还是手绘 40×40 贴图**：推荐前者（零资产、可换字）。

---

## 附：与 web 版规范的关系

`web/docs/ui-hud-spec.md` 里的配色、对比度、层级规则、三态内容顺序、资产清单全部适用，本文只替换实现方式：

| web 版 | Godot 版 |
|---|---|
| DOM + CSS 变量 | Control + Theme / StyleBoxFlat |
| CSS `clamp()` 字号 | 1280 逻辑单位固定字号 + §3 的缩放策略 |
| 浏览器字体栈 | 打包 Noto Sans SC 子集 + Fusion Pixel 12 |
| `image-rendering: pixelated` | `texture_filter = NEAREST` + 整数尺寸 |
| CSS 印章 | PanelContainer + StyleBoxFlat + `offset_transform_rotation` |
| CSS 硬阴影 | 错位 Panel / `border_width_bottom` |
