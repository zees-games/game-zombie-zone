extends RefCounted

## The horde's spawn ground by place, and spots of it ranked for one spawn. What a spot must also be (out of sight, able
## to reach somebody) is [zz_horde.gd]'s to ask of each in turn, best first.

const CELL := 16.0
## Points looked at for one spot: drawn from the whole map, or (nothing near came up) from the ground near the team.
const DRAWS := 90
const NEAR_DRAWS := 240
## Metres of random spread in the score of a short list, which is tried whole: not the same spot every time.
const SPREAD := 8.0

var _points: PackedVector3Array = PackedVector3Array()
## Indices into the points by [constant CELL]-metre cell (x, z).
var _cells: Dictionary[Vector2i, PackedInt32Array] = {}


func index(points: PackedVector3Array) -> void:
	_points = points
	_cells.clear()

	for i in points.size():
		var cell := Vector2i(floori(points[i].x / CELL), floori(points[i].z / CELL))

		# Each cell its own array: packed arrays are shared by reference, so one default put every point in every cell.
		if not _cells.has(cell):
			_cells[cell] = PackedInt32Array()

		_cells[cell].append(i)


## The indexed points between [param near] and [param far] metres of any of [param team].
func around(team: PackedVector3Array, near: float, far: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var taken: Dictionary[Vector2i, bool] = {} # perf-lint: allow alloc only when the draw from the whole map found nothing
	var none := PackedInt32Array()

	for at in team:
		if not at.is_finite():
			continue

		for x in range(floori((at.x - far) / CELL), floori((at.x + far) / CELL) + 1):
			for z in range(floori((at.z - far) / CELL), floori((at.z + far) / CELL) + 1):
				var cell := Vector2i(x, z)

				if taken.has(cell):
					continue

				taken[cell] = true

				for i: int in _cells.get(cell, none):
					var gap := _gap(_points[i], team)

					if gap >= near and gap <= far:
						out.append(_points[i])

	return out


## Up to [param draws] of [param points] that lie [param near] to [param far] metres from the nearest of [param team], best
## first: midway between the two, and with a [param flow] ahead of [param party_flow] along the route. A list no longer than
## [param draws] is tried whole, each point once: drawing with replacement missed both usable points of 26 one time in eight.
func ranked(points: PackedVector3Array, team: PackedVector3Array, near: float, far: float, flow: GSNpcDirectorFlow,
		party_flow: float, rng: RandomNumberGenerator, draws: int) -> PackedVector3Array:
	var whole := points.size() <= draws
	var spots := PackedVector3Array()
	# (score, -order drawn): sorted natively, and read from the end ties keep the order they were drawn in.
	var order := PackedVector2Array()

	for i in mini(points.size(), draws):
		var p := points[i if whole else rng.randi_range(0, points.size() - 1)]
		var gap := _gap(p, team)

		if gap < near or gap > far:
			continue

		var score := -absf(gap - (near + far) * 0.5)

		if whole:
			score += rng.randf_range(0.0, SPREAD)

		if flow != null:
			score += clampf(flow.flow_of(p) - party_flow, -30.0, 30.0) * 0.5

		order.append(Vector2(score, -spots.size()))
		spots.append(p)

	order.sort()
	var out := PackedVector3Array()

	for i in range(order.size() - 1, -1, -1):
		out.append(spots[int(-order[i].y)])

	return out


static func _gap(p: Vector3, team: PackedVector3Array) -> float:
	var gap := INF

	for at in team:
		gap = minf(gap, p.distance_to(at))

	return gap
