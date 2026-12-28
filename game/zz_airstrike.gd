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


## Finds what has landed (and the planes whose pass is over).
var _timers: RefCounted = preload("zz_native.gd").create(&"GSSimDeadlines")


func tick(_delta: float) -> void:
	if _runs.is_empty():
		return

	var now: float = field.game.now()

	for id: int in _runs.keys():  # perf-lint: allow all a strike or two at once
		var run: Dictionary = _runs[id]  # perf-lint: allow all runs only while a box airstrike is live, a few shots a second
		var live: bool = now < float(run["until"])

		if live:
			_fly(run, now)

			if now >= float(run["next"]):
				run["next"] = now + maxf(0.05, field.draw(ZzSkyField.span(run["params"], "interval", 0.3, 1.2)))
				_release(run, now)

		var falling: Array = run["falling"]  # perf-lint: allow all runs only while a box airstrike is live, a few shots a second

		var due: PackedInt32Array = _timers.call(&"rows_due", falling, "at_time", "", now)  # perf-lint: allow dynamic_call a native class reached by name
		for k in range(due.size() - 1, -1, -1):
			_impact(run, falling[due[k]])
			falling.remove_at(due[k])

		if not live and falling.is_empty():
			var _gone := _runs.erase(id)


## Sends every plane that has finished its pass on another one.
func _fly(run: Dictionary, now: float) -> void:  # perf-lint: allow all runs only while a box airstrike is live, a few shots a second
	var planes: Array = run["planes"]  # perf-lint: allow all runs only while a box airstrike is live, a few shots a second
	for at: int in _timers.call(&"rows_due", planes, "start", "seconds", now):  # perf-lint: allow dynamic_call a native class reached by name
		var plane: Dictionary = planes[at]  # perf-lint: allow all runs only while a box airstrike is live, a few shots a second

		var params: Dictionary = run["params"]  # perf-lint: allow all runs only while a box airstrike is live, a few shots a second
		var over := field.around(run["center"], float(run["radius"]))
		var heading := field.rng.randf() * TAU
		var dir := Vector3(cos(heading), 0.0, sin(heading))
		var sky := field.extent()
		var half := clampf(maxf(sky.size.x, sky.size.z) * 0.5, float(run["radius"]) + 25.0, 140.0)
		var height := field.altitude() + field.rng.randf_range(0.0, 2.0)  # never under the picked floor (10 m at least)
		var mid := Vector3(over.x, height, over.z)
		var from := field.run_end(mid, mid - dir * half)
		var to := field.run_end(mid, mid + dir * half)
		var seconds := from.distance_to(to) / maxf(5.0, field.draw(ZzSkyField.span(params, "speed", 40.0, 70.0)))
		plane["from"] = from
		plane["to"] = to
		plane["start"] = now
		plane["seconds"] = seconds + field.draw(ZzSkyField.span(params, "pass_gap", 0.5, 2.0))
		plane["flight"] = seconds
		field.send(ZzSkyField.PLANE, from, to, seconds, 1.0)


## One missile or bomb from one of the planes in the air.
func _release(run: Dictionary, now: float) -> void:  # perf-lint: allow all runs only while a box airstrike is live, a few shots a second
	var flying: Array = run["planes"].filter(func(p: Dictionary) -> bool:  # perf-lint: allow all once per release
		return p.has("flight") and now - float(p["start"]) < float(p["flight"]))
	var params: Dictionary = run["params"]  # perf-lint: allow all runs only while a box airstrike is live, a few shots a second
	var limit := roundi(field.draw(ZzSkyField.span(params, "max_live", 0.0, 0.0)))

	if flying.is_empty() or (limit > 0 and (run["falling"] as Array).size() >= limit):
		return

	var plane: Dictionary = flying[field.rng.randi_range(0, flying.size() - 1)]  # perf-lint: allow all runs only while a box airstrike is live, a few shots a second
	var from: Vector3 = (plane["from"] as Vector3).lerp(plane["to"], (now - float(plane["start"])) / float(plane["flight"]))
	var scatter := minf(field.draw(ZzSkyField.span(params, "spread", 4.0, 18.0)), float(run["radius"]))
	var at := field.ground(field.around(run["center"], scatter))
	var missile := field.rng.randf() < field.draw(ZzSkyField.span(params, "missiles", 0.6, 0.6))
	var seconds := 0.0

	if missile:
		seconds = from.distance_to(at) / maxf(10.0, field.draw(ZzSkyField.span(params, "missile_speed", 90.0, 130.0)))
	else:
		seconds = sqrt(2.0 * maxf(1.0, from.y - at.y) / maxf(1.0, field.draw(ZzSkyField.span(params, "bomb_gravity", 18.0, 18.0))))

	seconds = maxf(seconds, 0.25)
	(run["falling"] as Array).append({"at": at, "at_time": now + seconds, "missile": missile})  # perf-lint: allow all runs only while a box airstrike is live, a few shots a second
	field.send(ZzSkyField.MISSILE if missile else ZzSkyField.BOMB, from, at, seconds, 0.6 if missile else 1.0)


func _impact(run: Dictionary, piece: Dictionary) -> void:  # perf-lint: allow all runs only while a box airstrike is live, a few shots a second
	var params: Dictionary = run["params"]  # perf-lint: allow all runs only while a box airstrike is live, a few shots a second
	var scale := 0.6 if bool(piece["missile"]) else 1.0
	field.game.explode((piece["at"] as Vector3) + Vector3.UP * 0.3,
		field.draw(ZzSkyField.span(params, "blast_radius", 2.0, 5.0)) * scale,
		field.draw(ZzSkyField.span(params, "damage", 30.0, 90.0)) * scale,
		int(run["owner"]), KIND, field.draw(ZzSkyField.span(params, "survivor_scale", 1.0, 1.0)))
