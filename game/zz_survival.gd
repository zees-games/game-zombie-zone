extends RefCounted

const ZzLoot := preload("zz_loot.gd")
const ZzMapDoc := preload("zz_map_doc.gd")
const ZzNpcs := preload("zz_npcs.gd")
const ZzPackList := preload("zz_packs.gd")
const ZzPlayer := preload("zz_player.gd")
const ZzWaveSets := preload("zz_wave_sets.gd")
const ZzWeapons := preload("zz_weapons.gd")
const ZzLootRules := preload("zz_loot_rules.gd")

## A survival map held: the schedule, what each stage does to the horde, and the breather.
##
## [b]The schedule is gs-npc-ai-director's[/b] ([GSNpcDirectorWaves]); this file is what it
## means in this game. The server owner picks the style (`zz_survival`), and the default is the
## one the first play test asked for:
##
## [codeblock]
## waves    30 s to find the doors, then ten waves, each a crowd that has to be killed, each
##          bigger and quicker to arrive than the last, with a breather between
## nights   a day to get ready, then a night to live through, five of them, each worse
## clock    the old survival: one stretch that gets worse the longer it runs
## [/codeblock]
##
## [b]What makes a wave ours[/b] rather than the genre's stock shape:
## - [b]The breather is a patch-up, not a shop.[/b] Everybody down gets up, the dead come back
##   beside the team, everybody standing gets some health back, and the map's caches restock,
##   with better guns as the waves go on (a sidearm-and-SMG table at wave 1, launchers by the
##   end). There is no money: what you get is what is on the table, and it goes to whoever
##   walks over first.
## - [b]The barricades are the clock that matters.[/b] A wave's zombies come to the doors and
##   windows and break them down, and mending them (hold E) is the breather's other job. A
##   team that spends the breather looting comes back to open windows.
## - [b]From the third wave on, each wave draws a twist[/b] (never the same twice running):
##   sprinters (a quarter faster), a swarm (half as many again, each weaker), heavies (fewer,
##   much tougher), hunters (half as many specials again). It is announced as the wave starts.
## - [b]Every fifth wave brings a brute, and the last two.[/b] A brute's wave draws no twist.
##
## [b]Server only.[/b] A client is told the stage, the wave, the clock and the twist by the
## bridge (SURVIVAL), and draws the light from the daylight it is sent.

const CHANNEL := "zz.survival"

## Twists a wave may draw, with what each does: size, health and speed of its commons, and how
## many times the specials. `title` is what the HUD says.
const TWISTS := {
	&"sprinters": {"title": "Sprinters", "size": 1.0, "health": 1.0, "speed": 1.25, "specials": 1.0},
	&"swarm": {"title": "Swarm", "size": 1.5, "health": 0.6, "speed": 1.0, "specials": 1.0},
	&"heavies": {"title": "Heavies", "size": 0.7, "health": 1.8, "speed": 0.9, "specials": 1.0},
	&"hunters": {"title": "Hunters", "size": 0.85, "health": 1.0, "speed": 1.0, "specials": 1.5},
}

## The game (`zz_game.gd`), untyped: it preloads this file.
var game = null
var waves: GSNpcDirectorWaves = null

## The wave set in play, or empty when the cvars set the schedule.
var wave_set_id: String = ""

## The wave's twist, or empty.
var twist: StringName = &""

## The specials still owed this wave, and when the next is due.
var _specials_owed: int = 0
var _next_special: float = INF

## The brutes this wave brings, and how many are still owed: each comes once another third of
## the wave is out.
var _brutes_this_wave: int = 0
var _brutes_owed: int = 0

var _rng := RandomNumberGenerator.new()
var _time: float = 0.0
var _rules: Object = preload("zz_native.gd").create(&"GSSimZzWaves")
var _last_twist: StringName = &""

## Waves cleared, nights lived through, for the HUD's last line and a suite.
var cleared: int = 0
var refused_spawns: int = 0


func _init(p_game: Object) -> void:
	game = p_game


## The cvar-built schedule, used when no wave set is chosen or none loads.
func _legacy_schedule() -> GSNpcDirectorWaves:
	var c = game.config
	var waves := GSNpcDirectorWaves.new()
	waves.style = [GSNpcDirectorWaves.Style.ROUNDS, GSNpcDirectorWaves.Style.CYCLE, GSNpcDirectorWaves.Style.CLOCK][clampi(c.survival_style, 0, 2)]
	waves.count = c.waves if waves.style == GSNpcDirectorWaves.Style.ROUNDS else c.nights
	waves.first_quiet_seconds = c.setup_seconds() if waves.style != GSNpcDirectorWaves.Style.CLOCK else 0.0
	waves.quiet_seconds = c.breather_seconds if waves.style == GSNpcDirectorWaves.Style.ROUNDS else c.day_seconds
	waves.horde_seconds = c.night_seconds if waves.style == GSNpcDirectorWaves.Style.CYCLE else game.survival_goal
	var scale: float = float(c.wave_scale_by_map.get(str(game.map_doc.get("id", "")), 1.0))
	waves.wave_base = int(round(float(c.wave_size) * scale))
	waves.wave_per_player = int(round(float(c.wave_size_per_survivor) * scale))
	waves.growth = c.wave_growth
	waves.growth_accel = c.wave_growth_accel
	waves.straggler_count = maxi(3, int(round(float(_team()) * c.wave_straggler_share)))

	return waves


## The first wave set that loads, from `sv_waves`, the rotation entry's `waves`, then the map
## document's `survival.waves`; null when none is named or none loads (the cvars then rule).
# hot-script: runs when a survival map starts, never per tick
func _from_wave_set() -> GSNpcDirectorWaves:
	var c = game.config
	# Waves the player asked for in the start menu are the ones they get.
	if game.start_changes.has("zz_waves") or game.start_changes.has("zz_breather_seconds"):
		return null
	var map_id := str(game.map_doc.get("id", ""))
	var doc_waves := str((game.map_doc.get("survival", {}) as Dictionary).get("waves", "")) if game.map_doc.get("survival") is Dictionary else ""
	var play: Dictionary = game.catalogue.play_for(StringName(map_id)) if game.catalogue != null else {}
	var names := ZzWaveSets.candidates(c.waves_set, play, doc_waves)
	if names.is_empty():
		return null
	var difficulty := str(play.get("difficulty", "normal"))
	var profiles := GSWaveSet.make_set(ZzWaveSets.GAME)
	for set_name: String in names:
		var res := GSWaveSet.load_set(profiles, set_name, difficulty, Callable(), ZzWaveSets.validate_extra)
		if not res.ok:
			GSLog.warn(CHANNEL, "a wave set did not load; trying the next", {"set": set_name, "why": res.error.message})
			continue
		var set: GSWaveSet = res.value
		ZzWaveSets.scale_for_map(set, map_id)
		set.map_key = map_id
		var sched := GSNpcDirectorWaves.new()
		set.fill_schedule(sched, _team())
		if not sched.validate().ok:
			GSLog.warn(CHANNEL, "a wave set made no usable schedule; trying the next", {"set": set_name})
			continue
		GSLog.info(CHANNEL, "wave set chosen", {"set": set_name, "difficulty": difficulty, "map": map_id})
		wave_set_id = set_name
		return sched
	GSLog.error(CHANNEL, "no named wave set loaded; the survival cvars rule", {"tried": ",".join(names)})
	return null


## Builds the schedule from the configuration and starts it.
func begin() -> GSResult:  # hot-script: rules not on a traced tick path (events, setup or a script override). Per-tick work here: WRITE IT IN RUST.
	var c = game.config
	waves = _from_wave_set()
	if waves == null:
		waves = _legacy_schedule()

	var valid := waves.validate()

	if not valid.ok:
		GSLog.error(CHANNEL, "the survival schedule is not usable", {"why": valid.error.message})
		return valid

	_rng.seed = int(c.seed_value) ^ hash(str(game.map_doc.get("id", ""))) ^ int(game.round_number) * 131
	_time = 0.0
	cleared = 0
	twist = &""
	_last_twist = &""
	waves.stage_changed.connect(Callable(_rules, &"stage_changed").bind(self))
	waves.begin(_team())
	GSLog.info(CHANNEL, "the hold began", {"style": waves.style_name(), "count": waves.count, "team": _team()})
	return GSResult.success(waves)


# hot-script: rules runs on a player, entity or button event. Per-tick work here: WRITE IT IN RUST.
func stop() -> void:
	if waves != null:
		var stage_callback := Callable(_rules, &"stage_changed").bind(self)
		if waves.stage_changed.is_connected(stage_callback):
			waves.stage_changed.disconnect(stage_callback)
		waves.stop()

	ZzWeapons.wave = 0
	_set_twist(&"")


func is_running() -> bool:
	return waves != null and waves.stage != GSNpcDirectorWaves.Stage.IDLE


func is_done() -> bool:
	return waves != null and waves.stage == GSNpcDirectorWaves.Stage.DONE


## One tick: the schedule, and what it releases.
# native-twin: GSSimZzWaves.survival_tick
func tick(delta: float) -> void:
	_rules.call(&"survival_tick", self, delta)  # perf-lint: allow dynamic_call a native class reached by name


## A special is due: which one, and into the world.
# hot-script: hook a special is due
func _send_special(horde: Object) -> void:
	GSSimZzHordeTick.wave_special(self, horde)


func _set_twist(t: StringName) -> void:
	twist = t
	var horde = game.horde

	if horde == null:
		return

	var spec: Dictionary = TWISTS.get(t, {"health": 1.0, "speed": 1.0})
	horde.wave_speed_scale = float(spec["speed"])
	horde.wave_health_scale = float(spec["health"])


# hot-script: hook one native call, run on an event; a game may override it. Per-tick work here: WRITE IT IN RUST.
func restock() -> int:
	return GSSimZzWaves.restock(self)


func _team() -> int:
	var n := 0

	for player in game.survivors():
		if player.is_alive() and not player.watching and game.can_be_harmed(player.player_id):
			n += 1

	return maxi(n, 1)


## What a client is told and the HUD draws: `{style, stage, index, count, left, remaining,
## twist, daylight}`. `left` is the stage's seconds (-1 for none), `remaining` the wave's
## zombies (-1 outside a wave).
func state() -> Dictionary:
	if waves == null:
		return {}

	return {
		"style": waves.style, "stage": waves.stage, "index": waves.index, "count": waves.count,
		"left": waves.seconds_left(), "remaining": waves.remaining() if waves.stage == GSNpcDirectorWaves.Stage.HORDE else -1,
		"twist": String(twist), "daylight": waves.daylight(),
	}


func describe() -> Dictionary:
	var out := waves.describe() if waves != null else {}
	out["twist"] = String(twist)
	out["cleared"] = cleared
	out["specials_owed"] = _specials_owed
	return out
