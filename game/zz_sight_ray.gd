extends RefCounted
## ZzGame's line-of-sight and first-hit rays: one reused query, and gs-sim's `GSSimSightRay` behind them.

## One ray query reused by every ask (the defaults [code]create()[/code] gives).
var _query := PhysicsRayQueryParameters3D.new()
## gs-sim's `GSSimSightRay`, its bound `clear_to`, and what it is bound to.
var _native: Object = ClassDB.instantiate(&"GSSimSightRay")
var _clear := Callable(_native, &"clear_to")
var _space: PhysicsDirectSpaceState3D = null
var _mask: int = -1
## The empty exclude list handed to every bind.
var _none: Array[RID] = []


## Whether nothing in [param mask] is between two points.
# native-twin: GSSimSightRay.clear_to
func clear(space: PhysicsDirectSpaceState3D, mask: int, from: Vector3, to: Vector3) -> bool:
	return bound(space, mask) != null and _clear.call(from, to)


## gs-sim's ray bound to [param space] and [param mask] (again when either changed), for a native pass that casts it itself.
# native-twin: GSSimSightRay.bind
func bound(space: PhysicsDirectSpaceState3D, mask: int) -> Object:
	if space != _space or mask != _mask:
		_space = space
		_mask = mask
		_native.call(&"bind", space, mask, _none, null, null, 0, Vector3.ZERO, 0.0, 0.0)  # perf-lint: allow dynamic_call a native class reached by name, only on a rebind
	return _native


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

