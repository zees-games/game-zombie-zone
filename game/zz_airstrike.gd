extends RefCounted

## Planes cross the sky firing missiles and dropping bombs inside a radius. Server only. start() params (number,
## [min, max] or Vector2): radius, seconds, interval, damage, blast_radius, spread, planes, speed, pass_gap,
## missiles (0-1 share), missile_speed, bomb_gravity, survivor_scale, max_live (0 is unlimited).

const ZzSkyField := preload("zz_sky_field.gd")

const KIND := &"danger_close"

var field: ZzSkyField = null

var _runs: Dictionary = {}  # perf-lint: allow all runs only while a box airstrike is live, a few shots a second
var _next_id := 1


func _init(sky: ZzSkyField) -> void:
	field = sky


## Begins a strike about [param center]; returns the id [method stop] takes.
func start(center: Vector3, params: Dictionary, owner: int = 0) -> int:  # perf-lint: allow all runs only while a box airstrike is live, a few shots a second
	var id := _next_id
	_next_id += 1
	var now: float = field.game.now()
	var radius := field.draw(ZzSkyField.span(params, "radius", 6.0, 6.0))
	var run := {"center": center, "owner": owner, "radius": radius, "params": params, "planes": [], "falling": [],  # perf-lint: allow all runs only while a box airstrike is live, a few shots a second
		"until": now + field.draw(ZzSkyField.span(params, "seconds", 20.0, 40.0)), "next": now + 1.0}
	_runs[id] = run

	for i in maxi(1, roundi(field.draw(ZzSkyField.span(params, "planes", 1.0, 3.0)))):
		(run["planes"] as Array).append({"start": now + 0.8 * i, "seconds": 0.0, "from": Vector3.ZERO, "to": Vector3.ZERO})  # perf-lint: allow all runs only while a box airstrike is live, a few shots a second

	return id


## No more ordnance from [param id]; what is already falling still lands.
func stop(id: int) -> void:
	if _runs.has(id):
		_runs[id]["until"] = 0.0


func clear() -> void:
	_runs.clear()
