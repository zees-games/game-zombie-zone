extends RefCounted

## Rocks of many sizes fall inside a radius for a while: a small one hurts whoever it lands by, a big one
## brings them down, the downed keep taking it, and a big one leaves fire. Server only.
##
## start() params (each a number, [min, max] or Vector2): radius, seconds, interval, count (per interval),
## size, damage, down_size (size that downs), reach (harm radius per metre of size), down_scale (damage to
## the downed), zombie_scale, fire_size, fire_radius (per metre of size), fire_seconds, burn_dps,
## fall_speed, drift (sideways start offset), max_live (0 is unlimited).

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


func tick(_delta: float) -> void:
	if _runs.is_empty():
		return

	var now: float = field.game.now()

	for id: int in _runs.keys():  # perf-lint: allow all a shower or two at once
		var run: Dictionary = _runs[id]  # perf-lint: allow all runs only while a meteor box is live, a few rocks a second
		var live: bool = now < float(run["until"])

		if live and now >= float(run["next"]):
			var params: Dictionary = run["params"]  # perf-lint: allow all runs only while a meteor box is live, a few rocks a second
			run["next"] = now + maxf(0.05, field.draw(ZzSkyField.span(params, "interval", 0.6, 2.0)))

			for i in maxi(1, roundi(field.draw(ZzSkyField.span(params, "count", 1.0, 3.0)))):
				_drop(run, now)

		var falling: Array = run["falling"]  # perf-lint: allow all runs only while a meteor box is live, a few rocks a second

		for i in range(falling.size() - 1, -1, -1):
			if now >= float(falling[i]["at_time"]):
				_impact(run, falling[i])
				falling.remove_at(i)

		if not live and falling.is_empty():
			var _gone := _runs.erase(id)


func _drop(run: Dictionary, now: float) -> void:  # perf-lint: allow all runs only while a meteor box is live, a few rocks a second
	var params: Dictionary = run["params"]  # perf-lint: allow all runs only while a meteor box is live, a few rocks a second
	var limit := roundi(field.draw(ZzSkyField.span(params, "max_live", 0.0, 0.0)))

	if limit > 0 and (run["falling"] as Array).size() >= limit:
		return

	var at := field.ground(field.around(run["center"], float(run["radius"])))
	var size := field.draw(ZzSkyField.span(params, "size", 0.3, 1.8))
	var from := field.around(at, field.draw(ZzSkyField.span(params, "drift", 4.0, 14.0)))
	from.y = maxf(field.altitude(), at.y + 8.0)
	var seconds := maxf(0.3, from.distance_to(at) / maxf(2.0, field.draw(ZzSkyField.span(params, "fall_speed", 18.0, 30.0))))
	(run["falling"] as Array).append({"at": at, "at_time": now + seconds, "size": size})  # perf-lint: allow all runs only while a meteor box is live, a few rocks a second
	field.send(ZzSkyField.METEOR, from, at, seconds, size)


func _impact(run: Dictionary, rock: Dictionary) -> void:  # perf-lint: allow all runs only while a meteor box is live, a few rocks a second
	var params: Dictionary = run["params"]  # perf-lint: allow all runs only while a meteor box is live, a few rocks a second
	var game: Node = field.game
	var at: Vector3 = rock["at"]
	var size := float(rock["size"])
	var owner := int(run["owner"])
	var sizes := ZzSkyField.span(params, "size", 0.3, 1.8)
	var weight := clampf(size / maxf(0.01, sizes.y), 0.25, 1.0)
	var reach := 0.5 + size * field.draw(ZzSkyField.span(params, "reach", 2.2, 2.2))
	var damage := field.draw(ZzSkyField.span(params, "damage", 20.0, 90.0)) * weight
	var down_size := field.draw(ZzSkyField.span(params, "down_size", 1.2, 1.2))

	# Zombies and the blast everyone sees; survivors are handled below, by size.
	game.explode(at + Vector3.UP * 0.3, reach, damage * field.draw(ZzSkyField.span(params, "zombie_scale", 3.0, 3.0)), owner, KIND, 0.0)

	for player in game.survivors_within(at, reach, 2.5):
		var distance: float = player.feet().distance_to(at)
		var closeness := lerpf(0.35, 1.0, 1.0 - clampf(distance / reach, 0.0, 1.0))

		if player.is_down():
			game.hazard_damage(player, damage * closeness * field.draw(ZzSkyField.span(params, "down_scale", 0.5, 0.5)), owner, KIND)
		elif size >= down_size and distance <= reach * 0.6:
			game.hazard_damage(player, player.health.health + 1.0, owner, KIND)
		else:
			game.hazard_damage(player, damage * closeness, owner, KIND)
			game.knock_survivor(player.player_id, at, 0.0, owner)

	if size >= field.draw(ZzSkyField.span(params, "fire_size", 1.1, 1.1)) and game.hazards != null:
		game.hazards.add(FIRE, at, size * field.draw(ZzSkyField.span(params, "fire_radius", 1.6, 1.6)),
			field.draw(ZzSkyField.span(params, "fire_seconds", 5.0, 12.0)),
			field.draw(ZzSkyField.span(params, "burn_dps", 4.0, 9.0)), owner)
