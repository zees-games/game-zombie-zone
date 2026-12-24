extends RefCounted

## What tools/visual_qa.gd captures, per weapon, the survivor, each skin and each infected kind: the capture run and its
## --list (the scene matrix gate's input, tools/scene_matrix.preset.json) read the same lists, so they cannot drift.

const ZzWeapons := preload("../game/zz_weapons.gd")
const ZzPacks := preload("../game/zz_packs.gd")
const ZzAvatars := preload("../game/zz_avatars.gd")

## shove: the bash every weapon has (zz_client's _shoving, 0.1 s like the key); carry: a walk into a sprint, for the outside
## views' carry strip.
const WEAPON_CLIPS: PackedStringArray = ["idle", "draw", "sprint", "ads", "fire", "reload", "inspect", "shove", "carry"]
## A clip that needs a magazine or a sight: melee and thrown weapons have neither.
const NEEDS_GUN: PackedStringArray = ["ads", "reload"]
const NO_GUN_TIERS: Array[StringName] = [&"melee", &"thrown"]
const AVATAR_KEYS := {"walk": [&"gs_fps_forward"], "strafe": [&"gs_fps_left"], "run": [&"gs_fps_forward", &"gs_fps_sprint"],
	"crouch": [&"gs_fps_crouch"], "jump": [&"gs_fps_jump"]}
## The survivor's states past locomotion: downed (the game's own _go_down, crawling forward, revived after) and a medkit heal.
const AVATAR_STATES: PackedStringArray = ["downed", "heal"]
## Each skin (ZzAvatars.SKINS, one mesh with six atlases) is filmed standing and walking.
const SKIN_CLIPS: PackedStringArray = ["idle", "walk"]
## Every kind's clips: the Anims zz_zombie_brain*.gd sets for all of them (DEAD is the die clip), plus walk, and flinch and
## die as events. KIND_CLIPS adds the Anims each kind's own brain sets (addons/zz_mutants/brains/<kind>.gd,
## npcs/zz_common_brain.gd); the preset reads the same brains, so a new Anim in a brain fails the gate until it is here.
const ZOMBIE_CLIPS: PackedStringArray = ["idle", "walk", "run", "attack", "stagger", "strike_down", "flinch", "die"]
const KIND_CLIPS := {
	&"common": ["feed", "leap", "rage", "shamble", "sit"], &"bloater": ["vomit"], &"brute": ["throw"],
	&"crawler": ["crawl", "grab"], &"leaper": ["crouch", "leap", "pin"], &"mutant": ["charge_up", "dive", "fly", "slam", "zap"],
	&"oil_monster": ["eat", "spit"], &"ram": ["carry", "charge", "pin", "rage"], &"rider": ["crouch", "leap", "pin"],
	&"riot": ["block"], &"screamer": ["scream"], &"sleeper": ["cry", "rage"], &"spitter": ["spit"], &"strangler": ["tongue"]}
const ZOMBIE_KINDS: Array[StringName] = [&"common", &"leaper", &"strangler", &"bloater", &"ram", &"spitter", &"rider", &"brute",
	&"sleeper", &"screamer", &"crawler", &"riot", &"mutant", &"oil_monster"]
## The zombie body's Anim an infected clip plays where it is not the clip's own name upper-cased (npcs/zz_zombie_body.gd):
## flinch and die are events over an idle.
const ZOMBIE_ANIM := {"flinch": "IDLE", "die": "IDLE"}


## [param clips] cut to --clips when it is given (it is shared: a weapon, the survivor and the infected take only their own).
static func wanted(clips: PackedStringArray, anims: PackedStringArray) -> PackedStringArray:
	if anims.is_empty():
		return clips
	var out: PackedStringArray = []
	for clip in clips:
		if anims.has(clip):
			out.append(clip)
	return out


## --only's weapons; all: the ones the game offers, so the packs are scanned first as zz_game does.
## gs-game's shot tool passes --out=DIR and --fps=N, a hand run "--out DIR": both count, or the frames miss the sheets.
static func split_args(raw: PackedStringArray) -> PackedStringArray:
	var out: PackedStringArray = []
	for arg in raw:
		out.append_array(arg.split("=", true, 1))
	return out


static func weapon_ids(only: String) -> Array[StringName]:
	var ids: Array[StringName] = []
	if only.begins_with("all:"):
		# "all:2/4": the second of four equal slices of every weapon, so a full pass fits several captures.
		var part := only.substr(4).split("/")
		var all := weapon_ids("all")
		var n := maxi(int(part[1]) if part.size() > 1 else 1, 1)
		var k := clampi(int(part[0]) - 1, 0, n - 1)
		for i in all.size():
			if i % n == k:
				ids.append(all[i])
	elif only == "all":
		# A pack's weapons count even while `weapons.legacy` hides them from the pools (the medieval pack is on by default).
		for def in ZzWeapons.all_defs():
			if ZzWeapons.offered(def.id) or ZzPacks.pack_of.has(String(def.id)):
				ids.append(def.id)
	elif only != "none":
		for id in only.split(",", false):
			ids.append(StringName(id))
	return ids


## A melee or thrown weapon has no sight and no magazine: no ads, no reload. A gun with no magazine (the bow draws each
## arrow as it shoots) never reloads either, so filming one would report a defect that cannot be played.
static func weapon_clips(id: StringName, anims: PackedStringArray) -> PackedStringArray:
	var gun := not (ZzWeapons.tier_of(id) in NO_GUN_TIERS)
	var def := ZzWeapons.def_of(id)
	var loads := def != null and def.uses_magazine()
	var out: PackedStringArray = []
	for clip in wanted(WEAPON_CLIPS, anims):
		if (gun or not clip in NEEDS_GUN) and (loads or clip != "reload"):
			out.append(clip)
	return out


static func avatar_clips(anims: PackedStringArray) -> PackedStringArray:
	var all: PackedStringArray = []
	for clip: String in AVATAR_KEYS:
		all.append(clip)
	all.append_array(AVATAR_STATES)
	return wanted(all, anims)


static func zombie_clips(kind: StringName, anims: PackedStringArray) -> PackedStringArray:
	var all := ZOMBIE_CLIPS.duplicate()
	for clip: String in KIND_CLIPS.get(kind, []):
		all.append(clip)
	return wanted(all, anims)


## The monsters the installed packs add (zz_historical_monsters by default), each drawn as the game's body it names: the
## packs are scanned first, as zz_game does. They play the clips every body has (ZOMBIE_CLIPS), not a kind's own.
static func pack_monster_ids() -> Array[StringName]:
	var _packs := ZzPacks.scan()
	var ids: Array[StringName] = []
	for m in ZzPacks.monsters:
		ids.append(m.id)
	return ids


static func zombie_anim(clip: String) -> String:
	return String(ZOMBIE_ANIM.get(clip, clip.to_upper()))


## One VISUALQA_PLAN line per (item, clip) a full run captures (GSGameVisualQaCapture.plan_lines).
static func print_plan(only: String, anims: PackedStringArray) -> void:
	var _packs := ZzPacks.scan()
	ZzWeapons.use_packs()
	var pairs: Array[PackedStringArray] = []
	for id in weapon_ids(only):
		for clip in weapon_clips(id, anims):
			pairs.append(PackedStringArray([String(id), clip]))
	for clip in avatar_clips(anims):
		pairs.append(PackedStringArray(["avatar", clip]))
	for skin in ZzAvatars.SKINS:
		for clip in wanted(SKIN_CLIPS, anims):
			pairs.append(PackedStringArray([String(skin), clip]))
	for kind in ZOMBIE_KINDS:
		for clip in zombie_clips(kind, anims):
			pairs.append(PackedStringArray(["zombie_%s" % kind, clip]))
	for id in pack_monster_ids():
		for clip in wanted(ZOMBIE_CLIPS, anims):
			pairs.append(PackedStringArray(["zombie_%s" % id, clip]))
	for line in GSGameVisualQaCapture.plan_lines("tools/visual_qa.gd", pairs):
		print(line)
