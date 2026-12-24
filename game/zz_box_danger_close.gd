extends "zz_box_meteor_strike.gd"

## Danger Close: an airstrike on the box's radius for as long as it lasts. The planes, missiles and
## bombs are ZzAirstrike's; the start and stop are Meteor Strike's.


const KEYS_STRIKE: PackedStringArray = ["interval", "damage", "blast_radius", "spread", "planes", "speed",
	"pass_gap", "missiles", "missile_speed", "bomb_gravity", "survivor_scale", "max_live"]


func _keys() -> PackedStringArray:
	return KEYS_STRIKE


func _system(game: Object) -> Object:
	return game.sky.airstrike
