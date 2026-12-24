extends RefCounted

## Which of a map's push, gravity, ladder and water volumes a survivor is near after a move, in one call of gs-sim's
## `GSSimVolumes.near_bits` (`zz_native_team`), so `ZzPlayer._on_simulated` asks the exact rules of those only. The
## script rules still give every answer; without the library a player has no lane and asks them all.

const NATIVE := &"GSSimVolumes"
## What [method near] says is near.
const FORCES := 1
const LADDERS := 2
const WATER := 4
const ALL := 7
## Room past every box, in metres: more than float rounding.
const PAD := 0.1
## No survivor's eyes are higher, whatever its class stands.
const MIN_HEIGHT := 1.9
## A script that says one of these itself is asked every tick.
const PLAYER_HOOKS: PackedStringArray = ["_volume_forces", "level_at", "eye_position"]
const MECHANICS_HOOKS: PackedStringArray = ["push_at", "gravity_at", "_touches_player", "ladder_boxes", "volume_toggles"]

var _set: Object = null
var _water: Array[AABB] = []
var _water_count := 0
## What the boxes were read from; -1 asks for a new read.
var _mechanics_id := -1
var _toggles: Array[Dictionary] = []
var _toggle_count := 0
var _ladder_count := 0
var _scripted := false


func _init() -> void:
	if available():
		_set = ClassDB.instantiate(NATIVE)


## Whether the library is loaded and has the call (the web keeps the script).
# hot-script: runs once per map or player, not per tick
static func available() -> bool:
	return ClassDB.class_exists(NATIVE) and ClassDB.class_has_method(NATIVE, &"near_bits")


## Whether [param player] runs the stock rules this lane may skip.
# hot-script: runs once per map or player, not per tick
static func fits(player: Node, swim: GSFpsSwimMode, ladder: GSFpsLadderMode) -> bool:
	if swim.get_script() != GSFpsSwimMode or ladder.get_script() != GSFpsLadderMode:
		return false
	return not GSNativeHooks.overridden(player, load("res://game/zz_player.gd"), PLAYER_HOOKS, "map volumes after a move")


## Reads the map's water [param boxes], when they are not the ones it has.
# hot-script: runs once per map or player, not per tick
func use_water(boxes: Array[AABB]) -> void:
	if is_same(_water, boxes) and _water_count == boxes.size():
		return
	_water = boxes
	_water_count = boxes.size()
	_mechanics_id = -1


## Reads every box again at the next question: a map built anew refills the lists it had.
# hot-script: only marks the lane, once per map
func forget() -> void:
	_mechanics_id = -1


## The kinds of volume near a body with its feet at [param at], of [param mechanics] (null: none) and [param ladders].
# native-twin: GSSimVolumes.near_bits
func near(mechanics: Object, at: Vector3, t: GSFpsTunables, swim: GSFpsSwimMode, ladder: GSFpsLadderMode) -> int:
	var id := mechanics.get_instance_id() if mechanics != null else 0
	if id != _mechanics_id or ladder.volumes.size() != _ladder_count or _toggles.size() != _toggle_count:
		_read(mechanics, id, ladder.volumes)
	if _scripted:
		return ALL
	var side := t.radius + ladder.reach + PAD
	var up := maxf(maxf(t.stand_height, swim.waist), MIN_HEIGHT) + PAD
	return _set.call(&"near_bits", at, Vector3(side, up, side), Vector3(side, PAD, side))  # perf-lint: allow dynamic_call a native class reached by name, one call for every box


# hot-script: runs once per map or player, not per tick
func _read(mechanics: Object, id: int, ladders: Array[AABB]) -> void:
	_mechanics_id = id
	_ladder_count = ladders.size()
	_toggles = []  # perf-lint: allow alloc once per map
	_scripted = false
	_set.call(&"clear")  # perf-lint: allow dynamic_call once per map
	if mechanics != null:
		_scripted = not mechanics.has_method(&"volume_toggles")  # perf-lint: allow dynamic_call once per map
		_scripted = _scripted or GSNativeHooks.overridden(mechanics, load("res://game/zz_mechanics.gd"), MECHANICS_HOOKS, "map volumes after a move")
		if not _scripted:
			_toggles = mechanics.call(&"volume_toggles")  # perf-lint: allow dynamic_call once per map
	_toggle_count = _toggles.size()
	for t in _toggles:
		if str(t["kind"]) in ["push", "gravity"]:  # perf-lint: allow string_build once per map
			_set.call(&"add_masked", t["bounds"], FORCES)  # perf-lint: allow dynamic_call once per map
	for box in ladders:
		_set.call(&"add_masked", box, LADDERS)  # perf-lint: allow dynamic_call once per map
	for box in _water:
		_set.call(&"add_masked", box, WATER)  # perf-lint: allow dynamic_call once per map
