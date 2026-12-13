// The core loop's arithmetic, with no browser in it: Vitest runs these in Node.
// The values they read live in data/config.json, passed in by the caller.

/** 分 to a yuan string. */
export const yuan = (fen: number): string => '¥' + (fen / 100).toFixed(2);

/** A signed amount: +¥4.50, −¥16.00. */
export const signed = (fen: number): string => (fen >= 0 ? '+' : '−') + yuan(Math.abs(fen));

/** The item's display name. */
export const itemName = (item: string): string =>
  item === 'egg' ? '蛋肠' : item === 'meat' ? '肉肠' : '豆浆';

/** One unit's ingredient cost in 分, with the day's market multiplier. */
export function unitCostFen(costYuan: number, mul: number): number {
  return Math.round(costYuan * 100 * mul);
}

/** The whole prep's ingredient cost in 分. */
export function prepCostFen(
  stockEgg: number,
  stockMeat: number,
  stockSoy: number,
  eggUnit: number,
  meatUnit: number,
  soyUnit: number,
): number {
  return stockEgg * eggUnit + stockMeat * meatUnit + stockSoy * soyUnit;
}

/** How much the crowd grows when prices are below the reference (1 = unchanged). */
export function priceMultiplier(
  eggPrice: number,
  meatPrice: number,
  eggRef: number,
  meatRef: number,
  elasticity: number,
): number {
  const avg = ((eggPrice / Math.max(1, eggRef)) + (meatPrice / Math.max(1, meatRef))) / 2;
  return Math.max(0.5, Math.min(1.6, 1 + (1 - avg) * elasticity));
}

/** How much word of mouth (0..5) grows the crowd (1 = unchanged). */
export function repMultiplier(rep: number): number {
  return Math.max(0.7, Math.min(1.3, 0.8 + rep * 0.08));
}

/** Today's expected customers. */
export function forecastCount(base: number, weatherFactor: number, priceMul: number, repMul: number): number {
  return Math.max(3, Math.round(base * weatherFactor * priceMul * repMul));
}
