# Battles

Two groups that meet can fight. For now only the player starts fights: click a group on the
map to march after it; when you reach it you meet it and can **Attack** or **Leave**.
AI groups have no reason to fight each other yet, but `WorldSim.fight(a, b, player_pos)`
settles any fight between two groups.

There will be four kinds of battle:

| | Where | How | Status |
| --- | --- | --- | --- |
| A | far from the player | one roll | done (`Battle.distant`) |
| B | near the player (within 12 hexes) | rounds with terrain, unit types, morale | done (`Battle.close`) |
| C | with the player in it | elaborate rounds with tactical decisions and events | not yet: B stands in |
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
- **Surgery**: each level saves 4% of a side's fallen, who stay in the ranks.
- The equipment of the dead stays with their group's inventory. A group left with no
  soldiers is gone from the map.
