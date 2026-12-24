extends RefCounted

## Drops a dead monster as a ragdoll, a pack's own body included. Runs once a death (`ZzWorldView._ragdoll`), never in
## a tick or a frame; keep it that way, per-frame corpse work belongs in Rust. No class_name: callers preload it.

const ZzZombieView := preload("zz_zombie_view.gd")


## True when [param view] can be dropped as a body: the game's own, or a pack's built one whose skeleton has a head,
## a torso, both arms and both legs (the mutant, the parasite host). The oil monster has no limbs and melts its own way.
static func dies_as_ragdoll(view: ZzZombieView) -> bool:
	if view.get_script() == ZzZombieView:
		return true
	var skeleton := _skeleton_of(view)
	if skeleton == null:
		return false
	var found := {}
	for i in skeleton.get_bone_count():
		found[GSPlayerRagdoll.role_of_name(ragdoll_bone_name(skeleton.get_bone_name(i)))] = true
	var roles := GSPlayerRagdoll.Role
	var needed := [roles.HEAD, roles.TORSO, roles.ARM_L, roles.ARM_R, roles.LEG_L, roles.LEG_R]
	return needed.all(func(role: int) -> bool: return found.has(role))


## [param bone] as the ragdoll reads sides: the mutant's "LegL" is "Leg_L". Unsided, its limbs went with the torso
## and the body stood on with its legs through the floor.
static func ragdoll_bone_name(bone: String) -> String:
	var side := bone.right(1)
	if (side == "L" or side == "R") and GSPlayerRagdoll.role_of_name(bone) == GSPlayerRagdoll.Role.OTHER:
		return bone.left(-1).trim_suffix("_") + "_" + side
	return bone


## Drops [param view] in [param ragdolls], or false when no body was built. A pack's view is copied under the side
## names above with its effects (exhaust, sparks) off, and is put back as it was.
static func drop_ragdoll(ragdolls: GSPlayerRagdolls, view: ZzZombieView, death: GSPlayerDeath) -> bool:
	view.go_limp()
	if view.get_script() == ZzZombieView:
		return ragdolls.spawn(view, death, view.drawn_velocity()) != null

	var effects: Array[Node3D] = []
	for child in view.get_children():
		var effect := child as Node3D
		if effect != null and effect != view._model and effect.visible:
			effect.visible = false
			effects.append(effect)

	var skeleton := _skeleton_of(view)
	var names := {}
	for i in skeleton.get_bone_count():
		var was := skeleton.get_bone_name(i)
		if ragdoll_bone_name(was) != was:
			names[i] = was
			skeleton.set_bone_name(i, ragdoll_bone_name(was))

	# A skin that binds by name has to follow its bones.
	var skins := {}
	for mesh: MeshInstance3D in view._model.find_children("*", "MeshInstance3D", true, false):
		if mesh.skin == null:
			continue
		var skin := mesh.skin.duplicate() as Skin
		for bind in skin.get_bind_count():
			var bound := String(skin.get_bind_name(bind))
			if bound != "":
				skin.set_bind_name(bind, ragdoll_bone_name(bound))
		skins[mesh] = mesh.skin
		mesh.skin = skin

	var made := ragdolls.spawn(view, death, view.drawn_velocity()) != null
	for mesh: MeshInstance3D in skins:
		mesh.skin = skins[mesh]
	for i: int in names:
		skeleton.set_bone_name(i, names[i])
	for effect in effects:
		effect.visible = true
	return made


static func _skeleton_of(view: ZzZombieView) -> Skeleton3D:
	if view._model == null:
		return null
	return view._model.find_children("*", "Skeleton3D", true, false).pop_front() as Skeleton3D
