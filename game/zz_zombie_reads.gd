extends RefCounted
## The zombie warm-up's files read on the loader's threads ([GSThreadedReads]) while the client builds the world:
## asked in [method setup] (zz_client's _ready), waited for under the load gate in [method load_all] (its
## _warm_zombies), held until the warm-up has built from them. `prewarm_scenes_threaded` off, or reads that are
## not threaded (the web engine), asks nothing and the warm-up loads them inline as before.

const ZzNpcs := preload("zz_npcs.gd")
const ZzZombieView := preload("../npcs/zz_zombie_view.gd")

var _reads := GSThreadedReads.new()
var _paths := PackedStringArray()
## The taken files, kept until the warm-up has built from them ([method release]).
var _held: Array[Resource] = []


## The zombie kinds the warm-up draws: the common one (in every variant) and the others that have a look.
static func make_kinds() -> Array[StringName]:
	var kinds: Array[StringName] = []

	for kind: StringName in [ZzNpcs.COMMON, ZzNpcs.LEAPER, ZzNpcs.STRANGLER, ZzNpcs.BLOATER, ZzNpcs.RAM,
			ZzNpcs.SPITTER, ZzNpcs.RIDER, ZzNpcs.BRUTE, ZzNpcs.SLEEPER, ZzNpcs.SCREAMER, ZzNpcs.CRAWLER,
			ZzNpcs.RIOT]:
		if kind == ZzNpcs.COMMON or ZzZombieView.LOOKS.has(kind):
			kinds.append(kind)

	return kinds


## Asks the loader's threads for every file the warm-up will read; nothing when [param threaded] is false.
func setup(threaded: bool) -> void:
	if not threaded:
		return

	var looks: Array[Dictionary] = []

	for kind: StringName in make_kinds():
		var variants := ZzZombieView.common_variety() if kind == ZzNpcs.COMMON else 1
		for variant in variants:
			looks.append(ZzZombieView.look_for(kind, variant))

	_paths = ZzZombieView.warm_paths(looks)
	_reads.request(_paths, "", threaded)


## Reads asked and not yet taken.
func pending() -> int:
	return _reads.pending()


## Waits frames (the cover keeps drawing) until each asked file is read, then takes and holds it, so the warm-up's
## loads find it cached. False when [param node] left the tree meanwhile.
func load_all(node: Node) -> bool:
	var tree := node.get_tree()

	for path: String in _paths:
		while _reads.reading(path):
			await tree.process_frame
			if not node.is_inside_tree():
				return false
		if _reads.asked(path):
			_held.append(_reads.take(path))

	return true


## Lets go of the held files once the warm-up has built from them.
func release() -> void:
	_held.clear()


## Forgets every read still in flight and every held file (the client is leaving).
func drop() -> void:
	_reads.drop()
	_held.clear()
