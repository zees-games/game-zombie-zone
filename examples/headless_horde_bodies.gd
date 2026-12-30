extends GSGameCheckSuite

const ZzConfig := preload("../game/zz_config.gd")
const ZzHorde := preload("../game/zz_horde.gd")
const ZzHordeBodies := preload("../game/zz_horde_bodies.gd")
const ZzWaterRules := preload("../game/zz_water_rules.gd")
const ZzZombieBody := preload("../npcs/zz_zombie_body.gd")

## The horde's body loop in gs-sim (`GSSimHordeBodies`) leaves every body as the script loop does, to the bit: two hordes
## of the same bodies over the same seeded ground, walking, strided, shoved, leaping, hovering, climbing, held, wading,
## maimed and with a script of their own. Without the class the native half is skipped; GS_SIM_REQUIRE_NATIVE=1 fails instead.

const SECTIONS := 3
const CHECKS := 7
const SEEDS := 10
const BODIES := 28
const TICKS := 260
const GROUND := 30.0
const SPECIALS: Array[StringName] = [&"common", &"common", &"common", &"hunter"]


class Sprinter:
	extends GSNpcBrain
	var runner_roll := 0.0


class OwnSweep:
	extends "../npcs/zz_zombie_body.gd"
	var swept := 0

	func _sweep(ticks: int) -> bool:
		swept += 1
		return super(ticks)


class Maimed:
	extends "../npcs/zz_zombie_body.gd"

	func limb_speed_scale() -> float:
		return 0.6 if limb_mask != 0 else 1.0


class Watching:
	extends ZzHorde
	var looked: Array[int] = []

	func _rescue_if_stuck(npc: GSNpcInstance, _act: Array) -> void:
		looked.append(npc.instance_id)


## Says the pace itself, so every body is ticked by its script: the comparison.
class Scripted:
	extends Watching

	func _body_pace(npc: GSNpcInstance, b: ZzZombieBody, speed: float) -> float:
		return super(npc, b, speed)


class OwnPace:
	extends ZzHorde

	func _body_pace(_npc: GSNpcInstance, _b: ZzZombieBody, _speed: float) -> float:
		return 0.25


class Lane:
	extends RefCounted
	var water: Object = null

	func water_for(boxes: Array[AABB]) -> Object:
		if water == null and ClassDB.class_exists(&"GSSimWaterBoxes"):
			water = ClassDB.instantiate(&"GSSimWaterBoxes")
			water.call(&"load", boxes)
		return water


class Map:
	extends RefCounted
	var water_boxes: Array[AABB] = []


class Bodies:
	extends RefCounted

	func own_water_pace() -> bool:
		return false


class Boxes:
	extends RefCounted

	func is_active(id: StringName) -> bool:
		return id == &"angry"


class Game:
	extends RefCounted
	var map := Map.new()
	var water_rules := ZzWaterRules.new()
	var survivors_lane := Lane.new()
	var map_bodies := Bodies.new()
	var boxes := Boxes.new()

	func water_pace_at(feet: Vector3) -> float:
		return water_rules.pace_in(survivors_lane.water_for(map.water_boxes), feet)


var _entered := 0
var _finished := 0
var _world: Node3D = null


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("zombiezone horde bodies\n")
	_entered += 1
	print("the library has the loop")
	var there := ClassDB.class_exists(ZzHordeBodies.NATIVE_BODIES)
	_check(there or OS.get_environment("GS_SIM_REQUIRE_NATIVE") != "1", "the class is there where it is required",
		"loaded" if there else "not in this library")
	_finished += 1

	_entered += 1
	print("two hordes of the same bodies, one by each loop")
	var seen := {"native": 0, "differ": 0, "looks": 0, "floor": 0, "leapt": 0, "climbed": 0, "wet": 0, "held": 0, "own": 0}
	for s in SEEDS:
		await _pair(s, seen)
	_check(seen["differ"] == 0, "every body is left as the script leaves it, to the bit", "%d differ" % seen["differ"])
	_check(seen["looks"] == 0, "the stuck watch looks at the same zombies on the same ticks", "%d differ" % seen["looks"])
	_check(seen["native"] == (SEEDS if there else 0), "the native loop ran wherever the library has it", str(seen["native"]))
	_check(seen["floor"] > 1000 and seen["leapt"] > 50 and seen["climbed"] > 50 and seen["wet"] > 50 and seen["held"] > 50 \
			and seen["own"] > 50, "they stood, leapt, climbed, waded, were held and swept by a script of their own", str(seen))
	_finished += 1

	_entered += 1
	print("a horde with a pace of its own")
	_fresh_world()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var own := _horde(OwnPace.new(), Game.new())
	_fill(own, rng)
	own._tick_bodies(1.0 / 64.0, 1)
	_check(own.bodies_scripted, "has every body ticked by its script")
	_check((own.spawner.all_npcs()[0].node as ZzZombieBody).speed_scale == 0.25, "which asks it")
	_finished += 1

	_world.free()
	_report_sections(_entered, _finished, SECTIONS, CHECKS)


func _fresh_world() -> void:
	if _world != null:
		_world.free()
	_world = Node3D.new()
	add_child(_world)


func _horde(h: ZzHorde, game: Game) -> ZzHorde:
	h.game = game
	h.config = ZzConfig.new()
	h.spawner = GSNpcSpawner.new()
	h.stuck.interval = 0.2
	_world.add_child(h)
	h.add_child(h.spawner)
	return h


func _fill(h: ZzHorde, rng: RandomNumberGenerator) -> void:
	for i in BODIES:
		var body: ZzZombieBody = OwnSweep.new() if i % 9 == 8 else Maimed.new() if i % 9 == 7 else ZzZombieBody.new()
		body.radius = rng.randf_range(0.25, 0.7)
		body.height = rng.randf_range(1.0, 2.4)
		_world.add_child(body)
		body.collision_layer = 0
		body.collision_mask = 1
		body.variant = i
		body.global_position = Vector3(rng.randf_range(-20, 20), 2.2, rng.randf_range(-20, 20))
		var npc := GSNpcInstance.new()
		npc.instance_id = i + 1
		npc.node = body
		npc.def = GSNpcDef.new()
		npc.def.id = SPECIALS[i % 4]
		npc.health = 100.0
		if i % 5:
			npc.brain = Sprinter.new()
			npc.brain.runner_roll = rng.randf()
		h.spawner._npcs[npc.instance_id] = npc


func _ground(rng: RandomNumberGenerator, world: Node3D) -> void:
	_box(world, Vector3(0, -0.5, 0), Vector3(GROUND * 1.6, 1, GROUND * 1.6), Vector3.ZERO)
	for i in 40:
		var at := Vector3(rng.randf_range(-GROUND, GROUND), rng.randf_range(-0.3, 1.0), rng.randf_range(-GROUND, GROUND))
		var size := Vector3(rng.randf_range(0.5, 8), rng.randf_range(0.1, 2), rng.randf_range(0.5, 8))
		_box(world, at, size, Vector3(rng.randf_range(-1.2, 1.2) if i % 3 == 0 else 0.0, rng.randf_range(-PI, PI), 0))


func _box(world: Node3D, at: Vector3, size: Vector3, turn: Vector3) -> void:
	var solid := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	solid.add_child(shape)
	solid.position = at
	solid.rotation = turn
	world.add_child(solid)


func _pair(s: int, seen: Dictionary) -> void:
	_fresh_world()
	var rng := RandomNumberGenerator.new()
	rng.seed = 6100 + s
	_ground(rng, _world)
	var game := Game.new()
	if s % 2 == 0:
		game.map.water_boxes = [AABB(Vector3(-20, -1, -20), Vector3(18, 1.6, 40)), AABB(Vector3(4, -1, -20), Vector3(9, 4, 40))]
	var hordes: Array[Watching] = []
	for native: bool in [true, false]:
		var h: Watching = _horde(Watching.new() if native else Scripted.new(), game)
		var same := RandomNumberGenerator.new()
		same.seed = 900 + s
		_fill(h, same)
		if s % 3 == 0:
			h.box_sprint_speed = 1.6
			h.box_mutant_speed = 1.3
		h.zombie_speed_scale = 1.0 + 0.1 * s
		hordes.append(h)
	await get_tree().physics_frame
	await get_tree().physics_frame

	var parted := {}
	for t in TICKS:
		await get_tree().physics_frame
		var ticks := 1 + (t % 3 if s % 4 == 1 else 0)
		for i in BODIES:
			if rng.randf() < 0.06:
				var what := rng.randi() % 10
				var a := Vector3(rng.randf_range(-5, 5), rng.randf_range(0, 6), rng.randf_range(-5, 5))
				for h in hordes:
					if h.spawner._npcs.has(i + 1):
						_order(h.spawner._npcs[i + 1].node, what, a)
		if t == TICKS / 2:
			for h in hordes:
				h.spawner._npcs[3].node.free()
				h.spawner._npcs.erase(3)
		for h in hordes:
			h.looked.clear()
			h._time += ticks / 64.0
			h._tick_bodies(1.0 / 64.0, ticks)
		if hordes[0].looked != hordes[1].looked:
			seen["looks"] += 1
		for id: int in hordes[0].spawner._npcs:
			var n: ZzZombieBody = hordes[0].spawner._npcs[id].node
			var b: ZzZombieBody = hordes[1].spawner._npcs[id].node
			seen["floor"] += int(b.is_on_floor())
			seen["leapt"] += int(b.flying)
			seen["climbed"] += int(b.climbing())
			seen["held"] += int(b.anchored)
			seen["wet"] += int(game.water_pace_at(b.global_position) != 1.0)
			seen["own"] += int(b is OwnSweep and b.swept > 0)
			if not parted.has(id) and _state(n) != _state(b):
				parted[id] = true
				seen["differ"] += 1
				if seen["differ"] <= 4:
					print("  differ: seed %d tick %d body %d\n    native %s\n    script %s" % [s, t, id, _state(n), _state(b)])
	seen["native"] += int(not hordes[0].bodies_scripted and hordes[1].bodies_scripted)
	for h in hordes:
		h.free()


## One seeded order, the same to both hordes' body.
func _order(b: ZzZombieBody, what: int, a: Vector3) -> void:
	match what:
		0:
			b.shove(a)
		1:
			b.leap(Vector3(a.x, a.y + 1.0, a.z))
		2:
			b.hovering = not b.hovering
			b.hover_velocity = a * 0.5
		3:
			b.climb_top = b.global_position.y + a.y * 0.4
			b.climb_speed = 3.0
		4:
			b.set_stride(1 + int(a.y) % 4)
		5:
			b.anchored = not b.anchored
		6:
			b.cheap_step = not b.cheap_step
		7:
			b.limb_mask = 0 if b.limb_mask else 2
		_:
			b.wish = Vector3(a.x, 0, a.z) if a.y > 0.8 else Vector3.ZERO


func _state(b: ZzZombieBody) -> Array:
	return [b.global_position, b.velocity, b.push, b.last_floor_at, b.is_on_floor(), b.flying, b.landed_this_tick, b.climb_top,
		b.ticks_since_leap, b._waited, b.speed_scale]
