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

## Prisoners and slaves

Markets buy prisoners as slaves (Market → Prisoners). Slaves are a good of the economy
(`goods.json`, category labour): settlements take in, a day per 1000 people, 0.2 in villages,
0.05 in towns, 0.02 in castles, and nobody produces them, so a market pays the most (twice the
base price of 60) when it has none and less as it fills up. AI groups sell their captives
wherever they arrive. Players sell them only from their prisoners; they are not
in the goods list. The economy test leaves them out of its price statistics.

## Horses

The horse dealer's horses are the market's own herd (the "horses" good caravans trade): each
horse sold takes one from it, each one bought back adds one, so the two always agree. Players
buy horses only from the dealer, never as goods. Horses come in four qualities, nag, riding
horse, fine horse and warhorse (`equipment.json` "horses"), priced at the market price of
horses times the quality's multiplier.

## Icons

Item icons (`assets/icons`, built by `tools/icons/build_icons.py`): weapons and the shield
from "Ancient Armory" by JoeRaig (opengameart.org, CC0), Roman, Greek, Celtic and other
ancient designs, with the metal recoloured by material (copper and bronze leaf-blades, iron
and steel gladii); the armour is drawn in the same flat style by the build script (hide coat,
quilted linen, leather, studded and scaled leather; rawhide lamellar, copper scale, bronze
muscle cuirass, iron mail, steel lamellar); the horse is "pixel horse" by alizard (CC0).


## Slave market

Slave women are a good (`slave_women`, labour, base price 110): towns breed a small supply and
towns and castles buy them. The market screen's "Slave market" buys or sells one at a time at
the market price, within your captive room.
