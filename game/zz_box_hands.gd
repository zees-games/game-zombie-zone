extends Node3D

const ZzBoxCrate := preload("zz_box_crate.gd")
const ZzNative := preload("zz_native.gd")

## The carried box in the survivor's own hands: the crate under the camera, two arms on its sides,
## lifted into view when it comes out and set down and opened as the deploy fills. Client side,
## presentation only: the server's deploy is what spawns the box.

const DEFAULT_COLOUR := Color(0.95, 0.7, 0.2)

var _crate: Dictionary = {}
var _arms: ZeeViewArms = null
var _colour: Color = Color(-1, 0, 0)
## Lifts, sets down and opens the crate, with the hands on its sides (gs-sim).
var _pose: Object = ZzNative.create(&"GSSimZzBoxHands")


func _ready() -> void:
	visible = false


## Draws the crate while [param out], posed for [param deploying] (0..1, 0 when not deploying).
# native-twin: GSSimZzBoxHands.present
func present(out: bool, deploying: float, colour: Color, delta: float) -> void:
	if out and (_crate.is_empty() or colour != _colour):
		_rebuild(colour)
	if _pose != null:
		_pose.present(self, out, deploying, delta)


func _rebuild(colour: Color) -> void:
	for child in get_children():
		child.queue_free()

	_colour = colour
	_crate = ZzBoxCrate.build(colour)
	add_child(_crate["root"])
	_build_arms()
	if _pose != null:
		_pose.hold(_crate["root"], _crate["lid"], _crate["glow"], _arms, ZzBoxCrate.SIZE.x * 0.5)


func _build_arms() -> void:
	_arms = ZeeViewArms.new()
	_arms.view_layer = 0
	add_child(_arms)

	if not _arms.build().ok:
		_arms.queue_free()
		_arms = null
	else:
		# The arms' own record of what they reach for; the pose moves them from here on.
		_arms.reach(Vector3.ZERO, Vector3.ZERO, &"rifle", Vector3.UP, Vector3.UP, 0.04)
