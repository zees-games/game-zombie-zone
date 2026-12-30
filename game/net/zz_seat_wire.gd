extends RefCounted

## What a survivor's behaviour (`zz_player_net.gd`) says of its player and what a client takes back, as tables for
## `GSSimSeatWire`, which copies every survivor in one call a tick. The movement and the weapon fields are the
## class's own; the ops are listed in gs-sim's `seat/rows.rs`.

## What holds a survivor, in the order [code]net_pin[/code] counts them.
const PIN_KINDS: Array[StringName] = [&"", &"pounce", &"choke", &"carry", &"ride", &"grab", &"eat", &"hold"]
## What a survivor's hands are busy with, in the order [code]net_using[/code] counts them.
const USES: Array[StringName] = [&"", &"revive", &"heal", &"loot", &"objective", &"repair", &"deploy", &"defib", &"pills"]

## Player to behaviour.
const PULLS: Array[Array] = [
	["net_health", "copy", "health.health"],
	["net_max_health", "copy", "health.max_health"],
	["net_life", "copy", "life"],
	["net_incaps", "clamp", "incaps", 0, 15],
	["net_temp", "copy", "temp_health"],
	["net_pin", "index", "pin_kind", PIN_KINDS],
	["net_use", "copy", "use_fraction"],
	["net_helped", "copy", "helped_fraction"],
	["net_using", "index", "using", USES],
	["net_kits", "clamp", "medkits", 0],
	["net_pills", "clamp", "pills", 0],
	["net_defibs", "clamp", "defibs", 0],
	["net_carry", "pack", [["carried_count", 0, 7], ["carried_index", 3, 63], ["box_out", 9, 1]]],
	["net_status", "pack", [
		["biled", 0, 1], ["burning", 1, 1], ["box_blind", 2, 1], ["goo_stacks", 3, 3],
		["flashed", 5, 1], ["zapped", 6, 1], ["plagued", 7, 1],
	]],
	["net_stun", "scaled", "flash_sec", 10.0, 1, 63, "flashed"],
	["net_flash", "scaled", "flash_strength", 31.0, 1, 31, "flashed"],
	["net_points", "clamp", "points", 0],
	["net_watching", "copy", "watching"],
	["net_blind", "copy", "blinded"],
	["net_beacon", "copy", "beacon"],
	["net_flashlight", "copy", "flashlight"],
]

## The same, for what only the server counts.
const SERVER_PULLS: Array[Array] = [
	["net_ping", "clamp", "ping_ms", 0, 1023],
	["net_warp", "mask", "warps", 15],
]

## Behaviour to player, on a client.
const ADOPTS: Array[Array] = [
	["health.max_health", "least", "net_max_health", 1.0],
	["health.health", "copy", "net_health"],
	["health.alive", "above", "net_health", 0.0],
	["life", "copy", "net_life"],
	["incaps", "copy", "net_incaps"],
	["temp_health", "copy", "net_temp"],
	["pin_kind", "entry", "net_pin", PIN_KINDS],
	["pinned_by", "pick", "net_pin", 1, 0],
	["use_fraction", "copy", "net_use"],
	["helped_fraction", "copy", "net_helped"],
	["using", "entry", "net_using", USES],
	["medkits", "copy", "net_kits"],
	["pills", "copy", "net_pills"],
	["defibs", "copy", "net_defibs"],
	["carried_count", "part", "net_carry", 0, 7],
	["carried_index", "part", "net_carry", 3, 63],
	["box_out", "bits", "net_carry", 512],
	["biled", "bits", "net_status", 1],
	["burning", "bits", "net_status", 2],
	["box_blind", "bits", "net_status", 4],
	["goo_stacks", "part", "net_status", 3, 3],
	["flashed", "bits", "net_status", 32],
	["zapped", "bits", "net_status", 64],
	["plagued", "bits", "net_status", 128],
	["flash_strength", "unscaled", "net_flash", 31.0, 1.0],
	["flash_sec", "unscaled", "net_stun", 10.0, 4.0],
	["points", "copy", "net_points"],
	["ping_ms", "copy", "net_ping"],
	["watching", "copy", "net_watching"],
	["blinded", "copy", "net_blind"],
	["beacon", "copy", "net_beacon"],
	["flashlight", "copy", "net_flashlight"],
	["mirror_fitted", "copy", "net_fitted"],
	["mirror_reloading", "copy", "net_reloading"],
]

## What a peer's command puts on its player beside the movement.
const COMMANDS: Array[Array] = [
	["wanted_slot", "copy", "last_slot"],
]

## A command onto the behaviour, for gs-sim's [code]GSSimNetPlayerWork[/code]: `[target, op, source, bits]`.
const INPUTS: Array[Array] = [
	["last_move", "copy", "move"],
	["last_slot", "copy", "slot"],
]

## And onto its player.
const SEAT_INPUTS: Array[Array] = [
	["input_move", "copy", "move"],
	["wanted_slot", "copy", "slot"],
	["actions", "copy", "actions"],
	["shove_held", "pressed", "move", GSFpsCommand.BUTTON_USER_1],
]

static var _wire: Object = null
static var _work: RefCounted = null


## A player's input and tick, one object for every behaviour, or null without the library.
static func make_work() -> RefCounted:
	if _work == null:
		_work = GSNativeHooks.make(&"GSSimNetPlayerWork", "players take no input and do not tick")
		if _work != null:
			_work.setup(INPUTS, SEAT_INPUTS, &"step_controller", true, false, false)

	return _work


static func wire() -> Object:
	if _wire == null:
		_wire = preload("../zz_native.gd").create(&"GSSimSeatWire")
		_wire.call(&"setup", PULLS, SERVER_PULLS, ADOPTS, COMMANDS, true)  # perf-lint: allow dynamic_call a native class reached by name
		# Down (`ZzPlayer.Life.DOWN`) lays the hitboxes flat; the owner's own counts go onto the gun it draws.
		_wire.call(&"call_back", &"life", 1, &"fit_hitboxes", &"view_rig", &"correct_view_rig")  # perf-lint: allow dynamic_call a native class reached by name
	return _wire


## What each peer last sent, onto its player. A bot has no peer and is driven by the game itself.
# native-twin: GSSimSeatWire.commands
static func commands(behaviours: Dictionary) -> void:  # perf-lint: allow untyped_array handed to gs-sim, which takes any row
	wire().call(&"commands", behaviours)  # perf-lint: allow dynamic_call a native class reached by name


## Every survivor as the tick left them.
# native-twin: GSSimSeatWire.pull_all
static func pull_all(behaviours: Dictionary) -> void:  # perf-lint: allow untyped_array handed to gs-sim, which takes any row
	wire().call(&"pull_all", behaviours, GSFpsNetSync.timer_scale)  # perf-lint: allow dynamic_call a native class reached by name


# native-twin: GSSimSeatWire.pull
static func pull(net: Object) -> void:
	wire().call(&"pull", net, GSFpsNetSync.timer_scale)  # perf-lint: allow dynamic_call a native class reached by name


# native-twin: GSSimSeatWire.applied
static func applied(net: Object, tick: int) -> void:
	wire().call(&"applied", net, tick, GSFpsNetSync.timer_scale, false)  # perf-lint: allow dynamic_call a native class reached by name


# native-twin: GSSimSeatWire.interpolated
static func interpolated(net: Object) -> void:
	wire().call(&"interpolated", net, GSFpsNetSync.timer_scale)  # perf-lint: allow dynamic_call a native class reached by name
