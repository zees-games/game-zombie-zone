extends "zz_box_effect.gd"

## Meteor Strike: rocks fall inside the box's radius for as long as it lasts. The rocks, their
## damage and their fires are ZzMeteors'; this hands it the box's numbers and stops it.


const KEYS: PackedStringArray = ["interval", "count", "size", "damage", "down_size", "reach", "down_scale",
	"zombie_scale", "fire_size", "fire_radius", "fire_seconds", "burn_dps", "fall_speed", "drift", "max_live"]


## Every param of the box that the sky system reads, passed on as a [min, max] span.
func _keys() -> PackedStringArray:
	return KEYS


func _system(game: Object) -> Object:
	return game.sky.meteors


func on_start(boxes, fx: Dictionary, ctx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	var id: StringName = fx["box"]
	var left := maxf(float(fx["until"]) - boxes.game.now(), 0.0)
	var params := {"radius": float(fx["radius"]), "seconds": Vector2(left, left)}  # perf-lint: allow all a box event, not per tick
	var file: Dictionary = fx["params"]  # perf-lint: allow all a box event or fx scratch, untyped by the hook interface

	for key in _keys():
		if file.has(key):
			params[key] = boxes.span(id, key)

	var opener = ctx.get("opener")  # perf-lint: allow all a box event or fx scratch, untyped by the hook interface
	fx["data"]["run"] = _system(boxes.game).start(fx["at"], params, opener.entity_id if opener != null else 0)


func on_end(boxes, fx: Dictionary) -> void:  # perf-lint: allow all signature fixed by zz_box_effect.gd
	_system(boxes.game).stop(int(fx["data"].get("run", 0)))
