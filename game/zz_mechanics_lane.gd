extends RefCounted

## The map mechanics' box tests in gs-sim's `GSSimVolumes` (`zz_native_mechanics`): which trigger volumes, auto doors and
## hurt, push or teleport volumes have nobody near, so [ZzMechanics] runs its own exact test on the rest only, in its own
## order. A box counts as near on a tie, so a skipped one is one the script's test refuses. Without the library, or
## for a callable the game's own lane does not stand for (a mod's, a suite's), the script tests everything.

const NATIVE := &"GSSimVolumes"
## Past a box's faces a point still counts as near: more than float rounding, less than anything the exact test feels.
const PAD := 0.01
## A body's column about its feet, with room: [method ZzMechanics._hazard_step]'s is 0.05 to a side and 1.8 up.
const BELOW := Vector3(0.1, 2.5, 0.1)
const ABOVE := Vector3(0.1, 0.1, 0.1)
const DOOR_HOOKS: PackedStringArray = ["_occupied"]
const VolumeScript := preload("res://addons/gs_map/bsp/gs_map_volume.gd")

## Whether the game wants the lane now ([member ZzConfig.native_mechanics]); not set means yes.
var enabled_fn: Callable = Callable()
## The box test this lane may answer for with the survivors' points it reads, and what is left of it once no survivor is
## near the box: `(AABB) -> bool`.
var occupants_for: Callable = Callable()
var points_for: Callable = Callable()
var crowd_fn: Callable = Callable()
## The body list this lane may answer for, every body's feet in its order, and the rows of some of them.
var bodies_for: Callable = Callable()
var feet_fn: Callable = Callable()
var rows_fn: Callable = Callable()

## Native calls made, and the exact tests they saved: volumes, door boxes, bodies.
var calls := 0
var volumes_skipped := 0
var doors_skipped := 0
var bodies_skipped := 0

var _volumes: Object = null
var _doors: Object = null
var _hazards: Object = null
## Volumes no box stands for (a brush without corners, another script's volume): always tested.
var _always := PackedInt32Array()
var _script_doors := false
var _heights := PackedFloat32Array()


## Boxes a built map's [param volumes], [param movers] and [param toggles]; none of the boxes move after the build. A
## script of [param mechanics] that says itself whether a door is occupied is asked for every door.
func build(mechanics: Node3D, volumes: Array[Dictionary], movers: Array[Dictionary], toggles: Array[Dictionary], door_pad: float) -> void:
	if not available():
		return
	_script_doors = GSNativeHooks.overridden(mechanics, load("res://game/zz_mechanics.gd"), DOOR_HOOKS, "map doors")
	_volumes = ClassDB.instantiate(NATIVE)
	_doors = ClassDB.instantiate(NATIVE)
	_hazards = ClassDB.instantiate(NATIVE)
	_always.clear()
	for i in volumes.size():
		var vol: Object = volumes[i]["vol"]
		var box := AABB()
		if vol.get_script() == VolumeScript and vol.has_method(&"culls_columns") and vol.call(&"culls_columns"):
			box = vol.call(&"column_box")
		else:
			var _added := _always.append(i)
		_volumes.call(&"add_box", box.grow(PAD))
	for m in movers:
		_doors.call(&"add_box", (m["zone"] as AABB).grow(door_pad + PAD))
	for t in toggles:
		_hazards.call(&"add_box", (t["bounds"] as AABB).grow(PAD))


## Whether the lane can run here: the library is loaded and has the calls (the web keeps the script).
static func available() -> bool:
	return ClassDB.class_exists(NATIVE) and ClassDB.class_has_method(NATIVE, &"touched") and ClassDB.class_has_method(NATIVE, &"clear_of")


func _on() -> bool:
	return _volumes != null and (not enabled_fn.is_valid() or bool(enabled_fn.call()))  # perf-lint: allow dynamic_call once a pass, not per box


## One byte a trigger volume, 0 where none of [param points] is in it; empty when every volume needs the script's test.
func volumes_near(points: PackedVector3Array) -> PackedByteArray:
	if not _on():
		return PackedByteArray()
	var near := _touched(_volumes, points)
	for i in _always:
		near[i] = 1
	volumes_skipped += near.count(0)
	return near


## One byte a mover, 0 where no survivor is in its door box: [member crowd_fn] is then the whole answer. Empty when
## [param occupants] and [param points] are not the ones this lane stands for.
func doors_near(occupants: Callable, points: Callable) -> PackedByteArray:
	if _script_doors or not occupants_for.is_valid() or not points_for.is_valid():
		return PackedByteArray()
	if occupants != occupants_for or points != points_for or not _on():
		return PackedByteArray()
	return _touched(_doors, points.call())  # perf-lint: allow dynamic_call once a pass


## Whether a zombie stands in the door box [param zone], which no survivor is near.
func crowd_in(zone: AABB) -> bool:
	doors_skipped += 1
	return bool(crowd_fn.call(zone))  # perf-lint: allow dynamic_call the script's own door test asked the same


## The bodies of [param bodies] a hurt, push, teleport or gravity volume may reach, in order: all of them when the list is
## not the one this lane stands for.
func bodies_near(bodies: Callable) -> Array:  # perf-lint: allow untyped_array a mod's or suite's list may be untyped
	if not bodies_for.is_valid() or bodies != bodies_for or not _on():
		return bodies.call()  # perf-lint: allow dynamic_call the list a mod or suite hands in, once a pass
	var feet: PackedVector3Array = feet_fn.call()  # perf-lint: allow dynamic_call once a pass
	var clear: PackedByteArray = _hazards.call(&"clear_of", feet, BELOW, ABOVE)  # perf-lint: allow dynamic_call a native class reached by name, once a pass
	calls += 1
	var picked := PackedInt32Array()
	var i := clear.find(0)
	while i >= 0:
		var _added := picked.append(i)
		i = clear.find(0, i + 1)
	bodies_skipped += feet.size() - picked.size()
	return rows_fn.call(picked)  # perf-lint: allow dynamic_call once a pass


func _touched(set_of: Object, points: PackedVector3Array) -> PackedByteArray:
	if _heights.size() != points.size():
		_heights.resize(points.size())
	var near := PackedByteArray()
	near.resize(int(set_of.call(&"count")))  # perf-lint: allow dynamic_call a native class reached by name, once a pass
	for i: int in set_of.call(&"touched", points, _heights) as PackedInt32Array:  # perf-lint: allow dynamic_call a native class reached by name, once a pass
		near[i] = 1
	calls += 1
	return near


## The counters as one line, for a match's log.
func describe() -> String:
	return "native mechanics: calls=%d volumes_skipped=%d doors_skipped=%d bodies_skipped=%d" % [
		calls, volumes_skipped, doors_skipped, bodies_skipped]
