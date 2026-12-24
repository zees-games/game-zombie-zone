extends RefCounted

## The real match's `deaths` clip (`tools/real_match.sh --clips deaths`): zombies, mutants and a bot survivor killed one after another in front
## of a camera of their own. Each kill prints a `REALMATCH {...}` line (ragdoll_watch.gd) and films a clip,
## deaths_<case>, that the shot tool turns into a sheet and an mp4.

const ZzNpcs := preload("../game/zz_npcs.gd")
const GSNpcGibs := preload("../addons/gs_npc/view/gs_npc_gibs.gd")
const Watch := preload("ragdoll_watch.gd")

## case, kind, limbs taken by the killing hit, limbs taken half a second before, seconds it runs first
const CASES: Array[Array] = [
	["common_body", ZzNpcs.COMMON, [], [], 0.0], ["common_running", ZzNpcs.COMMON, [], [], 1.2],
	["common_head", ZzNpcs.COMMON, [&"head"], [], 0.4], ["common_arm", ZzNpcs.COMMON, [&"armL"], [], 0.4],
	["common_leg", ZzNpcs.COMMON, [&"legR"], [], 0.4], ["common_arm_before", ZzNpcs.COMMON, [], [&"armR"], 0.6],
	["brute_arm", ZzNpcs.BRUTE, [&"armL"], [], 0.4], ["brute_head", ZzNpcs.BRUTE, [&"head"], [], 0.4],
	["bloater", ZzNpcs.BLOATER, [], [], 0.4], ["leaper_running", ZzNpcs.LEAPER, [], [], 0.8], ["strangler_head", ZzNpcs.STRANGLER, [&"head"], [], 0.4],
	["mutant", ZzNpcs.MUTANT, [], [], 0.6], ["mutant_gun", ZzNpcs.MUTANT, [], [&"gunL"], 0.6], ["parasite_host", &"parasite_host", [], [], 0.6],
]
const AHEAD := 5.0
const FALL_STEPS := 300
const EVERY := 10
const SHOTS := 24
const SIZE := Vector2i(960, 540)

var _host: GSGameRealMatch
var _view: SubViewport
var _shots := 0
var _made: GSPlayerRagdoll = null
var _lost: Array = []


func _init(host: GSGameRealMatch) -> void:
	_host = host


func run(item: String) -> void:
	var game: Node = _host.client.get("game")
	var world: Node = _host.client.get("world_view")
	var me: Node3D = game.survivors()[0]
	game.horde.director.enabled = false
	for who: Node in game.survivors():
		who.health.invulnerable = true
	var dir := "%s/%s/_frames/deaths" % [_host.out_dir, item]
	_view = _host._view()
	_view.size = SIZE
	world.ragdolls.spawned.connect(func(made: GSPlayerRagdoll) -> void: _made = made)
	var level: Variant = load("res://addons/gs_player_char/gs_player_char_api.gd").get("LEVEL")
	print("REALMATCH ", JSON.stringify({"clip": "deaths", "item": item, "gs_player_char_level": level, "ragdoll_cap": world.ragdolls.cap()}))
	for entry: Array in CASES:
		await _zombie(entry, game, world, me, dir)
	await _survivor(game, world, me, dir)
	_view.queue_free()


func _zombie(entry: Array, game: Node, world: Node, me: Node3D, dir: String) -> void:
	var ahead := -me.global_basis.z
	var far := AHEAD + 5.0 * float(entry[4])
	var at: Vector3 = game.horde.snap_to_nav(me.global_position + Vector3(ahead.x, 0.0, ahead.z).normalized() * far)
	var npc: GSNpcInstance = game.horde.spawner.spawn(entry[1], at, &"test")
	if npc == null:
		_say(entry[0], {"status": "not spawned"})
		return
	# The bots shoot what they see: nothing but this script kills it.
	var health := npc.node.get_node(^"Health") as GSHealth
	health.invulnerable = true
	await _steps(6 + int(float(entry[4]) * 60.0))
	if not npc.is_alive() or not world._zombies.has(npc.instance_id):
		_say(entry[0], {"status": "gone before the kill"})
		return
	var view: Node3D = world._zombies[npc.instance_id]["view"]
	var push: Vector3 = (npc.node.global_position - me.global_position).normalized()
	for limb: StringName in entry[3]:
		var _early: StringName = npc.node.limbs.hit_limb(limb, npc.node.chest(), 99999.0, push * 4.0)
	if not (entry[3] as Array).is_empty():
		await _steps(30)
	var speed := Vector3(npc.node.velocity).length()
	_made = null
	_shots = 0
	var alive_from := npc.node.global_position as Vector3
	for limb: StringName in entry[2]:
		var _late: StringName = npc.node.limbs.hit_limb(limb, npc.node.chest(), 99999.0, push * 4.0)
	_lost = (view._skeleton as Skeleton3D).get_meta(GSNpcGibs.COLLAPSED, []) if view.get("_skeleton") != null else []
	_lost = _lost.duplicate()
	health.invulnerable = false
	if npc.is_alive():
		var hit := GSDamage.make(me.entity_id, game.horde.entity_id_for(npc), 99999.0, game.combat.damage_type(&"strike"))
		hit.tick = game.current_tick()
		hit.direction = push
		hit.point = npc.node.chest()
		var _applied: Variant = game.combat.apply_damage(hit)
	await _follow(entry[0], alive_from, speed, view, dir)


func _survivor(game: Node, world: Node, me: Node3D, dir: String) -> void:
	for who: Node in game.survivors():
		if who == me or not who.is_alive() or who.figure == null:
			continue
		who.place_at(game.horde.snap_to_nav(me.global_position - me.global_basis.z * AHEAD), 0.0)
		await _steps(20)
		who.health.invulnerable = false
		who.incaps = game.config.max_incaps
		_made = null
		_lost = []
		_shots = 0
		var from: Vector3 = who.feet()
		var speed: float = who.controller.state.velocity.length()
		var hit := GSDamage.make(0, who.entity_id, 99999.0, game.combat.damage_type(&"strike"))
		hit.tick = game.current_tick()
		hit.direction = Vector3(0.0, 0.0, 1.0)
		var _applied: Variant = game.combat.apply_damage(hit)
		await _follow("survivor", from, speed, null, dir)
		return
	_say("survivor", {"status": "no bot with a figure"})


## Films and measures what fell at [param from]: a ragdoll, or the view playing its death.
func _follow(name: String, from: Vector3, speed: float, view: Node3D, dir: String) -> void:
	var clip := "%s_%s" % [dir, name]
	DirAccess.make_dir_recursive_absolute(clip)
	var waited := 0
	while _made == null and waited < 20:
		await _host.physics_frame
		waited += 1
	var floor_y := _floor(from)
	var cam := _view.get_child(0) as Camera3D
	var side := _open_side(from + Vector3.UP * 0.9)
	var watch: Watch = null
	if _made != null:
		watch = Watch.new(_made, _lost, floor_y)
	var lowest := INF
	for i in FALL_STEPS:
		if watch != null and not is_instance_valid(watch.body):
			break
		var at := from + Vector3.UP * 0.5
		if watch != null:
			at = watch.body.centre()
			watch.step()
		elif is_instance_valid(view):
			lowest = minf(lowest, _lowest_bone(view) - floor_y)
		_host._aim(cam, at + side, at)
		if i % EVERY == 0 and _shots < SHOTS:
			await RenderingServer.frame_post_draw
			_host._save(clip, "f", _shots, _view)
			_shots += 1
		await _host.physics_frame
	if watch == null:
		_say(name, {"status": "death clip, no ragdoll", "drawn": is_instance_valid(view), "lowest_bone": snappedf(lowest, 0.01),
			"ends_at": snappedf(_lowest_bone(view) - floor_y, 0.01) if is_instance_valid(view) else INF, "lost": _lost.size()})
		return
	var out := watch.report()
	out["alive_speed"] = snappedf(speed, 0.01)
	_say(name, out)


func _say(name: String, facts: Dictionary) -> void:
	facts["death"] = name
	print("REALMATCH ", JSON.stringify(facts))


func _steps(count: int) -> void:
	for _i in count:
		await _host.physics_frame


func _lowest_bone(view: Node3D) -> float:
	var skeleton := view.get("_skeleton") as Skeleton3D
	var low := INF
	if skeleton != null:
		for bone in skeleton.get_bone_count():
			low = minf(low, (skeleton.global_transform * skeleton.get_bone_global_pose(bone)).origin.y)
	return low


func _floor(at: Vector3) -> float:
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.6, at + Vector3.DOWN * 6.0, _host.client.get("game").world_mask())
	var hit := _host.root.world_3d.direct_space_state.intersect_ray(ray)
	return (hit["position"] as Vector3).y if not hit.is_empty() else at.y


## Of eight sides, the camera's offset with the most open air.
func _open_side(at: Vector3) -> Vector3:
	var best := Vector3(3.0, 1.0, 0.0)
	var most := -1.0
	for i in 8:
		var way := Vector3(3.2, 1.1, 0.0).rotated(Vector3.UP, TAU * i / 8.0)
		var ray := PhysicsRayQueryParameters3D.create(at, at + way, _host.client.get("game").world_mask())
		var hit := _host.root.world_3d.direct_space_state.intersect_ray(ray)
		var open := way.length() if hit.is_empty() else at.distance_to(hit["position"]) - 0.3
		if open > most + 0.05:
			most = open
			best = way.normalized() * open
	return best
