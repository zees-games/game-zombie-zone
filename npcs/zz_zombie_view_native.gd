extends "zz_zombie_view_legs.gd"

## Which legs a zombie is drawn with: gs-sim's `GSSimZombieLegs` over [method _plant_feet] and its neighbours in one call a frame,
## or those scripts themselves without the library, or where a mod overrides one. The layer under zz_zombie_view_hits.gd.

const NATIVE_LEGS := &"GSSimZombieLegs"
## The script steps the native legs stand in for: an override of any keeps the script's.
const LEG_HOOKS: PackedStringArray = ["_plant_feet", "_ground_feet", "_floor_hands", "_seat_on_floor", "_rest_shoes", "_lift_pelvis",
	"_twist_of", "_roll_of", "_rolled_ankle", "_drop_for", "_turn_foot", "_level_shoe", "_carry_foot", "_set_foot", "_keep_sole_up",
	"_limit_leg_steps", "_hips_ahead", "_cycle_metres", "_run_duty", "_pace", "_swing_clear", "_arm_joints_of", "_pelvis_mean"]
## The steps of the gait over the clip; an override of one keeps those in script and the feet native.
const GAIT_HOOKS: PackedStringArray = ["_pose_shamble", "_lean_run", "_tuck_arms", "_damp", "_pitch", "_pitch_limb", "_pitch_index",
	"_roll_index", "_shamble_of"]
## False draws every zombie's legs in script (a suite comparing the two).
static var native_legs: bool = true

var _native_feet: RefCounted = null
var _native_feet_asked: bool = false
## The body the native legs measured; emptied by [method _forget_native_feet] when the bones are looked up again.
var _native_feet_look: Variant = null
## Whether the native gait is theirs too: 0 not asked yet, 1 yes, -1 no.
var _gait_theirs: int = 0
## Whether [method _plant_feet] draws this body's steps for now, the native legs the rest.
var _script_steps: bool = false
var _pelvis_bone: int = -1
var _pelvis_name: String = ""
var _pelvis_base := Vector3.ZERO
var _pelvis_middle := Vector3.ZERO
## [method shamble_numbers] of the look [member _shamble_src], kept while the look is the same one.
var _shamble_n: Dictionary = SHAMBLE
var _shamble_src: Variant = null
## The stride [method present] matched to the ground speed: the share of the clip's leg swing kept.
var _stride := 0.4


## Whether the native legs draw this body, measured first when it is new.
# hot-script: a cached gate: it measures a body once and answers from a member after
func _feet_native() -> bool:
	if not _native_feet_asked:
		_native_feet_asked = true
		if native_legs and ClassDB.class_exists(NATIVE_LEGS) \
				and not GSNativeHooks.overridden(self, load("res://npcs/zz_zombie_view.gd") as Script, LEG_HOOKS, "zombie legs"):
			_native_feet = ClassDB.instantiate(NATIVE_LEGS)
	if _native_feet == null:
		return false
	if not is_same(_native_feet_look, _look):
		_measure_feet()
	return true


## The bones were looked up again: the native legs measure the body anew.
func _forget_native_feet() -> void:
	_native_feet_look = null
	if _native_feet != null:
		_native_feet.call(&"let_go")  # perf-lint: allow dynamic_call a native class reached by name


# hot-script: runs once per body, when its bones are looked up
func _measure_feet() -> void:
	_native_feet_look = _look
	var bones := PackedInt32Array()
	var points := PackedVector3Array()
	var lengths := PackedFloat64Array()
	var turns := PackedFloat32Array()
	for leg: Array in _leg_chains():
		var shoe: int = leg[SHOE]
		var turn: Quaternion = leg[REST_TURN]
		var rest := _skeleton.get_bone_rest(shoe).basis.get_rotation_quaternion() if shoe >= 0 else Quaternion.IDENTITY
		bones.append_array(PackedInt32Array([leg[0], leg[1], leg[5], shoe]))
		points.append_array(PackedVector3Array([leg[2], leg[3], leg[6], leg[7]]))
		lengths.append_array(PackedFloat64Array([leg[4], leg[ANKLE_UP], leg[AHEAD], leg[BEHIND]]))
		turns.append_array(PackedFloat32Array([turn.x, turn.y, turn.z, turn.w, rest.x, rest.y, rest.z, rest.w]))
	_pelvis_bone = _skeleton.get_bone_parent(int(_legs[0][0])) if not _legs.is_empty() else -1
	_pelvis_name = _skeleton.get_bone_name(_pelvis_bone) if _pelvis_bone >= 0 else ""
	var arms := PackedInt32Array([_limbs.get("UpperArm.L", -1), _limbs.get("LowerArm.L", -1),
			_limbs.get("UpperArm.R", -1), _limbs.get("LowerArm.R", -1)])
	_native_feet.call(&"bind", _skeleton, bones, points, lengths, turns, arms,
			float(_look.get("height", 1.75)), float(_look.get("run_duty", 0.0)), kind != &"common")
	_measure_gait()


## Whether the shamble, lean and tuck are native: [method _feet_native], and no mod overrides one of [constant GAIT_HOOKS].
func _gait_native() -> bool:
	if not _feet_native():
		return false
	if _gait_theirs == 0:
		var mod: bool = GSNativeHooks.overridden(self, load("res://npcs/zz_zombie_view.gd") as Script, GAIT_HOOKS, "zombie gait")
		_gait_theirs = -1 if mod else 1
	return _gait_theirs == 1


# hot-script: runs once per body, when its bones are looked up
func _measure_gait() -> void:
	var own := func(bone: StringName) -> int: return _bones.get(bone, -1)
	var limb := func(bone: String) -> int: return _limbs.get(bone, -1)
	var any := func(bone: StringName) -> int: return _bones.get(bone, _limbs.get(String(bone), -1))
	var bones := PackedInt32Array([any.call(&"Abdomen"), any.call(&"Torso"), any.call(&"Head"),
			own.call(&"Torso"), own.call(&"Hips"), own.call(&"Head")])
	for part: String in ["UpperLeg", "LowerLeg", "Foot", "UpperArm", "LowerArm"]:
		bones.append_array(PackedInt32Array([limb.call(part + ".L"), limb.call(part + ".R")]))
	var rests := PackedFloat32Array()
	for bone: int in [bones[6], bones[7], bones[8], bones[9], bones[4]]:
		var rest := _skeleton.get_bone_rest(bone).basis.get_rotation_quaternion() if bone >= 0 else Quaternion.IDENTITY
		rests.append_array(PackedFloat32Array([rest.x, rest.y, rest.z, rest.w]))
	var numbers := PackedFloat64Array()
	var n := _shamble_of()
	for key: String in ["stoop", "head", "arms", "hang", "trail", "sway", "hip", "lurch"]:
		numbers.append(float(n[key]))
	numbers.append(float(_look.get("tuck", 0.0)))
	_native_feet.call(&"bind_gait", bones, rests, numbers)


## The gait over the clip in one call; the feet are measured by then ([method _gait_native]).
# native-twin: GSSimZombieLegs.gait
func _native_gait(tucked: bool) -> void:
	var phase := _anim.current_animation_position / maxf(_anim.current_animation_length, 0.01) if _anim != null else 0.0
	_native_feet.call(&"gait", _skeleton, _shamble, phase, _stride, variant,  # perf-lint: allow dynamic_call a native class reached by name
			_lean if _running else 0.0, tucked)


## The playing clip's key of the pelvis now and its middle over the clip, or the bone's rest: what [method _lift_pelvis] starts from.
# hot-script: one keyed read off the engine's Animation, the native legs' input
func _read_pelvis() -> void:
	_pelvis_base = _skeleton.get_bone_rest(_pelvis_bone).origin
	_pelvis_middle = _pelvis_base
	var clip_name := _qualified(_clip)
	if _anim == null or not _anim.has_animation(clip_name):
		return
	var clip := _anim.get_animation(clip_name)
	var track := pelvis_track(clip, _pelvis_name)
	if track >= 0:
		_pelvis_base = clip.position_track_interpolate(track, _anim.current_animation_position)
	_pelvis_middle = _pelvis_mean(clip, _pelvis_name)


## A crawl's half step and a look's own `run_stride` are the script's: the native plant knows neither. Whoever takes the feet over
## starts from none planted.
# hot-script: two compares a frame, and a reset when a body starts or ends a crawl
func _take_turns(script_steps: bool) -> void:
	if script_steps == _script_steps:
		return
	_script_steps = script_steps
	_plant.reset()
	_foot_yaw.clear()
	_bone_prev.clear()
	_native_feet.call(&"let_go")  # perf-lint: allow dynamic_call a native class reached by name


## [method _plant_feet].
# native-twin: GSSimZombieLegs.plant
func _step_legs() -> void:
	if not _feet_native():
		_plant_feet()
		return
	if _legs.is_empty() or _anim == null:
		return
	_take_turns(_crawling or float(_look.get("run_stride", 1.0)) != 1.0)
	if _script_steps:
		_plant_feet()
		return
	# Whoever empties the script's record of the last turns (a body put somewhere else) empties the native one too.
	if _bone_prev.is_empty():
		_bone_prev[-1] = []
		_native_feet.call(&"forget_turns")  # perf-lint: allow dynamic_call a native class reached by name
	_read_pelvis()
	_drop_kept = _native_feet.call(&"plant", _skeleton, _skeleton.global_transform, _velocity,  # perf-lint: allow dynamic_call a native class reached by name
			_pelvis_base, _pelvis_middle, _stride_phase, _speed, _legs_held, _gait_delta, _running, _drop_kept, _lean, _gait_delta)


## A body off its planted feet: [method _ground_feet] when [param standing], else the shoes at rest.
# native-twin: GSSimZombieLegs.ground
func _stand_legs(standing: bool) -> void:
	# A held foot stays where it was put; a body turning on the spot lets go before its legs wind round each other.
	var yaw := global_rotation.y
	var turned := absf(angle_difference(_hold_yaw, yaw)) > HOLD_TURN
	var still := _speed < START_SPEED and not turned
	if turned or not standing or _speed >= START_SPEED:
		_hold_yaw = yaw
	if _feet_native():
		_native_feet.call(&"let_go")  # perf-lint: allow dynamic_call a native class reached by name
		if not standing:
			_native_feet.call(&"rest", _skeleton)  # perf-lint: allow dynamic_call a native class reached by name
		elif not _legs.is_empty():
			_read_pelvis()
			_native_feet.call(&"ground", _skeleton, _skeleton.global_transform, _pelvis_base, _pelvis_middle,  # perf-lint: allow dynamic_call a native class reached by name
					_legs_held, still)
		return
	_plant.reset()
	_foot_yaw.clear()
	if standing:
		if turned:
			_hold.clear()
		_ground_feet()
	else:
		_hold.clear()
		_rest_shoes()


## [method _floor_hands].
# native-twin: GSSimZombieLegs.floor_hands
func _hands_to_floor(anim: int) -> void:
	if not _feet_native():
		_floor_hands(anim)
	elif anim != ZzZombieBody.Anim.DEAD and _hands_reach_floor():
		_native_feet.call(&"floor_hands", _skeleton, global_transform.affine_inverse() * _skeleton.global_transform)  # perf-lint: allow dynamic_call a native class reached by name


## [method _seat_on_floor].
# native-twin: GSSimZombieLegs.seat
func _seat_body() -> void:
	if not _feet_native():
		_seat_on_floor()
		return
	var hips: int = _bones.get(&"Hips", -1)
	if hips >= 0 and not _legs.is_empty():
		_native_feet.call(&"seat", _skeleton, hips)  # perf-lint: allow dynamic_call a native class reached by name


## A look's shamble numbers: [constant SHAMBLE] with the look's own `shamble` keys over it.
# hot-script: runs once per look
static func shamble_numbers(look: Dictionary) -> Dictionary:
	var out := SHAMBLE.duplicate()
	out.merge(look.get("shamble", {}), true)
	return out


## [method shamble_numbers] of this body's look, worked out again only when the look changes.
# hot-script: a cached look-up that a mod may override
func _shamble_of() -> Dictionary:
	if not is_same(_shamble_src, _look):
		_shamble_src = _look
		_shamble_n = shamble_numbers(_look)
	return _shamble_n
