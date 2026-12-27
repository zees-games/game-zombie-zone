extends RefCounted
## ZzNavGraph's component and reach labels in gs-sim: run once per graph build.


## The same numbers as the graph's own walk: the edges [method ZzNavGraph.neighbours] answers, given as the edge list, the
## rise a zombie cannot take and the one-way links. False without it (or mid native build).
# native-twin: GSSimNavBuild.label
static func native_labels(graph: GSNpcNavGraph, count: int) -> bool:
	if graph._building or not GSNpcNavBuilder.native_nav or not ClassDB.class_exists(&"GSSimNavBuild") \
			or not ClassDB.class_has_method(&"GSSimNavBuild", &"link_pairs"):
		return false

	var bots: bool = graph.filter == graph.bot_filter
	var sim: Object = ClassDB.instantiate(&"GSSimNavBuild")
	var tables: Array = [graph._tele, graph._ladder if bots else graph._down]  # perf-lint: allow alloc once per graph build # perf-lint: allow untyped_array link_pairs takes an untyped VarArray

	if not bots and graph.allow_climb:
		tables.append(graph._up)

	if not bots and graph.allow_ladders:
		tables.append(graph._ladder)

	var made: Dictionary = sim.label(graph.data.points, graph.data.edges, sim.link_pairs(tables), INF if bots or graph.allow_climb else graph.steep)  # perf-lint: allow untyped_array once per graph build
	graph._component = made["component"]
	graph._reach = made["reach"]
	graph._reach_words = made["words"]
	return graph._component.size() == count
