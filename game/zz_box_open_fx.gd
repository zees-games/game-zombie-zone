extends Node3D

## A box opening where it lay, on every client: the gold chest, its lid swinging up off the glow, then gone.
## The loot box is already removed when the event arrives, so the world view leaves its place in `gone_at` meta;
## a box opened with none near (a trader, a bonus) stands in front of whoever opened it.

const ZzBoxCrate := preload("zz_box_crate.gd")

const OPEN_SECONDS := 0.6
const HOLD_SECONDS := 1.8
const REACH := 4.0
const GONE_MSEC := 500


## The world view is dropping [param node]: a box's place is kept for the opening that follows.
static func on_box_gone(view: Node3D, node: Node3D) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node.has_meta(&"turn"):
		view.set_meta(&"gone_at", node.global_position)
		view.set_meta(&"gone_msec", Time.get_ticks_msec())
	node.queue_free()


static func on_box_opened(view: Node3D, who: Node3D, colour: Color) -> void:
	if view == null or who == null:
		return

	var facing: Vector3 = who.call(&"aim_direction")
	facing = Vector3(facing.x, 0.0, facing.z).normalized()
	var at := who.global_position + facing

	var gone_msec: int = view.get_meta(&"gone_msec", -GONE_MSEC - 1)
	if Time.get_ticks_msec() - gone_msec <= GONE_MSEC:
		var gone_at: Vector3 = view.get_meta(&"gone_at")
		if who.global_position.distance_to(gone_at) <= REACH:
			at = gone_at
			view.remove_meta(&"gone_msec")

	var crate := ZzBoxCrate.build_chest(colour)
	var chest: Node3D = crate["root"]
	view.add_child(chest)
	chest.global_position = at
	# Its front (-Z) is turned to the opener.
	var toward := who.global_position - at
	if Vector2(toward.x, toward.z).length_squared() > 0.01:
		chest.rotation.y = atan2(-toward.x, -toward.z)

	var tween := chest.create_tween()
	tween.tween_method(func(open: float) -> void: ZzBoxCrate.set_open(crate, open), 0.0, 1.0, OPEN_SECONDS) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(HOLD_SECONDS)
	tween.tween_property(chest, "scale", Vector3.ONE * 0.01, 0.2)
	tween.tween_callback(chest.queue_free)
