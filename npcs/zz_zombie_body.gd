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
		if limbs != null and value != limbs.mask():
			limbs.apply_mask(value)

## The horizontal velocity the brain wants this tick.
var wish: Vector3 = Vector3.ZERO

## The physics prop that holds it up, or INF; and its arms' strength against one, a common's being 1. For gs-sim's
## GSSimPropField.crowd, which writes the first and reads the second.
var prop_barred: Vector3 = Vector3.INF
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

## The highest lip a grounded mover is lifted over (a converted map's stair rise is 0.42), and how far past it the lift goes.
const STEP_UP := 0.45
const STEP_REACH := 0.2
## The lifts [method _step_up] tries, lowest first (a constant, so no Array is built per try).
const STEP_RISES: Array[float] = [0.15, 0.3, STEP_UP]

var _shape: CollisionShape3D = null

## Where and which way the last lift over a lip found no tread. The world there has not moved,
## so a body pressed against the same wall does not test it again every tick until it has.
var _no_step_at := Vector3.INF
var _no_step_dir := Vector3.ZERO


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


# hot-script: rules, the pose only: gs-sim finds the prop and deals the blow
## Whether a physics prop holds it up; [param brain] then stands and swings at it.
func strikes_prop(brain: Object, at: Vector3) -> bool:
	if flying or not prop_barred.is_finite():
		return false
	brain.set(&"bashing", true)
	brain.call(&"halt")
	brain.call(&"face", prop_barred - at)
	anim = Anim.ATTACK
	return true


## Sizes the capsule from the kind's definition.
func configure(def: GSNpcDef) -> void:
	if def == null:
		return

	kind = def.id
	prop_barred = Vector3.INF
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
# native-twin: GSSimZombieBody.walk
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

	if native_step and _walk_native(horizontal, delta, ticks):
		return

	# Standing still on the floor (tearing at a barricade, swinging, waiting its turn on the
	# ring): nothing to move, so no sweep. Half a big wave stands at the windows, and a
	# move_and_slide for each of them every tick was a quarter of the horde's tick.
	if horizontal.length_squared() < 0.0004 and is_on_floor() and absf(velocity.y) < 0.01:
		velocity = Vector3.ZERO
		return

	velocity.x = horizontal.x
	velocity.z = horizontal.z

	if is_on_floor():
		velocity.y = minf(velocity.y, 0.0)
	else:
		velocity.y = maxf(velocity.y - GRAVITY * delta, -FALL_FASTEST)

	if cheap_step and is_on_floor() and _open_move(Vector3(horizontal.x, 0.0, horizontal.z) * delta):
		last_floor_at = global_position
		return

	var before := global_position
	var _moved := _sweep(ticks)

	if is_on_floor() and horizontal.length_squared() > 0.04:
		var flat := global_position - before
		flat.y = 0.0

		if flat.length() < horizontal.length() * delta * 0.3:
			_step_up(horizontal.normalized())

	if is_on_floor():
		last_floor_at = global_position

	push = push.move_toward(Vector3.ZERO, PUSH_DECAY * delta * maxf(push.length(), 1.0))


## Lifts a body stopped by a low lip (a stair foot's 0.15 m) over it. A capsule's round bottom does
## not climb one by itself, and the nav does not know a lip that low; taller than STEP_UP is a wall.
func _step_up(direction: Vector3) -> void:
	# A barricade is meant to stop it, however low its boards.
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i).get_collider() as Object

		if hit != null and hit.has_meta(&"barricade"):
			return

	if global_position.distance_squared_to(_no_step_at) < 0.0025 and direction.dot(_no_step_dir) > 0.97:
		return

	# Lowest lift first: a low lip under a ceiling slab has no room for the full height.
	for rise: float in STEP_RISES:
		var lifted := global_transform
		lifted.origin.y += rise

		if test_move(global_transform, Vector3(0.0, rise, 0.0)) or test_move(lifted, direction * STEP_REACH):
			continue

		lifted.origin += direction * STEP_REACH

		# Set back down on the tread, so a 0.1 m lip is not a 0.45 m pop.
		var landing := KinematicCollision3D.new()

		if test_move(lifted, Vector3(0.0, -rise, 0.0), landing):
			lifted.origin.y -= landing.get_travel().length()

		global_transform = lifted
		_no_step_at = Vector3.INF
		return

	_no_step_at = global_position
	_no_step_dir = direction


## Set by the brain past `zz_body_cheap_from`: [method advance] tries [method _cheap_move] first.
var cheap_step: bool = false
var _ray: PhysicsRayQueryParameters3D = null
## `ZzConfig.native_brains`, told by the brain with [member cheap_step]: false keeps [method _cheap_move].
var native_step: bool = true
## gs-sim's `GSSimZombieBody.open_move` bound to this body; invalid without the library or where a mod overrides a hook.
var _native_move: Callable = Callable()
## `GSSimZombieBody.walk`, invalid on an older library or where a mod overrides one of [constant WALK_HOOKS].
var _native_walk: Callable = Callable()
var _native_asked: bool = false
var _native: Object = null

const NATIVE_BODY := &"GSSimZombieBody"
const MOVE_HOOKS: PackedStringArray = ["_cheap_move", "_blocked_ahead"]
const WALK_HOOKS: PackedStringArray = ["_open_move", "_sweep", "_step_up"]
## The bits `GSSimZombieBody.walk` answers with.
const WALK_STOOD := 1
const WALK_DECAYS := 2


## The rest of [method advance] on the ground in one native call. False, having moved nothing, where the script has to.
# native-twin: GSSimZombieBody.walk
func _walk_native(horizontal: Vector3, delta: float, ticks: int) -> bool:
	if not _native_asked:
		_bind_native()
	if not _native_walk.is_valid():
		return false
	var done: int = _native_walk.call(horizontal, delta, ticks, radius, height, cheap_step)  # perf-lint: allow dynamic_call a native class reached by name
	if done < 0:
		return false
	if done & WALK_STOOD:
		last_floor_at = global_position
	if done & WALK_DECAYS:
		push = push.move_toward(Vector3.ZERO, PUSH_DECAY * delta * maxf(push.length(), 1.0))
	return true


## [method _cheap_move], in one native call where the library has it.
func _open_move(motion: Vector3) -> bool:
	if native_step and not _native_asked:
		_bind_native()
	if native_step and _native_move.is_valid():
		return _native_move.call(motion, radius, height)  # perf-lint: allow dynamic_call a native class reached by name
	return _cheap_move(motion)


func _bind_native() -> void:
	_native_asked = true
	if not ClassDB.class_exists(NATIVE_BODY) \
			or GSNativeHooks.overridden(self, preload("zz_zombie_body.gd"), MOVE_HOOKS, "zombie moves in the open"):
		return
	_native = ClassDB.instantiate(NATIVE_BODY)
	_native.call(&"bind", self, STEP_UP)
	_native_move = Callable(_native, &"open_move")
	if _native.has_method(&"walk") \
			and not GSNativeHooks.overridden(self, preload("zz_zombie_body.gd"), WALK_HOOKS, "zombie moves on the ground"):
		_native_walk = Callable(_native, &"walk")


## A move in the open by rays: two ahead (above a step's lip, and at the chest) and one down onto
## the floor there. False, having moved nothing, when either ray ahead hits or there is no walkable
## floor; the caller then sweeps, so walls, ledges and barricades behave exactly as before.
func _cheap_move(motion: Vector3) -> bool:
	var length := motion.length()
	if length < 0.0001:
		return true
	if _ray == null:
		_ray = PhysicsRayQueryParameters3D.new()
	_ray.collision_mask = collision_mask
	var space := get_world_3d().direct_space_state
	var at := global_position
	var ahead := motion * ((length + radius) / length)
	if _blocked_ahead(space, at + Vector3(0.0, STEP_UP + 0.05, 0.0), ahead):
		return false
	if _blocked_ahead(space, at + Vector3(0.0, height * 0.8, 0.0), ahead):
		return false
	var to := at + motion
	_ray.from = to + Vector3(0.0, STEP_UP + 0.05, 0.0)
	_ray.to = to - Vector3(0.0, floor_snap_length, 0.0)
	var hit := space.intersect_ray(_ray)
	if hit.is_empty() or (hit["normal"] as Vector3).y < cos(floor_max_angle):
		return false
	global_position = Vector3(to.x, (hit["position"] as Vector3).y, to.z)
	return true


## Whether the ray from [param from] along [param ahead] hits anything (one of [method _cheap_move]'s two rays ahead).
func _blocked_ahead(space: PhysicsDirectSpaceState3D, from: Vector3, ahead: Vector3) -> bool:
	_ray.from = from
	_ray.to = from + ahead
	return not space.intersect_ray(_ray).is_empty()


## Starts a leap with [param launch] as its velocity.
func _sweep(ticks: int) -> bool:
	if ticks <= 1:
		return move_and_slide()

	velocity *= float(ticks)
	var hit := move_and_slide()
	velocity /= float(ticks)
	return hit


func leap(launch: Vector3) -> void:
	climb_top = -INF
	ticks_since_leap = 0
	flying = true
	velocity = launch
	wish = Vector3.ZERO


## Adds a shove: [param impulse] in m/s, horizontal.
func shove(impulse: Vector3) -> void:
	push += Vector3(impulse.x, 0.0, impulse.z)

	if impulse.y > 0.0 and is_on_floor():
		velocity.y = impulse.y


func limb_speed_scale() -> float:
	return limbs.speed_scale() if limbs != null else 1.0


func limb_attack_scale() -> float:
	return limbs.attack_scale() if limbs != null else 1.0


func on_limbs_severed(limb: StringName, info: Dictionary) -> void:
	limb_mask = limbs.mask()
	limb_severed.emit(limb, info)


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
