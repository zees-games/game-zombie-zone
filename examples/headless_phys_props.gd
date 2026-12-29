extends "headless_net.gd"

## A map's physics props and explosive barrels, over both ends: a real gun sets a barrel off, walls stop the blast, one
## barrel sets off the next, a zombie tears at the prop in its way, and the client sees what the server does. The rows are
## put on the practice street, so this needs no maps pack; [method _test_a_converted_map] takes a converted one when it is here.

const PHYS_SECTIONS := 13
const PHYS_CHECKS := 60
const CONVERTED := &"zm_day_lego"

const LAYERS := "user://phys_props_layers"
const PropPhys := preload("res://addons/gs_game/core/gs_game_map_phys.gd")

const BARREL := 0
const NEXT_BARREL := 1
const CRATE := 2
const ALLEY_BARREL := 3
const BLOCK := 4

var _blasts: Array[Vector3] = []
var _kills := 0


func _run() -> void:
	var errors := EngineErrors.new()
	OS.add_logger(errors)
	print("zombiezone's physics props")
	print("")
	if await _build():
		await _test_a_client_joins()
		await _test_a_map_that_loads_in_a_storm()
		await _test_the_props_are_built()
		await _test_a_push_reaches_the_client()
		# Before any barrel or gun: the barricade is in their line of fire.
		await _test_a_zombie_tears_at_a_barricade()
		await _test_a_wall_shields()
		await _test_a_shot_barrel_explodes()
		await _test_a_joiner_is_told()
		await _test_a_new_round()
		await _test_the_map_editor_changes_props()
		await _test_a_converted_map()
	OS.remove_logger(errors)
	var seen := errors.seen()
	_section("the engine")
	_check(seen.is_empty(), "the engine reported no error over the whole run", "%d: %s" % [seen.size(), ", ".join(seen.slice(0, 3))])
	_finished()
	_report_sections(_sections_entered, _sections_finished, PHYS_SECTIONS, PHYS_CHECKS)


## Only the suite's own zombies: one at a random spot could tear at the barricade or shove the crate before their tests.
func _make_game(server: bool, parent: Node) -> ZzGame:
	var game := super(server, parent)
	game.config.director_enabled = false
	game.config.wanderer_density = 0.0
	game.config.sleepers_enabled = false
	return game


static func _barrel(at: Vector3, index: int) -> Dictionary:
	return {"model": "models/props_c17/oildrum001_explosive.mdl", "at": [at.x, at.y, at.z], "yaw": 0.0, "scale": 1.0,
		"phys": {"kind": "physics", "mass": 40.0, "health": 25.0, "material": "metal", "frozen": false,
			"explode": {"damage": 200.0, "radius": 6.0, "force": 12.0}}, "drop": [index]}


static func _box(at: Vector3, index: int, mass: float, health: float) -> Dictionary:
	return {"model": "models/props_junk/wood_crate001a.mdl", "at": [at.x, at.y, at.z], "yaw": 0.0, "scale": 1.0,
		"phys": {"kind": "physics", "mass": mass, "health": health, "material": "wood", "frozen": false}, "drop": [index]}


## The practice street with a pair of barrels, a crate, a barrel in the alley and a barricade right across the street.
static func _document() -> Dictionary:
	var doc := ZzCatalogue.practice().duplicate(true)
	doc["solid_props"] = [
		[0.0, 0.42, 20.0, 0.54, 0.84, 0.54, 0.0], [0.0, 0.42, 23.0, 0.54, 0.84, 0.54, 0.0], [-5.0, 0.5, 14.0, 1.0, 1.0, 1.0, 0.0],
		[11.0, 0.42, 16.0, 0.54, 0.84, 0.54, 0.0], [0.0, 1.25, 28.4, 17.6, 2.5, 0.8, 0.0], [-8.0, 0.5, 18.0, 0.5, 1.0, 0.5, 0.0]]
	doc["phys_props"] = [_barrel(Vector3(0.0, 0.0, 20.0), 0), _barrel(Vector3(0.0, 0.0, 23.0), 1), _box(Vector3(-5.0, 0.0, 14.0), 2, 25.0, 60.0),
		_barrel(Vector3(11.0, 0.0, 16.0), 3), _box(Vector3(0.0, 0.0, 28.4), 4, 400.0, 120.0)]
	return doc


func _field(game: ZzGame) -> GSPropPhysField:
	return game.map.phys_props.field


func _gone(game: ZzGame, id: int) -> bool:
	return bool(_field(game).native().call(&"is_gone", id))


func _at(game: ZzGame, id: int) -> Vector3:
	return _field(game).body_of(id).position


func _zombie(at: Vector3) -> GSNpcInstance:
	return _server_game.horde.spawner.spawn(ZzNpcs.COMMON, at, &"test", Basis.IDENTITY)


func _shoot(at: Vector3, pulls: int) -> void:
	for _pull in pulls:
		var command := _aim_at(_server_me(), at)
		command.set_button(ZzNetCommand.BUTTON_FIRE, true)
		await _steps(2, command)
		await _steps(12, _aim_at(_server_me(), at))


## Then still air for the rest of the suite: a round rolls its own weather, and a storm moves what the other tests stand by.
func _test_a_map_that_loads_in_a_storm() -> void:
	_section("a map that loads in a storm keeps its props")
	_wind(26.0)
	var _built := _server_game.build_map(ZzMapDoc.validate(_document()).value)
	var top := 0.0
	for _i in 8:
		await _steps(1)
		top = maxf(top, _field(_server_game).body_of(BLOCK).linear_velocity.length())
	_check(top > 0.05 and top < 13.0, "the storm shoves the barricade and does not throw it", "%.2f m/s" % top)
	_check(not _gone(_server_game, BLOCK), "and it is whole")
	_wind(0.0)
	_finished()


func _wind(speed: float) -> void:
	_server_game.weather.put("sv_wind_speed", str(speed))
	_server_game.weather.roll(true)


func _test_the_props_are_built() -> void:
	_section("both ends build the bodies, and the boxes they replace are gone")
	var checked := ZzMapDoc.validate(_document())
	_check(checked.ok, "the document is taken", "" if checked.ok else checked.error.message)
	var built := _server_game.build_map(checked.value)
	await _steps(20)
	_check(built.ok and _field(_server_game) != null and _field(_client_game) != null, "a field on the server and one on the client")
	if _field(_server_game) == null or _field(_client_game) == null:
		return
	_check(_field(_server_game).bodies().size() == 5 and _field(_client_game).bodies().size() == 5, "five props each",
		"%d and %d" % [_field(_server_game).bodies().size(), _field(_client_game).bodies().size()])
	var kept: int = _server_game.map.phys_props.load_solid_rows(_server_game.map_doc).size()
	_check(kept == 1, "of six solid boxes one stays static", str(kept))
	_check(_server_game.map.phys_props.load_nav_rows(_server_game.map_doc).size() == 1, "and the zombies' graph is cut by that one only")
	var _b := _field(_server_game).exploded.connect(func(_id: int, at: Vector3, _d: float, _r: float, _f: float, _by: int) -> void: _blasts.append(at))
	var _k := _server_game.zombie_killed.connect(func(_kind: StringName, by: StringName, _head: bool) -> void:
		if by == _me():
			_kills += 1)
	_finished()


func _test_a_push_reaches_the_client() -> void:
	_section("a survivor walks a crate along, and it moves on the client too")
	_server_me().place_at(Vector3(-5.0, 0.05, 15.6), 0.0)
	var from := _at(_server_game, CRATE)
	var command := GSFpsCommand.new()
	command.move = Vector2(0.0, 1.0)
	await _steps(60, command)
	await _steps(30)
	var moved := _at(_server_game, CRATE).distance_to(from)
	var apart := _at(_server_game, CRATE).distance_to(_at(_client_game, CRATE))
	_check(moved > 0.3, "the crate was pushed", "%.2f m, survivor at %s" % [moved, _server_me().feet()])
	_check(apart < 0.1, "and stands in the same place on the client", "%.2f m apart" % apart)
	_finished()


func _test_a_zombie_tears_at_a_barricade() -> void:
	_section("a zombie behind a prop tears it down instead of standing there")
	_server_me().place_at(Vector3(0.0, 0.05, 12.0), 0.0)
	var npc := _zombie(Vector3(2.0, 0.0, 34.0))
	await _steps(4)
	npc.brain.call(&"force_target", _server_me().player_id)
	var before: float = _field(_server_game).native().call(&"health_of", BLOCK)
	var z0 := _at(_server_game, BLOCK).z
	_check(is_equal_approx(before, 120.0), "the barricade is whole", "%.0f" % before)
	var posed := false
	var ticks := 0
	while ticks < SERVER_TICK_RATE * 40 and npc.is_alive() and npc.position().z > 25.0:
		await _step()
		if not npc.is_alive():
			break
		var body := npc.node as ZzZombieBody
		posed = posed or (body.at_prop and body.wish == Vector3.ZERO and body.anim == ZzZombieBody.Anim.ATTACK)
		ticks += 1
	var left: float = 0.0 if _gone(_server_game, BLOCK) else _field(_server_game).native().call(&"health_of", BLOCK)
	_check(posed, "it was held up by the prop, and stood swinging at it")
	_check(left < before or absf(_at(_server_game, BLOCK).z - z0) > 0.5, "the prop was hurt or shoved",
		"health %.0f to %.0f" % [before, left])
	_check(npc.is_alive(), "the stuck rescue left it to its work")
	_check(npc.is_alive() and npc.position().z <= 25.0, "and it came through", "%s after %.1f s" % [npc.position(), float(ticks) / SERVER_TICK_RATE])
	if npc.is_alive():
		_hurt_npc(npc, 100000.0)
	await _steps(4)
	_finished()


func _test_a_wall_shields() -> void:
	_section("a barrel in the alley hurts who can see it, not who is behind the wall")
	var open := _zombie(Vector3(13.5, 0.0, 16.0))
	var hidden := _zombie(Vector3(8.0, 0.0, 12.5))
	await _steps(2)
	_field(_server_game).hurt(ALLEY_BARREL, 100.0, _server_me().entity_id)
	await _steps(6)
	_check(_blasts.size() == 1 and _gone(_server_game, ALLEY_BARREL), "it blew up once", str(_blasts))
	_check(not open.is_alive(), "the zombie beside it is dead")
	_check(hidden.is_alive(), "the one round the corner is not")
	if hidden.is_alive():
		_hurt_npc(hidden, 100000.0)
	await _steps(4)
	_finished()


func _test_a_shot_barrel_explodes() -> void:
	_section("a real gun sets a barrel off, and that one the next")
	_blasts.clear()
	_kills = 0
	_server_me().place_at(Vector3(0.0, 0.05, 9.0), 0.0)
	var npc := _zombie(Vector3(1.8, 0.0, 20.5))
	var far := _server_me().health.health
	await _steps(4)
	var health: float = _field(_server_game).native().call(&"health_of", BARREL)
	await _shoot(Vector3(0.0, 0.45, 20.0), 6)
	await _steps(30)
	_check(is_equal_approx(health, 25.0), "a whole barrel before", "%.0f" % health)
	_check(_gone(_server_game, BARREL), "six pulls at it and it is gone", "health %.1f" % float(_field(_server_game).native().call(&"health_of", BARREL)))
	_check(_gone(_server_game, NEXT_BARREL) and _blasts.size() == 2, "it set off the one three metres on", str(_blasts))
	_check(not npc.is_alive() and _kills >= 1, "the zombie beside it is the shooter's kill",
		"%d credited, alive %s at %s with %.0f health, blasts at %s" % [_kills, npc.is_alive(), npc.position(), npc.health, _blasts])
	_check(is_equal_approx(_server_me().health.health, far), "eleven metres off the shooter is unhurt")
	_check(_gone(_client_game, BARREL) and _gone(_client_game, NEXT_BARREL), "both are gone on the client")
	_finished()


func _test_a_joiner_is_told() -> void:
	_section("somebody who joins later is told where they all are")
	_field(_client_game).reset()
	# A client puts its copies home on its next drawn frame.
	await get_tree().process_frame
	await get_tree().process_frame
	var reset_there := not _gone(_client_game, BARREL)
	ZzNetBridge.ZzEventsProps.tell(_server_bridge, CLIENT_PEER)
	await _steps(30)
	_check(reset_there and _gone(_client_game, BARREL) and not _gone(_client_game, CRATE), "the snapshot takes away what is gone and no more",
		"home %s, barrel gone %s, crate gone %s" % [reset_there, _gone(_client_game, BARREL), _gone(_client_game, CRATE)])
	_check(_at(_server_game, CRATE).distance_to(_at(_client_game, CRATE)) < 0.1, "and puts the crate where it was pushed")
	_finished()


func _test_a_new_round() -> void:
	_section("a reset puts every prop back on both ends")
	_server_game.map.phys_props.reset()
	await _steps(30)
	_check(not _gone(_server_game, BARREL) and not _gone(_client_game, BARREL) and not _gone(_client_game, ALLEY_BARREL), "the barrels are back")
	_check(_at(_server_game, CRATE).distance_to(Vector3(-5.0, 0.0, 14.0)) < 0.6 and _at(_client_game, CRATE).distance_to(_at(_server_game, CRATE)) < 0.1,
		"and the crate is home", str(_at(_client_game, CRATE)))
	_finished()


## One end's map layer, as gs-game's netcode attaches it; the wire between the two is that addon's suite.
func _layers(net: GSNetManager, map_id: String) -> GSGameMapLayers:
	var node := GSGameMapLayers.new()
	node.dir = LAYERS
	node.save_delay = -1.0
	node._net = net
	if not net.is_server:
		node.layer.map_id = map_id
	net.add_child(node)
	return node


## The same ops on both ends, the server's first.
func _edit(layers: Array[GSGameMapLayers], ops: Array) -> bool:
	var ok := true
	for one in layers:
		ok = one.layer.apply_ops(ops).ok and ok
	await _steps(30)
	return ok


static func _op(row: Dictionary, index: int, phys: Variant, box: Dictionary = {}) -> Dictionary:
	var item := {"model": row["model"], "at": row["at"], "index": index, "phys": phys}
	if not box.is_empty():
		item["row"] = {"yaw": 0.0, "box": box}
	return {"op": "set", "kind": "map_props", "id": "prop-%d" % index, "item": item}


## What a ray down at [param at] meets on [param game]'s map.
func _under(game: ZzGame, at: Vector3) -> Object:
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 3.0, at + Vector3.UP * 0.1)
	return game.get_world_3d().direct_space_state.intersect_ray(ray).get("collider")


func _test_the_map_editor_changes_props() -> void:
	_section("the map editor changes props on the running map")
	var map_id := String(_server_game.map.id())
	DirAccess.remove_absolute(GSGameMapLayers.file_in(LAYERS, map_id))
	var doc := _document()
	for i in (doc["phys_props"] as Array).size():
		doc["phys_props"][i]["prop"] = i
	var layers: Array[GSGameMapLayers] = [_layers(_server_net, map_id), _layers(_client_net, map_id)]
	var built := _server_game.build_map(ZzMapDoc.validate(doc).value)
	_check(built.ok and layers[0].open(map_id).ok, "the map is laid out with its layer open")
	await _steps(30)
	var rows: Array = doc["phys_props"]
	var plain := {"model": "models/props_junk/wood_crate001a.mdl", "at": [-8.0, 0.0, 18.0]}
	var post := Vector3(-8.0, 0.0, 18.0)
	var barrel := Vector3(0.0, 0.0, 20.0)
	_check(_under(_server_game, barrel) is RigidBody3D and _under(_server_game, post) is StaticBody3D, "a barrel moves and a post is static")
	var boom: Variant = PropPhys.edited(PropPhys.edited(null, "phys_on", true), "phys_explode", true)
	var ops := [_op(rows[BARREL], BARREL, false), _op(plain, 9, boom, {"centre": [-8.0, 0.5, 18.0], "size": [0.5, 1.0, 0.5], "yaw": 0.0})]
	_check(await _edit(layers, ops), "the barrel is made static, the post physical and explosive")
	for game: ZzGame in [_server_game, _client_game]:
		var end := "server" if game == _server_game else "client"
		_check(_field(game).bodies().size() == 5 and _under(game, barrel) == game.map.world_props, "%s: the barrel is a static box" % end, str(_under(game, barrel)))
		_check(_under(game, post) == _field(game).body_of(4), "%s: the post is a body, with no wall left behind" % end, str(_under(game, post)))
	_blasts.clear()
	var _b := _field(_server_game).exploded.connect(func(_id: int, at: Vector3, _d: float, _r: float, _f: float, _by: int) -> void: _blasts.append(at))
	var pushed := _at(_server_game, 1)
	_field(_server_game).push(1, Vector3(0.0, 0.0, -120.0))
	await _steps(40)
	_check(_at(_server_game, 1).distance_to(pushed) > 0.1 and _at(_client_game, 1).distance_to(_at(_server_game, 1)) < 0.2, "the client follows the rebuilt bodies", "%s %s" % [_at(_client_game, 1), _at(_server_game, 1)])
	await _shoot(post, 12)
	await _steps(20)
	_check(_blasts.size() > 0 and _gone(_server_game, 4) and _gone(_client_game, 4), "shot, the post explodes on both ends", str(_blasts))

	var placed := str(layers[0].layer.add_prop("crate", Vector3(-5.0, 1.0, 18.0)).value)
	var item: Dictionary = layers[0].layer.table("props")[placed].duplicate(true)
	item["phys"] = PropPhys.edited(null, "phys_on", true)
	_check(await _edit(layers, [{"op": "set", "kind": "props", "id": placed, "item": item}]), "a placed crate takes physics")
	_check(_field(_server_game).row_of(5).get("layer") == placed and _field(_client_game).row_of(5).get("layer") == placed, "it is a body on both ends")
	_check(layers[0].save().ok, "the layer saves")
	for one in layers:
		one.free()
	var saved := GSGameMapLayers.phys_rows(rows, map_id, doc["solid_props"], true, LAYERS)
	_check(saved.size() == 6 and saved[4]["prop"] == 9 and (saved[4]["phys"] as Dictionary).has("explode") and saved[5]["layer"] == placed, "and read back from disk has every change")

	layers = [_layers(_server_net, map_id), _layers(_client_net, map_id)]
	_check(layers[0].open(map_id).ok, "a server that opens it again has them")
	var _same := layers[1].layer.apply_ops(ops + [{"op": "set", "kind": "props", "id": placed, "item": item}])
	var _again := _server_game.build_map(ZzMapDoc.validate(doc).value)
	await _steps(30)
	_check(_field(_client_game).bodies().size() == 6 and _under(_server_game, barrel) == _server_game.map.world_props and not _gone(_server_game, 4), "on the map launched again the barrel is still static, the post whole", "%d %s" % [_field(_client_game).bodies().size(), _under(_server_game, barrel)])
	_check(await _edit(layers, [{"op": "unset", "kind": "map_props", "id": "prop-0"}]) and _under(_server_game, barrel) is RigidBody3D and _under(_client_game, barrel) is RigidBody3D,
		"undone, the barrel has physics again on both ends", "%s %s" % [_under(_server_game, barrel), _under(_client_game, barrel)])
	for one in layers:
		one.free()
	DirAccess.remove_absolute(GSGameMapLayers.file_in(LAYERS, map_id))
	_finished()


## A converted map from the maps pack: skipped without one, or with one from before its props had physics.
func _test_a_converted_map() -> void:
	_section("a converted map's own barrel")
	var doc: Dictionary = _server_game.catalogue.doc(CONVERTED) if _server_game.catalogue.maps.has(CONVERTED) else {}
	if (doc.get("phys_props", []) as Array).is_empty():
		for note: String in ["the client has every prop of it", "one shot and it is gone on both ends"]:
			_check(true, "%s (no %s with physics props here, skipped)" % [note, CONVERTED])
		_finished()
		return
	var built := _server_game.build_map(doc)
	await _steps(30)
	var rows: Array = doc["phys_props"]
	var id := -1
	for i in rows.size():
		if (rows[i]["phys"] as Dictionary).has("explode"):
			id = i
			break
	print("  %d physics props, barrel %d" % [rows.size(), id])
	_check(built.ok and _field(_client_game) != null and _field(_client_game).bodies().size() == rows.size(), "the client has every prop of it")
	_blasts.clear()
	var _b := _field(_server_game).exploded.connect(func(_id: int, at: Vector3, _d: float, _r: float, _f: float, _by: int) -> void: _blasts.append(at))
	var at := _field(_server_game).body_of(id).global_position + Vector3.UP * 0.4
	var shot := GSShot.make(&"test", _server_me().entity_id, _server_game.current_tick(), 0)
	shot.weapon_id = &"zz_m4"
	shot.origin = at + Vector3(0.0, 3.0, 0.0)
	shot.direction = Vector3.DOWN
	shot.damage = 60.0
	shot.damage_type = _server_game.combat.damage_type(&"strike")
	shot.max_range = 20.0
	shot.scatter()
	var _resolved: GSShot = _server_game.combat.resolve_shot(shot)
	await _steps(30)
	print("  blasts: %s" % str(_blasts))
	_check(_gone(_server_game, id) and _gone(_client_game, id) and not _blasts.is_empty(), "one shot and it is gone on both ends")
	_finished()
