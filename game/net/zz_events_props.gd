extends RefCounted

const ZzEvents := preload("zz_events.gd")

## The wire of a map's physics props. What happened and a joiner's snapshot go as [constant ZzEvents.Kind.PROPS]; the moves,
## which may be lost, go on the snapshot channel behind [constant MARK]. Both bodies are GSSimPropField's own.

## Four bytes no snapshot of gs-net starts with.
const MARK := 0xFFFFFFFF


# hot-script: hook the lookup, once a tick or packet
static func _field(bridge: Node) -> GSPropPhysField:
	var game: Node = bridge.get(&"game")  # perf-lint: allow all once a tick or packet, not per prop
	var map: Node = game.get(&"map") if game != null else null  # perf-lint: allow all once a tick or packet, not per prop
	return (map.get(&"phys_props") as RefCounted).get(&"field") if map != null else null  # perf-lint: allow all once a tick or packet, not per prop


## Server: the props speak through [param bridge], and every other explosion is told as itself. A prop's own is not: each
## end's gs-props draws it.
static func attach(bridge: Node) -> void:
	var game: Node = bridge.get(&"game")
	var props := (game.get(&"map") as Node).get(&"phys_props") as RefCounted
	props.set(&"send", _send.bind(bridge))
	var _c := bridge.connect(&"peer_admitted", func(peer_id: int) -> void: tell(bridge, peer_id))
	_c = game.connect(&"exploded", props.call(&"make_heard", func(at: Vector3, radius: float, kind: StringName) -> void:
		bridge.call(&"_broadcast", ZzEvents.Kind.BLAST, ZzEvents.write_blast(at, radius, kind))))


# hot-script: hook once a tick, whatever the number of props or peers
static func _send(bytes: PackedByteArray, reliable: bool, bridge: Node) -> void:
	if reliable:
		bridge.call(&"_broadcast", ZzEvents.Kind.PROPS, bytes)  # perf-lint: allow all once a tick, not per prop
		return
	var link: Object = bridge.get(&"link")  # perf-lint: allow all once a tick, not per prop
	if link == null:
		return
	var packet := PackedByteArray([255, 255, 255, 255])  # perf-lint: allow alloc one packet a tick
	packet.append_array(bytes)
	link.call(&"send_snapshot", 0, packet)  # perf-lint: allow all once a tick, to every peer; one with no map yet drops it


# hot-script: hook once a joiner
## Server: where everything is, to somebody who has just been told the map.
static func tell(bridge: Node, peer_id: int) -> void:
	var field := _field(bridge)
	if field != null:
		bridge.call(&"_tell", peer_id, ZzEvents.Kind.PROPS, field.snapshot())  # perf-lint: allow dynamic_call once a joiner


# hot-script: hook one compare a packet
static func is_moves(payload: PackedByteArray) -> bool:
	return payload.size() > 4 and payload.decode_u32(0) == MARK


# hot-script: hook once a packet
## Client: a packet [method is_moves] knows.
static func hear_moves(bridge: Node, payload: PackedByteArray) -> GSResult:
	hear(bridge, payload.slice(4))
	return GSResult.success(null)


# hot-script: hook once a packet
## Client: [param bytes] of either kind.
static func hear(bridge: Node, bytes: PackedByteArray) -> void:
	var game: Node = bridge.get(&"game")  # perf-lint: allow all once a packet, not per prop
	var map: Node = game.get(&"map") if game != null else null  # perf-lint: allow all once a packet, not per prop
	if map != null:
		(map.get(&"phys_props") as RefCounted).call(&"hear", bytes)  # perf-lint: allow all once a packet, not per prop
