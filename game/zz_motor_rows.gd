extends RefCounted

const ROSTER_WALK := "res://addons/gs_player_controller/fp/nodes/gs_fps_roster_walk.gd"

## The players' loop's motor batch (`zz_motor_batch`): each player's motor tick as one [GSFpsMotorBatch] row, one native call.
## A row runs at once, so players still move one after another in roster order and see each other where the loop left them
## (plain physics bodies: no hull world chains rows). examples/headless_native_motor holds a row to the script motor's bytes.

## gs-player-controller's roster walk (its API 79): the row with the tick's start, end and edges. Null on an older addon.
static var walk: RefCounted = null
static var _looked: bool = false

var batch: GSFpsMotorBatch = null
var _tick: int = -1
var _on: bool = false


## The batch for tick [param tick] (started once that tick), or null for the script motor: [param enabled] off, or no
## GameSpice Sim build here.
func at(tick: int, delta: float, enabled: bool) -> GSFpsMotorBatch:
	if tick != _tick or not _on:
		_tick = tick
		if batch == null and enabled:
			batch = GSFpsMotorBatch.new()
		_on = enabled and batch.start(delta)
	return batch if _on else null


## The controller's tick: [method GSFpsController.simulate_tick], or with [param rows] the same tick with the motor's part
## as one row of it (a row's own delta: gs-player-controller API 26).
static func tick(on: GSFpsController, tick_number: int, delta: float, rows: GSFpsMotorBatch) -> void:
	if rows == null:
		on.simulate_tick(tick_number, delta)
		return
	if not _looked:
		_looked = true
		if ResourceLoader.exists(ROSTER_WALK):
			walk = (load(ROSTER_WALK) as GDScript).new()
	if walk != null:
		var _walked: bool = walk.call(&"tick", on, tick_number, delta)  # perf-lint: allow dynamic_call an addon script older pins lack
		return
	if not on.begin_tick(tick_number, delta):
		return
	var row := rows.add(on.motor, on.state, on.current_command, delta)
	var _rested := rows.finish(row)
	on.end_tick(tick_number, delta)
