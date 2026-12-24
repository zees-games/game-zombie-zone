extends Node

## game-zombie-zone: every weapon a survivor can hold stays drawn in the first-person sprint carry (enough of its own mesh is inside the view).
## Run: godot --headless --path . res://examples/headless_viewmodel_fit.tscn

const ZzWeapons := preload("../game/zz_weapons.gd")
const ZzSettings := preload("../game/zz_settings.gd")
const ZzPacks := preload("../game/zz_packs.gd")

## Least share of the gun's vertices inside the view: the arms soak only asks for one box corner, which an edge-of-screen carry passes by a hair.
const MIN_SHARE := 0.6
const SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1024, 768)]


func _ready() -> void:
	var _found := ZzPacks.scan()
	ZzWeapons.use_packs()
	var _catalogue: GSWeaponCatalogue = ZzWeapons.shared_catalogue()
	var failed := 0
	var checked := 0

	for tier: StringName in [&"melee", &"sidearm", &"primary", &"heavy", &"thrown"]:
		for id: StringName in ZzWeapons.ids_of(tier):
			for size: Vector2i in SIZES:
				var share := _sprint_share(id, size)
				var ok := share >= MIN_SHARE
				checked += 1
				failed += 0 if ok else 1
				print("  %s %s %s %s: %.2f of the weapon in view" % ["ok  " if ok else "FAIL", tier, id, size, share])

	print("%d passed, %d failed" % [checked - failed, failed])
	get_tree().quit(1 if failed > 0 or checked == 0 else 0)


func _sprint_share(id: StringName, size: Vector2i, carry: Vector3 = Vector3.INF) -> float:
	var view := _held(id, size, carry)

	if view == null:
		return 0.0

	view.set_sprinting(true)
	_settle(view)
	var camera := view.get_parent() as Camera3D
	var weapon := view.weapon_node()
	var share := _share_in_view(camera, Vector2(size), weapon) if weapon != null else 0.0
	camera.get_parent().free()
	return share


## A view model holding [param id] under a camera in its own viewport, which the caller frees.
func _held(id: StringName, size: Vector2i, carry: Vector3 = Vector3.INF) -> ZeeViewModel:
	var art := ZeeWeaponArtTable.get_art(id)

	if art != null and carry.is_finite():
		art = art.duplicate() as ZeeWeaponArt

		art.sprint_offset = carry

	if art == null:
		print("  no art for %s" % id)
		return null

	var viewport := SubViewport.new()
	viewport.size = size
	add_child(viewport)
	var camera := Camera3D.new()
	camera.fov = GSMenuApplier.vertical_from_horizontal_4_3(ZzSettings.DEFAULT_FOV)
	viewport.add_child(camera)
	var view := ZeeViewModel.new()
	camera.add_child(view)
	var _equipped := view.equip(art)
	view.on_deploy(1.0)
	return view


func _settle(view: ZeeViewModel) -> void:
	for _i: int in 30:
		view.advance(0.1)


func _share_in_view(camera: Camera3D, size: Vector2, weapon: Node3D) -> float:
	var total := 0
	var inside := 0
	var to_eye := camera.global_transform.affine_inverse()
	var meshes: Array[Node] = weapon.find_children("*", "MeshInstance3D", true, false)

	if weapon is MeshInstance3D:
		meshes.append(weapon)

	for node: Node in meshes:
		var mi := node as MeshInstance3D

		if mi.mesh == null or not mi.is_visible_in_tree():
			continue

		for surface: int in mi.mesh.get_surface_count():
			var vertices: PackedVector3Array = mi.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]

			for v: Vector3 in vertices:
				var world := mi.global_transform * v
				total += 1

				if (to_eye * world).z < -camera.near and Rect2(Vector2.ZERO, size).has_point(camera.unproject_position(world)):
					inside += 1

	return float(inside) / float(total) if total > 0 else 0.0
