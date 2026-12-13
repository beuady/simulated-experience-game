# The values' notes

What `prototypes/zaodian/config.js` said beside its values, kept here because `data/config.json`
holds no comments. The values themselves are in `data/config.json`.

- `seed`: every gameplay random call reads rng(), seeded from this (or ?seed= in the address)
- `nameMax`: characters in the shop name

Money is in yuan here and converted to integer fen in the game.
- `startMoney`: 元, cash at the start
- `rent`: 元, due at the end of the last day
- `days`: a run's length in days
- `rainDay`: the day it rains

- `eggCost`: 元 per egg rice roll
- `eggPrice`: 元, default price
- `meatCost`: 元 per meat rice roll
- `meatPrice`: 元, default price
- `soyCost`: 元 per cup; the customer pays nothing
- `startStockEgg`: units pre-filled on the first prep
- `maxStock`: units, per item per day
- `priceElasticity`: how strongly prices move the crowd
- `repStart`: word-of-mouth at the start

- `customersBase`: customers on a clear day
- `patience`: s a customer waits before leaving
- `dailyGoal`: units sold is today's goal

- `tipAmount`: 元
- `creditAmount`: 元 Xiao Li borrows on day 2
- `creditReturn`: 元 he returns on day 3

- `protectionChance`: chance of grant vs lucky

- `windowsMax`: lit windows, one per sale
