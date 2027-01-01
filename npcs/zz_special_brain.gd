extends "zz_zombie_brain.gd"

## What every special infected shares: it chooses its victim rather than taking whoever is
## nearest, approaches where it cannot be seen, backs off when it is losing, and claws when it is
## cornered with its ability spent.
##
## [b]A special is only frightening if it picks well.[/b] The obvious brain — run at the nearest
## survivor and use the ability in range — dies to the first person who turns round. So each one
## scores the team ([method choose_victim]): somebody alone is worth far more than somebody in a
## group, somebody looking the other way more than somebody facing it, and each kind adds what
## suits it (a spitter wants somebody who cannot move; a ram wants a straight line; a strangler
## wants the one at the back). And it approaches to a place the TEAM cannot see
## ([method hidden_spot_near]), not just the victim: a leaper that waits behind a car on the
## team's side of the street is a leaper that is shot before it jumps.
##
## [b]They work together without being told.[/b] Before using its ability a special asks whether
## the team is already busy (in gs-sim): a mob on them, a teammate pinned, somebody
## down. If not, and its victim is not alone, it waits a few seconds out of sight for a better
## moment — which is how a strangler's pull lands in the middle of a mob, and how a leaper
## pounces on whoever went to help.

## Where it is in its approach.
const APPROACH := &"approach"
const WAIT := &"wait"
const RETREAT := &"retreat"
const CLAW := &"claw"

var victim: StringName = &""
var _hide_spot: Vector3 = Vector3.INF
var _hide_for: StringName = &""
var _hide_at_time: float = -INF
var _retreat_until: float = -1.0

## Its health when it last broke off hurt: it breaks off again only once hurt below that.
var _retreated_at_health: float = 1.0
var _cooldown_until: float = 0.0
var _waited_since: float = -1.0
var _park_best: float = INF
var _park_since: float = 0.0
var _rush_until: float = -1.0


func _build() -> void:
	var seed_id := npc.seed if npc != null else 0
	character = GSNpcAiCharacter.preset(&"hard").with_seed(seed_id)
	character.reaction_time = lerpf(0.2, 0.45, GSNpcAiNode.deterministic_unit(seed_id, 5011))
	character.view_turn_deg = 540.0
	character.memory_time = 20.0
	character.tactics = 0.9
	character.aggression = 0.7
	go(APPROACH)
	if npc != null:
		npc.sight_scale = 1.0


## The survivor this special should go for, or empty. Kinds add to the score with
## [method _victim_bonus]; lower is better.
func choose_victim() -> StringName:
	return mind().choose_victim(self)  # perf-lint: allow dynamic_call a native class reached by name


## Whether [param id] can be this kind's victim at all. Up and unpinned, by default.
func _victim_allowed(id: StringName) -> bool:
	return survivor_is(id, &"up") and not survivor_is(id, &"pinned")


## A kind's own preference: negative is more attractive.
func _victim_bonus(_id: StringName, _at: Vector3) -> float:
	return 0.0


## A navigable place within [param near]..[param far] of [param id] that no survivor can see,
## preferring the one closest to here. INF when there is none.
##
## Remembered for a couple of seconds, because asking the sight lines of thirty candidates is
## not something to do every tick.
func hidden_spot_near(id: StringName, near: float, far: float, need_line_to_victim: bool = false) -> Vector3:
	return mind().hidden_spot_near(self, id, near, far, need_line_to_victim)  # perf-lint: allow dynamic_call a native class reached by name


## Breaks off: runs from the nearest survivor until out of sight or [param seconds] pass.
func begin_retreat(seconds: float = 5.0) -> void:
	_retreat_until = now() + seconds
	go(RETREAT)


## Who it can catch or knock: everybody but the player who holds it (their body rides this one).
# native-twin: GSSimZzBrains.hunted
func _survivors() -> Array:
	return mind().hunted(self)  # perf-lint: allow dynamic_call a native class reached by name


func cooled_down() -> bool:
	return now() >= _cooldown_until


# hot-script: rules runs on an event: once when a pin ends. Per-tick work here: WRITE IT IN RUST.
func cool_down(seconds: float) -> void:
	_cooldown_until = now() + seconds


## Waits out of sight for the team to be busy, up to six seconds. True when it is time.
func ready_to_strike(target: StringName) -> bool:
	return mind().ready_to_strike(self, target)  # perf-lint: allow dynamic_call a native class reached by name


## The default: retreat when hurt, claw when cornered, otherwise the kind's own [method _special].
func _decide(delta: float) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	mind().special_decide(self, delta)  # perf-lint: allow dynamic_call a native class reached by name


## Whether this kind breaks off when hurt. The ram and the brute do not.
func _may_retreat() -> bool:
	return true


## The kind's own behaviour while free. Called with [member victim] chosen.
func _special(_delta: float) -> void:
	pass


## Held by a player: a pinned catch keeps the body (so the pin ends as it does for the AI), else
## the kind's own [method _driven_special].
func _driven_ability(delta: float, pressed: int) -> bool:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	var h := horde()

	if h != null and h.call(&"pinning", npc) != &"":
		_holding(delta)
		return true

	return _driven_special(delta, pressed)


## The kind's trick on the ability button; true while it has the body. [member victim] is not set. gs-sim plays the
## special a pack's brain names in `native_act` without asking this; a class that overrides it is asked instead.
func _driven_special(delta: float, pressed: int) -> bool:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	return mind().mutant_driven(self, delta, pressed)  # perf-lint: allow dynamic_call a native class reached by name


## Where the holder faces, as a flat unit vector.
func driven_forward() -> Vector3:
	return Basis(Vector3.UP, drive.yaw) * Vector3.FORWARD if drive != null else Vector3.FORWARD


## Where the holder looks, pitch included, as a unit vector.
func driven_aim() -> Vector3:
	if drive == null:
		return Vector3.FORWARD

	return Basis.from_euler(Vector3(drive_pitch, drive.yaw, 0.0)) * Vector3.FORWARD


## The point the holder looks at from [param from]: the world along their view within
## [param reach], else the far end of it (a lob into the open lands about that far out).
func driven_target(from: Vector3, reach: float) -> Vector3:
	var to := from + driven_aim() * reach
	var h := horde()
	var game: Object = h.get(&"game") if h != null else null

	if game != null and game.has_method(&"ray_hit"):
		var hit: Vector3 = game.call(&"ray_hit", from, to)
		if hit != Vector3.INF:
			return hit

	return to


## While it has hold of somebody.
func _holding(_delta: float) -> void:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	halt()
	body().anim = ZzZombieBody.Anim.PIN


## Told by the game that its hold was broken.
# hot-script: rules runs on a player, entity or button event. Per-tick work here: WRITE IT IN RUST.
func pin_released(_victim: StringName, why: StringName) -> void:
	if why == &"shoved":
		cool_down(3.0)


## Close-range claws when its ability is spent and a survivor is on top of it.
func claw_if_close(speed: float, within: float = 2.5) -> bool:
	return mind().claw_if_close(self, speed, within)  # perf-lint: allow dynamic_call a native class reached by name


## The ballistic launch from [param from] that lands on [param to] at about [param speed]
## horizontally. Clamped so it is a jump and not a flight.
static func launch_to(from: Vector3, to: Vector3, speed: float, gravity: float = 20.0) -> Vector3:
	var flat := Vector3(to.x - from.x, 0.0, to.z - from.z)
	var distance := flat.length()
	var t := maxf(distance / maxf(speed, 1.0), 0.2)
	var up := ((to.y - from.y) + 0.5 * gravity * t * t) / t
	return flat.normalized() * (distance / t) + Vector3(0.0, clampf(up, 2.0, 14.0), 0.0)


## Where [param id] will be in [param seconds], from their velocity as remembered.
func lead(id: StringName, seconds: float) -> Vector3:
	return mind().lead(self, id, seconds)  # perf-lint: allow dynamic_call a native class reached by name
