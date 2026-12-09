# Food and morale

A band's day, at midnight (`src/sim/groups/upkeep.gd`, rules in `data/units/upkeep.json`).
It applies to the player's band; AI groups' food is folded into their wages for now.

## Food

Every mouth eats 0.1 unit of food a day: soldiers (wounded too), heroes and **prisoners**.
Food is any good of the food or drink kinds carried in the band's cargo (grain, livestock,
dried fish, oil, beer, wine…), eaten from all of them in proportion to what there is. Buy it
in villages and towns (Market → Goods). The party screen shows how many days it lasts.

## Morale

Morale runs from 0 to 100 and moves a fifth of the way toward its target each day. The
target, shown on the party screen with its reasons:

| | |
| --- | --- |
| base | 50 |
| leadership | +3 per level of the leader's Leadership |
| variety | +4 per kind of food or drink eaten beyond the first (up to 6 kinds) |
| fine food | up to +15, by how dear the food eaten is compared with grain |
| hunger | −35 on a day without enough food |
| unpaid | −20 while your silver is below zero |
| too many men | −1.5 per man over what the leader can lead |
| captives | −10 × prisoners per fit man |
| recent battles | +12 for a win, −18 for a defeat, fading by 15% a day |

A new band fed on grain alone sits near 50; one eating five kinds, with wine and meat, near 75.

## What morale does

- **In battle**: a band's battle morale starts at its usual value × (0.6 + 0.8 × morale/100),
  so 1.0 at 50, 1.4 at 100, 0.6 at 0. This holds for every battle, the player's or not.
- **Slowness**: below 35 the band marches slower, down to 70% at 0. A night in the drink
  slows it by a fifth the next day.
- **Bad nights** (below 40, 30% of nights): a brawl (4% of the men hurt), theft (12% of the
  silver), food gone missing (20% of it), a night in the drink, grumbling (−6 morale).
- **Desertion** (below 25): each night each fit man leaves with chance (25 − morale) × 0.3%,
  taking his weapon and armour.
- **Hunger**: after 2 hungry days, 4% of the fit men fall sick (wounded) each day.
- **Prisoners rise** (below 40, with at least one prisoner for every two fit men, 25% a
  night): they all escape and 6% of the guards are hurt.


## Pay

The party screen sets the band's pay; wages are multiplied by it, and it moves morale
(`pay` in `data/units/upkeep.json`):

| pay | morale |
|---|---|
| no pay | −35 |
| half pay | −18 |
| three-quarter pay | −7 |
| full pay | 0 |
| a quarter more | +5 |
| half again | +9 |
| double pay | +15 |

Guarding prisoners does not affect morale.

## Slaves

Generic slave women: they take captive room (prisoners + slaves ≤ the prisoner limit), eat a
ration each, and raise morale by 40 × slaves / fit men, at most +15 (`slaves` in
`upkeep.json`). Bought and sold in town slave markets (see trade.md). Named slave companions
are for later.
