extends GSSimZzPickupNode
## Client side: the shared pickup panel over the dropped weapon a survivor looks at, and the hold circle.
## Hooked in here because the client script is not the place for it; the local player is the one nearest the camera.

var game = null
var view: GSWeaponPickupView = null
var hold := GSWeaponUseHold.new()


func _make_view() -> void:
	view = GSWeaponPickupView.new()
	view.name = "PickupView"
	add_child(view)
