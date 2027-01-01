#!/usr/bin/env node
// 把 Godot Web 导出产物（默认 build/web）整理成可部署到 Cloudflare Workers Static Assets 的目录（默认 build/web-cf）：
// - index.wasm 原始约 38 MiB，超过 CF 单文件 25 MiB 上限；用 brotli 压缩后仍以 index.wasm 文件名存放
// - 校验压缩/解压前后 sha256 一致
// 用法：node tools/build_web_cf.mjs [src_dir] [dest_dir]
import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";
import crypto from "node:crypto";

const src = process.argv[2] || "build/web";
const dest = process.argv[3] || "build/web-cf";
const LIMIT = 25 * 1024 * 1024;
const sha = (b) => crypto.createHash("sha256").update(b).digest("hex");

if (!fs.existsSync(path.join(src, "index.wasm"))) {
  console.error(`[build_web_cf] 找不到 ${src}/index.wasm`);
  process.exit(1);
}

fs.rmSync(dest, { recursive: true, force: true });
fs.mkdirSync(dest, { recursive: true });

for (const name of fs.readdirSync(src)) {
  const s = path.join(src, name);
  const d = path.join(dest, name);
  if (!fs.statSync(s).isFile()) continue;
  if (name === "index.wasm") {
    const raw = fs.readFileSync(s);
    const br = zlib.brotliCompressSync(raw, {
      params: {
        [zlib.constants.BROTLI_PARAM_QUALITY]: 11,
        [zlib.constants.BROTLI_PARAM_LGWIN]: 24,
      },
    });
    if (sha(zlib.brotliDecompressSync(br)) !== sha(raw)) {
      console.error("[build_web_cf] brotli 压缩往返校验失败");
      process.exit(1);
    }
    fs.writeFileSync(d, br);
    console.log(
      `[build_web_cf] index.wasm ${(raw.length / 1048576).toFixed(2)} MiB -> brotli ${(br.length / 1048576).toFixed(2)} MiB（sha256 校验通过）`,
    );
    if (br.length > LIMIT) {
      console.error("[build_web_cf] 压缩后仍超过 25 MiB，需要换方案（R2 等）");
      process.exit(1);
    }
  } else {
    fs.copyFileSync(s, d);
  }
}

let maxSize = 0;
for (const name of fs.readdirSync(dest)) {
  const size = fs.statSync(path.join(dest, name)).size;
  maxSize = Math.max(maxSize, size);
  console.log(`[build_web_cf] ${name}: ${(size / 1024).toFixed(1)} KiB`);
}
if (maxSize > LIMIT) {
  console.error("[build_web_cf] 存在超过 25 MiB 的文件");
  process.exit(1);
}
console.log(`[build_web_cf] 完成：最大文件 ${(maxSize / 1048576).toFixed(2)} MiB（CF 上限 25 MiB），输出目录 ${dest}`);
