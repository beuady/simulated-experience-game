// Cloudflare Worker：静态资源走 Workers Static Assets（build/web-cf）。
// 仓库里的 index.wasm 是 brotli 预压缩后的字节（原始约 38 MiB，超过 CF 25 MiB 单文件上限）。
// 返回时必须带 `encodeBody: "manual"`：否则 Workers 运行时会认为 body 未编码，
// 叠加 Cloudflare 边缘自动压缩变成双层 br，浏览器只解一层仍拿到压缩字节导致 wasm 启动失败。
export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === "/index.wasm") {
      const res = await env.ASSETS.fetch(new Request(url.origin + "/index.wasm", { method: "GET" }));
      if (!res.ok) return res;
      return new Response(res.body, {
        status: res.status,
        headers: {
          "Content-Type": "application/wasm",
          "Content-Encoding": "br",
          "Cache-Control": "public, max-age=3600, no-transform",
        },
        encodeBody: "manual",
      });
    }
    return env.ASSETS.fetch(request);
  },
};
