# Real-time battles

Before a fight you choose: **Fight it yourself** (this) or **Command from the rear** (the
round-by-round battle screen, docs/battles.md). Rules in `data/battle/realtime.json`, keys
in `data/battle/controls.json`; code in `src/battle_rt/` (`RTSim` the battle, `RTView` the
screen, `RTSoldier` a man).

## On the field

Seen from above. Every man is a circle in his side's colour, with his weapon: a short blade
(sword: melee), a long shaft (spear: polearm) or a bow; a bar at his side if he has a
shield; riders are bigger with an inner ring. You are the gold-ringed circle. Fallen men
leave a mark.

At most 300 men are on the field (each side gets its share by numbers); the rest come in
waves from their side's edge when its men on the field fall under half its share.

## Controls

By key position, so W A S D on QWERTY are Z Q S D on AZERTY (the help line shows your own
keyboard's letters); every key can be changed in controls.json.
- Move: W A S D. Aim with the mouse; strike (or shoot, with a bow) with the left button.
- Groups: 1 infantry, 2 cavalry, 3 archers, 4 horse archers, 0 or ` all. Orders go to the
  groups picked.
- Orders: F1 move to the cursor, F2 follow me, F3 hold, F4 charge.
- Formations: F5 line, F6 loose, F7 shield wall (shields hold better, more arrows stopped),
  F8 square, F9 wedge.
- Fire: F10 fire at will / hold fire, F11 skirmish (archers keep their distance).
- Space pauses, the mouse wheel zooms, Escape twice retreats.

## Fighting

A blow lands with chance atk / (atk + target's defence); it does atk × the weapon's damage
× (12 / (12 + defence)) × a roll. Atk and defence come from the man's type, rank, weapon,
armour and shield (the same parts as his strength). Riders moving fast strike harder;
spears strike riders harder. Arrows fly, can be stopped by shields from the front, and
run out (20 a man). A man's hit points are his unit's.

Each fallen man is taken from his group at once: dead, or wounded (by the same share as
other battles). Each loss costs his side morale; below 25 its men start to run, and a side
with nobody left standing (or broken with men still waiting) loses. The victors then cut
down runners as in other battles. If you fall, your men fight on.

Formations matter: a shield wall moves at half speed, and its men with shields defend +4
and stop more arrows while standing; a square defends +5 against riders; riders charging in
a wedge strike ×1.25; a loose formation is harder to hit with arrows.

Where a blow comes from counts (`from` in realtime.json). A man faces the enemy he fights
(or, if none is near, where he goes). A blow or arrow from his flank meets only 3/4 of his
defence and half his shield; from behind, half his defence and no shield. A man felled on
the flank costs his side 1.5 times the usual spirits, from behind twice. Men in a square
have no flank and no rear.

The report goes to the same place as other battles: loot, prisoners, experience.

## Groups

Men are sorted into infantry, cavalry, archers and horse archers by class; groups the
player makes himself are for later.


## The enemy's commander

Every version is kept in `src/battle_rt/commanders/` (`RTCommanders.make(version)`), so
they can fight one another: `tests/rt_tournament.gd -- --seeds=3 --versions=1,7,9 --same`
(`--same`: both armies alike, so only the commanders differ; without it, random armies of
the same size; every match is fought twice with the sides swapped). The enemy is led by
the latest (`RTCommanders.LATEST`).

| version | what it does | how it did (identical armies) |
|---|---|---|
| 1 | archers shoot where they stand; everyone else charges after 6 s | the baseline |
| 2 | weighs the bows: shield wall and let the archers shoot, or advance and charge; riders hunt archers | even with 1 on random armies |
| 3 | 2, reading the field: shield wall under arrows, square against riders, archers fall back, riders hit from behind | worst of 1-4 |
| 4 | hammer and anvil: infantry advances, stands off if outshooting, riders wait on the flank | lost 8 of 8 to version 1 |
| 5 | everything moves at once, archers advance to range | lost 6 of 6 to version 1 |
| 6 | 1, with riders held back until the infantry is locked in | lost to 1 (1.5 of 6) |
| 7 | 1, but the infantry receives the charge in a shield wall | beat 1 (5.5 of 6) |
| 8 | 7, no battle left hanging (idle archers go in) | beat 7 (4 of 6), lost to 1 (2 of 6) |
| 9 | 8, archers keep their place until out of arrows, the enemy wavers, or 3 minutes | beat 1 (4 of 6), even with 7 (3 of 6), no draws: **in the game** |
| 10 | 4's hammer and anvil redone after tracing 4's losses: 9, but the riders wait on the wing, meet enemy riders that come close, raid archers only with the way clear, go round into the enemy infantry's back once it is locked | beat 4 (5 of 6), lost 6 of 6 to 1 and to 9 |
| 11 | 10, but the riders first go for the enemy's riders, and flank only once those are beaten | lost to 1 (1 of 6), to 9 (0 of 6), to 4 (2 of 6) |
| 12 | (after flank and rear blows began to count) 9, but the infantry forms a square when free enemy riders come close, and the riders go for the enemy's riders, above all those fighting my infantry | lost to 1 (3 of 8) and to 9 (2 of 8) |

(Results for 1-9 were taken before group centres became the middle man's place; after it,
1 vs 4 went 5-1 and 1 vs 9 went 2-4.)

What the tests taught: in this battle the side that arrives strung out loses, so charging
first, or sending riders in alone, costs more than any clever plan wins; receiving the
charge in a shield wall is the best single trick found so far. On random armies (not alike),
the armies decide almost every battle and the commander only the margin.

### Why the flanking versions lost

Traced with `tests/rt_trace.gd -- --seed=1000 --v0=4 --v1=1 --same [--every=10]`: every
few seconds each group's men, order, formation, place and nearest enemy, then who felled
whom (`RTSim.kills`: "side group>enemy group, blade or arrow").

- Version 4's riders went for the enemy's archers whenever these stood away from his
  infantry, which is always against a commander whose archers stay home: straight through
  his whole army. They were cut down in the first 20-30 s, in all three armies traced.
- Its infantry flipped between charging and re-forming each time the nearest enemy came
  and went, and walked out of fights to take its places again (at half speed, in a shield
  wall).
- It steered by group centres, which each fresh wave dragged back towards the edge. Fixed
  in the battle: a group's centre is now the middle man's place, not the average.
- Version 10 fixed those three, and kept its riders back: then the enemy's riders ran down
  its horse archers and fell on its infantry together with his foot. Version 11 sent the
  riders at his riders first: the enemy's beaten riders are replaced by the next wave, so
  the moment to flank rarely comes.
- Underneath it all: **the battle gives nothing for hitting a man from behind.** A blow's
  chance and damage don't look at which way he faces, and losses cost a side the same
  spirits wherever they come from. So going round only keeps the riders out of the fight
  longer, while a charge from the front gets the same charge bonus.

Blows from the flank and from behind were then made to count (see Fighting), and the
tournament now fights each seed on its own spot of the map (so on its ground: woods, marsh,
hills, open). Results with identical armies, 4 seeds (3 on open ground, 1 in woods), each
fought twice, 8 battles a pairing:

| | v1 | v4 | v9 | v10 | v11 | v12 |
|---|---|---|---|---|---|---|
| v1 | | 6 | 4 | 8 | 5 | 5 |
| v4 | 2 | | 2 | 1 | 5 | |
| v9 | 4 | 6 | | 8 | 7 | 6 |
| v10 | 0 | 7 | 0 | | 4 | |
| v11 | 3 | 3 | 1 | 4 | | |
| v12 | 3 | | 2 | | | |

(wins of the row's version against the column's.) The rule shows in the traces both ways:
version 10's riders were cut down from behind (39 of them by the enemy's riders) as they
rode past the enemy's riders towards his archers. Flanking still doesn't pay here: the
versions that send everything in at once (1, 9) still win.

## How many men

Measured on the machine that builds the game (tests/rt_load.gd; the battle steps 30 times a
second, and a 60 fps frame has 16.7 ms, so a step should stay well under 8 ms):

| at most on the field | average step in the fighting | worst step |
|---|---|---|
| 150 | 1.1 ms | 8 ms |
| 300 | 2.6 ms | 15 ms |
| 500 | 5.8 ms | 41 ms |
| 800 | 10.5 ms | 71 ms |
| 1200 | 25.5 ms | 220 ms |
| 2000 | 61 ms | 520 ms |

So about 400-500 before it stutters (300 is the default, `max_on_field`). Drawing the
circles is not counted; a faster computer will do better.
