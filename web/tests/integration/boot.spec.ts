// Playwright: the single-file build opened from disk, driven through the
// game-state hook (src/hook.ts). npm run smoke runs only the @boot test.
import { expect, test, type Page } from '@playwright/test';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const config = JSON.parse(readFileSync('data/config.json', 'utf8'));
const build = (query: string): string => `${pathToFileURL(resolve('dist-single/index.html')).href}?${query}`;

/** Opens the build and collects every page error and console error. */
async function open(page: Page, query: string): Promise<string[]> {
  const errors: string[] = [];
  page.on('pageerror', e => errors.push(e.message));
  page.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
  await page.goto(build(query));
  // Until the game installs its hook, window.game is the canvas (an element's id is a window
  // property), so wait for the hook itself: a library may start after the page has loaded.
  await expect.poll(() => page.evaluate(() => typeof window.game?.step)).toBe('function');
  return errors;
}

test('boots to the title screen with no errors @boot', async ({ page }) => {
  const errors = await open(page, 'manual=1');
  expect(await page.evaluate(() => window.game!.scene)).toBe('title');
  const size = await page.locator('#game').boundingBox();
  expect(size && size.width > 0 && size.height > 0).toBe(true);
  expect(errors).toEqual([]);
});

test('a scripted run opens, serves a roll, and the same seed repeats it exactly', async ({ page }) => {
  // ?manual=1 stops the loop, so only step() moves the game: one mechanism, no fake clock.
  async function run(): Promise<{ scene: string; phase: string; soldToday: number; state: unknown }> {
    await open(page, 'manual=1&seed=7');
    return page.evaluate(() => {
      const g = window.game!;
      g.press('Enter'); g.step();                 // title -> the naming screen
      document.dispatchEvent(new KeyboardEvent('keydown', { code: 'Enter', bubbles: true })); // confirm the name
      g.step();                                   // the naming screen leaves: the prep is up
      g.press('Space'); g.step();                 // open the shop
      g.step(40);                                 // the first customer walks in
      g.press('Space'); g.step();                 // serve the first roll of the order
      const s = g.state as { phase: string; soldToday: number };
      return { scene: g.scene, phase: s.phase, soldToday: s.soldToday, state: g.state };
    });
  }
  const first = await run();
  expect(first.scene).toBe('play');
  expect(first.phase).toBe('service');
  expect(first.soldToday).toBe(1);
  expect((first.state as { money: number }).money).toBeLessThan(config.startMoney.value * 100);
  expect(await run()).toEqual(first);
});
