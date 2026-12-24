extends RefCounted

## Seats a pack's own monster view on this game's zombie view (a pack cannot name the game's script by path, and its globals
## do not register): a view `extends "ZZ_VIEW_PARENT"` and writes `ZZ_PACK_DIR`; this fills both in under `user://zz_pack_views/`
## and loads it. A view that will not load answers null, and the caller draws the game's body (never an error).

const ZzPaths := preload("zz_paths.gd")
const ZzZombieView := preload("../npcs/zz_zombie_view.gd")
const DIR := "user://zz_pack_views"
const PARENT_TOKEN := "ZZ_VIEW_PARENT"
const DIR_TOKEN := "ZZ_PACK_DIR"
const PARENT := "res://npcs/zz_zombie_view.gd"
## A pack brain starts `extends "ZZ_SPECIAL_BRAIN"` (or `"ZZ_ZOMBIE_BRAIN"`), and names a game file as `ZZ_GAME_DIR/x.gd`.
const TOKENS := {
	"ZZ_SPECIAL_BRAIN": "res://npcs/zz_special_brain.gd",
	"ZZ_ZOMBIE_BRAIN": "res://npcs/zz_zombie_brain.gd",
	"ZZ_GAME_DIR": "res://game",
}
const CHANNEL := "zz.packs"

static var _cache: Dictionary = {}


## The pack's view script at [param path] (absolute, under [param pack_dir]), or null.
static func script_for(path: String, pack_dir: String) -> Script:
	var key := path + "|" + pack_dir

	if _cache.has(key):
		return _cache[key] as Script

	var made := _make(path, pack_dir)
	_cache[key] = made
	return made


## The generated file of the pack brain at [param path], for a def's `brain_script_path`; "" when it will not write.
static func brain_path(path: String, pack_dir: String) -> String:
	return _write(path, pack_dir)


static func clear() -> void:
	_cache.clear()


static func _make(path: String, pack_dir: String) -> Script:
	var file := _write(path, pack_dir)

	if file == "":
		return null

	var script := ResourceLoader.load(file, "GDScript", ResourceLoader.CACHE_MODE_IGNORE) as Script
	return script if script != null and script.can_instantiate() else null


## Writes [param path] with every token filled in; the file is named by its text, so a rewrite is a no-op.
static func _write(path: String, pack_dir: String) -> String:
	if not FileAccess.file_exists(path):
		return ""

	var text := FileAccess.get_file_as_string(path)

	var seated := text.contains(PARENT_TOKEN)

	for token: String in TOKENS:
		seated = seated or text.contains(token)

	if not seated:
		GSLog.warn(CHANNEL, "a pack script does not extend a game parent token, ignored", {"path": path})
		return ""

	text = text.replace(PARENT_TOKEN, ZzPaths.rebase(PARENT))

	for token: String in TOKENS:
		text = text.replace(token, ZzPaths.rebase(str(TOKENS[token])))

	text = text.replace(DIR_TOKEN, pack_dir)

	var _made := DirAccess.make_dir_recursive_absolute(DIR)
	var file := "%s/%d.gd" % [DIR, text.hash()]

	if not FileAccess.file_exists(file):
		var out := FileAccess.open(file, FileAccess.WRITE)

		if out == null:
			GSLog.warn(CHANNEL, "a pack script could not be written", {"path": file})
			return ""

		out.store_string(text)
		out.close()

	return file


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


## A pack's "death" clip that has played out. Presenting the view again can start it over (the mutant's asks
## `current_animation`, empty once a clip ends), and the corpse gets up every 1.3 s.
static func death_played_out(view: ZzZombieView) -> bool:
	if view.get_script() == ZzZombieView:
		return false

	for child in view.get_children():
		var player := child as AnimationPlayer

		if player != null and player.assigned_animation == "death":
			return not player.is_playing()

	return false
