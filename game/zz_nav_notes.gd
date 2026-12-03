extends RefCounted

## What the map means to somebody walking it, for this game: gs-npc-ai's annotations
## (drops, chokepoints, covered spots) worked into the three things the bots and the horde use.
##
## [codeblock]
## drops        the zombies' graph gains one-way edges down a ledge (`ZzNavGraph`), so a balcony is a
##              way in and a tower is not a way up
## chokes       the narrow places that lie on a route from the zombies' spawns to the survivors'
##              posts, nearest the spawns first, each with a place to stand behind it
## the horde    asks `waypoint_for`: each zombie is sent through one choke, the least used, rather
##              than all down the shortest route in one line
## the bots     ask `hold_for(seat)`: a stand-in holds the place behind a choke facing the horde's
##              approach, and falls back along that route when the choke is overrun
## [/codeblock]
##
## [b]Why the annotations and not the game's own graph.[/b] The graph is a grid cut from the
## document: it has no walls, only absent points, so it cannot say where a doorway is or whether a
## ledge is a way down. The mesh baked from the colliders can, and it is baked here the way the
## annotator needs it (barricades off the mesh, so a window is a gap and the barricade in it is
## what the horde bashes, not what makes the gap not a choke).
##
## [b]A stepped state machine, never a stall.[/b] Waiting for the physics space to hold the map (the
## colliders a map adds this frame are not in it until the next physics frame), the bake (once,
## synchronously: a seeded round must not depend on when a worker thread lands), then the
## annotation in slices inside [constant SLICE_BUDGET_US] of a tick (the answer is the same however it is
## sliced; only the tick it arrives on is not). Until `state` is READY every ask answers "no
## opinion" and the game plays as it did before.

const CHANNEL := "zz.nav"
const ZzNavPrune := preload("zz_nav_prune.gd")
const ZzBody := preload("zz_player_state.gd")
const ZzNavBake := preload("zz_nav_bake.gd")
const ZzNavPlanThread := preload("zz_nav_plan_thread.gd")
const ZzNavGraph := preload("zz_nav_graph.gd")

enum State { OFF, WAITING, ANNOTATING, READY, FAILED, BAKING }

## What the annotation may take of one tick, microseconds, once it has done a slice.
const SLICE_BUDGET_US := 1500

## How far behind a choke (toward the post) a defender stands, and how far a covered spot may be.
const HOLD_BEHIND := 4.0
const COVER_WITHIN := 3.5
## The farthest from its choke a covered place to stand may be, metres (flat).
const HOLD_FARTHEST := 9.0

## A choke is on a route when the route passes within this of it.
const ON_ROUTE := 2.5

const MAX_CHOKES := 14

## What counts as a choke: the annotator's defaults (3 m, 15 percent of 48 routes) found none on a
## school or a stadium, where parallel corridors split the traffic, so a way in is a narrow place
## a twelfth of many routes go through. Tuned by looking (tools/nav_probe.tscn). At 192 routes
## which chokes cleared the share was the luck of the draw; 768 settles it for a few ms more.
var choke_width: float = 4.5
var choke_traffic: float = 0.07
var choke_routes: int = 768

var state: State = State.OFF
var annotations: GSNpcAiNavAnnotations = null
var bake_ms: float = 0.0
## The tiles the last bake was cut into (0 for one grid) and their side, metres ([member ZzConfig.nav_notes_bake_tile]).
var bake_tiles: int = 0
var bake_tile: float = 0.0
## Why the last bake failed, empty when it did not.
var bake_error: String = ""
## Names the baked mesh's file in `user://nav_bake` (the map's id); empty keeps no cache.
var bake_id: String = ""
## Whether the last bake came from that cache.
var bake_cached: bool = false
var annotate_ms: float = 0.0
## Whether a bake that missed its cache is made on a worker thread (the navigation server's) while play
## goes on, instead of inside one tick (2.2 s on ze_biohazard_manor). The hosts set it; a suite leaves it off,
## so a seeded round has its annotations on the same tick every run.
var background: bool = false
var from_cache: bool = false

## The chokes on a route, nearest the spawns first: `at`, `width`, `traffic`, `hold` (where to
## stand), `order` (0 spawn end, 1 post end), `fallback` (index of the next choke toward the
## post on the same route, -1 for the post itself), `overrun`, `routes`.
var chokes: Array[Dictionary] = []

## Every choke the annotator found, on a route or not, for the picture and the suite.
var all_chokes: Array[Dictionary] = []

## The routes the plan walked, spawn to post.
var routes: Array[PackedVector3Array] = []

## choke index -> how many different zombies have come within 4.5 m of it, for the suite.
var visited: Dictionary = {}

## choke index -> how many zombies were sent through it, ever, for the suite.
var chosen: Dictionary = {}

var _passed: Dictionary = {}

var _config = null
var _root: Node3D = null
var _world: World3D = null
var _mask: int = 0
var _seeds: PackedVector3Array = PackedVector3Array()
var _frame: int = 0
var _annotator: GSNpcAiNavAnnotator = null
var _started_ms: int = 0
var _bot: GSBotNav = null
var _bot_result: GSResult = null

## npc key -> {"at": choke index or -1, "seen": time}
var _assigned: Dictionary = {}
var _load: Dictionary = {}
var _time: float = 0.0
var _next_scan: float = 0.0

## The drops this map gave, as graph-free pairs, so a rebuilt graph (a gate opened) gets them again.
var _drops: Array = []
var _climbs: Array = []

## The graph the plan last used and what it was given, so the picture can say.
## Layers a drop or jump up must be clear of (the world's; props move). 0 keeps every link.
var link_mask: int = 0
var link_world: World3D = null
## Bodies a link may cross: the doors that open to whoever walks up.
var link_passable: Array[RID] = []
var drops_applied: int = 0
var climbs_applied: int = 0
## The plan on a worker ([member background] with threads), until [method land_plan] takes it.
var _planning: ZzNavPlanThread = null
## Plans a clear dropped while their worker ran: waited for once done, never taken.
var _dropped: Array[ZzNavPlanThread] = []


## Starts: bakes and annotates [param root]'s colliders once the physics space has them.
func begin(config, root: Node3D, mask: int, seeds: PackedVector3Array) -> void:
	_config = config
	_root = root
	_world = root.get_world_3d() if root != null else null
	_mask = mask
	_seeds = seeds
	_frame = Engine.get_physics_frames()
	_started_ms = Time.get_ticks_msec()
	state = State.WAITING if _world != null and root != null and bool(config.nav_notes) else State.OFF


## Cancels everything and forgets the map.
func clear() -> void:
	state = State.OFF
	if _bot != null:
		_bot.clear()
		_bot = null
	_bot_result = null
	annotations = null
	chokes.clear()
	all_chokes.clear()
	routes.clear()
	visited.clear()
	_passed.clear()
	chosen.clear()
	_assigned.clear()
	_load.clear()
	_drops.clear()
	_climbs.clear()

	if _planning != null:
		_dropped.append(_planning)
		_planning = null

	_annotator = null
	_root = null
	_world = null
	drops_applied = 0
	climbs_applied = 0
	bake_error = ""
	bake_tiles = 0
	bake_tile = 0.0


func is_ready() -> bool:
	return state == State.READY


## Advances the work by one tick. Returns true on the tick the annotations arrive, which is when
## the caller should [method plan].
func tick() -> bool:
	match state:
		State.WAITING:
			# Two physics frames: the first moves the colliders into the space, the second is the
			# margin a stand-alone suite needs.
			if Engine.get_physics_frames() < _frame + 2 or not _root.is_inside_tree():
				return false

			return _bake()
		State.BAKING:
			return _bake_landed()
		State.ANNOTATING:
			var began := Time.get_ticks_usec()

			# At least one slice, then until the tick's share is spent: a big map's slice is
			# several milliseconds and six of them a tick were a visible stall.
			while _annotator.step():
				if Time.get_ticks_usec() - began > SLICE_BUDGET_US:
					break

			if _annotator.is_settled():
				return _annotated()

	return false


func _bake() -> bool:
	# A map over the engine's cell limit bakes in tiles joined into one mesh, or fails saying why.
	# gs-bot from API level 31 does that itself (agent key "tile"); a shell pinned below it runs
	# ZzNavBake, this game's copy, until the pin catches up and that file can go.
	var native_tiles := GSAddonApi.build_level("gs_bot") >= 31
	var bot: GSBotNav = GSBotNav.new() if native_tiles else ZzNavBake.new()
	if not native_tiles:
		bot.set("tile_size", float(_config.nav_notes_bake_tile))

	# The bake is the round start's biggest single cost (2.4 s on ze_biohazard_manor); the baker
	# keys its cache on a digest of the parsed geometry, so a changed map re-bakes by itself.
	if bake_id != "" and bool(_config.nav_cache):
		bot.cache_dir = "user://nav_bake"
		bot.cache_id = bake_id
		DirAccess.make_dir_recursive_absolute(bot.cache_dir)

	# The survivors' 72-unit body; the default 0.175 m cell rounds its radius up to 0.525 m and shuts
	# doors, a 0.1016 m cell is exactly 4 cells of it (gs-bot API level 23; older gs-bot ignores it).
	var agent := {"radius": ZzBody.BODY_RADIUS, "height": ZzBody.BODY_HEIGHT, "climb": 0.4, "cell": 0.1016, "cell_height": 0.05}
	# The map's edge-merge cell at its finest, so two edges a tenth of a cell apart stop counting as
	# one (fewer edge errors from the engine; gs-bot API level 33, older gs-bot ignores the key).
	agent["merge_scale"] = 0.01
	if native_tiles:
		agent["tile"] = float(_config.nav_notes_bake_tile)

	if background and GSPlatform.has_threads():
		_bot = bot
		_bot_result = null
		# A method Callable, not a lambda: a quit mid-bake frees the server's pending callback after
		# the script languages are gone, and a lambda's captured state then aborts the process (134).
		bot.take_in_async = true # the first sync of a big map's mesh stalled the frame 4.6 s
		var started := bot.bake_in_background(_root, agent, _mask, [], _on_bot_baked)

		if not started.ok:
			_bot = null
			return _bake_failed(started)

		state = State.BAKING
		return _bake_landed()

	var baked := bot.bake(_root, agent, _mask)

	if not baked.ok:
		return _bake_failed(baked)

	return _baked(bot)


func _on_bot_baked(res: GSResult) -> void:
	_bot_result = res


## A background bake: nothing until the mesh lands, then the rest of [method _baked].
func _bake_landed() -> bool:
	if _bot == null or _bot.is_baking() or _bot_result == null:
		return false

	var bot := _bot
	var res := _bot_result
	_bot = null
	_bot_result = null

	if not res.ok:
		return _bake_failed(res)

	return _baked(bot)


func _bake_failed(res: GSResult) -> bool:
	bake_error = res.error.message
	GSLog.warn(CHANNEL, "navigation notes: the bake failed", {"why": res.error.message})
	state = State.FAILED
	return false


## The bake is in: the annotator takes over (or the cached annotations are the answer).
func _baked(bot: GSBotNav) -> bool:
	bake_ms = bot.bake_ms
	bake_cached = bot.last_bake_cached
	var native := GSAddonApi.build_level("gs_bot") >= 31
	var cut := "tiles_used" if native else "tiles_cut"
	var side := "tile_used" if native else "tile_cut"
	bake_tiles = int(bot.get(cut))
	bake_tile = float(bot.get(side))
	var mesh := bot.mesh
	var annotator := GSNpcAiNavAnnotator.new(mesh, _world)
	annotator.agent_radius = ZzBody.BODY_RADIUS
	annotator.stand_height = ZzBody.BODY_HEIGHT
	annotator.climb = 0.4
	annotator.jump_up = 1.0
	annotator.drop_max = float(_config.nav_drop_max)
	annotator.choke_width = choke_width
	annotator.choke_traffic = choke_traffic
	annotator.routes = choke_routes
	annotator.collision_mask = _mask
	annotator.seeds = _seeds
	# Only floor a body reaches from the seeds: kept roofs drew most routes off the street, and a
	# street cut in two by a parked car then had too few routes left to show a choke.
	annotator.reach_only = true
	annotator.slice = 24
	var key := annotator.cache_key()
	var path := "user://nav/%s.json" % key
	var loaded := GSNpcAiNavAnnotations.load_file(path, key)

	if loaded.ok:
		annotations = loaded.value
		from_cache = true
		state = State.READY
		_started_ms = Time.get_ticks_msec()
		return true

	_annotator = annotator
	state = State.ANNOTATING
	_started_ms = Time.get_ticks_msec()
	return false


func _annotated() -> bool:
	if _annotator.result == null or not _annotator.result.ok:
		GSLog.warn(CHANNEL, "navigation notes: the annotation failed", {
			"why": _annotator.result.error.message if _annotator.result != null else "no result"})
		state = State.FAILED
		return false

	annotations = _annotator.annotations
	annotate_ms = float(annotations.stats.get("ms", 0.0))
	DirAccess.make_dir_recursive_absolute("user://nav")
	var saved := annotations.save("user://nav/%s.json" % annotations.key)

	if not saved.ok:
		GSLog.debug(CHANNEL, "navigation notes: not cached", {"why": saved.error.message})

	_annotator = null
	state = State.READY
	return true


# --- The plan ----------------------------------------------------------------------------------

## Works out the drops, the routes and the chokes on them. [param graph] is the zombies' graph
## (`ZzNavGraph`), [param zombie_spawns] where the horde comes from, [param posts] what the
## survivors hold.
func plan(graph, zombie_spawns: PackedVector3Array, posts: PackedVector3Array) -> void:
	if state != State.READY or annotations == null:
		return

	_collect_links()
	all_chokes = annotations.chokepoints.duplicate()
	chokes.clear()
	routes.clear()
	var empty := all_chokes.is_empty() or posts.is_empty() or zombie_spawns.is_empty()

	# The links, the pieces, the unfiltered search and the routes on a worker; the graph keeps its searches meanwhile.
	if background and not empty and GSPlatform.has_threads() and graph is ZzNavGraph:
		graph.allow_climb = bool(_config.zombie_climb)
		var drops := PackedInt32Array()
		var climbs := PackedInt32Array()
		link_pairs(graph, _make_link_test(), drops, climbs)
		_planning = ZzNavPlanThread.begin(graph, func(on: Variant) -> void: ZzNavPlanThread.put_links(on, drops, climbs),
			_sample(zombie_spawns, 6), _sample(posts, 6))
		return

	apply_links(graph)

	if empty:
		return

	ZzNavPlanThread.routes_on(graph, _sample(zombie_spawns, 6), _sample(posts, 6), routes)
	_choose_chokes(graph)


## Whether a plan runs on a worker ([method land_plan] takes it).
func planning() -> bool:
	return _planning != null


## Takes in the worker's plan once it is done: 1 when it landed, 0 while there is none or it runs, -1 when the graph
## changed meanwhile and nothing was taken (plan again).
func land_plan() -> int:
	for i in range(_dropped.size() - 1, -1, -1):
		if _dropped[i].done():
			_dropped[i].release()
			_dropped.remove_at(i)

	if _planning == null or not _planning.done():
		return 0

	var job := _planning
	_planning = null

	if not job.finish():
		return -1

	routes = job.routes
	_choose_chokes(job.graph)
	return 1


## Which of [member all_chokes] the [member routes] pass, in route order, with where to stand behind each.
func _choose_chokes(graph: Variant) -> void:
	var count := all_chokes.size()
	# Per choke: routes passing it, the sum of where along them (0..1), its index in chokes (-1: not chosen).
	var found := PackedInt32Array(); found.resize(count)
	var order_sum := PackedFloat64Array(); order_sum.resize(count)
	var index_of := PackedInt32Array(); index_of.resize(count)
	index_of.fill(-1)
	# The chokes passed, in the order first passed (what found.keys() was); per route, (metres along, choke) by metres.
	var picked: Array[int]
	var passes: Array[PackedVector2Array]

	for r in routes.size():
		var path := routes[r]
		var along := PackedFloat32Array()
		along.append(0.0)

		for i in range(1, path.size()):
			along.append(along[i - 1] + path[i].distance_to(path[i - 1]))

		var total := maxf(along[along.size() - 1], 0.001)
		var here := PackedVector2Array()

		for ci in count:
			var at: Vector3 = all_chokes[ci]["at"]
			var best := INF
			var best_i := -1

			for i in path.size():
				var d := Vector2(path[i].x - at.x, path[i].z - at.z).length()

				if d < best and absf(path[i].y - at.y) < 2.5:
					best = d
					best_i = i

			if best_i >= 0 and best <= ON_ROUTE:
				if found[ci] == 0:
					picked.append(ci)

				found[ci] += 1
				order_sum[ci] += along[best_i] / total
				here.append(Vector2(along[best_i], ci))  # along is float32 already, ci far below 2^24: both exact

		here.sort()
		passes.append(here)

	picked.sort_custom(func(a: int, b: int) -> bool: return found[a] > found[b])

	if picked.size() > MAX_CHOKES:
		picked.resize(MAX_CHOKES)

	picked.sort_custom(func(a: int, b: int) -> bool:
		return order_sum[a] / float(found[a]) < order_sum[b] / float(found[b]))

	for ci: int in picked:
		var c := all_chokes[ci]
		index_of[ci] = chokes.size()
		chokes.append({  # perf-lint: allow alloc the record chokes keeps, at most MAX_CHOKES once per plan
			"at": c["at"], "width": float(c["width"]), "traffic": float(c["traffic"]),
			"order": order_sum[ci] / float(found[ci]), "routes": found[ci],
			"hold": Vector3.INF, "fallback": -1, "overrun": false, "source": ci,
		})

	_link_chokes(graph, passes, index_of)
	GSLog.info(CHANNEL, "navigation notes planned", {  # perf-lint: allow alloc one log line per plan
		"routes": routes.size(), "chokes": chokes.size(), "found": all_chokes.size(),
		"drops": drops_applied, "climbs": climbs_applied,
	})


## Per chosen choke: the next one toward the post on its route ([param passes]: [method _choose_chokes]'s) and its hold.
func _link_chokes(graph: Variant, passes: Array[PackedVector2Array], index_of: PackedInt32Array) -> void:
	for r in routes.size():
		var path := routes[r]
		var here := passes[r]

		for k in here.size():
			var ci := int(here[k].y)

			if index_of[ci] < 0:
				continue

			var entry := chokes[index_of[ci]]

			if entry["hold"] == Vector3.INF:
				entry["hold"] = _stand_behind(graph, path, here[k].x, entry["at"])

			if int(entry["fallback"]) < 0:
				for j in range(k + 1, here.size()):
					var next_ci := int(here[j].y)

					if index_of[next_ci] >= 0 and index_of[next_ci] != index_of[ci]:
						entry["fallback"] = index_of[next_ci]
						break


func _sample(list: PackedVector3Array, count: int) -> PackedVector3Array:
	if list.size() <= count:
		return list

	var out := PackedVector3Array()

	for i in count:
		out.append(list[i * list.size() / count])

	return out


## The place to stand [constant HOLD_BEHIND] metres on from the choke along its route, moved to a
## covered spot nearby that hides a crouched body from the choke when there is one.
func _stand_behind(graph, path: PackedVector3Array, along_choke: float, choke_at: Vector3) -> Vector3:
	var walked := 0.0
	var behind := path[path.size() - 1]

	for i in range(1, path.size()):
		walked += path[i].distance_to(path[i - 1])

		if walked >= along_choke + HOLD_BEHIND:
			behind = path[i]
			break

	var best := behind

	for spot in annotations.cover_from(choke_at, behind, COVER_WITHIN, "low"):
		var at: Vector3 = spot["at"]
		var gap := Vector2(at.x - choke_at.x, at.z - choke_at.z).length()

		if gap < 2.5 or gap > HOLD_FARTHEST or absf(at.y - behind.y) > 1.2:
			continue

		if graph.data.is_navigable(at, 1.0):
			best = at
			break

	return best


# --- Links on the graph -------------------------------------------------------------------------

func _collect_links() -> void:
	_drops.clear()
	_climbs.clear()

	for link in annotations.links:
		var kind := int(link["kind"])

		if kind == GSNpcAiNavAnnotations.LINK_DROP:
			_drops.append([link["from"], link["to"]])
		elif kind == GSNpcAiNavAnnotations.LINK_JUMP_UP:
			_climbs.append([link["from"], link["to"]])


## Puts the drops (and, for `zz_zombie_climb`, the jump ups) on [param graph] again: a gate that
## opens rebuilds the graph and the links go with the old one.
func apply_links(graph) -> void:
	drops_applied = 0
	climbs_applied = 0

	if not graph.has_method(&"add_drop"):
		return

	graph.allow_climb = bool(_config.zombie_climb)
	var drops := PackedInt32Array()
	var climbs := PackedInt32Array()
	link_pairs(graph, _make_link_test(), drops, climbs)
	ZzNavPlanThread.put_links(graph, drops, climbs)


## The ray test a link must pass ([method link_pairs]): a link joins two floors by a diagonal the grid prune never saw,
## and a ledge or wall on it is a path no body takes. Invalid without a [member link_world].
func _make_link_test() -> Callable:
	return ZzNavPrune.edge_test(link_world.direct_space_state, link_mask, link_passable) if link_world != null and link_mask != 0 else Callable()


## The drops (with `zz_zombie_drops`) and the jump ups as [param graph]'s points, the ones [param blocked]
## ([method _make_link_test]; ray tests, so on the main thread) refuses left out, appended to [param drops] (high, low, ...)
## and [param climbs] (low, high, ...). Counts them in [member drops_applied] and [member climbs_applied].
func link_pairs(graph: Variant, blocked: Callable, drops: PackedInt32Array, climbs: PackedInt32Array) -> void:

	if bool(_config.zombie_drops):
		for pair: Array in _drops:
			var high: int = _point_at(graph, pair[0])
			var low: int = _point_at(graph, pair[1])

			if high >= 0 and low >= 0 and high != low and absf(graph.data.points[high].y - graph.data.points[low].y) > 0.8 \
					and not _link_blocked(blocked, graph, high, low):
				drops.append(high)
				drops.append(low)

	for pair: Array in _climbs:
		var low: int = _point_at(graph, pair[0])
		var high: int = _point_at(graph, pair[1])

		if high >= 0 and low >= 0 and high != low and not _link_blocked(blocked, graph, low, high):
			climbs.append(low)
			climbs.append(high)

	drops_applied = drops.size() / 2
	climbs_applied = climbs.size() / 2


func _link_blocked(blocked: Callable, graph, from: int, to: int) -> bool:
	return blocked.is_valid() and bool(blocked.call(graph.data.points[from], graph.data.points[to]))


func _point_at(graph, at: Vector3) -> int:
	return graph.data.nearest_point_where(at, 1.6, func(i: int) -> bool:
		return absf(graph.data.points[i].y - at.y) < 0.9)


# --- Asking -------------------------------------------------------------------------------------

## Where the stand-in in [param seat] should hold: the place behind its choke, or the next choke
## toward the post while its own is overrun. INF for none (use the post).
func hold_for(seat: int) -> Vector3:
	if chokes.is_empty():
		return Vector3.INF

	var i := seat % chokes.size()
	var lap := seat / chokes.size()
	var guard := chokes.size()

	while i >= 0 and bool(chokes[i]["overrun"]) and guard > 0:
		i = int(chokes[i]["fallback"])
		guard -= 1

	if i < 0:
		return Vector3.INF

	var at: Vector3 = chokes[i]["hold"]

	if at == Vector3.INF:
		return at

	if lap > 0:
		var angle := float(lap) * 2.39996
		var off := Vector3(cos(angle), 0.0, sin(angle)) * 1.4
		var toward: Vector3 = chokes[i]["at"] - at
		toward.y = 0.0

		# A crowd on one place fans out on the choke's side of it: behind it is further from the choke than the place was picked to be.
		if toward.length() > 0.1 and off.dot(toward) < 0.0:
			var n := toward.normalized()
			off -= 2.0 * off.dot(n) * n

		at += off

	return at


## The index of the choke [param seat] holds now, -1 for none.
func held_by(seat: int) -> int:
	if chokes.is_empty():
		return -1

	var i := seat % chokes.size()
	var guard := chokes.size()

	while i >= 0 and bool(chokes[i]["overrun"]) and guard > 0:
		i = int(chokes[i]["fallback"])
		guard -= 1

	return i


## Where a zombie keyed [param key] at [param from] should go on its way to [param goal]: a choke
## it was given, the least used of those on the way, until it is through; the goal when none.
func waypoint_for(key: int, from: Vector3, goal: Vector3) -> Vector3:
	if state != State.READY or chokes.is_empty():
		return goal

	var entry: Variant = _assigned.get(key)

	if entry == null:
		entry = {"at": _choose(from, goal), "seen": _time}
		_assigned[key] = entry
		var first: int = entry["at"]

		if first >= 0:
			_load[first] = int(_load.get(first, 0)) + 1
			chosen[first] = int(chosen.get(first, 0)) + 1

	entry["seen"] = _time
	var i: int = entry["at"]

	if i < 0:
		return goal

	var at: Vector3 = chokes[i]["at"]
	var gap := Vector2(from.x - at.x, from.z - at.z).length()

	# Through it: nearer the goal than the choke is, or at it.
	if gap < 3.5 or Vector2(from.x - goal.x, from.z - goal.z).length() < Vector2(at.x - goal.x, at.z - goal.z).length():
		_release(key, entry)
		entry["at"] = -1
		return goal

	return at


func _choose(from: Vector3, goal: Vector3) -> int:
	var direct := Vector2(from.x - goal.x, from.z - goal.z).length()

	# Near its quarry a zombie just goes.
	if direct < 14.0:
		return -1

	var best := -1
	var best_score := INF

	for i in chokes.size():
		var at: Vector3 = chokes[i]["at"]
		var there := Vector2(from.x - at.x, from.z - at.z).length()
		var onward := Vector2(at.x - goal.x, at.z - goal.z).length()

		# A detour of a third and eight metres at most, and it must lie ahead.
		if there + onward > direct * 1.33 + 8.0 or onward > direct:
			continue

		var score := float(_load.get(i, 0)) * 6.0 + (there + onward - direct)

		if score < best_score:
			best_score = score
			best = i

	return best


func _release(key: int, entry: Dictionary) -> void:
	var i: int = entry["at"]

	if i >= 0:
		_load[i] = maxi(int(_load.get(i, 0)) - 1, 0)

	_assigned[key] = entry


## Zombies that have a choke they have not reached, per choke index, for the suite.
func assigned_counts() -> Dictionary:
	var out: Dictionary = {}

	for key in _assigned:
		var i: int = _assigned[key]["at"]

		if i >= 0:
			out[i] = int(out.get(i, 0)) + 1

	return out


## Once a tick, from the horde: forgets zombies not asked about for a while, and reads which
## chokes are overrun.
func update(delta: float, horde) -> void:
	_time += delta

	if state != State.READY or chokes.is_empty() or _time < _next_scan:
		return

	_next_scan = _time + 0.5
	var limit := int(_config.bot_hold_overrun)

	for key in _assigned.keys():
		var entry: Dictionary = _assigned[key]

		if _time - float(entry["seen"]) > 2.0:
			_release(key, entry)
			_assigned.erase(key)

	for i in chokes.size():
		var near: Array = horde.zombies_near(chokes[i]["at"], 4.5)

		if not near.is_empty():
			var who: Dictionary = _passed.get(i, {})

			for npc in near:
				who[npc.instance_id] = true

			_passed[i] = who
			visited[i] = who.size()

		var over: bool = bool(chokes[i]["overrun"])
		chokes[i]["overrun"] = near.size() >= limit or (over and near.size() > limit / 2)


func describe() -> Dictionary:
	return {
		"state": State.keys()[state], "chokes": chokes.size(), "found": all_chokes.size(),
		"routes": routes.size(), "drops": drops_applied, "climbs": climbs_applied,
		"bake_ms": snappedf(bake_ms, 0.1), "annotate_ms": annotate_ms, "cached": from_cache,
		"bake_tiles": bake_tiles, "bake_tile": bake_tile, "bake_error": bake_error,
	}
