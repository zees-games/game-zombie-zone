extends Node3D

const ZzPaths := preload("../game/zz_paths.gd")
const ZzZombieBody := preload("zz_zombie_body.gd")

## What a zombie looks like: one of seven animated bodies (Quaternius' CC0 Zombie Apocalypse Kit, built by `tools/build_zombie_models.py`) dressed by a palette shader, reshaped by its bones, wearing what its kind wears. Client only.
## A common's variant picks body, skin ([constant SKINS]), clothes ([constant CLOTHES]), height and blood/dirt, so a horde has no two alike; a special reads by outline (bone scales, stance, wear) before colour.
## The pose is written after the clip every frame ([method present]), or the clip wins; far and unseen zombies animate less often ([member lod], `zz_zombie_lod.gd`).

const CHANNEL := "zz.zombie_view"
const ZzZombieLod := preload("zz_zombie_lod.gd")

## The world view's shared level-of-detail rules; a view without one makes its own.
var lod: ZzZombieLod = null
var _shadowed := true
var _own_lod := false
## This frame's batched LOD code from [method ZzZombieLod.classify], or -1 for the view to judge itself.
var lod_code := -1

## Below 1, the mesh switches to its simpler levels sooner. A crowd is small on screen.
const LOD_BIAS := 0.4

static var BODIES := {
	&"basic": ZzPaths.rebase("res://assets/zombies/zombie_basic.glb"),
	&"chubby": ZzPaths.rebase("res://assets/zombies/zombie_chubby.glb"),
	&"arm": ZzPaths.rebase("res://assets/zombies/zombie_arm.glb"),
	&"matt": ZzPaths.rebase("res://assets/zombies/zombie_matt.glb"),
	&"lis": ZzPaths.rebase("res://assets/zombies/zombie_lis.glb"),
	&"sam": ZzPaths.rebase("res://assets/zombies/zombie_sam.glb"),
	&"shaun": ZzPaths.rebase("res://assets/zombies/zombie_shaun.glb"),
	&"worker": ZzPaths.rebase("res://assets/zombies/zombie_worker.glb"),
	&"city": ZzPaths.rebase("res://assets/zombies/zombie_city.glb"),
	&"gent": ZzPaths.rebase("res://assets/zombies/zombie_gent.glb"),
	&"cop": ZzPaths.rebase("res://assets/zombies/zombie_cop.glb"),
	&"punk": ZzPaths.rebase("res://assets/zombies/zombie_punk.glb"),
	&"convict": ZzPaths.rebase("res://assets/zombies/zombie_convict.glb"),
	&"hazmat": ZzPaths.rebase("res://assets/zombies/zombie_hazmat.glb"),
	&"walker": ZzPaths.rebase("res://assets/zombies/zombie_walker.glb"),
}

## The kit's atlas, in the three versions its bodies were painted against: they differ in a few
## swatches, and a body drawn with another's atlas wears the wrong colours there.
static var ATLASES := {
	&"basic": ZzPaths.rebase("res://assets/zombies/atlas_basic.png"),
	&"heavy": ZzPaths.rebase("res://assets/zombies/atlas_heavy.png"),
	&"people": ZzPaths.rebase("res://assets/zombies/atlas_people.png"),
	## Ours, not the kit's: the worker's gear and dirt are baked in (`art-src/zombie_worker.py`).
	&"worker": ZzPaths.rebase("res://assets/zombies/atlas_worker.png"),
	## A realistic body's baked colour (`art-src/zombie_city.py`); its tangent normal map is [constant CITY_NORMAL].
	&"city": ZzPaths.rebase("res://assets/zombies/city_albedo_0.png"),
	&"gent": ZzPaths.rebase("res://assets/zombies/gent_albedo.png"),
	&"cop": ZzPaths.rebase("res://assets/zombies/cop_albedo.png"),
	&"punk": ZzPaths.rebase("res://assets/zombies/punk_albedo.png"),
	&"convict": ZzPaths.rebase("res://assets/zombies/convict_albedo.png"),
	&"hazmat": ZzPaths.rebase("res://assets/zombies/hazmat_albedo.png"),
	&"walker": ZzPaths.rebase("res://assets/zombies/walker_albedo.png"),
}

## The city body's painted people (`art-src/zombie_city_paint.py`): skin, outfit and hair differ per texture.
const CITY_LOOKS := 6

## Shown in the scoreboard header: the CC-BY zombie bodies (README.md has the URLs).
const CREDITS := "Walking Dead zombies by LasquetiSpice, Zombie Hazmat by LxNazarov, Zombie Walk Test by OSCAR CREATIVO (all CC-BY 4.0), modified"

const CITY_NORMAL := "res://assets/zombies/city_normal.png"

## Bodies baked with a tangent normal map (the city's and the Sketchfab characters', `art-src/zombie_sketchfab.py`):
## colour, blood and dirt are in the texture, so the shader's splashes are off and only these sample a normal map.
static var NORMALS := {&"city": CITY_NORMAL, &"gent": "res://assets/zombies/gent_normal.png", &"cop": "res://assets/zombies/cop_normal.png",
	&"punk": "res://assets/zombies/punk_normal.png", &"convict": "res://assets/zombies/convict_normal.png", &"hazmat": "res://assets/zombies/hazmat_normal.png",
	&"walker": "res://assets/zombies/walker_normal.png"}

## Where the head bone sits against the body's height, for the bodies that are not the kit's big-headed
## proportions (the kit's is 1.22, [method _measure]).
const HEAD_TOP := {&"city": 1.137, &"gent": 1.077, &"cop": 1.107, &"punk": 1.124, &"convict": 1.087, &"hazmat": 1.138, &"walker": 1.136}

static var ATLAS_OF := {&"basic": &"basic", &"chubby": &"heavy", &"arm": &"heavy", &"matt": &"people",
	&"lis": &"people", &"sam": &"people", &"shaun": &"people", &"worker": &"worker", &"city": &"city",
	&"gent": &"gent", &"cop": &"cop", &"punk": &"punk", &"convict": &"convict", &"hazmat": &"hazmat", &"walker": &"walker",}

## Bodies that carry no clips of their own and are driven by another's (same rig, same bone names).
static var CLIPS_FROM := {&"matt": &"basic", &"lis": &"basic", &"sam": &"basic", &"shaun": &"basic"}

## The atlas colours each body wears, by role, measured from the kit (`tools/build_zombie_models.py`
## run with a probe: the colour under each face, by the bone that face follows). The shader swaps
## these for the look's colours.
static var WEARS := {
	&"basic": {"skin": ["769751"], "bottom": ["3f5363"], "belt": ["664531"]},
	&"chubby": {"skin": ["5f6397"], "bottom": ["63503f"]},
	&"arm": {"skin": ["977525"], "bottom": ["3f5363"]},
	&"matt": {"skin": ["7c4e26"], "top": ["af6c1c"], "bottom": ["4e694b"]},
	&"lis": {"skin": ["c09264"], "top": ["bd8e30"], "bottom": ["466469"], "hair": ["225385"]},
	&"sam": {"skin": ["7c4e26"], "top": ["504c43"], "bottom": ["2a2927"], "hat": ["ac741d"]},
	&"shaun": {"skin": ["c09264"], "top": ["5f4009"], "bottom": ["466469"]},
	&"worker": {},  # painted in the atlas: nothing to swap
	&"city": {},  # baked likewise
	&"gent": {},
	&"cop": {},
	&"punk": {},
	&"convict": {},
	&"hazmat": {},
	&"walker": {},
}

## The commons' bodies, in variant order: the realistic ones only; the kit's cartoon bodies stay for other roles.
const COMMON_BODIES: Array[StringName] = [&"city", &"gent", &"cop", &"punk", &"convict", &"hazmat", &"walker"]

## Dead skin: grey-greens, ash, a bruised blue, jaundice, rot.
const SKINS: Array[String] = ["7d8f6a", "8f9a84", "8c98a0", "a39f6c", "66734f", "8a7a86", "9aa58a", "75806e"]

## Clothes: top, bottom. Faded, filthy, and nothing bright, so a special's colour is still news.
const CLOTHES: Array = [
	["6b4a3a", "3c4250"], ["4d5a6b", "2f3238"], ["7a6f55", "43483a"], ["5b2e2e", "3a3f4a"],
	["8a8a80", "4a4036"], ["3e5546", "5a5040"], ["6e5a7a", "36383c"], ["8f7a4e", "3d4a5a"],
	["a3a39a", "2c2e33"], ["455066", "6b5e48"], ["704c2a", "2f3a30"], ["5a5f63", "57442f"],
]

## Per kind: the body, how tall (m), how wide against that, its colours, which bones are reshaped
## (bone -> scale), how hunched, its clips where they differ, and what it wears (see [method _wear]).
static var LOOKS := {
	&"common": {"body": &"", "height": 1.75, "girth": 1.0, "hunch": 0.1},
}

## Which clip an animation state plays, and how fast.
const GAIT_SHAMBLE := &"shamble"
const GAIT_RUN := &"run"
## A look's `gait` key overrides these: below `shamble_below` m/s the body shambles (the walk clip
## at its real speed, stiff and dragging), from `run_from` it runs; between, it keeps what it did.
const GAIT := {"shamble_below": 2.7, "run_from": 3.1}
## The shamble's numbers, radians unless said; a look's `shamble` key overrides any (stoop, head, arms/hang,
## swing, drag, trail, sway/hip, cadence, lurch).
## The anims played on both feet, whose ankles [method _ground_feet] keeps out of the floor.
const STANDING_ANIMS: Array[int] = [ZzZombieBody.Anim.IDLE, ZzZombieBody.Anim.WALK, ZzZombieBody.Anim.RUN,
	ZzZombieBody.Anim.ATTACK, ZzZombieBody.Anim.STAGGER, ZzZombieBody.Anim.VOMIT, ZzZombieBody.Anim.SPIT,
	ZzZombieBody.Anim.CHARGE, ZzZombieBody.Anim.CARRY, ZzZombieBody.Anim.THROW, ZzZombieBody.Anim.CRY,
	ZzZombieBody.Anim.RAGE, ZzZombieBody.Anim.SHAMBLE, ZzZombieBody.Anim.SCREAM, ZzZombieBody.Anim.GRAB,
	ZzZombieBody.Anim.BLOCK, ZzZombieBody.Anim.CHARGE_UP, ZzZombieBody.Anim.ZAP]

const SHAMBLE := {"stoop": 0.2, "head": 0.3, "arms": -0.4, "hang": -1.2, "swing": 0.4, "drag": 0.15,
	"trail": 0.5, "sway": 0.14, "hip": 0.12, "cadence": 1.0, "lurch": 0.3}

const CLIPS := {
	ZzZombieBody.Anim.IDLE: [&"idle", 1.0],
	ZzZombieBody.Anim.WALK: [&"walk", 1.0],
	ZzZombieBody.Anim.SHAMBLE: [&"walk", 0.7],
	ZzZombieBody.Anim.RUN: [&"run_arms", 1.0],
	ZzZombieBody.Anim.ATTACK: [&"attack", 1.25],
	ZzZombieBody.Anim.STAGGER: [&"hit", 0.9],
	ZzZombieBody.Anim.SIT: [&"crawl", 0.0],
	ZzZombieBody.Anim.FEED: [&"crawl", 0.25],
	ZzZombieBody.Anim.CROUCH: [&"crawl", 1.2],
	ZzZombieBody.Anim.LEAP: [&"jump_idle", 1.0],
	ZzZombieBody.Anim.PIN: [&"attack", 2.0],
	ZzZombieBody.Anim.VOMIT: [&"attack_idle", 1.3],
	ZzZombieBody.Anim.SPIT: [&"attack", 1.0],
	ZzZombieBody.Anim.CHARGE: [&"run", 1.5],
	ZzZombieBody.Anim.CARRY: [&"run", 1.3],
	ZzZombieBody.Anim.THROW: [&"attack_idle", 0.8],
	ZzZombieBody.Anim.CRY: [&"crawl", 0.0],
	ZzZombieBody.Anim.RAGE: [&"attack_idle", 1.0],
	ZzZombieBody.Anim.TONGUE: [&"idle", 0.6],
	ZzZombieBody.Anim.DEAD: [&"death", 1.0],
	ZzZombieBody.Anim.CRAWL: [&"crawl", 1.0],
	ZzZombieBody.Anim.SCREAM: [&"attack_idle", 0.6],
	ZzZombieBody.Anim.GRAB: [&"crawl", 2.2],
	ZzZombieBody.Anim.BLOCK: [&"walk", 0.8],
	ZzZombieBody.Anim.STRIKE_DOWN: [&"attack", 1.25],
}

## A swing's length in seconds (the brain's windup plus recover) and the fraction of it at which the
## blow lands, so the overlay's strike frame is the brain's damage frame.
const SWING_PERIOD := 0.87
const HIT_AT := 0.37


## Clips that loop; the rest play once and hold their last frame.
const LOOPING: Array[StringName] = [&"idle", &"walk", &"run", &"run_arms", &"crawl", &"attack_idle", &"jump_idle", &"attack_run", &"ual_zombie_idle", &"ual_zombie_walk", &"ual_sprint", &"ual_jog", &"ual_crouch_walk"]

## Real clips (Universal Animation Library, CC0, baked by gs-player-char) a body plays in place
## of the made one when they are in the library; absent, the made clip plays as before.
const UAL_FOR := {&"idle": &"ual_zombie_idle", &"walk": &"ual_zombie_walk", &"run_arms": &"ual_sprint",
	&"attack": &"ual_zombie_scratch", &"hit": &"ual_hit_chest"}
## Under this ground speed (m/s) a run is the jog; the clips' own ground speeds, for the playback rate.
const JOG_BELOW := 4.2
const JOG_NATURAL := 3.6
const CROUCH_NATURAL := 1.4
## How many times a clip's leg and head keys are averaged with their neighbours.
const SMOOTH_PASSES := 2
const ZzClipSmooth := preload("zz_clip_smooth.gd")
const UAL_LIBRARY := "res://addons/gs_player_char/people/people_ual.res"
const UAL_FROM := "res://addons/gs_player_char/people/people_matt.glb"

const ZzZombieShader := preload("zz_zombie_shader.gd")

## The client's blood (game/zz_blood.gd): a limb cut off paints the surfaces it was thrown at. Null on a server.
var blood: GSFxBlood = null
var kind: StringName = &""
var variant: int = -1

## The body this look was built on, for a suite to read.
var body_id: StringName = &""

var _model: Node3D = null
var _anim: AnimationPlayer = null
var _skeleton: Skeleton3D = null
var _legs_gone := 0
var _trail_from := Vector3.INF
var _mesh: MeshInstance3D = null
var _bones: Dictionary = {}
var _shape_bones: Dictionary = {}
var _dead_bones: Dictionary = {}
var _clip: StringName = &""
var _look: Dictionary = {}
var _material: ShaderMaterial = null
var _fade := 1.0
static var _fade_shader: Shader = null
var _fire: CPUParticles3D = null
var _eyes: OmniLight3D = null
var _drip: CPUParticles3D = null
var _last_at: Vector3 = Vector3.INF
var _last_y: float = 0.0
var _speed: float = 0.0
var _gait: StringName = GAIT_SHAMBLE
var _shamble: float = 0.0
var _limbs: Dictionary = {}
var _climb: float = 0.0
## The body's ground velocity, smoothed like [member _speed], and the rate the clip last played at.
var _velocity := Vector3.ZERO
var _rate := 1.0
var _want_clip: StringName = &"idle"
var _want_rate := 1.0
## Speed below which a body counts as at rest, so a start from it is not eased in.
const START_SPEED := 0.15
## A swinging foot's height, and the share of its swing it spends rising and settling before and after it moves forward.
const LIFT := 0.2
const SETTLE := 0.25
## Gait cycles walked, from the ground covered ([method ZzZombieView.step_length]); the shamble's feet follow it.
var _stride_phase := 0.0
## How much the planted feet hold the legs: whole while the body shambles, fading with [member _shamble] after.
var _legs_held := 0.0
## Where each foot of a body standing still is held on the floor ([method _ground_feet]), world space; INF where free.
var _hold: Array[Vector3] = []
## A foot this near the floor in the clip is planted, and held.
const HOLD_HEIGHT := 0.05
## Each foot planted on the floor through the shamble ([method _plant_feet]).
var _plant := GSFootPlant.new()
## Per side: [upper, lower, ankle in the lower bone's frame, rest ankle, leg length], skeleton space.
var _legs: Array = []
var _dead_for: float = -1.0
var _owed: float = 0.0
var _frame: int = 0
var _flinch: float = 0.0
var _flinch_side: float = 1.0
## How far through its loop the clip was when a hit clip took over (see _play).
var _resume_phase := 0.0
## Where the flinch's shot landed ([constant ZzZombieLimbs.HIT_CHEST] and kin): 3 an arm, 4 a leg buckles the knee.
var _flinch_region: int = 2
var _hunch: float = 0.0
## Seconds since the attack state began, and where in the swing that puts it (0 to 1).
var _strike_t: float = 0.0
var _strike_phase: float = 0.0
## How far into the kneeling ground strike the body is, 0 standing to 1 knelt: the pose eases in instead of snapping.
var _kneel: float = 1.0
var _scale: float = 1.0

## A death being drawn: the reaction's id, which way the hit pushed, how hard, and the seed.
var _death: Dictionary = {}
var _death_from: Transform3D = Transform3D.IDENTITY

static var _scenes: Dictionary = {}
static var _libraries: Dictionary = {}
## Per clip, per bone name: its position track ([method pelvis_track]).
static var _pelvis_tracks: Dictionary = {}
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
	var look: Dictionary = (LOOKS.get(aliases.get(p_kind, p_kind), LOOKS[&"common"]) as Dictionary).duplicate()

	if look["body"] != &"":
		return look

	var v := p_variant & 0xFFFF
	look["body"] = COMMON_BODIES[v % COMMON_BODIES.size()]
	look["skin"] = SKINS[(v >> 3) % SKINS.size()]
	var clothes: Array = CLOTHES[(v >> 6) % CLOTHES.size()]
	look["top"] = clothes[0]
	look["bottom"] = clothes[1]
	look["belt"] = clothes[1]
	look["hair"] = ["1e1a16", "4a3626", "6e5a3e", "2a2a2a"][(v >> 10) & 3]
	look["height"] = float(look["height"]) * lerpf(0.9, 1.07, float((v >> 12) & 15) / 15.0)
	look["girth"] = lerpf(0.92, 1.12, float((v >> 4) & 3) / 3.0)
	look["blood"] = lerpf(0.5, 0.72, float((v >> 2) & 7) / 7.0)
	look["dirt"] = lerpf(0.3, 0.8, float((v >> 9) & 7) / 7.0)

	if NORMALS.has(look["body"]):
		# Colour, blood and dirt are painted in the texture; the shader's splashes would land on the baked ones.
		if look["body"] == &"city":
			look["tex"] = (v >> 3) % CITY_LOOKS

		look["blood"] = 2.0
		look["dirt"] = 0.0

	return look


## The pose scale each bone needs for [param shapes], a look's `bones`: bone name -> drawn size (a number, or a Vector3 in the bone's axes). A name ending in `*` sizes the bone and everything below it.
## Sizes are the bone's own, not inherited: each is divided by its parent's, since a pose scale carries down
## to every child and a long neck would give a giant head.
static func shape_scales(skeleton: Skeleton3D, shapes: Dictionary) -> Dictionary:
	var out := {}

	if skeleton == null or shapes.is_empty():
		return out

	var wanted := {}

	for key: String in shapes:
		var value: Variant = shapes[key]
		var size: Vector3 = value if value is Vector3 else Vector3.ONE * float(value)
		var whole := key.ends_with("*")
		var index := skeleton.find_bone(key.trim_suffix("*"))

		if index < 0:
			continue

		wanted[index] = size

		if whole:
			for child in _descendants(skeleton, index):
				wanted[child] = size

	for i in skeleton.get_bone_count():
		var own: Vector3 = wanted.get(i, Vector3.ONE)
		var parent := skeleton.get_bone_parent(i)
		var above: Vector3 = wanted.get(parent, Vector3.ONE) if parent >= 0 else Vector3.ONE
		var pose := own / above

		if not pose.is_equal_approx(Vector3.ONE):
			out[i] = pose

	return out


static func _descendants(skeleton: Skeleton3D, index: int) -> PackedInt32Array:
	var out := PackedInt32Array()

	for child in skeleton.get_bone_children(index):
		out.append(child)
		out.append_array(_descendants(skeleton, child))

	return out


## How many distinct commons [method look_for] can give, before height: bodies x skins x clothes.
static func common_variety() -> int:
	return COMMON_BODIES.size() * SKINS.size() * CLOTHES.size()


static func _scene(path: String) -> PackedScene:
	if path == "":
		return null

	if not _scenes.has(path):
		# Imported or not: a pull that brought new zombies and no editor run left them all capsules.
		_scenes[path] = GSHumanoidFigure.load_model(path)

	return _scenes[path]


## The clips of [param id]'s body, shared by every zombie drawn with them, with the loop modes set.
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
static func _library_for(id: StringName, skeleton: Skeleton3D) -> AnimationLibrary:
	if not CLIPS_FROM.has(id):
		return _library(id)

	var key := StringName("%s<-%s" % [id, CLIPS_FROM[id]])

	if not _libraries.has(key):
		_libraries[key] = GSHumanoidClips.retarget(_library(CLIPS_FROM[id]), _rests(CLIPS_FROM[id]), skeleton)

	return _libraries[key]


## [param library] plus the real clips, carried from the people kit's rest onto [param skeleton]'s
## once per body; [param library] unchanged when the file or the kit is missing.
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
				_soften(clip, animation)
				var _added := merged.add_animation(clip, animation)
		_libraries[key] = merged

	return _libraries[key]


## The pelvis bone of the zombie_basic rig is imported as "Body_2" (the mesh node is already "Body"), while the
## library's clips and the kit's rests call it "Body": without the rename every pelvis track (the whole fall of
## a death, the bob of a walk) matches no bone and is dropped.
const PELVIS := &"Body"
const PELVIS_IMPORTED := &"Body_2"


## [param library] with its pelvis tracks pointed at [param skeleton]'s pelvis bone, a copy; unchanged when the
## skeleton names it "Body" already.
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
static func _rests_with_pelvis(from: Dictionary, skeleton: Skeleton3D) -> Dictionary:
	if skeleton.find_bone(PELVIS) >= 0 or skeleton.find_bone(PELVIS_IMPORTED) < 0 or not from.has(PELVIS):
		return from

	var out := from.duplicate()
	out[PELVIS_IMPORTED] = from[PELVIS]
	return out


## The legs' and head's swing of [param animation] with its kinks taken out (see [ZzClipSmooth]); a fall or a launch is left as it is.
static func _soften(clip: StringName, animation: Animation) -> void:
	var name := String(clip)

	if not (name.contains("death") or name.contains("knockback") or name.contains("die")):
		ZzClipSmooth.smooth(animation, SMOOTH_PASSES)


## A flinch is played where the body stands: its leg tracks are dropped so the legs keep the idle stance.
static func _hold_legs(animation: Animation) -> void:
	for t in range(animation.get_track_count() - 1, -1, -1):
		var bone := String(animation.track_get_path(t).get_concatenated_subnames())

		if bone.begins_with("UpperLeg") or bone.begins_with("LowerLeg") or bone.begins_with("Foot") or bone.begins_with("Toes"):
			animation.remove_track(t)


## The rest pose of [param id]'s skeleton, bone name -> local rest transform.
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
	var wears: Dictionary = WEARS.get(look["body"], {})
	# vec4, not vec3: a vec3 array's elements are padded to four floats on the GPU, and a
	# PackedVector3Array set into one is read skewed.
	var from := PackedVector4Array()
	var to := PackedVector4Array()
	var from_lin := PackedVector4Array()
	var to_lin := PackedVector4Array()

	for role: String in ["skin", "top", "bottom", "belt", "hair", "hat"]:
		if not look.has(role) or not wears.has(role):
			continue

		for hex: String in wears[role]:
			if from.size() >= ZzZombieShader.SWAPS:
				break
			from.append(_raw(hex))
			to.append(_raw(str(look[role])))
			from_lin.append(_lin(hex))
			to_lin.append(_lin(str(look[role])))

	var glow := Color(str(look.get("glow", "000000")))
	var mark := Color(str(look.get("mark", "000000"))).srgb_to_linear() if detail else Color.BLACK
	var vein := Color(str(look.get("vein", "000000"))).srgb_to_linear() if detail else Color.BLACK
	var key := "%s%s|%s|%s|%.2f|%.2f|%s|%s|%s" % [look["body"], look.get("tex", ""), from, to, float(look.get("blood", 0.6)), float(look.get("dirt", 0.5)), glow.to_html(), mark.to_html(), vein.to_html()]

	if _materials.has(key):
		return _materials[key]

	var normal_tex: bool = NORMALS.has(look["body"])

	_ensure_shaders(normal_tex)

	var atlas_id := _load_atlas(look)

	var material := ShaderMaterial.new()
	material.shader = _shader_normal if normal_tex else _shader
	material.set_shader_parameter(&"atlas", _atlases[atlas_id])

	if normal_tex:
		var normal_id := StringName("%s_normal" % look["body"])

		if not _atlases.has(normal_id):
			_atlases[normal_id] = GSHumanoidFigure.load_texture(ZzPaths.rebase(NORMALS[look["body"]]))

		material.set_shader_parameter(&"normal_tex", _atlases[normal_id])

	while from.size() < ZzZombieShader.SWAPS:
		from.append(Vector4(-9.0, -9.0, -9.0, 0.0))
		to.append(Vector4.ZERO)
		from_lin.append(Vector4(-9.0, -9.0, -9.0, 0.0))
		to_lin.append(Vector4.ZERO)

	material.set_shader_parameter(&"from_colour", from)
	material.set_shader_parameter(&"to_colour", to)
	material.set_shader_parameter(&"from_linear", from_lin)
	material.set_shader_parameter(&"to_linear", to_lin)
	material.set_shader_parameter(&"swaps", ZzZombieShader.SWAPS)
	material.set_shader_parameter(&"blood_cut", float(look.get("blood", 0.6)))
	material.set_shader_parameter(&"dirt", float(look.get("dirt", 0.5)))
	var g := glow.srgb_to_linear()
	material.set_shader_parameter(&"glow", Vector3(g.r, g.g, g.b) * ZzZombieShader.GLOW_BODY)
	material.set_shader_parameter(&"lift", ZzZombieShader.BODY_LIFT)
	material.set_shader_parameter(&"mark_colour", Color(mark.r, mark.g, mark.b))
	material.set_shader_parameter(&"mark_amount", 0.95 if mark != Color.BLACK else 0.0)
	material.set_shader_parameter(&"vein_colour", Color(vein.r, vein.g, vein.b))
	material.set_shader_parameter(&"vein_amount", 0.6 if vein != Color.BLACK else 0.0)
	_materials[key] = material
	return material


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
	if skeleton == null:
		return 1.75

	var chain := Transform3D.IDENTITY
	var node: Node = skeleton

	while node != null and node != model:
		if node is Node3D:
			chain = (node as Node3D).transform * chain
		node = node.get_parent()

	var low := INF
	var high := -INF

	for i in skeleton.get_bone_count():
		var at := (chain * skeleton.get_bone_global_rest(i)).origin
		low = minf(low, at.y)
		high = maxf(high, at.y)

	var head := skeleton.find_bone("Head")
	# The head bone is at the base of the skull; this kit's heads are big, about a third more.
	var top := high

	if head >= 0:
		top = (chain * skeleton.get_bone_global_rest(head)).origin.y * head_top

	return maxf(top, high) - minf(low, 0.0)


## The bone origins of [param p_kind]'s body in the body's own space as drawn (turned, scaled to
## its height and girth), filed under the returned key in [method GSNpcLimbs.rest_points]: the
## server draws nothing, and its limb regions must still sit where a client sees the limbs.
static func limb_rest(p_kind: StringName, p_variant: int) -> String:
	var look := look_for(p_kind, p_variant)
	var scene := _scene(BODIES.get(look["body"], ""))

	if scene == null:
		return ""

	var key := "zz-rest:%s:%.3f:%.3f" % [look["body"], float(look["height"]), float(look["girth"])]
	var filed := GSNpcLimbs.rest_points(key)

	if not filed.is_empty():
		return key

	var root := scene.instantiate() as Node3D
	var found := root.find_children("*", "Skeleton3D", true, false)

	if not found.is_empty():
		var skeleton := found[0] as Skeleton3D
		var chain := Transform3D.IDENTITY
		var node: Node = skeleton

		while node != null and node != root:
			if node is Node3D:
				chain = (node as Node3D).transform * chain
			node = node.get_parent()

		var fit := float(look["height"]) / maxf(_measure(skeleton, root, float(HEAD_TOP.get(look["body"], 1.22))), 0.01)
		var girth := float(look["girth"])
		var drawn := Basis(Vector3.UP, PI).scaled(Vector3(fit * girth, fit, fit * girth))

		for i in skeleton.get_bone_count():
			var bone := skeleton.get_bone_name(i)
			filed[StringName(bone)] = drawn * (chain * skeleton.get_bone_global_rest(i)).origin

			if skeleton.get_bone_parent(i) >= 0:
				filed["@" + bone] = StringName(skeleton.get_bone_name(skeleton.get_bone_parent(i)))

	root.free()
	GSNpcLimbs.store_rest_points(key, filed)
	return key
