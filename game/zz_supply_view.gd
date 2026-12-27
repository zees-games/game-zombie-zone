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
func replace(gun: Node3D, item: StringName) -> void: # hot-script: once per view model
	_gun = gun
	if not gun.visibility_changed.is_connected(_follow):
		gun.visibility_changed.connect(_follow)
	show_item(item)


func _follow() -> void: # hot-script: when the view model is shown or hidden
	var gun_there := _gun != null and is_instance_valid(_gun)
	if gun_there:
		_gun.rotation.y = PI if _item != &"" else 0.0
	visible = _item != &"" and gun_there and _gun.visible


func show_item(item: StringName) -> void: # hot-script: when the supply in the hand changes
	_item = item
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_follow()
	if item == &"":
		return
	var kit := item == &"medkit"
	var model := ZzBoxModels.instantiate(String(item))
	if model == null:
		var box := BoxMesh.new()
		box.size = Vector3(0.24, 0.09, 0.17) if kit else Vector3(0.055, 0.1, 0.055)
		box.material = _paint(Color(0.92, 0.92, 0.9) if kit else Color(0.95, 0.6, 0.15))
		model = _mesh(box)
	else:
		model.scale = Vector3.ONE * (0.6 if kit else 0.75)
	model.rotation_degrees = Vector3(12.0, -20.0, 0.0)
	add_child(model)
	add_child(_hand(Vector3(0.07 if kit else 0.0, -0.05, 0.05), 18.0))
	if kit:
		add_child(_hand(Vector3(-0.13, -0.03, 0.03), -18.0))


func _hand(at: Vector3, turn: float) -> Node3D: # hot-script: when the supply in the hand changes
	var hand := Node3D.new()
	hand.position = at
	hand.rotation_degrees = Vector3(0.0, turn, 0.0)
	var fist := CapsuleMesh.new()
	fist.radius = 0.032
	fist.height = 0.11
	fist.material = _paint(SKIN)
	var palm := _mesh(fist)
	palm.rotation_degrees.x = 75.0
	hand.add_child(palm)
	var arm := CapsuleMesh.new()
	arm.radius = 0.042
	arm.height = 0.36
	arm.material = _paint(SLEEVE)
	var forearm := _mesh(arm)
	forearm.position = Vector3(0.0, -0.075, 0.18)
	forearm.rotation_degrees.x = 68.0
	hand.add_child(forearm)
	return hand


func _mesh(mesh: Mesh) -> MeshInstance3D: # hot-script: when the supply in the hand changes
	var node := MeshInstance3D.new()
	node.mesh = mesh
	return node


func _paint(colour: Color) -> StandardMaterial3D: # hot-script: when the supply in the hand changes
	var out := StandardMaterial3D.new()
	out.albedo_color = colour
	out.roughness = 0.85
	return out
