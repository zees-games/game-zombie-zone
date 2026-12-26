extends RefCounted

const ZzEvents := preload("zz_events.gd")

## The one world message of [ZzEvents]' wire (Kind.WORLD): a 2 bit part, then that part's body. A disaster
## record is the natural-disasters addon's dictionary as bytes.

const DISASTER := 0
const DISASTER_BYTES := 1024


static func write_disaster(msg: Dictionary) -> PackedByteArray:
	var raw := var_to_bytes(msg)
	if raw.size() > DISASTER_BYTES:
		return PackedByteArray()
	var w := ZzEvents._w()
	w.write_uint(DISASTER, 2)
	w.write_bytes(raw)
	return w.to_bytes()


## Server: disasters go to everybody, and the ones running to whoever joins. [param bridge] is the net bridge.
static func serve(bridge: Node) -> void:
	var game: Variant = bridge.get(&"game")
	var disasters: Variant = game.disasters
	if disasters == null or disasters.manager == null:
		return
	disasters.manager.send_fn = func(msg: Dictionary) -> void:
		bridge.call(&"_broadcast", ZzEvents.Kind.WORLD, write_disaster(msg))
	bridge.connect(&"peer_admitted", func(peer_id: int) -> void:
		disasters.manager.send_snapshot(func(msg: Dictionary) -> void:
			bridge.call(&"_tell", peer_id, ZzEvents.Kind.WORLD, write_disaster(msg))))


## Client: one world message.
static func hear(bridge: Node, reader: GSNetReader) -> void:
	var part := reader.read_uint(2)
	var game: Variant = bridge.get(&"game")
	if part == DISASTER:
		var raw := reader.read_bytes(DISASTER_BYTES)
		if not reader.ok() or game.disasters == null or game.disasters.manager == null:
			return
		var msg: Variant = bytes_to_var(raw)
		if msg is Dictionary:
			game.disasters.manager.receive(msg)
