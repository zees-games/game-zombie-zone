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


static func read_shot(r: GSNetReader) -> Dictionary:
	var out := {"kind": r.read_uint(2), "from": ZzEvents._read_pos(r), "to": ZzEvents._read_pos(r),
		"seconds": clampf(float(r.read_varint()) / 100.0, 0.01, 60.0), "size": float(r.read_uint(8)) * SIZE_STEP}
	out["ok"] = r.ok()
	return out
