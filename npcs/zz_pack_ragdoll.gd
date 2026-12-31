extends RefCounted

## Drops a dead monster as a ragdoll, a pack's own body included. Runs once a death (`ZzWorldView._ragdoll`), never in
## a tick or a frame; keep it that way, per-frame corpse work belongs in Rust. No class_name: callers preload it.

const ZzZombieView := preload("zz_zombie_view.gd")


## True when [param view] can be dropped as a body: the game's own, or a pack's built one whose skeleton has a head,
## a torso, both arms and both legs (the mutant, the parasite host). The oil monster has no limbs and melts its own way.
static func dies_as_ragdoll(view: ZzZombieView) -> bool:
	return GSSimZzFrame.can_ragdoll(view)


## [param bone] as the ragdoll reads sides: the mutant's "LegL" is "Leg_L". Unsided, its limbs went with the torso
## and the body stood on with its legs through the floor.
static func ragdoll_bone_name(bone: String) -> String:
	return GSSimZzFrame.ragdoll_bone(bone)


## Drops [param view] in [param ragdolls], or false when no body was built. A pack's view is copied under the side
## names above with its effects (exhaust, sparks) off, and is put back as it was.
static func drop_ragdoll(ragdolls: GSPlayerRagdolls, view: ZzZombieView, death: GSPlayerDeath) -> bool:
	return GSSimZzFrame.drop_zombie(ragdolls, view, death)
