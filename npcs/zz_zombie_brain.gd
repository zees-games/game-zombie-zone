extends "zz_zombie_brain_move.gd"

const ZzUnstick := preload("../game/zz_unstick.gd")

## What every zombie's mind shares: the horde it reports to, the body it moves, a swing that
## lands half a second after it starts, a stagger when shoved, and a target it may be given
## rather than have to find.
##
## [b]Extended by PATH rather than by name[/b] (the `extends` above), because a brain in a
## mounted gs-cloud pack cannot resolve a `class_name`. The same goes for every brain under
## `npcs/`.
##
## [b]No behaviour tree.[/b] gs-npc-ai's notes say it plainly: "a zombie has four states", and a
## tree for four states is a state machine with extra steps and worse debugging. Each kind's
## brain is a hand-written machine in [method _decide]; what this class takes from gs-npc-ai is
## everything round the decision — the memory that forgets, the squad's attack slots and its
## ring round a survivor's back, what it can hear, its reaction time and turn rate — which is
## the part that took that addon's suite three hundred checks to get right.
##
## [b]Steering writes a wish; the body moves.[/b] See [ZzZombieBody]. gs-npc's own
## `steer_toward` moves the body itself, once per call; overridden here so steering, a shove
## and gravity are one move a tick.


## Seconds from a swing's start to its hit, and from the hit until it is over; `GSSimZzBrains` keeps the same two. For a kind
## with a swing of its own (`_advance_swing`).
const SWING_WINDUP := 0.32
const SWING_RECOVER := 0.55

## The drive's attack button (the player's fire).
const DRIVE_ATTACK := 1

## The drive's ability button (the player's shove key): a special's leap, charge or spit.
const DRIVE_ABILITY := 2

## A holder's view pitch in radians, up positive ([ZzPossession] sets it from their command).
var drive_pitch: float = 0.0

## What the brain is doing, for a describe() and for a subclass's own machine.
var state: StringName = &"idle"
var state_since: float = 0.0

## A survivor this zombie was GIVEN — a mob's, bile's, a special's choice — as a candidate id.
## Chased whether or not it can be perceived. Empty when it has none.
var forced: StringName = &""
## Set by tools/special_reach: walk the shared steering to this point and nothing else (no tactics), so a kind's ground limits show.
var probe_goal: Vector3 = Vector3.INF

## A place to go regardless of survivors: a beeping thing, a noise. INF when none.
var lure: Vector3 = Vector3.INF

## Staggered until, in simulated seconds.
var stagger_until: float = -1.0

## The swing in progress: when it started (INF when none), at whom, and whether it has landed.
var _swing_at: float = INF
var _swing_victim: StringName = &""
var _swing_landed: bool = false
var _swing_down: bool = false
var _next_swing: float = 0.0

## Thinking less often far from everybody (see [method _npc_think]): seconds of thought owed,
## the ticks since the last, and how far the nearest survivor was when last asked.
var _owed_delta: float = 0.0
var _since_thought: int = 0
var _nearest: float = 0.0
var _nearest_at: float = -INF
## Ticks the next thought spans, decided after each thought (and 1 on a stagger), not every tick.
var _every: int = 1

## Whether its last thought ended tearing at a barricade: one at the boards thinks every other
## tick, because all it decides there is to keep tearing.
var bashing: bool = false

## Where, how long and at which step the unstick watchdog (in gs-sim) has it standing still.
var _watch_at: Vector3 = Vector3.INF
var _watch_for: float = 0.0
var _watch_stage: int = 0
## The last few remedies tried ("t what result"), for tools/stuck_meter.gd's capture.
var unstick_log: PackedStringArray = PackedStringArray()


func _npc_ready() -> void:
	super()
	state_since = context.now if context != null else 0.0
	var h := horde()
	var config: Variant = h.get(&"config") if h != null else null

	if config != null:
		squad_pull_interval = float(config.squad_pull_interval)
		path_reuse_thoughts = int(config.path_reuse_thoughts)


func now() -> float:
	return maxf(context.now if context != null else 0.0, _driven_clock)


## A held body's own clock. The shared one moves only when this body's senses run, which a body
## nobody is near and nothing is hunting need not do, so a swing would never land or end.
var _driven_clock := 0.0


func go(next: StringName) -> void:
	if next == state:
		return

	state = next
	state_since = now()


func in_state_for() -> float:
	return now() - state_since


## Walks the graph to [param to], kept apart from the crowd.
func go_to(to: Vector3, speed: float, spacing: float = 1.1) -> void:
	mind().go_to(self, to, speed, spacing)  # perf-lint: allow dynamic_call a native class reached by name


## Closes on [param at], by way of the choke the horde gave this zombie when it is a long way off
## (`ZzHorde.waypoint_for`): so a horde comes by every way in and not down one in a line. Near its
## quarry, or with no notes, exactly [method go_to].
func chase_to(at: Vector3, speed: float, spacing: float = 1.1) -> void:
	mind().chase_to(self, at, speed, spacing)  # perf-lint: allow dynamic_call a native class reached by name


# Knowing where survivors are

## The survivor this zombie is after: one it was given, or one it perceived. Empty for none.
func quarry() -> StringName:
	return mind().quarry(self)  # perf-lint: allow dynamic_call a native class reached by name


## Where [param id] is now, or INF.
func survivor_at(id: StringName) -> Vector3:
	var h := horde()
	return h.call(&"survivor_position", id) if h != null else Vector3.INF


## A fact about a survivor: `down`, `pinned`, `biled`, `up`, `alive`. False when unknown.
func survivor_is(id: StringName, what: StringName) -> bool:
	var h := horde()
	return h != null and bool(h.call(&"survivor_is", id, what))


## Whether nothing solid is between two points.
func clear_line(from: Vector3, to: Vector3) -> bool:
	var h := horde()
	return h == null or bool(h.call(&"line_clear", from, to))


func distance_to(id: StringName) -> float:
	var at := survivor_at(id)
	return INF if at == Vector3.INF else flat_distance(npc.position(), at)


static func flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# Fighting

## Starts a swing at [param victim] if one can start now. The hit lands about a third of a second
## later, and only if they are still in reach and in front: a survivor who backs off in time
## takes nothing, which is the whole of melee feeling fair.
func swing_at(victim: StringName) -> bool:
	return mind().swing_at(self, victim)  # perf-lint: allow dynamic_call a native class reached by name


## Whether a swing at [param victim] is a ground strike: they are downed and the rule is on. A
## crawler is already low and keeps its own swing.
func strikes_down(victim: StringName) -> bool:
	var h := horde()

	if h == null or body() == null or body().kind == &"crawler" or not survivor_is(victim, &"down"):
		return false

	return (h.call(&"down_attack_rules") as Vector2).x > 0.5


func swinging() -> bool:
	return _swing_at != INF


## The anim to show while a swing runs: the ground strike when it started on a downed survivor,
## the standing swing otherwise. For the brains that set their own anim every tick (brute, oil
## monster, mutant), which would otherwise overwrite the strike [method swing_at] chose.
func swing_anim() -> int:
	return ZzZombieBody.Anim.STRIKE_DOWN if _swing_down else ZzZombieBody.Anim.ATTACK


## Advances a swing in progress. Called every think by every brain.
func _advance_swing() -> void:
	mind().advance_swing(self)  # perf-lint: allow dynamic_call a native class reached by name


## A burning zombie swings faster; a staggered one does not swing.
func _attack_scale() -> float:
	return mind().attack_scale(self)  # perf-lint: allow dynamic_call a native class reached by name


func cancel_swing() -> void:
	_swing_at = INF


## Knocked back along [param direction] for [param seconds]. Called by the horde: a shove, a
## blast, a shotgun at point blank.
func stagger(direction: Vector3, seconds: float, strength: float = 4.0) -> void:
	stagger_until = maxf(stagger_until, now() + seconds)
	_every = 1

	if has_method(&"pace_every"):
		call(&"pace_every", 1)
	cancel_swing()
	var b := body()

	if b != null:
		b.shove(Vector3(direction.x, 0.0, direction.z).normalized() * strength)
		b.anim = ZzZombieBody.Anim.STAGGER

	_on_staggered(direction)


func staggered() -> bool:
	return now() < stagger_until


## For a special that lets go of what it held when shoved.
func _on_staggered(_direction: Vector3) -> void:
	pass


## Told to go after [param id] whatever it can see: a mob, bile, the director.
func force_target(id: StringName) -> void:
	forced = id


## Told to go to [param at] and stay there: a lure.
func lure_to(at: Vector3) -> void:
	lure = at


# The tick

## One whole think. gs-npc's own pass runs a zombie's thinks in gs-sim and calls this only for a brain that
## overrides it.
func _npc_think(delta: float) -> void:
	mind().think(self, delta)  # perf-lint: allow dynamic_call a native class reached by name


## The spawner counts the ticks between thoughts when its pacing is on (gs-npc GSNpcPacing): the same
## thoughts as [method _npc_think], without a call into every brain every tick.
func paces() -> bool:
	return true


func think_paced(owed: float) -> int:
	age += owed
	return mind().think(self, owed)  # perf-lint: allow dynamic_call a native class reached by name


func _pace_take() -> Array:
	return [_since_thought, _owed_delta, _every]


func _pace_give(since: int, owed: float, every: int) -> void:
	_since_thought = since
	_owed_delta = owed
	_every = every


## A player holds this body (see [ZzPossession]): its own wish from the player's keys, a swing on
## the attack press at whoever is in reach in front, and the swing, stagger and freeze rules the AI
## obeys. A special's trick goes through [method _driven_ability] on the ability button.
func _npc_driven(delta: float) -> void:
	bashing = false
	if npc == null or not npc.is_alive() or body() == null or drive == null:
		return

	_driven_clock = maxf(_driven_clock + delta, context.now if context != null else 0.0)

	var h := horde()
	if h != null and float(h.get(&"zombie_speed_scale")) <= 0.0:
		halt()
		cancel_swing()
		return

	_advance_swing()

	var pressed := drive.take_pressed()

	if staggered():
		halt()
		return

	if _driven_ability(delta, pressed):
		return

	var b := body()
	var speed := npc.def.move_speed if npc.def != null else 3.0
	var wish := drive.wish_velocity(speed)

	if drive.buttons & DRIVE_ATTACK != 0 or pressed & DRIVE_ATTACK != 0:
		var victim := _victim_in_front()
		if victim != &"":
			swing_at(victim)

	if swinging():
		wish = Vector3.ZERO

	b.wish = wish
	b.rotation.y = drive.yaw
	b.anim = swing_anim() if swinging() else (ZzZombieBody.Anim.RUN if wish != Vector3.ZERO else ZzZombieBody.Anim.IDLE)


## A kind's trick while a player holds it. [param pressed] is the buttons that went down this tick
## ([constant DRIVE_ABILITY] among them). True when the trick has the body this tick (a leap in the
## air, a charge, a spit), so the walk and the swing stand aside. The common zombie has none.
func _driven_ability(_delta: float, _pressed: int) -> bool:
	return false


## The nearest living survivor within a swing's reach and in front of the held body.
func _victim_in_front() -> StringName:
	var h := horde()
	if h == null:
		return &""

	var reach := tune(&"reach", 1.5) + 0.3
	var forward := Basis(Vector3.UP, drive.yaw) * Vector3.FORWARD
	var best := &""
	var best_d := INF

	for id: StringName in h.call(&"survivor_ids"):
		var at := survivor_at(id)
		if at == Vector3.INF:
			continue
		var to := at - npc.position()
		to.y = 0.0
		var d := to.length()
		if d > reach or d < 0.001 or to.normalized().dot(forward) < 0.3:
			continue
		if d < best_d:
			best_d = d
			best = id

	return best


## A stuck zombie's two remedies, the queries gs-sim's watchdog asks for when its time runs out: a step along
## where it was going, then the nearest clear ground toward its quarry.
func _unstick_nudge(forward: Vector3) -> bool:
	return ZzUnstick.nudge(body(), forward)


## Boxed in by furniture, every clear spot lies behind a piece of it: the second try steps over that.
func _unstick_relocate(aim: Vector3) -> bool:
	return ZzUnstick.relocate(body(), aim) or ZzUnstick.relocate(body(), aim, true)


## Remembers a remedy tried, keeping the last six.
func note_unstick(what: String) -> void:
	unstick_log.append("%.1f %s at %s" % [now(), what, npc.position().snappedf(0.1)])
	if unstick_log.size() > 6:
		unstick_log.remove_at(0)


## A kind's own machine. Called every think after sensing, unless staggered.
func _decide(_delta: float) -> void:
	pass


## The default melee behaviour every kind falls back on: close in and hit. Returns false when
## there is nobody to fight.
func melee_chase(speed: float) -> bool:
	return mind().melee_chase(self, speed)  # perf-lint: allow dynamic_call a native class reached by name


func _npc_died(by: StringName) -> void:
	super(by)
	var b := body()

	if b != null:
		b.anim = ZzZombieBody.Anim.DEAD
		b.wish = Vector3.ZERO


func describe() -> Dictionary:
	var out := super.describe()
	out["state"] = String(state)
	out["forced"] = String(forced)
	return out
