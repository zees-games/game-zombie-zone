extends RefCounted

const ZzEvents := preload("zz_events.gd")

## The one world message of [ZzEvents]' wire (Kind.WORLD): a 2 bit part, then that part's body. A disaster
## record is the natural-disasters addon's dictionary as bytes, a weather one GSSimMatchWeather's snapshot.

const DISASTER := 0
const BULLET := 1
const BULLET_END := 2
const WEATHER := 3
const DISASTER_BYTES := 1024
const BULLET_SPEED := 1500.0


# hot-script: thin wire glue, one call per event, as the rest of ZzEvents
static func write_bullet(id: int, owner_id: int, weapon_id: StringName, origin: Vector3, velocity: Vector3) -> PackedByteArray:
	var w := ZzEvents._w()
	w.write_uint(BULLET, 2)
	w.write_varint(id)
	w.write_varint(owner_id)
	w.write_string(String(weapon_id), ZzEvents.ID_BYTES)
	ZzEvents._pos(w, origin)
	w.write_vector3_range(velocity, -BULLET_SPEED, BULLET_SPEED, 16)
	return w.to_bytes()


# hot-script: thin wire glue, one call per event, as the rest of ZzEvents
static func write_bullet_end(id: int) -> PackedByteArray:
	var w := ZzEvents._w()
	w.write_uint(BULLET_END, 2)
	w.write_varint(id)
	return w.to_bytes()


# hot-script: thin wire glue, one call per event, as the rest of ZzEvents
static func _serve_bullets(bridge: Node) -> void:
	var sim: Variant = bridge.get(&"game").ballistics  # perf-lint: allow all signal hookup at serve, or one decode per event
	if sim == null or sim.bridge == null:
		return
	sim.bridge.bullet_spawned.connect(func(id: int, owner_id: int, weapon_id: StringName, origin: Vector3, velocity: Vector3) -> void:
		bridge.call(&"_broadcast", ZzEvents.Kind.WORLD, write_bullet(id, owner_id, weapon_id, origin, velocity)))  # perf-lint: allow all signal hookup at serve, or one decode per event
	var ended := func(id: int) -> void:
		bridge.call(&"_broadcast", ZzEvents.Kind.WORLD, write_bullet_end(id))  # perf-lint: allow all signal hookup at serve, or one decode per event
	sim.bridge.bullets.expired.connect(ended)
	sim.bridge.bullets.hit.connect(func(id: int, _o: int, _i: Dictionary, _d: float, _m: float, _t: GSWeaponBallistics) -> void:
		ended.call(id))  # perf-lint: allow all signal hookup at serve, or one decode per event


# hot-script: thin wire glue, one call per event, as the rest of ZzEvents
static func write_disaster(msg: Dictionary) -> PackedByteArray:  # perf-lint: allow untyped_array one disaster event, the addon's message
	var raw := var_to_bytes(msg)
	if raw.size() > DISASTER_BYTES:
		return PackedByteArray()
	var w := ZzEvents._w()
	w.write_uint(DISASTER, 2)
	w.write_bytes(raw)
	return w.to_bytes()


## Server: disasters go to everybody, and the ones running to whoever joins. [param bridge] is the net bridge.
# hot-script: thin wire glue, one call per event, as the rest of ZzEvents
static func serve(bridge: Node) -> void:
	preload("zz_events_sky.gd").serve(bridge)
	_serve_bullets(bridge)
	var net: Variant = bridge
	var weather: Variant = net.game.weather
	if weather != null:
		weather.changed.connect(func(snapshot: PackedByteArray) -> void:
			var w := ZzEvents._w()
			w.write_uint(WEATHER, 2)
			w.write_bytes(snapshot)
			net._broadcast(ZzEvents.Kind.WORLD, w.to_bytes()))
		net.peer_admitted.connect(func(peer_id: int) -> void:
			var w := ZzEvents._w()
			w.write_uint(WEATHER, 2)
			w.write_bytes(weather.snapshot())
			net._tell(peer_id, ZzEvents.Kind.WORLD, w.to_bytes()))
	var game: Variant = bridge.get(&"game")  # perf-lint: allow all signal hookup at serve, or one decode per event
	var disasters: Variant = game.disasters
	if disasters == null or disasters.manager == null:
		return
	disasters.manager.send_fn = func(msg: Dictionary) -> void:
		bridge.call(&"_broadcast", ZzEvents.Kind.WORLD, write_disaster(msg))  # perf-lint: allow all signal hookup at serve, or one decode per event
	bridge.connect(&"peer_admitted", func(peer_id: int) -> void:  # perf-lint: allow all signal hookup at serve, or one decode per event
		disasters.manager.send_snapshot(func(msg: Dictionary) -> void:
			bridge.call(&"_tell", peer_id, ZzEvents.Kind.WORLD, write_disaster(msg))))  # perf-lint: allow all signal hookup at serve, or one decode per event


## Client: one world message.
# hot-script: thin wire glue, one call per event, as the rest of ZzEvents
static func hear(bridge: Node, kind: int, reader: GSNetReader) -> void:
	if kind == ZzEvents.Kind.SKY:
		preload("zz_events_sky.gd").hear(bridge, reader)
		return
	var part := reader.read_uint(2)
	var game: Variant = bridge.get(&"game")  # perf-lint: allow all signal hookup at serve, or one decode per event
	if part == BULLET:
		var id := reader.read_varint()
		var owner_id := reader.read_varint()
		var weapon_id := StringName(reader.read_string(ZzEvents.ID_BYTES))  # perf-lint: allow alloc one decode per bullet, the announced weapon
		var origin := ZzEvents._read_pos(reader)
		var velocity := reader.read_vector3_range(-BULLET_SPEED, BULLET_SPEED, 16)
		if reader.ok() and game.ballistics != null:
			game.ballistics.native.mirror(id, weapon_id, origin, velocity, owner_id)
	elif part == BULLET_END:
		var id := reader.read_varint()
		if reader.ok() and game.ballistics != null:
			game.ballistics.native.end_mirror(id)
	elif part == WEATHER:
		var raw := reader.read_bytes(DISASTER_BYTES)
		if reader.ok() and game.weather != null:
			game.weather.hear(raw)
	elif part == DISASTER:
		var raw := reader.read_bytes(DISASTER_BYTES)
		if not reader.ok() or game.disasters == null or game.disasters.manager == null:
			return
		var msg: Variant = bytes_to_var(raw)  # perf-lint: allow all signal hookup at serve, or one decode per event
		if msg is Dictionary:
			game.disasters.manager.receive(msg)
