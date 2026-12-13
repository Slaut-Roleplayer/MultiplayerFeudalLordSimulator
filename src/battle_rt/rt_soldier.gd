class_name RTSoldier
extends RefCounted
## One man on the field of a real-time battle (RTSim): a circle with a sword, a spear or a bow.

var side := 0
var key := "" # unit key; "" for the hero
var hero: Hero # the player's hero, if this is him
var group := "infantry" # infantry, cavalry, missile, missile_cavalry (or a group the player made)
var pos := Vector2.ZERO
var vel := Vector2.ZERO
var facing := Vector2.RIGHT
var hp := 60.0
var max_hp := 60.0
var atk := 5.0
var def := 2.0
var weapon := "melee" # melee, polearm, ranged
var shield := false
var shield_def := 0.0 # what his shield adds to his defence (lost from behind)
var mounted := false
var female := false
var heading := Vector2.RIGHT # his horse's, while he rides: where its nose points
var horse_hp := 0.0 # his horse's life, while he rides (killed: he fights on foot)
var horse_max_hp := 0.0
var armour := "" # the kind of his armour: "", "light", "heavy" (how he looks)
var stroke := {} # the hero's blow on its way: {at, last (how far it had gone), done}
var struck_at := -10.0 # when he last swung or thrust (battle time), for the screen
var shot_at := -10.0 # when he last loosed an arrow
var blocked_at := -10.0 # when his shield last stopped a blow
var cooldown := 0.0 # seconds until the next blow or shot
var ammo := 0
var alive := true
var fleeing := false
var gone := false # dead, or fled off the field
var target: RTSoldier
var stun := 0.0 # seconds he still reels from a charge: no blows, no steps
var seen_by := [-100.0, -100.0] # when each side's men last saw him (battle time)
var hit_at := -10.0 # when he was last struck (battle time), for the flash on screen
var sees := false # a shooter sees his target (RTSim._seen_target)
var threat: RTSoldier # a skirmisher's nearest enemy, whom he keeps away from
var slot := Vector2.ZERO # where his formation wants him
var up := 0.0 # metres he stands above the ground: on a wall's walk, a tower, a wagon (SiegeField)
var free := Vector2.INF # where he last stood clear of walls and buildings (SiegeField)
var work := "" # what he works at in a siege this step: "gate:i", "cut:ring:bin" (SiegeField.route)
var climbing := 0.0 # seconds left on a ladder
var ladder_to := Vector2.ZERO # where the ladder lands him
var think_in := 0.0 # seconds until he looks for a new target
# worked out once when he comes onto the field
var reach := 27.0 # how close he must be to strike (centre to centre)
var shot := 0.0 # how far he shoots (0: no bow)
var speed := 42.0


func active() -> bool:
	return alive and not gone and not fleeing
