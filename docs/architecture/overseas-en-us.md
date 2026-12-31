# 海外英文版（overseas/en）说明

本分支是《早点》（Early Bird）的英文海外版：玩法、关卡结构、数值与中文版完全一致，只把题材从「中式早点摊」换成「美国街角贝果早餐车」，并把全部玩家可见文案英文化。中文母版保留在 `master`。

## 分支与范围

- 分支：`overseas/en`（自 `c647314` 切出）
- 只改文本与排版；`data/balance.json` 数值零改动，`econ-golden.tsv` 与 `master` 逐字节一致（200 seeds × 13 方案 × 6 策略）。
- 不在范围内：`tools/econ_sim.gd` 策略名、`tools/level_check.gd` 断言说明、`tools/m_e_deadlock_repro.gd` 等开发工具内部中文（保持输出基线不变，非玩家可见）。

## 世界观与菜单映射

| 旧（中文版） | 新（overseas/en） | 说明 |
|---|---|---|
| 店名「早点」 | **Early Bird** | 3D 招牌 / 小黑板 / 结算 / 结局同步 |
| 蛋肠 | Egg Bagel（短名 Egg） | `egg` |
| 肉肠 | Bacon Bagel（短名 Bacon） | `meat` |
| 蛋肉 | BEC Bagel（短名 BEC） | `mixed`，Bacon-Egg-Cheese |
| 双蛋 | Double Egg Bagel（短名 2-Egg） | `double_egg` |
| 双肉 | Double Bacon Bagel（短名 2-Bacon） | `double_meat` |
| 蒸笼 | Warmer | 3D 笼屉/保温箱通用称法 |
| 打包区 | To-go | 外带袋 |
| 元/¥ | 美元 `$%.2f` | `_yuan()` 统一格式化 |

## 角色与章节

| 旧 | 新 |
|---|---|
| 王阿姨 | Mrs. Alvarez（1-2 保蛋贝果、1-6 结局线） |
| 学生 | Zoe（期末周折扣） |
| 老李 | Leo（借 $6 还 $8） |
| 老周 | Big Mike（工班 5 份 BEC 批发） |
| 小陈 | Nurse Chen（1-6 主目标 / 结局印章） |
| 普通客人 | Frank / Maya / Danny / Rosa / Big Ed / Sam / Andre / Mr. Lin / Grace |
| 第一章 · 老街账本 | Chapter 1 · A Month on Main Street（Ledger 界面题为 Main Street Ledger） |

关卡标题：1-1 First Light、1-2 Rain & Mrs. Alvarez、1-3 Finals Week & Daily Vows、1-4 Crew Order & Double Egg、1-5 Rush Hour & 2× Bacon、1-6 Main Street Final。关卡 `id`、`goal` 类型与阈值一律未动。

## 文本与排版适配（相对 master 的代码改动）

- **货币格式**：`src/main.gd` / `src/level_goals.gd` 的 `_yuan()` 从 `¥%d` 改为 `$%.2f`。
- **字体回退**：`assets/fonts/NotoSansSC-Subset.ttf` 缺 `$ @ Q ^` 四个 ASCII 字形；`game_ui.build()` 给正文样式加 `fallbacks`（系统无衬线 Helvetica Neue / Arial / Segoe UI / DejaVu Sans / Liberation Sans → FusionPixel12），保证 `$`、大写 Q 等正常显示。
- **换行**：`main.gd _wrap()` 英文按单词折行，单个超长词或纯中文（无空格）退回逐字折行；结局卡正文不再断词。
- **3D 文字**：`stage_3d.gd` 新增 `_fit_label()` 按实测宽度缩放 `Label3D`（招牌 `Early Bird`、小黑板 `To-go N`），常量 `SIGN_PIXEL_SIZE` / `PACK_PIXEL_SIZE`。
- **UI 防溢出（英文比中文更长）**：
  - 气泡与售出明细改用 `_item_short` 短名；`_packed_detail` 用 `%s×%d`、阈值 16；`_draw_packed` 改 ASCII 括号。
  - 保温箱状态行压缩为 `Warmer: … | to-go …`；预留行缩短为 `Held egg %d · bacon %d | sell egg %d · bacon %d`。
  - 备货行库存值改为 `%d · %s (+%d free)` / `%d · %s`，避免 1-4 继承库存时账本超宽。
  - 售货库存格改为「大数字 + 品项短名」（`10` / `Egg`…），1-6 五品项并排不溢出；底部热键提示同步用短名并自动换行。
  - 街坊请求正文缩短到一行内（`content.json` 与 `main.gd` 默认内容同步）：`Hold a bagel for her grandson` / `Crew: 5 BEC bagels a day, $1 off` / `Finals week: $1 off egg bagels` / `Borrow $6, pay back $8`。
  - 选关标题缩为 `Main Street Ledger · <章节名>`；1-5 关名定为 `Rush Hour & 2× Bacon` 适配卡片宽度。
  - 租金剩余天数补单复数：`1 day left` / `2 days left`。
- **测试同步**：`tools/level_check.gd` 4 条文本断言、`tools/verify/cases/06-level-m2.case` 的预览断言改为英文（`Sold 26 / 24 items`、`Zero-stockout streak 2 / 2 days`、`Gross $165.00 / $165.00`、`Nurse Chen`、`Carried stock: egg 7 bacon 3`、`Double Egg Bagel`）。

## 验证结果

| 项 | 结果 |
|---|---|
| `tools/verify.sh` | 42 passed, 0 failed, 0 errors |
| `Godot --headless --path . -s res://tools/level_check.gd` | PASS · 209 项 |
| 200-seed 经济模拟 | 与 master 的 `econ-golden.tsv` 逐行一致（数值零变化） |
| 状态转储 CJK 扫描 | 18 个状态（选关 / 备货 / 售货 / 保温 / 结算 / 关末 / 进位 / 1-2～1-6 / legacy 三态）无中文残留 |
| golden | 已在本分支重冻结（`tools/golden.sh freeze` 后 `check` 通过），内容为英文画面 |
| 视觉证据 | `production/qa/evidence/overseas-en-us/`（14 张 1280×720） |

## 常用命令

```bash
# 运行英文版
/Applications/Godot.app/Contents/MacOS/Godot --path . -- --level=1-1 --state=prep

# 验证三件套
tools/verify.sh
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s res://tools/level_check.gd
tools/golden.sh check

# 渲染回退（2D 版同样为英文）
/Applications/Godot.app/Contents/MacOS/Godot --path . -- --render=2d --level=1-1 --state=service
```
