extends RefCounted
## Plans the navigation notes' routes on a worker: the links go on a copy of the zombies' graph ([method ZzNavSearches.twin]), which
## relabels, builds its unfiltered search and finds the routes (on the main thread that was a 9.8 s frame on gm_balkans),
## and the graph takes them in when it lands ([method _adopt]). Without background the notes plan inline ([method routes_on]).

const _Self := preload("zz_nav_plan_thread.gd")
const _Warm := preload("zz_nav_warm_thread.gd")
const _Searches := preload("zz_nav_searches.gd")

## The graph the plan is for (a `ZzNavGraph`).
var graph: Variant = null
## The routes found, once [method finish] took the plan.
var routes: Array[PackedVector3Array] = []
## Milliseconds the main thread took to copy the graph.
var copy_ms := 0.0

var _twin: Variant = null
var _put: Callable
var _origins := PackedVector3Array()
var _homes := PackedVector3Array()
var _found: Array[PackedVector3Array] = []
var _task := -1


## Starts the plan on [param on] (a `ZzNavGraph`): [param put] puts the links on a graph (the worker calls it on the
## copy), then the routes from every [param origins] to every [param homes].
static func begin(on: Variant, put: Callable, origins: PackedVector3Array, homes: PackedVector3Array) -> _Self:
	var job := _Self.new()
	var start := Time.get_ticks_usec()
	job.graph = on
	job._twin = _Searches.twin(on)
	job._put = put
	job._origins = origins
	job._homes = homes
	job.copy_ms = (Time.get_ticks_usec() - start) / 1000.0
	job._task = WorkerThreadPool.add_task(job._build, false, "zz nav plan")
	return job


func _build() -> void:
	_put.call(_twin)
	# Where a worker may not touch GameSpice Sim (the web), the routes go by the engine's AStar3D: a held-off mark that
	# [method _adopt] takes away again, so the main thread loads the native search on first use.
	if not _Warm.native_on_workers and _twin.use_native_search and _twin.is_ready():
		_twin._native_for(null).set_meta(GSNpcNavNativeSearch._META, false)
	routes_on(_twin, _origins, _homes, _found)
	# The brutes' two searches, which the adoption drops with the plain one (the stand-ins' is kept).
	_Searches.build(_twin, _Searches.filters(_twin).slice(2), _Warm.native_on_workers)


func done() -> bool:
	return _task < 0 or WorkerThreadPool.is_task_completed(_task)


## Waits for the worker and hands the links and the search to the graph. False when the graph changed meanwhile (plan
## again on the graph in use).
func finish() -> bool:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

	var taken: bool = _adopt(graph, _twin)
	_twin = null

	if taken:
		routes = _found

	return taken


## Waits for a plan nobody takes (its notes were cleared); call once [method done].
func release() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

	_twin = null


## Appends to [param out] every unfiltered whole route of at least three points from each of [param origins] to each of
## [param homes] on [param on] (any graph), in that order. Its [member GSNpcNavGraph.filter] is restored.
static func routes_on(on: Variant, origins: PackedVector3Array, homes: PackedVector3Array,
		out: Array[PackedVector3Array]) -> void:
	var saved_filter: GSNpcNavFilter = on.filter
	on.filter = null

	for o: Vector3 in origins:
		for h: Vector3 in homes:
			var path: PackedVector3Array = on.find_path(o, h, 2.5, true)

			if path.size() >= 3 and not on.last_partial:
				out.append(path)

	on.filter = saved_filter


## Takes in the links, the pieces and the searches a copy built: what [method add_drop],
## [method add_climb], [method relabel] and a first path would have built on [param on]. False, and nothing taken,
## when [param on] changed since the copy. Bad-point weights that changed meanwhile are set on the search taken.
static func _adopt(on: Variant, twin: Variant) -> bool:
	if twin._twin_of != on.data or int(twin._copied_epoch) != on._link_epoch:
		return false

	on._down = twin._down
	on._up = twin._up
	on._linked = twin._linked
	on.drop_count = twin.drop_count
	on.up_count = twin.up_count
	on._component = twin._component
	on._reach = twin._reach
	on._reach_words = twin._reach_words
	on._clear_native(true)
	var plain: AStar3D = twin._native.get(on._native_key(null))

	if plain != null and not _Warm.native_on_workers:
		plain.remove_meta(GSNpcNavNativeSearch._META)

	for with: Variant in _Searches.filters(on):
		_Searches.take(on, twin, with)

	return true


## Puts [method ZzNavNotes.link_pairs]' answer on [param graph] (a `ZzNavGraph`, or a worker's copy of it) and labels its pieces again.
static func put_links(graph: Variant, drops: PackedInt32Array, climbs: PackedInt32Array) -> void:
	for i in range(0, drops.size(), 2):
		graph.add_drop(drops[i], drops[i + 1])

	for i in range(0, climbs.size(), 2):
		graph.add_climb(climbs[i], climbs[i + 1])

	graph.relabel()
