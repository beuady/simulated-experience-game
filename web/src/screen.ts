// The canvas kit: the palette, the logical size, scaling, text and buttons.
// Game-specific drawing stays in src/main.ts.
export const W = 640, H = 360;
export const PIXEL = true;
export const FONT = "'DejaVu Sans Mono','Menlo','Consolas',monospace";

/** The six o'clock light palette: warm food and people, cool street. */
export const C = {
  sky0: '#7fa8c9', sky1: '#f2c795', bldg: '#3a4a60', bldg2: '#2f3d50',
  winOff: '#596c83', winOn: '#ffe0a2',
  road: '#55616f', road2: '#6a7684',
  cart: '#6a4a30', cart2: '#8a6540', cart3: '#4a3320',
  wood: '#8a6a42', awning: '#c8402a', awning2: '#a83a2e',
  paper: '#f2e8d5', paper2: '#e3d4b8', ink: '#2a241c', inkSoft: '#6f6249',
  seal: '#c8402a', good: '#2f7a52', bad: '#a83a2e',
  text: '#d6dfe9', dim: '#8b98a8', cream: '#fff8e8',
  hud: '#1c2634', hudSoft: '#3f4d60',
} as const;

export const canvas = document.getElementById('game') as HTMLCanvasElement;
export const ctx = canvas.getContext('2d') as CanvasRenderingContext2D;

export function fit(): void {
  const k = Math.min(innerWidth / W, innerHeight / H);
  const s = PIXEL ? Math.max(1, Math.floor(k)) : k;
  // Draw at the screen's real resolution even for the pixel look: shapes stay blocky,
  // but the ledger's text is rendered sharp instead of being upscaled and smeared.
  const r = s * (devicePixelRatio || 1);
  canvas.width = Math.round(W * r); canvas.height = Math.round(H * r);
  canvas.style.width = Math.round(W * s) + 'px'; canvas.style.height = Math.round(H * s) + 'px';
  canvas.style.marginTop = Math.max(0, Math.floor((innerHeight - H * s) / 2)) + 'px';
  canvas.style.imageRendering = 'auto';
  ctx.setTransform(r, 0, 0, r, 0, 0); ctx.imageSmoothingEnabled = true;
}

export function clear(c: string): void { ctx.fillStyle = c; ctx.fillRect(0, 0, W, H); }

export function text(s: string, x: number, y: number, size: number, c: string, align: CanvasTextAlign = 'center'): void {
  ctx.fillStyle = c; ctx.font = `${size}px ${FONT}`; ctx.textAlign = align;
  ctx.textBaseline = 'middle'; ctx.fillText(s, x, y);
}

export function wrapText(str: string, maxW: number, size: number): string[] {
  ctx.font = `${size}px ${FONT}`;
  const out: string[] = []; let cur = '';
  for (const ch of str) {
    if (ch === '\n') { out.push(cur); cur = ''; continue; }
    const test = cur + ch;
    if (ctx.measureText(test).width > maxW && cur.length) { out.push(cur); cur = ch; }
    else cur = test;
  }
  if (cur) out.push(cur);
  return out;
}

export function btn(x: number, y: number, w: number, h: number, label: string, filled = false): void {
  ctx.fillStyle = filled ? C.awning : 'rgba(242,232,213,0.55)';
  ctx.fillRect(x, y, w, h);
  ctx.strokeStyle = 'rgba(42,36,28,0.45)'; ctx.lineWidth = 1;
  ctx.strokeRect(x + 0.5, y + 0.5, w - 1, h - 1);
  text(label, x + w / 2, y + h / 2 + 0.5, 10, filled ? C.paper : C.ink);
}

export function keyBtn(x: number, y: number, w: number, label: string): void {
  ctx.fillStyle = 'rgba(18,26,38,0.82)'; ctx.fillRect(x, y, w, 24);
  ctx.strokeStyle = 'rgba(214,223,233,0.35)'; ctx.lineWidth = 1;
  ctx.strokeRect(x + 0.5, y + 0.5, w - 1, 23);
  text(label, x + w / 2, y + 12.5, 10, C.text);
}

addEventListener('resize', fit);
fit();
