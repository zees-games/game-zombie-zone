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
	GSSimZzFrame.open_chest(view, who, colour)
