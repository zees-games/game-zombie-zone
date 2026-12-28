extends "res://addons/gs_player_controller/fp/nodes/gs_fps_roster_rows.gd"

## The survivors' tick: motor, water, hands and playtime of every one, in roster order, in one native call
## (GSSimZzRoster). A function a mod declares again on [ZzGame] or [ZzPlayer] is still called for each survivor.

const ZzNetCommand := preload("net/zz_net_command.gd")


func _init() -> void:
	_loop = preload("zz_native.gd").create(&"GSSimZzRoster")
	if _loop != null:
		_loop.call(&"setup", ZzNetCommand.BUTTON_FIRE)


## One tick of everybody in [param game]; [param bodies_only] moves them and does nothing else.
func step(game: Object, tick_number: int, delta: float, bodies_only: bool) -> void:
	if _loop == null:
		return
	if _loop.call(&"stale", game.players):
		_seat(game.players)
	var turns: PackedFloat64Array = PackedFloat64Array() if bodies_only else game.motor_turns_now(delta)
	_loop.call(&"open", game, turns, tick_number, delta, bodies_only)
	if not bodies_only and delta > 0.0 and game.config.motor_batch and ready():
		var _told := tick(tick_number, delta)
	else:
		_loop.call(&"plain")


## Somebody joined, left or got another controller.
func _seat(players: Dictionary) -> void:
	var controllers: Array[GSFpsController] = []
	var nodes: Array[Node3D] = []
	for id: Variant in players:
		controllers.append(players[id].controller)
		nodes.append(players[id])
	set_rows(controllers, nodes)


func hands_of(game: Object, player: Object, tick_number: int, delta: float) -> void:
	if _loop != null:
		_loop.call(&"hands_of", game, player, tick_number, delta)


func water_of(game: Object, player: Object, tick_number: int, delta: float) -> void:
	if _loop != null:
		_loop.call(&"water_of", game, player, tick_number, delta)


func carry_of(game: Object, player: Object, tick_number: int) -> void:
	if _loop != null:
		_loop.call(&"carry_of", game, player, tick_number)


func use_valid(game: Object, player: Object, tick_number: int) -> bool:
	return _loop != null and bool(_loop.call(&"use_valid", game, player, tick_number))
