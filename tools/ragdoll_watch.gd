extends RefCounted

## Measures one ragdoll while it falls, a call per physics step: how fast its parts spin, how far its joints open, whether a part dips under
## the floor, whether a severed limb came back, and how it ends up lying. Shared by the real match's `deaths` clip and the suites.

const GSNpcGibs := preload("../addons/gs_npc/view/gs_npc_gibs.gd")
## The first steps carry the kill's own push, which is not a twitch.
const PUSH_STEPS := 12

var body: GSPlayerRagdoll = null
## The bones the source skeleton had lost when the body was copied.
var gone: Array = []
var steps := 0
## Fastest any part turned (rad/s) after the push, and which part.
var spin := 0.0
var spin_part := ""
## Most any part's spin changed in one step (rad/s): a twitch.
var jerk := 0.0
var jerk_part := ""
## Widest any joint opened, metres.
var gap := 0.0
var gap_joint := ""
## Lowest a part's box went under [member floor_y], metres.
var sunk := 0.0
var floor_y := 0.0
var speed := 0.0
var start_speed := 0.0
var _joints: Array = []
var _last: Dictionary = {}


func _init(ragdoll: GSPlayerRagdoll, lost: Array, floor_height: float) -> void:
	body = ragdoll
	gone = lost.duplicate()
	floor_y = floor_height
	for joint: Joint3D in body.find_children("*", "Joint3D", true, false):
		var a := joint.get_node_or_null(joint.node_a) as Node3D
		var b := joint.get_node_or_null(joint.node_b) as Node3D
		if a != null and b != null:
			_joints.append([joint.name, a, a.to_local(joint.global_position), b, b.to_local(joint.global_position)])
	start_speed = _fastest()


func step() -> void:
	if not is_instance_valid(body):
		return
	steps += 1
	for joint: Array in _joints:
		if not is_instance_valid(joint[1]) or not is_instance_valid(joint[3]):
			continue
		var open := (joint[1] as Node3D).to_global(joint[2]).distance_to((joint[3] as Node3D).to_global(joint[4]))
		if open > gap:
			gap = open
			gap_joint = joint[0]
	for part in body.part_nodes():
		var rigid := part as RigidBody3D
		if rigid == null:
			continue
		var turn := rigid.angular_velocity
		if steps > PUSH_STEPS:
			if turn.length() > spin:
				spin = turn.length()
				spin_part = rigid.name
			var change := turn.distance_to(_last.get(rigid, turn))
			if change > jerk:
				jerk = change
				jerk_part = "%s@%d" % [rigid.name, steps]
		_last[rigid] = turn
	sunk = maxf(sunk, floor_y - body.lowest_point())
	speed = _fastest()


## The largest a lost bone is drawn on the copy, against its rest size: 0.001 is gone, 1 is back.
func regrown() -> float:
	var skeleton := body.skeleton_copy() if is_instance_valid(body) else null
	var most := 0.0
	if skeleton != null:
		for bone: int in gone:
			most = maxf(most, skeleton.get_bone_global_pose(bone).basis.x.length() / maxf(skeleton.get_bone_global_rest(bone).basis.x.length(), 0.0001))
	return most


func stumps() -> int:
	var skeleton := body.skeleton_copy() if is_instance_valid(body) else null
	return skeleton.find_children("%s*" % GSNpcGibs.STUMP_PREFIX, "", true, false).size() if skeleton != null else 0


## The highest part's centre over the floor: a body lying down is under half a metre.
func height() -> float:
	var top := 0.0
	for part in body.part_nodes():
		top = maxf(top, part.global_position.y - floor_y)
	return top


func report() -> Dictionary:
	var there := is_instance_valid(body)
	return {"steps": steps, "parts": body.part_count() if there else 0, "joints": _joints.size(), "start_speed": snappedf(start_speed, 0.01),
		"spin": snappedf(spin, 0.1), "spin_part": spin_part, "jerk": snappedf(jerk, 0.1), "jerk_part": jerk_part, "gap": snappedf(gap, 0.001),
		"gap_joint": gap_joint, "sunk": snappedf(sunk, 0.001), "lies": snappedf(height(), 0.01) if there else -1.0, "end_speed": snappedf(speed, 0.01),
		"gone": gone.size(), "regrown": snappedf(regrown(), 0.001), "stumps": stumps()}


func _fastest() -> float:
	var most := 0.0
	for part in body.part_nodes():
		if part is RigidBody3D:
			most = maxf(most, (part as RigidBody3D).linear_velocity.length())
	return most
