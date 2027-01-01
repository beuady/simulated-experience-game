# 开发 / 分支 / 发布流程（changfen-morning）

> 完整背景见 [`GDD.md`](./GDD.md) §8。当前仓库旧根目录文件不参与本项目。

## 分支

| 分支 | 角色 | 说明 |
|---|---|---|
| `master` | 生产/主分支 | 只接受 `develop` 的合并（主人确认后）；push 即触发生产发布到 CF Pages |
| `develop` | 开发集成分支 | 功能合入这里；push 自动跑测试并部署 CF Pages **预览站** 供主人体验 |
| `feat/<功能名>` | 开发分支 | 从 `develop` 切出；当前为 `feat/changfen-web` |

## 迭代流程

1. `git checkout develop && git checkout -b feat/<功能名>`（或当前 `feat/changfen-web`）
2. 只在 `changfen-morning/` 内开发（旧文件不碰）
3. 本地自测（下列清单全绿）
4. 合并到 `develop` 并 push → GitHub Actions 自动：typecheck → Vitest → build → Playwright → CF Pages 预览部署
5. **通知主人**（给预览 URL + 本轮改动摘要 + 已知问题），等待体验确认
6. 主人确认后：`develop` → `master` 合并并 push → GitHub Actions 生产部署（`changfen-morning.pages.dev`）；需要时打 tag `vX.Y.Z`
7. 出问题：CF Pages 回滚到上一个 deployment，或 revert 提交再走 master CI

> 红线：未获主人确认，不合并 `master`、不触发生产部署。

## 自测清单（每轮交付前）

- [ ] `npm run typecheck`
- [ ] `npm run test:unit`（Vitest：规则、火候窗口、热力/口碑、结局判定）
- [ ] `npm run build`
- [ ] `npm run test:e2e`（Playwright 真实点击路径：标题→选街角→选套餐→做肠粉→出餐→收摊；含完美/蒸裂/走客分支）
- [ ] 本地 `npm run dev` 人工体验 ≥ 1 天；键鼠 / 触屏可用
- [ ] 首屏 ≤ 2s、60fps；844×390 横屏不溢出；存档刷新可续
- [ ] 本轮无未提交改动；提交信息清晰（中文或英文均可）

## CI / Cloudflare 配置（待主人确认后配置）

- 新增工作流：`.github/workflows/changfen-morning.yml`（只新增，不改旧工作流）
  - `on.push.branches: [develop, master]`，`paths: ['changfen-morning/**', '.github/workflows/changfen-morning.yml']`
  - Node 22；`working-directory: changfen-morning`；`npm ci`
  - 步骤：typecheck → unit test → build → Playwright（chromium）→ `wrangler pages deploy dist --project-name=changfen-morning --branch=<branch>`
    - `develop` → 预览 URL（`develop.changfen-morning.pages.dev`）
    - `master` → 生产（`changfen-morning.pages.dev`）
- 仓库 secrets 需要：`CLOUDFLARE_API_TOKEN`、`CLOUDFLARE_ACCOUNT_ID`（当前未配置；本机 wrangler 已 OAuth 登录 `beuady@gmail.com`，可协助本地 `wrangler pages project create` 及手动首部署）
- `master` 分支：当前仓库不存在（默认分支为 `main`，另有旧 `dev/1.0.0`、`dev/2.0.0`、`overseas/en`）；首次发布前按主人确认从 `main` 切出 `master`，仅合入 `changfen-morning/` 相关内容。

## 常用命令（P1 起生效）

```bash
cd changfen-morning
npm ci
npm run dev
npm run typecheck
npm run test:unit
npm run build
npm run test:e2e
npx wrangler pages deploy dist --project-name=changfen-morning --branch=develop
```
