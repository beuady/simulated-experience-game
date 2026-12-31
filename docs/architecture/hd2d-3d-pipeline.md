# 《早点》HD-2D 3D 化与界面皮肤（Blender 资产管线）

- 日期：2026-12-31 ｜ 状态：1-1 样板关已跑通并验收；引擎为 Godot 4.7.2（GL Compatibility）
- 目标：用 Blender（后台脚本，无需打开界面）把原本由 `main.gd` 代码画的 2D 街景改成 **HD-2D 3D 街景**，并把账本 / 按钮 / 印章等 UI 重做成一套 **Blender 生成的像素九宫格皮肤**；玩法数值、状态机、账本逻辑一律不动
- 风格：3D 场景与光影 + 像素贴图与方块人（HD-2D）；色调延续原 2D 的清晨冷蓝顶 + 暖地平线
- 回退开关：`--render=2d` 一键回到旧平面像素画面（街景与 UI 皮肤一起回退，逐字节等于改造前基线）

---

## 1. 交付物一览

| 类别 | 路径 | 说明 |
|---|---|---|
| Blender 脚本 | `tools/blender/zd_common.py` | 公共库：像素画布、贴图落盘、材质、盒/圆柱/面片建模、glb 导出 |
| | `tools/blender/build_street.py` | 老街（6 栋楼 + 16 扇可亮灯窗 + 远景楼群 + 人行道/马路）+ 早餐车（雨棚、招牌、三格蒸笼、打包纸袋、灯泡等） |
| | `tools/blender/build_chars.py` | 像素方块人 ×11：`generic_a..f`（对应原 `cust.a..f` 立绘）+ `wang/li/zhou/student/chen` |
| | `tools/blender/build_ui.py` | UI 皮肤 28 张：账本纸面、卡纸、券、名牌、Toast、HUD 纸条、四类按钮×3 态、进度条、虚线分隔线、印章、选关样式、库存格 |
| | `tools/blender/build.sh` | 一键重建上面全部产物 |
| 3D 资产 | `assets/3d/street.glb`（~238 KB）+ `assets/3d/chars.glb`（~289 KB） | 贴图已内嵌进 glb；`assets/3d/tex/` 是同源 PNG 备份（带 `.gdignore`，不被 Godot 导入） |
| UI 皮肤贴图 | `assets/ui/hd2d/*.png`（28 张，共 ~224 KB） | 由 `theme.gd` 的 `skin_tex()` 包成九宫格 `StyleBoxTexture` |
| Godot 舞台 | `src/stage_3d.gd`（`class_name Stage3D`） | 独立 World3D 的 `SubViewport`（840×720）：相机、天色/光照、亮灯窗、蒸笼蒸汽与进度条、排队客人、打包角标、招牌字 |
| 主流程接线 | `src/main.gd` | `_init_stage()` / `_sync_stage()` / `_draw_street()` / `_draw_customers()` / 截图缓存指纹 / `--render=` 参数 |
| UI 皮肤接线 | `src/ui/theme.gd`、`src/ui/game_ui.gd` | `skin_tex/skin_like` 九宫格皮肤 + 缺图回退；HUD 纸条；`skin_enabled` 开关 |
| 验收 | `tools/verify/cases/08-render.case`、`production/qa/evidence/godot-hd2d/`、`production/qa/golden/` | 文本验收 42/42 PASS；1-1 各界面截图证据；golden 已按新画面重冻结并通过 check |

---

## 2. 怎么重建资产

```bash
# 重跑全部 Blender 脚本 → 重写 assets/3d/*.glb 与 assets/ui/hd2d/*.png
tools/blender/build.sh

# glb 更新后让 Godot 重新导入（CI 的导出流程本来就会跑这一步）
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --import
```

> 改了 glb 之后如果报 `Failed loading resource: res://assets/3d/*.glb`：删掉 `assets/3d/*.glb.import` 与
> `.godot/imported/{street,chars}.glb-*` 再 `--import` 即可（旧 import 里缓存了已失效的外链贴图 UID）。

脚本约定（改建模前先看）：

- **坐标**：按 Godot 习惯写（X 右、Y 上、Z 朝镜头），`zd_common.to_bl()` 负责转 Blender 的 Z-up。
- **贴图颜色**：`PixCanvas` 里写的是 sRGB 0..1；`make_image()` 直接把它写进 Blender 像素缓冲并存 PNG（已解码 PNG 验证逐像素一致，**不要**再做一次线性换算）。平涂材质 `mat_flat()` 则相反，会把 sRGB 转成线性（glTF 的 `baseColorFactor` 是线性）。
- **像素密度**：3D 场景 16 px/m（2 m 一张 32 px 瓦片）；Godot 侧统一 `TEXTURE_FILTER_NEAREST_WITH_MIPMAPS`。

---

## 3. 3D 街景：节点契约（Godot 靠名字找节点）

`street.glb`（`Street/…`）：

| 节点 | 用途（`Stage3D` 里怎么用） |
|---|---|
| `Bldg_0..5/Bldg_i_Body`、`_ShopStrip`、`_Pole`、`_Cloth_*`、`_AC`、`_Tank` … | 静态布景（墙/店招带/晾衣杆/空调/屋顶杂物），不单独操作 |
| `Win_00..Win_15` | 16 扇独立窗面片；`windows_lit` 前 N 扇换成 `WinOn`（自发光）材质，其余 `WinOff` |
| `WinOnSample` / `WinOffSample` | 藏在地下的材质样本面片，Godot 从它们身上取亮/灭窗材质 |
| `Cart` | 早餐车局部原点（`CART_POS = (-3.45, 0, 1.45)`） |
| `Cart/SignFace` + `SignBoard` | 招牌；文字由 `Label3D`（像素字体 FusionPixel12）贴在 `CART_POS + (-0.68, 1.70, 0.545)` |
| `Cart/Slot_0..2/`（`Slot_i_Basket`、`Slot_i_Inner`、`Slot_i_Lid/`、`Slot_i_SteamPoint`、`Slot_i_BarAnchor`） | 三格蒸笼：`steaming` 时显示盖 + 蒸汽小方片 + 橙色进度条（Godot 运行时生成），`empty` 时显示内胆 |
| `Cart/Pack_0..5` | 打包区纸袋位；`packed_total` 前 N 个可见 |
| `Cart/ChalkFace` + `Label3D` | 小黑板「打包 N」（>0 变暖橙色） |
| `Cart/LightPoint` | 灯泡光位（OmniLight3D 由 Godot 生成） |
| `Far/Far_0..5` | 远景楼群（靠雾淡化纵深） |

`chars.glb`（`Chars/<名字>`）：脚底在原点、面朝 +Z。`Stage3D` 启动时把每个角色 `duplicate()` 成模板，按队列
`kind` 实例化：街坊 `wang/li/zhou/student/chen` 用同名模型，其余（`generic` / `extra`）用 `generic_<sprite>`。

---

## 4. Godot 侧接线

### 4.1 `src/stage_3d.gd`

- `Stage3D extends SubViewport`：`VIEW_SIZE = 840×720`（右侧 440 被账本盖住），`own_world_3d = true`，`MSAA 2X`。
- 相机固定：`CAM_POS (-1.5, 4.0, 11.0)`、俯角 `-6°`、`fov 43.6`——按原 2D 构图数值求解过：客人脚底 y≈596 px、餐车 x≈120..366 px、天际线 y≈150..290 px。
- 每帧由 `main._process()` 调 `_sync_stage()` → `stage.sync(state)`，`state` 字段：
  `weather / windows_lit / slots[{state,t_left,t_total}] / queue / serving / packed_total / t / shop_name`。
- 所有动效只由 `main.t` 解析计算（蒸汽小方片、客人待机微晃、出餐小跳），`--shot` 时 `t` 冻结 → 截图逐字节可复现；**不使用** `CPUParticles3D`（帧回调计时不确定）。
- 天气 4 档（`clear / rain / cold / hot`）：程序化天空顶色/地平线色、太阳角度与能量、环境光常量色、雾色/雾浓度；雨天另由 `main._draw_rain()` 叠 2D 斜雨线（沿用原实现，保证 `t` 冻结可复现）。
- 环境光用 `AMBIENT_SOURCE_COLOR`（常量色）：Compatibility 渲染器下天空辐照是异步生成的，既起效慢又破坏截图确定性，不要改回 SKY。
- 退出 / 截图后 `stage.shutdown()` 释放模板节点，Godot 退出时不再新增告警。

### 4.2 `src/main.gd` 改动点（玩法零改动）

| 位置 | 改动 |
|---|---|
| 启动参数 | `--render=hd2d|2d`（默认 `hd2d`）；`_state_dict()` 增加 `"render"` 字段 |
| `_ready()` | `ui_rects_flag` 提前返回之后调 `_init_stage()`；缺 glb 或 `--render=2d` 时 `stage = null` |
| `_process()` | 在 `queue_redraw()` 前调 `_sync_stage()` |
| `_draw_street(dim)` | `stage != null` 时：贴 `stage.get_texture()` 到 (0,0,840,720)，右侧 440 用镜像街景补齐（标题/对账卡不再露灰带）；雨天叠雨线；`dim` 叠暗色罩 |
| `_draw_customers()` | 2D 不再画人：气泡 / 名字 / 耐心条锚点取 3D 人物的投影（`stage.customer_anchor(i)`、`stage.customer_height[i]`），`serve` 跳动用 `hop` → 3D 人物小跳；收入飘字位置取 `stage.float_point` |
| `_capture_shot()` | 进 2D 帧缓冲前先 `stage.shutdown()` |
| `_build_shot_cache()` | 指纹加入 `street.glb` / `chars.glb` 的 SHA-256（`_file_sha256`），资产变了旧缓存图自动作废 |
| `_prepare_shot_state()` | 固定推进 4.6 s（原 4.3 s）：营业截图现在有 3 位客人，第 3 位正好是本关首位街坊（如 1-2 的王阿姨） |

### 4.3 UI 皮肤（`build_ui.py` → `theme.gd` / `game_ui.gd`）

- `ZaodianTheme.skin_tex(name, margins, content, modulate)`：加载 `res://assets/ui/hd2d/<name>.png`，设九宫格切片、
  内容边距、`axis_stretch_* = TILE`（像素纸纹 1:1 平铺，不拉伸成大色块）。**缺图返回 `null`，调用方自动回退旧 `StyleBoxFlat`**。
- `ZaodianTheme.skin_like(flat, tex_name, margins, modulate)`：拷贝现有 `StyleBoxFlat` 的内容边距 → 保证 UI 布局矩形与原版一致（`07-ui-layout.case` 全部通过正依赖这一点）。
- 换肤对照：`Paper`→`paper_panel`（左 6px 书脊装订线）、`Card`/`card_style`→`card_panel`/`level_card`（2px 墨线 + 右下折角）、
  `Ticket`→`ticket_panel`、`Chip`→`chip_panel`、`Toast`→`toast_panel`、`ProgressBar`→`bar_bg/bar_fill`、`HSeparator`→`rule`（虚线墨线）、
  `Primary/Secondary/KeyCap/Compact/CompactPrimary/CommitSel`→`btn_{primary,secondary,keycap,commit}_{normal,hover,pressed}`（描边 + 顶部高光 + 底部压暗的木牌/纸牌，按下时高光阴影反转）、
  `stamp_style`→`stamp_on`（双线朱印框）、`level_sel/locked/stamp_on/stamp_off`→ 同名贴图（选中红框 / 锁定虚线 / 已盖章）、`tile_style`→`tile`（`low` 用 modulate 压暗）。
- HUD：`hd2d` 模式下把 `hud` 包进 `hud_slip` 纸条（左侧朱红印条 + 撕角），`refresh()` 时同步显隐；缺图或 `2d` 模式退回原裸文字（并保留米白描边兜底）。
- `--render=2d` 时 `ZaodianTheme.skin_enabled = false`，整套 UI 回到旧平面样式。

---

## 5. 验收记录（2026-12-31）

| 项 | 结果 |
|---|---|
| `tools/verify.sh` | **42 passed, 0 failed, 0 errors**（原 40 条 + 新增 `render-default-hd2d`、`render-fallback-2d`） |
| `tools/golden.sh check` | `econ-golden.tsv` 与 6 张界面图全部一致（golden 已用新画面重冻结；经济数值未变） |
| `--render=2d` 回退 | 1-1 备货截图与改造前基线 **逐字节相同**（sha256 `3b0f7742…`） |
| 截图确定性 | 同一命令连跑两次 1-1 营业截图 sha256 相同 |
| 无头冒烟 `--headless --quit-after 5` | 退出码 0，无脚本错误 |
| 真实窗口跑 6 s（`--level=1-1`） | 无 `SCRIPT ERROR` |
| 1-1 全流程截图 | `production/qa/evidence/godot-hd2d/`：`title` `level_select` `1-1_prep` `1-1_service` `1-1_steamer` `1-1_settle` `1-1_level_end` |
| 附加状态冒烟 | 雨（`--state=choice/zhou`）、降温（`--level=1-3 --state=prep_day2`）、街坊站位（`--level=1-2 --state=service` 出现王阿姨模型）均正常 |

复现命令：

```bash
tools/verify.sh
tools/golden.sh check
/Applications/Godot.app/Contents/MacOS/Godot --path . --windowed --resolution 1280x720 -- \
  --level=1-1 --state=service --shot=/tmp/1-1_service.png --shot-cache=off
```

---

## 6. 范围说明与后续扩展

- **范围**：已按“先做 1-1 样板关”落地——1-1 从标题、选关、备货、营业（含蒸笼/打包/街坊入队）、收摊到关末结算全部换成 3D 街景 + 新 UI 并逐项验收。
- **舞台是全局的**：`Stage3D` 挂在 `Main` 上，1-2 ~ 1-6、旧版三天单局、标题、选关、结局都自动走同一套街景与天气/街坊模型（11 个角色模型已全部建好并可按 `kind` 实例化），其余关卡未逐关截图验收，只做了上述冒烟。
- **继续加内容时的入口**：
  - 新布景/道具：改 `build_street.py`，新节点挂到 `Cart/` 或 `Street/` 下；需要在 Godot 里控制的节点名登记到 `Stage3D._bind_street_nodes()` 或 `sync()`。
  - 新街坊外观：在 `build_chars.py` 的 `CHARS` 加一项（外套/头发/裤子/脸型/包/帽），Godot 侧把 `kind` 加进 `Stage3D.NAMED_KINDS`。
  - 新 UI 样式：在 `build_ui.py` 加一张 9-slice 小图，`theme.gd` / `game_ui.gd` 用 `skin_tex` / `skin_like` 接上即可；没接上的样式自动保持原平面旧样。
- **已知取舍**：GL Compatibility（Web / iOS Safari 目标）下没有景深与 SSAO；天空辐照改用常量环境光换确定性与启动速度；3D 客人站位固定在右侧三槽（与原 2D 气泡位置对齐）。
