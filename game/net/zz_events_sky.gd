extends RefCounted

## The one sky message (`ZzEvents.Kind.SKY`): a plane pass or a falling projectile, sent once; the client draws
## the path. The format and both ends are the native bridge's (gs-sim `zz_ticks/receive.rs`).


## Server: every shot of the game's sky goes to everybody. [param bridge] is the net bridge.
static func serve(bridge: Node) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	var game: Node = bridge.get(&"game")  # perf-lint: allow all wired once per bridge
	var sky: RefCounted = game.get(&"sky")  # perf-lint: allow all wired once per bridge
	if sky == null:
		return
	var field: RefCounted = sky.get(&"field")  # perf-lint: allow all wired once per bridge
	field.connect(&"shot", Callable(bridge, &"_on_sky_shot"))
