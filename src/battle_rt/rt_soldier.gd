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
var cooldown := 0.0 # seconds until the next blow or shot
var ammo := 0
var alive := true
var fleeing := false
var gone := false # dead, or fled off the field
var target: RTSoldier
var stun := 0.0 # seconds he still reels from a charge: no blows, no steps
var seen_at := -100.0 # an enemy: when the player's men last saw him (battle time)
var hit_at := -10.0 # when he was last struck (battle time), for the flash on screen
var sees := false # a shooter sees his target (RTSim._seen_target)
var threat: RTSoldier # a skirmisher's nearest enemy, whom he keeps away from
var slot := Vector2.ZERO # where his formation wants him
var think_in := 0.0 # seconds until he looks for a new target
# worked out once when he comes onto the field
var reach := 27.0 # how close he must be to strike (centre to centre)
var shot := 0.0 # how far he shoots (0: no bow)
var speed := 42.0


func active() -> bool:
	return alive and not gone and not fleeing
