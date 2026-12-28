extends RefCounted

## The questions a tick asks about the whole team, in gs-sim's `GSSimSurvivors` and `GSSimWaterBoxes`:
## who stands in a puddle or on a projectile's path, how deep the water is, what a sentry aims at.

const ZzPlayer := preload("zz_player.gd")
const AfterMove := preload("zz_after_move_lane.gd")

const NATIVE := &"GSSimSurvivors"
const WATER := &"GSSimWaterBoxes"
## The row flag of `GSSimSurvivors.load`.
const ALIVE := 1

## Native questions asked, and tables handed over for them.
var calls := 0
var loads := 0

## The team as the puddles and projectiles meet it.
var _team: Object = ClassDB.instantiate(NATIVE)
var _water: Object = ClassDB.instantiate(WATER)
var _after := AfterMove.new()

## What the rows are between two windows.
const NOBODY: Array[ZzPlayer] = []

var _open := false
var _rows: Array[ZzPlayer] = []
## [member ZzPlayer.all_warps] when [member _rows] was read; -1 asks for a new read.
var _warps := -1

var _boxes: Array[AABB] = []
var _box_count := -1


# Puddles and projectiles

## From here to [method close] nobody walks, so one read of the team answers every puddle and projectile.
func open() -> void:
	_open = true
	_warps = -1


func close() -> void:
	_open = false
	_rows = NOBODY


## Reads the rows [param survivors] (`() -> Array[ZzPlayer]`) gives: at every question outside the window, and inside it
## at the first one and again once somebody was placed somewhere.
func _read(survivors: Callable) -> void:
	if _open and _warps == ZzPlayer.all_warps:
		return
	_rows = survivors.call()  # perf-lint: allow dynamic_call once a tick, not per puddle
	_warps = ZzPlayer.all_warps
	var feet := PackedVector3Array()
	var flags := PackedByteArray()
	feet.resize(_rows.size())
	flags.resize(_rows.size())
	# Everybody counts as alive here: who died since is asked of the survivor on a match.
	flags.fill(ALIVE)
	for i in _rows.size():
		feet[i] = _rows[i].feet()
	loads += 1
	_team.call(&"load", feet, flags)  # perf-lint: allow dynamic_call a native class reached by name, once a tick


## [method ZzGame.survivors_within] over [param survivors].
func within(survivors: Callable, at: Vector3, radius: float, vertical: float) -> Array[ZzPlayer]:
	var out: Array[ZzPlayer] = []  # perf-lint: allow alloc the answer, the caller keeps it
	_read(survivors)
	calls += 1
	var rows: PackedInt32Array = _team.call(&"within", at, radius, vertical)  # perf-lint: allow dynamic_call once a puddle
	for row in rows:
		if _rows[row].is_alive() and not _rows[row].watching:
			out.append(_rows[row])
	return out


## [method ZzGame.survivor_near_segment] over [param survivors].
func near_segment(survivors: Callable, from: Vector3, to: Vector3, radius: float) -> StringName:
	_read(survivors)
	calls += 1
	var rows: PackedInt32Array = _team.call(&"near_segment", from, to, radius)  # perf-lint: allow dynamic_call once a projectile
	for row in rows:
		if _rows[row].is_alive() and not _rows[row].watching:
			return _rows[row].player_id
	return &""


# Sentries

## The indices of [param at] from [param least] to [param most] away from [param from], nearest first.
func nearest_first(at: PackedVector3Array, from: Vector3, least: float, most: float) -> PackedInt32Array:
	calls += 1
	return _team.call(&"nearest_first", at, from, least, most)  # perf-lint: allow dynamic_call once a sentry


# Water

## The native water holding [param boxes], or null when it is dry.
func water_for(boxes: Array[AABB]) -> Object:
	if boxes.is_empty():
		return null
	if not is_same(_boxes, boxes) or _box_count != boxes.size():
		reload_water(boxes)
	return _water


## Points the water questions of every survivor of [param players] at the native copy.
func share_water(players: Dictionary) -> void:  # perf-lint: allow untyped_array the game's own table, on a change only
	for id: StringName in players:
		give_water(players[id])


## The same for one survivor just added, and the volumes near it after a move.
# hot-script: runs when a survivor joins or the water changes, not per tick
func give_water(player: ZzPlayer) -> void:
	player.water_native = water_for(player.water)
	player.after_move = null
	if AfterMove.fits(player, player.swim, player.ladder):
		_after.use_water(player.water)
		player.after_move = _after


## Reads [param boxes] again: a map built anew refills the list it had.
# hot-script: once a map load or water change
func reload_water(boxes: Array[AABB]) -> void:
	_boxes = boxes
	_box_count = boxes.size()
	_after.forget()
	loads += 1
	_water.call(&"load", boxes)  # perf-lint: allow dynamic_call a native class reached by name, once a map


## One line for a probe: what the lane did.
func describe() -> String:
	return "native team: %d questions over %d tables" % [calls, loads]
