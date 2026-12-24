extends RefCounted

const ZzEvents := preload("zz_events.gd")

## The one sky message of [ZzEvents]' wire: a plane pass or a falling projectile, sent once; the client draws
## the path. Kind 2 bits, two points, the flight in hundredths of a second, the size in 2 cm steps.

const SIZE_STEP := 0.02


static func write_shot(kind: int, from: Vector3, to: Vector3, seconds: float, size: float) -> PackedByteArray:
	var limit := Vector3.ONE * ZzEvents.WORLD_EXTENT
	var w := ZzEvents._w()
	w.write_uint(kind, 2)
	ZzEvents._pos(w, from.clamp(-limit, limit))
	ZzEvents._pos(w, to.clamp(-limit, limit))
	w.write_varint(clampi(int(round(seconds * 100.0)), 1, 6000))
	w.write_uint(clampi(int(round(size / SIZE_STEP)), 1, 255), 8)
	return w.to_bytes()


static func read_shot(r: GSNetReader) -> Dictionary:  # perf-lint: allow all one decode per sky shot, not per tick
	var out := {"kind": r.read_uint(2), "from": ZzEvents._read_pos(r), "to": ZzEvents._read_pos(r),  # perf-lint: allow all one decode per sky shot, not per tick
		"seconds": clampf(float(r.read_varint()) / 100.0, 0.01, 60.0), "size": float(r.read_uint(8)) * SIZE_STEP}
	out["ok"] = r.ok()
	return out


## Server: every shot of the game's sky goes to everybody. [param bridge] is the net bridge.
static func serve(bridge: Node) -> void:
	var game: Node = bridge.get(&"game")  # perf-lint: allow all one decode per sky shot, not per tick
	var sky: RefCounted = game.get(&"sky")  # perf-lint: allow all one decode per sky shot, not per tick
	if sky == null:
		return
	var field: RefCounted = sky.get(&"field")  # perf-lint: allow all one decode per sky shot, not per tick
	field.connect(&"shot", func(kind: int, from: Vector3, to: Vector3, seconds: float, size: float) -> void:
		bridge.call(&"_broadcast", ZzEvents.Kind.SKY, write_shot(kind, from, to, seconds, size)))  # perf-lint: allow all one decode per sky shot, not per tick


## Client: one sky message, out as the bridge's [code]sky_shot[/code].
static func hear(bridge: Node, reader: GSNetReader) -> void:
	var shot := read_shot(reader)
	if bool(shot["ok"]):
		bridge.emit_signal(&"sky_shot", shot["kind"], shot["from"], shot["to"], shot["seconds"], shot["size"])  # perf-lint: allow all one decode per sky shot, not per tick
