extends RefCounted

## A map's props with physics: gs-props' [GSPropPhysField] under the map node on both ends, the `solid_props` boxes it takes
## over, and its drawing. [member field] is null for a map without any or without gs-sim: they then stay static boxes. The
## rows are the document's `phys_props` with the map editor's changes on top; [method rebuild] takes one made on a running map.

## Metres a second a zombie's blow gives a prop as heavy as a person can push freely.
const BASH_SHOVE := 1.5

## The kind [method ZzGame.explode] gets for a prop's own explosion. gs-props draws and sounds it on every end.
const BLAST_KIND := &"barrel"
## Seconds between two sends: the snapshots' own rate, `ZzGame.NET_SNAPSHOT_RATE`.
const SEND_EVERY := 1.0 / 30.0
## Who hears `map_phys_changed(map_id, authority)`: gs-game's `HOOK_GROUP`.
const EDITS := &"gs_map_phys"
## The first byte of [method GSPropPhysField.snapshot], gs-sim's `SNAPSHOT`; the second is the epoch.
const SNAPSHOT := 2

## A prop blew up (the server only): the game hurts who is near and credits entity [param by] (0 is nobody).
signal exploded(at: Vector3, damage: float, radius: float, by: int)

var field: GSPropPhysField = null

## The server's way out for what the props have to tell, `(bytes, reliable)`; unset with nobody to tell.
var send := Callable():
	set(value):
		send = value
		if field != null:
			field.send = value

var _unsent := 0.0
## The physics frame the bodies were made in ([method _air]).
var _made_at := 0

var _home: Array[Transform3D] = []

## The drawn or read world the map stands in, kept for a change made on the running map; null before one is attached.
var world: RefCounted = null

var _physics: GSPhysicsLayout = null
var _base := {}
## The document as the editor left it; [member _base] itself without a change.
var _doc := {}
var _authoritative := false
var _draw := false
var _carried := false
## The epoch a rebuilt field starts at, so the clients take its word over the last one's; -1 before any rebuild.
var _epoch := -1
## The client's last snapshot, for a field this end rebuilds after it came.
var _told := PackedByteArray()
var _node: Node3D = null
var _drawn: Node3D = null
var _slice_msec := 0
var _turn := 0


static func load_rows(doc: Dictionary) -> Array:  # perf-lint: allow untyped_array a JSON list
	return doc.get("phys_props", [])


## Builds the bodies of [param map]'s document. Before its solid props, which leave out what [method load_solid_rows] does.
func build(map: Node3D, doc: Dictionary, physics: GSPhysicsLayout, authoritative: bool, draw_props: bool) -> void:  # perf-lint: allow untyped_array a map document's JSON
	clear()
	_base = doc
	_physics = physics
	_authoritative = authoritative
	_draw = draw_props
	_doc = _load_edited()
	map.add_to_group(EDITS)
	_make(map)


# hot-script: hook once an editor change
## The editor changed this map's props: true when the bodies were built anew, so the static boxes and the drawing must follow.
func rebuild(map: Node3D) -> bool:
	if _base.is_empty():
		return false
	var doc := _load_edited()
	if load_rows(doc) == load_rows(_doc):
		_carry()
		return false
	_doc = doc
	if field != null:
		var packet := field.snapshot() if _authoritative else PackedByteArray()
		if packet.size() > 1:
			_epoch = (packet[1] + 1) % 256
		map.remove_child(field)
		field.queue_free()
	_make(map)
	if field == null:
		return true
	if _authoritative and _epoch >= 0:
		var fresh := field.snapshot()
		for _i in posmod(_epoch - fresh[1], 256) if fresh.size() > 1 else 0:
			field.reset()
		if send.is_valid():
			send.call(field.snapshot(), true)  # perf-lint: allow dynamic_call once an editor change
	elif not _told.is_empty():
		var _taken := field.receive(_told)
	return true


func _load_edited() -> Dictionary:  # perf-lint: allow untyped_array a map document's JSON
	var rows := load_rows(_base)
	var edited := GSGameMapLayers.phys_rows(rows, str(_base.get("id", "")), _base.get("solid_props", []), _authoritative)
	if edited == rows:
		return _base
	var doc := _base.duplicate()
	doc["phys_props"] = edited
	return doc


# hot-script: hook once a map build or an editor change, never in a tick
func _make(map: Node3D) -> void:
	field = null
	_home.clear()
	_carried = false
	var rows := load_rows(_doc)
	if rows.is_empty() or _physics == null or not map.is_inside_tree() or not GSPropPhysField.available():
		return
	var solid: Array = _doc.get("solid_props", [])  # perf-lint: allow all a JSON list
	var stands: Array[Dictionary] = []  # perf-lint: allow all a map document's JSON
	for row: Dictionary in rows:
		stands.append({"boxes": GSPropPhysField.boxes_of(solid, _parse_drop(row, solid.size()))})  # perf-lint: allow alloc once a map
	field = GSPropPhysField.new()  # perf-lint: allow alloc once a map
	field.name = "PhysProps"
	field.authoritative = _authoritative
	field.draw = _draw
	field.send = send
	field.prop_layer = _physics.layer_mask(&"prop")
	field.walls = _physics.layer_mask(&"world")
	field.prop_mask = field.walls | field.prop_layer | _physics.layer_mask(&"barricade") | _physics.layer_mask(&"clip") \
		| _physics.layer_mask(&"toy")
	map.add_child(field)
	if _authoritative:
		var _c := field.exploded.connect(func(_id: int, at: Vector3, damage: float, radius: float, _force: float, by: int) -> void:  # perf-lint: allow alloc once a map
			exploded.emit(at, damage, radius, by))
	var _built := field.build(rows, stands)
	_made_at = Engine.get_physics_frames()
	for id in rows.size():
		var body := field.body_of(id)
		_home.append(body.transform if body != null else Transform3D.IDENTITY)
	_carry()


# hot-script: hook once a map build or an editor change, never in a tick
## Hands the editor's own props to their bodies, once a field: the layer may open after the map was built.
func _carry() -> void:
	var map_id := str(_base.get("id", ""))  # perf-lint: allow string_build once a map
	if field == null or _carried or GSGameMapLayers.current(map_id) == null:
		return
	_carried = true
	GSGameMapLayers.carry_phys(field, load_rows(_doc), map_id, _authoritative)


func clear() -> void:
	field = null
	_home.clear()
	world = null
	_base = {}
	_doc = {}
	_carried = false
	_epoch = -1
	_told = PackedByteArray()
	_node = null
	_drawn = null
	_turn += 1


# hot-script: hook two compares a packet
# native-twin: GSSimPropField.receive
## Client: a packet from the server's field, for this end's or for the one [method rebuild] makes next.
func hear(bytes: PackedByteArray) -> void:
	if bytes.size() > 1 and bytes[0] == SNAPSHOT:
		_told = bytes
	elif bytes.size() > 1 and _told.size() > 1 and posmod(bytes[1] - _told[1] - 1, 256) < 127:
		_told = PackedByteArray()
	if field != null:
		var _taken := field.receive(bytes)


## The document's solid props that stay static: all but the boxes the bodies took over.
func load_solid_rows(doc: Dictionary) -> Array:  # perf-lint: allow untyped_array a JSON list
	return load_undropped(doc if _doc.is_empty() else _doc) if field != null else doc.get("solid_props", [])


## Those as one body of boxes, [param put] on their layer; null for a map with no solid props at all.
func build_solid_body(doc: Dictionary, put: Callable) -> StaticBody3D:  # perf-lint: allow untyped_array a map document's JSON
	if (doc.get("solid_props", []) as Array).is_empty():  # perf-lint: allow untyped_array a JSON list
		return null
	var body := StaticBody3D.new()
	body.name = "SolidProps"
	put.call(body)
	var chunks := GSMapShapeChunks.new(body, -1, put)
	for rec: Array in load_solid_rows(doc):  # perf-lint: allow untyped_array a JSON list
		var shape := BoxShape3D.new()
		shape.size = Vector3(rec[3], rec[4], rec[5])
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(float(rec[6]))), Vector3(rec[0], rec[1], rec[2]))
		chunks.add(cs)
	return body


static func _parse_drop(row: Dictionary, count: int) -> PackedInt32Array:  # perf-lint: allow untyped_array a map document's JSON
	var out := PackedInt32Array()
	for d: Variant in row.get("drop", []):
		if int(d) >= 0 and int(d) < count:
			out.append(int(d))
	return out


## `solid_props` without the boxes of props with physics. With [param keep_fixed] the boxes of those nobody can move or
## break stay in: the zombies' graph goes round them.
static func load_undropped(doc: Dictionary, keep_fixed: bool = false) -> Array:  # perf-lint: allow untyped_array a JSON list
	var solid: Array = doc.get("solid_props", [])  # perf-lint: allow untyped_array a JSON list
	var gone := {}
	for row: Dictionary in load_rows(doc):
		if keep_fixed and _load_is_fixed(row.get("phys", {})):
			continue
		for d in _parse_drop(row, solid.size()):
			gone[d] = true
	if gone.is_empty():
		return solid
	var out: Array = []  # perf-lint: allow untyped_array a JSON list
	for i in solid.size():
		if not gone.has(i):
			out.append(solid[i])
	return out


static func _load_is_fixed(phys: Dictionary) -> bool:  # perf-lint: allow untyped_array a map document's JSON
	return float(phys.get("health", 0.0)) <= 0.0 and (bool(phys.get("frozen", false)) or float(phys.get("mass", 0.0)) > 250.0)


## The solid props the zombies' graph is cut by.
static func load_nav_rows(doc: Dictionary) -> Array:  # perf-lint: allow untyped_array a JSON list
	return load_undropped(doc, true) if GSPropPhysField.available() else doc.get("solid_props", [])


## What the graph's cache key gains; nothing for a map without such props, whose cached graphs stay good.
static func make_nav_key(doc: Dictionary) -> Array:  # perf-lint: allow untyped_array a JSON list
	var rows := load_rows(doc)
	return [] if rows.is_empty() else [JSON.stringify(rows).sha256_text(), GSPropPhysField.available()]


## Tells a world to leave these props out of what it draws and collides with. Before it builds any.
func configure_world(from: RefCounted) -> void:
	world = from
	if from.has_method(&"skip_props"):
		var _n: int = from.call(&"skip_props", load_rows(_doc) if field != null else [])


# hot-script: hook once a map build or an editor change, never in a tick
## Draws the props of [member world] under [param node]: the static ones, then the models of the bodies. False when
## [param node] went away meanwhile.
func draw(node: Node3D, slice_msec: int) -> bool:
	_node = node
	_slice_msec = slice_msec
	_turn += 1
	var turn := _turn
	var from := world
	if is_instance_valid(_drawn):
		_drawn.queue_free()
	_drawn = null
	configure_world(from)
	var props: Node3D
	# Sliced only once the world is in the tree (a detached test host builds in one go).
	if slice_msec > 0 and node.is_inside_tree():
		props = await from.call(&"build_props_async", GSFrameSlice.new(slice_msec))  # perf-lint: allow dynamic_call once a map
		if not is_instance_valid(node) or not node.is_inside_tree():
			props.free()
			return false
	else:
		props = from.call(&"build_props")  # perf-lint: allow dynamic_call once a map
	# An edit made meanwhile draws them itself.
	if turn != _turn:
		props.free()
		return is_instance_valid(node)
	# The document's solid boxes collide whether or not the library models came; draw the ones nothing else shows.
	if from.has_method(&"draw_unseen_boxes"):  # perf-lint: allow dynamic_call once a map
		var unseen: Node3D = from.call(&"draw_unseen_boxes", load_solid_rows(_doc))  # perf-lint: allow dynamic_call once a map
		if unseen != null:
			props.add_child(unseen)
	if props.get_child_count() > 0:
		node.add_child(props)
		_drawn = props
		# Props under the client's `prop_shadow_min` cast no sun shadow (gs-game GSGameShadowRules).
		var _cut := GSGameShadowRules.trim_props(props)
	else:
		props.free()
	await _attach_drawn(from, slice_msec if node.is_inside_tree() else 0)
	return is_instance_valid(node)


# hot-script: hook once an editor change
## [method draw] again after [method rebuild]; nothing where the props were never drawn.
func redraw() -> void:
	if world != null and is_instance_valid(_node):
		var _here: bool = await draw(_node, _slice_msec)


## Hangs the drawn world's models on the bodies, wherever those are by now. gs-game draws the editor's own props.
func _attach_drawn(from: RefCounted, slice_msec: int) -> void:
	var on := field
	if on == null or not on.draw or not from.has_method(&"prop_stand_ins"):
		return
	var rows := load_rows(_doc)
	var stands: Array  # perf-lint: allow untyped_array a JSON list
	if slice_msec > 0:
		stands = await from.call(&"prop_stand_ins_async", GSFrameSlice.new(slice_msec), rows)
	else:
		stands = from.call(&"prop_stand_ins", rows)
	var here := is_instance_valid(on) and on == field
	for id in stands.size():
		var node := (stands[id] as Dictionary).get("node") as Node3D  # perf-lint: allow untyped_array a map document's JSON
		if node == null:
			continue
		var body: Node3D = on.body_of(id) if here and id < _home.size() and not (rows[id] as Dictionary).has("layer") else null
		if body == null:
			node.free()
			continue
		node.transform = _home[id].affine_inverse() * node.transform
		body.add_child(node)
	if here:
		var _cut := GSGameShadowRules.trim_props(on)


## The wind on the props now. None until the physics server has stepped the new bodies once: a push before that step goes
## off hundreds of times too hard, so a map that loaded in a storm threw its props at 30 to 150 m/s and broke them.
func _air(weather: Object) -> Vector3:
	if weather == null or Engine.get_physics_frames() <= _made_at + 1:
		return Vector3.ZERO
	return weather.call(&"wind_at", weather.call(&"time"))  # perf-lint: allow dynamic_call once a tick; gs-weather is optional


# native-twin: GSSimPropField.crowd
## The server's one step a tick; every body, zombie and survivor is GSSimPropField's to read.
func step(delta: float, players: Dictionary, zombies: Object, bash: float, weather: Object) -> void:  # perf-lint: allow untyped_array the players by peer
	if field == null:
		return
	var native := field.native()
	if native != null and native.has_method(&"walkers"):  # perf-lint: allow dynamic_call once a tick; an older gs-sim has none
		native.call(&"walkers", players)  # perf-lint: allow dynamic_call once a tick; the class is optional, so named
		if zombies != null:
			native.call(&"crowd", zombies, delta, bash, BASH_SHOVE)  # perf-lint: allow dynamic_call once a tick; the class is optional, so named
	field.wind = _air(weather)
	field.step(delta, PackedVector3Array(), PackedVector3Array(), PackedFloat64Array(), PackedFloat64Array())
	_unsent += delta
	if _unsent >= SEND_EVERY and send.is_valid():
		_unsent = fmod(_unsent, SEND_EVERY)
		field.publish()


# native-twin: GSSimPropField.blast
## An explosion of the game's own pushes, damages and sets off the props it can see. The server's.
func blast(at: Vector3, radius: float, damage: float, by: int) -> void:
	if field != null and field.authoritative:
		field.blast(at, radius, damage, 12.0, by)


## [param heard] `(at, radius, kind)` for every explosion but a prop's own, which gs-props draws and sounds on each end.
static func make_heard(heard: Callable) -> Callable:
	return func(at: Vector3, radius: float, kind: StringName) -> void:
		if kind != BLAST_KIND:
			heard.call(at, radius, kind)


# hot-script: hook once an explosion
## [method blast] and the game's own signal, for whoever draws, throws or tells it.
func blast_in(game: Node, at: Vector3, radius: float, damage: float, by: int, kind: StringName) -> void:
	blast(at, radius, damage, by)
	game.emit_signal(&"exploded", at, radius, kind)  # perf-lint: allow dynamic_call once an explosion


# native-twin: GSSimSightRay.reached
## Those of [param who] (zombies or survivors) an explosion at [param at] reaches: all, or with [param walled] only those
## whose chest no wall hides.
func reached(game: Node3D, at: Vector3, who: Array, walled: bool) -> Array:  # perf-lint: allow untyped_array zombies or survivors
	if not walled or who.is_empty():
		return who
	var physics: GSPhysicsLayout = game.get(&"physics")  # perf-lint: allow dynamic_call once an explosion
	var rays: RefCounted = game.get(&"sight_rays")  # perf-lint: allow dynamic_call once an explosion
	return rays.call(&"reached", game.get_world_3d().direct_space_state, physics.layer_mask(&"world"), at, who)  # perf-lint: allow all once an explosion


## A new round: every prop back where the map has it.
func reset() -> void:
	if field != null:
		field.reset()
