# Web 版与 Cloudflare 部署

线上地址：<https://earlybird.beuady.workers.dev>（Cloudflare Workers，账号 `beuady@gmail.com`，Worker 名 `earlybird`）。

## 组成

| 文件 | 作用 |
|---|---|
| `export_presets.cfg` → `Web` 预设 | Godot 4.7.2 Web 导出（单线程 `thread_support=false`，无需 COOP/COEP 头；GL Compatibility / WebGL2） |
| `.github/workflows/export-web.yml` | GitHub Actions 导出 Web（`web-*` tag 或 workflow_dispatch），产出原始 zip 与 CF 可用 zip 两个 artifact |
| `tools/build_web_cf.mjs` | 把 Godot 导出目录整理为 `build/web-cf`：`index.wasm` 用 brotli q11 预压缩并回环校验 sha256 |
| `deploy/cf/worker.js` | Worker：静态资源走 `env.ASSETS`，仅拦截 `/index.wasm` 返回预压缩字节并补 `Content-Encoding: br` + `encodeBody: "manual"` |
| `wrangler.toml` | Worker 名、入口、`[assets] directory = "build/web-cf"`、`run_worker_first = ["/index.wasm"]` |
| `tools/subset_pixel_font.py` | 重新生成 `FusionPixel12.woff2` 子集（按当前分支用到的字符） |

## 减包结果（v0.3.1 起）

| 项 | 原始 | 处理后 |
|---|---|---|
| `index.wasm` | 37.68 MiB（超过 CF 25 MiB 单文件上限） | brotli 6.58 MiB（`build/web-cf/index.wasm`） |
| `index.pck` | 1.91 MiB | 1.02 MiB（FusionPixel12 字体 958 KB → 2.9 KB 子集） |
| 站点总传输 | ~40 MiB | 约 8 MiB |

- 像素字体子集按 `src/**/*.gd` 字面量 + `data/*.json` 抽取字符（当前 111 个：ASCII + `·×—…←↑→↓○` 等）。增删文案后重跑 `tools/subset_pixel_font.py` 并 `Godot --headless --path . --import`。
- 子集替换后 `tools/golden.sh check` 画面逐字节一致、`tools/verify.sh` 42/42。

## Cloudflare 关键坑：不要让 wasm 被压两层

Cloudflare 会对 Worker 返回的响应自动做边缘压缩。如果手动 `Content-Encoding: br` 同时用普通 `new Response(...)` 返回已压缩 body，edge 会再压一次（响应线缆 ~6.90 MiB ≠ 原文件 6.90 MiB），浏览器只解外层，Godot 拿到仍是 brotli 字节，报
`CompileError: WebAssembly.instantiateStreaming(): expected magic word 00 61 73 6d, found cf ff ff 7f`。

正确写法（已在 `deploy/cf/worker.js`）：

```js
return new Response(res.body, {
  status: res.status,
  headers: {
    "Content-Type": "application/wasm",
    "Content-Encoding": "br",
    "Cache-Control": "public, max-age=3600, no-transform",
  },
  encodeBody: "manual", // 关键：告诉 Workers 运行时 body 已编码，禁止再压
});
```

验证方法：`curl -H "Accept-Encoding: gzip, deflate, br, zstd" https://earlybird.beuady.workers.dev/index.wasm` 的响应体大小应等于 `build/web-cf/index.wasm`（6,902,599 字节）且 sha256 一致；浏览器打开应打印 `Godot Engine v4.7.2` 并进入标题画面。

## 构建与部署

```bash
# 1) 触发 CI 导出（默认分支 main 没有该 workflow，workflow_dispatch 不可用）
git tag -f web-0.3.2 && git push -f origin web-0.3.2

# 2) 下载 EarlyBreakfast-web-cf artifact，解压到 build/web-cf
# 3) 部署（本机 wrangler 已全局安装 /opt/homebrew/bin/wrangler 且已 OAuth 登录）
wrangler deploy
```

若在仓库配置 secrets `CLOUDFLARE_API_TOKEN` 与 `CLOUDFLARE_ACCOUNT_ID`，CI 导出完成后会自动执行 `wrangler deploy`（工作流里已写好该可选步骤）。

## 已知事项

- `workers.dev` 域名在中国大陆常见 DNS 污染/无法直连（本机需走代理访问）；面向海外用户不受影响。如需国内可达，需在 CF 绑定自定义域名。
- 本地 Godot 未安装导出模板，Web 导出只在 GitHub Actions 上跑。
- Godot 的 `SystemFont` 在 Web 不生效：英文版 `$ @ Q ^` 由内嵌 FusionPixel12 子集兜底（已包含这些字符）。
