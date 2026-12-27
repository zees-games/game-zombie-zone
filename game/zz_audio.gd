extends GSGameAudio

const ZzPlayer := preload("zz_player.gd")
const ZzPaths := preload("zz_paths.gd")
const ZzCues := preload("zz_cues.gd")
const ZzBodyCues := preload("zz_body_cues.gd")
const ZzShotSoundScript := preload("zz_shot_sound.gd")
const ZzWeaponSounds := preload("zz_weapon_sounds.gd")
const ZzNpcProfiles := preload("zz_npc_profiles.gd")

## Recorded stand-ins for gs-props' toy sounds: the `sounds/toys/` files and gs-audio's stock recordings.
const TOY_STOCK := "res://addons/gs_audio/stock/"
const TOY_FILES := {
	GSPropBodySounds.BOUNCE: ["toys/bounce_1", "toys/bounce_2"],
	GSPropBodySounds.RUBBER: ["toys/rubber_1", "toys/rubber_2"],
	GSPropBodySounds.HORN: ["toys/horn_1"],
	GSPropBodySounds.BELL: ["toys/bell_1", "toys/bell_2"],
	GSPropBodySounds.BOING: ["toys/boing_1", "toys/boing_2"],
	GSPropBodySounds.THUMP: ["weapons/impact_0", "weapons/impact_1"],
	GSPropBodySounds.KNOCK: ["weapons/impact_wood_0", "weapons/impact_wood_1"],
	GSPropBodySounds.WOOD: ["weapons/impact_wood_2", "weapons/impact_wood_3"],
	GSPropBodySounds.METAL: ["weapons/impact_metal_0", "weapons/impact_metal_1"],
	GSPropBodySounds.PIN: ["weapons/pin_pull_0", "weapons/pin_pull_1"],
	GSPropBodySounds.CLICK: ["weapons/dry_light_0", "weapons/dry_light_1"],
	GSPropBodySounds.PUNCH: ["weapons/melee_flesh_3", "weapons/melee_flesh_4"],
	GSPropBodySounds.WATER: ["water/footstep_water_0", "water/footstep_water_1"],
}

## What this game makes a noise about, and the noise, on the client.
##
## [b]In a horror game the sounds are half the fear.[/b] A crowd is heard before it is seen: idle
## commons moan where they stand, a common that spots you screams and the ones round it scream
## back, a mob arriving is a rising wall of it with music under it. Each special has a voice of
## its own a player learns to dread — the leaper's screech before the jump, the strangler's
## cough, the sleeper's crying, which gets louder the closer you are — and the brute has its own
## music, because the moment it appears is the moment the fight changes.
##
## [b]Recordings where there are recordings, stand-ins where there are not.[/b] The zombies'
## voices, the explosions, the slime, the punches and the music are CC0 files in `sounds/`
## (see its CREDITS.md); the interface and the guns are gs-audio's synthesised stand-ins until
## somebody drops a file at the path. [GSAudioSinkGodot] consults the file before the stand-in.
##
## [b]Never on a server, and never deciding anything.[/b]

static var SOUND_DIR := ZzPaths.rebase("res://sounds")

# Flat, to this player.
const MAP_START := &"map_start"
const HORDE := &"horde"
const OBJECTIVE := &"objective"
const YOU_ARE_DOWN := &"you_are_down"
const YOU_ARE_UP := &"you_are_up"
const YOU_ARE_DEAD := &"you_are_dead"
const MAP_WON := &"map_won"
const MAP_LOST := &"map_lost"
const BOX_OPEN := &"box_open"
const PICKUP := &"pickup"
const HEALED := &"healed"
const DEFIB_CHARGE := &"defib_charge"
const DEFIB_ZAP := &"defib_zap"
const VOICE_DUCK_SECONDS := 1.6
const DEFIB_DUCK_SECONDS := 1.2
## Seconds the brute stem takes to fade fully in or out.
const BRUTE_FADE_SECONDS := 3.0
const UI_CLICK := &"ui_click"
const UI_DENY := &"ui_deny"
const HURT := &"hurt"

# Placed in the world.
const MOAN := &"moan"
const SCREAM := &"scream"
const CLAW := &"claw"
const ZOMBIE_DIE := &"zombie_die"
const LEAPER := &"leaper"
const STRANGLER := &"strangler"
const BLOATER := &"bloater"
const RAM := &"ram"
const SPITTER := &"spitter"
const RIDER := &"rider"
const BRUTE := &"brute"
const SLEEPER := &"sleeper"
const SCREAMER := &"screamer"
const CRAWLER := &"crawler"
const RIOT := &"riot"
const EXPLOSION := &"explosion"
const SPLAT := &"splat"
const ROCK := &"rock"
const WOOSH := &"woosh"
const CALL_MEDIC := &"call_medic"
const CALL_HELP := &"call_help"
const WEAPON_SHOT := &"weapon_shot"
const WEAPON_SWING := &"weapon_swing"
const WEAPON_LAUNCH := &"weapon_launch"
const WEAPON_BEAM := &"weapon_beam"
const WEAPON_THROW := &"weapon_throw"

# The recorded sets (sounds/real, CREDITS.md there): a variant count per event, from tools/build_real_sounds.py.
const REAL_COUNTS := {
	&"moan": 16, &"rage": 13, &"claw": 8, &"die": 7, &"hurt": 6, &"leaper": 5, &"strangler": 5, &"bloater": 4,
	&"ram": 5, &"spitter": 7, &"rider": 6, &"brute": 4, &"screamer": 4, &"crawler": 5, &"riot": 5, &"mutant": 8,
	&"mutant_zap": 4, &"mutant_grab": 4, &"mutant_throw": 3, &"mutant_jet": 3, &"gore_bone": 10, &"gore_rip": 1,
	&"gore_splat": 2, &"horde": 4, &"bite": 9, &"sleeper": 5,
}
const GORE_BONE := &"real_gore_bone"
const GORE_SPLAT := &"real_gore_splat"
const GORE_RIP := &"real_gore_rip"
const REAL_HORDE := &"real_horde"

# Music.
const MUSIC_HORDE := &"music_horde"
const MUSIC_BRUTE := &"music_brute"

## Which special's voice is which id.
const SPECIAL_VOICES := {
	&"leaper": LEAPER, &"strangler": STRANGLER, &"bloater": BLOATER, &"ram": RAM,
	&"spitter": SPITTER, &"rider": RIDER, &"brute": BRUTE, &"sleeper": SLEEPER,
	&"screamer": SCREAMER, &"crawler": CRAWLER, &"riot": RIOT, &"mutant": BRUTE,
}

var _horde_wanted := false
var _bed_for_brute := false
var _brute_handle := 0
var _brute_level := 0.0
var _brute_target := 0.0
## The recorded, layered gun reports; the synthesised `weapon_shot` family is only the fallback.
var shots: ZzShotSoundScript = null

## kind -> {key -> cue id}, read from the profiles on first use.
var _cues: Dictionary = {}

# Footsteps, the generated beds and the mood director ([member GSGameAudio.ambient], over the
# stock mood set) come from GSGameAudio; the beds only play when no mood loaded.

## Mood a map falls back to when neither its document nor its sounds say.
const DEFAULT_MOOD := &"outdoor_night"

## The hand-made maps' moods; a document's own `"ambient"` field wins over this, and a converted
## map's sound names (see [method on_world_sounds]) decide for the rest.
const MAP_MOOD := {
	&"zz_blackout_1": &"outdoor_night", &"zz_blackout_2": &"industrial", &"zz_blackout_3": &"snow_wind",
	&"zz_chapel": &"interior_horror", &"zz_high_school": &"indoor_hall", &"zz_lot": &"city_ruins",
	&"zz_mall": &"indoor_hall", &"zz_relief_camp": &"outdoor_night", &"zz_stadium": &"city_ruins",
}


static func ids() -> Array[StringName]:
	return sound_catalogue().ids()


static func _file(name: String) -> String:
	return "%s/%s.ogg" % [SOUND_DIR, name]


# hot-script: once, building the catalogue
static func _add_grunts(c: GSAudioCatalogue) -> void:
	for voice: String in ZzBodyCues.SETS:
		var takes := PackedStringArray()
		for take in ZzBodyCues.TAKES:
			takes.append(_file("voice/%s_%d" % [voice, take + 1]))  # perf-lint: allow string_build built once
		var mine := _flat(ZzBodyCues.sound_id(voice, true), &"SFX", 1, 80, "voice/%s_1" % voice)  # perf-lint: allow string_build built once
		mine.variants = takes
		c.add(mine)
		var theirs := _placed(ZzBodyCues.sound_id(voice, false), 30.0, 4.0, 3, 72, 0.96, 1.04, "voice/%s_1" % voice)  # perf-lint: allow string_build built once
		theirs.variants = takes
		c.add(theirs)


static func sound_catalogue() -> GSAudioCatalogue:
	var c := GSAudioCatalogue.new()

	# Footsteps and ambience beds, the family's stock.
	_add_stock(c)

	c.add(_flat(MAP_START, &"UI", 1, 85, ""))
	c.add(_flat(HORDE, &"SFX", 1, 90, "horde_distant"))
	c.add(_flat(OBJECTIVE, &"UI", 1, 85, ""))
	c.add(_flat(YOU_ARE_DOWN, &"SFX", 1, 100, ""))
	c.add(_flat(YOU_ARE_UP, &"UI", 1, 90, ""))
	c.add(_flat(YOU_ARE_DEAD, &"SFX", 1, 100, ""))
	c.add(_flat(MAP_WON, &"UI", 1, 80, ""))
	c.add(_flat(MAP_LOST, &"UI", 1, 80, ""))
	c.add(_flat(BOX_OPEN, &"SFX", 2, 85, "box/spawn"))
	c.add(_flat(PICKUP, &"UI", 2, 70, ""))
	c.add(_flat(HEALED, &"UI", 1, 70, ""))
	c.add(_flat(DEFIB_CHARGE, &"SFX", 1, 80, ""))
	c.add(_flat(DEFIB_ZAP, &"SFX", 2, 95, ""))
	var hurt := _flat(HURT, &"SFX", 2, 75, "punch_1")
	hurt.variants = PackedStringArray([_file("punch_1"), _file("punch_2")])
	hurt.cooldown_ms = 150
	c.add(hurt)
	var click := _flat(UI_CLICK, &"UI", 2, 60, "")
	click.cooldown_ms = 60
	c.add(click)
	var deny := _flat(UI_DENY, &"UI", 1, 60, "")
	deny.cooldown_ms = 250
	c.add(deny)

	# The crowd: many at once, but not every one of forty, and the nearest win.
	var moan := _placed(MOAN, 30.0, 4.0, 5, 30, 0.85, 1.15, "moan_1")
	moan.variants = PackedStringArray([_file("moan_1"), _file("moan_2"), _file("moan_3"),
		_file("moan_4"), _file("moan_5"), _file("zombienoise1"), _file("zombienoise2")])
	moan.cooldown_ms = 250
	c.add(moan)
	var scream := _placed(SCREAM, 45.0, 6.0, 4, 60, 0.9, 1.2, "fastzombie1")
	scream.variants = PackedStringArray([_file("fastzombie1"), _file("zombienoise3")])
	scream.cooldown_ms = 120
	c.add(scream)
	var claw := _placed(CLAW, 20.0, 4.0, 4, 50, 0.9, 1.1, "punch_2")
	claw.variants = PackedStringArray([_file("punch_1"), _file("punch_2")])
	c.add(claw)
	var die := _placed(ZOMBIE_DIE, 25.0, 4.0, 4, 40, 0.8, 1.1, "zombienoise2")
	die.cooldown_ms = 90
	c.add(die)

	c.add(_placed(LEAPER, 60.0, 8.0, 2, 85, 0.95, 1.05, "leaper_screech"))
	c.add(_placed(STRANGLER, 50.0, 7.0, 2, 80, 0.95, 1.05, "strangler_cough"))
	c.add(_placed(BLOATER, 40.0, 6.0, 2, 80, 0.9, 1.1, "slime_1"))
	c.add(_placed(RAM, 60.0, 8.0, 2, 85, 0.9, 1.0, "ram_bellow"))
	c.add(_placed(SPITTER, 45.0, 6.0, 2, 80, 1.0, 1.2, "slime_2"))
	c.add(_placed(RIDER, 45.0, 6.0, 2, 80, 1.0, 1.1, "rider_laugh"))
	c.add(_placed(BRUTE, 120.0, 14.0, 1, 95, 0.95, 1.0, "brute_roar"))
	# The screamer is heard further than anything but the brute: its scream is the warning.
	c.add(_placed(SCREAMER, 90.0, 10.0, 1, 90, 0.95, 1.05, "screamer_shriek"))
	c.add(_placed(CRAWLER, 22.0, 3.0, 2, 75, 0.9, 1.1, "crawler_gurgle"))
	c.add(_placed(RIOT, 45.0, 6.0, 2, 80, 0.9, 1.05, "riot_clank"))
	var cry := _placed(SLEEPER, 28.0, 3.0, 1, 90, 0.95, 1.05, "sleeper_cry")
	cry.looping = true
	c.add(cry)

	_add_real(c)

	var boom := _placed(EXPLOSION, 160.0, 18.0, 3, 95, 0.9, 1.05, "explosion_1")
	boom.variants = PackedStringArray([_file("explosion_1"), _file("explosion_2")])
	c.add(boom)
	c.add(_placed(SPLAT, 40.0, 6.0, 2, 70, 0.9, 1.1, "slime_1"))
	c.add(_placed(ROCK, 60.0, 10.0, 2, 80, 0.9, 1.0, "rock_hit"))
	c.add(_placed(WOOSH, 30.0, 6.0, 3, 50, 0.9, 1.1, "woosh"))
	c.add(_placed(CALL_MEDIC, 45.0, 8.0, 1, 75, 1.0, 1.0, "call_medic"))
	c.add(_placed(CALL_HELP, 45.0, 8.0, 1, 75, 1.0, 1.0, "call_look_out"))

	var shot := _placed(WEAPON_SHOT, 110.0, 14.0, 4, 80, 0.94, 1.06, "")
	shot.tags = [&"weapon"]
	c.add(shot)
	var swing := _placed(WEAPON_SWING, 30.0, 6.0, 2, 55, 0.9, 1.1, "")
	swing.tags = [&"weapon"]
	c.add(swing)
	var launch := _placed(WEAPON_LAUNCH, 140.0, 16.0, 2, 82, 0.95, 1.05, "")
	launch.tags = [&"weapon"]
	c.add(launch)
	var beam := _placed(WEAPON_BEAM, 90.0, 12.0, 1, 75, 1.0, 1.0, "")
	beam.cooldown_ms = 180
	beam.tags = [&"weapon"]
	c.add(beam)
	var throw := _placed(WEAPON_THROW, 40.0, 8.0, 2, 55, 0.95, 1.05, "")
	throw.tags = [&"weapon"]
	c.add(throw)

	var horde_music := _flat(MUSIC_HORDE, &"Music", 1, 50, "music_horde")
	horde_music.looping = true
	c.add(horde_music)
	var brute_music := _flat(MUSIC_BRUTE, &"Music", 1, 60, "music_brute")
	brute_music.looping = true
	c.add(brute_music)

	# A body landing, survivor or zombie: gs-player-char's stock death sounds (Kenney, CC0),
	# shipped in the addon.
	for row: Dictionary in GSPlayerDeathSounds.rows():
		var fall := _placed(row["id"], 45.0, 8.0, 3, 50, float(row["pitch_min"]), float(row["pitch_max"]), "")
		fall.path = row["path"]
		fall.variants = row["variants"]
		fall.gain_db = float(row["gain_db"])
		fall.cooldown_ms = int(row["cooldown_ms"])
		c.add(fall)

	# The map's toys: gs-props' toy ids and ranges with recordings behind them, under the horde in
	# priority.
	for row: Dictionary in GSPropBodySounds.rows():
		var toy := _placed(row["id"], float(row["distance"]), 6.0, 3, 30, float(row["pitch_min"]), float(row["pitch_max"]), "")
		toy.variants = _load_toy_files(row["id"])
		toy.path = toy.variants[0] if not toy.variants.is_empty() else String(row["path"])
		toy.gain_db = float(row["gain_db"])
		toy.cooldown_ms = int(row["cooldown_ms"])
		c.add(toy)
	return c


## `real_<event>` for every recorded set: all its files as variants, the first-generation file as the path.
static func _add_real(c: GSAudioCatalogue) -> void:
	# event: [fallback file, max distance, unit size, concurrent, priority, pitch min, pitch max]
	var rows := {
		&"moan": ["moan_1", 30.0, 4.0, 5, 30, 0.85, 1.12], &"rage": ["fastzombie1", 45.0, 6.0, 4, 60, 0.9, 1.15],
		&"claw": ["punch_2", 20.0, 4.0, 4, 50, 0.92, 1.08], &"die": ["zombienoise2", 25.0, 4.0, 4, 40, 0.88, 1.1],
		&"hurt": ["zombienoise1", 22.0, 4.0, 4, 45, 0.9, 1.12],
		&"leaper": ["leaper_screech", 60.0, 8.0, 2, 85, 0.92, 1.08], &"strangler": ["strangler_cough", 50.0, 7.0, 2, 80, 0.92, 1.08],
		&"bloater": ["slime_1", 40.0, 6.0, 2, 80, 0.9, 1.1], &"ram": ["ram_bellow", 60.0, 8.0, 2, 85, 0.85, 1.0],
		&"spitter": ["slime_2", 45.0, 6.0, 2, 80, 0.95, 1.15], &"rider": ["rider_laugh", 45.0, 6.0, 2, 80, 0.92, 1.08],
		&"brute": ["brute_roar", 120.0, 14.0, 1, 95, 0.85, 1.0], &"screamer": ["screamer_shriek", 90.0, 10.0, 1, 90, 0.92, 1.05],
		&"crawler": ["crawler_gurgle", 22.0, 3.0, 2, 75, 0.9, 1.1], &"riot": ["riot_clank", 45.0, 6.0, 2, 80, 0.9, 1.05],
		&"mutant": ["brute_roar", 120.0, 14.0, 1, 95, 0.8, 0.95],
		&"mutant_zap": ["explosion_1", 70.0, 8.0, 2, 80, 0.9, 1.1], &"mutant_grab": ["woosh", 40.0, 6.0, 2, 70, 0.9, 1.1],
		&"mutant_throw": ["woosh", 50.0, 8.0, 2, 80, 0.85, 1.0],
		&"gore_bone": ["punch_heavy", 35.0, 5.0, 3, 65, 0.9, 1.1], &"gore_rip": ["slime_1", 30.0, 5.0, 2, 60, 0.9, 1.1],
		&"gore_splat": ["slime_2", 35.0, 5.0, 3, 60, 0.9, 1.1],
	}
	for event: StringName in rows:
		var r: Array = rows[event]
		var def := _placed(StringName("real_" + String(event)), r[1], r[2], r[3], r[4], r[5], r[6], r[0])
		def.variants = _real_files(event)
		if event == &"claw":
			# Melee hits are claws and bites alike; one set keeps the cue (real_claw) in every NPC profile.
			def.variants.append_array(_real_files(&"bite"))
		def.cooldown_ms = 90 if event in [&"die", &"hurt", &"gore_bone", &"gore_splat"] else 0
		c.add(def)
	var jet := _placed(&"real_mutant_jet", 60.0, 8.0, 1, 70, 1.0, 1.0, "brute_roar")
	jet.variants = _real_files(&"mutant_jet")
	jet.looping = true
	c.add(jet)
	# The horde bed is flat, like the first generation's.
	var horde := _flat(REAL_HORDE, &"SFX", 1, 90, "horde_distant")
	horde.variants = _real_files(&"horde")
	c.add(horde)
	_use_real_voices(c)


## The first-generation voice ids (what a profile without cues falls back to) play the recorded sets
## too, so no zombie is voiced by a pitched or filtered copy.
static func _use_real_voices(c: GSAudioCatalogue) -> void:
	var pairs := {
		MOAN: &"moan", SCREAM: &"rage", CLAW: &"claw", ZOMBIE_DIE: &"die", LEAPER: &"leaper",
		STRANGLER: &"strangler", BLOATER: &"bloater", RAM: &"ram", SPITTER: &"spitter", RIDER: &"rider",
		BRUTE: &"brute", SCREAMER: &"screamer", CRAWLER: &"crawler", RIOT: &"riot", SLEEPER: &"sleeper",
	}
	for id: StringName in pairs:
		var def := c.find(id)
		if def != null:
			def.variants = _real_files(pairs[id])
			if id == CLAW:
				def.variants.append_array(_real_files(&"bite"))


static func _load_toy_files(id: StringName) -> PackedStringArray:
	var out := PackedStringArray()
	for file: String in TOY_FILES.get(id, []):
		out.append(_file(file) if file.begins_with("toys/") else TOY_STOCK + file + ".ogg")
	return out


static func _real_files(event: StringName) -> PackedStringArray:
	var out := PackedStringArray()
	for i in int(REAL_COUNTS[event]):
		out.append(_file("real/%s_%d" % [event, i + 1]))
	return out


## Bakes [param recipes] (id to GSAudioSynth.Voice) into the bank beside the game's own, for sounds added after setup.
func add_recipes(recipes: Dictionary) -> void:
	var sink := godot_sink()

	if sink != null:
		sink.bank.merge(GSAudioSynth.bank(manager.catalogue, recipes), true)


## The synthesised stand-ins, for every id with no file.
static func sound_recipes() -> Dictionary:
	return {
		MAP_START: GSAudioSynth.Voice.SPAWN,
		OBJECTIVE: GSAudioSynth.Voice.BLIP,
		YOU_ARE_DOWN: GSAudioSynth.Voice.DIE,
		YOU_ARE_UP: GSAudioSynth.Voice.PICKUP,
		YOU_ARE_DEAD: GSAudioSynth.Voice.DIE,
		MAP_WON: GSAudioSynth.Voice.PICKUP,
		MAP_LOST: GSAudioSynth.Voice.DENY,
		PICKUP: GSAudioSynth.Voice.PICKUP,
		HEALED: GSAudioSynth.Voice.PICKUP,
		DEFIB_CHARGE: GSAudioSynth.Voice.SPAWN,
		DEFIB_ZAP: GSAudioSynth.Voice.SHOT_TIGHT,
		UI_CLICK: GSAudioSynth.Voice.CLICK,
		UI_DENY: GSAudioSynth.Voice.DENY,
		WEAPON_SHOT: GSAudioSynth.Voice.SHOT,
		WEAPON_SWING: GSAudioSynth.Voice.STEP,
		WEAPON_LAUNCH: GSAudioSynth.Voice.SHOT_HEAVY,
		WEAPON_BEAM: GSAudioSynth.Voice.SHOT_TIGHT,
		WEAPON_THROW: GSAudioSynth.Voice.CLICK,
		# Stand-ins only for a build without gs-props' toy files.
		GSPropBodySounds.BOUNCE: GSAudioSynth.Voice.IMPACT,
		GSPropBodySounds.THUMP: GSAudioSynth.Voice.IMPACT,
		GSPropBodySounds.KNOCK: GSAudioSynth.Voice.IMPACT,
		GSPropBodySounds.PIN: GSAudioSynth.Voice.CLICK,
		GSPropBodySounds.WOOD: GSAudioSynth.Voice.IMPACT,
		GSPropBodySounds.RUBBER: GSAudioSynth.Voice.IMPACT,
		GSPropBodySounds.PUNCH: GSAudioSynth.Voice.HURT,
		GSPropBodySounds.METAL: GSAudioSynth.Voice.CLICK,
		GSPropBodySounds.BELL: GSAudioSynth.Voice.PICKUP,
		GSPropBodySounds.CLICK: GSAudioSynth.Voice.CLICK,
		GSPropBodySounds.WATER: GSAudioSynth.Voice.STEP,
		GSPropBodySounds.BOING: GSAudioSynth.Voice.SPAWN,
		GSPropBodySounds.HORN: GSAudioSynth.Voice.BLIP,
		# Stand-ins only for a build without gs-player-char's files.
		GSPlayerDeathReactions.SOUND_THUD: GSAudioSynth.Voice.IMPACT,
		GSPlayerDeathReactions.SOUND_FACE_PLANT: GSAudioSynth.Voice.IMPACT,
		GSPlayerDeathReactions.SOUND_SLUMP: GSAudioSynth.Voice.STEP,
		GSPlayerDeathReactions.SOUND_WHOOSH: GSAudioSynth.Voice.SPAWN,
	}


static func weapon_sound(kind: int) -> StringName:
	match kind:
		ZeeWeaponNet.KIND_SHOT:
			return WEAPON_SHOT
		ZeeWeaponNet.KIND_SWING:
			return WEAPON_SWING
		ZeeWeaponNet.KIND_SPAWN:
			return WEAPON_LAUNCH
		ZeeWeaponNet.KIND_BEAM:
			return WEAPON_BEAM
		ZeeWeaponNet.KIND_THROW:
			return WEAPON_THROW
		_:
			return &""


static func _placed(
	id: StringName, max_distance: float, unit_size: float, concurrent: int, priority: int,
	pitch_min: float, pitch_max: float, file: String
) -> GSAudioDef:
	var def := GSAudioDef.new()
	def.id = id
	def.path = _file(file if file != "" else String(id))
	def.kind = GSAudioDef.Kind.POSITIONAL_3D
	def.bus = &"SFX"
	def.max_distance = max_distance
	def.unit_size = unit_size
	def.max_concurrent = concurrent
	def.priority = priority
	def.pitch_min = pitch_min
	def.pitch_max = pitch_max
	return def


static func _flat(id: StringName, bus: StringName, concurrent: int, priority: int, file: String) -> GSAudioDef:
	var def := GSAudioDef.new()
	def.id = id
	def.path = _file(file if file != "" else String(id))
	def.bus = bus
	def.max_concurrent = concurrent
	def.priority = priority
	return def


func setup() -> GSResult:
	# Measured toward the family's -17 LUFS (gs-audio docs/loudness.md): at +6 two 40 s runs
	# read -19.4 LUFS; at +8 two runs whose camera went over 100 m read -16.1 and -16.9. A run
	# where the player is cornered or dead most of the time (camera under 40 m) reads about
	# 2 LU lower, so read the capture's camera line before believing a number.
	var ready_now := setup_manager(sound_catalogue(), 32, 8.0, "zombiezone audio")

	if not ready_now.ok:
		return ready_now

	var _steps := setup_footsteps(&"concrete")
	steps.default_gear = &"light"
	steps.gear_of = _gear_of
	var _beds := setup_beds(&"amb_night")
	var _moods := setup_moods(DEFAULT_MOOD, null, &"amb_night")
	ambient.map_moods = MAP_MOOD

	shots = ZzShotSoundScript.new()
	shots.name = "Shots"
	if not shots.setup(manager):
		shots.free()
		shots = null
	else:
		add_child(shots)

	var sink := godot_sink()

	if sink != null:
		sink.bank = GSAudioSynth.bank(manager.catalogue, sound_recipes())

	return GSResult.success(null)


## Each map's bed outdoors and the ground nobody named, for a document that says neither
## (`"ambience"` and `"surface"` in a map document win). Indoors is found, not listed: see
## [method on_map_doc].
const MAP_SOUND := {
	&"zz_blackout_1": [&"amb_night", &"concrete"],
	&"zz_blackout_2": [&"amb_industrial", &"concrete"],
	&"zz_blackout_3": [&"amb_wind", &"wood"],
	&"zz_chapel": [&"amb_eerie", &"grass"],
	&"zz_high_school": [&"amb_outdoor", &"concrete"],
	&"zz_lot": [&"amb_city", &"concrete"],
	&"zz_mall": [&"amb_city", &"concrete"],
	&"zz_relief_camp": [&"amb_night", &"grass"],
	&"zz_stadium": [&"amb_outdoor", &"concrete"],
}


## A map arrived. Its bed and ground, and an indoor zone under every ceiling or roof box: the
## room tone plays where there is something over your head, and no map lists its rooms twice.
func on_map_doc(id: StringName, doc: Dictionary) -> void:
	var row: Array = MAP_SOUND.get(id, [&"amb_night", &"concrete"])
	if ambient != null:
		ambient.on_map(id, doc)
	on_map(StringName(str(doc.get("ambience", row[0]))), StringName(str(doc.get("surface", row[1]))))
	var _zones := build_roof_zones(doc, ROOF_MATERIALS, &"amb_indoor")


# Asked only as a step plays: what that player has in hand.
func _gear_of(body: Node3D) -> StringName:  # hot-script: asked once per audible step
	var who := body as ZzPlayer
	return GSAudioStock.gear_of_weapon(who.held_id()) if who != null else &""


## Everybody this client knows steps, once a frame: players and bots alike.
func keep_walkers(bodies: Array) -> void:
	if steps != null:
		steps.keep(bodies)


## A converted map's `sounds` block (soundscapes and ambient sounds) arrived with its world; they
## vote for the mood unless the document or the hand table named one.
func on_world_sounds(sounds: Dictionary) -> void:
	if ambient != null:
		ambient.on_world_sounds(sounds)


## The mood of the map playing now, and why: document field, hand table, sound-name vote, default.
func mood_for_map() -> Dictionary:
	return ambient.mood_for_map() if ambient != null else {"mood": DEFAULT_MOOD, "why": "default"}


## The mood under a roof on this map.
func indoor_mood_for_map() -> StringName:
	return ambient.indoor_mood_for_map() if ambient != null else DEFAULT_MOOD


## Once a frame with the listener's eye: under a roof the ambience crosses to the indoor mood and back.
func follow_roof(delta: float, eye: Vector3, space: PhysicsDirectSpaceState3D, world_mask: int) -> void:
	if ambient != null:
		ambient.follow_roof(delta, eye, space, world_mask)
	if shots != null:
		shots.probe(delta, eye, space)


## The server's cvars and the player's own sliders, multiplied (see [GSAmbienceDirector.follow_settings]).
func follow_settings(store: Object, rules: GSAmbienceRules) -> void:
	if ambient != null:
		ambient.follow_settings(store, rules)


## The optional scales let GSHurtSound, which calls play(id, volume, pitch), drive this wrapper.
func play(id: StringName, volume_scale: float = 1.0, pitch_scale: float = 1.0) -> bool:
	return manager != null and manager.play(id, volume_scale, pitch_scale) != 0


func at(id: StringName, where: Vector3, volume: float = 1.0) -> int:
	return manager.play_at(id, where, volume) if manager != null else 0


func move(handle: int, where: Vector3) -> void:
	if manager != null and handle != 0:
		manager.move(handle, where)


func stop(handle: int) -> void:
	if manager != null and handle != 0:
		manager.stop(handle)


## A blow landing on a body.
const MELEE_HIT := &"zz_melee_hit"


## The family's stock, then the single-recording weapon sounds: the bows' reports and the melee hit.
# hot-script: builds the catalogue once
static func _add_stock(c: GSAudioCatalogue) -> void:
	GSAudioStock.add_to(c)
	_add_grunts(c)
	var rows: Dictionary[StringName, StringName] = {MELEE_HIT: &"melee_flesh"}  # perf-lint: allow alloc once a process, building the catalogue
	for weapon_id: StringName in ZzWeaponSounds.OWN_REPORT:
		rows[_report_id(weapon_id)] = ZzWeaponSounds.OWN_REPORT[weapon_id]
	for id: StringName in rows:
		var files := PackedStringArray()  # perf-lint: allow alloc once a process, building the catalogue
		for i in GSWeaponSound.count(rows[id]):
			files.append(GSAudioStock.resolve("weapons/%s_%d.ogg" % [rows[id], i]))  # perf-lint: allow string_build once a process, building the catalogue
		if files.is_empty():
			continue
		var def := _placed(id, 40.0, 4.0, 6, 70, 0.96, 1.04, "")
		def.path = files[0]
		def.variants = files
		c.add(def)


static func _report_id(weapon_id: StringName) -> StringName:
	return StringName("zz_report_" + String(weapon_id))


func on_weapon(where: Vector3, kind: int, weapon_id: StringName = &"") -> bool:
	# A bow looses like a bow, not like the launcher its projectile would name.
	if kind != ZeeWeaponNet.KIND_SWING and ZzWeaponSounds.OWN_REPORT.has(weapon_id) and at(_report_id(weapon_id), where) != 0:
		return true
	if shots != null and shots.fire(weapon_id, kind, where):
		return true
	var id := weapon_sound(kind)
	return id != &"" and at(id, where) != 0


func special_voice(kind: StringName, where: Vector3) -> int:
	var id := cue(kind, &"voice")
	if id == &"":
		return 0
	_duck_music(&"special_voice", VOICE_DUCK_SECONDS)
	return at(id, where)


## Lowers the music bus under a loud one-shot and lets it back up after [param seconds].
func _duck_music(holder: StringName, seconds: float) -> void:
	if manager == null or not is_inside_tree():
		return
	manager.duck(holder)
	get_tree().create_timer(seconds).timeout.connect(manager.unduck.bind(holder), CONNECT_ONE_SHOT)


## A defibrillator's charge and zap, with the music stepping aside for them.
func defib(id: StringName, where: Vector3) -> int:
	_duck_music(&"defib", DEFIB_DUCK_SECONDS)
	return at(id, where)


## The kind's cue for [param key] (`idle`, `rage`, `attack`, `die`, `hurt`, `voice`, ...): its profile's
## `cue_<key>`, else the shipped list; an id the catalogue lacks gives the first-generation sound.
func cue(kind: StringName, key: StringName) -> StringName:
	if not _cues.has(kind):
		_cues[kind] = _read_cues(kind)
	var id := StringName(str((_cues[kind] as Dictionary).get(String(key), "")))
	if id != &"" and manager != null and manager.catalogue != null and manager.catalogue.has(id):
		return id
	return _legacy(kind, key)


func cue_at(kind: StringName, key: StringName, where: Vector3, volume: float = 1.0) -> int:
	var id := cue(kind, key)
	return at(id, where, volume) if id != &"" else 0


## Gore of a confirmed kill: a skull cracks, anything else comes apart wet.
func gore_at(where: Vector3, headshot: bool) -> void:
	var _g := at(GORE_BONE if headshot else GORE_SPLAT, where, 0.9)


func _read_cues(kind: StringName) -> Dictionary:
	var out: Dictionary = ZzCues.of(kind).duplicate()
	var set := ZzNpcProfiles.make_set()
	if set.has_id(String(kind)):
		var res := set.load_profile(String(kind))
		if res.ok:
			for key: String in ZzCues.KEYS:
				if (res.value as GSProfile).extra.has("cue_" + key):
					out[key] = (res.value as GSProfile).extra["cue_" + key]
	return out


static func _legacy(kind: StringName, key: StringName) -> StringName:
	match key:
		&"idle":
			return MOAN
		&"rage":
			return SCREAM
		&"attack":
			return CLAW
		&"die":
			return ZOMBIE_DIE
		&"voice":
			return SPECIAL_VOICES.get(kind, &"")
	return &""


func music(id: StringName) -> void:
	if manager == null:
		return

	# The horde's and the brute's music is the loudest thing the mix does: the ambience steps back.
	var layer := _mood_layer()
	if layer != null:
		if id == &"":
			layer.unduck(&"music")
		else:
			layer.duck(&"music", 0.25)

	_horde_wanted = id == MUSIC_HORDE
	if id == &"":
		_brute_target = 0.0
		manager.stop_music(2.0)
	elif manager.music_id() != id:
		var _handle := manager.play_music(id, 1.5)


## A brute on the field adds its stem over the horde's bed instead of replacing it: the two loops play
## together, the brute's fading in and out with [method advance_music] and the bed stepping back under it.
func brute_layer(on: bool) -> void:
	if manager == null:
		return
	_brute_target = 1.0 if on else 0.0
	if on and manager.music_id() == &"":
		_bed_for_brute = true
		var _bed := manager.play_music(MUSIC_HORDE, 1.5)
	var layer := _mood_layer()
	if on and layer != null:
		layer.duck(&"music", 0.25)


## Moves the brute stem's level toward its target and keeps its voice alive; call every frame.
func advance_music(delta: float) -> void:
	if manager == null:
		return
	if _brute_level != _brute_target:
		_brute_level = move_toward(_brute_level, _brute_target, delta / BRUTE_FADE_SECONDS)
	if _brute_handle != 0 and not manager.is_playing(_brute_handle):
		_brute_handle = 0
	if _brute_target > 0.0 and _brute_handle == 0:
		_brute_handle = manager.play(MUSIC_BRUTE, 0.01)
	if _brute_handle != 0:
		if _brute_level <= 0.0 and _brute_target <= 0.0:
			manager.stop(_brute_handle)
			_brute_handle = 0
			if _bed_for_brute and not _horde_wanted:
				manager.stop_music(2.0)
				var layer := _mood_layer()
				if layer != null:
					layer.unduck(&"music")
			_bed_for_brute = false
		else:
			var _ok := manager.shape(_brute_handle, maxf(_brute_level, 0.01))


## The mood layer under the director, which the music ducks.
func _mood_layer() -> GSAmbience:
	return ambient.ambient if ambient != null else null


func click() -> bool:
	return play(UI_CLICK)


func deny() -> bool:
	return play(UI_DENY)


func describe() -> Dictionary:
	return {
		"ids": ids().size(),
		"device": manager != null and manager.sink is GSAudioSinkGodot,
		"music": String(manager.music_id()) if manager != null else "",
		"ambient": ambient.describe() if ambient != null else {},
		"ambient_mood_from": mood_for_map(),
	}
