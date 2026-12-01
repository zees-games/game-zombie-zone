extends "headless_run_base.gd"

## [headless_run.gd]'s line-of-sight parity section, split off to keep each file under the size gate.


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
