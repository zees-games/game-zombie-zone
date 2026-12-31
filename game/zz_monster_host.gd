extends GSSimZzMonsterHost

## The game's end of zz-historical-monsters' host seam (`spawner.set_meta(&"zhm_host", host)`): who a monster may hunt,
## how its blows land and what it afflicts, all through the game (`ZzGame.zombie_hit` / `knock_survivor`) so difficulty,
## downs, stats and team rules apply. Server only. No `class_name`: a mounted pack calls it by method name.

var horde: Object = null
## victim -> game time the slow ends.
var _slowed: Dictionary = {}
func _init(p_horde: Object = null) -> void:
	horde = p_horde


func slowed(victim: StringName) -> bool:
	return _slowed.has(victim)
