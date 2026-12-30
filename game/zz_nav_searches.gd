extends RefCounted
## Every search graph a horde walks, built off the main thread from a copy of a `ZzNavGraph` and handed back to it.
## [method ZzNavGraph.find_path] builds a missing one in place (seconds frozen on gm_fork, 668,886 points), so
## `ZzNavWarmThread` builds them while the round waits and `ZzNavPlanThread` rebuilds the ones its links clear.


## The hand-over runs in gs-sim, on whichever thread asks.
static var _ticks: Object = preload("zz_native.gd").create(&"GSSimZzTicks")


## The filters play searches with: the stand-ins', the zombies', a brute's, a brute's with no way through.
# hot-script: once per search build or map load, not a per-tick path; the search itself is gs-sim
# perf-lint: allow alloc one filter list per build
static func filters(graph: Variant) -> Array:  # perf-lint: allow untyped_array once per search build
	var narrow := GSNpcNavFilter.new()
	narrow.exclude_flags = graph.NARROW
	return [graph.bot_filter, null, narrow, graph._relaxed(narrow)]  # perf-lint: allow alloc once per search build


## [method filters] that [param graph] has no search for.
# hot-script: once per search build or map load, not a per-tick path; the search itself is gs-sim
static func missing(graph: Variant) -> Array:  # perf-lint: allow untyped_array once per search build
	return filters(graph).filter(func(with: GSNpcNavFilter) -> bool: return not graph._native.has(graph._native_key(with)))


## A copy of everything [param on]'s searches are built from, links and switches included, for a worker to build them
## (or to put the notes' links on) while [param on] stays in use on the main thread.
# hot-script: once per search build or map load, not a per-tick path; the search itself is gs-sim
static func twin(on: Variant) -> Variant:
	var out: Variant = on.bot_search_twin()
	out._down = on._down.duplicate()  # perf-lint: allow alloc the twin owns its links (the plan worker adds to them), once per build
	out._up = on._up.duplicate()  # perf-lint: allow alloc the twin owns its links (the plan worker adds to them), once per build
	out._linked = on._linked.duplicate()  # perf-lint: allow alloc the twin owns its links (the plan worker adds to them), once per build
	out.drop_count = on.drop_count
	out.up_count = on.up_count
	out.allow_ladders = on.allow_ladders
	out.allow_climb = on.allow_climb
	out._copied_epoch = on._link_epoch
	return out


## Builds [param wanted]'s searches on [param graph] with their pieces (which the first unreachable goal would label
## on the main thread); [param native] loads GameSpice Sim's copies too.
static func build(graph: Variant, wanted: Array, native: bool) -> void:  # perf-lint: allow untyped_array once per search build
	for with: GSNpcNavFilter in wanted:
		var astar: AStar3D = graph._native_for(with)

		if with != null:
			GSNpcNavPieces.of(astar, graph.data.points.size())

		for step in (2 if native else 0):
			graph.load_native(with, step)


## Hands [param copy]'s search for [param with] to [param on], with the bad points' weights as [param on] has them now.
## Nothing when the copy built none or [param on] has its own already.
# native-twin: GSSimZzTicks.take_search
static func take(on: Variant, copy: Variant, with: GSNpcNavFilter) -> void:
	_ticks.take_search(on, copy, with)
