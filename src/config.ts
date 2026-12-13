// The tuning values, from data/config.json. The game reads them live through
// tune, so the dev tweak panel (src/dev/tune.ts, dev server only) moves them.
import data from '../data/config.json';
import type { ConfigData, ConfigValue } from './game/types';

/** Every tuning value, as data/config.json holds it. */
export const CONFIG = data as unknown as ConfigData;

/** A live read of one value: tune.eggPrice is CONFIG.eggPrice.value. */
export const tune = new Proxy({} as Record<string, number>, {
  get: (_target, key: string) => (CONFIG[key] as ConfigValue).value,
});

if (import.meta.env.DEV) await import('./dev/tune');
