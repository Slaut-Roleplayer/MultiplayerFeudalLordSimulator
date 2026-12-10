# Battles

Two groups that meet can fight. For now only the player starts fights: click a group on the
map to march after it; when you reach it you meet it and can **Attack** or **Leave**.
Attacking opens the battle screen (C).
AI groups have no reason to fight each other yet, but `WorldSim.fight(a, b, player_pos)`
settles any fight between two groups.

There will be four kinds of battle:

| | Where | How | Status |
| --- | --- | --- | --- |
| A | far from the player | one roll | done (`Battle.distant`) |
| B | near the player (within 12 hexes) | rounds with terrain, unit types, morale | done (`Battle.close`) |
| C | with the player in it | rounds of orders, events, dice rolls and choices | done (`TacticalBattle`) |
| D | real time | later | — |

All numbers are in `data/battle/battle.json`.

## A: distant

Each side's strength (`Group.strength`: men × weapons, armour, shields, rank, horses, plus
heroes) is shaken by up to ±25% luck; the stronger wins. The loser loses 50–90% of his men,
the winner up to 35% the closer it was.

## B: close (and, for now, the player's own battles)

- **Terrain** of the battle hex: open ground (riders ×1.2), woods (archers ×0.6, riders ×0.6),
  marsh (riders ×0.5), rough hills (archers ×1.1, riders ×0.7), snow and rock.
- **Volleys**: only archers shoot in the first round. Afterwards they count at 40%.
- **Melee rounds** (up to 8): each side's power, by stack, turns into enemy dead
  (12% of power per round, in men of the enemy's average strength). Spearmen fight better
  the more riders the enemy has (up to +60%). Heroes add 20 each.
- **Morale** starts at 1, plus 0.05 per level of the leader's Leadership and 0.08 per average
  rank. Each round a side loses 2.5 × the share of its men that fell. Below 0.35 it breaks
  and runs; the winners cut down 8% more of the fleeing, plus up to 25% more if they have
  riders. If nobody breaks after 8 rounds, both draw off.
- **Wounds**: of the men who fall, 40% are only wounded (plus 4% per level of Surgery), the
  rest are dead. The wounded stay with their group and their equipment but don't fight; each
  day 10% of them heal (+20% per level of Wound Care). A rider who heals has a 20% chance of
  coming back on foot (his horse died) and a 20% chance that his horse is a quality worse.
- The equipment of the dead stays with their group's inventory. A group left with no
  soldiers is gone from the map.

## C: the player's battles

Rules and event cards: `data/battle/tactical.json`; engine `src/sim/battle/tactical_battle.gd`;
screen `src/ui/battle_screen.gd`.

- **Opening volleys** if either side has archers.
- Then up to 10 **rounds**. Before a round, an **event** may come up (60% of the time, each at
  most once a battle), drawn by weight among those that fit: the terrain, the round, either
  side's morale, whether someone has archers or riders. Fifteen so far: rain, fog, a
  champion's challenge, a gap in their line, your men wavering, high ground, arrows at the
  officers, panicking horses, their baggage, low sun, mud, dust on the road, the treeline,
  their captain rallying them, the wounded.
- Each event offers **choices**. Some act at once (good and bad together: raise the shields
  and fight weaker this round; promise silver for morale). Others call for a **d20 roll**: the
  best hero's skill + attribute/4 (+ weapon proficiency/40 for a duel) against a difficulty; a
  natural 20 always succeeds, a 1 always fails. Success and failure each have their effects.
- Then your **order**: Advance, Hold the line (strike less, lose fewer, steady the line),
  Charge (hit and bleed harder; shakes them if you hurt them more), Loose arrows (archers
  only), Send the riders round (a Riding roll), Fall back (a Tactics roll: leave the field
  cleanly or badly). The enemy picks its own: shoots while it can, charges when much stronger,
  holds when shaken or weaker.
- The round is fought like B (terrain, unit types, spearmen against riders) with the orders
  and any lasting effects (power changes for some rounds) applied; losses lower morale; a
  side that breaks runs and is pursued.
- Effects available to event cards: morale for either side; power changes by kind of soldier
  for some rounds; losses for either side; hit points of the leader; fallen men getting up
  again; ending the battle.
- Battles are slower than B's (kill rate 7%, morale loss 1.8× the share lost) so there are
  decisions to make.

## Spoils

When a battle is won, the beaten leave behind the equipment in their inventory (which
includes their dead men's), half their silver and half their cargo; everything if they are
wiped out (`battle.json` "loot"). Half the captives they held (people carried off, kept as
slaves) can be taken too, all of them if they are wiped out; a captive carried off from a
settlement remembers where from, so they can be brought home (the rescue quest). AI winners
take what they can carry; the player gets the **spoils** screen and takes piece by piece or
everything, cargo up to what the band can carry, captives up to the room for captives.

## Prisoners

The beaten side's men wounded in the battle can't get away. After a win, the spoils screen
offers them as prisoners; you can keep 10, plus 5 per level of your Prisoner Keeping
(`battle.json` "prisoners"). Their equipment stays behind with the rest of the spoils. AI
winners take as many as they can keep, and sell them as slaves in the next town or village
they reach. Prisoners eat (see upkeep.md) and may rise if your men are few and glum. They are
listed on the party screen. A battle also moves both bands' morale: +12 for the winner, −18
for the loser, fading over the next days.
