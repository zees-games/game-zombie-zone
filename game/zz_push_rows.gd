extends RefCounted
## One tick's walkers against a [GSPropBodyBox], a row each: [method clear], [method add] per body, then [method push].

var _feet := PackedVector3Array()
var _velocities := PackedVector3Array()
var _radii := PackedFloat64Array()
var _heights := PackedFloat64Array()


func clear() -> void:
	_feet.clear()
	_velocities.clear()
	_radii.clear()
	_heights.clear()


func add(feet: Vector3, velocity: Vector3, radius: float, height: float) -> void:
	var _f := _feet.push_back(feet)
	var _v := _velocities.push_back(velocity)
	var _r := _radii.push_back(radius)
	var _h := _heights.push_back(height)


## The rows in one native call; one by one with a gs-props that has no `push_all`.
func push(box: GSPropBodyBox) -> void:
	if box.has_method(&"push_all"): # perf-lint: allow dynamic_call one a tick; gs-props before API 15 has no push_all
		var _pushed: int = box.call(&"push_all", _feet, _velocities, _radii, _heights) # perf-lint: allow dynamic_call one a tick
		return
	for i in _feet.size():
		var _pushed := box.push_from(_feet[i], _velocities[i], _radii[i], _heights[i])
