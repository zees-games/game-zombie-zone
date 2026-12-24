extends RefCounted

## The riot zombie's helmet and shield, and the arm that carries the shield. One vertex-coloured mesh each, so each is
## one draw call. No class_name (a mounted pack cannot register one); callers preload it.

const UPPER := "UpperArm.L"
const LOWER := "LowerArm.L"
## Where the two halves of the arm point while it carries, in the body's axes (+Z is the way it faces).
const UPPER_AIM := Vector3(0.5, -0.5, 0.72)
const LOWER_AIM := Vector3(-0.80, -0.32, 0.51)
## The shield's middle, from the elbow and (once the arm is gone) from the chest joint, in metres.
const FROM_ELBOW := Vector3(-0.32, -0.24, 0.52)
const FROM_TORSO := Vector3(0.0, -0.26, 0.74)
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
var _parent := -1
var _torso := -1
var _upper_aim := Quaternion.IDENTITY
var _lower_aim := Quaternion.IDENTITY
var _on_arm := Transform3D.IDENTITY
var _on_torso := Transform3D.IDENTITY
var _carried := true


## Hangs a shield on [param skeleton], whose model is drawn [param unit] times its own size.
func _init(skeleton: Skeleton3D, unit: float) -> void:
	_skeleton = skeleton
	_upper = skeleton.find_bone(UPPER)
	_lower = skeleton.find_bone(LOWER)
	_torso = skeleton.find_bone("Torso")
	if _upper < 0 or _lower < 0 or _torso < 0:
		return
	_parent = skeleton.get_bone_parent(_upper)
	_upper_aim = _aimed(_upper, UPPER_AIM)
	_lower_aim = _aimed(_lower, LOWER_AIM)
	var size := Basis.from_scale(Vector3.ONE / unit)
	_on_arm = Transform3D(Basis(_lower_aim), Vector3.ZERO).affine_inverse() * Transform3D(size, FROM_ELBOW / unit)
	var chest := skeleton.get_bone_global_rest(_torso)
	_on_torso = chest.affine_inverse() * Transform3D(size, chest.origin + FROM_TORSO / unit)
	_mount = BoneAttachment3D.new()
	_mount.bone_name = LOWER
	skeleton.add_child(_mount)
	_item = _drawn(_shield())
	_item.transform = _on_arm
	_mount.add_child(_item)


## Turns the arm to carry the shield upright in front, over whatever the clip did with it. Call it last. A shield whose
## arm was shot off stays up in front of the chest, where its hit box is.
func hold() -> void:
	if _mount == null:
		return
	var gone: Array = _skeleton.get_meta(GSNpcGibs.COLLAPSED, [])
	var carried := not gone.has(_lower)
	if carried != _carried:
		_carried = carried
		_mount.bone_name = LOWER if carried else "Torso"
		_item.transform = _on_arm if carried else _on_torso
	if not carried:
		return
	var above := _skeleton.get_bone_global_pose(_parent).basis.get_rotation_quaternion()
	_skeleton.set_bone_pose_rotation(_upper, above.inverse() * _upper_aim)
	_skeleton.set_bone_pose_rotation(_lower, _upper_aim.inverse() * _lower_aim)


## Bone [param index]'s orientation in the skeleton once its length points along [param to].
func _aimed(index: int, to: Vector3) -> Quaternion:
	var rest := _skeleton.get_bone_global_rest(index).basis.orthonormalized()
	return Quaternion(rest.y, to.normalized()) * rest.get_rotation_quaternion()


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
