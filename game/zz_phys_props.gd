extends RefCounted

## A map's props with physics (`phys_props` in its document): gs-props' [GSPropPhysField] under the map node on both ends,
## the boxes of `solid_props` it takes over, and its drawing once the world's meshes are here. [member field] is null for a map
## without any, or where gs-sim is missing: the props then stay static boxes.

## Metres a second a zombie's blow gives a prop as heavy as a person can push freely.
const BASH_SHOVE := 1.5

## The kind [method ZzGame.explode] gets for a prop's own explosion. gs-props draws and sounds it on every end.
const BLAST_KIND := &"barrel"
## Seconds between two sends: the snapshots' own rate, `ZzGame.NET_SNAPSHOT_RATE`.
const SEND_EVERY := 1.0 / 30.0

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

var _home: Array[Transform3D] = []


static func load_rows(doc: Dictionary) -> Array:  # perf-lint: allow untyped_array a JSON list
	return doc.get("phys_props", [])


## Builds the bodies of [param map]'s document. Before its solid props, which leave out what [method load_solid_rows] does.
func build(map: Node3D, doc: Dictionary, physics: GSPhysicsLayout, authoritative: bool, draw: bool) -> void:  # perf-lint: allow untyped_array a map document's JSON
	clear()
	var rows := load_rows(doc)
	if rows.is_empty() or physics == null or not map.is_inside_tree() or not GSPropPhysField.available():
		return
	var solid: Array = doc.get("solid_props", [])  # perf-lint: allow untyped_array a JSON list
	var stands: Array[Dictionary] = []  # perf-lint: allow untyped_array a map document's JSON
	for row: Dictionary in rows:
		stands.append({"boxes": GSPropPhysField.boxes_of(solid, _parse_drop(row, solid.size()))})
	field = GSPropPhysField.new()
	field.name = "PhysProps"
	field.authoritative = authoritative
	field.draw = draw
	field.send = send
	field.prop_layer = physics.layer_mask(&"prop")
	field.walls = physics.layer_mask(&"world")
	field.prop_mask = field.walls | field.prop_layer | physics.layer_mask(&"barricade") | physics.layer_mask(&"clip") \
		| physics.layer_mask(&"toy")
	map.add_child(field)
	if authoritative:
		var _c := field.exploded.connect(func(_id: int, at: Vector3, damage: float, radius: float, _force: float, by: int) -> void:
			exploded.emit(at, damage, radius, by))
	var _built := field.build(rows, stands)
	for id in rows.size():
		var body := field.body_of(id)
		_home.append(body.transform if body != null else Transform3D.IDENTITY)


func clear() -> void:
	field = null
	_home.clear()


## The document's solid props that stay static: all but the boxes the bodies took over.
func load_solid_rows(doc: Dictionary) -> Array:  # perf-lint: allow untyped_array a JSON list
	return load_undropped(doc) if field != null else doc.get("solid_props", [])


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


## Tells a drawn world to leave these props out of what it draws and collides with. Before it builds any.
func configure_world(world: RefCounted, doc: Dictionary) -> void:  # perf-lint: allow untyped_array a map document's JSON
	if field != null and world.has_method(&"skip_props"):
		var _n: int = world.call(&"skip_props", load_rows(doc))


## Hangs the drawn world's models on the bodies, wherever those are by now.
func attach_drawn(world: RefCounted, doc: Dictionary, slice_msec: int) -> void:  # perf-lint: allow untyped_array a map document's JSON
	var on := field
	if on == null or not on.draw or not world.has_method(&"prop_stand_ins"):
		return
	var stands: Array  # perf-lint: allow untyped_array a JSON list
	if slice_msec > 0:
		stands = await world.call(&"prop_stand_ins_async", GSFrameSlice.new(slice_msec), load_rows(doc))
	else:
		stands = world.call(&"prop_stand_ins", load_rows(doc))
	var here := is_instance_valid(on) and on == field
	for id in stands.size():
		var node := (stands[id] as Dictionary).get("node") as Node3D  # perf-lint: allow untyped_array a map document's JSON
		if node == null:
			continue
		var body: Node3D = on.body_of(id) if here and id < _home.size() else null
		if body == null:
			node.free()
			continue
		node.transform = _home[id].affine_inverse() * node.transform
		body.add_child(node)
	if here:
		var _cut := GSGameShadowRules.trim_props(on)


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
	field.wind = weather.call(&"wind_at", weather.call(&"time")) if weather != null else Vector3.ZERO  # perf-lint: allow dynamic_call once a tick; gs-weather is optional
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
