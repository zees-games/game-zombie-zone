extends RefCounted

## The server's idle weapon ticks taken off [method ZzGame._advance_weapons]: each idle rig's
## posture is written as gs-weapon's row straight from the controller state (no motion Dictionary, no has_method) and
## every rig is stepped by one call of gs-sim's `GSSimRigIdle` after the loop.

const ZzPlayer := preload("zz_player.gd")

## gs-weapon's posture row (9 floats) and the still flag at [code][9][/code].
const ROW := 10

var _native: RefCounted = GSNativeHooks.make(&"GSSimRigIdle", "idle weapons are stepped one by one")
var _rows := PackedFloat64Array()
var _one := PackedFloat64Array()
var _rigs: Array[ZeeWeaponRig] = []
var _commands: Array[GSWeaponCommand] = []
var _ticks := PackedInt64Array()
var _cooling := PackedByteArray()
## Idle ticks this lane took since start, and how many of them gs-sim stepped (read by the parity suite).
var taken := 0
var joined := 0


func _init() -> void:
	_one.resize(ROW - 1)


## Starts a tick's lane.
func begin() -> void:
	_rigs.clear()
	_commands.clear()
	_ticks.clear()
	_cooling.clear()


## Takes [param player]'s tick when [param command] leaves its weapon idle: true means done (an idle tick has no
## shots or spawns), false means the caller runs [method ZeeWeaponRig.simulate_tick].
func took(player: ZzPlayer, command: GSWeaponCommand, tick: int) -> bool:
	var rig := player.weapons
	if not rig.would_idle(command):
		return false
	var at := _rigs.size() * ROW
	if _rows.size() < at + ROW:
		_rows.resize(at + ROW)
	posture_into(player, _rows, at, tick)
	taken += 1
	_rigs.append(rig)
	_commands.append(command)
	_ticks.append(tick)
	_cooling.append(0)
	return true


## Steps the tick's rigs; one gs-sim left untouched (a script override in its rig or arsenal) ticks itself.
func finish() -> void:
	if _rigs.is_empty():
		return
	var outs: Array = []  # perf-lint: allow untyped_array gs-sim's outcome per rig, null for one it left untouched
	if _native != null:
		outs = _native.call(&"run", _rigs, _commands, _ticks, _cooling, _rows, ROW, GSWeaponBehaviour.idle_gate != 0)  # perf-lint: allow dynamic_call a native class reached by name, once a tick
	for k in _rigs.size():
		if k < outs.size() and outs[k] != null:
			joined += 1
			continue
		var at := k * ROW
		for i in ROW - 1:
			_one[i] = _rows[at + i]
		var _idle := _rigs[k].simulate_idle_row(_commands[k], _ticks[k], _one, _rows[at + ROW - 1] > 0.5)
	begin()


## What [method GSWeaponPlayerBridge.posture_for] makes of [param player] (from [method GSFpsController.motion]) as
## gs-weapon's row, then [method ZzPlayer.weapon_still], into [param into] at [param at].
static func posture_into(player: ZzPlayer, into: PackedFloat64Array, at: int, tick: int) -> void:
	var c := player.controller
	var s: GSFpsState = c.state if c != null else null
	into[at] = Vector2(s.velocity.x, s.velocity.z).length() if s != null else 0.0
	into[at + 1] = 1.0 if s != null and s.mode != GSFpsState.Mode.GROUND else 0.0
	into[at + 2] = 1.0 if s != null and s.crouch_fraction > 0.5 else 0.0
	into[at + 3] = 0.0
	into[at + 4] = 1.0 if s != null and s.is_sliding() else 0.0
	into[at + 5] = 1.0 if s != null and s.sprinting else 0.0
	into[at + 6] = 0.0
	into[at + 7] = tick
	into[at + 8] = -1.0
	into[at + 9] = 1.0 if player.weapon_still() else 0.0
