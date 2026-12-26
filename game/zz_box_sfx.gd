extends RefCounted

## The box sounds (`sounds/box/`, built by tools/build_box_sounds.py): paths, one-shots, loops and the per-box slots.
## Names: open_bad, open_good, open_neutral, spawn, deny, effect_end, heartbeat, tick, bomb_ticking, flashbang, fire_loop,
## lava_loop, acid_loop, electric_loop, zap, meteor, jet_loop, missile_launch, missile_loop, bomb_whistle, missile_impact, bomb_impact.
## `tick_tock_boom` is a recording, not built by the tool (sounds/box/CREDITS.md).

const ZzPaths := preload("zz_paths.gd")

## Every other box type is a bad one.
const GOOD: Array[StringName] = [&"med-supplies", &"help", &"back-from-the-dead", &"heal", &"im-the-upgrade",
	&"instant-kill", &"refill", &"9-lives", &"hit-the-gym", &"turret", &"lifeline"]
const NEUTRAL: Array[StringName] = [&"more-wishes", &"careful-what-you-wish-for"]


static func path(sound: String) -> String:
	return ZzPaths.rebase("res://sounds/box/%s.ogg" % sound)  # perf-lint: allow all once per sound load


## [param raw] (a box's `sounds` profile) with every event it leaves empty filled in; what the profile sets wins.
static func slots_for(box_id: StringName, raw: Variant) -> Dictionary:  # perf-lint: allow untyped_array a profile dictionary
	var reward := "open_good" if box_id in GOOD else ("open_neutral" if box_id in NEUTRAL else "open_bad")
	var out := {  # perf-lint: allow all once per box def at load
		"spawn": {"sound": path("spawn")},  # perf-lint: allow all once per box def at load
		"approach": {"sound": path("heartbeat"), "max_distance": 20.0},  # perf-lint: allow all once per box def at load
		# The opener's own thud is ZzAudio.BOX_OPEN.
		"open": {"enabled": false},  # perf-lint: allow all once per box def at load
		"reward": {"sound": path(reward), "max_distance": 90.0, "unit_size": 14.0},  # perf-lint: allow all once per box def at load
		"deny": {"sound": path("deny")},  # perf-lint: allow all once per box def at load
		"effect_end": {"sound": path("effect_end")},  # perf-lint: allow all once per box def at load
	}
	if raw is Dictionary:
		out.merge(raw as Dictionary, true)
	return out  # perf-lint: allow all once per box def at load


## Plays [param sound] once, not positioned; the player frees itself. [param parent] must be in the tree.
static func once(parent: Node, sound: String, volume_db: float = 0.0) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = load(path(sound)) as AudioStream
	player.bus = &"SFX"
	player.volume_db = volume_db
	player.finished.connect(player.queue_free)
	parent.add_child(player)
	player.play()
	return player


## Loops [param sound] at [param parent] for as long as it lives (a fire, a pool, a ticking bomb).
static func loop(parent: Node, sound: String, reach: float = 40.0, volume_db: float = 0.0) -> AudioStreamPlayer3D:
	var stream := (load(path(sound)) as AudioStream).duplicate() as AudioStreamOggVorbis  # perf-lint: allow all once per looping effect
	stream.loop = true
	var player := AudioStreamPlayer3D.new()  # perf-lint: allow all once per looping effect
	player.stream = stream
	player.bus = &"SFX"
	player.volume_db = volume_db
	player.max_distance = reach
	player.unit_size = reach * 0.15
	player.autoplay = true
	parent.add_child(player)
	return player  # perf-lint: allow all once per looping effect
