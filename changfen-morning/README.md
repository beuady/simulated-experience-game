# 《早点：晨光推车》（changfen-morning）

新卖早餐（肠粉）游戏的独立项目根目录。以 **Web 技术**实现，旧仓库文件全部不参与本项目构建与发布。

- 游戏设计文档（GDD）：[`docs/GDD.md`](./docs/GDD.md)
- 开发/分支/发布流程：[`docs/DEV-WORKFLOW.md`](./docs/DEV-WORKFLOW.md)
- 当前状态：**P0 规划阶段**（仅文档，未写业务代码）
- 开发分支：`feat/changfen-web`

## 规划摘要

- **核心循环**：看天气选街角 → 看晨光黑板选套餐卡（选卡即备料，不调价）→ 出摊做肠粉（抽屉蒸炉火候 → 刮板卷切淋酱 → 纸盒盖章）→ 完美肠粉赚小费/触发有缘人小剧场进手账 → 收摊对账三选一 → 7 天完成三件心愿（招牌 → 家乡肠粉 → 街角小店）→ 账 × 手账长出结局。
- **技术栈**：Vite + TypeScript + Canvas 2D + DOM/CSS UI + WebAudio；Vitest 单测 + Playwright 冒烟；Cloudflare Pages 静态部署。
- **发布流程**：`feat/*` → `develop` 自测 + CI 预览 → 通知主人体验确认 → 合并 `master` → GitHub Actions 自动构建测试并部署 Cloudflare Pages 生产。

## 待确认（详见 GDD §10）

CF Pages 项目名、GitHub secrets（`CLOUDFLARE_API_TOKEN` / `CLOUDFLARE_ACCOUNT_ID`）、`master` 分支创建方式、美术路线（纯 2D 像素 vs 3D 预渲染）、是否同步英文。
