extends RefCounted
## ZzGame's line-of-sight and first-hit rays: one reused query, and gs-sim's `GSSimSightRay` behind [member ZzConfig.native_sight].

## One ray query reused by every ask (the defaults [code]create()[/code] gives).
var _query := PhysicsRayQueryParameters3D.new()
## gs-sim's `GSSimSightRay`, its bound `clear_to`, and what it is bound to.
var _native: Object = null
var _clear := Callable()
var _space: PhysicsDirectSpaceState3D = null
var _mask: int = -1
var _missing: bool = false
## The empty exclude list handed to every bind.
var _none: Array[RID] = []


## Whether nothing in [param mask] is between two points. With [param use_native] and gs-sim loaded it is
## `GSSimSightRay.clear_to` (the same ray, to the bit); otherwise [method clear_script].
func clear(space: PhysicsDirectSpaceState3D, mask: int, from: Vector3, to: Vector3, use_native: bool) -> bool:
	if use_native and _bind_to(space, mask):
		return _clear.call(from, to)

	return clear_script(space, mask, from, to)


# hot-script: hands the bound ray to one native pass
## gs-sim's ray bound to [param space] and [param mask], for a native pass that casts it itself; null without the library.
func bound(space: PhysicsDirectSpaceState3D, mask: int) -> Object:
	return _native if _bind_to(space, mask) else null


## The script answer of [method clear] whatever the setting: the parity check's reference.
func clear_script(space: PhysicsDirectSpaceState3D, mask: int, from: Vector3, to: Vector3) -> bool:
	_query.from = from
	_query.to = to
	_query.collision_mask = mask
	return space.intersect_ray(_query).is_empty()


# native-twin: GSSimSightRay.reached
## Those of [param who] (zombies or survivors) whose chest nothing on [param mask] hides from [param from]. All of them
## without gs-sim, which is also what makes the props whose blasts ask this.
func reached(space: PhysicsDirectSpaceState3D, mask: int, from: Vector3, who: Array) -> Array:  # perf-lint: allow untyped_array zombies or survivors
	if space == null or not _bind_to(space, mask) or not _native.has_method(&"reached"):  # perf-lint: allow dynamic_call once an explosion
		return who
	return _native.call(&"reached", from, who)  # perf-lint: allow dynamic_call once an explosion


## Where a segment first hits [param mask], or INF.
func hit(space: PhysicsDirectSpaceState3D, mask: int, from: Vector3, to: Vector3) -> Vector3:
	_query.from = from
	_query.to = to
	_query.collision_mask = mask
	var found := space.intersect_ray(_query)
	return found["position"] if not found.is_empty() else Vector3.INF


## Binds the native ray to [param space] and [param mask] when either changed; false without the library.
func _bind_to(space: PhysicsDirectSpaceState3D, mask: int) -> bool:
	if _native == null:
		if _missing or not ClassDB.class_exists(&"GSSimSightRay"):
			_missing = true
			return false

		_native = ClassDB.instantiate(&"GSSimSightRay")
		_clear = Callable(_native, &"clear_to")  # perf-lint: allow dynamic_call bound once, not per ray

	if space != _space or mask != _mask:
		_space = space
		_mask = mask
		_native.call(&"bind", space, mask, _none, null, null, 0, Vector3.ZERO, 0.0, 0.0)  # perf-lint: allow dynamic_call a native class reached by name, only on a rebind

	return true
