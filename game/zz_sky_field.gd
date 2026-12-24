extends RefCounted

## What the sky systems (airstrike, meteors) share: where this map's sky is, the random draws and "shot". Server only.
## Found once per map: the "sky" boxes' extent, else the ground survivors walk; the height is the one planes are
## most seen and have most room from (rays spread over ticks; OPEN_SKY up until they are done).

const ZzMapDoc := preload("zz_map_doc.gd")

const PLANE := 0
const MISSILE := 1
const BOMB := 2
const METEOR := 3

## The height used with nothing to measure, and the one the pick leans towards.
const OPEN_SKY := 28.0
const HEIGHTS: Array[float] = [10.0, 14.0, 20.0, 28.0, 36.0, 46.0, 60.0]
const COMPASS: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]
const LOOK_REACH := 30.0
const GROUND_POINTS := 60
const SCORE_POINTS := 8
## Room is measured this far each way: longer rays across a big mesh map cost most of the pick.
const SCORE_RUN := 70.0
## Ticks a new map's colliders are given before its sky is read.
const WARM_TICKS := 10
## Invisible brushes one sight line passes before it gives up and calls itself clear.
const HIDDEN_HOPS := 6
## The shortest stretch a plane flies each side of where it is going.
const MIN_RUN := 30.0
## The most of one tick the box read or the height pick goes on for; the next tick takes up where it left off.
const PICK_BUDGET_USEC := 1500
## A ground point's sight lines: COMPASS looks, one straight up, then COMPASS room rays.
const UP_RAY := 4
const POINT_RAYS := 9

## One thing crossing the sky: a plane pass or a falling projectile, on a path both ends can draw.
signal shot(kind: int, from: Vector3, to: Vector3, seconds: float, size: float)

var game: Node = null
var rng := RandomNumberGenerator.new()

var _map_id := 0
var _extent := AABB()
var _altitude := 0.0
var _hidden: Array[AABB] = []
var _waited := 0
var _reading := false
var _boxes: Array = []  # perf-lint: allow all the map is read once
var _read_at := 0
var _region := AABB()
var _sky := AABB()
var _all := AABB()
var _have_sky := false
var _have_all := false
var _picking := false
var _ground: Array[Vector3] = []
var _base := 0.0
var _half := 0.0
var _pick_height := 0
var _pick_point := 0
var _pick_ray := 0
var _pick_total := 0.0
var _pick_score := -1.0
var _pick_best := 0.0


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


## Reads a new map's sky early instead of at the first box, a slice of its boxes and then of the height pick a tick.
func warm() -> void:
	var map: Node = game.map

	if map == null:
		return

	if map.get_instance_id() == _map_id:
		if _reading or _picking:
			var until := Time.get_ticks_usec() + PICK_BUDGET_USEC
			_warm_step()

			while (_reading or _picking) and Time.get_ticks_usec() < until:
				_warm_step()

		return

	_waited += 1

	if _waited >= WARM_TICKS:
		_waited = 0
		_begin_read(map)


# hot-script: once per map, PICK_BUDGET_USEC a tick at most
func _warm_step() -> void:
	if _reading:
		_read_step()
	else:
		_pick_step()


## Casts what is left of the height pick now. For tools: in a match it would stall a tick on a big map.
func finish_pick() -> void:
	_detect()

	while _picking:
		_pick_step()


## The horizontal reach of the sky (y is unused).
func extent() -> AABB:
	_detect()
	return _extent


## The height planes fly and meteors start at.
func altitude() -> float:
	_detect()
	return _altitude


## The sky's extent for whoever needs it now: what [method warm] has not read yet is read here.
func _detect() -> void:
	var map: Node = game.map

	if map == null:
		_extent = AABB(Vector3(-60.0, 0.0, -60.0), Vector3(120.0, 0.0, 120.0))
		_altitude = OPEN_SKY
		_reading = false
		_picking = false
		return

	if map.get_instance_id() != _map_id:
		_begin_read(map)

	while _reading:
		_read_step()


# hot-script: once per map
func _begin_read(map: Node) -> void:
	_map_id = map.get_instance_id()
	_region = map.boundary_region if map.boundary_region.size != Vector3.ZERO else map.playable_region()
	_boxes = map.doc.get("boxes", [])  # perf-lint: allow all the map is read once
	_read_at = 0
	_sky = AABB()
	_all = AABB()
	_have_sky = false
	_have_all = false
	_hidden.clear()
	_picking = false
	_reading = true


## One box of the map, and past the last one the sky they make.
# hot-script: once per map and box, PICK_BUDGET_USEC a tick at most
func _read_step() -> void:
	if _read_at >= _boxes.size():
		_finish_read()
		return

	var box: Dictionary = _boxes[_read_at]  # perf-lint: allow all the map is read once
	_read_at += 1
	var size := ZzMapDoc.v3(box["size"])
	var box_aabb := AABB(ZzMapDoc.v3(box["at"]) - size * 0.5, size)
	var kind := str(box.get("kind", ""))  # perf-lint: allow all the map is read once

	if kind == "sky":
		_sky = _sky.merge(box_aabb) if _have_sky else box_aabb
		_have_sky = true
		return

	_all = _all.merge(box_aabb) if _have_all else box_aabb
	_have_all = true

	if kind == "clip" or kind == "nodraw":
		_hidden.append(box_aabb)


# hot-script: once per map
func _finish_read() -> void:
	_reading = false
	_boxes = []  # perf-lint: allow all the map is read once

	if _region.size == Vector3.ZERO:
		_region = _all if _have_all else AABB(Vector3(-40.0, 0.0, -40.0), Vector3(80.0, 8.0, 80.0))

	_extent = _sky if _have_sky else _region.grow(40.0)

	# The region's floor and top say nothing about where people stand (a converted map carries a
	# skybox room far below and towers far above), so heights are measured from the ground in play.
	var ground := play_ground()
	var base := _region.position.y

	if not ground.is_empty():
		var ys := PackedFloat32Array()

		for at: Vector3 in ground:
			ys.append(at.y)

		ys.sort()
		base = ys[(ys.size() - 1) * 4 / 5]

	var over: Array[AABB] = []  # perf-lint: allow all the map is read once

	for box_aabb: AABB in _hidden:
		if box_aabb.end.y > base + 3.0:
			over.append(box_aabb.grow(0.1))

	_hidden = over
	_start_pick(ground, base)


## Ground people stand on: spawns, zombie spawns, nav floors and terrain, thinned.
func play_ground() -> Array[Vector3]:  # perf-lint: allow all the map is read once
	var out: Array[Vector3] = []  # perf-lint: allow all the map is read once
	var map: Node = game.map

	if map == null:
		return out

	var doc: Dictionary = map.doc  # perf-lint: allow all the map is read once

	for side: String in (doc.get("spawns", {}) as Dictionary):  # perf-lint: allow all the map is read once
		for entry: Dictionary in doc["spawns"][side]:  # perf-lint: allow all the map is read once
			out.append(ZzMapDoc.v3(entry["at"]))  # perf-lint: allow all the map is read once

	for at: Variant in doc.get("zombie_spawns", []):  # perf-lint: allow all the map is read once
		if at is Array:  # perf-lint: allow all the map is read once
			out.append(ZzMapDoc.v3(at))  # perf-lint: allow all the map is read once

	for f: Array in (doc.get("nav", {}) as Dictionary).get("floors", []):  # perf-lint: allow all the map is read once
		out.append(Vector3((float(f[0]) + float(f[2])) * 0.5, float(f[4]), (float(f[1]) + float(f[3])) * 0.5))  # perf-lint: allow all the map is read once

	if map.terrain != null:
		for p: Vector3 in map.terrain.walk_points(12.0):  # perf-lint: allow all the map is read once
			out.append(p)  # perf-lint: allow all the map is read once

	if out.size() <= GROUND_POINTS:
		return out

	var thinned: Array[Vector3] = []  # perf-lint: allow all the map is read once

	for i in GROUND_POINTS:
		thinned.append(out[i * out.size() / GROUND_POINTS])  # perf-lint: allow all the map is read once

	return thinned


## [method ZzGame.ray_hit] for what can be seen: invisible brushes (clip, nodraw) are looked through.
func sight(from: Vector3, to: Vector3) -> Vector3:
	var start := from

	for hop in HIDDEN_HOPS:
		var hit: Vector3 = game.ray_hit(start, to)

		if hit == Vector3.INF:
			return hit

		var past := _past_hidden(hit, to)

		if past == Vector3.INF:
			return hit

		start = past

	return Vector3.INF


## One end of a plane's pass: [param end] pulled in to just short of the wall or tower between it and
## [param mid], so a plane is not born inside it; never nearer than MIN_RUN, so a pass stays a pass.
func run_end(mid: Vector3, end: Vector3) -> Vector3:
	_detect()
	var hit := sight(mid, end)

	if hit == Vector3.INF:
		return end

	return mid.move_toward(end, maxf(mid.distance_to(hit) - 1.5, MIN_RUN))


## Where the segment leaves the invisible brush [param hit] is on, or INF when it is on none.
func _past_hidden(hit: Vector3, to: Vector3) -> Vector3:
	for box: AABB in _hidden:
		if not box.has_point(hit):
			continue

		var out: Variant = box.intersects_segment(to, hit)

		if out == null or box.has_point(to):
			return to

		return (out as Vector3).move_toward(to, 0.05)

	return Vector3.INF


## Sets up the pick of the height over [param base] from which planes are most seen and have most room,
## leaning high. A height's score is seen (counted twice) plus room to fly, both 0..1, from a sample of the ground.
func _start_pick(ground: Array[Vector3], base: float) -> void:
	_altitude = base + OPEN_SKY
	_ground = ground
	_base = base
	_half = clampf(maxf(_extent.size.x, _extent.size.z) * 0.5, MIN_RUN, SCORE_RUN)
	_picking = not ground.is_empty()
	_pick_height = 0
	_pick_point = 0
	_pick_ray = 0
	_pick_total = 0.0
	_pick_score = -1.0
	_pick_best = _altitude


## One sight line of the pick.
func _pick_step() -> void:
	var count := mini(SCORE_POINTS, _ground.size())
	var eye := _ground[_pick_point * _ground.size() / count] + Vector3.UP * 1.6
	var mid := Vector3(eye.x, maxf(_base + HEIGHTS[_pick_height], eye.y + 1.0), eye.z)

	if _pick_ray < UP_RAY:
		var look := Vector3(eye.x, mid.y, eye.z) + COMPASS[_pick_ray] * LOOK_REACH

		if sight(eye, look) == Vector3.INF:
			_pick_total += 2.0
			_pick_ray = UP_RAY
		else:
			_pick_ray += 1

		return

	if _pick_ray == UP_RAY:
		if sight(eye, mid) == Vector3.INF:
			_pick_ray += 1
		else:
			_next_point(count)

		return

	var hit := sight(mid, mid + COMPASS[_pick_ray - UP_RAY - 1] * _half)
	_pick_total += (1.0 if hit == Vector3.INF else mid.distance_to(hit) / _half) * 0.25
	_pick_ray += 1

	if _pick_ray == POINT_RAYS:
		_next_point(count)


## On to the next ground point, and past the last one to the next height; past the last height it is picked.
func _next_point(count: int) -> void:
	_pick_ray = 0
	_pick_point += 1

	if _pick_point < count:
		return

	var h := HEIGHTS[_pick_height]
	var score := _pick_total / count + minf(h, OPEN_SKY) / OPEN_SKY * 0.5

	if score > _pick_score:
		_pick_score = score
		_pick_best = _base + h

	_pick_point = 0
	_pick_total = 0.0
	_pick_height += 1

	if _pick_height == HEIGHTS.size():
		_altitude = _pick_best
		_picking = false
