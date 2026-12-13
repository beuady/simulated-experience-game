# Grow: zaodian

| Step | Result |
|---|---|
| 1 Reference | exact yes — the same-seed run repeated exactly, 0 errors |
| 2 Copy | match yes — the web project plays the reference run identically |
| 3 TypeScript | match yes — same-seed run after the split, 0 errors |
| 4 Tests | 13 unit rules (Vitest) + 2 integration (Playwright) pass |
| 5 Checks | `npm run build` pass · `test-run.sh web` rule `web:pass` (15/15) · `npm run smoke` pass |

Screenshot: `production/qa/evidence/grow-zaodian/typescript.png`, the same frame as `reference.png`.
NOT ASSESSED: nothing.
Loose: the event log's data objects (`Record<string, Loose>`), and two legacy casts that read `state.rollPrice` / `state.stockRoll` in the open-shop ledger line and the `?debug` HUD — a bug carried over from the one-shot's item rename, to fix as the first story.
