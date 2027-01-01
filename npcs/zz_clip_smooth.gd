extends RefCounted

## Takes the kinks out of a clip's leg and head swings: the sources are keyed at 24 or 30 frames a second with linear steps, so a
## fast swing shows at 60 as a bone that jumps from one frame to the next (the visual QA's smooth_pop and smooth_snap).
## Each key becomes the weighted mean of itself and its neighbours; a looping clip wraps, a one-shot keeps its ends.

## The bones whose swing is smoothed.
const BONES: Array[String] = ["Head", "UpperLeg.L", "UpperLeg.R", "LowerLeg.L", "LowerLeg.R", "Foot.L", "Foot.R"]


## [param animation] with the rotation tracks of [constant BONES] smoothed [param passes] times, in place.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func smooth(animation: Animation, passes: int) -> void:
	var looping := animation.loop_mode != Animation.LOOP_NONE

	for t in animation.get_track_count():
		if animation.track_get_type(t) != Animation.TYPE_ROTATION_3D or animation.track_get_key_count(t) < 4:
			continue

		var bone := String(animation.track_get_path(t).get_concatenated_subnames())

		if BONES.has(bone):
			for _pass in passes:
				_pass_over(animation, t, looping)


## One [1 2 1] pass over a track's keys.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func _pass_over(animation: Animation, track: int, looping: bool) -> void:
	var count := animation.track_get_key_count(track)
	var keys: Array[Quaternion] = []

	for k in count:
		keys.append(animation.track_get_key_value(track, k))

	# A looping clip's last key repeats its first: it is the seam, not a key of its own.
	var span := count - 1 if looping and keys[0].angle_to(keys[count - 1]) < 0.001 else count
	var first := 0 if looping else 1
	var last := span if looping else count - 1

	for k in range(first, last):
		var before := keys[(k - 1 + span) % span] if looping else keys[k - 1]
		var after := keys[(k + 1) % span] if looping else keys[k + 1]
		var here := keys[k]
		before = before if before.dot(here) >= 0.0 else -before
		after = after if after.dot(here) >= 0.0 else -after
		var mean := Quaternion(
			0.25 * before.x + 0.5 * here.x + 0.25 * after.x, 0.25 * before.y + 0.5 * here.y + 0.25 * after.y,
			0.25 * before.z + 0.5 * here.z + 0.25 * after.z, 0.25 * before.w + 0.5 * here.w + 0.25 * after.w).normalized()
		animation.track_set_key_value(track, k, mean)

	if span < count:
		animation.track_set_key_value(track, count - 1, animation.track_get_key_value(track, 0))
