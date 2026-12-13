// PROTOTYPE - NOT FOR PRODUCTION
// Question: 玩家打完三天，能不能不看说明说出“今天赚亏是因为我做了什么”，并在结局回读时说出“是因为我第几天做了什么”？
// Date: 2026-12-13
// Every tuning value lives here, each with value, min, max and step. The game reads them live
// through tune.<name> (index.html); the tweak panel, an add-on, writes them back here.
window.CONFIG = {
  seed: 1, // every gameplay random call reads rng(), seeded from this (or ?seed= in the address)
  volume: { value: 0.35, min: 0, max: 1, step: 0.05 },
  nameMax: { value: 8, min: 2, max: 12, step: 1 }, // characters in the shop name

  // Money is in yuan here and converted to integer fen in the game.
  startMoney: { value: 30, min: 10, max: 100, step: 5 },   // 元, cash at the start
  rent: { value: 45, min: 20, max: 90, step: 5 },          // 元, due at the end of the last day
  days: { value: 3, min: 2, max: 7, step: 1 },             // a run's length in days
  rainDay: { value: 2, min: 1, max: 3, step: 1 },          // the day it rains

  soyCost: { value: 1.0, min: 0.5, max: 3, step: 0.1 },    // 元 per unit
  bunCost: { value: 1.5, min: 0.5, max: 3, step: 0.1 },    // 元 per unit
  soyPrice: { value: 3.0, min: 1, max: 8, step: 0.5 },     // 元, default price
  bunPrice: { value: 3.5, min: 1, max: 8, step: 0.5 },     // 元, default price
  startStockSoy: { value: 8, min: 0, max: 20, step: 1 },   // units pre-filled on the first prep
  startStockBun: { value: 4, min: 0, max: 20, step: 1 },
  maxStock: { value: 20, min: 5, max: 40, step: 1 },       // units, per item per day

  customersBase: { value: 12, min: 6, max: 24, step: 1 },  // customers on a clear day
  customerGap: { value: 2.0, min: 0.6, max: 5, step: 0.1 },// s between arrivals
  patience: { value: 10, min: 4, max: 20, step: 0.5 },     // s a customer waits before leaving
  rainDemand: { value: 0.7, min: 0.4, max: 1, step: 0.05 },// demand, and the day's goal, in rain
  priceShock: { value: 0.2, min: 0, max: 0.5, step: 0.05 },// rain day ingredient price rise
  dailyGoal: { value: 10, min: 3, max: 20, step: 1 },      // units sold is today's goal

  tipChance: { value: 0.08, min: 0, max: 0.3, step: 0.01 },// chance a served customer tips
  tipAmount: { value: 2, min: 1, max: 10, step: 1 },       // 元
  creditAmount: { value: 6, min: 2, max: 15, step: 1 },    // 元 Xiao Li borrows on day 2
  creditReturn: { value: 8, min: 2, max: 20, step: 1 },    // 元 he returns on day 3

  protectionGrant: { value: 18, min: 5, max: 30, step: 1 },// 元, the most one protection covers
  protectionLucky: { value: 20, min: 5, max: 30, step: 1 },// 元, the most one lucky protection covers
  protectionChance: { value: 0.5, min: 0, max: 1, step: 0.05 }, // chance of grant vs lucky

  windowsMax: { value: 14, min: 4, max: 20, step: 1 },     // lit windows, one per sale
};
