extends Timer

## Wakes a sleeping box with nothing under it. A body does not wake when what holds it up is
## destroyed or taken away, and the awake cap can stop one mid-air; twice a second is often enough
## to catch both without any per-tick work.

const SECONDS := 0.5

var _crates: RefCounted = null
var _ray := PhysicsRayQueryParameters3D.new()
var _self_only: Array[RID] = [RID()]


func _init(crates: RefCounted) -> void:
	_crates = crates
	name = "BoxSettle"
	wait_time = SECONDS
	autostart = true
	var _t: int = timeout.connect(_on_timeout)


func _on_timeout() -> void:
	if not _crates._ready():
		return
	var box: GSPropBodyBox = _crates._box
	var space := box.get_world_3d().direct_space_state
	_ray.collision_mask = _crates.game.world_mask() | box.loose_layer | box.solid_layer
	for toy: GSPropBody in _crates._toys.values():
		if not is_instance_valid(toy) or toy.body == null or not toy.body.sleeping:
			continue
		var body := toy.body
		var size: Vector3 = toy.def["size"]
		_self_only[0] = body.get_rid()
		_ray.from = body.global_position
		_ray.to = _ray.from + Vector3.DOWN * (size.length() * 0.5 + 0.05)
		_ray.exclude = _self_only
		if space.intersect_ray(_ray).is_empty():
			var _hit := box.hit(body, body.global_position, Vector3.DOWN, 0.5 * body.mass)
