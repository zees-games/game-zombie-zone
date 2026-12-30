extends RefCounted

## The questions a tick asks about the whole team, in gs-sim's `GSSimZzAround` and `GSSimWaterBoxes`:
## who stands in a puddle or on a projectile's path, and how deep the water is.

const ZzPlayer := preload("zz_player.gd")
const AfterMove := preload("zz_after_move_lane.gd")

const AROUND := &"GSSimZzAround"
const WATER := &"GSSimWaterBoxes"

## Native questions asked, and tables handed over for them.
var calls := 0
var loads := 0

var _around: Object = ClassDB.instantiate(AROUND)
var _water: Object = ClassDB.instantiate(WATER)
var _after := AfterMove.new()

var _boxes: Array[AABB] = []
var _box_count := -1


# Puddles and projectiles

## [method ZzGame.survivors_within] over [param survivors].
# native-twin: GSSimZzAround.within
func within(survivors: Array[ZzPlayer], at: Vector3, radius: float, vertical: float) -> Array[ZzPlayer]:
	var out: Array[ZzPlayer] = []  # perf-lint: allow alloc the answer, the caller keeps it
	calls += 1
	out.assign(_around.call(&"within", survivors, at, radius, vertical))  # perf-lint: allow dynamic_call a native class reached by name
	return out


## [method ZzGame.survivor_near_segment] over [param survivors].
# native-twin: GSSimZzAround.near_segment
func near_segment(survivors: Array[ZzPlayer], from: Vector3, to: Vector3, radius: float) -> StringName:
	calls += 1
	return _around.call(&"near_segment", survivors, from, to, radius)  # perf-lint: allow dynamic_call a native class reached by name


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
	return "native team: %d questions, %d water tables" % [calls, loads]
