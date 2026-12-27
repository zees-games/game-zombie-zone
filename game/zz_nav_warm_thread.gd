extends RefCounted
## Builds every search a landed graph is walked with ([method ZzNavSearches.filters]) on a worker, from
## [method ZzNavSearches.twin], while the graph stays the main thread's; play waits for it
## ([method ZzHorde.nav_blocks_play]). Before that it marks the brutes' narrow points a slice a tick.
## `zz_nav_warm_bots` 0 builds each on first use.

const _Self := preload("zz_nav_warm_thread.gd")
const _Searches := preload("zz_nav_searches.gd")
const _MARKING := -1
const _BUILDING := 0
const _LOADING := 1
const _LANDED := 2

## Whether a worker may load GameSpice Sim's search and line walker: not on the web, whose gs-sim is built without
## thread support (a worker touching it panics, "binding from different thread"). Off, [method advance] loads them on
## the main thread after adopting, one per tick.
static var native_on_workers := not OS.has_feature("web")

## Whether the calling thread may load GameSpice Sim's nav objects: the main thread always, a worker by
## [member native_on_workers].
static func native_here() -> bool:
	return native_on_workers or OS.get_thread_caller_id() == OS.get_main_thread_id()


## Milliseconds the main thread took to copy the graph.
var copy_ms := 0.0

var _graph: Variant = null
var _twin: Variant = null
var _task := -1
var _narrow: Callable
var _wanted: Array = []  # perf-lint: allow untyped_array warm-up only
## The main thread's loads left where a worker may not make them: [filter, step], one a tick.
var _loads: Array = []  # perf-lint: allow untyped_array warm-up only
var _stage := _BUILDING
var _why := 0
var _taken := false


## Starts the build for [param graph] (a `ZzNavGraph`), [param narrow] (a budget in microseconds, true once done)
## first; null when there is nothing to do.
# hot-script: warm-up state steps while play waits on the nav build; the work is on a worker or in gs-sim
static func begin(graph: Variant, narrow: Callable = Callable()) -> _Self:
	if graph == null or not graph.has_method(&"has_bot_search"):
		return null

	if not narrow.is_valid() and _Searches.missing(graph).is_empty():
		return null

	var warm := _Self.new()
	warm._graph = graph
	warm._narrow = narrow

	if narrow.is_valid():
		warm._stage = _MARKING
	else:
		warm._start()

	return warm


# hot-script: warm-up state steps while play waits on the nav build; the work is on a worker or in gs-sim
func _start() -> void:
	var start := Time.get_ticks_usec()
	_stage = _BUILDING
	_wanted = _Searches.missing(_graph)
	_twin = _Searches.twin(_graph)
	copy_ms = (Time.get_ticks_usec() - start) / 1000.0
	_task = WorkerThreadPool.add_task(_build, false, "zz nav warm")


func _build() -> void:
	_Searches.build(_twin, _wanted, native_on_workers)


## Whether the worker is through (the main thread's stages may remain: [method advance]).
func done() -> bool:
	return _task < 0 or WorkerThreadPool.is_task_completed(_task)


## One main-thread step, once a tick: a slice of the marking ([param budget_ms], 0 for all of it), or adopting the
## searches when the worker is through, then loading what it could not, one piece a tick. True when all of it is in.
# hot-script: warm-up state steps while play waits on the nav build; the work is on a worker or in gs-sim
func advance(budget_ms: float = 0.0) -> bool:
	match _stage:
		_MARKING:
			if _narrow.call(int(budget_ms * 1000.0)):  # perf-lint: allow dynamic_call warm-up only
				_start()
		_BUILDING:
			if done():
				_adopt()
		_LOADING:
			_load_next()

	return _stage == _LANDED


## Waits for the worker and hands the searches to the graph, then loads whatever remains. False when the graph changed
## meanwhile and builds them on first use instead, or the marking had not finished.
# hot-script: warm-up state steps while play waits on the nav build; the work is on a worker or in gs-sim
func finish() -> bool:
	# Dropped while still marking: the map is going away, so nothing more is asked of its physics space.
	if _stage == _MARKING:
		return false

	if _stage == _BUILDING:
		_adopt()

	while _stage == _LOADING:
		_load_next()

	return _taken


# hot-script: warm-up state steps while play waits on the nav build; the work is on a worker or in gs-sim
func _adopt() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

	var current: bool = _twin._twin_of == _graph.data and int(_twin._copied_epoch) == _graph._link_epoch
	_taken = current

	for with: Variant in _wanted:
		if with == _graph.bot_filter:
			_why = _graph.bot_search_stale(_twin)
			_taken = _graph.adopt_bot_search(_twin) and _taken
		elif current:
			_Searches.take(_graph, _twin, with)

		if not native_on_workers:
			_loads.append([with, 0])  # perf-lint: allow alloc warm-up only
			_loads.append([with, 1])  # perf-lint: allow alloc warm-up only

	_twin = null
	_stage = _LOADING if _taken and not _loads.is_empty() else _LANDED


func _load_next() -> void:
	var load_step: Array = _loads.pop_front()  # perf-lint: allow untyped_array warm-up only
	var with: GSNpcNavFilter = load_step[0]

	# A graph changed since the adoption dropped the search: the first walk builds it, as with a stale copy.
	if _graph._native.has(_graph._native_key(with)):
		_graph.load_native(with, load_step[1])

	if _loads.is_empty():
		_stage = _LANDED


## [method finish], noted in [param sections] (the copy's milliseconds, and 1 when the graph took the search). Returns
## null, for the holder's field.
func land(sections: Dictionary) -> _Self:
	sections[&"nav_warm_copy"] = snappedf(copy_ms, 0.1)
	sections[&"nav_warm_taken"] = 1.0 if finish() else 0.0
	sections[&"nav_warm_why"] = float(_why)
	return null
