extends RefCounted

## The riot zombie's helmet and shield, and the arm that carries the shield. One vertex-coloured mesh each, so each is
## one draw call. No class_name (a mounted pack cannot register one); callers preload it.

const UPPER := "UpperArm.L"
const LOWER := "LowerArm.L"
const ZzZombieHitboxes := preload("../game/zz_zombie_hitboxes.gd")
## The riot zombie's body radius (its kind's `radius`): with its height, where the hit box puts the shield.
const RADIUS := 0.36
## Where the knuckles hold the panel, from its middle, in the body's axes (+Z is the way it faces, +X its left). How far
## behind it they stay is worked out from the fingers: this depth is only where the first frame starts.
const GRIP := Vector3(0.12, 0.2, -0.14)
## How far the foremost finger joint stays behind the panel's face: a finger's thickness, so its skin touches the lining.
const TOUCH := 0.035
## The way the carrying elbow sticks out.
const ELBOW_OUT := Vector3(1.0, -0.4, 0.0)

## Column and row edges of the panel in metres. Its hit box is ZzZombieHitboxes' shield plate.
const COLUMNS: Array[float] = [-0.325, -0.295, -0.21, -0.105, 0.0, 0.105, 0.21, 0.295, 0.325]
const ROWS: Array[float] = [-0.55, -0.52, -0.38, -0.24, -0.1, 0.03, 0.1, 0.2, 0.3, 0.4, 0.52, 0.55]
const BOW := 0.09
const NAVY := Color("263044")
const RIM := Color("596273")
const GLASS := Color("86a3b8")
const STRIPE := Color("cfcfc4")
const LINING := Color("14171d")

static var _shield_mesh: ArrayMesh = null
static var _helmet_mesh: ArrayMesh = null
static var _material: StandardMaterial3D = null

var _skeleton: Skeleton3D = null
var _mount: BoneAttachment3D = null
var _item: MeshInstance3D = null
var _upper := -1
var _lower := -1
var _torso := -1
var _view: Node3D = null
var _wrist := Vector3.ZERO
var _size := Basis.IDENTITY
var _centre := Vector3.ZERO
var _carried := true
var _unit := 1.0
var _depth := GRIP.z
## The hand's bones under the forearm, parents first, each one's parent as an index here (-1: the forearm), and where
## each is in the forearm's frame.
var _hand := PackedInt32Array()
var _hand_parent := PackedInt32Array()
var _hand_pose: Array[Transform3D] = []


## Hangs a shield on [param skeleton], whose model is drawn [param unit] times its own size, under [param view], a
## body [param height] tall.
func _init(skeleton: Skeleton3D, unit: float, view: Node3D, height: float) -> void:
	_skeleton = skeleton
	_view = view
	_upper = skeleton.find_bone(UPPER)
	_lower = skeleton.find_bone(LOWER)
	_torso = skeleton.find_bone("Torso")
	if _upper < 0 or _lower < 0 or _torso < 0 or skeleton.get_bone_children(_lower).is_empty():
		return
	_wrist = skeleton.get_bone_rest(skeleton.get_bone_children(_lower)[0]).origin
	_unit = unit
	_size = Basis.from_scale(Vector3.ONE / unit)
	_add_hand(_lower, -1)
	_centre = ZzZombieHitboxes.shield_centre(RADIUS, height)
	_mount = BoneAttachment3D.new()
	_mount.bone_name = LOWER
	skeleton.add_child(_mount)
	_item = _drawn(_shield())
	_mount.add_child(_item)
	hold()


## Holds the shield upright where its hit box is, and reaches the arm to its grip, over whatever the clip did. Call it
## last. A shield whose arm was shot off stays where it is, in front of the chest.
func hold() -> void:
	if _mount == null:
		return
	var gone: Array = _skeleton.get_meta(GSNpcGibs.COLLAPSED, [])
	var carried := not gone.has(_lower)
	if carried != _carried:
		_carried = carried
		_mount.bone_name = LOWER if carried else "Torso"
	var to_view := _skeleton.transform
	var up := _skeleton.get_parent() as Node3D
	while up != null and up != _view:
		to_view = up.transform * to_view
		up = up.get_parent() as Node3D
	var to_skeleton := to_view.affine_inverse()
	# The panel's bow puts the middle of what is drawn behind its own origin.
	var at := Transform3D(_size, to_skeleton * _centre - _size * _item.mesh.get_aabb().get_center())
	if carried:
		_pose_hand()
		# The forearm's slant carries the fingers forward or back with the clip's shoulder, so the reach is corrected by
		# how far they came out. Last frame's depth is where it starts, and two passes settle it.
		for _pass in 2:
			var grip := at.origin + _size * Vector3(GRIP.x, GRIP.y, _depth)
			var _reached := GSHumanoidIk.two_bone_to(_skeleton, _upper, _lower, _wrist, grip, ELBOW_OUT, 1.0)
			_depth = clampf(_depth - TOUCH - _foremost(at.origin), -0.4, 0.0)
	_item.transform = GSHumanoidIk.global_pose(_skeleton, _lower if carried else _torso).affine_inverse() * at


func _add_hand(bone: int, parent: int) -> void:
	for child in _skeleton.get_bone_children(bone):
		_hand.append(child)
		_hand_parent.append(parent)
		_hand_pose.append(Transform3D.IDENTITY)
		_add_hand(child, _hand.size() - 1)


## Where the clip has the fingers, in the forearm's frame.
func _pose_hand() -> void:
	for i in _hand.size():
		var pose := _skeleton.get_bone_pose(_hand[i])
		_hand_pose[i] = pose if _hand_parent[i] < 0 else _hand_pose[_hand_parent[i]] * pose


## How far the foremost finger joint is past the bowed panel whose origin is [param panel], in metres: negative is behind.
func _foremost(panel: Vector3) -> float:
	var forearm := GSHumanoidIk.global_pose(_skeleton, _lower)
	var most := -INF
	for i in _hand.size():
		var at := (forearm * _hand_pose[i].origin - panel) * _unit
		var out := clampf(at.x / 0.325, -1.0, 1.0)
		most = maxf(most, at.z + BOW * out * out)
	return most


## A helmet around its own middle: a dome with a neck guard, and a visor pushed up off the face. Sized to go over the
## kit body's own cap and hair: at 0.43/0.54/0.44 and centred on the head the cap's navy came through
## the back of the crown.
static func helmet() -> MeshInstance3D:
	if _helmet_mesh == null:
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		var dome := func(u: float, v: float) -> Vector3:
			return _round(u * TAU, lerpf(_brim(u * TAU), PI * 0.5, v), 1.0)
		_sheet(tool, dome, 20, 7, func(_u: float, v: float) -> Color: return RIM if v < 0.14 else NAVY)
		var visor := func(u: float, v: float) -> Vector3:
			# Its lower edge follows the dome's grey band down, or a navy wedge shows between them at each end. It
			# drops further toward the ends: standing proud of the dome, it is drawn higher than the band under it.
			var around := lerpf(-1.1, 1.1, u)
			var band := lerpf(_brim(around), PI * 0.5, 1.0 / 7.0)
			var droop := 0.12 * smoothstep(0.6, 1.1, absf(around))
			return _round(around, lerpf(minf(0.28, band - 0.04) - droop, 0.75, v), 1.06)
		_sheet(tool, visor, 10, 5, func(_u: float, v: float) -> Color: return RIM if v < 0.2 or v > 0.8 else GLASS)
		_helmet_mesh = tool.commit()
	return _drawn(_helmet_mesh)


## How high the dome's rim is [param around] the head: from the brow, over the ears, down to the nape.
static func _brim(around: float) -> float:
	return lerpf(-0.6, 0.1, smoothstep(-0.35, 0.65, cos(around)))


static func _shield() -> ArrayMesh:
	if _shield_mesh == null:
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		for row in ROWS.size() - 1:
			for column in COLUMNS.size() - 1:
				var tint := _panel_colour(row, column)
				_quad(tool, _panel(column, row), _panel(column + 1, row), _panel(column + 1, row + 1), _panel(column, row + 1), tint)
		_shield_mesh = tool.commit()
	return _shield_mesh


static func _panel(column: int, row: int) -> Vector3:
	var x := COLUMNS[column]
	var out := x / 0.325
	return Vector3(x, ROWS[row], -BOW * out * out)


static func _panel_colour(row: int, column: int) -> Color:
	if row == 0 or row == ROWS.size() - 2 or column == 0 or column == COLUMNS.size() - 2:
		return RIM
	if row == 5:
		return STRIPE
	if (row == 7 or row == 8) and column > 1 and column < COLUMNS.size() - 3:
		return GLASS
	# Scuffs: each plate of the panel is a little lighter or darker than the next.
	return NAVY.lightened(0.02 * float((row * 5 + column * 3) % 4))


## A point of the helmet's shell, [param around] from the face and [param up] from its middle, in radians.
static func _round(around: float, up: float, out: float) -> Vector3:
	return Vector3(sin(around) * cos(up) * 0.46, sin(up) * 0.57, cos(around) * cos(up) * 0.49) * out


static func _sheet(tool: SurfaceTool, at: Callable, across: int, tall: int, tint: Callable) -> void:
	for i in across:
		for j in tall:
			var u := float(i) / across
			var v := float(j) / tall
			var u2 := float(i + 1) / across
			var v2 := float(j + 1) / tall
			_quad(tool, at.call(u, v), at.call(u2, v), at.call(u2, v2), at.call(u, v2), tint.call((u + u2) * 0.5, (v + v2) * 0.5))


## One flat-shaded face, corners anticlockwise from outside, with its dark lining a little behind it.
static func _quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
	var out := (c - a).cross(d - b).normalized()
	var skin := out * 0.012
	for corner: Vector3 in [a, c, b, a, d, c]:
		tool.set_color(tint)
		tool.set_normal(out)
		tool.add_vertex(corner)
	for corner: Vector3 in [a, b, c, a, c, d]:
		tool.set_color(LINING)
		tool.set_normal(-out)
		tool.add_vertex(corner - skin)


static func _drawn(mesh: ArrayMesh) -> MeshInstance3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.vertex_color_is_srgb = true
		_material.roughness = 0.45
	var out := MeshInstance3D.new()
	out.mesh = mesh
	out.material_override = _material
	return out
