// The game: the one-shot's script, carried over as it was. The grow step splits it
// by what the code does and moves it to TypeScript.
import './config.js';

'use strict';
// The one-shot's starter: only what the checks read. Keep the fixed step, the clock hook,
// window.game and the play and figures scenes. Everything else is the game's own.

// ---- Built to be checked ----------------------------------------------------------------
import { params, clock, seedFrom, install } from './hook';
import { CONFIG, tune } from './config';
import { C, canvas, ctx, W, H, clear, text, wrapText, btn, keyBtn } from './screen';
import { startAudio, toggleMuted, toneTick, toneOpen, toneSale, toneGoal, toneBad, toneWarm } from './audio';
import { yuan, signed, itemName, unitCostFen, prepCostFen, priceMultiplier, repMultiplier, forecastCount } from './game/rules';
import type { GameState, Customer, ChoiceOption, Order, Loose } from './game/types';

const STEP = 1 / 60;            // simulation step in seconds
const TITLE = '早点';
const CONTROLS = ['Enter 开始', '↑↓ 选行  ←→ 调整', '1 蛋肠  2 肉肠（豆浆自动送）', 'P 暂停  M 静音'];

let seed: number;
function rng(): number {
  seed = (seed + 0x6D2B79F5) | 0;
  let t = Math.imul(seed ^ (seed >>> 15), seed | 1);
  t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
}
const events: Record<string, Loose>[] = [];
const bootIssues: string[] = [];
function note(type: string, data?: Record<string, Loose>): void {
  const t = state ? Math.round(state.t * 100) / 100 : 0;
  events.push(Object.assign({ t, type }, data || {}));
  if (events.length > 50) events.shift();
}
function guardMoney(where: string): void {
  if (!Number.isFinite(state.money) || !Number.isFinite(state.income)) {
    note('nonfinite', { where, money: state.money, income: state.income });
  }
}

// ---- Input ------------------------------------------------------------------------------
const down = new Set<string>(), hit = new Set<string>();
const pressed = (code: string): boolean => hit.has(code);
addEventListener('keydown', (e: KeyboardEvent) => {
  startAudio();
  if (e.code === 'Enter' && scene === 'play' && state.phase === 'name') { e.preventDefault(); confirmName(); return; }
  if (!e.repeat) { down.add(e.code); hit.add(e.code); }
  if (e.code === 'Space' || e.code.startsWith('Arrow')) e.preventDefault();
});
addEventListener('keyup', (e: KeyboardEvent) => down.delete(e.code));
addEventListener('blur', () => down.clear());
addEventListener('pointerdown', () => { startAudio(); });

const clicks: { x: number; y: number }[] = [];
canvas.addEventListener('pointerdown', (e: PointerEvent) => {
  const r = canvas.getBoundingClientRect();
  clicks.push({ x: (e.clientX - r.left) * W / r.width, y: (e.clientY - r.top) * H / r.height });
});

// ---- Naming: the player's own shop name -------------------------------------------------
const nameLayer = document.getElementById('nameLayer') as HTMLElement;
const nameInput = document.getElementById('shopNameInput') as HTMLInputElement;
let shopName = '';
let nameShown = false;
function positionNameLayer(): void {
  const r = canvas.getBoundingClientRect();
  const s = Math.max(0.7, r.width / W);
  nameLayer.style.left = Math.round(r.left + (W / 2 - 180) * s) + 'px';
  nameLayer.style.top = Math.round(r.top + 128 * s) + 'px';
  nameLayer.style.width = Math.round(360 * s) + 'px';
  nameLayer.style.fontSize = (10 * s) + 'px';
}
function syncNameLayer(show: boolean): void {
  if (show === nameShown) return;
  nameShown = show;
  nameLayer.style.display = show ? 'block' : 'none';
  if (show) {
    positionNameLayer();
    nameInput.maxLength = Math.round(tune.nameMax);
    nameInput.value = '';
    nameInput.placeholder = '早点';
    nameInput.focus();
  }
}
function confirmName(): void {
  if (!state || state.phase !== 'name') return;
  const v = (nameInput.value || '').trim().slice(0, Math.round(tune.nameMax));
  shopName = v || '早点';
  state.shopName = shopName;
  state.phase = 'prep';
  syncNameLayer(false);
  flash(`「${shopName}」开张了。`);
  toneWarm();
}
addEventListener('resize', () => { if (nameShown) positionNameLayer(); });

// ---- Game state -------------------------------------------------------------------------
interface Field { key: 'eggPrice' | 'stockEgg' | 'meatPrice' | 'stockMeat' | 'stockSoy'; label: string; step: number; min: number; max: number; stock?: boolean; }
const FIELDS: Field[] = [
  { key: 'eggPrice', label: '价格', step: 50, min: 100, max: 1000 },
  { key: 'stockEgg', label: '备货', step: 1, min: 0, max: 99, stock: true },
  { key: 'meatPrice', label: '价格', step: 50, min: 100, max: 1400 },
  { key: 'stockMeat', label: '备货', step: 1, min: 0, max: 99, stock: true },
  { key: 'stockSoy', label: '备货', step: 1, min: 0, max: 99, stock: true },
];
const NAMES = ['老陈', '阿芳', '小周', '老赵', '大叔', '小吴', '阿强', '老孙', '娟姐'];

let scene: string;
let state: GameState;
function reset(): void {
  seed = seedFrom(CONFIG.seed as number);
  state = ({
    t: 0, day: 1, phase: 'prep',
    money: Math.round(tune.startMoney * 100),
    eggPrice: Math.round(tune.eggPrice * 100),
    meatPrice: Math.round(tune.meatPrice * 100),
    stockEgg: Math.round(tune.startStockEgg),
    stockMeat: Math.round(tune.startStockMeat),
    stockSoy: Math.round(tune.startStockSoy),
    rep: tune.repStart,
    income: 0, cost: 0, soldToday: 0, leftover: 0,
    dayLines: [], log: [],
    queue: [], arrivals: [], spawnT: 0,
    target: 0, goalDone: false,
    weather: 'clear', costMul: 1,
    memoryGift: false,
    creditGiven: false, creditReturned: false,
    protection: 0, rentPaid: false,
    choice: null, ending: null,
    floats: [], flash: null,
    windowsLit: 0, prepField: 0,
    hint: '',
  } as unknown as GameState);
  prepareDay();
  state.shopName = shopName || '早点';
  if (!shopName) state.phase = 'name';
}
function prepareDay(): void {
  state.phase = 'prep';
  state.income = 0; state.cost = 0; state.soldToday = 0; state.leftover = 0;
  state.dayLines = []; state.queue = []; state.arrivals = []; state.spawnT = 0;
  state.goalDone = false; state.choice = null;
  state.weather = state.day === tune.rainDay ? 'rain' : 'clear';
  state.costMul = state.weather === 'rain' ? 1 + tune.priceShock : (state.day === tune.days ? tune.day3Cost : 1);
  state.target = Math.max(3, Math.round(tune.dailyGoal * (state.weather === 'rain' ? tune.rainDemand : 1)));
  state.hint = state.day === 1 ? '定价、备货，然后开门。一单里可能同时有蛋肠、肉肠和豆浆，都要出完。' : '';
}
const unitCost = (item: string, mul: number = state.costMul): number =>
  unitCostFen(item === 'egg' ? tune.eggCost : item === 'meat' ? tune.meatCost : tune.soyCost, mul);

function prepCost(): number {
  return prepCostFen(state.stockEgg, state.stockMeat, state.stockSoy, unitCost('egg'), unitCost('meat'), unitCost('soy'));
}
function priceMul(): number {
  const eggRef = Math.max(1, Math.round(tune.eggPrice * 100));
  const meatRef = Math.max(1, Math.round(tune.meatPrice * 100));
  return priceMultiplier(state.eggPrice, state.meatPrice, eggRef, meatRef, tune.priceElasticity);
}
function repMul(): number {
  return repMultiplier(state.rep);
}
function forecastCustomers(): number {
  return forecastCount(tune.customersBase, state.weather === 'rain' ? tune.rainDemand : 1, priceMul(), repMul());
}
function addLine(t: string, amt: number): void {
  state.dayLines.push({ text: t, amt });
}
function log(s: string): void { state.log.push(s); }
function flash(s: string): void { state.flash = { text: s, t: 2.4 }; }

// ---- Flow -------------------------------------------------------------------------------
function adjustField(i: number, dir: number): void {
  const f = FIELDS[i]; if (!f) return;
  let v = state[f.key] + dir * f.step;
  const max = f.stock ? Math.round(tune.maxStock) : f.max;
  if (v < f.min || v > max) return;
  if (f.stock) {
    const old = state[f.key]; state[f.key] = v;
    if (prepCost() > state.money) { state[f.key] = old; flash('手上的钱不够备这么多。'); return; }
  } else {
    state[f.key] = v;
    toneTick();
  }
}
function openShop(): void {
  const cost = prepCost();
  if (cost > state.money) { flash('钱不够备货。'); return; }
  state.money -= cost; state.cost += cost;
  guardMoney('open');
  note('open', { cost, money: state.money, price: state.eggPrice, day: state.day });
  addLine(`备料 蛋肠${state.stockEgg} 份 / 肉肠${state.stockMeat} 份 / 豆浆${state.stockSoy} 份`, -cost);
  if (state.day === 2) { log('第2天：老陈今天没来。'); addLine('老陈今天没来', 0); }
  buildCustomers();
  state.phase = 'service';
  state.spawnT = 0.35;
  toneOpen();
}
function buildCustomers(): void {
  const base = forecastCustomers();
  const list: Partial<Customer>[] = [];
  for (let i = 0; i < base; i++) list.push({ kind: 'generic' });
  const put = (i: number, kind: string): void => { if (i < list.length) list[i] = { kind }; };
  if (state.day === 1) { put(2, 'wang'); }
  if (state.day === 2) { put(2, 'wang'); put(5, 'li'); }
  if (state.day === 3) {
    put(2, 'wang');
    if (state.creditGiven) put(4, 'li');
    if (state.memoryGift) { list.push({ kind: 'extra' }, { kind: 'extra' }); }
  }
  for (const c of list) {
    let order: Order;
    if (c.kind === 'wang') { c.name = '王阿姨'; order = { egg: 1, meat: 0, soy: 1 }; }
    else if (c.kind === 'li') { c.name = '小李'; order = { egg: 0, meat: 2, soy: 1 }; }
    else {
      c.name = NAMES[Math.floor(rng() * NAMES.length)];
      const rolls = 1 + (rng() < 0.4 ? 1 : 0);
      let egg = 0, meat = 0;
      for (let i = 0; i < rolls; i++) { if (rng() < 0.55) egg++; else meat++; }
      const soy = rng() < 0.7 ? (rng() < 0.35 ? 2 : 1) : 0;
      order = { egg, meat, soy };
    }
    c.order = order; c.served = { egg: 0, meat: 0, soy: 0 };
    c.x = 250; c.tx = 250; c.patience = tune.patience; c.maxPatience = tune.patience; c.state = 'wait';
  }
  state.arrivals = list as Customer[];
}
function spawnNext(): void {
  if (!state.arrivals.length || state.queue.length >= 3) return;
  const c = state.arrivals.shift();
  if (!c) return;
  if (c.kind === 'li' && state.creditGiven && !state.creditReturned && state.day === 3) {
    state.creditReturned = true;
    const amt = Math.round(tune.creditReturn * 100);
    state.money += amt; state.income += amt; guardMoney('credit-return');
    addLine('小李还钱', amt);
    log('第3天：小李把赊的账还了。');
    flash(`小李还了 ${yuan(amt)}。`);
    toneWarm();
  }
  c.x = 232 + state.queue.length * 64; c.tx = 250 + state.queue.length * 64;
  state.queue.push(c);
}
function removeFront(): void {
  state.queue.shift();
}
function serve(item: string): void {
  if (state.phase !== 'service' || state.choice) return;
  if (item !== 'egg' && item !== 'meat') return;
  const c = state.queue[0];
  if (!c) return;
  const left = c.order[item] - c.served[item];
  if (left <= 0) { toneBad(); flash(`这一单里没有${itemName(item)}了。`); return; }
  const stockKey = item === 'egg' ? 'stockEgg' : 'stockMeat';
  if (state[stockKey] <= 0) { flash(`${itemName(item)}卖完了。`); toneBad(); return; }
  state[stockKey]--;
  c.served[item]++;
  let price = item === 'egg' ? state.eggPrice : state.meatPrice;
  if (!Number.isFinite(price)) {
    note('price-fallback', { item, got: price });
    price = Math.round((item === 'egg' ? tune.eggPrice : tune.meatPrice) * 100);
  }
  state.money += price; state.income += price; state.soldToday++;
  guardMoney('sale');
  note('sale', { item, price, money: state.money });
  addLine(`${c.name}：${itemName(item)} ×1`, price);
  state.floats.push({ x: c.x + 8, y: 250, t: 0, text: '+' + yuan(price), col: '#ffd890' });
  state.windowsLit = Math.min(Math.round(tune.windowsMax), state.windowsLit + 1);
  toneSale();
  if (!state.goalDone && state.soldToday >= state.target) {
    state.goalDone = true; flash('今日目标达成。'); toneGoal();
  }
  const rollsDone = c.served.egg >= c.order.egg && c.served.meat >= c.order.meat;
  if (!rollsDone) return;
  if (c.order.soy > 0) {
    const given = Math.min(c.order.soy, state.stockSoy);
    state.stockSoy -= given;
    if (given > 0) addLine(`${c.name}：豆浆（送${given > 1 ? ' ×' + given : ''}）`, 0);
    if (given < c.order.soy) { state.rep = Math.max(0, state.rep - 0.15); flash('豆浆不够，客人有点失望。'); }
  }
  state.rep = Math.min(5, state.rep + 0.15);
  if (rng() < tune.tipChance) {
    const tip = Math.round(tune.tipAmount * 100);
    state.money += tip; state.income += tip; guardMoney('tip');
    addLine('小费', tip);
    state.floats.push({ x: c.x + 8, y: 264, t: 0, text: '+' + yuan(tip), col: '#ffd890' });
  }
  if (c.kind === 'wang' && state.day === 2) {
    openChoice('王阿姨想给生病的孙子带一份蛋肠。', [
      { label: '送一份蛋肠（−1 蛋肠）', fn: () => {
        if (state.stockEgg > 0) {
          state.stockEgg--; state.memoryGift = true;
          state.rep = Math.min(5, state.rep + 0.3);
          log('第2天：你送了王阿姨的孙子一份蛋肠。');
          flash('王阿姨连声道谢。'); toneWarm();
        } else { flash('蛋肠卖完了，没能送成。'); }
      } },
      { label: '照常收钱', fn: () => { log('第2天：王阿姨想带一份蛋肠，你照常收了钱。'); } },
    ]);
  }
  if (c.kind === 'li' && state.day === 2 && !state.creditGiven) {
    const amt = Math.round(tune.creditAmount * 100);
    openChoice(`小李：今天忘带钱了，明天给你行吗？（赊 ${yuan(amt)}）`, [
      { label: '让他赊账', fn: () => {
        state.creditGiven = true; state.money -= amt; guardMoney('credit');
        state.rep = Math.min(5, state.rep + 0.2);
        addLine('借给小李', -amt);
        log(`第2天：你让小李赊了 ${yuan(amt)} 的早饭。`);
        flash('小李：明天一定还。'); toneWarm();
      } },
      { label: '不赊账', fn: () => { log('第2天：你没让小李赊账。'); } },
    ]);
  }
  removeFront();
}
function openChoice(t: string, options: ChoiceOption[]): void {
  state.choice = { text: t, options, sel: 0 };
}
function choose(i: number): void {
  const ch = state.choice; if (!ch) return;
  const opt = ch.options[i]; if (!opt) return;
  state.choice = null;
  opt.fn();
}
function endService(): void {
  state.leftover = state.stockEgg + state.stockMeat + state.stockSoy;
  if (state.leftover > 0) addLine(`剩货 ${state.leftover} 份`, 0);
  state.phase = 'settle';
  toneWarm();
}
function closeDay(): void {
  if (state.day < tune.days) {
    state.day++;
    prepareDay();
    return;
  }
  const rent = Math.round(tune.rent * 100);
  if (state.money >= rent) {
    state.money -= rent; state.rentPaid = true; guardMoney('rent');
    log(`第${state.day}天：你凑够了房租 ${yuan(rent)}。`);
    finish();
  } else {
    log(`第${state.day}天：房租还差 ${yuan(rent - state.money)}。`);
    protectionStep(rent);
  }
}
function protectionStep(rent: number): void {
  if (state.protection >= 2) { finish(); return; }
  state.protection++;
  const grant = rng() < tune.protectionChance;
  const cap = Math.round((grant ? tune.protectionGrant : tune.protectionLucky) * 100);
  const shortfall = Math.max(0, rent - state.money);
  const amt = Math.min(shortfall, cap);
  state.money += amt;
  guardMoney('protection');
  addLine(grant ? '街坊凑的钱' : '老客多给的钱', amt);
  log(`第${state.day}天：钱不够，${grant ? '街坊们凑了' : '一位老客多给了'} ${yuan(amt)}（新手保护 ${state.protection}/2）。`);
  const after = Math.max(0, rent - state.money);
  openChoice(
    after > 0 ? `${grant ? '街坊们凑了' : '一位老客多给了'} ${yuan(amt)}，房租还差 ${yuan(after)}。`
              : `${grant ? '街坊们凑了' : '一位老客多给了'} ${yuan(amt)}，刚好够交房租。`,
    [{ label: '收下（继续）', fn: () => {
      if (state.money >= rent) {
        state.money -= rent; state.rentPaid = true; guardMoney('rent-protection');
        log(`第${state.day}天：你凑够了房租 ${yuan(rent)}。`);
        finish();
      } else if (state.protection < 2) {
        protectionStep(rent);
      } else {
        finish();
      }
    } }]
  );
}
function finish(): void {
  const both = state.memoryGift;
  state.ending = state.rentPaid ? (both ? 'belong' : 'survive') : 'fold';
  state.phase = 'ending';
  toneWarm();
}

// ---- Drawing: the street ----------------------------------------------------------------
function drawStreet(dim: boolean): void {
  const g = ctx.createLinearGradient(0, 0, 0, 220);
  g.addColorStop(0, C.sky0); g.addColorStop(1, C.sky1);
  ctx.fillStyle = g; ctx.fillRect(0, 0, W, 220);
  const blds = [[0, 92, 72], [72, 122, 56], [128, 72, 86], [214, 142, 62], [276, 104, 74], [350, 132, 58]];
  for (const [x, top, w] of blds) {
    ctx.fillStyle = C.bldg; ctx.fillRect(x, 220 - top, w, top);
    ctx.fillStyle = C.bldg2; ctx.fillRect(x, 220 - top, w, 3);
  }
  const wins = [[14, 152], [34, 152], [14, 178], [34, 178], [86, 132], [86, 158], [146, 122], [164, 122], [146, 150], [222, 112], [240, 112], [222, 142], [288, 132], [306, 132], [366, 118], [384, 118]];
  wins.forEach(([x, y], i) => {
    const on = i < state.windowsLit;
    ctx.fillStyle = on ? C.winOn : C.winOff; ctx.fillRect(x, y, 8, 10);
    if (on) { ctx.fillStyle = 'rgba(255,178,94,0.14)'; ctx.fillRect(x - 2, y - 2, 12, 14); }
  });
  ctx.fillStyle = C.road; ctx.fillRect(0, 220, W, 140);
  ctx.fillStyle = C.road2; ctx.fillRect(0, 220, W, 3);
  if (state.weather === 'rain') {
    ctx.fillStyle = 'rgba(70,100,130,0.22)';
    for (let i = 0; i < 46; i++) {
      const x = (i * 37 + Math.floor(state.t * 110)) % 410;
      const y = (i * 53 + Math.floor(state.t * 260)) % 340;
      ctx.fillRect(x, y, 1, 7);
    }
  }
  drawCart();
  if (state.phase === 'service' || state.phase === 'settle' || state.phase === 'ending') {
    drawQueuedCustomers();
  }
  drawSteam();
  if (dim) { ctx.fillStyle = 'rgba(10,18,28,0.20)'; ctx.fillRect(0, 0, W, H); }
}
function drawCart(): void {
  ctx.fillStyle = 'rgba(0,0,0,0.32)'; ctx.fillRect(46, 302, 150, 6);
  ctx.fillStyle = '#1a1410';
  ctx.beginPath(); ctx.arc(70, 300, 8, 0, 7); ctx.fill();
  ctx.beginPath(); ctx.arc(172, 300, 8, 0, 7); ctx.fill();
  ctx.fillStyle = C.cart; ctx.fillRect(48, 258, 140, 42);
  ctx.fillStyle = C.cart2; ctx.fillRect(48, 258, 140, 4);
  ctx.fillStyle = C.cart3; ctx.fillRect(44, 250, 148, 8);
  ctx.fillStyle = C.wood; ctx.fillRect(50, 210, 3, 46); ctx.fillRect(183, 210, 3, 46);
  for (let i = 0; i < 7; i++) {
    ctx.fillStyle = i % 2 ? C.paper : C.awning; ctx.fillRect(48 + i * 20, 206, 20, 14);
    ctx.fillStyle = i % 2 ? C.paper2 : C.awning2; ctx.fillRect(48 + i * 20, 220, 20, 4);
  }
  ctx.fillStyle = C.awning; ctx.fillRect(60, 228, 44, 16);
  const sign = state.shopName || '早点';
  text(sign.slice(0, 6), 82, 236, sign.length > 4 ? 7 : 10, C.paper);
  ctx.fillStyle = '#8a929c'; ctx.fillRect(112, 236, 34, 14);
  ctx.fillStyle = '#a8b0b8'; ctx.fillRect(110, 234, 38, 3);
  ctx.fillStyle = '#6b727a'; ctx.fillRect(112, 240, 34, 1);
  for (let i = 0; i < 3; i++) {
    ctx.fillStyle = C.cream; ctx.fillRect(56 + i * 10, 240, 6, 10);
    ctx.fillStyle = '#d8c8a8'; ctx.fillRect(57 + i * 10, 237, 4, 3);
  }
  ctx.fillStyle = C.ink; ctx.fillRect(180, 206, 2, 8);
  ctx.fillStyle = '#ffd890'; ctx.fillRect(176, 214, 10, 6);
  ctx.fillStyle = 'rgba(255,200,110,0.10)'; ctx.fillRect(158, 214, 46, 48);
  ctx.fillStyle = 'rgba(255,200,110,0.07)'; ctx.fillRect(146, 206, 70, 66);
}
function drawSteam(): void {
  for (let i = 0; i < 3; i++) {
    const ph = (state.t * 0.5 + i * 0.33) % 1;
    const y = 232 - ph * 22;
    const a = 0.34 * (1 - ph);
    ctx.fillStyle = `rgba(255,255,255,${(a + 0.15).toFixed(3)})`;
    const w = 3 + Math.round(ph * 3);
    ctx.fillRect(124 + i * 8 + Math.round(Math.sin(ph * 6) * 3), Math.round(y), w, 3);
  }
}
function person(x: number, gy: number, kind: string, s: number): void {
  const u = s;
  const R = (dx: number, dy: number, w: number, h: number, col: string): void => {
    ctx.fillStyle = col;
    ctx.fillRect(Math.round(x + dx * u), Math.round(gy + dy * u), Math.max(1, Math.round(w * u)), Math.max(1, Math.round(h * u)));
  };
  ctx.fillStyle = 'rgba(0,0,0,0.28)';
  ctx.fillRect(Math.round(x - 6 * u), Math.round(gy - 1 * u), Math.round(14 * u), Math.round(2 * u));
  if (kind === 'wang') {
    const coat = '#57525e', scarf = '#8a3a3a', skin = '#d8b48e';
    R(-4, -8, 3, 8, '#3a3438'); R(1, -8, 3, 8, '#3a3438');
    R(-5, -21, 11, 13, coat);
    R(-8, -22, 3, 10, coat);
    R(-12, -13, 6, 6, '#a8865a'); R(-13, -16, 8, 2, '#8a6a42');
    R(-1, -27, 6, 5, skin);
    R(-3, -29, 9, 4, scarf); R(-2, -31, 6, 2, scarf);
  } else if (kind === 'li') {
    const coat = '#2f7f8a', helmet = '#e0b23a', box = '#3a5a8a';
    R(-4, -10, 3, 10, '#2a2a2a'); R(1, -10, 3, 10, '#2a2a2a');
    R(-4, -24, 8, 14, coat);
    R(4, -30, 7, 16, box); R(3, -27, 1, 10, '#c8402a');
    R(-2, -29, 6, 5, '#d8b48e');
    R(-4, -31, 9, 4, helmet); R(-3, -33, 7, 2, helmet);
    R(-5, -22, 2, 7, '#2f7f8a');
  } else if (kind === 'shop') {
    const coat = '#4a3a2e', apron = '#f2e8d5', skin = '#d8b48e';
    R(-4, -10, 3, 10, '#2a2a2a'); R(1, -10, 3, 10, '#2a2a2a');
    R(-5, -24, 10, 14, coat);
    R(-4, -20, 8, 10, apron);
    R(-2, -29, 6, 6, skin);
    R(-4, -32, 8, 3, '#c8402a'); R(-6, -30, 2, 1, '#c8402a');
    R(6, -22, 2, 12, '#8a6a42'); R(5, -11, 4, 2, '#8a6a42');
  } else {
    const coats = ['#3c5a78', '#5a4a6a', '#4a6048', '#6a4a3a'];
    const coat = coats[Math.abs(x | 0) % coats.length], hair = '#2a241c', skin = '#d8b48e';
    R(-4, -10, 3, 10, hair); R(1, -10, 3, 10, hair);
    R(-5, -24, 10, 14, coat);
    R(-5, -16, 2, 6, '#2f4860'); R(3, -16, 2, 6, '#2f4860');
    R(-3, -29, 6, 6, skin);
    R(-4, -31, 8, 3, hair);
    R(4, -22, 4, 7, '#6b5a3e');
  }
}
function drawQueuedCustomers(): void {
  const q = state.queue;
  person(196, 300, 'shop', 1.0);
  for (let i = q.length - 1; i >= 0; i--) {
    const c = q[i];
    const gy = 300;
    person(c.x, gy, c.kind === 'wang' ? 'wang' : c.kind === 'li' ? 'li' : 'generic', 1.1);
    text(c.name, c.x + 2, 256, 9, C.hud);
    bubble(c.x + 2, 184, c);
    if (i === 0) {
      const p = Math.max(0, c.patience / c.maxPatience);
      ctx.fillStyle = '#1a2432'; ctx.fillRect(c.x - 15, 306, 32, 3);
      ctx.fillStyle = p > 0.5 ? '#5fbf88' : p > 0.25 ? '#e0b23a' : '#c8483a';
      ctx.fillRect(c.x - 15, 306, Math.round(32 * p), 3);
    }
  }
}
function drawEggIcon(x: number, y: number): void {
  ctx.fillStyle = '#f7e9b8'; ctx.fillRect(x, y, 12, 7);
  ctx.fillStyle = '#e8d49a'; ctx.fillRect(x, y + 6, 12, 2);
  ctx.fillStyle = '#d88a3a'; ctx.fillRect(x + 2, y + 2, 8, 2);
  ctx.strokeStyle = C.ink; ctx.lineWidth = 1; ctx.strokeRect(x + 0.5, y + 0.5, 11, 8);
}
function drawMeatIcon(x: number, y: number): void {
  ctx.fillStyle = '#e8d8c0'; ctx.fillRect(x, y, 12, 7);
  ctx.fillStyle = '#c89a76'; ctx.fillRect(x, y + 6, 12, 2);
  ctx.fillStyle = '#8a4a3a'; ctx.fillRect(x + 2, y + 2, 8, 2);
  ctx.strokeStyle = C.ink; ctx.lineWidth = 1; ctx.strokeRect(x + 0.5, y + 0.5, 11, 8);
}
function drawSoyIcon(x: number, y: number): void {
  ctx.fillStyle = '#fbf6e6'; ctx.fillRect(x + 1, y + 2, 6, 9);
  ctx.strokeStyle = C.ink; ctx.lineWidth = 1; ctx.strokeRect(x + 1.5, y + 2.5, 5, 8);
  ctx.fillStyle = '#4a78a8'; ctx.fillRect(x + 2, y - 1, 4, 3);
}
function bubble(x: number, y: number, c: Customer): void {
  const lines = [];
  const e = c.order.egg - c.served.egg;
  const m = c.order.meat - c.served.meat;
  const s = c.order.soy - c.served.soy;
  if (e > 0) lines.push({ kind: 'egg', n: e });
  if (m > 0) lines.push({ kind: 'meat', n: m });
  if (s > 0) lines.push({ kind: 'soy', n: s, free: true });
  const h = 8 + lines.length * 14;
  const w = 60;
  ctx.fillStyle = C.cream; ctx.fillRect(x - w / 2, y, w, h);
  ctx.strokeStyle = C.ink; ctx.lineWidth = 1; ctx.strokeRect(x - w / 2 + 0.5, y + 0.5, w - 1, h - 1);
  ctx.fillStyle = C.cream; ctx.fillRect(x - 2, y + h, 4, 3);
  lines.forEach((it, i) => {
    const ly = y + 11 + i * 14;
    if (it.kind === 'egg') drawEggIcon(x - 26, ly - 5);
    else if (it.kind === 'meat') drawMeatIcon(x - 26, ly - 5);
    else drawSoyIcon(x - 26, ly - 7);
    text('×' + it.n, x + 4, ly, 9, C.ink, 'left');
    if (it.kind === 'soy') text('送', x + 20, ly, 7, C.seal, 'left');
  });
}

// ---- Drawing: the ledger ----------------------------------------------------------------
function paperPanel(): void {
  ctx.fillStyle = C.paper; ctx.fillRect(420, 0, 220, 360);
  ctx.fillStyle = C.paper2; ctx.fillRect(420, 0, 3, 360);
  ctx.fillStyle = 'rgba(42,36,28,0.05)';
  for (let y = 30; y < 360; y += 18) ctx.fillRect(424, y, 212, 1);
}
function drawLedgerPrep(): void {
  paperPanel();
  text(state.shopName, 432, 18, 14, C.ink, 'left');
  text(`第 ${state.day} 天`, 626, 18, 9, C.inkSoft, 'right');
  text(state.weather === 'rain' ? `雨：人少 · 进价 ×${state.costMul.toFixed(1)}` : `晴 · 进价 ×${state.costMul.toFixed(1)}`,
       432, 38, 9, state.weather === 'rain' ? C.bad : C.inkSoft, 'left');
  const ys = [72, 90, 130, 148, 188];
  const items = [
    { name: '蛋肠', cost: unitCost('egg'), margin: state.eggPrice - unitCost('egg'), y: 54 },
    { name: '肉肠', cost: unitCost('meat'), margin: state.meatPrice - unitCost('meat'), y: 112 },
    { name: '豆浆', cost: unitCost('soy'), margin: 0, y: 170, free: true },
  ];
  for (const it of items) {
    text(it.name, 430, it.y, 11, C.ink, 'left');
    text(it.free ? `成本 ${yuan(it.cost)} · 随肠粉送` : `成本 ${yuan(it.cost)} · 每份赚 ${yuan(it.margin)}`,
         626, it.y, 9, it.margin < 0 ? C.bad : C.inkSoft, 'right');
  }
  FIELDS.forEach((f, i) => {
    const y = ys[i];
    if (state.prepField === i) { ctx.fillStyle = 'rgba(200,64,42,0.10)'; ctx.fillRect(424, y - 10, 212, 20); }
    text(f.label, 430, y, 10, C.ink, 'left');
    const v = (f.key === 'eggPrice' || f.key === 'meatPrice') ? yuan(state[f.key]) : String(state[f.key]) + ' 份';
    text(v, 548, y, 10, C.ink, 'right');
    btn(556, y - 8, 18, 16, '−');
    btn(580, y - 8, 18, 16, '+');
  });
  ctx.fillStyle = 'rgba(42,36,28,0.18)'; ctx.fillRect(430, 202, 184, 1);
  text(`备料成本 ${yuan(prepCost())}`, 430, 214, 10, C.ink, 'left');
  text(`手上 ${yuan(state.money)}`, 430, 228, 10, C.ink, 'left');
  text(`今日目标 卖出 ${state.target} 份肠粉`, 430, 242, 10, C.ink, 'left');
  text(`预计客流 ${forecastCustomers()} 位 · 口碑 ${state.rep.toFixed(1)}`, 430, 256, 10, C.ink, 'left');
  const leftDays = tune.days - state.day;
  const rentFen = Math.round(tune.rent * 100);
  text(leftDays > 0 ? `房租 第 ${tune.days} 天 ${yuan(rentFen)}（还有 ${leftDays} 天）` : `今天交房租 ${yuan(rentFen)}`,
       430, 270, 10, C.inkSoft, 'left');
  btn(430, 284, 198, 26, '开门（空格）', true);
  text('↑↓ 选行 · ←→ 调整', 430, 322, 9, C.inkSoft, 'left');
  text('价格低客流多，口碑也带客。', 430, 336, 9, C.inkSoft, 'left');
}
function drawLedgerDay(): void {
  paperPanel();
  text('账 本', 432, 18, 14, C.ink, 'left');
  text(`第 ${state.day} 天`, 626, 18, 9, C.inkSoft, 'right');
  let y = 40;
  const row = (label: string, val: string, col: string): void => {
    text(label, 430, y, 11, C.inkSoft, 'left');
    text(val, 626, y, 11, col, 'right'); y += 16;
  };
  row('收入', '+' + yuan(state.income), C.good);
  row('成本', '−' + yuan(state.cost), C.bad);
  const gross = state.income - state.cost;
  row('毛利', signed(gross), C.ink);
  row('剩货', `${state.leftover} 份`, C.inkSoft);
  ctx.fillStyle = 'rgba(42,36,28,0.18)'; ctx.fillRect(430, y - 5, 184, 1); y += 8;
  const lines = state.dayLines.slice(-7);
  for (const L of lines) {
    text(L.text, 430, y, 10, C.ink, 'left');
    text(L.amt === 0 ? '—' : signed(L.amt), 626, y, 10, L.amt > 0 ? C.good : L.amt < 0 ? C.bad : C.inkSoft, 'right');
    if (L.amt > 0) { ctx.fillStyle = C.seal; ctx.fillRect(600, y - 1, 7, 2); }
    y += 13;
  }
  text(`今日肠粉 ${state.soldToday}/${state.target}`, 430, 302, 11, C.ink, 'left');
  text('口碑', 430, 286, 10, C.inkSoft, 'left');
  ctx.fillStyle = 'rgba(42,36,28,0.15)'; ctx.fillRect(462, 282, 60, 6);
  ctx.fillStyle = C.seal; ctx.fillRect(462, 282, Math.round(60 * state.rep / 5), 6);
  text(state.rep.toFixed(1), 528, 286, 9, C.ink, 'left');
  const leftDays = tune.days - state.day;
  const rentFen = Math.round(tune.rent * 100);
  text(leftDays > 0 ? `房租 第${tune.days}天 ${yuan(rentFen)}（还有${leftDays}天）` : `今天交房租 ${yuan(rentFen)}`,
       430, 318, 10, C.inkSoft, 'left');
  if (state.protection > 0) text(`保护 ${state.protection}/2`, 626, 318, 9, C.seal, 'right');
}

// ---- Drawing: HUD and screens -----------------------------------------------------------
function drawFloats(): void {
  for (const f of state.floats) {
    const a = Math.max(0, 1 - f.t / 1.2);
    ctx.globalAlpha = a;
    text(f.text, f.x, f.y, 11, f.col);
    ctx.globalAlpha = 1;
  }
}
function drawServiceHud(): void {
  text(`手头 ${yuan(state.money)}`, 16, 18, 12, C.hud, 'left');
  text(`第 ${state.day} 天 · ${state.weather === 'rain' ? '雨' : '晴'}`, 16, 36, 10, C.hudSoft, 'left');
  keyBtn(28, 326, 62, '1 蛋肠');
  keyBtn(98, 326, 62, '2 肉肠');
  ctx.fillStyle = 'rgba(18,26,38,0.82)'; ctx.fillRect(168, 326, 150, 24);
  ctx.strokeStyle = 'rgba(214,223,233,0.35)'; ctx.lineWidth = 1; ctx.strokeRect(168.5, 326.5, 149, 23);
  text('豆浆自动随单送', 243, 338.5, 9, C.text);
  if (state.hint) text(state.hint, 16, 80, 10, C.hudSoft, 'left');
}
function drawSettleCard(): void {
  ctx.fillStyle = 'rgba(4,8,14,0.55)'; ctx.fillRect(0, 0, 420, 360);
  ctx.fillStyle = C.paper; ctx.fillRect(28, 40, 366, 280);
  ctx.strokeStyle = 'rgba(42,36,28,0.3)'; ctx.strokeRect(28.5, 40.5, 365, 279);
  text(`第 ${state.day} 天 · 「${state.shopName}」收摊`, 50, 66, 16, C.ink, 'left');
  let y = 96;
  const row = (k: string, v: string, col: string): void => { text(k, 50, y, 11, C.inkSoft, 'left'); text(v, 374, y, 11, col, 'right'); y += 18; };
  row('收入', '+' + yuan(state.income), C.good);
  row('成本', '−' + yuan(state.cost), C.bad);
  const gross = state.income - state.cost;
  row('今日毛利', signed(gross), C.ink);
  row('剩货', `${state.leftover} 份（成本已花出去）`, C.inkSoft);
  row('手上', yuan(state.money), C.ink);
  ctx.fillStyle = 'rgba(42,36,28,0.18)'; ctx.fillRect(50, y + 2, 322, 1); y += 14;
  const dayLogs = state.log.filter(l => l.startsWith(`第${state.day}天`)).slice(-4);
  if (dayLogs.length === 0) { text('今天没有特别的账外事。', 50, y + 10, 10, C.inkSoft, 'left'); }
  for (const l of dayLogs) { text(l, 50, y + 10, 10, C.ink, 'left'); y += 15; }
  text(state.day < tune.days ? `回车 → 第 ${state.day + 1} 天` : '回车 → 交房租', 211, 300, 12, C.seal);
}
function drawChoice(): void {
  const ch = state.choice; if (!ch) return;
  ctx.fillStyle = 'rgba(4,8,14,0.62)'; ctx.fillRect(0, 0, W, H);
  ctx.fillStyle = C.paper; ctx.fillRect(90, 96, 460, 168);
  ctx.strokeStyle = 'rgba(42,36,28,0.3)'; ctx.strokeRect(90.5, 96.5, 459, 167);
  const lines = wrapText(ch.text, 420, 11);
  lines.slice(0, 3).forEach((l, i) => text(l, 320, 124 + i * 16, 11, C.ink));
  ch.options.forEach((o, i) => {
    const y = 188 + i * 34;
    ctx.fillStyle = 'rgba(200,64,42,0.10)'; ctx.fillRect(120, y - 14, 400, 28);
    text(`${i + 1}. ${o.label}`, 320, y, 12, C.ink);
  });
}
function drawEnding(): void {
  const e = state.ending as string;
  ctx.fillStyle = 'rgba(4,8,14,0.70)'; ctx.fillRect(0, 0, W, H);
  ctx.fillStyle = C.paper; ctx.fillRect(60, 22, 520, 316);
  ctx.strokeStyle = 'rgba(42,36,28,0.3)'; ctx.strokeRect(60.5, 22.5, 519, 315);
  const titles: Record<string, string> = { belong: '留下', survive: '撑着', fold: '收摊' };
  text(titles[e] || '结局', 90, 50, 22, C.ink, 'left');
  const paras: Record<string, string> = {
    belong: `「${state.shopName}」这条街记住了你。房租交上了，王阿姨的孙子也记住了你家的蛋肠。你在老城区有了自己的一小片天地。`,
    survive: `「${state.shopName}」撑过来了。房租交上了，但这条街还没真正认识你。也许下次，记得给街坊多留一份蛋肠。`,
    fold: state.memoryGift ? `你把「${state.shopName}」的摊子收了。钱不够交房租，但有人记得你送的那份蛋肠。` : `你把「${state.shopName}」的摊子收了。钱不够交房租，这条街还没来得及记住你。`,
  };
  let y = 78;
  wrapText(paras[e], 460, 11).forEach(l => { text(l, 90, y, 11, C.ink, 'left'); y += 16; });
  y += 6;
  ctx.fillStyle = 'rgba(42,36,28,0.18)'; ctx.fillRect(90, y, 460, 1); y += 16;
  text('回读', 90, y, 11, C.seal, 'left'); y += 16;
  const logs = state.log.slice(-7);
  for (const l of logs) {
    for (const seg of wrapText(l, 455, 10).slice(0, 2)) { text(seg, 90, y, 10, C.ink, 'left'); y += 13; }
  }
  y = Math.max(y + 6, 236);
  const gross = state.income - state.cost;
  text(`账：毛利 ${signed(gross)} · 房租${state.rentPaid ? '已交' : '没交'}`, 90, y, 10, C.ink, 'left'); y += 14;
  text(`街：王阿姨${state.memoryGift ? '记得你送的蛋肠' : '没记住你'}${state.protection ? ` · 街坊帮过 ${state.protection} 次` : ''} · 口碑 ${state.rep.toFixed(1)}`, 90, y, 10, C.ink, 'left'); y += 14;
  text(`自己：${state.creditGiven ? '你赊过账给小李' : '你没赊过账'} · ${state.memoryGift ? '你先做了人' : '你把账算得很紧'}`, 90, y, 10, C.ink, 'left'); y += 14;
  text('R 或回车：重开', 320, 322, 11, C.seal);
}
function drawPause(): void { ctx.fillStyle = 'rgba(4,8,14,0.62)'; ctx.fillRect(0, 0, W, H); text('暂停', 320, 168, 26, C.text); text('P 继续 · M 静音', 320, 202, 11, C.dim); }

// ---- Scenes -----------------------------------------------------------------------------
function drawTitle(): void {
  drawStreet(false);
  ctx.fillStyle = 'rgba(4,8,14,0.55)'; ctx.fillRect(0, 0, W, H);
  text(TITLE, 320, 116, 52, C.paper);
  ctx.fillStyle = C.seal; ctx.fillRect(392, 96, 18, 18);
  text('早餐店 · 三天', 320, 158, 13, C.dim);
  CONTROLS.forEach((c, i) => text(c, 320, 210 + i * 22, 11, C.text));
  if (bootIssues.length) text('配置有问题：' + bootIssues.join('；'), 320, 286, 9, '#ffb0a0');
  text('Enter 开始', 320, 318, 13, C.paper);
}
function drawPlay(): void {
  if (state.phase === 'name') { drawStreet(true); return; }
  const dim = state.phase === 'settle' || state.phase === 'ending';
  drawStreet(dim);
  if (state.phase === 'prep') { drawLedgerPrep(); drawPrepHud(); }
  else { drawLedgerDay(); }
  if (state.phase === 'service') { drawServiceHud(); }
  if (state.phase === 'settle') { drawSettleCard(); }
  if (state.phase === 'ending') { drawEnding(); }
  drawFloats();
  if (state.flash) {
    ctx.globalAlpha = Math.min(1, state.flash.t / 0.6);
    ctx.fillStyle = 'rgba(4,8,14,0.72)'; ctx.fillRect(96, 46, 228, 22);
    text(state.flash.text, 210, 57, 10, C.paper);
    ctx.globalAlpha = 1;
  }
  if (state.choice) drawChoice();
}
function drawPrepHud(): void {
  text(`手头 ${yuan(state.money)}`, 16, 18, 12, C.hud, 'left');
  text(`第 ${state.day} 天 · ${state.weather === 'rain' ? '雨' : '晴'}`, 16, 36, 10, C.hudSoft, 'left');
  if (state.hint) text(state.hint, 16, 80, 10, C.hudSoft, 'left');
  text(`目标 ${state.target} 份肠粉`, 16, 98, 10, C.hudSoft, 'left');
}
function drawFigures(): void {
  clear('#0b1017');
  text('单位', 320, 24, 12, C.dim);
  const figs = [['shop', '摊主'], ['wang', '王阿姨'], ['li', '小李'], ['generic', '客人']];
  figs.forEach(([kind, name], i) => {
    const x = 100 + i * 140;
    person(x, 250, kind, 2.4);
    text(name, x, 290, 12, C.text);
  });
  text('每个角色都有自己的轮廓与道具：帽子、头巾、头盔和外送箱、背包。', 320, 318, 10, C.dim);
}

const scenes: Record<string, { update: (dt: number) => void; draw: () => void }> = {
  figures: { update(dt) { state.t += dt; }, draw() { drawFigures(); } },
  title: {
    update() {
      if (pressed('Enter') || pressed('Space')) { reset(); scene = 'play'; }
      state.t += 0;
    },
    draw() { drawTitle(); },
  },
  play: {
    update(dt) {
      state.t += dt;
      if (state.flash) { state.flash.t -= dt; if (state.flash.t <= 0) state.flash = null; }
      for (const f of state.floats) f.t += dt;
      state.floats = state.floats.filter(f => f.t < 1.2);
      if (pressed('KeyP') || pressed('Escape')) { scene = 'pause'; return; }
      if (state.phase === 'ending') {
        if (pressed('KeyR') || pressed('Enter')) { reset(); }
        return;
      }
      if (state.choice) { updateChoice(); return; }
      if (state.phase === 'prep') updatePrep(dt);
      else if (state.phase === 'service') updateService(dt);
      else if (state.phase === 'settle') { if (pressed('Enter') || pressed('Space')) closeDay(); }
      handleClicks();
    },
    draw() { drawPlay(); },
  },
  pause: {
    update() { if (pressed('KeyP') || pressed('Escape')) scene = 'play'; },
    draw() { drawPlay(); drawPause(); },
  },
};

let repeatT = 0;
function updatePrep(dt: number): void {
  if (pressed('ArrowUp') || pressed('KeyW')) state.prepField = (state.prepField + 4) % 5;
  if (pressed('ArrowDown') || pressed('KeyS')) state.prepField = (state.prepField + 1) % 5;
  if (down.has('ArrowLeft') || down.has('ArrowRight') || down.has('KeyA') || down.has('KeyD')) {
    repeatT -= dt;
    if (repeatT <= 0) {
      adjustField(state.prepField, (down.has('ArrowRight') || down.has('KeyD')) ? 1 : -1);
      repeatT = 0.14;
    }
  } else repeatT = 0;
  if (pressed('Enter') || pressed('Space')) openShop();
  handleClicks();
}
function updateService(dt: number): void {
  state.spawnT -= dt;
  if (state.spawnT <= 0 && state.arrivals.length && state.queue.length < 3) {
    spawnNext();
    state.spawnT = tune.customerGap;
  }
  state.queue.forEach((c, i) => {
    c.tx = 250 + i * 64;
    c.x += Math.max(-70 * dt, Math.min(70 * dt, c.tx - c.x));
  });
  const front = state.queue[0];
  if (front) {
    front.patience -= dt;
    if (front.patience <= 0) {
      addLine(`${front.name}等不及走了`, 0);
      log(`第${state.day}天：${front.name}没等到，走了。`);
      state.rep = Math.max(0, state.rep - 0.4);
      removeFront(); toneBad();
    }
  }
  if (pressed('Digit1') || pressed('Numpad1')) serve('egg');
  if (pressed('Digit2') || pressed('Numpad2')) serve('meat');
  if (pressed('Space') && state.queue[0]) {
    const c = state.queue[0];
    if (c.order.egg > c.served.egg) serve('egg');
    else if (c.order.meat > c.served.meat) serve('meat');
  }
  if (!state.arrivals.length && !state.queue.length) endService();
  handleClicks();
}
function updateChoice(): void {
  if (pressed('Digit1') || pressed('Numpad1')) choose(0);
  if (pressed('Digit2') || pressed('Numpad2')) choose(1);
  if (pressed('Enter') && state.choice) choose(state.choice.sel);
  handleClicks();
}
function handleClicks(): void {
  while (clicks.length) {
    const click = clicks.shift(); if (!click) break;
    const { x, y } = click;
    if (state.choice) {
      state.choice.options.forEach((o, i) => {
        const by = 188 + i * 34;
        if (x >= 120 && x <= 520 && y >= by - 14 && y <= by + 14) choose(i);
      });
      continue;
    }
    if (state.phase === 'prep') {
      const ys = [72, 90, 130, 148, 188];
      FIELDS.forEach((f, i) => {
        const ry = ys[i];
        if (x >= 556 && x <= 574 && y >= ry - 8 && y <= ry + 8) { adjustField(i, -1); }
        if (x >= 580 && x <= 598 && y >= ry - 8 && y <= ry + 8) { adjustField(i, 1); }
        if (x >= 424 && x <= 636 && y >= ry - 10 && y <= ry + 10) state.prepField = i;
      });
      if (x >= 430 && x <= 628 && y >= 284 && y <= 310) openShop();
    } else if (state.phase === 'service') {
      if (y >= 326 && y <= 350) {
        if (x >= 28 && x <= 90) serve('egg');
        else if (x >= 98 && x <= 160) serve('meat');
      }
    } else if (state.phase === 'settle') {
      closeDay();
    } else if (state.phase === 'ending') {
      reset();
    }
  }
}

// ---- Loop -------------------------------------------------------------------------------
function step(): void {
  if (pressed('KeyM')) { toggleMuted(); hit.delete('KeyM'); }
  scenes[scene].update(STEP);
  hit.clear();
}
let last: number, acc = 0, ALPHA = 1;
function tick(): void {
  const now = clock.now();
  acc += Math.min(now - last, 0.25); last = now;
  while (acc >= STEP) { step(); acc -= STEP; }
  ALPHA = acc / STEP;
  drawFrame();
}
function drawDebug(): void {
  if (params.get('debug') !== '1') return;
  const lines = [`money=${state.money} income=${state.income} cost=${state.cost} egg=${state.eggPrice} meat=${state.meatPrice} stock=${state.stockEgg}/${state.stockMeat}/${state.stockSoy} phase=${state.phase}`];
  for (const e of events.slice(-5)) {
    let s; try { s = JSON.stringify(e); } catch (_) { s = String(e); }
    lines.push(s.slice(0, 90));
  }
  ctx.fillStyle = 'rgba(4,8,14,0.78)'; ctx.fillRect(6, 6, 430, 14 + lines.length * 11);
  lines.forEach((l, i) => text(l, 10, 18 + i * 11, 8, '#ffd0d0', 'left'));
}
function drawFrame(): void { syncNameLayer(scene === 'play' && state.phase === 'name'); scenes[scene].draw(); drawDebug(); }
function frame(): void { tick(); requestAnimationFrame(frame); }
function timer(): void { if (document.visibilityState === 'visible' && clock.now() - last > 0.1) tick(); }

// ---- What a check can read and drive ----------------------------------------------------
install({
  get scene(): string { return scene; },
  get state(): GameState { return state; },
  press(code: string): void { hit.add(code); },
  hold(code: string, on: boolean): void { on ? down.add(code) : down.delete(code); },
  get events(): Loose[] { return events; },
  step(n = 1, draw = true, alpha = 1): void {
    for (let i = 0; i < n; i++) step();
    if (draw) { ALPHA = alpha; drawFrame(); }
  },
});

reset();
scene = params.get('scene') || 'title';
(function checkConfigAtBoot() {
  for (const k of Object.keys(CONFIG)) {
    if (k === 'seed') { if (!Number.isFinite(CONFIG[k])) bootIssues.push('seed 不是数字'); continue; }
    const v = CONFIG[k];
    if (!v || typeof v !== 'object') { bootIssues.push(k + ' 不是配置项'); continue; }
    if (!Number.isFinite(v.value)) bootIssues.push(k + '.value 不是数字');
    if (!Number.isFinite(v.min) || !Number.isFinite(v.max)) bootIssues.push(k + '.min/max 不是数字');
    else if (v.value < v.min || v.value > v.max) bootIssues.push(k + ' 的值超出范围');
    if (!Number.isFinite(v.step) || v.step <= 0) bootIssues.push(k + '.step 不是正数');
  }
  if (bootIssues.length) note('config-issues', { issues: bootIssues });
})();
last = clock.now();
if (params.get('manual') === '1') drawFrame();
else { requestAnimationFrame(frame); setInterval(timer, 50); }
