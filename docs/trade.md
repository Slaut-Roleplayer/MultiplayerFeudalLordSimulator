# Trading in settlements

Press **Market** (enabled when you are in a settlement) for its market screen
(`src/ui/market_panel.gd`, `src/sim/economy/merchants.gd`, rules in
`data/economy/merchants.json`).

## Merchants

A settlement has a merchant only if it makes or keeps what he deals in:

| Merchant | Where | Sells |
| --- | --- | --- |
| Weaponsmith | settlements with a weaponsmith's workshop | melee weapons, polearms, ranged weapons |
| Armourer | settlements with an armourer's workshop | light and heavy armour, shields |
| Horse dealer | settlements that breed or keep horses | horses |

Smiths can work material tier 0 always, and the others only with the metal in their market:
copper (tier 1), copper and tin (bronze), iron, steel. Stock is renewed every 7 days, in
mostly standard quality, some crude and good, rarely exceptional.

Prices: the item's own price (`equipment.json`) times how dear the matching good (weapons,
armour, horses) is in that market right now. Merchants buy back what they deal in at half
their price. Silver goes to and comes from the market's own purse.

## Goods

The settlement's market sells the goods it has in stock and **buys only goods its people or
workshops use**, at its current prices (the same ones caravans trade at). What you can carry
is limited by your band's capacity.

## Icons

Item icons (`assets/icons`, built by `tools/icons/build_icons.py`) are CC0: weapons and armour
from "496 pixel art icons for medieval/fantasy RPG" by Henrique Lazarini (7Soul1), the round
shield from "Generic Fantasy RPG Items" by HomoHikka, the horse from "pixel horse" by
alizard (all on opengameart.org). Metal parts are recoloured by material.
