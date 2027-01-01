extends "zz_zombie_view_fade.gd"

## A zombie hit as the script sees it: where it came from and the blood a cut sprays. The flinch and the clips are gs-sim's. The layer under zz_zombie_view.gd.

## The upper body torn off by a heavy chest blast: [member GSNpcGibs] reads it like a limb def, rooted at the torso bone.
const TORSO_GIB := {"bones": ["Torso"], "radius": 0.3, "tip": 0.3, "gib_mass": 30.0, "gib_seconds": 14.0}

## Hit: a flinch over whatever it is doing. [param from_side] is -1 or 1 for which side the hit
## came from; a flinch already running is not restarted, so a shotgun's pellets are one flinch.
func flinch(from_side: float = 1.0, head := false, region := 2) -> void:
	GSSimZombieViews.flinch_view(self, from_side, head, region)


## A hit seen in the snapshot. [param code] is the server's hit code (region in the low 3 bits, side in the 4th); 0 means
## no location came, so the flinch leans away from the viewer (shots mostly come from the camera) and the second bit of
## [param health] picks the head or the chest clip.
func flinch_from(code: int, health: int) -> void:
	GSSimZombieViews.flinch_from(self, code, health)
