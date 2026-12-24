extends Node3D

## The zombie view's data: bodies, atlases, what they wear, clips and timings. The layer under zz_zombie_view_base.gd.

const ZzPaths := preload("../game/zz_paths.gd")
const ZzZombieBody := preload("zz_zombie_body.gd")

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
const LOOPING: Array[StringName] = [&"idle", &"walk", &"run", &"run_arms", &"crawl", &"attack_idle", &"jump_idle", &"attack_run", &"attack_idle_stand", &"ual_idle", &"ual_zombie_idle", &"ual_zombie_walk", &"ual_sprint", &"ual_jog", &"ual_crouch_walk"]

## Real clips (Universal Animation Library, CC0, baked by gs-player-char) a body plays in place
## of the made one when they are in the library; absent, the made clip plays as before.
const UAL_FOR := {&"idle": &"ual_zombie_idle", &"walk": &"ual_zombie_walk", &"run_arms": &"ual_sprint",
	&"attack": &"ual_zombie_scratch", &"hit": &"ual_hit_chest"}
## The made swings on standing legs (their own leg keys squat as if on a chair), by the clip each replaces.
const STAND_FOR := {&"attack": &"attack_stand", &"attack_idle": &"attack_idle_stand"}
## Real clips whose own legs are bent (Zombie_Idle: knees at 118 degrees at the source; Idle: a brute's at 157, a spitter's at 149), so a zombie that stopped
## stayed crouched for as long as it stood: they keep their upper body and stand on the rest legs, as the swings do.
## `ual_idle` is what the long-handed mutants stand on, and its knees are bent too.
const STAND_UPRIGHT: Array[StringName] = [&"ual_zombie_idle", &"ual_idle"]
const LOWER_BODY: Array[String] = ["UpperLeg", "LowerLeg", "Foot", "Toes", "Body"]
## Under this ground speed (m/s for a 1.75 m body, more for a taller one) a run is the jog; the clips' own ground speeds, for the playback rate.
const JOG_BELOW := 4.2
const JOG_NATURAL := 3.6
## A jogging body keeps the jog up to this many times JOG_BELOW, so one at the edge does not flicker between two clips.
const JOG_KEEP := 1.1
const CROUCH_NATURAL := 1.4
## How many times a clip's leg and head keys are averaged with their neighbours.
const SMOOTH_PASSES := 2
