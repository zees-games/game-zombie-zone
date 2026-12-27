extends RefCounted
## What the client adds to a slide beyond the motor's own movement and the camera cues: the gun in the first-person view cants
## and drops (the held arms grip it, so they go with it), and the scrape learns the map's ground. Both act on a change only.

const DROP := Vector3(-0.02, -0.035, 0.0)
## Radians: nose down a little, a turn inward and the cant.
const CANT := Vector3(-0.03, 0.02, -0.28)
const SECONDS_IN := 0.14
const SECONDS_OUT := 0.2
## The aim button is fed to the view model in the frames after its event; the gun's pose is decided after that.
const AIM_SETTLE := 0.05
## How often a canted gun asks whether the slide is still on: a slide the server cancels ends inside a prediction replay,
## which emits no edge.
const CHECK_SECONDS := 0.2

## The own player's controller, whose state the check reads.
var controller: GSFpsController = null

var _sliding: bool = false
var _on: bool = false
var _model: Node3D = null
var _tween: Tween = null
var _watch: Tween = null


## The controller's slide started or ended ([signal GSFpsController.slide_changed]). Nothing here runs per frame.
# hot-script: once per slide edge
func slide(sliding: bool, model: ZeeViewModel) -> void:
	_sliding = sliding
	_apply(model)
	if _watch != null:
		_watch.kill()
		_watch = null
	if sliding and model != null:
		_watch = model.create_tween().set_loops()
		_watch.tween_callback(_check).set_delay(CHECK_SECONDS)


# hot-script: five times a second while the own player slides, nothing otherwise
func _check() -> void:
	if controller == null or controller.state == null or not controller.state.is_sliding():
		slide(false, _model)


## The aim button changed: an aimed gun is held level, or the cant takes the sights off the aim. Hands [param pressed] back.
# hot-script: once per aim button event, one delayed callback while sliding
func aim_changed(model: ZeeViewModel, pressed: bool) -> bool:
	if _sliding and model != null:
		model.create_tween().tween_callback(_apply.bind(model)).set_delay(AIM_SETTLE)  # perf-lint: allow dynamic_call once per aim event while sliding
	return pressed


# hot-script: once per slide edge or aim event, one tween when the pose changes
func _apply(model: ZeeViewModel) -> void:
	if model == null:
		return
	var want := _sliding and not (model.is_aim_held() and model.can_aim())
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
