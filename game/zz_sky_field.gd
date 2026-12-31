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
	GSSimZzSmallTicks.warm_sky(self)


## Casts what is left of the height pick now. For tools: in a match it would stall a tick on a big map.
func finish_pick() -> void:
	GSSimZzSmallTicks.detect_sky(self, true)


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
	GSSimZzSmallTicks.detect_sky(self, false)


## Ground people stand on: spawns, zombie spawns, nav floors and terrain, thinned.
func play_ground() -> Array[Vector3]:
	return GSSimZzSmallTicks.sky_ground(self)


## Invisible brushes are looked through.
func sight(from: Vector3, to: Vector3) -> Vector3:
	return GSSimZzSmallTicks.sky_sight(self, from, to)


## One end of a plane's pass: [param end] pulled in to just short of the wall or tower between it and
## [param mid], so a plane is not born inside it; never nearer than MIN_RUN, so a pass stays a pass.
func run_end(mid: Vector3, end: Vector3) -> Vector3:
	_detect()
	var hit := sight(mid, end)

	if hit == Vector3.INF:
		return end

	return mid.move_toward(end, maxf(mid.distance_to(hit) - 1.5, MIN_RUN))
