extends RefCounted
## What the client adds to a slide beyond the motor's own movement and the camera cues: the gun in the first-person view cants
## and drops (the held arms grip it, so they go with it), and the scrape learns the map's ground. Both act on a change only.

const DROP := Vector3(-0.02, -0.035, 0.0)
## Radians: nose down a little, a turn inward and the cant.
const CANT := Vector3(-0.03, 0.02, -0.28)
const SECONDS_IN := 0.14
const SECONDS_OUT := 0.2
## Past this much of the way down the sights the gun stays level, or the cant takes the sights off the aim.
const AIMED := 0.5

var _on: bool = false
var _model: Node3D = null
var _tween: Tween = null


## Every frame for the local view: two comparisons until the slide starts or ends, then one tween.
# hot-script: two comparisons a frame, one tween per slide edge
func present(model: ZeeViewModel, sliding: bool) -> void:
	if model == null:
		return
	var want := sliding and model.aim_fraction() < AIMED
	if want == _on and model == _model:
		return
	_on = want
	_model = model
	if _tween != null:
		_tween.kill()
	var seconds := SECONDS_IN if want else SECONDS_OUT
	_tween = model.create_tween().set_parallel().set_trans(Tween.TRANS_SINE)
	_tween.tween_property(model, ^"position", DROP if want else Vector3.ZERO, seconds)
	_tween.tween_property(model, ^"rotation", CANT if want else Vector3.ZERO, seconds)


## The slide loop for colliders that name no surface: the map's footstep ground. gs-game's node
## ([code]GSGameSlideSounds[/code]) already follows every survivor, own, remote and bot, off the replicated slide state.
# hot-script: once per map load
static func ground(platform: GSGameClient, audio: GSGameAudio) -> void:
	if platform == null or platform.slide_sounds == null or audio == null or audio.steps == null:
		return
	var slide: Object = platform.slide_sounds.get(&"slide")  # perf-lint: allow dynamic_call once per map
	if slide != null:
		slide.set(&"default_surface", audio.steps.default_surface)  # perf-lint: allow dynamic_call once per map
