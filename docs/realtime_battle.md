# Real-time battles

Before a fight you choose: **Fight it yourself** (this) or **Command from the rear** (the
round-by-round battle screen, docs/battles.md). Rules in `data/battle/realtime.json`, keys
in `data/battle/controls.json`; code in `src/battle_rt/` (`RTSim` the battle, `RTView` the
screen, `RTSoldier` a man, `RTBattle` the battle's clashes, `ClashPanel` picking the men).

## On the field

Seen from above. Every man is a circle in his side's colour, with his weapon: a short blade
(sword: melee), a long shaft (spear: polearm) or a bow; a bar at his side if he has a
shield; riders are bigger with an inner ring. You are the gold-ringed circle. Fallen men
leave a mark.

## Clashes

A battle is fought in clashes. Before each, you pick the men you field, stack by stack (the
screen starts with each stack by its share; "By share" and "None" reset it). Nobody else
comes onto the field during a clash: it ends when one side's men have all fallen or run.

At most 300 men are on the field. Each side's share goes by its numbers raised to the power
0.5 (`field_share_power`), never more than it has: 300 men against 3000 field 72 against
228; 20 against 3000 field all 20 against 280. The enemy fields his men by the share of
each stack.

After a clash the beaten side's spirits fall by 10 and the victor's rise by 5 (`between`).
The enemy fights another clash while his fit men are at least 0.6 of yours in strength;
otherwise he runs and is pursued, and you win. You choose: fight another clash (picking
your men again) or withdraw (and be pursued). If you were struck down, you sit out the
rest of the battle. The report counts every clash's fallen, and the rout.

## The field

Everything is in metres and seconds (realtime.json): the field is 3 x 2 km; a man is 0.7 m
across, goes 3 m/s on foot, 8 m/s mounted; a bow carries 180 m (1.5 m further for each
metre the shooter stands above his mark); the armies start 1 km apart, across the middle.

The ground (`BattleTerrain`, realtime.json `fields`) comes from the battle's hex on the map:
its biome gives the kind (plain, steppe, dunes, scrub, forest, marsh, tundra, snow: relief,
hill size, woods, marsh), rough ground multiplies the relief by 5 (hills of 50-125 m,
mountains of 300 m in snow), and a river class 2+ runs a river from the top edge to the
bottom, between the armies, 14-60 m wide, with two fords: men can't cross deep water, and a
man whose way crosses the river goes by the nearest ford, slowly. Heights, woods, marsh and
the river are the rules' own; what is drawn is built from them.

The ground isn't one shape repeated (realtime.json `fields`, `_doc_variety`): hills are pushed
about by a second noise so they don't come out round and alike; long crests run across
some kinds with valleys between (`ridges`); gullies a few metres deep wind across the field
(`gully_depth`, twice as deep on rough ground), steep enough in places for rock; lone trees
stand on open ground (each a wooded cell: it slows men, hides them and stops arrows like any
wood). As drawn, patches of other ground lie over the kind's own (dry grass and bare earth on
a plain, sand and gravel in scrub, rock and scree in snow), the colour drifts greener or
more yellow over hundreds of metres, crests show lighter and hollows darker, each texture's
repeats are turned and shifted so no grid shows, and clusters of rocks break through the
open ground.

What is drawn (`FieldScene`): Terrain3D (addons/terrain_3d, MIT) with our heights, ground
textures by kind (assets/battle/ground, CC0 ambientCG), trees, plants and rocks
(assets/battle/nature, CC0 Quaternius) placed by Terrain3D's instancer, water over the
river. When a clash starts, the battle screen photographs it from straight above, tile by
tile (realtime.json `photo`: 600 m tiles, 1024 pixels each), and draws the photographs:
the trees are drawn once, not every frame, so the view costs the same at any zoom. Zoomed
in past 2.5 pixels a metre, the part of the field in view is photographed again at the
screen's own sharpness (`photo` close_from, close_margin, close_pixels), and again when the
view leaves it or the zoom changes much. The men
are circles drawn over it (never smaller than a few pixels), and a minimap shows the whole
field. `tests/field_views.gd` renders each kind of field from above and in 3D.

## What you see

You see only the enemies your men see (`sight`): each enemy man is looked at, twice a
second, from the few of your men nearest him and from your hero, up to 1.5 km, and hidden by
the ground (a hill between) and by woods (more than 20 m of them). One seen stays marked
for 3 seconds. Hide riders in a wood, or behind a hill, and the enemy won't know until
they come out. The enemy's commanders are told only what their own men see the same way,
and remember where they last saw a group they lost sight of (`commanders_see_all` turns
this off).

### Men as figures

From 6 pixels a metre up (`view.sprites.from`) the men are drawn as figures seen from straight
above, not circles: sheets rendered from 3D models by `tools/sprite_bake` (Quaternius, CC0;
see its README and `assets/battle/men/LICENSE.txt`), one row per action, 8 frames a row, 192 pixels a frame for 2.8 m (69 a metre; rendered at twice that and
shrunk, with mipmaps for when they are drawn smaller),
turned to where each man faces.

- **Who he looks like**: a man or a woman (the unit's `female`); no armour, a peasant's
  clothes; any armour, a ranger's leathers. A sword (melee), a spear (polearm) or a bow, and
  his shield if he has one, tinted his side's colour.
- **What he is doing**: struck (0.33 s after a blow lands), reeling from a charge, swinging
  or thrusting (0.7 s after his blow), aiming (1.2 s after a shot), blocking (0.6 s after his
  shield stops a blow), riding, running (above 2.2 m/s), walking (above 0.3 m/s), or standing.
  Steps keep time with his speed, and each man is a little out of step with his neighbours.
- **Horses**: two coats, a horse 2.4 m long, standing, walking or galloping (above 4.5 m/s),
  the rider sitting on it.
- **The fallen**: the death fall plays once where he fell, then he lies there, darkened.
- A disc of his side's colour under each man tells the sides apart; your hero has the gold
  ring and his life bar, your selected groups a white ring.

### Trees over the men

Zoomed in (men as figures), the men walk under the trees: the ground is photographed without
them (their shadows kept on it), and each tree is drawn over the men from its own picture,
taken from above in the field's light. A tree with a man under it (nearer its crown's middle
than 0.8 of its radius) is drawn 30% see-through (`view.trees`). Zoomed out, the men are
map marks, drawn over the woods as before.

### The hero's blow

A blow lands only where the weapon goes. A click always strikes (the figure plays it), and the
weapon travels (`weapons.<kind>.stroke`): a sword (or a bow, as a club) sweeps its blade from
his right to his left, from 75° to -60° off where he faces, 1.5 m from his middle at the tip;
a spear drives its point straight out to 2.6 m; a fist jabs out to 0.95 m. It moves between
30% and 65% of the strike's 0.7 s. The first body it meets stops it: an enemy takes the blow
(and may still block it with his shield or turn it, as any blow); one of your own just stops
it. A rider is met by his horse's box. In the combat view the stroke's path is drawn before
him (a swing's sweep, a thrust's line), and the weapon itself while it travels. With a bow,
a mark shows where he aims: white within his range, red beyond it.

Choices made: only the hero's blows travel so; the other men's are still settled at once,
when an enemy is in reach.

### Bodies

- **Bumping**: every man takes up a box on the ground turned his way: a man on foot 0.35 m
  deep and 0.55 m across, a rider his horse's, 2.4 m long and 0.75 m across. Boxes that
  overlap are pushed apart the shortest way out, six rounds a step (`body.passes`). A horse
  weighs as six men and gives way less. Bumping into someone stops a man going further that way.
  Measured over a whole battle (`tests/rt_overlap.gd`), no two men stand more than 0.3 m
  inside each other.
- **A horse's heading**: a horse points where it goes and turns at most 180° a second; its
  rider looks and strikes any way he likes.
- **Formations** keep at least a box and 0.3 m (`body.gap`) between men, so riders ride
  knee to knee and each rank of horses is 2.7 m behind the one before. Men take their places in
  the order they stand, front to back and left to right, so a formation that turns or reforms
  doesn't send men through each other. A square keeps its numbered places.
- **Horse and rider are two bodies.** For arrows, the rider is a cylinder from 1 to 2.5 m above
  the ground and his horse a box from the ground to 1.6 m; an arrow strikes whichever it meets
  first. A blow at a rider falls on his horse half the time from a spearman, 30% from another
  man on foot, 10% from a rider. The horse has its own life (150; a man has 60 to 80) and
  hide (defence 2), and no shield.
- **Unhorsed**: a horse killed throws its rider, who reels 1.5 s and fights on, on foot, at a
  man's pace. The dead horse lies where it fell. A rider killed falls alone; his horse
  bolts. Your hero has his horse's life in a second bar under his own.
- **The fallen** don't take up room.


Choices made: the man faces down the sheet and is turned by his facing; one angle only
(from above). Melee weapons are all drawn as swords, as the data has no other melee form.

## Arrows

Arrows fly. Each is loosed at 50 m/s from 1.5 m up (2.4 m from a horse), at the low angle
that would bring it down on its mark's chest where he will be when it arrives, and gravity
pulls it down. Every archer's aim is a little off (`aim_error`: about 0.7 degrees up or
down, 0.8 sideways, 2% in the draw; worse for a poor archer, better for a good one), so
arrows fall short or long. Men are cylinders (`body`: 0.35 m wide and 1.8 m tall on foot,
0.6 m and 2.6 m mounted): an arrow strikes the first one its path crosses, friend or foe,
never its own archer. Arrows go up over the archers' own front ranks and come down on
whoever stands where they fall; one that strikes nobody sticks in the ground (and stays
there to see). In woods, below the 12 m canopy, each wooded cell may stop it: lobbed over a
wood, arrows clear it; shot into one, most are stopped. Archers hold their shot at a man
with one of their own within 3 m of him: they don't shoot into a press, but stray arrows
can still find their own side. So a dense block catches the arrows aimed at its neighbours,
and men in loose order let most of them fall between.

## Deployment

A clash opens paused, the men in their formations. Pick groups and point anywhere in your
half of the field (up to 150 m short of its middle: the line shows it) and press F1: they
are placed there at once. Space begins the fight. The enemy's commanders that read the
ground (17, 18, 19) deploy on the ground they chose.

## In the fight

A group ordered to charge advances in its formation until the enemy it goes for is close
(60 m on foot, 150 m mounted: `charge_run`), then runs in; archers in it shoot as they come.
Men flash when struck and stay where they fall. A rider at full charge throws a man on foot
back 1.5 m and leaves him reeling for a second (no blows, no steps), unless the man holds a
spear. Each group's name and strength stand over it, for both sides; the news of the fight
(a group down to half, broken, out of arrows, a side wavering) shows at the top right; your
hero's life shows over him, his swing as an arc.

Sounds (assets/battle/sound, synthesised by tools/make_battle_sounds.py, our own): blows
clash, blows on shields thud, a charge hits hard, a volley leaves its bows and whistles in
a moment later, riders at the gallop drum, a group running in roars. Only what happens in
view is heard, and each sound at most every so often, so a melee doesn't become a din.

## Two views

Tab switches between them (controls.json `view`); each keeps its own zoom (the mouse wheel).
- **Battle map**, for commanding: a free view over the field, opening at 0.8 pixels a metre
  (realtime.json `view` map_zoom). W A S D or the right mouse button move it, C brings it to
  you, a click on the minimap looks there. Your hero stands where he is and fights whoever
  comes at him: he strikes the nearest enemy in reach, or with a bow shoots the nearest
  enemy your side sees in range (`RTSim.hero_guard`).
- **Combat view**, for fighting: locked on your hero, zoomed for his weapon (`combat_zoom`,
  pixels a metre): 14 with a sword or axe (about 100 m across), 12 with a spear, 2.2 with a
  bow (about 380 m tall: its whole reach either way), 14 with his fists; 0.6 times that on
  horseback. You move, aim and strike yourself; the orders to your groups work as on the map.

On the battle map, dragging with the middle mouse button turns the map about the middle of the
screen (controls.json `mouse` turn); W A S D and right-drag then move along the turned screen,
so left and right are always sideways. The combat view keeps the same turn; there too W A S D
go along the screen, and he aims at the mouse.

The battle opens on the battle map for the deployment and goes to the combat view when it
begins (Space). Looking about (right-drag, the minimap) takes you to the battle map; if your
hero falls or flees, you go back to it.

## Controls

By key position, so W A S D on QWERTY are Z Q S D on AZERTY (the help line shows your own
keyboard's letters); every key can be changed in controls.json.
- Tab: battle map / combat view.
- Move: W A S D, along the screen (on the battle map they move the view). Aim with the
  mouse; strike (or shoot, with a bow) with the left button. Middle-drag on the battle map:
  turn it. A strike always swings, with or without anyone in reach; with no weapon, he
  punches (reach 0.5 m, a third of a sword's blow).
- Groups: 1 infantry, 2 cavalry, 3 archers, 4 horse archers, 0 or ` all. Orders go to the
  groups picked.
- Orders: F1 move to the cursor, F2 follow me, F3 hold, F4 charge.
- Formations: F5 line, F6 loose, F7 shield wall (shields hold better, more arrows stopped),
  F8 square, F9 wedge.
- Fire: F10 fire at will / hold fire, F11 skirmish (archers keep their distance).
- Space pauses, the mouse wheel zooms, Escape twice retreats.
- R rallies your men (once a minute): your side's spirits rise by 10, and your men running
  within 40 m of you turn back. Struck down, you cost your side 15.
- = and - (by key position) run time 1, 2, 4 or 8 times as fast; drag with the right mouse
  button to look elsewhere (on the battle map); C brings the battle map to the hero.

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
the same size; every match is fought twice with the sides swapped; `--kind=horde`: riders'
armies). `tests/rt_versus.gd -- --a=16,13 --b=1,14 --army_a=horde` sets generals of one kind
of army against generals of another.

Who leads the enemy (`RTCommanders.for_army`, realtime.json `generals`): an army fielding at
least 60% riders gets the riders' general (16). Otherwise its leader's traits choose a
personality, the one with most of his traits (the default, cunning, on a tie or with none):

| personality | traits | general |
|---|---|---|
| aggressive | brave, wrathful, proud, ambitious | 20: attacks as one army (since the 3 x 2 km field) |
| defensive | craven, patient, paranoid, content | 17: lets the enemy come and breaks him on his line, from the high ground he deployed on |
| cunning (default) | deceitful, diligent | 18: hammer and anvil, deployed on the high ground |

The riders' army of the tests (`tests/rt_armies.gd`): 55% horse archers, 25% other riders,
20% raised from a random template.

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
| 9 | 8, archers keep their place until out of arrows, the enemy wavers, or 3 minutes | beat 1 (4 of 6), even with 7 (3 of 6), no draws |
| 10 | 4's hammer and anvil redone after tracing 4's losses: 9, but the riders wait on the wing, meet enemy riders that come close, raid archers only with the way clear, go round into the enemy infantry's back once it is locked | beat 4 (5 of 6), lost 6 of 6 to 1 and to 9 |
| 11 | 10, but the riders first go for the enemy's riders, and flank only once those are beaten | lost to 1 (1 of 6), to 9 (0 of 6), to 4 (2 of 6) |
| 12 | (after flank and rear blows began to count) 9, but the infantry forms a square when free enemy riders come close, and the riders go for the enemy's riders, above all those fighting my infantry | lost to 1 (3 of 8) and to 9 (2 of 8) |
| 13 | (after waves were taken out) 10, but its riders meet enemy riders as soon as they head for any of its groups, its horse archers skirmish, its infantry forms a square against free riders | best of its round (below): **cunning** |
| 14 | defensive: shield wall where it stands (square against riders), archers behind it, riders on the wing meeting riders and striking infantry locked with its own, horse archers on the other wing; goes in when the enemy is upon it or wavers; attacks as 13 if nobody comes in 150 s | beat 1 (12-0), 9 (12-0), 10 (10-2), 13 (11-1); lost to 4 (4-8), which stands off and lets its bows work: **defensive** |
| 15 | riders' army: horse archers skirmish from the start, riders guard them, then hunt archers | riders' armies both sides: lost to 1 (0-8), 9 (0-8), 13 (2-6), even with 14 |
| 16 | 15 traced and redone: horse archers wait on their side and shoot whoever comes, unshielded men first; riders stay beside them; skirmishers now keep away from the nearest enemy | riders' armies both sides: beat 1 (6-2), 9 (7-1), 13 (8-0), 15 (5-3): **riders' general** |
| 17-20 | see "On real ground" below | |
| 21 | the archer screen (below) | see "The archer screen" |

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

### Without waves

Waves were then taken out (battles are fought in clashes, see Clashes): each side fields
its men once, so a beaten group stays beaten. With identical armies, 4 seeds (8 battles a
pairing), the flanking versions came level with the charging ones: of 40 battles each,
1 won 27, 4 won 27, 10 won 26, 9 won 21, 11 won 10, 12 won 9. Traced, version 10 lost to 1
where the enemy had many riders: they ran down its horse archers and its infantry while
its riders waited on the wing. Version 13 answers that (see the table). The best four,
again on 8 seeds (16 battles a pairing, 48 each):

| | v1 | v4 | v10 | v13 | of 48 |
|---|---|---|---|---|---|
| v1 | | 8 | 8 | 6 | 22 |
| v4 | 8 | | 5 | 9 | 22 |
| v10 | 8 | 11 | | 7 | 26 |
| v13 | 10 | 7 | 9 | | 26 |

Version 13 leads the enemy (level with 10, but it beat it 9-7, and beat 1 10-6). The best
are close: no single plan wins everywhere, which army each wins with is the next thing to
look at.

### Riders' armies

Against a random army of the same size, a riders' army won almost always whoever led it
(26-32 of 32 for each of 1, 9, 13, 14, 15): 80% seasoned riders is simply the stronger army,
so generals were compared with riders' armies on both sides. Traced, version 15 lost because
it rode its horse archers across the field into the enemy's waiting ones, and they shot at
his riders, whose shields stop most arrows from the front. Version 16 waits and picks
unshielded targets.

### On real ground (3 x 2 km, metres)

After the field became 3 x 2 km of real ground (and charges began to close in formation),
with identical armies on four fields (plain, wooded hills, dunes, scrub by a river), each
fought twice, 8 battles a pairing (`--seeds=4 --hz=15`):

| pairing | result |
|---|---|
| 14 (defensive) vs 1 (charge) | 7-1 |
| 20 (aggressive, as one army) vs 1 | 6-2 |
| 14 vs 20 | 5-3 |
| 13 (hammer and anvil) vs 14 | 4-4 |
| 18 (13 deployed on high ground) vs 13 | 5-3 |
| 17 (14 deployed on high ground) vs 14 | 6-2 |
| riders' armies: 16 vs 19 (16 on high ground) | 6-2 |

So the enemy is now led by 20 (aggressive), 17 (defensive), 18 (cunning, the default) and
16 (riders' armies). Waiting on high ground pays; charging alone does not.

Then the commanders lost their sight of everything (fog for them too), on the same fields:
17 beat 18 by 5-3 and 20 by 6-2, and every battle still came to an end; a river battle
(`--field=plain~`) is fought at the fords.

### The archer screen (version 21)

With more archers than the enemy has bows (his foot and horse archers, at least 1.3 times)
and arrows left, version 21 doesn't walk into a fight. Its archers go forward in loose order
(3 m apart: an arrow that misses its man mostly falls on empty ground, and every arrow is
flown, so this is the arrows themselves, not a rule) and shoot, the enemy's archers first.
Its infantry follows 80 m behind them in line, standing in a shield wall, never nearer the
enemy's foot than 230 m (out of reach of his bows, lobbed arrows included), and it never
steps back: an enemy who comes on is received where it stands, and it goes in when he is
130 m off. Its riders keep to the archers' flank and meet riders who go for them. The
archers wait (shooting) if they get more than 160 m ahead of the infantry, and fall back
behind it, to shoot over it, when enemy foot come within 70 m of them or enough riders
(5, and 15% of their number) within 260 m. When the arrows run out, or the enemy wavers,
it fights as 18.

Tests (`tests/rt_versus.gd -- --a=21,18 --b=17,20 --army_a=archers --army_b=random
--seeds=3`): an archers' army (40% foot archers, 30% spearmen, 18% other foot, 12% riders,
raised from a people who fight on foot) against random armies of the same size on plain,
wooded hills and dunes, each battle fought from both sides:

| general of the archers' army | vs 17 (defensive) | vs 20 (aggressive) | in all |
|---|---|---|---|
| 21 (archer screen) | 5 of 6 | 4 of 6 | 9 of 12 |
| 18 (cunning, as before) | 4 of 6 | 3 of 6 | 7 of 12 |

Version 21 is not given to any lord yet (`generals` decides who leads): whether archers'
armies should get it, as riders' armies get 16, is a choice to make.

## How many men

Measured on the machine that builds the game (`tests/rt_load.gd`: commanders 20 and 17 on
the 3 x 2 km field, 400 s of battle, with fog for both sides; a step should stay well under
8 ms for 30 steps a second):

| at most on the field | average step | worst step |
|---|---|---|
| 150 | 2.6 ms | 14 ms |
| 300 | 6.2 ms | 44 ms |

300 (`max_on_field`) is the default. The worst steps are the sight checks (each side's men
looking at the other's, every half second); a man whose enemy falls looks for another
within a fifth of a second rather than all at once. Drawing is not counted.
