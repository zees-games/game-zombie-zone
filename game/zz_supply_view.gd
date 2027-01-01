extends Node3D

## The med kit or pill bottle in your own hands while it is held, in place of the gun. Under the camera; rebuilt only
## when what is held changes. It is seen when the view model is: that one is turned behind the camera meanwhile
## (its lens sets position and scale each frame, never rotation). No `class_name`.

const ZzBoxModels := preload("zz_box_models.gd")

const AT := Vector3(0.1, -0.22, -0.46)
const SKIN := Color(0.62, 0.45, 0.35)
const SLEEVE := Color(0.2, 0.22, 0.18)

var _gun: Node3D = null
var _item: StringName = &""


func _init() -> void:
	name = "SupplyView"
	position = AT
	visible = false


## Follows [param gun], the view model: a new one is made with each rearming.
# hot-script: hook one native call, run on an event; a game may override it. Per-tick work here: WRITE IT IN RUST.
func replace(gun: Node3D, item: StringName) -> void:
	GSSimZzFrame.supply_replace(self, gun, item)


# hot-script: hook one native call, run on an event; a game may override it. Per-tick work here: WRITE IT IN RUST.
func show_item(item: StringName) -> void:
	GSSimZzFrame.supply_item(item, self)
