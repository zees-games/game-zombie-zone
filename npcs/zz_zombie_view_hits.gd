extends "zz_zombie_view_fade.gd"

## A zombie hit as the script sees it: where it came from and the blood a cut sprays. The flinch and the clips are gs-sim's. The layer under zz_zombie_view.gd.

## The upper body torn off by a heavy chest blast: [member GSNpcGibs] reads it like a limb def, rooted at the torso bone.
const TORSO_GIB := {"bones": ["Torso"], "radius": 0.3, "tip": 0.3, "gib_mass": 30.0, "gib_seconds": 14.0}

## A cut paints the room the way the limb was thrown: a fan of splatters along the throw (up a little, so a wall is reached), and one on the floor under the wound. The count follows the gore level; the decal ring bounds the total.
func _spray_walls(joint: Vector3, impulse: Vector3) -> void:
	if blood == null or joint == Vector3.INF or GSNpcGore.level < 2:
		return
	var along := impulse + Vector3.UP * maxf(impulse.length() * 0.25, 0.5)
	var count := 3 if GSNpcGore.level < 3 else 6
	var _drawn := blood.splat_burst(joint, along, count, 0.7, 3.5)
	var _under := blood.splat_below(joint, 2.5)


## Hit: a flinch over whatever it is doing. [param from_side] is -1 or 1 for which side the hit
## came from; a flinch already running is not restarted, so a shotgun's pellets are one flinch.
func flinch(from_side: float = 1.0, head := false, region := 2) -> void:
	_core.call(&"flinch", from_side, head, region)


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
