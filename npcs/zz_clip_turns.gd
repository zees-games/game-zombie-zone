extends RefCounted

## A look's own turn of some limb bones in some clips, baked into copies of those clips once per body: nothing is worked out
## per frame. The crawler's crawl, made for a body with a small head, otherwise swings its arms through its big one.

static var _baked := {}


## [param library] with [param turns] in it: clip name -> bone name without its side -> degrees about the parent bone's own
## axes, for the left side; the right side gets the mirror image. Copies are shared by every body with the same
## [param key]; the clips that are not named are the library's own.
static func baked(key: StringName, library: AnimationLibrary, turns: Dictionary) -> AnimationLibrary:
	if library == null or turns.is_empty():
		return library
	var known: Array = _baked.get(key, [])
	if known.is_empty() or known[0] != library or known[1] != turns:
		known = [library, turns, _with_turns(library, turns)]
		_baked[key] = known
	return known[2]


static func _with_turns(library: AnimationLibrary, turns: Dictionary) -> AnimationLibrary:
	var out := AnimationLibrary.new()
	for clip in library.get_animation_list():
		var animation := library.get_animation(clip)
		if turns.has(clip):
			animation = animation.duplicate(true) as Animation
			_turn(animation, turns[clip])
		var _added := out.add_animation(clip, animation)
	return out


static func _turn(animation: Animation, bones: Dictionary) -> void:
	for track in animation.get_track_count():
		if animation.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var bone := String(animation.track_get_path(track).get_concatenated_subnames())
		if not bones.has(bone.get_basename()):
			continue
		var degrees: Vector3 = bones[bone.get_basename()]
		if bone.ends_with(".R"):
			degrees = Vector3(degrees.x, -degrees.y, -degrees.z)
		var turn := Quaternion.from_euler(degrees * (PI / 180.0))
		for key in animation.track_get_key_count(track):
			animation.track_set_key_value(track, key, turn * (animation.track_get_key_value(track, key) as Quaternion))
