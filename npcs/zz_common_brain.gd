extends "zz_zombie_brain.gd"

## The common infected: the crowd. idle -> alert (saw, heard, hit, or a neighbour screamed) -> chase when it knows who,
## investigate when it only knows where; lure goes to something beeping or burning. Only [member ZzConfig.attackers_per_survivor]
## go at one person while the rest circle (the state table and design: docs/comment-notes.md).

enum Idle { STAND, SIT, FEED, MILL, SHAMBLE }

## How far an idle common sees, as a share of its definition's range, by what it is doing.
const IDLE_SIGHT := {Idle.STAND: 0.5, Idle.SIT: 0.38, Idle.FEED: 0.3, Idle.MILL: 0.5, Idle.SHAMBLE: 0.55}
const ALERT_SIGHT := 1.4

## A scream, before it runs.
const ALERT_MIN := 0.35
const ALERT_MAX := 0.9

## The ring the commons without an attack slot hold round a survivor.
const RING_MIN := 2.1
const RING_MAX := 3.4

var idle_kind: int = Idle.STAND
var home: Vector3 = Vector3.ZERO

## This one's own speed, ring and reactions, off its seed.
var pace: float = 1.0

## Fixed per zombie, so the same ones run for as long as an Angry Box does.
var runner_roll: float = 0.0
var ring: float = 2.6

var _alert_for: float = 0.5
var _alert_target: StringName = &""
var _alert_noise: Vector3 = Vector3.INF
var _mill_goal: Vector3 = Vector3.INF
var _mill_wait_until: float = 0.0
var _stuck_at: Vector3 = Vector3.INF
var _stuck_since: float = 0.0
## Hops at one place that did not free it, and where the last was.
var _hops: int = 0
var _last_hop_at: Vector3 = Vector3.INF
var _woken_at: float = INF


func _build() -> void:
	var seed_id := npc.seed if npc != null else 0
	var roll := GSNpcAiNode.deterministic_unit(seed_id, 4111)

	# Mostly standing and milling; a few sitting against things; fewer feeding on the floor.
	if roll < 0.32:
		idle_kind = Idle.STAND
	elif roll < 0.55:
		idle_kind = Idle.MILL
	elif roll < 0.72:
		idle_kind = Idle.SHAMBLE
	elif roll < 0.88:
		idle_kind = Idle.SIT
	else:
		idle_kind = Idle.FEED

	pace = lerpf(0.88, 1.12, GSNpcAiNode.deterministic_unit(seed_id, 4127))
	runner_roll = GSNpcAiNode.deterministic_unit(seed_id, 4153)
	ring = lerpf(RING_MIN, RING_MAX, GSNpcAiNode.deterministic_unit(seed_id, 4133))
	_alert_for = lerpf(ALERT_MIN, ALERT_MAX, GSNpcAiNode.deterministic_unit(seed_id, 4139))
	home = npc.position() if npc != null else Vector3.ZERO

	# Its own reactions: a sleepy one is a second slow, an edgy one is a tenth.
	character = GSNpcAiCharacter.preset(&"normal").with_seed(seed_id)
	character.reaction_time = lerpf(0.15, 0.9, GSNpcAiNode.deterministic_unit(seed_id, 4153))
	character.view_turn_deg = 360.0
	character.memory_time = 12.0
	character.alertness = 1.0
	go(&"idle")
	_set_sight(IDLE_SIGHT[idle_kind])


## How far it sees and hears, as a share of the kind's, through the character's alertness (gs-npc-ai writes it onto the
## instance's `sight_scale` and reads it for hearing). A sight scale written straight onto the instance is overwritten by
## the brain on its next character refresh.
func _set_sight(scale: float) -> void:
	if character != null:
		character.alertness = clampf(scale, 0.1, 2.0)
	if npc != null:
		npc.sight_scale = scale


## Woken by something it did not see itself. [param who] may be empty; [param where] may be INF.
func wake(who: StringName, where: Vector3, delay: float = 0.0) -> void:
	if state != &"idle" and state != &"investigate":
		return

	_alert_target = who
	_alert_noise = where
	_woken_at = now() + delay


func force_target(id: StringName) -> void:
	super(id)

	if state == &"idle" or state == &"investigate" or state == &"lure":
		_begin_alert(id, Vector3.INF, 0.15)


func lure_to(at: Vector3) -> void:
	super(at)

	if at != Vector3.INF:
		go(&"lure")
		_set_sight(ALERT_SIGHT)


## Has this one reached its place round a lure? Each stops at its own ring, so a crowd spreads.
func at_lure() -> bool:
	return lure != Vector3.INF and flat_distance(npc.position(), lure) <= ring


## One think of the common's state machine (idle, alert, investigate, chase, lure), in gs-sim.
func _decide(_delta: float) -> void:
	mind().common_decide(self)  # perf-lint: allow dynamic_call a native class reached by name


func _begin_alert(who: StringName, where: Vector3, extra: float) -> void:
	mind().begin_alert(self, who, where, extra)  # perf-lint: allow dynamic_call a native class reached by name


func describe() -> Dictionary:
	var out := super.describe()
	out["idle"] = Idle.keys()[idle_kind]
	return out
