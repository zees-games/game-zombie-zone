extends RefCounted

## What the sky systems (airstrike, meteors) share: where this map's sky is, the random draws and the one
## signal that says something left the sky. Server only.
##
## The sky is found once per map. The extent comes from the map's "sky" boxes when it has them, else the
## ground survivors walk; the ceiling is the lowest sky roof; the flying height clears every box and every
## collider under it (rays, so mesh and terrain maps count too).

const ZzMapDoc := preload("zz_map_doc.gd")

const PLANE := 0
const MISSILE := 1
const BOMB := 2
const METEOR := 3

## Metres kept over the tallest thing, the lowest and highest a plane flies over the floor, and the open-sky roof.
const CLEARANCE := 9.0
const MIN_HEIGHT := 14.0
const MAX_HEIGHT := 60.0
const OPEN_SKY := 50.0
const PROBES := 6

## One thing crossing the sky: a plane pass or a falling projectile, on a path both ends can draw.
signal shot(kind: int, from: Vector3, to: Vector3, seconds: float, size: float)

var game: Node = null
var rng := RandomNumberGenerator.new()

var _map_id := 0
var _extent := AABB()
var _altitude := 0.0


func _init(owner_game: Node) -> void:
	game = owner_game
	rng.randomize()


func send(kind: int, from: Vector3, to: Vector3, seconds: float, size: float) -> void:
	shot.emit(kind, from, to, seconds, size)


## A param as (min, max): a number, an [min, max] array or the Vector2 ZzBoxes.span returns.
static func span(params: Dictionary, key: String, low: float, high: float) -> Vector2:  # perf-lint: allow all box shots only; the map is read once
	var raw: Variant = params.get(key)

	if raw is Vector2:
		return raw

	if raw is Array and not (raw as Array).is_empty():
		var list := raw as Array  # perf-lint: allow untyped_array a profile list
		return Vector2(float(list[0]), float(list[list.size() - 1]))

	if raw is float or raw is int:
		return Vector2(float(raw), float(raw))

	return Vector2(low, high)


## One draw; min == max is exactly that value.
func draw(range_of: Vector2) -> float:
	return range_of.x if range_of.x >= range_of.y else rng.randf_range(range_of.x, range_of.y)


## A random point on the flat disc of [param radius] about [param center].
func around(center: Vector3, radius: float) -> Vector3:
	var angle := rng.randf() * TAU
	var reach := sqrt(rng.randf()) * radius
	return center + Vector3(cos(angle) * reach, 0.0, sin(angle) * reach)


## Where something falling on [param at] lands: the first thing under the sky, or through the roof to the
## floor when that roof is well over the heads of whoever the box was opened by.
func ground(at: Vector3) -> Vector3:
	var high := Vector3(at.x, maxf(altitude(), at.y + 4.0), at.z)
	var low := Vector3(at.x, at.y - 30.0, at.z)
	var hit: Vector3 = game.ray_hit(high, low)

	if hit == Vector3.INF or hit.y > at.y + 6.0:
		hit = game.ray_hit(at + Vector3.UP * 2.5, low)

	return at if hit == Vector3.INF else hit


## The horizontal reach of the sky (y is unused).
func extent() -> AABB:
	_detect()
	return _extent


## The height planes fly and meteors start at.
func altitude() -> float:
	_detect()
	return _altitude


func _detect() -> void:
	var map: Node = game.map

	if map == null:
		_extent = AABB(Vector3(-60.0, 0.0, -60.0), Vector3(120.0, 0.0, 120.0))
		_altitude = OPEN_SKY
		return

	if map.get_instance_id() == _map_id:
		return

	_map_id = map.get_instance_id()
	var region: AABB = map.playable_region()
	var floor_y := region.position.y
	var top_y := region.end.y
	var sky := AABB()
	var all := AABB()
	var have_sky := false
	var have_all := false
	var ceiling := INF
	var tallest := top_y

	for box: Dictionary in map.doc.get("boxes", []):  # perf-lint: allow all box shots only; the map is read once
		var size := ZzMapDoc.v3(box["size"])
		var box_aabb := AABB(ZzMapDoc.v3(box["at"]) - size * 0.5, size)

		if str(box.get("kind", "")) == "sky":  # perf-lint: allow all box shots only; the map is read once
			sky = sky.merge(box_aabb) if have_sky else box_aabb
			have_sky = true

			if size.y <= minf(size.x, size.z) and box_aabb.position.y > floor_y + 3.0:
				ceiling = minf(ceiling, box_aabb.position.y)

			continue

		all = all.merge(box_aabb) if have_all else box_aabb
		have_all = true

	if region.size == Vector3.ZERO:
		region = all if have_all else AABB(Vector3(-40.0, 0.0, -40.0), Vector3(80.0, 8.0, 80.0))
		floor_y = region.position.y
		tallest = region.end.y

	for box: Dictionary in map.doc.get("boxes", []):  # perf-lint: allow all box shots only; the map is read once
		var size := ZzMapDoc.v3(box["size"])
		var at := ZzMapDoc.v3(box["at"])
		var top := at.y + size.y * 0.5

		var footprint := AABB(Vector3(at.x - size.x * 0.5, region.position.y, at.z - size.z * 0.5), Vector3(size.x, 1.0, size.z))
		if str(box.get("kind", "")) != "sky" and top > tallest and top < ceiling and region.intersects(footprint):  # perf-lint: allow all box shots only; the map is read once
			tallest = top

	var probe_top := minf(ceiling - 0.5, floor_y + MAX_HEIGHT * 2.0)

	for i in PROBES:
		for j in PROBES:
			var x := region.position.x + region.size.x * (float(i) + 0.5) / PROBES
			var z := region.position.z + region.size.z * (float(j) + 0.5) / PROBES
			var hit: Vector3 = game.ray_hit(Vector3(x, probe_top, z), Vector3(x, floor_y - 1.0, z))

			if hit != Vector3.INF:
				tallest = maxf(tallest, hit.y)

	_extent = sky if have_sky else region.grow(40.0)
	_altitude = clampf(tallest + CLEARANCE, floor_y + MIN_HEIGHT, maxf(floor_y + MAX_HEIGHT, tallest + 2.0))

	if ceiling < INF:
		_altitude = maxf(minf(_altitude, ceiling - 1.5), floor_y + 4.0)
