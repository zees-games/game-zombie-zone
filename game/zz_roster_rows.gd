extends "res://addons/gs_player_controller/fp/nodes/gs_fps_roster_rows.gd"

## The survivors' tick: motor, water, hands and playtime of every one, in roster order, in one native call
## (GSSimZzRoster). A function a mod declares again on [ZzGame] or [ZzPlayer] is still called for each survivor.

const ZzNetCommand := preload("net/zz_net_command.gd")


func _init() -> void:
	_loop = preload("zz_native.gd").create(&"GSSimZzRoster")
	if _loop != null:
		_loop.call(&"setup", ZzNetCommand.BUTTON_FIRE)


## One tick of everybody in [param game]; [param bodies_only] moves them and does nothing else.
# native-twin: GSSimZzRoster.open
func step(game: Object, tick_number: int, delta: float, bodies_only: bool) -> void:
	if _loop == null:
		return
	if _loop.call(&"stale", game.players):  # perf-lint: allow dynamic_call a native class reached by name
		_bind_seats(game.players)
	var turns: PackedFloat64Array = PackedFloat64Array() if bodies_only else game.motor_turns_now(delta)
	_loop.call(&"open", game, turns, tick_number, delta, bodies_only)  # perf-lint: allow dynamic_call a native class reached by name
	if not bodies_only and delta > 0.0 and game.config.motor_batch and ready():
		var _told := tick(tick_number, delta)
	else:
		_loop.call(&"plain")  # perf-lint: allow dynamic_call a native class reached by name


## Somebody joined, left or got another controller.
func _bind_seats(players: Dictionary) -> void:  # perf-lint: allow untyped_array the game's own table
	var controllers: Array[GSFpsController] = []  # perf-lint: allow untyped_array a roster change only
	var nodes: Array[Node3D] = []  # perf-lint: allow untyped_array a roster change only
	for id: Variant in players:
		controllers.append(players[id].controller)
		nodes.append(players[id])
	set_rows(controllers, nodes)


# native-twin: GSSimZzRoster.hands_of
func hands_of(game: Object, player: Object, tick_number: int, delta: float) -> void:
	if _loop != null:
		_loop.call(&"hands_of", game, player, tick_number, delta)  # perf-lint: allow dynamic_call a native class reached by name


# native-twin: GSSimZzRoster.water_of
func water_of(game: Object, player: Object, tick_number: int, delta: float) -> void:
	if _loop != null:
		_loop.call(&"water_of", game, player, tick_number, delta)  # perf-lint: allow dynamic_call a native class reached by name


# native-twin: GSSimZzRoster.carry_of
func carry_of(game: Object, player: Object, tick_number: int) -> void:
	if _loop != null:
		_loop.call(&"carry_of", game, player, tick_number)  # perf-lint: allow dynamic_call a native class reached by name


# native-twin: GSSimZzRoster.use_valid
func use_valid(game: Object, player: Object, tick_number: int) -> bool:
	return _loop != null and bool(_loop.call(&"use_valid", game, player, tick_number))  # perf-lint: allow dynamic_call a native class reached by name
