extends CharacterBody3D

## One zombie's body: where it is, how it moves, and what it looks like it is doing.
##
## [b]The brain wishes, the body moves, once a tick.[/b] gs-npc's own steering calls
## `move_and_slide` from inside the brain, once per call, with gravity only while it is
## steering — so a zombie that stopped to swing hung in the air at whatever height it stood,
## and one that both steered and was shoved slid twice. Here a brain writes [member wish] (the
## horizontal velocity it wants) and the horde calls [method advance] once per tick, which adds
## the shove ([member push]), the fall, a leap in flight, and moves it once.
##
## [b]The same scene is the server's zombie and a client's picture of one.[/b] On a client it
## never moves itself: [member mirror] is set, collision is off, and the net behaviour writes
## its position; [ZzZombieView] draws it from [member kind], [member variant], [member anim] and
## [member flags].

## What it looks like it is doing. Replicated as one small integer; a client chooses a clip by
## it, and nothing on the server reads it back.
enum Anim {
	IDLE, WALK, RUN, ATTACK, STAGGER, SIT, FEED, CROUCH, LEAP, PIN, VOMIT, SPIT, CHARGE, CARRY,
	THROW, CRY, RAGE, TONGUE, DEAD, SHAMBLE,
	# Appended, never inserted: the value is replicated in 5 bits (ZzNpcNet), so 31 is the last.
	CRAWL, SCREAM, GRAB, BLOCK, STRIKE_DOWN,
	# The mutant's: a jetpack in flight, the charge-up, the dive, the landing, a gravity gun firing.
	FLY, CHARGE_UP, DIVE, SLAM, ZAP,
	# The oil monster eating a downed survivor (30 of the 31 the wire holds).
	EAT,
}

## Bits of [member flags].
const FLAG_BURNING := 1
const FLAG_ENRAGED := 2
const FLAG_MOB := 4
const FLAG_STARTLED := 8
const FLAG_BILED := 16

## A limb came off (the server's shot, or a mirror told by [member limb_mask]).
signal limb_severed(limb: StringName, info: Dictionary)

## Which kind, from the catalogue. Set by the horde as it spawns, and on a client from the
## announcement.
var kind: StringName = &"common"

## A number per zombie that picks its body, skin and tint, so a crowd is not one person.
var variant: int = 0

var anim: int = Anim.IDLE
var flags: int = 0
## Where the last shot that hurt it landed, for the flinch ([method ZzZombieLimbs.hit_code]): 0 when none yet. Replicated in 5 bits.
var hit_code: int = 0

## Its health as last heard: the server's own, or a client's from the snapshot. A client's view
## flinches when it drops.
var health: float = -1.0

## How it fell, once it is dead: decided by the server (`ZzHorde.decide_death`), sent with
## NPC_GONE, and read by the view. Null until then, and on a client that was not told.
var death: GSPlayerDeath = null

## Its shootable limbs (`ZzZombieLimbs.attach` makes them); null for a kind without any.
var limbs: GSNpcLimbs = null

## Replicated: bit `i` is set when the `i`th limb in config order is gone. Setting it severs the missing ones.
var limb_mask: int = 0:
	set(value):
		limb_mask = value
		if limbs != null:
			GSSimNpcLimbs.apply_mask(limbs, value)

## The horizontal velocity the brain wants this tick.
var wish: Vector3 = Vector3.ZERO

## Whether a physics prop holds it up, and its arms' strength against one, a common's being 1. For gs-sim's
## GSSimPropField.crowd, which writes the first and reads the second; while the brain is `bashing` too,
## GSSimHordeBodies.begin stands the body there, turned to the prop and swinging.
var at_prop: bool = false
var bash_scale: float = 1.0

## Velocity something else put into it — a shove, a blast — that decays on its own.
var push: Vector3 = Vector3.ZERO

## A leap in progress: true from the jump until it lands. Its velocity is [member velocity].
var flying: bool = false
var landed_this_tick: bool = false

## Under its own thrust (a jetpack): [member hover_velocity] is the whole velocity, gravity off.
var hovering: bool = false
var hover_velocity: Vector3 = Vector3.ZERO

## Held in place by the game (pinning somebody, or being carried along a tongue).
var anchored: bool = false

## A client's copy: drawn, never simulated.
var mirror: bool = false

var radius: float = 0.32
var height: float = 1.75
## The collision capsule's height when it is less than [member height] (the brute stoops under a 2.4 m lintel; its hitboxes keep the full height).
var fit_height: float = 0.0

## How fast a shove dies away, per second.
const PUSH_DECAY := 6.0

const GRAVITY := 20.0
## The fastest a zombie falls, m/s. Gravity used to add up for as long as a body was off the
## floor: one wedged beside a prop for half a minute carried hundreds of metres a second down,
## and two left the school's car park through its floor (zz-mall-floor-falls-1).
const FALL_FASTEST := 25.0
## Ticks a leap may last before the body walks again whether or not it has landed: a leaper
## or a hopping common resting on something too steep to be a floor stayed `flying` (no
## steering) for 1804 ticks, then fell out of the map.
const LEAP_LONGEST := 64 * 3

## The highest lip a grounded mover is lifted over (a converted map's stair rise is 0.42).
const STEP_UP := 0.45

var _shape: CollisionShape3D = null


func _ready() -> void:
	floor_snap_length = 0.5
	floor_max_angle = deg_to_rad(50.0)
	safe_margin = 0.02
	_shape = CollisionShape3D.new()
	_shape.name = "Shape"
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius
	capsule.height = maxf(fit_height if fit_height > 0.0 else height, radius * 2.0 + 0.05)
	_shape.shape = capsule
	_shape.position = Vector3(0.0, capsule.height * 0.5, 0.0)
	add_child(_shape)

	if mirror:
		collision_layer = 0
		collision_mask = 0


## Sizes the capsule from the kind's definition.
func configure(def: GSNpcDef) -> void:
	if def == null:
		return

	kind = def.id
	at_prop = false
	radius = float(def.meta.get("radius", radius))
	height = float(def.meta.get("height", height))
	fit_height = float(def.meta.get("fit_height", 0.0))

	if _shape != null:
		var capsule := _shape.shape as CapsuleShape3D
		capsule.radius = radius
		capsule.height = maxf(fit_height if fit_height > 0.0 else height, radius * 2.0 + 0.05)
		_shape.position = Vector3(0.0, capsule.height * 0.5, 0.0)


## Ticks between moves (set by the brain): 1 near anybody, more far from everybody, where a
## zombie moving twice as far every second tick looks the same from thirty metres and costs
## half the sweeps. [method tick] keeps the time owed and moves it in one go.
var stride: int = 1
var _waited: int = 0

## What the horde multiplies the wish by when it moves (a sprinters wave, a box that slows the
## horde). Kept apart from [member wish]: written onto the wish each tick, it compounded on a
## zombie that thinks only every second or fourth tick (a sprinters wave's far zombies ran at
## three times the pace by their next thought).
var speed_scale: float = 1.0

## Where it last stood on the floor, for the horde to say where one that fell out left the map.
var last_floor_at: Vector3 = Vector3.INF

## Ticks since it last leapt (a special's jump, a common's climb), for the same question.
var ticks_since_leap: int = 1 << 30

## Up a ladder: the height (world, feet) it climbs to, -INF when it is not on one. Set by the brain from the horde's
## ladders ([code]ZzHorde.ladder_top[/code]) each time it steers; the body rises at [member climb_speed] with no gravity
## until its feet reach it, then walks on. A zombie's graph takes a ladder both ways only because of this.
var climb_top: float = -INF

## Metres a second up a ladder (`zz_zombie_ladder_speed`).
var climb_speed: float = 3.0

## Of its wish, the share it keeps sideways while it climbs: into the ladder, and over the lip at the top.
const CLIMB_DRIFT := 0.5


## Whether it is on a ladder now.
func climbing() -> bool:
	return climb_top > global_position.y and climb_speed > 0.0 and not flying and not hovering


## Sets [member stride], spreading the strided bodies over the ticks rather than all moving on
## the same one.
func set_stride(ticks: int) -> void:
	ticks = maxi(ticks, 1)

	if ticks != stride:
		stride = ticks
		_waited = variant % ticks


## The horde's call every tick: moves now, or counts the tick toward the next strided move. A
## body in the air or being shoved moves every tick whatever its stride.
## [param count] steps of [param delta] each at once (a horde moved once per drawn frame).
# hot-script: hook runs only for a body whose own script overrides a step; gs-sim ticks the rest
func tick(delta: float, count: int = 1) -> void:
	_waited += count
	ticks_since_leap += count

	if _waited < stride and not flying and not hovering and push.length_squared() < 0.0004:
		landed_this_tick = false
		return

	var ticks := _waited
	_waited = 0
	advance(delta * float(ticks), ticks)


## One move of [param ticks] ticks' worth ([param delta] is their whole time), on the server only.
## move_and_slide moves by the engine's own tick: a strided move scales the velocity for the sweep, then restores it.
# hot-script: hook runs only for a body whose own script overrides a step; gs-sim ticks the rest
func advance(delta: float, ticks: int = 1) -> void:
	landed_this_tick = false

	if mirror or anchored:
		velocity = Vector3.ZERO
		return

	if hovering:
		velocity = hover_velocity + push
		var _flown := _sweep(ticks)
		push = push.move_toward(Vector3.ZERO, PUSH_DECAY * delta * maxf(push.length(), 1.0))
		return

	if flying:
		velocity.y = maxf(velocity.y - GRAVITY * delta, -FALL_FASTEST)
		var _hit := _sweep(ticks)

		if is_on_floor() and velocity.y <= 0.0:
			last_floor_at = global_position
			flying = false
			landed_this_tick = true
			velocity = Vector3.ZERO
		elif ticks_since_leap > LEAP_LONGEST:
			flying = false

		return

	var horizontal := wish * speed_scale + push

	if climbing():
		velocity = Vector3(horizontal.x * CLIMB_DRIFT, climb_speed, horizontal.z * CLIMB_DRIFT)
		var _climbed := _sweep(ticks)
		push = push.move_toward(Vector3.ZERO, PUSH_DECAY * delta * maxf(push.length(), 1.0))

		if global_position.y >= climb_top:
			climb_top = -INF
			velocity.y = 0.0

		return

	_walk_native(horizontal, delta, ticks)


## Set by the brain past `zz_body_cheap_from`: a move on the ground tries two rays ahead and one down before the sweep.
var cheap_step: bool = false
var _native: Object = null

const NATIVE_BODY := &"GSSimZombieBody"
## The bits `GSSimZombieBody.walk` answers with.
const WALK_STOOD := 1
const WALK_DECAYS := 2


## The rest of [method advance] on the ground (or falling to it), in one native call: the fall, the open move or the
## sweep, and the lift over a lip.
# native-twin: GSSimZombieBody.walk
func _walk_native(horizontal: Vector3, delta: float, ticks: int) -> void:
	if _native == null:
		_bind_native()
	var done: int = _native.walk(horizontal, delta, ticks, radius, height, cheap_step)  # perf-lint: allow dynamic_call a native class reached by name
	if done < 0:
		return
	if done & WALK_STOOD:
		last_floor_at = global_position
	if done & WALK_DECAYS:
		push = push.move_toward(Vector3.ZERO, PUSH_DECAY * delta * maxf(push.length(), 1.0))


func _bind_native() -> void:
	_native = preload("../game/zz_native.gd").create(NATIVE_BODY)
	_native.bind(self, STEP_UP)


## `move_and_slide` for [param ticks] ticks at once.
# hot-script: hook runs only for a body whose own script overrides a step; gs-sim ticks the rest
func _sweep(ticks: int) -> bool:
	if ticks <= 1:
		return move_and_slide()

	velocity *= float(ticks)
	var hit := move_and_slide()
	velocity /= float(ticks)
	return hit


## Starts a leap with [param launch] as its velocity.
func leap(launch: Vector3) -> void:
	climb_top = -INF
	ticks_since_leap = 0
	flying = true
	velocity = launch
	wish = Vector3.ZERO


## Adds a shove: [param impulse] in m/s, horizontal.
# hot-script: hook a game may override it: the walk and flags are native. Per-tick work here: WRITE IT IN RUST.
func shove(impulse: Vector3) -> void:
	push += Vector3(impulse.x, 0.0, impulse.z)

	if impulse.y > 0.0 and is_on_floor():
		velocity.y = impulse.y


func limb_speed_scale() -> float:
	return limbs.speed_scale() if limbs != null else 1.0


func limb_attack_scale() -> float:
	return limbs.attack_scale() if limbs != null else 1.0


func on_limbs_severed(limb: StringName, info: Dictionary) -> void:
	GSSimNpcLimbs.body_severed(limb, info, self)


func set_flag(bit: int, on: bool) -> void:
	flags = (flags | bit) if on else (flags & ~bit)


func has_flag(bit: int) -> bool:
	return (flags & bit) != 0


## Where its head is, for a headshot, a sight line, or a tongue.
func head() -> Vector3:
	return global_position + Vector3(0.0, height * 0.9, 0.0)


func chest() -> Vector3:
	return global_position + Vector3(0.0, height * 0.6, 0.0)


func describe() -> Dictionary:
	return {
		"kind": String(kind), "anim": Anim.keys()[anim], "flags": flags,
		"wish": "%.1f" % wish.length(), "push": "%.1f" % push.length(), "flying": flying,
	}
