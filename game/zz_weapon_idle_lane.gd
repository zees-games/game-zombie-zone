extends RefCounted

## The server's idle weapon ticks taken off [method ZzGame._advance_weapons]: the loop only names the players whose
## weapon is idle, and one call of gs-sim's `GSSimRigIdle` after it reads their postures and steps their rigs.

const ZzPlayer := preload("zz_player.gd")

var _native: RefCounted = GSNativeHooks.make(&"GSSimRigIdle", "idle weapons take the full weapon tick")
# perf-lint: allow untyped_array gs-sim takes a plain Array
var _players: Array = []
# perf-lint: allow untyped_array gs-sim takes a plain Array
var _commands: Array = []
## Idle ticks this lane took since start, and how many of them gs-sim stepped (read by the parity suite).
var taken := 0
var joined := 0


## Starts a tick's lane.
func begin() -> void:
	_players.clear()
	_commands.clear()


## Takes [param player]'s tick when [param command] leaves its weapon idle: true means done (an idle tick has no
## shots or spawns), false means the caller runs [method ZeeWeaponRig.simulate_tick].
func took(player: ZzPlayer, command: GSWeaponCommand) -> bool:
	if _native == null or not player.weapons.would_idle(command):
		return false
	_players.append(player)
	_commands.append(command)
	return true


## Steps the idle weapons of [param tick]; a rig that overrides part of the tick is ticked by its own script.
func finish(tick: int) -> void:
	if _players.is_empty():
		return
	taken += _players.size()
	joined += _native.call(&"run_players", _players, _commands, tick, GSWeaponBehaviour.idle_gate != 0)  # perf-lint: allow dynamic_call a native class reached by name, once a tick
	begin()
