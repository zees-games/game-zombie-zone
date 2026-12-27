extends Node

## Natural disasters in Zombie Zone: the natural-disasters addon's manager, director and camera shake, wired to
## this game's damage, survivors and controller. Off unless [code]sv_disasters[/code] (start menu) is on.
## Loaded by path: a build without the addon plays without it. Only the authority's director rolls; clients
## replay what gs-sim's GSSimZzBallistics ([code]serve_world[/code]) sends them.

const DIR := "res://addons/natural_disasters/runtime/"
const START_OPTIONS := "res://addons/gs_game/runtime/gs_game_start_options.gd"
const ZzNative := preload("zz_native.gd")
const ZzPlayer := preload("zz_player.gd")

var game: Variant = null
var manager: Variant = null
var director: Variant = null
var enabled := false
var frequency := 1.0
## gs-sim's GSSimZzDisasters: the players, damage and push the manager calls while a disaster runs.
var _native: RefCounted = null


## Puts the disasters under [param host] (a ZzGame) and keeps them as its [code]disasters[/code].
static func attach(host: Node3D) -> void:
	if not ResourceLoader.exists(DIR + "gs_disaster_manager.gd"):
		return
	var node: Node = (load("res://game/zz_disasters.gd") as GDScript).new()
	node.name = "Disasters"
	node.set(&"game", host)
	host.set(&"disasters", node)
	host.add_child(node)


## sv_disasters and sv_disasters_frequency on a server's console, over what the start menu already set.
static func bind_cvars(node: Node, add_cvar: Callable) -> void:
	if node == null:
		return
	var on: GSConVar = add_cvar.call("sv_disasters", "1" if node.get(&"enabled") else "0",
		"Natural disasters: earthquakes, storms, tornadoes and gales now and then (0 none).", GSConVar.FLAG_ARCHIVE | GSConVar.FLAG_NOTIFY)
	var often: GSConVar = add_cvar.call("sv_disasters_frequency", str(node.get(&"frequency")),
		"How often disasters come: 2 twice as often, 0 never.", GSConVar.FLAG_ARCHIVE | GSConVar.FLAG_NOTIFY)
	on.changed.connect(func(_old: String, value: String) -> void: node.call(&"set_enabled", value.to_int() != 0))
	often.changed.connect(func(_old: String, value: String) -> void: node.call(&"set_frequency", value.to_float()))
	node.call(&"set_enabled", on.get_string().to_int() != 0)
	node.call(&"set_frequency", often.get_string().to_float())


## The same two cvars at an offline game's console, where no server module binds them.
static func bind_local(node: Node, source: GSConsoleLocal) -> void:
	if node == null:
		return
	source.add_var(&"sv_disasters",
		"Natural disasters: earthquakes, storms, tornadoes and gales now and then (0 none).",
		func() -> String: return "1" if node.get(&"enabled") else "0",
		func(value: String) -> void: node.call(&"set_enabled", value.to_int() != 0))
	source.add_var(&"sv_disasters_frequency", "How often disasters come: 2 twice as often, 0 never.",
		func() -> String: return str(node.get(&"frequency")),
		func(value: String) -> void: node.call(&"set_frequency", value.to_float()))


## The shake beside [param camera], the client's eye.
# hot-script: one-off disaster and setting events, natural-disasters owns the work
static func shake(camera: Camera3D, host: Node3D) -> void:
	var node: Variant = host.get(&"disasters")  # perf-lint: allow all a rare disaster event, or once per camera
	if node == null or node.manager == null:
		return
	var rumble: Node = (load(DIR + "gs_disaster_shake.gd") as GDScript).new()  # perf-lint: allow all a rare disaster event, or once per camera
	rumble.set(&"camera", camera)  # perf-lint: allow all a rare disaster event, or once per camera
	rumble.set(&"manager", node.manager)  # perf-lint: allow all a rare disaster event, or once per camera
	camera.add_child(rumble)


func _ready() -> void:
	if ResourceLoader.exists(START_OPTIONS):
		var options: GDScript = load(START_OPTIONS)
		enabled = str(options.call(&"value", "sv_disasters", "0")).to_lower() in ["1", "true"]
		var often := str(options.call(&"value", "sv_disasters_frequency", "1"))
		frequency = maxf(often.to_float(), 0.0) if often.is_valid_float() else 1.0

	manager = (load(DIR + "gs_disaster_manager.gd") as GDScript).new()
	manager.name = "Manager"
	manager.authority = game.authoritative
	# The world the disasters raycast and throw things about in is the game, where the map is built.
	manager.world = GSNodeRef.of_path(^"../..")
	_native = ZzNative.create(&"GSSimZzDisasters") as RefCounted
	if _native != null:
		_native.call(&"configure", game, GSDamage, ZzPlayer.Life.DEAD, game.BY_HAZARD,
			GSFpsState.Mode.GROUND, GSFpsState.Mode.AIR)
		manager.players_fn = Callable(_native, &"players")
		manager.damage_fn = Callable(_native, &"damage")
		manager.player_push_fn = Callable(_native, &"push")
	add_child(manager)

	director = (load(DIR + "gs_disaster_director.gd") as GDScript).new()
	director.name = "Director"
	director.manager = manager
	add_child(director)

	set_frequency(frequency)
	set_enabled(enabled)
	game.world_rebuilt.connect(_on_world_rebuilt)
	game.round_began.connect(func(_number: int, _map_id: StringName) -> void: director.round_started())


## [code]sv_disasters[/code]: off also ends whatever is running.
# hot-script: one-off disaster and setting events, natural-disasters owns the work
func set_enabled(on: bool) -> void:
	enabled = on
	if manager == null:
		return
	manager.config.director_enabled = on
	if not on and manager.authority:
		manager.stop()


## [code]sv_disasters_frequency[/code]: 2 is twice as often, 0 never.
# hot-script: one-off disaster and setting events, natural-disasters owns the work
func set_frequency(value: float) -> void:
	frequency = maxf(value, 0.0)
	if director != null:
		director.frequency = frequency


func _on_world_rebuilt() -> void:
	manager.forget_bounds()
	if manager.authority:
		director.round_started()
