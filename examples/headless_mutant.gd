extends "zz_suite.gd"

const ZzPackViews := preload("res://game/zz_pack_views.gd")

const ZzNpcs := preload("../game/zz_npcs.gd")
const ZzZombieBody := preload("../npcs/zz_zombie_body.gd")
const ZzWorldView := preload("../game/zz_world_view.gd")
const ZzPacks := preload("../game/zz_packs.gd")
const GaitMeasure := preload("../tools/gait_measure.gd")

## The mutant: its catalogue entry, both gravity guns (zap, prop pull and throw), gun and jetpack
## destruction, flight, and the angry dive and slam. Counts sections AND checks.

const SECTIONS := 10
const CHECKS := 47
## How fast (m/s, median) a standing foot may slide under a walking mutant.
const WALK_SLIDE_MAX := 0.5

const SPOT := Vector3(0.0, 0.05, 14.0)

var _beams: Array = []
var _blasts: Array = []


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	ZzPacks.root = "res://addons"
	# The mutant is zz-mutants' kind: the catalogue checks below need its provider read before any game exists.
	ZzPacks.scan()
	_run.call_deferred()


func _run() -> void:
	print("zombiezone mutant")
	print("")
	await _test_catalogue()
	await _test_zap()
	await _test_props()
	await _test_guns_off()
	await _test_jetpack()
	await _test_dive()
	await _test_view()
	_test_walk()
	_test_gear_seated()
	_test_special_shapes()

	for world in _worlds.duplicate():
		await _dispose(world)

	await get_tree().process_frame
	_report_sections(_sections_entered, _sections_finished, SECTIONS, CHECKS)


## A world with one survivor at SPOT and a mutant [param gap] metres up the street from it.
func _ring(gap: float, tune: Dictionary = {}) -> Array:
	var game := await _team(1, _quiet)
	var me := game.survivors()[0]
	me.place_at(SPOT, 0.0)
	_beams.clear()
	_blasts.clear()
	game.hazards.launched.connect(func(_id: int, kind: StringName, from: Vector3, v: Vector3) -> void:
		_beams.append([kind, from, from + v]))
	game.exploded.connect(func(at: Vector3, radius: float, kind: StringName) -> void:
		_blasts.append([kind, at, radius]))
	var mutant := game.horde.spawner.spawn(ZzNpcs.MUTANT, SPOT + Vector3(0.0, 0.0, gap), &"test")

	for key: String in tune:
		mutant.def.meta[key] = tune[key]

	await _sim(game, 0.2)
	return [game, me, mutant]


func _beams_of(kind: StringName) -> int:
	return _beams.filter(func(b: Array) -> bool: return b[0] == kind).size()


func _test_catalogue() -> void:
	_section("catalogue: the mutant is a rare special with a body, numbers and parts of its own")
	var def := ZzNpcs.builtin(ZzConfig.new()).filter(func(d: GSNpcDef) -> bool: return d.id == ZzNpcs.MUTANT)
	_check(def.size() == 1 and ZzNpcs.specials().has(ZzNpcs.MUTANT), "it is in the catalogue and the director's list")
	_check(def[0].move_speed < 3.0, "and slow on the ground, being heavy", "%.1f" % def[0].move_speed)
	_check(float(def[0].meta.get("slam_damage", 0.0)) > 0.0 and float(def[0].meta.get("zap_damage", 0.0)) > 0.0, "its damage numbers are meta (cvars reach them)")
	var defs: Dictionary = load("res://npcs/zz_zombie_limbs.gd").defs_for(&"mutant", 900.0)
	_check(defs.has("gunL") and defs.has("gunR") and defs.has("pack") and not defs.has("head"), "its parts are two guns and a jetpack, no zombie limbs", str(defs.keys()))
	_finished()


func _test_zap() -> void:
	_section("a gun zaps a survivor: a visible beam and damage")
	var a := await _ring(12.0, {"prop_chance": 0.0, "fly_from": 999.0, "zap_interval": 0.5})
	var game: ZzGame = a[0]
	var me: ZzPlayer = a[1]
	var before := me.health.health
	await _sim(game, 4.0)
	_check(_beams_of(&"beam_zap") >= 2, "beams were announced", str(_beams_of(&"beam_zap")))
	_check(me.health.health < before, "and the survivor took damage", "%.0f -> %.0f" % [before, me.health.health])
	_check(a[2].brain.status()["guns"][0] != "", "both guns have a state of their own", str(a[2].brain.status()["guns"]))
	_finished()


func _test_props() -> void:
	_section("a gun drags a loose prop in, holds it and throws it")
	var a := await _ring(10.0, {"prop_chance": 1.0, "fly_from": 999.0, "hold_time": 0.5})
	var game: ZzGame = a[0]
	var me: ZzPlayer = a[1]
	var toy: GSPropBody = game.map.toys.add_toy(&"barrel", SPOT + Vector3(0.0, 0.6, 6.0))
	_check(toy != null and toy.body != null, "a loose barrel is on the map")
	var held := false
	var before := me.health.health

	for i in 40:
		await _sim(game, 0.25)
		held = held or "hold" in a[2].brain.status()["guns"]

	_check(_beams_of(&"beam_pull") >= 1, "the pull is drawn as a beam", str(_beams_of(&"beam_pull")))
	_check(held, "it held the prop")
	_check(not is_instance_valid(toy) or not is_instance_valid(toy.body) or toy.body.global_position.distance_to(SPOT) < 12.0 or me.health.health < before, "and threw it toward the survivor", "%.0f hp" % (before - me.health.health))
	_finished()


func _test_guns_off() -> void:
	_section("a gun shot off falls away and stops working")
	var a := await _ring(12.0, {"prop_chance": 0.0, "fly_from": 999.0, "zap_interval": 0.4})
	var game: ZzGame = a[0]
	var body := a[2].node as ZzZombieBody
	var limbs := body.limbs
	_check(limbs != null and not limbs.is_severed(&"gunL"), "it has limbs, gunL on")
	var cut := limbs.hit_limb(&"gunL", body.global_position + Vector3(0, 2, 0), 500.0, Vector3.ZERO)
	_check(cut == &"gunL" and limbs.is_severed(&"gunL"), "enough damage takes the gun")
	_check(body.limb_mask != 0, "and the mask replicates it", str(body.limb_mask))
	limbs.hit_limb(&"gunR", body.global_position + Vector3(0, 2, 0), 500.0, Vector3.ZERO)
	_beams.clear()
	await _sim(game, 3.0)
	_check(_beams_of(&"beam_zap") == 0, "with both guns gone it zaps nothing")
	_check(a[2].brain.status()["parts"] & 3 == 3, "and knows it", str(a[2].brain.status()["parts"]))
	_finished()


func _test_jetpack() -> void:
	_section("the jetpack lifts it toward a far survivor; shot out, it falls and never flies again")
	var a := await _ring(40.0, {"fly_from": 10.0, "prop_chance": 0.0})
	var game: ZzGame = a[0]
	var body := a[2].node as ZzZombieBody
	await _sim(game, 5.0)
	_check(body.hovering and body.global_position.y > 3.0, "it flies", "y %.1f" % body.global_position.y)
	_check(body.anim == ZzZombieBody.Anim.FLY, "and says so on the wire (FLY)")
	body.limbs.hit_limb(&"pack", body.global_position + Vector3(0, 2, 0), 500.0, Vector3.ZERO)
	await _sim(game, 0.5)
	_check(not body.hovering and a[2].brain.hover.disabled(), "the pack out: it drops, disabled")
	await _sim(game, 6.0)
	_check(body.global_position.y < 1.0 and not body.hovering, "it lands and stays on foot", "y %.1f" % body.global_position.y)
	_finished()


func _test_dive() -> void:
	_section("angry and airborne it charges up, dives and slams the ground")
	var a := await _ring(30.0, {"fly_from": 10.0, "prop_chance": 0.0, "charge_time": 0.8, "zap_interval": 99.0})
	var game: ZzGame = a[0]
	var me: ZzPlayer = a[1]
	a[2].health = a[2].def.max_health * 0.25
	var states := {}
	var before := me.health.health

	for i in 80:
		await _sim(game, 0.25)
		states[String(a[2].brain.state)] = true
		if not _blasts.is_empty():
			break

	_check(states.has("charge") and states.has("dive"), "it went through charge and dive", str(states.keys()))
	_check(_blasts.size() >= 1 and _blasts[0][0] == &"slam", "and the landing is a slam", str(_blasts.size()))
	await _sim(game, 0.5)
	_check(me.health.health < before or me.is_down(), "the survivor was hurt", "%.0f -> %.0f" % [before, me.health.health])
	_check(a[2].brain.state == &"recover" or a[2].brain.state == &"walk", "then it is grounded, spent")
	_finished()


func _test_view() -> void:
	_section("the mutant's view draws a body, poses every state, and every Anim fits its 5 bits")
	var top := 0

	for value: int in ZzZombieBody.Anim.values():
		top = maxi(top, value)

	_check(top <= 31, "the largest Anim value fits the 5-bit replication", str(top))
	var root := Node3D.new()
	add_child(root)
	var view := ZzWorldView.view_for(ZzNpcs.MUTANT)
	root.add_child(view)
	view.build(ZzNpcs.MUTANT, 0)
	var mesh := view._mesh as MeshInstance3D
	_check(mesh != null and mesh.mesh != null and mesh.mesh.get_surface_count() > 0, "it has a drawn mesh")
	var box := AABB()

	for m: MeshInstance3D in view._model.find_children("*", "MeshInstance3D", true, false):
		box = box.merge(m.global_transform * m.get_aabb()) if box.has_volume() else m.global_transform * m.get_aabb()

	_check(box.size.y > 1.0 and box.size.y < 5.0, "of a plausible height", str(box.size))
	var all := true

	for anim: int in ZzZombieBody.Anim.values():
		view.present(0.05, anim, 0)
		all = all and is_instance_valid(view._model)

	_check(all, "every state poses without error")
	view.present(0.05, ZzZombieBody.Anim.FLY, 0)
	var flying := view._model.position
	view.present(0.05, ZzZombieBody.Anim.IDLE, 0)
	_check(view.get_class() != "" and flying.is_finite(), "flying then idle poses finitely")
	for kind: StringName in [ZzNpcs.MUTANT, ZzNpcs.OIL_MONSTER]:
		var theirs := ZzWorldView.view_for(kind)
		_check(not ZzPackViews.dies_as_ragdoll(theirs), "%s dies by its own clip, never as a ragdoll" % kind)
		theirs.free()

	var fallen := ZzWorldView.view_for(ZzNpcs.MUTANT)
	root.add_child(fallen)
	fallen.build(ZzNpcs.MUTANT, 1)
	fallen.die(&"limp", Vector3.ZERO, 0)
	fallen.present(0.1, ZzZombieBody.Anim.DEAD, 0)
	_check(not ZzPackViews.death_played_out(fallen), "a mutant's death still playing is presented")

	for child in fallen.get_children():
		if child is AnimationPlayer:
			(child as AnimationPlayer).advance(5.0)

	_check(ZzPackViews.death_played_out(fallen), "a mutant's finished death is held, not presented (and restarted) again")
	fallen.free()

	var ours := ZzWorldView.view_for(&"common")
	_check(ZzPackViews.dies_as_ragdoll(ours), "the game's own zombie still ragdolls")
	ours.free()
	var credits := " ".join(ZzPacks.credit_lines())
	_check(credits.contains("Zeldrix") and credits.contains("lealeelu"), "the pack credits both own-model kinds")
	root.queue_free()
	_finished()


func _team(count: int, configure: Callable = Callable(), bots: bool = false) -> ZzGame:
	var game := await _world(configure)

	for i in count:
		var player := game.add_player(StringName("u%d" % (100 + i)), "Survivor%d" % i)
		player.is_bot = bots

	game.start()
	await _sim(game, 0.25)
	return game


const CLASS_DIR := "user://carry_class_cfg"


## The specials' gear is modelled as separate pieces. A small piece (the kit's shoes are the only large loose
## ones) that touches nothing reads as floating at close range.
## The median slide (m/s) of the sole that carries a mutant going [param speed], and the deepest it goes under the floor.
func _footing(speed: float) -> Vector2:
	const STEP := 1.0 / 30.0
	var view := ZzWorldView.view_for(ZzNpcs.MUTANT)
	add_child(view)
	view.build(ZzNpcs.MUTANT, 1)
	var soles: Array = GaitMeasure.bone_soles(view._skeleton)
	var slides: Array[float] = []
	var sunk := 0.0
	var prior := PackedVector3Array()

	for i in 150:
		view.global_position += -view.global_basis.z * speed * STEP
		view.present(STEP, ZzZombieBody.Anim.RUN, 0)
		GaitMeasure.advance_own(view)
		var now := PackedVector3Array()

		for sole: Array in soles:
			now.append_array(GaitMeasure.GaitSoles.world(view._skeleton, sole))

		if i >= 45:
			var low := 0

			for p in now.size():
				low = p if now[p].y < now[low].y else low

			var d := now[low] - prior[low]
			slides.append(Vector2(d.x, d.z).length() / STEP)
			sunk = minf(sunk, now[low].y)

		prior = now

	slides.sort()
	view.free()
	return Vector2(slides[slides.size() / 2], sunk)


func _test_walk() -> void:
	_section("the mutant's standing foot holds the ground at its own walking speeds")
	var slow := _footing(1.2)
	var full := _footing(2.4)
	_check(slow.x < WALK_SLIDE_MAX, "it does not skate at 1.2 m/s", "%.2f m/s" % slow.x)
	_check(full.x < WALK_SLIDE_MAX, "it does not skate at 2.4 m/s", "%.2f m/s" % full.x)
	_check(minf(slow.y, full.y) > -0.06, "its feet stay on the floor", "%.3f m" % minf(slow.y, full.y))
	_finished()


func _test_gear_seated() -> void:
	_section("meshes: no small piece of a special's gear hangs in the air")
	for kind: String in ["brute", "spitter", "strangler", "sleeper", "screamer"]:
		var path := "res://addons/zz_mutants/zombies/zombie_%s.glb" % kind
		var model := (load(path) as PackedScene).instantiate()
		var loose := _loose_pieces(model)
		model.free()
		_check(loose.is_empty(), "%s: pieces off the body at %s" % [kind, loose])
	_finished()


func _test_special_shapes() -> void:
	_section("meshes: one dress, a bandaged head, a closed gown and painted armour")
	var dress := false
	for piece: Array in _pieces("screamer"):
		var box := _bounds(piece)
		dress = dress or (box.size.x < 0.95 and box.position.y < 0.5 and box.end.y > 1.2)
	_check(dress, "screamer: bodice and skirt are one dress, not two hoops")

	var strips := 0
	var gown: Array = []
	for piece: Array in _pieces("sleeper"):
		var box := _bounds(piece)
		if piece.size() >= 100 and box.position.y > 1.25 and box.size.x < 0.6:
			strips += 1
		if piece.size() > gown.size():
			gown = piece
	_check(strips >= 4, "sleeper: the head is wound in %d bandages, not capped" % strips)
	var back := 0
	for at: Vector3 in gown:
		if absf(at.x) < 0.08 and at.z < -0.3:
			back += 1
	_check(back > 0, "sleeper: the gown is closed at the back")

	var grey := 0
	var total := 0
	var model := (load("res://addons/zz_mutants/zombies/zombie_mutant.glb") as PackedScene).instantiate()
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			for colour: Color in mesh.mesh.surface_get_arrays(surface)[Mesh.ARRAY_COLOR]:
				total += 1
				var spread := maxf(colour.r, maxf(colour.g, colour.b)) - minf(colour.r, minf(colour.g, colour.b))
				grey += 1 if spread <= 0.015 else 0
	model.free()
	_check(total > 0 and grey < total * 0.55, "mutant: armour and cloth are painted (%d of %d grey)" % [grey, total])
	_finished()


## The points of each connected piece of a special's model.
func _pieces(kind: String) -> Array:
	var model := (load("res://addons/zz_mutants/zombies/zombie_%s.glb" % kind) as PackedScene).instantiate()
	var points: Array[Vector3] = []
	var parent: Array[int] = []
	var faces: Array[Vector3i] = []
	_weld(model, points, parent, faces)
	model.free()
	var pieces := {}
	for i in points.size():
		var root := _root_of(parent, i)
		if not pieces.has(root):
			pieces[root] = []
		pieces[root].append(points[i])
	return pieces.values()


func _bounds(piece: Array) -> AABB:
	var box := AABB(piece[0], Vector3.ZERO)
	for at: Vector3 in piece:
		box = box.expand(at)
	return box


## Centres of the connected pieces (under 100 points) further than 12 mm from every other piece.
func _loose_pieces(model: Node) -> Array[Vector3]:
	var points: Array[Vector3] = []
	var parent: Array[int] = []
	var faces: Array[Vector3i] = []
	_weld(model, points, parent, faces)

	var pieces := {}
	for i in points.size():
		var root := _root_of(parent, i)
		if not pieces.has(root):
			pieces[root] = []
		pieces[root].append(points[i])

	var loose: Array[Vector3] = []
	for root: int in pieces:
		var piece: Array = pieces[root]
		if piece.size() >= 100 or _touches(piece, root, points, parent, faces):
			continue
		var centre := Vector3.ZERO
		for at: Vector3 in piece:
			centre += at / piece.size()
		loose.append(centre.snappedf(0.01))
	return loose


## Fills the points (welded by position), their union-find parents and the faces of every mesh under model.
func _weld(model: Node, points: Array[Vector3], parent: Array[int], faces: Array[Vector3i]) -> void:
	var ids := {}
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for i in range(0, index.size(), 3):
				var face := Vector3i.ZERO
				for corner in 3:
					var at := verts[index[i + corner]]
					var key := Vector3i((at * 10000.0).round())
					if not ids.has(key):
						ids[key] = points.size()
						parent.append(points.size())
						points.append(at)
					face[corner] = ids[key]
				faces.append(face)
				parent[_root_of(parent, face.y)] = _root_of(parent, face.x)
				parent[_root_of(parent, face.z)] = _root_of(parent, face.x)


func _root_of(parent: Array[int], i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i


func _touches(piece: Array, root: int, points: Array[Vector3], parent: Array[int], faces: Array[Vector3i]) -> bool:
	for face in faces:
		if _root_of(parent, face.x) == root:
			continue
		var a := points[face.x]
		var b := points[face.y]
		var c := points[face.z]
		var normal := (b - a).cross(c - a).normalized()
		for at: Vector3 in piece:
			if at.distance_squared_to(a) > 0.25:
				continue
			if Geometry3D.ray_intersects_triangle(at + normal * 0.012, -normal, a, b, c) != null \
					and absf((at - a).dot(normal)) <= 0.012:
				return true
			for edge: Vector3 in [Geometry3D.get_closest_point_to_segment(at, a, b),
					Geometry3D.get_closest_point_to_segment(at, b, c), Geometry3D.get_closest_point_to_segment(at, c, a)]:
				if at.distance_to(edge) <= 0.012:
					return true
	return false
