extends RefCounted

## A look's own turn of some limb bones in some clips, baked into copies of those clips once per body: nothing is worked out
## per frame. The crawler's crawl, made for a body with a small head, otherwise swings its arms through its big one.

static var _baked := {}


## [param library] with [param turns] in it: clip name -> bone name without its side -> degrees about the parent bone's own
## axes, for the left side; the right side gets the mirror image. Copies are shared by every body with the same
## [param key]; the clips that are not named are the library's own.
static func baked(key: StringName, library: AnimationLibrary, turns: Dictionary) -> AnimationLibrary:
	return GSSimZombieView.baked_turns(preload("zz_clip_turns.gd"), key, library, turns)
