# 项目协作规则（TEAM）

> 维护者：助理9527（协调层）。这份文件定义谁改哪里、任务怎么交接、哪些事需要主人拍板。
> 生效范围：`simulated-experience-game` 仓库。

## 角色

| 角色 | 谁 | 负责 |
|---|---|---|
| 主人 | 你 | 只做方向与决策（见下方决策清单） |
| 协调 | 助理9527 | 拆解、分发、验收、留痕、上报；不写代码 |
| 执行 | 项目工作区 agent | 仓库内实现、构建、提交；完成后回报协调 |
| 产品 | Product Man | GDD、Epic/Story、里程碑、范围与排期 |
| 美术 | Art Girl | Art Bible、资产规格、概念图/生成图 |
| 开发 | Dev Man | 架构与 ADR、技术方案、代码评审、起 worker |

## 文件归属（同一时间只有一个 owner）

| 路径 | owner |
|---|---|
| `design/game-brief.md`、`design/gdd/`、`design/registry/` | Product Man |
| `design/ux/` | Product Man 写流程，Art Girl 管视觉 |
| `design/art/`、`design/assets/` | Art Girl |
| `production/epics/`、`production/sprints/` | Product Man |
| `production/status/`、`production/TEAM.md` | 助理9527 |
| `docs/architecture/`、`docs/adr/` | Dev Man |
| `src/`、`scenes/`、`tests/`、`data/` | Dev Man（经 worker 或项目 agent 执行） |
| `assets/`（最终素材） | 执行者导入；源文件由 Art Girl 提供 |
| `production/session-state/` | 当前执行 agent |

## 交接格式

协调发给专家/执行的任务，必须写清：

1. **目标**：这次要产出什么。
2. **输入**：相关文件绝对路径（本仓库内）。
3. **边界**：只做哪些、明确不做什么。
4. **完成标准**：可验证的条目。
5. **回报**：完成后发回协调，附改动清单与验证结果。

执行 agent 完成后，向协调回报：改了什么、验证命令与结果、风险/未决项。

## 决策清单（只有主人拍板）

1. 产品方向：目标用户、核心体验、设计支柱
2. 版本范围：这版做什么、砍什么
3. 美术方向：风格/配色/关键资产（从 2–3 个选项里选）
4. 商业化：买断/内购/广告、付费点
5. 技术选型：引擎、平台、关键依赖
6. 里程碑与上线：go / no-go

其余（命名、拆 story、实现细节、参数调优、资产规格细节）由对应角色自行决定。

## 工作区规则

- **不碰**主人正在使用的 `dev/1.0.0` 工区，除非主人明确要求。
- 代码改动走独立分支/worktree；合并前给主人看 diff。
- 同一文件同一时间只有一个 owner；跨目录改动先在总控事项里声明。
- 提交信息写清动机；不提交构建产物与密钥。
- 每次交付记到「simulated-experience-game 项目总控」事项。

## 沟通路径

- 主人 → 助理9527：方向与决策。
- 助理9527 → 项目工作区 agent：执行任务。
- 助理9527 → Product Man / Art Girl / Dev Man：专业产出。
- 项目工作区 agent → 助理9527：完成回报、阻塞、需要决策的事。
- 专家 bot 不直接改代码；需要改代码时把方案交给协调，由执行层落地。

## 决策模式（2026-12-14 起）

主人已授权 **助理9527 代为决策**：玩法方向、内容范围（在既定预算内）、验收标准由 9527 定；主人只在最终体验上验收，以及预算、平台、商业化等硬约束变化时介入。

- 9527 每轮交付一个可玩快照，按「好玩验收线」评审后请主人做 3 分钟体验检查。
- 好玩验收线：第一天后能说出赚亏原因；每天至少 1 个带代价的取舍；3 天内 ≥3 种决策情境；结局可回读且对应关键决定；至少 2 条明显不同的重开路线；手感与信息可读性达标。
- 专家 bot 的产出由 9527 汇总决策后，再交执行层落地。

## Worker 会话规则（2026-12-14 起）

开发任务**不复用同一个 worker 会话**：一个里程碑/任务起一个全新的 worker 会话，避免上下文累积与溢出。

- 新会话接手未提交草稿时：先 `git status`/`git diff` 分辨归属，只继续本任务的改动，不 reset/stash，不碰其它会话的文件。
- 提交时用明确的文件列表（`git add <paths>`），不要 `git add -A`。

## 产出提交规则（2026-12-14 起）

每个智能体的产出由它自己提交到 git，不再由执行层代交。

- **Art Girl**：图片资产 → `assets/art/**`，美术规范 → `design/art/**`；PNG 与其 `.import` 一起提交（必要时先跑 Godot `--headless --import`）。
- **Product Man**：GDD/需求/规格 → `design/gdd/**`、`design/ux/**`、`production/epics/**`。
- **Dev Man**：架构/ADR/评审 → `docs/architecture/**`、`docs/adr/**`。
- **9527**：协作规则与状态 → `production/TEAM.md`、`production/status/**`。
- **执行层 worker**：只提交代码与它自己生成的导入/构建产物，不代交别人的资产与文档。

提交协议：
- 先 `git status` 确认；只 `git add <自己的路径>`，**禁止 `git add -A`**。
- 提交信息前缀：`art:` / `design:` / `docs:` / `coord:`。
- 同一工作区多人提交时按文件归属串行；遇到 `index.lock` 等待几秒重试，不 reset/stash/checkout 别人的改动。

## 验收规范（2026-12-14 起）

验收优先用文本断言，不靠模型读图。完整协议见 `docs/architecture/verify-protocol.md`。

- 每轮第一条验收命令是 `tools/verify.sh`（待实现）：headless、不产图、输出 `PASS/FAIL` 行；失败带字段级差异。
- 逻辑/数值/流程/经济改动：用 `--dump-state` 状态 JSON + 断言、econ_sim 表格、日志断言；不读图。
- UI 改动用 golden 逐字节对比；预期变化就 freeze。
- 只有「布局溢出、配色/像素风、动效手感」三类才读图，且最多 1 张；单次验收读图上限 2 张。
- 执行层回报只贴 PASS/FAIL 与关键字段，不贴整份 JSON、不贴图。

- 同一场景/状态只截一次：状态、配置或内容未变就复用已有截图；需要多状态时用 `--state` 一次生成并复用，不重复截同一张。

## 执行 agent（2026-12-14 起）

- 执行层 worker 默认使用 **Cursor**（`--agent cursor`），不再默认 Claude；需要 Claude/Codex 时显式指定。
- 新建 bot 默认 agent 也用 cursor（`bot create --agent cursor`）。
- 首次切换时先用一个小任务验证 Cursor worker 的权限、工具与回报格式。
