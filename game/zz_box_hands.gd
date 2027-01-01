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
# native-twin: GSSimZzFrame.present_box
func present(out: bool, deploying: float, colour: Color, delta: float) -> void:
	GSSimZzFrame.present_box(self, out, deploying, colour, delta)
