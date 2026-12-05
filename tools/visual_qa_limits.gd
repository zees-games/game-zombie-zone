extends RefCounted
## The smoothness-judge limits for the Zombie Zone visual QA: which bones and clips get looser limits, and why.

## Finger bone name prefixes, left out of the smoothness judge.
const FINGERS: PackedStringArray = ["Thumb", "Index", "Middle", "Ring", "Pinky"]
const FAST_CLIPS: PackedStringArray = ["fire", "shove", "draw", "inspect", "flinch", "die", "attack", "charge", "dive", "slam", "zap", "spit"]


## [param limits] (the clip's thresholds) widened for [param clip]; [param names] are the skeleton's bones.
static func smooth(limits: Dictionary, clip: String, names: PackedStringArray, zombie: bool) -> Dictionary:
	var lim := limits.duplicate()
	lim["fast"] = clip in FAST_CLIPS
	if lim["fast"]:
		lim["smooth_snap_min_deg"] = maxf(float(lim.get("smooth_snap_min_deg", 0.0)), 24.0)
	# The fingers' grip pose switches without a blend when a hold changes (sprint, carry): tracked on the board.
	# The pole targets are the IK helpers of the legs and arms, not bones that draw; the knee they steer is judged.
	var ignore: Array = lim.get("ignore_bones", []).duplicate()
	for n in names:
		for finger in FINGERS:
			if n.begins_with(finger):
				ignore.append(n)
		if n.begins_with("PoleTarget") or (zombie and n.begins_with("Eyelid")):
			ignore.append(n)
	lim["ignore_bones"] = ignore
	if zombie:
		# The zombies are stepped, lurching animations: legs and heads swing far between frames by design.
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
