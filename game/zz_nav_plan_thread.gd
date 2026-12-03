extends RefCounted
## Plans the navigation notes' routes on a worker ([member ZzNavNotes.background] hosts): the notes' drops and climbs go on
## a copy of the zombies' graph ([method _copy]), which relabels its pieces, builds its unfiltered search
## and finds the routes there, while the graph keeps its searches on the main thread. Done on the main thread, the
## search build alone was a 9.8 s frame on gm_balkans (588k points). The graph takes it all in when it lands
## ([method _adopt]); a suite (no background) plans inline with [method routes] as before.

const _Self := preload("zz_nav_plan_thread.gd")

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
	job._twin = _copy(on)
	job._put = put
	job._origins = origins
	job._homes = homes
	job.copy_ms = (Time.get_ticks_usec() - start) / 1000.0
	job._task = WorkerThreadPool.add_task(job._build, false, "zz nav plan")
	return job


func _build() -> void:
	_put.call(_twin)
	_found = routes_on(_twin, _origins, _homes)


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


## Every unfiltered whole route of at least three points from each of [param origins] to each of [param homes] on
## [param on] (any graph), in that order. Its [member GSNpcNavGraph.filter] is restored.
static func routes_on(on: Variant, origins: PackedVector3Array, homes: PackedVector3Array) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	var saved_filter: GSNpcNavFilter = on.filter
	on.filter = null

	for o: Vector3 in origins:
		for h: Vector3 in homes:
			var path: PackedVector3Array = on.find_path(o, h, 2.5, true)

			if path.size() >= 3 and not on.last_partial:
				out.append(path)

	on.filter = saved_filter
	return out


## [method bot_search_twin] with the zombies' links and switches too, for a worker to put the notes' links on and plan
## the routes on while [param on] keeps its searches on the main thread.
static func _copy(on: Variant) -> Variant:
	var twin: Variant = on.bot_search_twin()
	twin._down = on._down.duplicate()
	twin._up = on._up.duplicate()
	twin._linked = on._linked.duplicate()
	twin.drop_count = on.drop_count
	twin.up_count = on.up_count
	twin.allow_ladders = on.allow_ladders
	twin.allow_climb = on.allow_climb
	twin.use_native_search = on.use_native_search
	twin._copied_epoch = on._link_epoch
	return twin


## Takes in the links, the pieces and the plain search a [method _copy] built: what [method add_drop],
## [method add_climb], [method relabel] and a first unfiltered path would have built on [param on]. False, and nothing taken,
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
	var key: Variant = on._native_key(null)
	var astar: AStar3D = twin._native.get(key)

	if astar == null:
		return true

	var stale: Dictionary = {}  # perf-lint: allow alloc once per plan landing

	for i: int in on._bad:
		stale[i] = true

	for i: int in twin._bad:
		stale[i] = true

	for i: int in stale:
		var now: float = float((on._bad[i] as Array)[1]) if on._bad.has(i) else 1.0

		if astar.has_point(i) and astar.get_point_weight_scale(i) != now:
			astar.set_point_weight_scale(i, now)
			GSNpcNavNativeSearch.sync_weight(astar, i)

	on._native[key] = astar
	on._patched[astar.get_instance_id()] = true
	return true
