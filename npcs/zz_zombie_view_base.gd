extends "zz_zombie_view_tables.gd"

## What a zombie looks like: one of seven animated bodies (Quaternius' CC0 Zombie Apocalypse Kit, built by `tools/build_zombie_models.py`) dressed by a palette shader, reshaped by its bones, wearing what its kind wears. Client only.
## A common's variant picks body, skin ([constant SKINS]), clothes ([constant CLOTHES]), height and blood/dirt, so a horde has no two alike; a special reads by outline (bone scales, stance, wear) before colour.
## The pose is written after the clip every frame ([method present]), or the clip wins; far and unseen zombies animate less often ([member lod], `zz_zombie_lod.gd`).

const CHANNEL := "zz.zombie_view"
const ZzZombieLod := preload("zz_zombie_lod.gd")

## The world view's shared level-of-detail rules.
var lod: ZzZombieLod = null
## This frame's batched LOD code from [method ZzZombieLod.classify], or -1 for full cost.
var lod_code := -1

## Below 1, the mesh switches to its simpler levels sooner. A crowd is small on screen.
const LOD_BIAS := 0.4

const ZzClipSmooth := preload("zz_clip_smooth.gd")
const UAL_LIBRARY := "res://addons/gs_player_char/people/people_ual.res"
const UAL_FROM := "res://addons/gs_player_char/people/people_matt.glb"

const ZzZombieShader := preload("zz_zombie_shader.gd")
const ZzRiotGear := preload("zz_riot_gear.gd")

## The client's blood (game/zz_blood.gd): a limb cut off paints the surfaces it was thrown at. Null on a server.
var blood: GSFxBlood = null
var kind: StringName = &""
var variant: int = -1

## The body this look was built on, for a suite to read.
var body_id: StringName = &""

## gs-sim draws the frame: clip, stride, pose, feet, flinch and death.
var _core: RefCounted = ClassDB.instantiate(&"GSSimZombieView")
var _model: Node3D = null
var _anim: AnimationPlayer = null
var _skeleton: Skeleton3D = null
var _mesh: MeshInstance3D = null
var _bones: Dictionary = {}
var _shape_bones: Dictionary = {}
var _dead_bones: Dictionary = {}
var _look: Dictionary = {}
var _material: ShaderMaterial = null
var _fade := 1.0
static var _fade_shader: Shader = null
var _fire: CPUParticles3D = null
var _eyes: OmniLight3D = null
var _drip: CPUParticles3D = null
var _shield: BoneAttachment3D = null
var _limbs: Dictionary = {}
var _scale: float = 1.0

## A death being drawn: the reaction's id, which way the hit pushed, how hard, and the seed.
var _death: Dictionary = {}
var _death_from: Transform3D = Transform3D.IDENTITY

static var _scenes: Dictionary = {}
static var _libraries: Dictionary = {}
## Per-kind bruises and sores on the specials' flat skin (`zz_zombie_detail`; 0 draws the plain look).
static var detail := true
## Which standing swing the commons use (`zz_attack_anim`): 0 a mix by body, 1 always the swipe, 2 always the grapple.
static var attack_anim := 0
static var _materials: Dictionary = {}
static var _shader: Shader = null
static var _shader_normal: Shader = null
static var _atlases: Dictionary = {}


## The look of [param p_kind] (and, for a common, of [param p_variant]): a dictionary in the
## shape of [constant LOOKS], with the common's body and colours filled in.
## A pack monster's kind -> the built-in kind whose body it wears (`ZzPacks` fills it, both ends scan).
static var aliases: Dictionary = {}


## What a pack adds to the kit (`zombie_kit(dir)` on its provider): `bodies`, `atlases`, `atlas_of`, `clips_from`,
## `wears`, `normals` and `looks`, each keyed like the table of the same name here; a key the base kit has is left alone.
static func register_kit(kit: Dictionary) -> void:
	for table: String in _KIT_TABLES:
		var into: Dictionary = _table(table)
		var from: Dictionary = kit.get(_KIT_TABLES[table], {})

		for key: Variant in from:
			if not into.has(key):
				into[key] = from[key]
				(_kit_keys[table] as Array).append(key)


## Takes back everything [method register_kit] added.
static func clear_kit() -> void:
	for table: String in _KIT_TABLES:
		var into: Dictionary = _table(table)

		for key: Variant in _kit_keys[table]:
			into.erase(key)

		(_kit_keys[table] as Array).clear()

	_atlases.clear()


static func _table(name: String) -> Dictionary:
	match name:
		"BODIES": return BODIES
		"ATLASES": return ATLASES
		"ATLAS_OF": return ATLAS_OF
		"CLIPS_FROM": return CLIPS_FROM
		"WEARS": return WEARS
		"NORMALS": return NORMALS
	return LOOKS


const _KIT_TABLES := {"BODIES": "bodies", "ATLASES": "atlases", "ATLAS_OF": "atlas_of", "CLIPS_FROM": "clips_from",
	"WEARS": "wears", "LOOKS": "looks", "NORMALS": "normals"}
static var _kit_keys := {"BODIES": [], "ATLASES": [], "ATLAS_OF": [], "CLIPS_FROM": [], "WEARS": [], "LOOKS": [], "NORMALS": []}


static func look_for(p_kind: StringName, p_variant: int) -> Dictionary:
	return GSSimZombieView.look_for(preload("zz_zombie_view_base.gd"), p_kind, p_variant)


## The speed the body is drawn moving at, along the ground: what its ragdoll starts with.
# native-twin: GSSimZombieView.read
func drawn_velocity() -> Vector3:
	return _core.call(&"read", &"velocity")


## Called before a ragdoll copies the body: a bone drawn long only in life (the strangler's tongue) goes back to its own
## size, or it stands straight up off the corpse.
func go_limp() -> void:
	GSSimZzFrame.go_limp(self)


## The pose scale each bone needs for [param shapes], a look's `bones`: bone name -> drawn size (a number, or a Vector3 in the bone's axes). A name ending in `*` sizes the bone and everything below it.
## Sizes are the bone's own, not inherited: each is divided by its parent's, since a pose scale carries down
## to every child and a long neck would give a giant head.
static func shape_scales(skeleton: Skeleton3D, shapes: Dictionary) -> Dictionary:
	return GSSimZombieView.shape_scales(skeleton, shapes)


static func _descendants(skeleton: Skeleton3D, index: int) -> PackedInt32Array:
	var out := PackedInt32Array()

	for child in skeleton.get_bone_children(index):
		out.append(child)
		out.append_array(_descendants(skeleton, child))

	return out


## How many distinct commons [method look_for] can give, before height: bodies x skins x clothes.
static func common_variety() -> int:
	return COMMON_BODIES.size() * SKINS.size() * CLOTHES.size()


# hot-script: rules runs when a figure or look is built or changes. Per-tick work here: WRITE IT IN RUST.
static func _scene(path: String) -> PackedScene:
	if path == "":
		return null

	if not _scenes.has(path):
		# Imported or not: a pull that brought new zombies and no editor run left them all capsules.
		_scenes[path] = GSHumanoidFigure.load_model(path)

	return _scenes[path]


## The clips of [param id]'s body, shared by every zombie drawn with them, with the loop modes set.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func _library(id: StringName) -> AnimationLibrary:
	if _libraries.has(id):
		return _libraries[id]

	var library: AnimationLibrary = null
	var scene := _scene(BODIES.get(id, ""))

	if scene != null:
		var probe := scene.instantiate()
		var player := probe.find_child("AnimationPlayer", true, false) as AnimationPlayer

		if player != null:
			library = AnimationLibrary.new()

			for clip in player.get_animation_list():
				var animation := player.get_animation(clip)
				animation.loop_mode = Animation.LOOP_LINEAR if LOOPING.has(StringName(clip)) else Animation.LOOP_NONE
				_soften(StringName(clip), animation)
				var _added := library.add_animation(StringName(clip), animation)

		probe.free()

	_libraries[id] = library
	return library


## The clips [param id] plays: its own, or (a survivor body) zombie_basic's carried over onto its
## skeleton by [method GSHumanoidClips.retarget], once per body and shared.
# hot-script: rules builds the view library once. Per-tick work here: WRITE IT IN RUST.
static func _library_for(id: StringName, skeleton: Skeleton3D) -> AnimationLibrary:
	if not CLIPS_FROM.has(id):
		return _library(id)

	var key := StringName("%s<-%s" % [id, CLIPS_FROM[id]])

	if not _libraries.has(key):
		_libraries[key] = GSHumanoidClips.retarget(_library(CLIPS_FROM[id]), _rests(CLIPS_FROM[id]), skeleton)

	return _libraries[key]


## [param library] plus the real clips, carried from the people kit's rest onto [param skeleton]'s
## once per body; [param library] unchanged when the file or the kit is missing.
# hot-script: rules runs when a figure or look is built or changes. Per-tick work here: WRITE IT IN RUST.
static func _with_ual(id: StringName, skeleton: Skeleton3D, library: AnimationLibrary) -> AnimationLibrary:
	if library == null or skeleton == null:
		return library

	var key := StringName("ual:" + String(id))

	if not _libraries.has(key):
		var merged := library
		var real := load(UAL_LIBRARY) as AnimationLibrary if ResourceLoader.exists(UAL_LIBRARY) else null
		var kit := _scene(UAL_FROM)

		if real != null and kit != null:
			var probe := kit.instantiate()
			var from := GSHumanoidClips.rests_of(probe.find_children("*", "Skeleton3D", true, false).front() as Skeleton3D)
			probe.free()
			merged = AnimationLibrary.new()
			for clip in library.get_animation_list():
				var _kept := merged.add_animation(clip, library.get_animation(clip))
			var carried := GSHumanoidClips.retarget(_pelvis_named(real, skeleton), _rests_with_pelvis(from, skeleton), skeleton)
			for clip in carried.get_animation_list():
				var animation := carried.get_animation(clip)
				animation.loop_mode = Animation.LOOP_LINEAR if LOOPING.has(StringName(clip)) else Animation.LOOP_NONE
				if String(clip).begins_with("ual_hit"):
					_hold_legs(animation)
				elif STAND_UPRIGHT.has(clip):
					animation = _standing(animation, skeleton)
				_soften(clip, animation)
				var _added := merged.add_animation(clip, animation)
			for made: StringName in STAND_FOR:
				if merged.has_animation(made):
					var _stand := merged.add_animation(STAND_FOR[made], _standing(merged.get_animation(made), skeleton))
		_libraries[key] = merged

	return _libraries[key]


## The pelvis bone of the zombie_basic rig is imported as "Body_2" (the mesh node is already "Body"), while the
## library's clips and the kit's rests call it "Body": without the rename every pelvis track (the whole fall of
## a death, the bob of a walk) matches no bone and is dropped.
const PELVIS := &"Body"
const PELVIS_IMPORTED := &"Body_2"


## [param library] with its pelvis tracks pointed at [param skeleton]'s pelvis bone, a copy; unchanged when the
## skeleton names it "Body" already.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func _pelvis_named(library: AnimationLibrary, skeleton: Skeleton3D) -> AnimationLibrary:
	if skeleton.find_bone(PELVIS) >= 0 or skeleton.find_bone(PELVIS_IMPORTED) < 0:
		return library

	var out := AnimationLibrary.new()

	for clip in library.get_animation_list():
		var animation := library.get_animation(clip).duplicate(true) as Animation

		for t in animation.get_track_count():
			var path := animation.track_get_path(t)

			if String(path.get_concatenated_subnames()) == String(PELVIS):
				animation.track_set_path(t, NodePath("%s:%s" % [path.get_concatenated_names(), PELVIS_IMPORTED]))

		var _added := out.add_animation(clip, animation)

	return out


## The kit's rests [param from] with the pelvis also under the name [param skeleton] gives it.
# hot-script: rules builds the view library once. Per-tick work here: WRITE IT IN RUST.
static func _rests_with_pelvis(from: Dictionary, skeleton: Skeleton3D) -> Dictionary:
	if skeleton.find_bone(PELVIS) >= 0 or skeleton.find_bone(PELVIS_IMPORTED) < 0 or not from.has(PELVIS):
		return from

	var out := from.duplicate()
	out[PELVIS_IMPORTED] = from[PELVIS]
	return out


## The legs' and head's swing of [param animation] with its kinks taken out (see [ZzClipSmooth]); a fall or a launch is left as it is.
# hot-script: rules builds the view library once. Per-tick work here: WRITE IT IN RUST.
static func _soften(clip: StringName, animation: Animation) -> void:
	var name := String(clip)

	if not (name.contains("death") or name.contains("knockback") or name.contains("die")):
		ZzClipSmooth.smooth(animation, SMOOTH_PASSES)


## A copy of [param animation] with the pelvis and legs held at [param skeleton]'s standing rest.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func _standing(animation: Animation, skeleton: Skeleton3D) -> Animation:
	var out := animation.duplicate(true) as Animation

	for t in out.get_track_count():
		var bone := String(out.track_get_path(t).get_concatenated_subnames())
		var index := skeleton.find_bone(bone)

		if index < 0 or not LOWER_BODY.any(func(part: String) -> bool: return bone.begins_with(part)):
			continue

		var rest := skeleton.get_bone_rest(index)
		var value: Variant = null

		match out.track_get_type(t):
			Animation.TYPE_POSITION_3D:
				value = rest.origin
			Animation.TYPE_ROTATION_3D:
				value = rest.basis.get_rotation_quaternion()

		if value != null:
			for k in out.track_get_key_count(t):
				out.track_set_key_value(t, k, value)

	return out


## A flinch is played where the body stands: its leg tracks are dropped so the legs keep the idle stance.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func _hold_legs(animation: Animation) -> void:
	for t in range(animation.get_track_count() - 1, -1, -1):
		var bone := String(animation.track_get_path(t).get_concatenated_subnames())

		if bone.begins_with("UpperLeg") or bone.begins_with("LowerLeg") or bone.begins_with("Foot") or bone.begins_with("Toes"):
			animation.remove_track(t)


## The rest pose of [param id]'s skeleton, bone name -> local rest transform.
# hot-script: rules builds the view library once. Per-tick work here: WRITE IT IN RUST.
static func _rests(id: StringName) -> Dictionary:
	var key := StringName("rests:" + String(id))

	if not _libraries.has(key):
		var scene := _scene(BODIES.get(id, ""))
		var out := {}

		if scene != null:
			var probe := scene.instantiate()
			out = GSHumanoidClips.rests_of(probe.find_children("*", "Skeleton3D", true, false).front() as Skeleton3D)
			probe.free()

		_libraries[key] = out

	return _libraries[key]


## One material per look: zombies with the same colours share it, and a crowd of forty is a
## handful of materials rather than forty.
static func _material_for(look: Dictionary) -> ShaderMaterial:
	return GSSimZombieView.make_material(preload("zz_zombie_view_base.gd"), look)


static func _ensure_shaders(normal_tex: bool) -> void:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = ZzZombieShader.SHADER

	if normal_tex and _shader_normal == null:
		# Only the body that has a normal map pays for sampling one.
		_shader_normal = Shader.new()
		_shader_normal.code = ZzZombieShader.SHADER.replace("uniform float lift = 0.0;", "uniform float lift = 0.0;\nuniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_disable;") \
			.replace("	ALBEDO = c;", "	ALBEDO = c;\n	NORMAL_MAP = texture(normal_tex, UV).rgb;")


## The files a build of [param looks] reads: each body's model and the one its clips come from, the shared
## clip library and its kit, and each atlas and normal map. The client asks the loader's threads for them
## ([GSThreadedReads]) while it builds the rest, so the warm-up's [method _scene] and atlas loads find them read.
static func warm_paths(looks: Array[Dictionary]) -> PackedStringArray:
	var seen: Dictionary[String, bool] = {UAL_FROM: true, UAL_LIBRARY: true}

	for look: Dictionary in looks:
		var body: StringName = look["body"]
		seen[String(BODIES.get(body, ""))] = true
		seen[String(BODIES.get(CLIPS_FROM.get(body, body), ""))] = true
		var atlas: String = ATLASES[ATLAS_OF.get(body, &"basic")]
		if body == &"city":
			atlas = atlas.replace("city_albedo_0", "city_albedo_%d" % int(look.get("tex", 0)))
		seen[atlas] = true
		if NORMALS.has(body):
			seen[ZzPaths.rebase(NORMALS[body])] = true

	seen.erase("")
	return PackedStringArray(seen.keys())


## Loads (once) the atlas a look is painted on and returns its id.
static func _load_atlas(look: Dictionary) -> StringName:
	var atlas_id: StringName = ATLAS_OF.get(look["body"], &"basic")
	var path: String = ATLASES[atlas_id]

	if look["body"] == &"city":
		atlas_id = StringName("city_%d" % int(look.get("tex", 0)))
		path = path.replace("city_albedo_0", "city_albedo_%d" % int(look.get("tex", 0)))

	if not _atlases.has(atlas_id):
		_atlases[atlas_id] = GSHumanoidFigure.load_texture(path)
	return atlas_id


static func _lin(hex: String) -> Vector4:
	var c := Color(hex).srgb_to_linear()
	return Vector4(c.r, c.g, c.b, 1.0)


static func _raw(hex: String) -> Vector4:
	var c := Color(hex)
	return Vector4(c.r, c.g, c.b, 1.0)


## The model's height at rest, from its skeleton's bones: a skinned mesh's own bounds are the
## unposed mesh.
static func _measure(skeleton: Skeleton3D, model: Node3D, head_top := 1.22) -> float:
	return GSSimZombieView.measure(skeleton, model, head_top)


## The bone origins of [param p_kind]'s body in the body's own space as drawn (turned, scaled to
## its height and girth), filed under the returned key in [method GSNpcLimbs.rest_points]: the
## server draws nothing, and its limb regions must still sit where a client sees the limbs.
static func limb_rest(p_kind: StringName, p_variant: int) -> String:
	return GSSimZombieView.rest_points(preload("zz_zombie_view_base.gd"), p_kind, p_variant)
