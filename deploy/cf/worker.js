// Cloudflare Worker：静态资源走 Workers Static Assets（build/web-cf），
// 仅拦截 /index.wasm：仓库里存的是 brotli 压缩后的字节（原始 wasm 约 38 MiB，
// 超过 CF 25 MiB 单文件上限），这里补上 Content-Encoding: br 让浏览器透明解压。
export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === "/index.wasm") {
      const assetReq = new Request(url.toString(), {
        method: "GET",
        headers: { "Accept-Encoding": "identity" },
      });
      const res = await env.ASSETS.fetch(assetReq);
      if (!res.ok) return res;
      const headers = new Headers(res.headers);
      headers.set("Content-Encoding", "br");
      headers.set("Content-Type", "application/wasm");
      headers.set("Cache-Control", "public, max-age=3600");
      return new Response(res.body, { status: res.status, headers });
    }
    return env.ASSETS.fetch(request);
  },
};
