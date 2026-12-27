extends RefCounted

## What a survivor's body does that others see and hear: the pain grunt, in the voice of the person they
## wear, and the shove. One-off events only, nothing per frame.

const ZzPlayer := preload("zz_player.gd")
const ZzFigure := preload("zz_figure.gd")

## The wire's codes ([ZzNetHands]), after its dry click, blow and grenade ones (0 to 3).
const GRUNT := 4
const SHOVE := 5

## Voice sets by the drawn body, in gs-player-char's order (matt, lis, sam, shaun).
## Not `Array[PackedStringArray]`: Godot 4.7 leaves the inner literals plain Arrays there, a read of one
## gets a garbage size, and a release build dies on `% 0` with nothing logged.
const VOICES: Array[Array] = [["m2"], ["f1"], ["f2"], ["m1", "m3"]]
const SETS: PackedStringArray = ["f1", "f2", "m1", "m2", "m3"]
const TAKES := 3
const GRUNT_GAP_MS := 900


## Each set's two sound ids: flat for your own, positional for anybody else's.
const IDS := {
	"f1": [&"grunt_f1", &"grunt_f1_own"], "f2": [&"grunt_f2", &"grunt_f2_own"], "m1": [&"grunt_m1", &"grunt_m1_own"],
	"m2": [&"grunt_m2", &"grunt_m2_own"], "m3": [&"grunt_m3", &"grunt_m3_own"],
}


# hot-script: once per grunt, rate limited
static func sound_id(voice: String, own: bool) -> StringName:
	return IDS[voice][1 if own else 0]


# hot-script: once per grunt, rate limited
static func voice_of(who: ZzPlayer) -> String:
	var letter := who._atlas().get_file().get_basename().right(1)
	var index := maxi("abcdefghijklmnopqr".find(letter), 0)
	var voices: Array = VOICES[index % VOICES.size()]  # perf-lint: allow untyped_array typed packed literals break
	@warning_ignore("integer_division")
	return voices[(index / VOICES.size()) % voices.size()]


## Whether [param who] may grunt again; saying yes starts the gap.
# hot-script: one-off event, a hit landed
static func may_grunt(who: ZzPlayer) -> bool:
	var now := Time.get_ticks_msec()
	if now - int(who.get_meta(&"zz_grunted", -GRUNT_GAP_MS)) < GRUNT_GAP_MS:
		return false
	who.set_meta(&"zz_grunted", now)
	return true


# hot-script: one-off event, a hit landed
static func grunt_own(audio: GSGameAudio, who: ZzPlayer) -> void:
	if audio != null and who != null and may_grunt(who):
		var _said := audio.play_flat(sound_id(voice_of(who), true))


# hot-script: one-off event, a hit landed
static func grunt_at(audio: GSGameAudio, who: ZzPlayer) -> void:
	if audio != null and who != null and may_grunt(who):
		var _said := audio.play_at_point(sound_id(voice_of(who), false), who.feet() + Vector3(0.0, 1.5, 0.0))


## The push as others see it: the arm drives out over whatever the legs do.
# hot-script: one-off event, a shove
static func shove_seen(who: ZzPlayer) -> void:
	var figure := who.figure as ZzFigure if who != null else null
	if figure != null and figure.person != null:
		figure.person.swing(GSHumanoidClips.PUNCH)
