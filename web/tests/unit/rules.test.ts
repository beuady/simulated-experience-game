// Vitest: the rules in src/game/rules.ts, run in Node with no browser.
// Values come from data/config.json; a literal is used only where the exact
// number is the point (the clamp bounds).
import { describe, expect, it } from 'vitest';
import config from '../../data/config.json';
import {
  forecastCount,
  prepCostFen,
  priceMultiplier,
  repMultiplier,
  signed,
  unitCostFen,
  yuan,
} from '../../src/game/rules';

describe('money strings', () => {
  it('prints yuan to two places, with the sign in front', () => {
    expect(yuan(450)).toBe('¥4.50');
    expect(signed(1000)).toBe('+¥10.00');
    expect(signed(-1600)).toBe('−¥16.00');
  });
});

describe('unitCostFen', () => {
  it('costs one egg roll from the config', () => {
    expect(unitCostFen(config.eggCost.value, 1)).toBe(120);
  });

  it('follows the day market multiplier', () => {
    expect(unitCostFen(config.soyCost.value, 1 + config.priceShock.value)).toBe(60);
  });
});

describe('prepCostFen', () => {
  it('adds each item at its unit cost', () => {
    expect(prepCostFen(6, 4, 8, 120, 220, 50)).toBe(6 * 120 + 4 * 220 + 8 * 50);
  });

  it('costs nothing for an empty prep', () => {
    expect(prepCostFen(0, 0, 0, 120, 220, 50)).toBe(0);
  });
});

describe('priceMultiplier', () => {
  it('is 1 at the reference prices', () => {
    const ref = Math.round(config.eggPrice.value * 100);
    expect(priceMultiplier(ref, ref, ref, ref, config.priceElasticity.value)).toBe(1);
  });

  it('brings more people when the price is lower', () => {
    const ref = Math.round(config.eggPrice.value * 100);
    const mul = priceMultiplier(ref * 0.8, ref * 0.8, ref, ref, config.priceElasticity.value);
    expect(mul).toBeCloseTo(1 + 0.2 * config.priceElasticity.value, 6);
  });

  it('is clamped between 0.5 and 1.6', () => {
    const ref = Math.round(config.eggPrice.value * 100);
    expect(priceMultiplier(0, ref, ref, ref, 2)).toBe(1.6);
    expect(priceMultiplier(ref * 10, ref * 10, ref, ref, 2)).toBe(0.5);
  });
});

describe('repMultiplier', () => {
  it('is 1 at the starting word of mouth', () => {
    expect(repMultiplier(config.repStart.value)).toBeCloseTo(1, 6);
  });

  it('is 1.2 at a full five', () => {
    expect(repMultiplier(5)).toBeCloseTo(1.2, 6);
  });

  it('is clamped between 0.7 and 1.3', () => {
    expect(repMultiplier(0)).toBeCloseTo(0.8, 6);
    expect(repMultiplier(100)).toBe(1.3);
  });
});

describe('forecastCount', () => {
  it('is the base crowd at neutral multipliers', () => {
    expect(forecastCount(12, 1, 1, 1)).toBe(12);
  });

  it('drops with rain and never goes below three', () => {
    expect(forecastCount(12, config.rainDemand.value, 1, 1)).toBe(Math.round(12 * config.rainDemand.value));
    expect(forecastCount(1, 0.5, 0.5, 0.7)).toBe(3);
  });
});
