extends Node3D

const ZzDefibModel := preload("zz_defib_model.gd")

## The defibrillator in the survivor's own hands while they charge it at a body: the unit under the
## camera, two arms on its sides, raised as the hold begins. Client side, presentation only.

const HOLD := Vector3(0.0, -0.34, -0.55)
const TILT := Vector3(-18.0, 180.0, 0.0)
## Seconds it takes to come up.
const RAISE_SECONDS := 0.25

var _model: Node3D = null
var _arms: ZeeViewArms = null
var _raise: float = 0.0


func _ready() -> void:
	visible = false


## Draws the unit while [param out]; [param charge] is 0..1 and makes it shake as it fills.
func present(out: bool, charge: float, delta: float) -> void:
	GSSimZzFrame.present_defib(self, out, charge, delta)
