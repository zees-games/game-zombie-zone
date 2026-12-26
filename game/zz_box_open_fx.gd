extends Node3D

## A box opening where it lay, on every client: the gold chest, its lid swinging up off the glow,
## then gone. The loot box it stands in for is already removed when the event arrives, so the
## world view leaves where that one was in its `gone_box` meta; a box opened with none near (a
## trader, a bonus) stands in front of whoever opened it.

const ZzBoxCrate := preload("zz_box_crate.gd")

const OPEN_SECONDS := 0.6
const HOLD_SECONDS := 1.8
const REACH := 4.0
const GONE_MSEC := 500


static func play(view: Node3D, who: Node3D, colour: Color) -> void:
	if view == null or who == null:
		return

	var facing: Vector3 = who.call(&"aim_direction")
	facing = Vector3(facing.x, 0.0, facing.z).normalized()
	var at := who.global_position + facing

	var gone: Array = view.get_meta(&"gone_box", [])
	if not gone.is_empty() and Time.get_ticks_msec() - int(gone[1]) <= GONE_MSEC \
			and who.global_position.distance_to(gone[0]) <= REACH:
		at = gone[0]
		view.remove_meta(&"gone_box")

	var crate := ZzBoxCrate.chest(colour)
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
