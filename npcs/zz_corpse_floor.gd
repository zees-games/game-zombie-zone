extends RefCounted

## Keeps a body playing a death clip on the floor. The clips were made on one body: a longer neck, a fatter
## trunk or a bigger head ends up to 80 cm under the ground with them. Each clip frame the model is lifted until
## the trunk is on the floor and neck, head, arms and legs are swung clear. No class_name: callers preload it.

## How far under the floor skin may rest, metres.
const SINK := 0.04
## An item hung off a bone taller than this (the shield) is not part of the body to keep out of the floor.
const ITEM_HEIGHT := 0.7
## What is swung clear, in this order: each takes everything below its bone with it.
const SWUNG: Array[String] = ["Neck", "Head", "UpperArm.L", "LowerArm.L", "UpperArm.R", "LowerArm.R",
	"UpperLeg.L", "LowerLeg.L", "UpperLeg.R", "LowerLeg.R"]
## The most the body is lifted again for a head that no turn of its neck can get clear.
const HEAD_LIFT := 0.12

## Mesh -> (bone index -> the outermost vertices of the skin that bone carries, in the bone's space).
static var _cache: Dictionary = {}

var _view: Node3D = null
var _model: Node3D = null
var _skeleton: Skeleton3D = null
var _base := Vector3.ZERO
var _points: Dictionary = {}
var _trunk: PackedInt32Array = PackedInt32Array()
var _under: Array[PackedInt32Array] = []
var _pivots: PackedInt32Array = PackedInt32Array()
var _to_view := Transform3D.IDENTITY
var _rested: Array[Quaternion] = []
var _rested_model := Vector3.ZERO
var _head := PackedInt32Array()
## Feet that hang off no leg (the rig solves them apart): [foot, lower leg, the ankle in the lower leg's space].
var _feet: Array[Array] = []
var _rested_feet := PackedVector3Array()


func _init(view: Node3D, model: Node3D, skeleton: Skeleton3D) -> void:
	_view = view
	_model = model
	_skeleton = skeleton
	_base = model.position
	_gather()

	var walk := skeleton.find_bone("Neck")
	walk = skeleton.get_bone_parent(walk) if walk >= 0 else skeleton.find_bone("Torso")

	while walk >= 0:
		var _added := _trunk.append(walk)
		walk = skeleton.get_bone_parent(walk)

	var hips := skeleton.find_bone("Hips")

	if hips >= 0 and not _trunk.has(hips):
		var _added := _trunk.append(hips)

	for side: String in [".L", ".R"]:
		var lower := skeleton.find_bone("LowerLeg" + side)
		var foot := skeleton.find_bone("Foot" + side)

		if lower >= 0 and foot >= 0 and skeleton.get_bone_parent(foot) != lower:
			var ankle := skeleton.get_bone_global_rest(lower).affine_inverse() * skeleton.get_bone_global_rest(foot).origin
			_feet.append([foot, lower, ankle])

	for bone_name: String in SWUNG:
		var pivot := skeleton.find_bone(bone_name)

		if pivot < 0:
			continue

		var below := PackedInt32Array([pivot])
		var i := 0

		while i < below.size():
			below.append_array(skeleton.get_bone_children(below[i]))
			i += 1

		var _added := _pivots.append(pivot)
		_under.append(below)

		if bone_name == "Head":
			_head = below


## Puts the body on a floor [param floor_y] high in the view's space. Call after the clip and the look's shapes
## have posed the bones. A body [param resting] has stopped moving, so what was last worked out is put back as is.
func settle(floor_y: float, resting: bool) -> void:
	if resting and _rested.size() == _pivots.size():
		for i in _pivots.size():
			_skeleton.set_bone_pose_rotation(_pivots[i], _rested[i])

		for i in _feet.size():
			_skeleton.set_bone_pose_position(_feet[i][0], _rested_feet[i])

		_model.position = _rested_model
		return

	var floor_at := floor_y - SINK
	_model.position = _base
	_to_view = _relative(_skeleton)
	var low := INF

	for bone: int in _trunk:
		low = minf(low, _lowest(bone).y)

	if low < floor_at:
		_model.position.y += floor_at - low
		_to_view.origin.y += floor_at - low

	var ankles := PackedVector3Array()

	for foot: Array in _feet:
		var _added := ankles.append(GSHumanoidIk.global_pose(_skeleton, foot[1]) * (foot[2] as Vector3))

	for i in _pivots.size():
		_swing(_pivots[i], _under[i], floor_at)

	for i in _feet.size():
		_follow(_feet[i], ankles[i], floor_at)

	var head := INF

	for bone: int in _head:
		head = minf(head, _lowest(bone).y)

	if head < floor_at:
		var lift := minf(floor_at - head, HEAD_LIFT)
		_model.position.y += lift
		_to_view.origin.y += lift

	_rested.resize(_pivots.size() if resting else 0)

	for i in _rested.size():
		_rested[i] = _skeleton.get_bone_pose_rotation(_pivots[i])

	_rested_model = _model.position
	_rested_feet.resize(_feet.size())

	for i in _feet.size():
		_rested_feet[i] = _skeleton.get_bone_pose_position(_feet[i][0])


## The lowest skin [param bone] carries, in the view's space; y is INF for a bone that carries none.
func _lowest(bone: int) -> Vector3:
	var out := Vector3(0.0, INF, 0.0)

	if not _points.has(bone):
		return out

	var at := _to_view * GSHumanoidIk.global_pose(_skeleton, bone)

	for point: Vector3 in _points[bone]:
		var here := at * point

		if here.y < out.y:
			out = here

	return out


func _swing(pivot_bone: int, below: PackedInt32Array, floor_at: float) -> void:
	var to_skeleton := _to_view.affine_inverse()

	# A few goes: the lowest point changes as the limb turns.
	for _pass in 3:
		var sunk := Vector3(0.0, INF, 0.0)

		for bone: int in below:
			var here := _lowest(bone)

			if here.y < sunk.y:
				sunk = here

		if sunk.y >= floor_at - 0.005:
			return

		var at_pivot := _to_view * GSHumanoidIk.global_pose(_skeleton, pivot_bone).origin
		var reach := at_pivot.distance_to(sunk)

		if reach < 0.01:
			return

		var drop := clampf(at_pivot.y - floor_at, -reach, reach)
		var flat := Vector3(sunk.x - at_pivot.x, 0.0, sunk.z - at_pivot.z)

		if flat.length_squared() < 0.0001:
			flat = Vector3.FORWARD

		var target := at_pivot + flat.normalized() * sqrt(reach * reach - drop * drop) + Vector3.DOWN * drop
		var pivot := to_skeleton * at_pivot
		var swing := Quaternion((to_skeleton * sunk - pivot).normalized(), (to_skeleton * target - pivot).normalized())
		var above := GSHumanoidIk.global_pose(_skeleton, _skeleton.get_bone_parent(pivot_bone)).basis.orthonormalized().get_rotation_quaternion()
		_skeleton.set_bone_pose_rotation(pivot_bone, above.inverse() * swing * above * _skeleton.get_bone_pose_rotation(pivot_bone))


## Takes a loose foot along with its ankle (which was at [param was]), and up to the floor if it is still under it.
func _follow(foot: Array, was: Vector3, floor_at: float) -> void:
	var bone: int = foot[0]
	var moved := GSHumanoidIk.global_pose(_skeleton, foot[1]) * (foot[2] as Vector3) - was
	var parent := _skeleton.get_bone_parent(bone)
	var above := GSHumanoidIk.global_pose(_skeleton, parent) if parent >= 0 else Transform3D.IDENTITY
	var into := above.basis.inverse()
	_skeleton.set_bone_pose_position(bone, _skeleton.get_bone_pose_position(bone) + into * moved)
	var low := _lowest(bone).y

	if low < floor_at:
		var up := _to_view.basis.inverse() * Vector3(0.0, floor_at - low, 0.0)
		_skeleton.set_bone_pose_position(bone, _skeleton.get_bone_pose_position(bone) + into * up)


## [param node]'s transform in the view's space.
func _relative(node: Node3D) -> Transform3D:
	var out := node.transform
	var up := node.get_parent() as Node3D

	while up != null and up != _view:
		out = up.transform * out
		up = up.get_parent() as Node3D

	return out


func _gather() -> void:
	for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue

		var mount := mesh.get_parent() as BoneAttachment3D

		if mesh.skin != null:
			if mesh.get_node_or_null(mesh.skeleton) == _skeleton:
				_add(_skinned_points(mesh))
		elif mount != null and mesh.mesh.get_aabb().size.y * mesh.scale.y * _relative(mount).basis.get_scale().y <= ITEM_HEIGHT:
			var bone := _skeleton.find_bone(mount.bone_name)

			if bone >= 0:
				_add({bone: _outermost(mesh.transform * mesh.mesh.get_faces())})


func _add(found: Dictionary) -> void:
	for bone: int in found:
		var all: PackedVector3Array = _points.get(bone, PackedVector3Array())
		all.append_array(found[bone])
		_points[bone] = all


## Bone -> the outermost skin vertices it has the most say over, in its own space.
func _skinned_points(mesh: MeshInstance3D) -> Dictionary:
	if _cache.has(mesh.mesh):
		return _cache[mesh.mesh]

	var per_bone := {}

	for surface in mesh.mesh.get_surface_count():
		var arrays := mesh.mesh.surface_get_arrays(surface)
		var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var per := joints.size() / maxi(at.size(), 1)

		for i in at.size():
			var top := 0

			for slot in per:
				if weights[i * per + slot] > weights[i * per + top]:
					top = slot

			var bind := joints[i * per + top]
			var bone := mesh.skin.get_bind_bone(bind)

			if bone < 0:
				bone = _skeleton.find_bone(mesh.skin.get_bind_name(bind))

			if bone >= 0:
				var list: PackedVector3Array = per_bone.get(bone, PackedVector3Array())
				var _added := list.append(mesh.skin.get_bind_pose(bind) * at[i])
				per_bone[bone] = list

	for bone: int in per_bone:
		per_bone[bone] = _outermost(per_bone[bone])

	_cache[mesh.mesh] = per_bone
	return per_bone


## The furthest of [param points] in each of 98 directions: enough to find the lowest however the bone is turned.
static func _outermost(points: PackedVector3Array) -> PackedVector3Array:
	var out := PackedVector3Array()

	for x in range(-2, 3):
		for y in range(-2, 3):
			for z in range(-2, 3):
				# The ways through the outside of a 5x5x5 cube.
				if points.is_empty() or maxi(maxi(absi(x), absi(y)), absi(z)) < 2:
					continue

				var way := Vector3(x, y, z)
				var best := points[0]
				var most := way.dot(best)

				for point: Vector3 in points:
					var far := way.dot(point)

					if far > most:
						best = point
						most = far

				if not out.has(best):
					var _added := out.append(best)

	return out
