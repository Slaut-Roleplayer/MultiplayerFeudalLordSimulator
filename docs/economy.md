# Economy and groups

How goods are made, used, priced and carried. Code in `src/sim/`, data in `data/economy/` and `data/units/`. Nothing here draws anything: `WorldSim` runs headless (tests do), and the campaign map only calls `advance(hours)`.

## Goods

46 goods in `goods.json`: food, drink, animals, materials, crafts, luxuries. Each has a base price in silver, a weight per unit (a caravan carries 300) and a daily spoilage rate.

## Production

Each market is one settlement and its **district**. The importer folds every settlement the map doesn't show (about 1,700) into the nearest shown one of its people, so the mines, herds and fields of the source world stay in the economy.

- **Staple food** comes from the livelihood ("herding", "farming and fishing"...) and the food status in the world data: feeds itself x1.08, sells grain x1.6, imports food x0.45.
- **By-products** of the livelihood: herders give wool, hides and some horses; hunters give hides and furs; charcoal burners give charcoal (`livelihood_goods`).
- **What the world says it produces** ("iron", "smoked fish", "silk"...) maps to goods in `products.json`, in units per day per 1000 people.
- **Workshops** turn goods into other goods (`recipes.json`): iron and charcoal into tools, wool into cloth, copper and tin into bronzeware, gold and gems into jewellery... A town gets the workshops its world entry lists ("mail and swords" means a weaponsmith), plus smiths, tanners, potters and weavers everywhere, and a brewery where its people drink. A recipe tries its variants in order, so a weaponsmith without iron falls back to bronze.

## Consumption

`cultures.json` gives each people a food basket and a list of needs, per 1000 people per day. Food eaten is half the people's usual basket and half what their district grows: herders who farm a little eat some grain. Villages brew their own drink. Goods foreign to a people are not consumed, except that towns buy every luxury in small amounts. So silk is wanted all over the Tianxia, a little in a few Irami cities, and not at all in Torc villages.

Only a **market share** of everything goes through the market (6% of food, 30% of materials, 40% of crafts, all luxuries). The rest is eaten where it grows. This keeps market volumes at a size caravans can actually move.

## Prices

Each market wants 10 days of what it uses (consumption plus workshop inputs). Price = base x a factor from how full that stock is:

| stock vs what it wants | factor |
|---|---|
| empty | x2.0 (+100%) |
| exactly what it wants | x1.0 |
| twice that or more | x0.5 (-50%) |

Those are the hard limits. **Naturally, prices stay between -33.3% and +66.6%:**

- **Rationing.** Below a full stock, people use less, falling linearly to nothing when only a third of a full stock is left. That last third is the local reserve (it doesn't spoil either), so the price tops out near +66.6%.
- **Plenty.** Above a full stock, people use a little more, and producers and workshops cut back from 4/3 of a full stock to nothing at 5/3, so the price bottoms out near -33.3%.
- For a good the place makes but doesn't use, a "full stock" is 30 days of output: that's what it keeps for traders.

Only outside pressure goes beyond that band: a caravan buying out a reserve or dumping its cargo now, and later raids, sieges and famines. Over 120 simulated days, about 98% of prices stay inside it.

A good nobody in the place makes or uses sells for x0.5 and is bought at x0.6, so it can't be dumped there. Buying and selling move the price step by step, so a big sale earns less per unit than a small one.

Markets pay from their own silver. They earn a daily income (people's work and taxes: a share of what they make), with savings capped at 30 days of income.

## Calibration

At startup, `WorldSim.calibrate()` adds up use and production of every good over the whole map and scales production and workshop capacity so that supply is about 110% of use (90% for luxuries, so they stay precious). Where things are made doesn't change, only how much. This keeps the totals sane whatever world the map is imported from. The test prints the big corrections.

## How goods move

1. **Villagers**: each day a village sends part of its surplus to its town or castle and brings back what it lacks, at the average of the two prices.
2. **Local dealers**: between each market and its 8 nearest neighbours, and from each town or castle to the 2 nearest producers of each everyday good it uses (up to about 400 km), a share of a good flows from plenty to shortage when the price gap is over 25%. This evens out prices within a region.
3. **Caravans** live off the long-distance gaps.

## Caravans

A caravan is a `Group`: owned by a clan and its people (landed if the clan holds towns or castles), or a landless free trader. It has a named leader (`Hero`) with skills and traits, generic guards (unit id -> count), spare equipment items, silver, and cargo with what it paid for each good. Fixed speed for now: 16 map units a day. Each town fields 1 (big towns 2), plus 12 free traders: 92 in all, each with 8 to 17 guards. Surplus silver goes home to the owners; wages are paid daily.

### Not searching the whole map

A caravan decides only when it arrives somewhere, and it never scans all 563 markets. It uses `MarketIndex`, rebuilt from yesterday's prices (that is what "kinda omniscient" means: it knows yesterday's prices everywhere, not today's):

- `near[m]`: the 24 closest markets, computed once.
- `sellers[g]`, `buyers[g]`: for each good, the 10 cheapest places that have it and the 10 that pay most for it. Kept by insertion, without sorting all markets.
- `routes`: the 60 best runs on the map (cheap source to dear buyer), ranked by what a full caravan would earn per distance, so bulk goods compete fairly with luxuries.

Candidates for the next stop are the 24 neighbours, plus the top buyers of what it carries, plus the top buyers of the 8 goods that are cheapest here. That's about 70 places. For each one it estimates: cargo sold there above what it paid, plus goods bought here that sell there (filled greedily by margin per weight within capacity and silver), all divided by days on the road, minus wages. Goods a caravan means to sell are **booked** at its destination until it arrives, and other caravans count booked goods as already delivered. Without this, they all chased the same top buyer and the first one took the margin.

It compares the best of these with the best known route ("go empty to the iron mine, then sell to the smiths"), takes the better one, buys, and leaves after a 6-hour halt. If nothing pays, it goes home.

The index work is spread over the day: each hour refreshes a 24th of the goods, so no single frame pays for the whole map.

## Results (120 simulated days, `tests/test_economy.gd`)

- Prices: about 98% within -33.3%..+66.6%. Two thirds sit between +10% and +66% (things are a little short and rationed in most places), a fifth between -33% and -10% (where they are made).
- Food needs met: 84% to 97% depending on the people (rationing included).
- Caravans: median about 9,000 silver of trading profit, all of them in profit, 414,000 sent home, about 3,000 trips, 17 bailouts.
- Most traded by value: gold, silver, incense, spices, grain, cloth, ivory, silk, gems, iron, wool.
- Everyday goods: pottery and cloth are well stocked nearly everywhere, grain in 84% of places, livestock 69%, salt and timber about half. Tools, weapons and leather run short in most places, so they are worth carrying.
- Cost: about 140 ms per simulated day on the test machine, spread over hourly slices.

## Knobs

`Market.MARKET_SHARE`, `BUFFER_DAYS`, `GOLD_DAYS`, `RESERVE`, `LEAN_START`, `GLUT`, `PLENTY_USE`, `TRADE_STOCK_DAYS`; `WorldSim.TARGET` (calibration), `PEDDLER_*`, `SUPPLY_*`, caravan counts; `CaravanAI.SLIP`, `RESALE`, `CHEAP_GOODS`; `MarketIndex.NEAR`, `TOP`, `ROUTES`. Data files hold the rest.
