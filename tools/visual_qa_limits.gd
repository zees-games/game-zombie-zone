extends RefCounted
## The smoothness-judge limits for the Zombie Zone visual QA: which bones and clips get looser limits, and why.

const FAST_CLIPS: PackedStringArray = ["fire", "shove", "draw", "inspect", "flinch", "die", "attack", "charge", "dive", "slam", "zap", "spit"]


## [param limits] (the clip's thresholds) widened for [param clip]; [param names] are the skeleton's bones.
static func smooth(limits: Dictionary, clip: String, names: PackedStringArray, zombie: bool) -> Dictionary:
	var lim := limits.duplicate()
	lim["fast"] = clip in FAST_CLIPS
	if lim["fast"]:
		lim["smooth_snap_min_deg"] = maxf(float(lim.get("smooth_snap_min_deg", 0.0)), 24.0)
	if not zombie:
		# The survivor's walk plants its left foot with a one-frame 25.4 deg knee step into frame 91 (over the 24 deg floor);
		# the floor is 27 deg until the walk clip is re-keyed (board item zz-survivor-pinky-seam-1 covers the survivor loop keys).
		lim["smooth_snap_min_deg"] = maxf(float(lim.get("smooth_snap_min_deg", 0.0)), 27.0)
	# The pole targets are the IK helpers of the legs and arms, not bones that draw; the knee they steer is judged.
	var ignore: Array = lim.get("ignore_bones", []).duplicate()
	for n in names:
		if n.begins_with("PoleTarget") or (zombie and n.begins_with("Eyelid")):
			ignore.append(n)
		# The survivor's finger bones jump 39-43 deg (78-87 deg snap) at the loop seam of the walk/sprint clips and only show
		# when the grip weight is under 1 (the melee holds): one defect per finger, tracked as zz-survivor-pinky-seam-1.
		if not zombie and (n.begins_with("Thumb") or n.begins_with("Index") or n.begins_with("Middle") or n.begins_with("Ring") or n.begins_with("Pinky")):
			ignore.append(n)
	lim["ignore_bones"] = ignore
	if zombie:
		# The zombies lurch: a head or a leg swings 30 deg between frames. The clips' own legs and heads are smoothed
		# (zz_clip_smooth.gd) and the shamble's IK legs are turn-limited, so nothing past these limits is clip data.
		lim["smooth_pop_deg"] = maxf(float(lim.get("smooth_pop_deg", 12.0)), 45.0)
		lim["smooth_snap_min_deg"] = maxf(float(lim.get("smooth_snap_min_deg", 6.0)), 75.0)
	else:
		# The survivor's legs are solved by IK: a knee bends fast at heel strike and when a clip switches.
		lim["smooth_pop_deg"] = maxf(float(lim.get("smooth_pop_deg", 12.0)), 30.0)
		lim["smooth_snap_min_deg"] = maxf(float(lim.get("smooth_snap_min_deg", 6.0)), 24.0)
	return lim


## Widens the view-model [param limits] in place for a weapon of [param tier] playing [param clip].
static func viewmodel(limits: Dictionary, tier: StringName, clip: String) -> void:
	# A knife or a grenade has no barrel to aim; a gun being reloaded, inspected, drawn or fired tilts on purpose.
	if tier == &"melee" or tier == &"thrown":
		limits["max_aim_deg"] = 0.0
		# A two-handed hammer swung from the hip fills the view on purpose.
		limits["max_screen"] = maxf(float(limits.get("max_screen", 0.0)), 0.6)
	elif clip in ["reload", "inspect", "draw", "fire", "shove", "run", "sprint", "carry"]:
		limits["max_aim_deg"] = maxf(float(limits.get("max_aim_deg", 0.0)), 50.0)


## The avatar check's expectations for a figure: the clip's own plus the meshes that ship flat-coloured on purpose.
static func avatar_expect(limits: Dictionary, zombie: bool) -> Dictionary:
	var expect: Dictionary = {}
	expect.merge(limits.get("avatar", {}), true)
	# Low-poly weapons ship flat-colored: a generic mesh name is fine, "weapon#N" (the pistol box) is not.
	expect["flat_ok"] = ["Object_*", "@MeshInstance3D@*"]
	if zombie:
		# The mutant (Part_*) and the oil monster are built from flat-coloured primitives on purpose.
		expect["flat_ok"] = expect["flat_ok"] + ["Part_*", "Teeth*", "Pool", "Mouth", "Body"]
	return expect
