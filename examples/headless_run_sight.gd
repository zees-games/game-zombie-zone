extends "headless_run_base.gd"
const ZzLateArt := preload("../game/zz_late_art.gd")

## [headless_run.gd]'s line-of-sight parity section and its big-map spawn checks, split off to keep each file under the size gate.


func _test_native_sight() -> void:
	_section("line of sight through gs-sim answers as the script ray")
	var game := await _team(1, _quiet)
	_check(ZzConfig.new().native_sight, "ZzConfig.native_sight is on by default")
	var native := ClassDB.class_exists(&"GSSimSightRay")
	_check(native or OS.get_environment("GS_SIM_REQUIRE_NATIVE") != "1", "the library has the sight ray (GS_SIM_REQUIRE_NATIVE=1)")
	# A wall across the street, so the seeded rays see both answers.
	var wall := StaticBody3D.new()
	wall.collision_layer = game.world_mask()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(30.0, 3.0, 0.5)
	shape.shape = box
	wall.add_child(shape)
	game.add_child(wall)
	wall.global_position = Vector3(0.0, 1.5, 40.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var random := RandomNumberGenerator.new()
	random.seed = 20261201
	var differ := 0
	var off_differ := 0
	var clear := 0
	var blocked := 0
	for i in 4000:
		var from := Vector3(random.randf_range(-25.0, 25.0), random.randf_range(0.1, 6.0), random.randf_range(-5.0, 90.0))
		var to := Vector3(random.randf_range(-25.0, 25.0), random.randf_range(0.1, 6.0), random.randf_range(-5.0, 90.0))
		if i % 8 == 0:
			to = from  # a zero-length ray
		game.config.native_sight = true
		var on := game.clear_between(from, to)
		game.config.native_sight = false
		var off := game.clear_between(from, to)
		var ref := game.sight_rays.clear_script(game.get_world_3d().direct_space_state, game.world_mask(), from, to)
		differ += int(on != ref)
		off_differ += int(off != ref)
		clear += int(ref)
		blocked += int(not ref)
	game.config.native_sight = true
	_check(differ == 0, "4000 seeded rays: the native answer is the script's", "%d differ (native %s)" % [differ, native])
	_check(off_differ == 0, "with zz_native_sight 0 it is the script ray", "%d differ" % off_differ)
	_check(clear > 400 and blocked > 400, "the rays were both clear and blocked", "%d clear, %d blocked" % [clear, blocked])
	wall.queue_free()
	_finished()


## A map hundreds of metres across whose hints all lie far off (gm_balkans: 545 m): the horde still comes from near the team.
func _test_big_map_spawns(game: ZzGame) -> void:
	var horde = game.horde
	var ground: PackedVector3Array = horde.spawn_ground.duplicate()
	var hints: Variant = horde._doc.get("zombie_spawns", [])
	var wide := ground.duplicate()
	# 15 000 points nobody is near, as on such a map: a draw from all of them almost never lands by the team.
	for i in 15000:
		wide.append(STREET + Vector3(400.0 + float(i % 100), 0.0, float(i / 100)))
	horde.director.spawn_points = wide
	horde._set_spawn_ground()
	var held := 0
	for cell: PackedInt32Array in horde._near_ground._cells.values():
		held += cell.size()
	_check(held == wide.size(), "each spawn point is in one cell of the index", "%d held of %d" % [held, wide.size()])
	var team: Vector3 = horde.survivor_position(horde.survivor_ids()[0])
	var missed := 0
	for i in 20:
		var p: Vector3 = horde._spawn_point(14.0, 45.0, false)
		if p == Vector3.INF or p.distance_to(team) > 45.0:
			missed += 1
	_check(missed == 0, "a spot near the team is found on a map of 15 000 spawn points", "%d of 20 missed" % missed)

	# Two hints a wave may use (out of the team's sight, 15 m off, with a way to them), one nearer than the other.
	var near_hint := Vector3.INF
	var far_hint := Vector3.INF
	var near_gap := INF
	var far_gap := 0.0
	for p: Vector3 in ground:
		var off := INF
		for id in horde.survivor_ids():
			off = minf(off, p.distance_to(horde.survivor_position(id)))
		if off < 15.0 or horde.seen_by_survivors(p) or not horde._reaches_somebody(p, horde._survivor_nodes()):
			continue
		if off < near_gap:
			near_hint = p
			near_gap = off
		if off > far_gap:
			far_hint = p
			far_gap = off
	horde._doc["zombie_spawns"] = [[near_hint.x, near_hint.y, near_hint.z], [far_hint.x, far_hint.y, far_hint.z]]
	# No limit first: a wave does take the far hint then, so its absence below is the limit's doing.
	var used: Array[int] = []
	for limit: float in [0.0, (near_gap + far_gap) * 0.5]:
		game.config.wave_origin_far = limit
		var n := 0
		for i in 40:
			n += int(horde._wave_origin().distance_to(far_hint) < 0.1)
		used.append(n)
	_check(used[0] > 0 and used[1] == 0, "a wave does not come from a hint past zz_wave_origin_far",
			"%d of 40 without the limit, %d with it, hints at %.1f and %.1f m" % [used[0], used[1], near_gap, far_gap])

	horde._doc["zombie_spawns"] = hints
	game.config.wave_origin_far = ZzConfig.new().wave_origin_far
	horde.director.spawn_points = ground
	horde._set_spawn_ground()


func _test_laid_weapons() -> void:
	_section("a weapon on the ground lies on it")
	var off: PackedStringArray = []
	var seen := 0
	for id: StringName in ZeeWeaponArtTable.table():
		if not String(id).begins_with("zz_"):
			continue
		var node := Node3D.new()
		add_child(node)
		ZzLateArt.lay_down(node, id, Node3D.new())
		var low := INF
		for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			low = minf(low, (node.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb()).position.y)
		seen += 1
		if low < -0.005 or low > 0.02:
			off.append("%s %.3f" % [id, low])
		node.free()
	_check(seen > 20 and off.is_empty(), "no laid gun floats or sinks", "%d checked, off: %s" % [seen, ", ".join(off)])
	_finished()
