extends RefCounted

## The shoes a drawn body really has: the vertices of its mesh that hang from each foot bone, for the gait
## measurement and its suite. The foot bone alone says nothing about a toe a third of a metre ahead of it.

const ZzZombieView := preload("../npcs/zz_zombie_view.gd")
## Vertices this far (m, model space) above a shoe's lowest are its upper, not its sole.
const SOLE_BAND := 0.03


## The sole of each foot of [param view], left then right: [bone that carries it, sole points in that bone's space].
static func of(view: ZzZombieView) -> Array:
	var out: Array = []
	var arrays := view._mesh.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var skin := view._mesh.skin

	for side: String in [".L", ".R"]:
		# A common infected's shoes hang from a bone of their own.
		var bone: int = view._limbs.get("Shoe" + side, -1)
		if bone < 0:
			bone = view._limbs.get("Foot" + side, -1)
		var shoe := _hanging_from(view, bone, points, bones, weights)

		# A body with no weight on its feet still has shoes: they turn with the shin.
		if shoe.is_empty():
			bone = view._limbs.get("LowerLeg" + side, -1)
			shoe = _hanging_from(view, bone, points, bones, weights)

		var bind := _bind_of(view, bone)
		var low := INF

		for p in shoe:
			low = minf(low, p.y)

		var sole: Array[Vector3] = []

		for p in shoe:
			if p.y < low + SOLE_BAND:
				sole.append(skin.get_bind_pose(bind) * p)

		out.append([bone, sole])

	return out


static func _bind_of(view: ZzZombieView, bone: int) -> int:
	var skin := view._mesh.skin

	for b in skin.get_bind_count():
		if skin.get_bind_bone(b) == bone or skin.get_bind_name(b) == view._skeleton.get_bone_name(bone):
			return b

	return -1


static func _hanging_from(view: ZzZombieView, bone: int, points: PackedVector3Array, bones: PackedInt32Array, weights: PackedFloat32Array) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var bind := _bind_of(view, bone)
	var per := bones.size() / points.size()

	for v in points.size():
		for k in per:
			if bones[v * per + k] == bind and weights[v * per + k] > 0.5:
				out.append(points[v])

	return out


## The world points of [param sole] (one entry of [method of]) as the bones stand now.
static func world(skeleton: Skeleton3D, sole: Array) -> PackedVector3Array:
	var at := skeleton.global_transform * GSHumanoidIk.global_pose(skeleton, sole[0])
	var out := PackedVector3Array()

	for p: Vector3 in sole[1]:
		out.append(at * p)

	return out


## The two legs of [param view], left then right: [thigh, shin, the ankle in the shin's space, the ankle at rest, the
## leg's length, foot]; empty for a body without both. All in the skeleton's space.
static func legs(view: Node3D) -> Array:
	var out: Array = []
	var skeleton: Skeleton3D = view._skeleton
	var limbs: Dictionary = view._limbs

	for side: String in [".L", ".R"]:
		var upper: int = limbs.get("UpperLeg" + side, -1)
		var lower: int = limbs.get("LowerLeg" + side, -1)
		var foot: int = limbs.get("Foot" + side, -1)

		if skeleton == null or upper < 0 or lower < 0 or foot < 0:
			return []

		# A common's foot bone moves nothing: its shoe hangs from the shin, by a bone at the true ankle.
		var shoe: int = limbs.get("Shoe" + side, -1)
		var rest := skeleton.get_bone_global_rest(shoe if shoe >= 0 else foot).origin
		var ankle := skeleton.get_bone_global_rest(lower).affine_inverse() * rest
		out.append([upper, lower, ankle, rest, skeleton.get_bone_rest(lower).origin.length() + ankle.length(), foot])

	return out


## Where the two ankles are in the body's own space, from the poses as they are now.
static func ankles(view: Node3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	var skeleton: Skeleton3D = view._skeleton

	for leg: Array in legs(view):
		out.append(GSHumanoidIk.global_pose(skeleton, leg[1]) * (leg[2] as Vector3))

	return out
