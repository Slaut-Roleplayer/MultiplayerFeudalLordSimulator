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
down runners as in other battles. If you fall, your men fight on. The enemy's archers shoot
from where they stand; the rest of them charge after a few seconds.

The report goes to the same place as other battles: loot, prisoners, experience.

## Groups

Men are sorted into infantry, cavalry, archers and horse archers by class; groups the
player makes himself are for later.
