extends "zz_zombie_view_fade.gd"

## A zombie's feet: how far a planted foot rolls onto its toe or heel for the leg to reach it, and the bone that turns it. The layer
## under zz_zombie_view_legs.gd. Angles are positive with the heel up (rolled onto the toe), negative with the toe up.

## The most a trailing foot rolls onto its toe and a leading one stands on its heel.
const HEEL_UP := deg_to_rad(55.0)
const TOE_UP := deg_to_rad(25.0)
## The share of a leg's length it may straighten to: past it the knee locks and pops.
const LEG_REACH := 0.97
## How far a swinging toe hangs, at the top of its swing.
const SWING_HANG := deg_to_rad(18.0)
## The most a planted foot stays turned from its body's heading, and how fast a lifted one comes round (radians, radians a second).
const FOOT_TWIST := 0.9
const FOOT_TURN := 9.0
## A shoe the clip lifts from LEVEL_LOW to LEVEL_HIGH over its standing height goes from flat on the floor to the clip's own angle.
const LEVEL_LOW := 0.05
const LEVEL_HIGH := 0.25
## What a common's shoe reaches ahead of its ankle and behind it, of the ankle's height (art-src/shoe_ankles.py).
const SHOE_AHEAD := 2.2
const SHOE_BEHIND := 0.8

## Places in a [member _legs] entry past the first eight: the shoe bone (-1 on a body whose foot bone carries its foot), the ankle's
## height, the sole's reach ahead of it and behind it, and the turning bone's rest rotation (skeleton space).
const SHOE := 8
const ANKLE_UP := 9
const AHEAD := 10
const BEHIND := 11
const REST_TURN := 12

## The heading each foot stands at (world, radians).
var _foot_yaw := PackedFloat32Array()


## The heading of foot [param i] from its body's: held while it stands, brought round while it swings.
func _twist_of(i: int, body_yaw: float, planted: bool, delta: float) -> float:
	if _foot_yaw.size() <= i:
		_foot_yaw.resize(i + 1)
		_foot_yaw[i] = body_yaw
	var twist := clampf(wrapf(_foot_yaw[i] - body_yaw, -PI, PI), -FOOT_TWIST, FOOT_TWIST)
	if not planted:
		twist = move_toward(twist, 0.0, FOOT_TURN * delta)
	_foot_yaw[i] = body_yaw + twist
	return twist


## How far the foot whose ankle would stand at [param ankle] rolls for its leg to reach from [param hip]; 0 when it reaches it flat.
func _roll_of(leg: Array, hip: Vector3, ankle: Vector3, twist: float) -> float:
	var up: float = leg[ANKLE_UP]
	var from := hip - ankle
	var along := from.x * sin(twist) + from.z * cos(twist)
	var aside := from.x * cos(twist) - from.z * sin(twist)
	var reach := float(leg[4]) * LEG_REACH
	reach = sqrt(maxf(reach * reach - aside * aside, 0.0001))
	if along * along + from.y * from.y <= reach * reach:
		return 0.0
	# The ankle turns about the sole's end on a circle; the leg reaches the part of it within `open` of the hip's own direction.
	var end: float = leg[AHEAD] if along > 0.0 else -float(leg[BEHIND])
	var radius := sqrt(up * up + end * end)
	var hip_y := from.y + up
	var far := sqrt((along - end) * (along - end) + hip_y * hip_y)
	if radius < 0.001 or far < 0.001:
		return 0.0
	var open := acos(clampf((radius * radius + far * far - reach * reach) / (2.0 * radius * far), -1.0, 1.0))
	var toward := atan2(hip_y, along - end)
	var flat := atan2(up, -end)
	if along > 0.0:
		return clampf(flat - toward - open, 0.0, HEEL_UP)
	return -clampf(toward - open - flat, 0.0, TOE_UP)


## Where the ankle of a foot rolled by [param roll] is, for one that would stand flat at [param ankle].
func _rolled_ankle(leg: Array, ankle: Vector3, twist: float, roll: float) -> Vector3:
	var up: float = leg[ANKLE_UP]
	var end: float = leg[AHEAD] if roll > 0.0 else -float(leg[BEHIND])
	var along := end - end * cos(roll) + up * sin(roll)
	var rise := up * cos(roll) + end * sin(roll) - up
	return ankle + Vector3(along * sin(twist), rise, along * cos(twist))


## How far the hips must come down for the leg to reach a foot rolled as far as it goes.
func _drop_for(leg: Array, hip: Vector3, ankle: Vector3, twist: float) -> float:
	var ahead := (hip.x - ankle.x) * sin(twist) + (hip.z - ankle.z) * cos(twist)
	var gap := _rolled_ankle(leg, ankle, twist, HEEL_UP if ahead > 0.0 else -TOE_UP) - hip
	var reach := float(leg[4]) * LEG_REACH
	var flat := gap.x * gap.x + gap.z * gap.z
	if gap.length_squared() <= reach * reach or flat >= reach * reach:
		return 0.0
	return maxf(-gap.y - sqrt(reach * reach - flat), 0.0)


## Turns the foot to its heading and roll, by [param weight] from the angle the clip gives it.
func _turn_foot(leg: Array, twist: float, roll: float, weight: float) -> void:
	var shoe: int = leg[SHOE]
	var bone: int = shoe if shoe >= 0 else int(leg[5])
	var above := GSHumanoidIk.global_pose(_skeleton, _skeleton.get_bone_parent(bone)).basis.get_rotation_quaternion()
	var turned := Quaternion(Vector3.UP, twist) * Quaternion(Vector3.RIGHT, roll) * (leg[REST_TURN] as Quaternion)
	var from := _skeleton.get_bone_rest(bone).basis.get_rotation_quaternion() if shoe >= 0 else _skeleton.get_bone_pose_rotation(bone)
	_skeleton.set_bone_pose_rotation(bone, from.slerp((above.inverse() * turned).normalized(), weight))


## A standing common's shoe laid flat where its ankle is by the floor, whatever the shin leans; at the clip's angle once lifted.
func _level_shoe(leg: Array) -> void:
	var shoe: int = leg[SHOE]
	if shoe < 0:
		return
	var shin := GSHumanoidIk.global_pose(_skeleton, leg[1])
	var above := shin.basis.get_rotation_quaternion()
	var rest := _skeleton.get_bone_rest(shoe).basis.get_rotation_quaternion()
	var lifted := (shin * (leg[2] as Vector3)).y - float(leg[ANKLE_UP])
	var weight := 1.0 - smoothstep(LEVEL_LOW, LEVEL_HIGH, lifted)
	var now := above * rest
	var up := now * Vector3.UP
	if weight > 0.0 and up.y > -0.9:
		var level := above.inverse() * Quaternion(up, Vector3.UP) * now
		rest = rest.slerp(level.normalized(), weight)
	_skeleton.set_bone_pose_rotation(shoe, rest)


## Shoes back on their shins' own angle: no clip keys them, so a pose that does not stand would keep the last step's.
func _rest_shoes() -> void:
	for leg: Array in _legs:
		var shoe: int = leg[SHOE]
		if shoe >= 0:
			_skeleton.set_bone_pose_rotation(shoe, _skeleton.get_bone_rest(shoe).basis.get_rotation_quaternion())
