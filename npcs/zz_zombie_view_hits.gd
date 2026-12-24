extends "zz_zombie_view_native.gd"

## A zombie hit: the flinch a shot starts, the hit and death clips it picks, the limb it throws and the blood a cut sprays. The layer under zz_zombie_view.gd.

var _hit_left := 0.0
var _hit_head := false
var _hit_count := 0
var _rise_left := 0.0
## Seconds left knocked down by a shot leg, and the region (1 head, 2 chest, 3 arm, 4 leg) of the last hit.
var _down_left := 0.0
## The upper body torn off by a heavy chest blast: [member GSNpcGibs] reads it like a limb def, rooted at the torso bone.
const TORSO_GIB := {"bones": ["Torso"], "radius": 0.3, "tip": 0.3, "gib_mass": 30.0, "gib_seconds": 14.0}
var _last_region := 0

## A cut paints the room the way the limb was thrown: a fan of splatters along the throw (up a little, so a wall is reached), and one on the floor under the wound. The count follows the gore level; the decal ring bounds the total.
func _spray_walls(joint: Vector3, impulse: Vector3) -> void:
	if blood == null or joint == Vector3.INF or GSNpcGore.level < 2:
		return
	var along := impulse + Vector3.UP * maxf(impulse.length() * 0.25, 0.5)
	var count := 3 if GSNpcGore.level < 3 else 6
	var _drawn := blood.splat_burst(joint, along, count, 0.7, 3.5)
	var _under := blood.splat_below(joint, 2.5)


## The clip and rate of a hit number [param n] on a standing body: a head hit is the head clip (or a quick jolt of
## the chest's), a body hit is the chest clip, or the same quicker. The library's knockback is a whole fall and get-up with the pelvis carried away, so only a launch's death plays it.
static func hit_variant(head: bool, n: int) -> Array:
	var pick := posmod(n, 3)
	if head:
		return [&"ual_hit_head", 1.0] if pick != 2 else [&"ual_hit_chest", 1.4]
	return [[&"ual_hit_chest", 1.0], [&"ual_hit_chest", 1.5], [&"ual_hit_chest", 1.25]][pick]


## The clip a body dies by: a launch is the library's knockback, otherwise the death's seed picks the kit's fall or the library's.
## A shot head drops quick (the library's death), a shot leg folds (the kit's slow fall).
static func death_clip(reaction: StringName, seed: int, region := 0) -> StringName:
	if reaction == &"power_launch" or reaction == &"headshot_launch":
		return &"ual_knockback"
	if region == 1:
		return &"ual_death"
	if region == 4:
		return &"death"
	return &"death" if reaction == &"face_plant" or seed & 1 == 0 else &"ual_death"


## True when this body has the real clip [param clip] (the file is missing or the body is a capsule otherwise).
func _has(clip: StringName) -> bool:
	return _anim != null and _anim.has_animation(_qualified(clip))


## What a shot in a limb adds to the chest's flinch: a hit arm is thrown back, a hit leg buckles at the knee and
## drops the hips toward its side (the side is the one the shot came in on).
func _flinch_limb(snap: float) -> void:
	var side := ".L" if _flinch_side > 0.0 else ".R"

	if _flinch_region == 3:
		_pitch_limb("UpperArm" + side, -snap * 2.2)
		_pitch_limb("LowerArm" + side, snap * 1.2)
	elif _flinch_region == 4:
		_pitch_limb("UpperLeg" + side, snap * 0.9)
		_pitch_limb("LowerLeg" + side, -snap * 1.6)
		var hips: int = _bones.get(&"Hips", -1)
		if hips >= 0:
			_roll_index(hips, _flinch_side * snap * 0.35)


func _pitch_limb(bone: String, angle: float) -> void:
	var index: int = _limbs.get(bone, -1)

	if index >= 0:
		_pitch_index(index, angle)


## Rolls a bone about the body's own forward axis, whatever the bone's own axes are.
func _roll_index(index: int, angle: float) -> void:
	var parent := _skeleton.get_bone_parent(index)
	var parent_basis := _skeleton.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
	var global := _skeleton.get_bone_global_pose(index).basis.orthonormalized()
	var local := parent_basis.inverse() * Basis(Vector3.BACK, angle) * global
	_skeleton.set_bone_pose_rotation(index, local.orthonormalized().get_rotation_quaternion())


func _pitch_index(index: int, angle: float) -> void:
	var parent := _skeleton.get_bone_parent(index)
	var parent_basis := _skeleton.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
	var global := _skeleton.get_bone_global_pose(index).basis.orthonormalized()
	var local := parent_basis.inverse() * Basis(Vector3.RIGHT, -angle) * global
	_skeleton.set_bone_pose_rotation(index, local.orthonormalized().get_rotation_quaternion())


## Hit: a flinch over whatever it is doing. [param from_side] is -1 or 1 for which side the hit
## came from; a flinch already running is not restarted, so a shotgun's pellets are one flinch.
func flinch(from_side: float = 1.0, head := false, region := 2) -> void:
	_last_region = region
	if _death.is_empty() and _flinch < 0.5:
		# Every other leg hit knocks it down, by the hit's count so it is the same on every screen.
		if region == 4 and _down_left <= 0.0 and posmod(_hit_count + variant, 2) == 0:
			_down_left = 1.4
		_flinch = 1.0
		_hit_head = head
		_hit_count += 1
		_hit_left = 0.6
		# A flinch plays out whole.
		var pick := hit_variant(head, _hit_count + variant)
		if _has(pick[0]):
			_hit_left = maxf(_hit_left, _anim.get_animation(_qualified(pick[0])).length / float(pick[1]))
		_flinch_side = signf(from_side) if from_side != 0.0 else 1.0
		_flinch_region = region


## A hit seen in the snapshot. [param code] is the server's hit code (region in the low 3 bits, side in the 4th); 0 means
## no location came, so the flinch leans away from the viewer (shots mostly come from the camera) and the second bit of
## [param health] picks the head or the chest clip.
func flinch_from(code: int, health: int) -> void:
	if code != 0:
		var region := code & 7
		flinch(1.0 if (code & 8) != 0 else -1.0, region == 1, region)
	else:
		flinch(_camera_side(), (health & 2) != 0)


## Which side of the body a shot from the camera lands on: 1 on its left, -1 on its right, 1 when unknown.
func _camera_side() -> float:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var body := get_parent() as Node3D
	if cam == null or body == null:
		return 1.0
	return 1.0 if (cam.global_position - body.global_position).dot(global_transform.basis.x) >= 0.0 else -1.0


## The share of the swing the blow takes to come down onto its landing frame.
const LAND := 0.37


## How far into the blow it is: 0 at rest, rising to 1 on the swing's landing frame.
func _strike_curve() -> float:
	var p := _strike_phase

	# The blow comes down over LAND of the swing, not in one frame: a snap from the windup to the landing turned the arms and the
	# spine under them about 150 degrees in four frames (the matrix's bone_pop on every strike_down).
	if p < HIT_AT - LAND:
		return -0.35 * sin(p / (HIT_AT - LAND) * PI * 0.5)

	if p < HIT_AT:
		return lerpf(-0.35, 1.0, smoothstep(0.0, 1.0, (p - (HIT_AT - LAND)) / LAND))

	var q := (p - HIT_AT) / (1.0 - HIT_AT)
	return lerpf(1.0, 0.0, clampf(q * 1.6, 0.0, 1.0)) if q < 0.625 else 0.0


## Swings [param bone]'s tip forward by [param angle] (negative backward) about the body's own side
## axis, whatever the bone's own axes are. The kit faces +Z in skeleton space.
func _pitch(bone: StringName, angle: float) -> void:
	var index: int = _bones.get(bone, _limbs.get(String(bone), -1))

	if index >= 0:
		_pitch_index(index, angle)


func _lean_run() -> void:
	if _lean < 0.01:
		return
	_pitch(&"Abdomen", 0.45 * _lean)
	_pitch(&"Torso", 0.5 * _lean)
	_pitch(&"Head", -0.75 * _lean)


## Brings both upper arms in toward the ribs by the look's `tuck` (radians), about the body's forward axis: a body whose
## shoulders are scaled up carries its arms straight out to the sides in the shared walk and run clips.
func _tuck_arms() -> void:
	var tuck: float = _look.get("tuck", 0.0)
	if is_zero_approx(tuck):
		return
	var left: int = _limbs.get("UpperArm.L", -1)
	var right: int = _limbs.get("UpperArm.R", -1)
	if left >= 0:
		_roll_index(left, -tuck)
	if right >= 0:
		_roll_index(right, tuck)


## Kneeling over a downed survivor: knees bent, chest folded over, both arms raised on the windup
## and driven down on the landing frame.
func _pose_ground_strike() -> void:
	var before := _snapshot_pose() if _kneel < 1.0 else []
	_kneel_pose()

	if not before.is_empty():
		_ease_pose(before, _kneel)

	_seat_body()


## Every bone back to its rest rotation. A posed hold or strike is made of its own pitches, so the clip under it (a scratch
## whose arms and fingers swing 50 degrees a frame) must not show through: it was the bone_pop of the strike_down and the pin.
func _all_to_rest() -> void:
	for i in _skeleton.get_bone_count():
		_skeleton.set_bone_pose_rotation(i, _skeleton.get_bone_rest(i).basis.get_rotation_quaternion())


## The bones' rotations and the hips' position as they stand.
func _snapshot_pose() -> Array:
	var rots: Array = []

	for i in _skeleton.get_bone_count():
		rots.append(_skeleton.get_bone_pose_rotation(i))

	var hips: int = _bones.get(&"Hips", -1)
	return [rots, _skeleton.get_bone_pose_position(hips) if hips >= 0 else Vector3.ZERO]


## Each bone part of the way [param weight] from the [param before] snapshot to the pose it was just given.
func _ease_pose(before: Array, weight: float) -> void:
	var rots: Array = before[0]

	for i in rots.size():
		_skeleton.set_bone_pose_rotation(i, (rots[i] as Quaternion).slerp(_skeleton.get_bone_pose_rotation(i), weight))

	var hips: int = _bones.get(&"Hips", -1)

	if hips >= 0:
		_skeleton.set_bone_pose_position(hips, (before[1] as Vector3).lerp(_skeleton.get_bone_pose_position(hips), weight))


func _kneel_pose() -> void:
	var hit := _strike_curve()
	var hips: int = _bones.get(&"Hips", -1)

	if hips >= 0:
		# From the rest origin, not the current pose: no clip writes the hips' position, so adding
		# to it sank the body 0.3 per frame until only the feet were left.
		_skeleton.set_bone_pose_position(hips, _skeleton.get_bone_rest(hips).origin + Vector3(0.0, -0.32 * float(_look["height"]) / 1.75, 0.0))

	# The whole body starts from its rest, whatever the clip keys: the pitches below are the strike.
	_all_to_rest()

	_pitch(&"Abdomen", 0.5 + 0.5 * hit)
	_pitch(&"Torso", 0.4 + 0.4 * hit)
	_pitch(&"Head", 0.3)

	for side in [&".L", &".R"]:
		_pitch(StringName("UpperLeg" + side), 0.9)
		_pitch(StringName("LowerLeg" + side), -1.3)
		_pitch(StringName("UpperArm" + side), 1.7 - 0.7 * hit)


## A scream opens the jaw as far as it goes.
func _open_jaw(anim: int) -> void:
	var jaw: int = _bones.get(&"BottomMouth", -1)

	if jaw >= 0 and anim in [ZzZombieBody.Anim.SCREAM, ZzZombieBody.Anim.RAGE, ZzZombieBody.Anim.VOMIT, ZzZombieBody.Anim.SPIT]:
		_skeleton.set_bone_pose_rotation(jaw, Quaternion(Vector3.RIGHT, 0.7) * _skeleton.get_bone_pose_rotation(jaw))


func _on_ladder(anim: int) -> bool:
	return _rising_for > LADDER_AFTER and anim != ZzZombieBody.Anim.DEAD and anim != ZzZombieBody.Anim.LEAP


## Hand over hand up a ladder, paced by the height climbed: one arm reaches overhead as the other pulls down, and the
## leg opposite the reaching arm comes up.
func _pose_climb() -> void:
	var phase := fposmod(_last_y / LADDER_CYCLE, 1.0) * TAU
	_pitch(&"Torso", 0.15)

	for side: String in [".L", ".R"]:
		var reach := sin(phase if side == ".L" else phase + PI)
		_pitch(StringName("UpperArm" + side), 2.3 + 0.5 * reach)
		_pitch(StringName("LowerArm" + side), 0.35 - 0.3 * reach)
		_pitch(StringName("UpperLeg" + side), 0.75 - 0.55 * reach)
		_pitch(StringName("LowerLeg" + side), -1.1 + 0.6 * reach)


## Airborne: arms thrown forward, knees tucked, chest leaning in.
func _pose_leap() -> void:
	_pitch(&"Torso", 0.3)

	for side in [&".L", &".R"]:
		_pitch(StringName("UpperArm" + side), 2.0)
		_pitch(StringName("UpperLeg" + side), 0.7)
		_pitch(StringName("LowerLeg" + side), -1.0)
