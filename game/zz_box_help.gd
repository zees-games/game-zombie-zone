extends "zz_box_effect.gd"

## Help: each survivor it lands on goes up one tier, and dead bodies within its radius get up.
##
## Down: stood up with `params.boost` borrowed health. Then, up: on the last life, one down is given
## back with `boost` health; under `params.tier` percent, healed to it; with a down spent, one is
## given back with `boost`; otherwise healed to full.

const ZzPlayer := preload("zz_player.gd")


func on_start(boxes, fx: Dictionary, _ctx: Dictionary) -> void:  # perf-lint: allow all box framework is untyped; box event
	var game = boxes.game  # perf-lint: allow all box framework is untyped; box event
	var box := StringName(str(fx["box"]))  # perf-lint: allow all box framework is untyped; box event
	var player = game.player_by_id(StringName(str(fx["who"])))  # perf-lint: allow all box framework is untyped; box event

	if player != null:
		_lift(boxes, box, player)

	var at: Vector3 = fx["at"]
	var reach: float = fx["radius"]

	for body in game.survivors():
		if body.life == ZzPlayer.Life.DEAD and body.died_at >= 0.0 and body.feet().distance_to(at) <= reach:
			_raise(boxes, box, body)


func _lift(boxes, box: StringName, player) -> void:  # perf-lint: allow all a box event, not per tick
	var boost: float = boxes.number(box, "boost", 20.0, 50.0)

	if player.is_down():
		boxes.game.stand_up(player)
		var _temp: float = player.grant_temp(boost)
		if player.on_last_life():
			player.incaps = maxi(player.incaps - 1, 0)
		return

	if not player.is_up():
		return

	var tier: float = player.health.max_health * boxes.number(box, "tier", 50.0) / 100.0

	if player.on_last_life():
		player.incaps = maxi(player.incaps - 1, 0)
		var _last: float = player.heal_real(boost)
	elif player.real_health() < tier:
		var _half: float = player.heal_real(tier - player.real_health())
	elif player.incaps > 0:
		player.incaps -= 1
		var _down: float = player.heal_real(boost)
	else:
		var _full: float = player.heal_real(player.health.max_health)


## A dead body back where it lies, one down from dead again, as a defib leaves it.
func _raise(boxes, box: StringName, body) -> void:  # perf-lint: allow all a box event, not per tick
	var game = boxes.game  # perf-lint: allow all box framework is untyped; box event
	body.life = ZzPlayer.Life.UP
	body.watching = false
	body.incaps = maxi(game.config.max_incaps - 1, 0)
	body.died_at = -1.0
	body.respawn_at = -1.0
	body.temp_health = 0.0
	body.health.max_health = game.class_health(body)
	body.health.revive(0.01)
	var _health: float = body.heal_real(maxf(boxes.number(box, "boost", 20.0, 50.0) - body.health.health, 0.0))
	body.fit_hitboxes()
	game._equip(body, false)

	if game.spectate != null:
		game.spectate.on_spawned(body.player_id)

	game.player_rescued.emit(body.player_id)
	game.notice.emit("%s got back up." % body.display_name)  # perf-lint: allow all box framework is untyped; box event
