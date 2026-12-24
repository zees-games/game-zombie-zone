extends RefCounted
## `headless_native_brains`' move section: one body among seeded boxes, slopes and ledges, its move in the open by
## gs-sim's `GSSimZombieBody` against `_cheap_move`: the same answer and the same place to the bit.

const ZzZombieBody := preload("../npcs/zz_zombie_body.gd")
const NATIVE := &"GSSimZombieBody"
const GROUND := 30.0


## Makes [param t]'s two checks over [param seeds] grounds of 200 moves each. Skipped, both passed, on an older library.
static func check(t: Node, seeds: int) -> void:
	if not ClassDB.class_exists(NATIVE):
		print("  this gs-sim has no %s: the moves are not compared" % NATIVE)
		t._check(true, "no native move in this library")
		t._check(true, "no native move in this library")
		return
	var counted := {"moved": 0, "swept": 0, "differ": 0, "script": 0}
	for s in seeds:
		var rng := RandomNumberGenerator.new()
		rng.seed = 7700 + s
		t._fresh_world()
		_ground(rng, t._world)
		var body := ZzZombieBody.new()
		body.radius = rng.randf_range(0.25, 0.8)
		body.height = rng.randf_range(0.9, 2.6)
		t._world.add_child(body)
		body.collision_layer = 0
		body.collision_mask = 1
		# The space answers rays for new bodies once it has stepped.
		await t.get_tree().physics_frame
		await t.get_tree().physics_frame
		for i in 200:
			_compare(rng, body, counted)
	t._check(counted["differ"] == 0 and counted["script"] == 0, "the native move in the open is the script's to the bit",
		"%d differ, %d ran in script" % [counted["differ"], counted["script"]])
	t._check(counted["moved"] > 200 and counted["swept"] > 200, "the moves stood on floors and were left to the sweep",
		str(counted))


static func _ground(rng: RandomNumberGenerator, world: Node3D) -> void:
	_box(world, Vector3(0, -0.5, 0), Vector3(GROUND * 1.6, 1, GROUND * 1.6), Vector3.ZERO)
	for i in 40:
		var at := Vector3(rng.randf_range(-GROUND, GROUND), rng.randf_range(-0.3, 1.0), rng.randf_range(-GROUND, GROUND))
		var size := Vector3(rng.randf_range(0.5, 8), rng.randf_range(0.1, 2), rng.randf_range(0.5, 8))
		_box(world, at, size, Vector3(rng.randf_range(-1.2, 1.2) if i % 3 == 0 else 0.0, rng.randf_range(-PI, PI), 0))


static func _box(world: Node3D, at: Vector3, size: Vector3, turn: Vector3) -> void:
	var solid := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	solid.add_child(shape)
	solid.position = at
	solid.rotation = turn
	world.add_child(solid)


static func _compare(rng: RandomNumberGenerator, body: ZzZombieBody, counted: Dictionary) -> void:
	var at := Vector3(rng.randf_range(-GROUND, GROUND), rng.randf_range(-0.2, 1.5), rng.randf_range(-GROUND, GROUND))
	var motion := Vector3(rng.randf_range(-0.6, 0.6), 0, rng.randf_range(-0.6, 0.6)) if rng.randf() > 0.05 else Vector3.ZERO
	body.global_position = at
	var script := body._cheap_move(motion)
	var place := body.global_position
	body.global_position = at
	var native := body._open_move(motion)
	if not body._native_move.is_valid():
		counted["script"] += 1
	if native != script or body.global_position != place:
		counted["differ"] += 1
		if counted["differ"] <= 3:
			print("  differ: from %s by %s script %s %s native %s %s" % [at, motion, script, place, native, body.global_position])
	counted["moved" if script else "swept"] += 1
