extends RefCounted
## `headless_native_brains`' move section: one body among seeded boxes, slopes and ledges, its move in the open by
## gs-sim's `GSSimZombieBody` against `_cheap_move`: the same answer and the same place to the bit.

const ZzZombieBody := preload("../npcs/zz_zombie_body.gd")
const NATIVE := &"GSSimZombieBody"
const GROUND := 30.0


## Makes [param t]'s three checks over [param seeds] grounds of 200 moves each. Skipped, all passed, on an older library.
static func check(t: Node, seeds: int) -> void:
	if not ClassDB.class_exists(NATIVE):
		print("  this gs-sim has no %s: the moves are not compared" % NATIVE)
		t._check(true, "no native move in this library")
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
	await _check_walks(t, seeds)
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


## Two bodies from the same place with the same wishes, one walked by gs-sim and one by the script, over whole seconds.
static func _check_walks(t: Node, seeds: int) -> void:
	var probe: Object = ClassDB.instantiate(NATIVE)
	if not probe.has_method(&"walk"):
		print("  this gs-sim has no %s.walk: the ground moves are not compared" % NATIVE)
		t._check(true, "no native ground move in this library")
		return
	var differ := 0
	var script := 0
	var went := 0.0
	for s in seeds:
		var rng := RandomNumberGenerator.new()
		rng.seed = 9100 + s
		t._fresh_world()
		_ground(rng, t._world)
		var pair: Array[ZzZombieBody] = []
		for native: bool in [true, false]:
			var body := ZzZombieBody.new()
			body.native_step = native
			body.cheap_step = s % 2 == 0
			t._world.add_child(body)
			body.collision_layer = 0
			body.collision_mask = 1
			pair.append(body)
		await t.get_tree().physics_frame
		await t.get_tree().physics_frame
		for walk in 12:
			var at := Vector3(rng.randf_range(-GROUND, GROUND), 2.2, rng.randf_range(-GROUND, GROUND))
			var wish := Vector3(rng.randf_range(-4, 4), 0, rng.randf_range(-4, 4)) if walk % 6 else Vector3.ZERO
			var shoved := Vector3(rng.randf_range(-3, 3), 0, rng.randf_range(-3, 3)) if walk % 3 == 0 else Vector3.ZERO
			for body in pair:
				body.global_position = at
				body.velocity = Vector3.ZERO
				body.wish = wish
				body.push = shoved
			for i in 60:
				var ticks := 1 + (walk + i) % 3
				await t.get_tree().physics_frame
				for body in pair:
					body.advance(ticks / float(Engine.physics_ticks_per_second), ticks)
				if _parted(pair[0], pair[1]):
					differ += 1
					if differ <= 3:
						print("  walk differs: seed %d walk %d step %d native %s %s script %s %s" % [s, walk, i,
							pair[0].global_position, pair[0].velocity, pair[1].global_position, pair[1].velocity])
					break
			went += pair[1].global_position.distance_to(at)
		if not pair[0]._native_walk.is_valid():
			script += 1
	t._check(differ == 0 and script == 0 and went > 100.0, "the native move on the ground is the script's to the bit",
		"%d differ, %d ran in script, %.0f m walked" % [differ, script, went])


static func _parted(a: ZzZombieBody, b: ZzZombieBody) -> bool:
	return a.global_position != b.global_position or a.velocity != b.velocity or a.push != b.push \
		or a.last_floor_at != b.last_floor_at or a.is_on_floor() != b.is_on_floor()
