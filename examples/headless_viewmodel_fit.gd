extends Node

## game-zombie-zone: every weapon a survivor can hold stays drawn in the first-person sprint carry (enough of its own mesh is inside the view),
## and stays a sensible size held, aimed and reloading (the visual QA's box limits, and the arms soak's coverage for weapon and hands).
## Run: godot --headless --path . res://examples/headless_viewmodel_fit.tscn

const ZzWeapons := preload("../game/zz_weapons.gd")
const ZzSettings := preload("../game/zz_settings.gd")
const ZzClient := preload("../game/zz_client.gd")
const ZzPacks := preload("../game/zz_packs.gd")
const ViewCheck := preload("res://addons/gs_game/qa/gs_game_viewmodel_check.gd")
const ArmsGate := preload("res://addons/gs_game/qa/gs_game_arms_gate.gd")

## Least share of the gun's vertices inside the view: the arms soak only asks for one box corner, which an edge-of-screen carry passes by a hair.
const MIN_SHARE := 0.6
## Largest box of the weapon in each state, as a share of the view (the visual QA's limits), and largest coverage by weapon and hands (the arms gate's).
const LIMITS := {"idle": 0.60, "ads": 0.45, "reload": 0.45, "busy": 0.45}
const MAX_COVERAGE := 0.35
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

	for tier: StringName in [&"sidearm", &"primary", &"heavy", &"thrown"]:
		for id: StringName in ZzWeapons.ids_of(tier):
			var sized := _check_sizes(tier, id)
			checked += sized.x
			failed += sized.y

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


## [param id] held, aimed, reloading, and reloading while aimed in the sprint carry (the arms soak's worst swap), against [constant LIMITS]: `[checked, failed]`.
func _check_sizes(tier: StringName, id: StringName) -> Vector2i:
	var art := ZeeWeaponArtTable.get_art(id)
	if art == null or not art.model_path.get_file().begins_with("zz_"):
		print("  skip %s %s: its own model is not here, so a stand-in is drawn" % [tier, id])
		return Vector2i.ZERO
	var view := _held(id, SIZES[0])
	var camera := view.get_parent() as Camera3D
	var sizes := {}
	_settle(view)
	sizes["idle"] = _size_of(camera, view)
	view.aim(true)
	sizes["ads"] = _worst_raise(camera, view)
	view.aim(false)
	_settle(view)
	_zoom(camera, view)
	sizes["reload"] = _worst_reload(camera, view)
	view.aim(true)
	view.set_sprinting(true)
	_settle(view)
	_zoom(camera, view)
	sizes["busy"] = _worst_reload(camera, view)
	camera.get_parent().free()

	var failed := 0
	for state: String in sizes:
		var size: Vector2 = sizes[state]
		var ok := size.x <= float(LIMITS[state]) and size.y <= MAX_COVERAGE
		failed += 0 if ok else 1
		print("  %s %s %s %s: box %.2f, covers %.2f" % ["ok  " if ok else "FAIL", tier, id, state, size.x, size.y])
	return Vector2i(sizes.size(), failed)


func _worst_reload(camera: Camera3D, view: ZeeViewModel) -> Vector2:
	var worst := Vector2.ZERO
	view.on_reload_begin(0, 8)
	for i: int in 8:
		view.on_reload((i + 0.5) / 8.0)
		view.advance(0.1)
		_zoom(camera, view)
		worst = worst.max(_size_of(camera, view))
	view.on_reload(0.0)
	return worst


## The largest size on the way from the hip to the sights and once settled there.
func _worst_raise(camera: Camera3D, view: ZeeViewModel) -> Vector2:
	var worst := Vector2.ZERO
	for i: int in 60:
		view.advance(1.0 / 60.0)
		_zoom(camera, view)
		worst = worst.max(_size_of(camera, view))
	return worst


## The game's lens: it narrows by the weapon's zoom as the sights come up, which draws the weapon larger.
func _zoom(camera: Camera3D, view: ZeeViewModel) -> void:
	camera.fov = _hip_fov() * ZzClient.scope_view_zoom(view)


static func _hip_fov() -> float:
	return GSMenuApplier.vertical_from_horizontal_4_3(ZzSettings.DEFAULT_FOV)


## The weapon's box and the coverage of weapon and hands, both as shares of the view.
func _size_of(camera: Camera3D, view: ZeeViewModel) -> Vector2:
	if view.weapon_node() == null or not view.weapon_node().is_visible_in_tree():
		return Vector2.ZERO
	var held: Array[Node3D] = [view.weapon_node()]
	var all: Array[Node3D] = [view]
	return Vector2(ViewCheck.screen_box(camera, held).z, float(ArmsGate.new().geometry(camera, all).coverage))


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
	camera.fov = _hip_fov()
	viewport.add_child(camera)
	var view := ZeeViewModel.new()
	# The game's hands lens (the menu's view model FOV, no depth change); zee's own default draws the gun less than half as large.
	view.set_hands_fov_at_4_3(GSMenuStock.VIEWMODEL_FOV)
	view.hands_depth_comp = 0.0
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
