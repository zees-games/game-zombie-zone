extends RefCounted
## Builds a landed graph's stand-in search ([member ZzNavGraph.bot_filter]'s native graph) on a worker, from
## [method ZzNavGraph.bot_search_twin], while the graph stays the main thread's; play waits for it
## ([method ZzHorde.nav_blocks_play]). `zz_nav_warm_bots` 0 builds it on first use.

const _Self := preload("zz_nav_warm_thread.gd")
const _LOADED := 3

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
## 0 while the worker builds; 1 and 2 load the native search and line walker on the main thread; 3 when landed.
var _stage := 0
var _why := 0
var _taken := false


## Starts the build for [param graph] (a `ZzNavGraph`); null when it is built already.
static func begin(graph: Variant) -> _Self:
	if graph == null or not graph.has_method(&"has_bot_search") or graph.has_bot_search():
		return null

	var warm := _Self.new()
	var start := Time.get_ticks_usec()
	warm._graph = graph
	warm._twin = graph.bot_search_twin()
	warm.copy_ms = (Time.get_ticks_usec() - start) / 1000.0
	warm._task = WorkerThreadPool.add_task(warm._build, false, "zz nav warm bots")
	return warm


func _build() -> void:
	_twin.warm_bot_search(native_on_workers)


## Whether the worker is through (the main thread's stages may remain: [method advance]).
func done() -> bool:
	return _task < 0 or WorkerThreadPool.is_task_completed(_task)


## One main-thread step, once a tick: adopts the search when the worker is through, then loads what the worker could
## not, one piece a tick. True when all of it is in.
func advance() -> bool:
	if _stage == 0:
		if not done():
			return false
		_adopt()
	elif _stage < _LOADED:
		_load_next()
	return _stage >= _LOADED


## Waits for the worker and hands the search to the graph, then loads whatever remains. False when the graph changed
## meanwhile and builds it on first use instead.
func finish() -> bool:
	if _stage == 0:
		_adopt()
	while _stage < _LOADED:
		_load_next()
	return _taken


func _adopt() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

	_why = _graph.bot_search_stale(_twin)
	_taken = _graph.adopt_bot_search(_twin)
	_twin = null
	_stage = 1 if _taken and not native_on_workers else _LOADED


func _load_next() -> void:
	# A graph changed since the adoption dropped the search: the first walk builds it, as with a stale twin.
	if _graph.has_bot_search():
		_graph.load_bot_native(_stage - 1)
	_stage += 1


## [method finish], noted in [param sections] (the copy's milliseconds, and 1 when the graph took the search). Returns
## null, for the holder's field.
func land(sections: Dictionary) -> _Self:
	sections[&"nav_warm_copy"] = snappedf(copy_ms, 0.1)
	sections[&"nav_warm_taken"] = 1.0 if finish() else 0.0
	sections[&"nav_warm_why"] = float(_why)
	return null
