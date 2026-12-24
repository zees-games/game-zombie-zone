extends RefCounted

## What a client draws for a live bomb (ZzLoot.BOMB): a black iron ball with a fuse.

const ZzBoxModels := preload("zz_box_models.gd")


static func build() -> Node3D:
	var model := ZzBoxModels.instantiate("bomb_ball")

	if model != null:
		return model

	var root := Node3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.15
	sphere.height = 0.3
	_part(root, sphere, Color(0.05, 0.05, 0.06), 0.15)
	var fuse := BoxMesh.new()
	fuse.size = Vector3(0.03, 0.1, 0.03)
	_part(root, fuse, Color(1.0, 0.35, 0.1), 0.34)
	return root


static func _part(root: Node3D, mesh: Mesh, colour: Color, height: float) -> void:
	var part := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	part.mesh = mesh
	part.material_override = material
	part.position.y = height
	root.add_child(part)
