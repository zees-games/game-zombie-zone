extends RefCounted

## Test-only probe of a view's ground strike: where the lowest foot stands, and whether holding the pose sinks the body.
const ZzZombieBody := preload("../npcs/zz_zombie_body.gd")



## The faults of [param view]'s STRIKE_DOWN pose, as {"afloat": text, "sunk": text}, each empty when fine. A playing clip
## rewrites every bone each frame, so the rest pose is put back before each pose, as the clip would.
static func faults(view: Node, kind: String) -> Dictionary:
	var out := {"afloat": "", "sunk": ""}
	var hips: int = view._bones.get(&"Hips", -1)

	if hips < 0:
		return out

	view._skeleton.reset_bone_poses()
	view._pose(ZzZombieBody.Anim.STRIKE_DOWN)
	var settled: float = view._skeleton.get_bone_pose_position(hips).y
	var lowest := INF

	# The kneel puts the lowest foot on the floor, not a third of a metre above it.
	for leg: Array in view._leg_chains():
		var ankle: Vector3 = GSHumanoidIk.global_pose(view._skeleton, leg[1]) * (leg[2] as Vector3)
		lowest = minf(lowest, ankle.y - (leg[3] as Vector3).y)

	if absf(lowest) > 0.05:
		out["afloat"] = "%s %.2f" % [kind, lowest]

	for _i in 120:
		view._skeleton.reset_bone_poses()
		view._pose(ZzZombieBody.Anim.STRIKE_DOWN)

	var held: float = view._skeleton.get_bone_pose_position(hips).y

	if absf(held - settled) > 0.001:
		out["sunk"] = "%s %.2f -> %.2f" % [kind, settled, held]

	return out
