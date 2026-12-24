extends "zz_suite.gd"

const ZzNpcs := preload("../game/zz_npcs.gd")
const ZzZombieView := preload("../npcs/zz_zombie_view.gd")
const ZzZombieBody := preload("../npcs/zz_zombie_body.gd")
const ZzWorldView := preload("../game/zz_world_view.gd")
const ZzPacks := preload("../game/zz_packs.gd")
const GaitMeasure := preload("../tools/gait_measure.gd")
const ZzZombieHitboxes := preload("../game/zz_zombie_hitboxes.gd")

## The specials' bodies as drawn: hands and feet on the floor, arms clear of the head, gear and clothes seated,
## the riot's shield, and the death clips. Counts sections AND checks.

const SECTIONS := 6
const CHECKS := 31


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	ZzPacks.root = "res://addons"
	# Most of these kinds are zz-mutants': its provider is read before any body is built.
	ZzPacks.scan()
	_run.call_deferred()


func _run() -> void:
	print("zombiezone special shapes")
	print("")
	_test_walking_floor()
	_test_gear_seated()
	_test_special_shapes()
	await _test_look_shapes()
	await _test_shield_on_box()
	await _test_death_floor()

	await get_tree().process_frame
	_report_sections(_sections_entered, _sections_finished, SECTIONS, CHECKS)


const HAND_PARTS: PackedStringArray = ["LowerArm", "Index", "Middle", "Pinky", "Thumb", "Ring"]
const FOOT_PARTS: PackedStringArray = ["Foot", "Shoe"]
## The deepest a walking special's hand or foot skin may go under the floor, in metres: a long finger's tip lies past the last
## joint that is held up.
const WALK_SUNK_MAX := 0.08
## The deepest a crawler's hand or forearm may press into its head, in metres.
const ARM_IN_HEAD_MAX := 0.03


func _test_walking_floor() -> void:
	_section("walking: every special's hands and feet stay on the floor, and the crawler's arms go round its head")
	var native: bool = ZzZombieView.native_legs
	for use_native: bool in [true, false]:
		ZzZombieView.native_legs = use_native
		var worst := 0.0
		var who := &""
		for kind: StringName in [&"common", &"leaper", &"strangler", &"bloater", &"ram", &"spitter", &"rider", &"brute", &"sleeper", &"screamer", &"crawler", &"riot"]:
			var low := _walk_sunk(kind, 1.1)
			if low < worst:
				worst = low
				who = kind
		_check(worst > -WALK_SUNK_MAX, "no hand or foot walks under the floor, %s legs" % ("native" if use_native else "script"), "%.3f m, %s" % [worst, who])
	ZzZombieView.native_legs = native

	var view := ZzZombieView.new()
	add_child(view)
	view.build(&"crawler", 0)
	var deepest := 0.0
	for anim: int in [ZzZombieBody.Anim.IDLE, ZzZombieBody.Anim.WALK, ZzZombieBody.Anim.ATTACK, ZzZombieBody.Anim.GRAB]:
		for i in 32:
			if anim == ZzZombieBody.Anim.WALK:
				view.global_position += -view.global_basis.z * 0.08
			view.present(1.0 / 15.0, anim, 0)
			GaitMeasure.advance_own(view)
			if i >= 8 and i % 3 == 0:
				deepest = maxf(deepest, _arm_in_head(view))
	view.free()
	_check(deepest < ARM_IN_HEAD_MAX, "crawler: its arms stay out of its head", "%.3f m inside" % deepest)
	_finished()


## The lowest skin of the hands and feet of [param kind] walking at [param speed], in metres over the floor.
func _walk_sunk(kind: StringName, speed: float) -> float:
	const STEP := 1.0 / 30.0
	var view := ZzZombieView.new()
	add_child(view)
	view.build(kind, 1)
	var sk := view._skeleton as Skeleton3D
	var mesh := view._mesh as MeshInstance3D
	var low := INF
	for i in 100:
		view.global_position += -view.global_basis.z * speed * STEP
		view.present(STEP, ZzZombieBody.Anim.WALK, 0)
		GaitMeasure.advance_own(view)
		if i < 40 or i % 4 != 0:
			continue
		for surface in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var at := GSNpcGibs.skinned(sk, mesh, arrays)
			var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var per := joints.size() / at.size()
			var part := {}
			for v in at.size():
				var y := (sk.global_transform * at[v]).y
				if y >= low:
					continue
				var best := v * per
				for k in per:
					best = v * per + k if weights[v * per + k] > weights[best] else best
				var j := joints[best]
				if not part.has(j):
					var bone_name := _skin_bone(sk, mesh, j)
					part[j] = _is_part(bone_name, HAND_PARTS) or _is_part(bone_name, FOOT_PARTS)
				if part[j]:
					low = y
	view.free()
	return low


func _skin_bone(skeleton: Skeleton3D, mesh: MeshInstance3D, bind: int) -> String:
	var bone := mesh.skin.get_bind_bone(bind)
	return skeleton.get_bone_name(bone) if bone >= 0 else String(mesh.skin.get_bind_name(bind))


func _is_part(bone_name: String, parts: PackedStringArray) -> bool:
	for part in parts:
		if bone_name.begins_with(part):
			return true
	return false


## How deep, in metres, the arm's skin is inside the head's.
func _arm_in_head(view: Node) -> float:
	var sk := view._skeleton as Skeleton3D
	var mesh := view._mesh as MeshInstance3D
	var scale := sk.global_basis.get_scale().y
	var head := PackedVector3Array()
	var arms := PackedVector3Array()
	for s in mesh.mesh.get_surface_count():
		var arrays := mesh.mesh.surface_get_arrays(s)
		var at := GSNpcGibs.skinned(sk, mesh, arrays)
		var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var per := joints.size() / at.size()
		var part := {}
		for v in at.size():
			for k in per:
				if weights[v * per + k] < 0.6:
					continue
				var j := joints[v * per + k]
				if not part.has(j):
					var bone_name := _skin_bone(sk, mesh, j)
					part[j] = 1 if bone_name == "Head" else (2 if _is_part(bone_name, HAND_PARTS) else 0)
				if part[j] == 1:
					head.append(at[v])
				elif part[j] == 2:
					arms.append(at[v])
	var box := AABB(head[0], Vector3.ZERO)
	for p in head:
		box = box.expand(p)
	var c := box.get_center()
	var dirs := PackedVector3Array()
	for p in head:
		dirs.append((p - c).normalized())
	var worst := 0.0
	for a in arms:
		var r := a.distance_to(c)
		if r > box.size.length() * 0.5:
			continue
		var d := (a - c) / maxf(r, 0.0001)
		var near := -1
		var most := 0.93
		for h in head.size():
			var dot := d.dot(dirs[h])
			if dot > most:
				most = dot
				near = h
		if near >= 0:
			worst = maxf(worst, (head[near].distance_to(c) - r) * scale)
	return worst


## The specials' gear is modelled as separate pieces. A small piece (the kit's shoes are the only large loose
## ones) that touches nothing reads as floating at close range.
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
	var held := _dress_on_head()
	_check(held == 0, "screamer: no dress is carried by the head or jaw (%d vertices)" % held)

	var strips := 0
	var gown: Array = []
	# Its bare feet are a pair: a shoe left on one of them made the left one longer and of other parts.
	var feet: Array[AABB] = [AABB(), AABB()]
	var points: Array[int] = [0, 0]
	for piece: Array in _pieces("strangler"):
		var box := _bounds(piece)
		# The rope's end hangs between the feet, off the floor.
		if box.end.y > 0.5 or box.position.y > 0.1:
			continue
		var side := 0 if box.get_center().x > 0.0 else 1
		feet[side] = box if points[side] == 0 else feet[side].merge(box)
		points[side] += piece.size()
	var mirrored := AABB(Vector3(-feet[1].end.x, feet[1].position.y, feet[1].position.z), feet[1].size)
	_check(points[0] > 0 and points[1] > 0 and absi(points[0] - points[1]) <= 8 \
			and mirrored.position.distance_to(feet[0].position) < 0.01 and mirrored.end.distance_to(feet[0].end) < 0.01,
			"strangler: its feet are a matching pair (%d and %d points, %s and %s)" % [points[0], points[1], feet[0], mirrored])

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


## Vertices of the screamer's dress that move with the head, neck or mouth: it is dragged over the face.
func _dress_on_head() -> int:
	var dress := {}
	for piece: Array in _pieces("screamer"):
		var box := _bounds(piece)
		if box.size.x < 0.95 and box.position.y < 0.5 and box.end.y > 1.2:
			for at: Vector3 in piece:
				dress[Vector3i((at * 10000.0).round())] = true
	var model := (load("res://addons/zz_mutants/zombies/zombie_screamer.glb") as PackedScene).instantiate()
	var skeleton := model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var count := 0
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var per := joints.size() / verts.size()
			for i in verts.size():
				if not dress.has(Vector3i((verts[i] * 10000.0).round())):
					continue
				var head := 0.0
				for slot in per:
					var bone := mesh.skin.get_bind_bone(joints[i * per + slot])
					var bone_name := skeleton.get_bone_name(bone) if bone >= 0 else String(mesh.skin.get_bind_name(joints[i * per + slot]))
					if bone_name in ["Head", "Neck", "BottomMouth", "TopMouth"]:
						head += weights[i * per + slot]
				count += 1 if head > 0.05 else 0
	model.free()
	return count


## The kinds that are a kit body bent by its look: what the look adds or takes away must still read as one body.
func _test_look_shapes() -> void:
	_section("looks: no footless feet, a shield in the hand, no black blotches, no arms through the floor")
	var views := {}
	for kind: StringName in [&"crawler", &"riot", &"ram"]:
		var view := ZzZombieView.new()
		add_child(view)
		view.build(kind, 0)
		views[kind] = view

	var crawler: Node3D = views[&"crawler"]
	var mesh := crawler.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var sk := crawler.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var feet := 0
	var drawn := 0
	for surface in mesh.mesh.get_surface_count():
		var arrays := mesh.mesh.surface_get_arrays(surface)
		var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var per := joints.size() / (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		for i: int in arrays[Mesh.ARRAY_INDEX]:
			drawn += 1
			for slot in per:
				var bone := mesh.skin.get_bind_bone(joints[i * per + slot])
				var bone_name := sk.get_bone_name(bone) if bone >= 0 else String(mesh.skin.get_bind_name(joints[i * per + slot]))
				if bone_name.begins_with("Foot") and weights[i * per + slot] > 0.02:
					feet += 1
	_check(drawn > 0 and feet == 0, "crawler: no shoe is left behind its missing legs (%d foot corners of %d)" % [feet, drawn])

	var riot: Node3D = views[&"riot"]
	riot.present(0.1, ZzZombieBody.Anim.IDLE, 0)
	sk = riot.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var shield: Node3D = null
	for item: MeshInstance3D in sk.find_children("*", "MeshInstance3D", true, false):
		if item.mesh.get_aabb().size.y > 1.0 and item.mesh.get_aabb().size.z < 0.3:
			shield = item
	# How far the hand's foremost point stands out of the panel, over every pose it
	# is carried in: 0 is touching its face.
	var deepest := INF
	var poke := -INF
	var face := -INF
	if shield != null:
		for anim: int in [ZzZombieBody.Anim.IDLE, ZzZombieBody.Anim.WALK, ZzZombieBody.Anim.ATTACK]:
			for step in 24:
				if anim == ZzZombieBody.Anim.WALK:
					riot.global_position += -riot.global_basis.z * 0.11
				riot.present(0.1, anim, 0)
				await get_tree().process_frame
				var skin: MeshInstance3D = riot.find_children("*", "MeshInstance3D", true, false)[0]
				var past := _past_shield(sk, skin, shield, "LowerArm.L")
				face = maxf(face, _past_shield(sk, skin, shield, "Neck"))
				poke = maxf(poke, past)
				deepest = minf(deepest, past)
	_check(poke < 0.02 and deepest > -0.05, "riot: the hand holds the shield from behind (%.3f to %.3f m past it)" % [deepest, poke])
	_check(face < 0.0, "riot: its head stays behind the shield or over it (%.3f m past it)" % face)

	var darkest := 1.0
	for kind: StringName in [&"ram"]:
		var material := (views[kind].find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).material_override as ShaderMaterial
		darkest = (material.get_shader_parameter(&"mark_colour") as Color).v
	_check(darkest >= 0.08, "ram: its hide's patches are a dark hide, not black holes (value %.2f)" % darkest)
	for view: Node in views.values():
		view.queue_free()
	# Long arms reach the floor in these; the bound allows the little a crawler's belly and a fingertip sink.
	for case: Array in [[&"leaper", ZzZombieBody.Anim.IDLE], [&"crawler", ZzZombieBody.Anim.ATTACK], [&"rider", ZzZombieBody.Anim.IDLE]]:
		var low := await _lowest_skin(case[0], case[1])
		_check(low > -0.12, "%s: its arms lie on the floor, not under it (lowest skin %.3f m)" % [case[0], low])
	for kind: StringName in [&"strangler", &"ram", &"spitter", &"brute", &"sleeper", &"screamer"]:
		var low := await _lowest_skin(kind, ZzZombieBody.Anim.IDLE)
		_check(low > -0.05, "%s: standing, its hands and tongue stay above the floor (lowest skin %.3f m)" % [kind, low])
	var stump := ZzZombieView.new()
	add_child(stump)
	stump.build(&"brute", 0)
	stump._legs_gone = 2
	stump.present(0.08, ZzZombieBody.Anim.IDLE, 0)
	_check(stump._want_clip == &"crawl", "brute: legless and still, it lies in the crawl, not its idle (%s)" % stump._want_clip)
	stump.queue_free()
	_finished()


## The drawn shield's middle stays on the middle of the box that stops the shots, standing, walking and swinging.
func _test_shield_on_box() -> void:
	_section("riot: the shield is drawn where its hit box is")
	var def := ZzNpcs.core_def(&"riot", ZzConfig.new())
	var set_node := ZzZombieHitboxes.build(def, float(def.meta.get("height", 1.85)), float(def.meta.get("radius", 0.36)))
	var box_at := (set_node.get_node("Shield") as Node3D).position
	var view := ZzWorldView.view_for(&"riot")
	add_child(view)
	view.build(&"riot", 0)
	var skeleton := view.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var shield: MeshInstance3D = null

	for item: MeshInstance3D in skeleton.find_children("*", "MeshInstance3D", true, false):
		if item.mesh.get_aabb().size.y > 1.0 and item.mesh.get_aabb().size.z < 0.3:
			shield = item

	var furthest := 0.0 if shield != null else INF

	if shield != null:
		for anim: int in [ZzZombieBody.Anim.IDLE, ZzZombieBody.Anim.WALK, ZzZombieBody.Anim.ATTACK]:
			for step in 16:
				view.present(0.1, anim, 0)
				await get_tree().process_frame
				var drawn: AABB = view.global_transform.affine_inverse() * (shield.global_transform * shield.mesh.get_aabb())
				furthest = maxf(furthest, drawn.get_center().distance_to(box_at))

	_check(furthest < 0.06, "riot: its shield's middle stays on its hit box (%.3f m off at most)" % furthest)
	set_node.free()
	view.queue_free()
	_finished()


## Every special and the common body through each of its death clips: skin stays on the floor, heads above all.
func _test_death_floor() -> void:
	_section("death clips: no head or body sinks under the floor")
	var head := INF
	var head_of := ""
	var low := INF
	var low_of := ""

	for def: GSNpcDef in ZzNpcs.builtin(ZzConfig.new()):
		for way: Array in [[&"limp", 0], [&"limp", 1], [&"power_launch", 0]]:
			var view := ZzWorldView.view_for(def.id)
			add_child(view)
			view.build(def.id, 0)
			view.present(0.05, ZzZombieBody.Anim.IDLE, 0)
			view.die(way[0], Vector3.ZERO, way[1])

			for step in 46:
				view.present(0.1, ZzZombieBody.Anim.DEAD, 0)
				await get_tree().process_frame

				if step % 5 != 0:
					continue

				var found := _sunk(view)
				var label := "%s %s/%d" % [def.id, way[0], way[1]]

				# The mutant's legs are its own view's to fold: only its head is judged here.
				if found.x < low and def.id != ZzNpcs.MUTANT:
					low = found.x
					low_of = label

				if found.y < head:
					head = found.y
					head_of = label

			view.queue_free()

	_check(head > -0.08, "no head goes under the floor (lowest %.3f m, %s)" % [head, head_of])
	_check(low > -0.15, "nor any other skin (lowest %.3f m, %s)" % [low, low_of])
	_finished()


## (lowest skin, lowest head-weighted skin) over every skinned mesh of [param view], metres.
func _sunk(view: Node) -> Vector2:
	var out := Vector2(INF, INF)

	for mesh: MeshInstance3D in view.find_children("*", "MeshInstance3D", true, false):
		if mesh.skin == null or mesh.mesh == null or not mesh.is_visible_in_tree():
			continue

		var skeleton := mesh.get_node(mesh.skeleton) as Skeleton3D

		for surface in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var at := GSNpcGibs.skinned(skeleton, mesh, arrays)
			var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var per := joints.size() / maxi(at.size(), 1)
			var to_world := skeleton.global_transform

			for i in at.size():
				var y := (to_world * at[i]).y
				out.x = minf(out.x, y)

				if y >= out.y:
					continue

				var top := 0

				for slot in per:
					if weights[i * per + slot] > weights[i * per + top]:
						top = slot

				var bind := joints[i * per + top]
				var bone := mesh.skin.get_bind_bone(bind)
				var bone_name := skeleton.get_bone_name(bone) if bone >= 0 else String(mesh.skin.get_bind_name(bind))

				if bone_name.begins_with("Head"):
					out.y = y

	return out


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


## The furthest any skin on the bones under `above` stands in front of the shield's bowed panel, in metres.
func _past_shield(skeleton: Skeleton3D, mesh: MeshInstance3D, shield: Node3D, above: String) -> float:
	var arrays := mesh.mesh.surface_get_arrays(0)
	var at := GSNpcGibs.skinned(skeleton, mesh, arrays)
	var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var per := joints.size() / at.size()
	var lower := skeleton.find_bone(above)
	var hand := {}
	for bone in skeleton.get_bone_count():
		var up := skeleton.get_bone_parent(bone)
		while up >= 0 and up != lower:
			up = skeleton.get_bone_parent(up)
		if up == lower:
			hand[skeleton.get_bone_name(bone)] = true
	var into := shield.global_transform.affine_inverse() * skeleton.global_transform
	var most := -INF
	for i: int in arrays[Mesh.ARRAY_INDEX]:
		var on_hand := 0.0
		for slot in per:
			var bone := mesh.skin.get_bind_bone(joints[i * per + slot])
			var bone_name := skeleton.get_bone_name(bone) if bone >= 0 else String(mesh.skin.get_bind_name(joints[i * per + slot]))
			if hand.has(bone_name):
				on_hand += weights[i * per + slot]
		var p: Vector3 = into * at[i]
		if on_hand > 0.5 and absf(p.x) < 0.325 and absf(p.y) < 0.55:
			most = maxf(most, p.z + 0.09 * pow(p.x / 0.325, 2.0))
	return most


## The lowest point of a kind's skin, in metres over its feet, after [param anim] has played for a while.
func _lowest_skin(kind: StringName, anim: int) -> float:
	var view := ZzZombieView.new()
	add_child(view)
	view.build(kind, 0)
	for step in 40:
		view.present(0.08, anim, 0)
		await get_tree().process_frame
	var skeleton := view.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var mesh := view.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var arrays := mesh.mesh.surface_get_arrays(0)
	var at := GSNpcGibs.skinned(skeleton, mesh, arrays)
	var low := INF
	for i: int in arrays[Mesh.ARRAY_INDEX]:
		low = minf(low, (skeleton.global_transform * at[i]).y)
	view.queue_free()
	return low
