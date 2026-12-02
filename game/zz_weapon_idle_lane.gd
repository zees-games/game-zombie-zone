extends RefCounted

## The server's idle weapon ticks taken off [method ZzGame._advance_weapons] (`zz_native_weapon_idle`): each idle rig's
## posture is written as gs-weapon's row straight from the controller state (no motion Dictionary, no has_method) and
## joined to gs-sim's `GSSimWeaponIdleBatch`, run once after the loop. Without the library the plain tick stays.

const ZzPlayer := preload("zz_player.gd")

## gs-weapon's posture row (9 floats) and the still flag at [code][9][/code].
const ROW := 10
const BATCH := &"GSSimWeaponIdleBatch"

var _native: Object = ClassDB.instantiate(BATCH) if ClassDB.class_exists(BATCH) else null
var _entries: Array = []  # perf-lint: allow untyped_array gs-weapon's flat batch entries (rig, state, behaviour, k, rest_ok) for gs-sim
var _rows := PackedFloat64Array()
var _one := PackedFloat64Array()
var _rigs: Array[ZeeWeaponRig] = []
var _on := false
## Idle ticks this lane took since start, and how many of them joined the batch (read by the parity suite).
var taken := 0
var joined := 0


func _init() -> void:
	_one.resize(ROW - 1)


## Whether the lane can run here: the library is loaded (the web keeps the plain tick).
func available() -> bool:
	return _native != null


## Starts a tick's lane; [param on] is [member ZzConfig.native_weapon_idle].
func begin(on: bool) -> void:
	_on = on and _native != null
	_entries.clear()
	_rigs.clear()


## Takes [param player]'s tick when [param command] leaves its weapon idle: true means done (an idle tick has no
## shots or spawns), false means the caller runs [method ZeeWeaponRig.simulate_tick].
func took(player: ZzPlayer, command: GSWeaponCommand, tick: int) -> bool:
	if not _on:
		return false
	var rig := player.weapons
	if not rig.would_idle(command):
		return false
	var k := _rigs.size()
	var at := k * ROW
	if _rows.size() < at + ROW:
		_rows.resize(at + ROW)
	posture_into(player, _rows, at, tick)
	taken += 1
	if rig.idle_batch(command, tick, _entries, k) != null:
		_rigs.append(rig)
		joined += 1
		return true
	for i in ROW - 1:
		_one[i] = _rows[at + i]
	var _idle := rig.simulate_idle_row(command, tick, _one, _rows[at + ROW - 1] > 0.5)
	return true


## Runs the tick's batch; an entry the batch declined takes the script step.
func finish() -> void:
	if _rigs.is_empty():
		return
	var declined: PackedInt32Array = _native.call(&"run", _entries, _rows, ROW)  # perf-lint: allow dynamic_call a native class reached by name, once a tick
	for i in declined:
		_rigs[i].idle_batch_declined()
	_rigs.clear()
	_entries.clear()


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
