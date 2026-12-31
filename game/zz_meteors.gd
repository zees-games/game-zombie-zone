extends RefCounted

## Rocks fall inside a radius: a small one hurts, a big one downs and leaves fire. Server only.
## start() params (number, [min, max] or Vector2): radius, seconds, interval, count, size, damage, down_size,
## reach, down_scale, zombie_scale, fire_size, fire_radius, fire_seconds, burn_dps, fall_speed, drift, max_live.

const ZzSkyField := preload("zz_sky_field.gd")

const KIND := &"meteor"
const FIRE := &"fire"

var field: ZzSkyField = null

var _runs: Dictionary = {}  # perf-lint: allow all runs only while a meteor box is live, a few rocks a second
var _next_id := 1


func _init(sky: ZzSkyField) -> void:
	field = sky


## Begins a shower about [param center]; returns the id [method stop] takes.
func start(center: Vector3, params: Dictionary, owner: int = 0) -> int:  # perf-lint: allow all runs only while a meteor box is live, a few rocks a second
	var id := _next_id
	_next_id += 1
	var now: float = field.game.now()
	_runs[id] = {"center": center, "owner": owner, "params": params, "falling": [], "next": now + 0.5,  # perf-lint: allow all runs only while a meteor box is live, a few rocks a second
		"radius": field.draw(ZzSkyField.span(params, "radius", 14.0, 14.0)),
		"until": now + field.draw(ZzSkyField.span(params, "seconds", 45.0, 60.0))}
	return id


## No new rocks from [param id]; what is already falling still lands.
func stop(id: int) -> void:
	if _runs.has(id):
		_runs[id]["until"] = 0.0


func clear() -> void:
	_runs.clear()
