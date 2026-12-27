extends GSNpcNavGraph

## The zombies' graph with the one thing the grid cannot say: a way that only goes one way (a drop). Zombies take every
## drop downward (jump ups both ways with `allow_climb`) and ladders both ways; stand-ins take ladders, never a drop.
## Which is asking is the spawner's per-search `filter`, never a flag on the graph (why: docs/comment-notes.md).

## The filter a stand-in's search sets: the ladders and no other link. Its avoid cost is a number nothing else
## uses, so the native search keeps a graph of its own for it (gs-npc keys them by signature).
var bot_filter: GSNpcNavFilter = null

## Whether a zombie may climb the jump ups (`zz_zombie_climb`). A body that jumps a metre and a
## quarter would; the zombies do not, so a tower is defensible.
var allow_climb: bool = false:
	set(value):
		if value != allow_climb:
			allow_climb = value
			_clear_native(true)

			# Which piece walks to which changed with it.
			if not _component.is_empty():
				_label_components()

## Whether a zombie climbs the map's ladders (`zz_zombie_ladder_speed` over 0): the ladder links ([method apply_ladders]) go
## both ways, where a plain edge that steep is down only.
var allow_ladders: bool = true:
	set(value):
		if value != allow_ladders:
			allow_ladders = value
			_clear_native(true)

			if not _component.is_empty():
				_label_components()

## A plain edge that rises more than this is a drop seen from above: the importer's links join two levels with one undirected
## edge, and a zombie cannot step back up a 2 m drop (the ship's, where commons stood under it pressing at a wall). Down only,
## up only with [member allow_climb].
var steep: float = 1.2

## from index -> PackedInt32Array of the points one drop leads down to.
var _down: Dictionary = {}

## from index -> the points a jump up leads to (a climb).
var _up: Dictionary = {}

## from index -> the points a ladder joins it to, either way round (both ends are listed).
var _ladder: Dictionary = {}

## Ladder links in this graph (each counted once), for suites and describe.
var ladder_count: int = 0

## from index -> the points a trigger_teleport pad there sends a body to. One way, and for every filter: a stand-in
## steps on a pad as readily as a zombie, and bot_filter bypasses the drops.
var _tele: Dictionary = {}

## Teleport links in this graph, for suites and describe.
var tele_count: int = 0

## Every point either end of a link touches, to ask quickly whether a point has one.
var _linked: Dictionary = {}

var _patched: Dictionary = {}

## Counts the changes to what the stand-ins' search is built from (ladders, teleports), so a search a worker built from
## a copy ([method bot_search_twin]) is taken in only while it still matches ([method adopt_bot_search]).
var _bot_epoch: int = 0

## Counts every clearing of the searches ([method _clear_native]); [member _copied_epoch] is the count a twin was copied
## at (zz_nav_plan_thread.gd), and its plan is taken in only while they match.
var _link_epoch: int = 0
var _copied_epoch: int = -1

## The graph a twin was copied from ([method bot_search_twin]); null on a graph in use.
var _twin_of: GSNpcNavData = null

## filter -> the same without NARROW ([method _relaxed]).
var _relaxed_for: Dictionary = {}

## True while the native search's graph is being built: its plain edges are bidirectional, so the
## one-way links must not be in them (they are connected after, one way).
var _building: bool = false

## Set with [member _building] when the native graph is for a kind that obeys the steep rule.
var _steep_cut: bool = false

## Drops in this graph, for suites and describe.
var drop_count: int = 0
var up_count: int = 0

## Which piece a zombie walks to from which: a row per piece, a bit per piece, [member _reach_words] 64-bit words a row.
## Empty when no edge leaves any piece ([method _label_components]).
var _reach: PackedInt64Array = PackedInt64Array()
var _reach_words: int = 0


func _init(p_data: GSNpcNavData = null) -> void:
	bot_filter = GSNpcNavFilter.new()
	bot_filter.avoid_cost = 3.9
	straight_width_ratio = 0.5
	super(p_data)


## Half the width a smoothed leg must keep clear, in metres: a body is not a line. Smoothing
## cut across the corner of a door frame the graph goes round, and whoever followed it (a stand-in
## 100 s, a common 124 s) ended on the frame, pushing.
const ZzNavLabels := preload("zz_nav_labels.gd")
const _Searches := preload("zz_nav_searches.gd")
const _Narrow := preload("zz_nav_narrow.gd")
const LEG_FLANK := 0.35


## Legs shorter than this across test the centre line only.
const LEG_FLANK_MIN := 0.5


## A leg is walkable when its centre line and both flanks are, not the line alone. One native call for
## the three when GameSpice Sim answers for the filter ([method can_walk_flanked]).
func can_walk_straight(a: Vector3, b: Vector3, corridor: float = -1.0) -> bool:
	return can_walk_flanked(a, b, corridor, LEG_FLANK, LEG_FLANK_MIN)


## The flag on a point a brute's body does not fit at; the brute's definition excludes it.
const NARROW := 1 << 12


## A brute's search that found nothing without the NARROW points is asked again with them: a brute that cannot path stands
## where it is, and a map whose only ways in are doors and furniture gaps would never be reached by one (a relocate and the
## unstick watch free it from a tight spot, nothing frees it from a path it does not have).
func find_path(from: Vector3, to: Vector3, snap_radius: float = -1.0, allow_partial: bool = false) -> PackedVector3Array:
	var out := super(from, to, snap_radius, allow_partial)

	if (not out.is_empty() and not last_partial) or filter == null or (filter.exclude_flags & NARROW) == 0:
		return out

	var first_partial := last_partial
	var kept := filter
	filter = _relaxed(kept)
	var again := super(from, to, snap_radius, allow_partial)
	filter = kept

	# A partial answer without the exclusion is better than none, not better than a whole one with it.
	if again.is_empty() or (not out.is_empty() and last_partial):
		last_partial = first_partial
		return out

	return again


## [method find_path]'s batch with the same second chance.
func find_paths(queries: Array, workers: int) -> void:
	super(queries, workers)
	var again: Array = []

	for q: GSNpcNavGraph.PathQuery in queries:
		if q.points.is_empty() and q.filter != null and (q.filter.exclude_flags & NARROW) != 0:
			var retry := GSNpcNavGraph.PathQuery.new()
			retry.from = q.from
			retry.to = q.to
			retry.filter = _relaxed(q.filter)
			retry.snap_radius = q.snap_radius
			retry.allow_partial = q.allow_partial
			retry.smooth = q.smooth
			retry.horizon = q.horizon
			again.append(retry)
			again.append(q)

	if again.is_empty():
		return

	var retries: Array = []

	for i in range(0, again.size(), 2):
		retries.append(again[i])

	super(retries, workers)

	for i in range(0, again.size(), 2):
		var q: GSNpcNavGraph.PathQuery = again[i + 1]
		q.points = (again[i] as GSNpcNavGraph.PathQuery).points
		q.partial = (again[i] as GSNpcNavGraph.PathQuery).partial


## [param base] without the NARROW exclusion, kept per base so the native search keeps one graph for it.
func _relaxed(base: GSNpcNavFilter) -> GSNpcNavFilter:
	if _relaxed_for.has(base):
		return _relaxed_for[base]

	var out := GSNpcNavFilter.new()
	out.area_costs = base.area_costs.duplicate()
	out.include_flags = base.include_flags
	out.exclude_flags = base.exclude_flags & ~NARROW
	out.avoid_cost = base.avoid_cost
	_relaxed_for[base] = out
	return out


## Flags every point where a body of [param radius] would overlap [param mask] (furniture packed
## into a classroom leaves gaps the graph walks through and a brute cannot). Returns how many.
func mark_narrow(space: PhysicsDirectSpaceState3D, mask: int, radius: float = 0.7, height: float = 2.1) -> int:
	_narrow_at = 0
	var _done := mark_narrow_slice(space, mask, radius, height, 0)
	return narrow_count


## Whether a whole pass of [method mark_narrow_slice] has been made, and how many points it flagged.
var narrow_marked: bool = false
var narrow_count: int = 0
var _narrow_at: int = 0
var _narrow_changed: bool = false


## [method mark_narrow] a piece at a time: up to [param budget_usec] of queries (0 for all of them), true when the pass
## is whole. A query a point is 2 to 3 s in one frame on gm_fork.
# hot-script: forwards to zz_nav_narrow.gd
func mark_narrow_slice(space: PhysicsDirectSpaceState3D, mask: int, radius: float, height: float, budget_usec: int) -> bool:
	return _Narrow.slice(self, space, mask, radius, height, budget_usec)


## A drop from [param high] down to [param low]. Both are graph points. A zombie goes down it;
## nobody goes back up it.
func add_drop(high: int, low: int) -> void:
	_append(_down, high, low)
	_linked[high] = true
	_linked[low] = true
	drop_count += 1
	_clear_native(true)


## A jump up from [param low] to [param high], which only a climbing zombie takes.
func add_climb(low: int, high: int) -> void:
	_append(_up, low, high)
	_linked[low] = true
	_linked[high] = true
	up_count += 1
	_clear_native(true)


## A ladder between graph points [param a] and [param b]: a zombie climbs it up and down while [member allow_ladders].
func add_ladder(a: int, b: int) -> void:
	if a == b or (_ladder.get(a, PackedInt32Array()) as PackedInt32Array).has(b):
		return

	_append(_ladder, a, b)
	_append(_ladder, b, a)
	_linked[a] = true
	_linked[b] = true
	ladder_count += 1
	_clear_native(false)


## How far from a ladder's foot or top its end point may be: the prune's join (`ZzNavPrune.LADDER_REACH`) and the
## builder's link (`ZzNpcs.LADDER_REACH`), in that order. Not preloaded: zz_npcs.gd preloads this file.
const LADDER_REACHES: Array[float] = [3.0, 6.5]

## How far off a ladder end's height a point may be (`ZzNpcs.LADDER_HEIGHT`), and the least rise that is a climb (`ZzNavPrune.CLIMB`).
const LADDER_HEIGHT := 1.5
const LADDER_CLIMB := 0.6
## How far over a ladder's top its head point may stand (`ZzHorde.LADDER_OVER`): the lip of a deck a short ladder stops
## under, which the climber goes on up to.
const LADDER_OVER := 1.6

## A steep plain edge with both ends this close to a ladder's box (flat, metres) is that ladder.
const LADDER_COLUMN := 3.0

## Puts the ladder brushes [param boxes] (metres, world) on the graph: foot point to top point, as `ZzNavPrune.join_ladders`
## finds them, plus every steep plain edge inside a ladder's column; returns the ladder link count. [param side]
## (`ZzNavPrune.ladder_side`) keeps each end on the ladder's side of its wall; without it any point in reach is an end.
func apply_ladders(boxes: Array[AABB], side: Callable = Callable()) -> int:
	for box: AABB in boxes:
		var mid := box.get_center()

		for reach: float in LADDER_REACHES:
			var foot := _ladder_end(Vector3(mid.x, box.position.y + 0.1, mid.z), reach, LADDER_HEIGHT, box, side)
			var head := _ladder_end(Vector3(mid.x, box.end.y, mid.z), reach, LADDER_OVER, box, side)

			if foot >= 0 and head >= 0 and data.points[head].y - data.points[foot].y > LADDER_CLIMB:
				add_ladder(foot, head)

	for i in data.points.size():
		var here := data.points[i]

		for to in super.neighbours(i):
			if to > i and absf(data.points[to].y - here.y) > steep:
				for box: AABB in boxes:
					if _in_column(box, here) and _in_column(box, data.points[to]) and _on_side(box, here, side) and _on_side(box, data.points[to], side):
						add_ladder(i, to)
						break

	if ladder_count > 0:
		relabel()

	return ladder_count


## The point nearest [param at] within [param reach] that is no more than [constant LADDER_HEIGHT] under it nor
## [param over] above it, on the ladder's side of its wall.
func _ladder_end(at: Vector3, reach: float, over: float, box: AABB, side: Callable) -> int:
	return data.nearest_point_where(at, reach, func(p: int) -> bool:
		var rise := data.points[p].y - at.y
		return rise >= -LADDER_HEIGHT and rise <= over and _on_side(box, data.points[p], side))


static func _on_side(box: AABB, p: Vector3, side: Callable) -> bool:
	return not side.is_valid() or bool(side.call(box, p))


## Whether [param p] stands by [param box] (within [constant LADDER_COLUMN] of it flat, between its foot and top).
func _in_column(box: AABB, p: Vector3) -> bool:
	var reach := LADDER_COLUMN
	var height := LADDER_HEIGHT
	return p.x >= box.position.x - reach and p.x <= box.end.x + reach and p.z >= box.position.z - reach and p.z <= box.end.z + reach \
		and p.y >= box.position.y - height and p.y <= box.end.y + height


## A one-way teleport from the pad point [param from] to [param to]. Both are graph points.
func add_teleport(from: int, to: int) -> void:
	_append(_tele, from, to)
	tele_count += 1
	_clear_native(false)


## Puts the document's `nav.teleports` rows ([pad xyz, destination xyz]) on the graph, each joined to the nearest point
## of its end (within [constant TELE_REACH]); returns how many were joined.
func apply_teleports(rows: Array) -> int:
	var joined := 0

	for row: Array in rows:
		var pad := Vector3(float(row[0]), float(row[1]), float(row[2]))
		var dest := Vector3(float(row[3]), float(row[4]), float(row[5]))
		var from := data.nearest_point_where(pad, TELE_REACH, func(i: int) -> bool: return absf(data.points[i].y - pad.y) < 0.9)
		var to := data.nearest_point_where(dest, TELE_REACH, func(i: int) -> bool: return absf(data.points[i].y - dest.y) < 0.9)

		if from >= 0 and to >= 0 and from != to:
			add_teleport(from, to)
			joined += 1

	if joined > 0:
		relabel()

	return joined


## How far from a teleport's end the graph's nearest point may be, metres.
const TELE_REACH := 2.0


func has_links() -> bool:
	return drop_count > 0 or up_count > 0 or tele_count > 0 or ladder_count > 0


## Labels the components again once every link is in: a drop can join two pieces of the map.
func relabel() -> void:
	_label_components()


## The pieces as a zombie walks them: points that reach each other BOTH ways, and [member _reach] says which piece leads to
## which. gs-npc's flood in point order is right for two-way edges and wrong here: a ledge whose top was numbered after its
## foot was "another piece" and the search refused the way down. They are the pieces of whoever [member filter] is.
func _label_components() -> void:
	var count := data.points.size()
	_component = PackedInt32Array()
	_component.resize(count)
	_component.fill(-1)
	_reach = PackedInt64Array()
	_reach_words = 0

	if ZzNavLabels.native_labels(self, count): return

	var edges: Array[PackedInt32Array] = []

	for i in count: edges.append(neighbours(i))

	var pieces := _strong_pieces(edges)

	if pieces > 1:
		_fill_reach(edges, pieces)


## Writes [member _component] as the strongly connected components of [param edges] (Tarjan's, as a walk of its own: the
## recursion would overflow on a 15 000 point map) and returns how many. A piece gets its number only after every piece
## it leads to.
func _strong_pieces(edges: Array[PackedInt32Array]) -> int:
	var count := edges.size()
	var order := PackedInt32Array()
	order.resize(count)
	order.fill(-1)
	var lowest := PackedInt32Array()
	lowest.resize(count)
	lowest.fill(0)
	var open := PackedByteArray()
	open.resize(count)
	open.fill(0)
	var trail := PackedInt32Array()
	var walk := PackedInt32Array()
	var walk_edge := PackedInt32Array()
	var stamp := 0
	var pieces := 0

	for root in count:
		if order[root] >= 0:
			continue

		order[root] = stamp
		lowest[root] = stamp
		stamp += 1
		trail.append(root)
		open[root] = 1
		walk.append(root)
		walk_edge.append(0)

		while not walk.is_empty():
			var depth := walk.size() - 1
			var at := walk[depth]
			var from_here: PackedInt32Array = edges[at]
			var edge := walk_edge[depth]

			if edge < from_here.size():
				walk_edge[depth] = edge + 1
				var next := from_here[edge]

				if order[next] < 0:
					order[next] = stamp
					lowest[next] = stamp
					stamp += 1
					trail.append(next)
					open[next] = 1
					walk.append(next)
					walk_edge.append(0)
				elif open[next] == 1:
					lowest[at] = mini(lowest[at], order[next])

				continue

			walk.resize(depth)
			walk_edge.resize(depth)

			if depth > 0:
				var parent := walk[depth - 1]
				lowest[parent] = mini(lowest[parent], lowest[at])

			if lowest[at] != order[at]:
				continue

			# [param at] is the first point of its piece the walk met: everything on the trail above it is the piece.
			while true:
				var member := trail[trail.size() - 1]
				trail.resize(trail.size() - 1)
				open[member] = 0
				_component[member] = pieces

				if member == at:
					break

			pieces += 1

	return pieces


## [member _reach] from the edges that cross from one piece to another.
func _fill_reach(edges: Array[PackedInt32Array], pieces: int) -> void:
	var leads_to: Array[Dictionary] = []

	for _i in pieces:
		leads_to.append({})

	var any := false

	for i in edges.size():
		var here := _component[i]

		for next in edges[i]:
			if _component[next] != here:
				leads_to[here][_component[next]] = true
				any = true

	# No edge between two pieces: the label alone answers, and a map of a thousand loose points keeps no table.
	if not any:
		return

	var words := (pieces + 63) >> 6
	var reach := PackedInt64Array()
	reach.resize(pieces * words)
	reach.fill(0)

	# A piece is closed only after every piece it leads to, so those have the lower numbers and their rows are whole.
	for piece in pieces:
		var row := piece * words
		reach[row + (piece >> 6)] |= 1 << (piece & 63)

		for below: int in leads_to[piece]:
			var other := below * words

			for w in words:
				reach[row + w] |= reach[other + w]

	_reach = reach
	_reach_words = words


## Its own piece and every piece [member _reach] says it leads to: [method connected] answers per piece, so gs-npc's
## partial-path end reads those pieces' points instead of asking it point by point.
func _pieces_reached(label: int) -> PackedInt32Array:
	var out := PackedInt32Array([label])  # perf-lint: allow alloc once per partial plan

	if _reach.is_empty() or label < 0:
		return out

	var row := label * _reach_words

	for w in _reach_words:
		var bits := _reach[row + w]

		if bits == 0:
			continue

		for b in 64:
			if (bits >> b) & 1 == 1 and w * 64 + b != label:
				out.append(w * 64 + b)

	return out


## Whether a zombie at point [param a] can walk to point [param b]. One way, like its edges: the top of a ledge is
## connected to its foot, the foot is not connected to the top.
func connected(a: int, b: int) -> bool:
	if a < 0 or b < 0 or a >= _component.size() or b >= _component.size():
		return false

	var from := _component[a]
	var to := _component[b]

	if from == to:
		return true

	if _reach.is_empty():
		return false

	return ((_reach[from * _reach_words + (to >> 6)] >> (to & 63)) & 1) == 1


func _append(into: Dictionary, from: int, to: int) -> void:
	var list: PackedInt32Array = into.get(from, PackedInt32Array())

	if list.has(to):
		return

	list.append(to)
	into[from] = list


## Whether [param a] to [param b] is a link edge of any kind, either way round.
func is_link(a: int, b: int) -> bool:
	var d: PackedInt32Array = _down.get(a, PackedInt32Array())

	if d.has(b):
		return true

	d = _down.get(b, PackedInt32Array())

	if d.has(a):
		return true

	var u: PackedInt32Array = _up.get(a, PackedInt32Array())
	return u.has(b) or (_up.get(b, PackedInt32Array()) as PackedInt32Array).has(a) or (_ladder.get(a, PackedInt32Array()) as PackedInt32Array).has(b)


func neighbours(index: int) -> PackedInt32Array:
	var out: PackedInt32Array = _neighbours_walk(index)

	if _building or not _tele.has(index):
		return out

	out = out.duplicate()

	for to in _tele[index] as PackedInt32Array:
		if not out.has(to):
			out.append(to)

	return out


func _neighbours_walk(index: int) -> PackedInt32Array:
	var base: PackedInt32Array = super.neighbours(index)

	if filter == bot_filter and not _building:
		return _with_ladders(index, base)

	if _steep_cut or not _building:
		base = _without_steep(index, base, _steep_cut)

	if _building or not _linked.has(index) or filter == bot_filter:
		return base

	var out := base.duplicate()

	for to in _down.get(index, PackedInt32Array()) as PackedInt32Array:
		if not out.has(to):
			out.append(to)

	if allow_climb:
		for to in _up.get(index, PackedInt32Array()) as PackedInt32Array:
			if not out.has(to):
				out.append(to)

	if allow_ladders:
		for to in _ladder.get(index, PackedInt32Array()) as PackedInt32Array:
			if not out.has(to):
				out.append(to)

	return out


## [param base] plus the ladders at [param index]: a stand-in climbs a ladder as a survivor does, both ways.
func _with_ladders(index: int, base: PackedInt32Array) -> PackedInt32Array:
	if not _ladder.has(index):
		return base

	var out := base.duplicate()

	for to in _ladder[index] as PackedInt32Array:
		if not out.has(to):
			out.append(to)

	return out


## [param base] without the edges from [param index] a zombie cannot take: up a rise over [member steep] (all steep ones
## when [param both], which the native build uses so it can connect the steep ones one way after).
func _without_steep(index: int, base: PackedInt32Array, both: bool) -> PackedInt32Array:
	var here := data.points[index].y
	var out := PackedInt32Array()
	var cut := false

	for to in base:
		var rise := data.points[to].y - here

		if (both and absf(rise) > steep) or (rise > steep and not allow_climb):
			cut = true
			continue

		out.append(to)

	return out if cut else base


## Builds the stand-ins' search ([member bot_filter]'s native graph) now, so the first stand-in that walks does not
## ([method ZzNavDerive.run]); [param native] loads GameSpice Sim's copies too ([method load_bot_native]). The same build
## as on first use, so the same paths; anything that changes the links or the flags clears it.
func warm_bot_search(native: bool = true) -> void:
	# Its pieces too, which the first unreachable goal would build on the main thread (255 ms on gm_balkans).
	_Searches.build(self, [bot_filter], native)  # perf-lint: allow alloc once per graph build


## GameSpice Sim's search (step 0) and line walker snapshot (1) of the stand-ins' search, meta on its AStar3D so adopting
## carries them (the first walk loaded both: a 2.4 s frame on gm_balkans). Main thread where the binding is single
## threaded (the web: `ZzNavWarmThread.native_on_workers`).
func load_bot_native(step: int) -> void:
	load_native(bot_filter, step)


## [method load_bot_native] for [param with]'s search.
func load_native(with: GSNpcNavFilter, step: int) -> void:
	var astar := _native_for(with)
	if step == 0:
		GSNpcNavNativeSearch.prepare(astar)
		return
	var was := filter
	filter = with
	_bind_line(astar)
	filter = was
	_unbind_line()


## Whether the stand-ins' search is built and current.
func has_bot_search() -> bool:
	return _native.has(_native_key(bot_filter))


## A copy of what the stand-ins' search is built from, for a worker to build it on ([method warm_bot_search]) while this
## graph stays in use on the main thread (else the first stand-in's walk built it on tick 1: 1.4 s on gm_valley). Point
## arrays are shared copy on write; the dictionaries are copied. Untyped: this script cannot preload itself.
func bot_search_twin() -> RefCounted:
	var twin: Variant = (get_script() as GDScript).new()
	twin.data = data.duplicate() as GSNpcNavData
	twin._twin_of = data
	twin._adjacency = _adjacency.duplicate()
	twin._bad = _bad.duplicate(true)
	twin._tele = _tele.duplicate()
	twin._ladder = _ladder.duplicate()
	twin.bot_filter = bot_filter
	twin.steep = steep
	twin.use_native_search = use_native_search
	twin.memo_legs = memo_legs
	twin._bot_epoch = _bot_epoch
	return twin


## Takes in the stand-ins' search [param twin] built: the same build as on first use, so the same paths. False, and
## nothing taken, when this graph changed what it is built from since the copy, or built it itself meanwhile.
func adopt_bot_search(twin: Variant) -> bool:
	if bot_search_stale(twin) != 0:
		return false

	var key := _native_key(bot_filter)
	var astar: AStar3D = twin._native[key]
	_native[key] = astar
	_patched[(astar as AStar3D).get_instance_id()] = true
	return true



## Why [method adopt_bot_search] would turn [param twin]'s search down, 0 when it would take it: 1 the twin has none, 2
## another graph landed, 3 links or teleports came since the copy, 4 a walk built it meanwhile, 5 the bad edges changed.
func bot_search_stale(twin: Variant) -> int:
	var key := _native_key(bot_filter)
	var why := [twin._native.get(key) == null, twin._twin_of != data, twin._bot_epoch != _bot_epoch, _native.has(key), twin._bad != _bad]
	return why.find(true) + 1


## Drops the cached native searches. [param keep_bots] keeps the stand-ins' one for a change it does not read (drops,
## climbs, NARROW, switches; rebuilding it was a 1.4 s stall when the notes landed), [param keep_plain] the unfiltered
## one for a change only a filter reads (NARROW).
func _clear_native(keep_bots: bool, keep_plain: bool = false) -> void:
	var key := _native_key(bot_filter)
	var kept: Variant = _native.get(key) if keep_bots else null
	var plain_key := _native_key(null)
	var plain: Variant = _native.get(plain_key) if keep_plain else null
	_native.clear()
	_unbind_line()
	_patched.clear()
	_link_epoch += 1

	if not keep_bots:
		_bot_epoch += 1

	if plain != null:
		_native[plain_key] = plain
		_patched[(plain as AStar3D).get_instance_id()] = true

	if kept == null:
		return

	_native[key] = kept
	_patched[(kept as AStar3D).get_instance_id()] = true


## The native search's graph: [method super]'s (the plain edges), which has no link in it, plus
## the links as one-way segments.
func _native_for(with: GSNpcNavFilter) -> AStar3D:
	_building = true
	_steep_cut = with != bot_filter
	var astar: AStar3D = super(with)
	_building = false
	_steep_cut = false

	if _patched.has(astar.get_instance_id()):
		return astar

	_patched[astar.get_instance_id()] = true

	for from: int in _tele:
		for to in _tele[from] as PackedInt32Array:
			astar.connect_points(from, to, false)

	if with == bot_filter:
		_connect_ladders(astar)
		return astar

	# The steep plain edges, downhill (and uphill with allow_climb), one way each.
	for i in data.points.size():
		var here := data.points[i].y

		for to in super.neighbours(i):
			var rise := data.points[to].y - here

			if rise < -steep or (rise > steep and allow_climb):
				astar.connect_points(i, to, false)

	for from: int in _down:
		for to in _down[from] as PackedInt32Array:
			astar.connect_points(from, to, false)

	if allow_climb:
		for from: int in _up:
			for to in _up[from] as PackedInt32Array:
				astar.connect_points(from, to, false)

	if allow_ladders:
		_connect_ladders(astar)

	return astar


## The ladders as one-way segments both ways round (every end is listed from the other).
func _connect_ladders(astar: AStar3D) -> void:
	for from: int in _ladder:
		for to in _ladder[from] as PackedInt32Array:
			if astar.has_point(from) and astar.has_point(to):
				astar.connect_points(from, to, false)
