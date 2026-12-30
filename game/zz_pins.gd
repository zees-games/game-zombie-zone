extends RefCounted

const ZzController := preload("zz_controller.gd")
const ZzZombieBody := preload("../npcs/zz_zombie_body.gd")

## Who is holding whom: a survivor a special has hold of, and what it is doing to them.
##
## [b]A pin is the special's whole attack, and it only means something because the victim
## cannot get out alone.[/b] Four kinds, and they differ in what frees the victim and where the
## victim goes:
##
## [codeblock]
## pounce   the leaper on top of them, clawing.     Freed by a shove, or the leaper dying.
## choke    a tongue round them, dragged to the strangler, then strangled.
##                                                   Freed by a shove, or the strangler dying.
## carry    the ram running with them, then beating them on the floor.
##                                                   Freed ONLY by the ram dying.
## ride     the rider on their head, steering them away from help.
##                                                   Freed by a shove, or the rider dying.
## grab     a crawler holding an ankle: rooted, but the gun still works.
##                                                   Freed by a shove, or the crawler dying.
## [/codeblock]
##
## [b]The victim is moved by velocity, not by teleport.[/b] On the server, before the victim's
## controller simulates, this sets their velocity toward where the special wants them; the motor
## then moves them with collision, so a survivor dragged by a tongue catches on the corner of a
## car exactly as the genre does, and is never pulled through a wall. The PINNED modifier is
## what stops the victim's own keys counting, on both ends.
##
## [b]A pinned survivor's own client mispredicts the drag[/b], because it does not know the
## special's velocity: it is corrected every snapshot, which on screen is being hauled along in
## steps. That is the honest cost of not predicting NPCs (gs-npc's CLAUDE.md), and a pinned
## player has no input to feel the correction in.

const POUNCE := &"pounce"
const CHOKE := &"choke"
const CARRY := &"carry"
const RIDE := &"ride"
const GRAB := &"grab"
## A common zombie has hold of them ([ZzGrab]): shove it off.
const HOLD := &"hold"
const EAT := &"eat"



signal pinned(victim: StringName, kind: StringName, attacker: int)
signal released(victim: StringName, kind: StringName, why: StringName)

## The game (`zz_game.gd`), untyped: it preloads this file.
var game = null

## victim id -> {npc, entity, kind, since, dealt}
var pins: Dictionary = {}
## Moves and hurts everybody held, one call a tick (GSSimZzPins).
var _native: Object = preload("zz_native.gd").create(&"GSSimZzPins")


func _init(p_game: Object) -> void:
	game = p_game


## [param npc] takes hold of [param victim]. False when they cannot be held: dead, already held,
## or the special already holds somebody.
func pin(entity: int, npc: GSNpcInstance, victim: StringName, kind: StringName) -> bool:
	var player = game.player_by_id(victim)

	if player == null or not player.is_alive() or player.is_pinned() or player.watching:
		return false

	# Still behind its loading cover: it cannot see or move, and a hold would damage it.
	if not game.can_be_harmed(victim):
		return false

	if victim_of(entity) != &"":
		return false

	# Only a ram's carry and a choke may take a downed survivor; a leaper or a rider on somebody
	# already on the floor is a special wasting itself, and the genre does not allow it.
	if player.is_down() and kind != CHOKE and kind != CARRY and kind != EAT:
		return false

	pins[victim] = {"npc": npc, "entity": entity, "kind": kind, "since": game.now(), "dealt": 0.0}
	player.pinned_by = entity
	player.pin_kind = kind
	var _held: bool = player.controller.add_modifier(ZzController.PINNED)
	player.using = &""
	game.cancel_use(player)
	pinned.emit(victim, kind, entity)
	return true


## Lets go of [param victim], for [param why] (`shoved`, `killed`, `let go`, `died`).
func release(victim: StringName, why: StringName) -> void:
	var held: Variant = pins.get(victim)

	if held == null:
		return

	pins.erase(victim)
	var kind: StringName = (held as Dictionary)["kind"]
	var player = game.player_by_id(victim)

	if player != null:
		player.pinned_by = 0
		player.pin_kind = &""
		var _off: bool = player.controller.remove_modifier(ZzController.PINNED)

	var npc: GSNpcInstance = (held as Dictionary)["npc"]

	if npc != null and npc.node != null and is_instance_valid(npc.node) and npc.node is ZzZombieBody:
		(npc.node as ZzZombieBody).anchored = false

	if npc != null and npc.is_alive() and npc.brain != null and npc.brain.has_method(&"pin_released"):
		npc.brain.call(&"pin_released", victim, why)

	released.emit(victim, kind, why)


func release_by(entity: int, why: StringName) -> void:
	var victim := victim_of(entity)

	if victim != &"":
		release(victim, why)


## Whom [param entity] holds, or empty.
func victim_of(entity: int) -> StringName:
	for victim: StringName in pins:
		if int((pins[victim] as Dictionary)["entity"]) == entity:
			return victim

	return &""


func holder_of(victim: StringName) -> GSNpcInstance:
	var held: Variant = pins.get(victim)
	return (held as Dictionary)["npc"] if held != null else null


func kind_of(victim: StringName) -> StringName:
	var held: Variant = pins.get(victim)
	return (held as Dictionary)["kind"] if held != null else &""


## Before the survivors move: every victim's velocity toward where they are being taken.
# native-twin: GSSimZzPins.steer
func steer(_delta: float) -> void:
	if _native != null and not pins.is_empty():
		_native.steer(self)


## After the survivors move: the special sits where it should on its victim, and the damage.
# native-twin: GSSimZzPins.advance
func advance(delta: float) -> void:
	if _native != null and not pins.is_empty():
		_native.advance(self, delta)


## The eat's phases, in order, with their profile keys: grab, lift, bite, swallow.
const EAT_PHASES: Array[StringName] = [&"grab", &"lift", &"bite", &"swallow"]


## Seconds of each eat phase from the monster's profile [param meta].
static func eat_durations(meta: Dictionary) -> Array[float]:
	return [float(meta.get("eat_grab_seconds", 0.6)), float(meta.get("eat_lift_seconds", 0.8)),
		float(meta.get("eat_bite_seconds", 2.4)), float(meta.get("eat_swallow_seconds", 1.0))]


## The whole sequence's length in seconds.
static func eat_total(meta: Dictionary) -> float:
	var sum := 0.0
	for d in eat_durations(meta):
		sum += d
	return sum


## The phase at [param elapsed] seconds: {"phase": name, "t": 0..1 inside it, "done": bool}.
static func eat_phase(elapsed: float, meta: Dictionary) -> Dictionary:
	var left := elapsed
	var durations := eat_durations(meta)

	for i in durations.size():
		if left < durations[i] or i == durations.size() - 1:
			return {"phase": EAT_PHASES[i], "t": clampf(left / maxf(durations[i], 0.001), 0.0, 1.0),
				"done": elapsed >= eat_total(meta)}
		left -= durations[i]

	return {"phase": &"swallow", "t": 1.0, "done": true}


## A shove reaching [param victim] or their special: frees them, unless it is a carry.
func shoved(victim: StringName) -> bool:
	var kind := kind_of(victim)

	if kind == &"" or kind == CARRY or kind == EAT:
		return false

	var npc := holder_of(victim)
	release(victim, &"shoved")

	if npc != null and npc.is_alive() and npc.brain != null and npc.brain.has_method(&"stagger"):
		var away := npc.position() - (game.player_by_id(victim).controller.state.position as Vector3)
		npc.brain.call(&"stagger", away, 1.4, 6.0)

	return true


func clear() -> void:
	for victim: StringName in pins.keys():
		release(victim, &"cleared")


func describe_lines() -> PackedStringArray:
	var out := PackedStringArray()

	for victim: StringName in pins:
		var held: Dictionary = pins[victim]
		out.append("  %s %s by %d for %.1f s" % [String(victim), String(held["kind"]), int(held["entity"]),
			game.now() - float(held["since"])])

	return out
