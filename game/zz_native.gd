extends RefCounted

## The gs-sim classes this game's per-tick code runs on. There is no script version: an addon too old to hold one
## is an error that says so.


static func create(name: StringName) -> Object:
	if ClassDB.class_exists(name):
		return ClassDB.instantiate(name)
	push_error("zombie-zone needs gs-sim API 207 or newer; update addons/gs_sim. Missing class: ", name)
	return null


## gs-game's "still loading": a seat behind its client's cover is neither hurt, pinned nor hunted (see ZzGame.harm_gate).
## The caller keeps the gate: the game holds only its Callable.
static func setup_harm_gate(module: Object, world: ZzGame) -> Object:
	var gate := create(&"GSSimZzHarmGate")
	if gate != null:
		gate.bind(module)
		world.harm_gate = Callable(gate, &"allows")
	return gate
