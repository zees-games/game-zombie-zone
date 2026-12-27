extends "zz_client_ending.gd"

## The own first-person view of [zz_client.gd]: the camera's motion (slide roll, sprint widening and landing dip,
## [ZzViewMotion]; the eased drop to the floor when downed), which [method _present_rig] adds, and the view arms.

## gs-player-char's held view arms (API 64): the grip a view model's hands make. Loaded by path so an older shell parses
## this file and keeps the view model's own arms.
const HELD_ARMS_LEVEL := 64
const DRAWN_DEPTH_LEVEL := 135
## gs-player-char level with Fatal Contact's arm proportions and view-model placement (`tune`, `size_model`).
const SHARED_FIT_LEVEL := 136
const HELD_ARMS_SCRIPT := "res://addons/gs_player_char/nodes/gs_held_view_arms.gd"
const ZzViewMotion := preload("zz_view_motion.gd")
const ZzSlideView := preload("zz_slide_view.gd")
const ZzContentGroups := preload("zz_content_groups.gd")
const DOWN_EASE_SECONDS := 0.25

## Slide roll, sprint widening and the landing dip of the own camera; [member _motion_fov] is the widening this frame.
var _motion: GSFpsViewMotion = ZzViewMotion.picks()
var _motion_fov: float = 0.0
## 0 standing, 1 down: the camera's roll and drop follow it over [constant DOWN_EASE_SECONDS].
var _down_eased: float = 0.0


## The controller's landing (not emitted in a prediction replay) kicks the own camera's dip; its slide edges cant the gun.
# hot-script: connects two signals once, as the camera is built
func _follow_landings() -> void:
	if player.controller != null and not player.controller.landed.is_connected(_on_landed):
		player.controller.landed.connect(_on_landed)
		player.controller.slide_changed.connect(_on_slide_changed)
		_slide_view.controller = player.controller


func _on_slide_changed(sliding: bool) -> void:
	_slide_view.slide(sliding, view_model)


func _on_landed(impact: float) -> void:
	_motion.note_landing(impact)


## The camera motion settings onto the view cues ([method ZzViewMotion.scale]), when [param key] is one of them (or
## empty: all of them, at start).
func _apply_motion_scales(key: StringName = &"") -> void:
	if settings == null or settings.settings == null or (key != &"" and not ZzViewMotion.SETTING_KEYS.has(key)):
		return

	var st: GSSettingsManager = settings.settings
	ZzViewMotion.scale(_motion, st.get_float(&"camera_landing_dip", 1.0), st.get_float(&"camera_strafe_roll", 1.0), st.get_float(&"camera_speed_fov", 1.0))


## How far down the view is, 0 standing to 1 down, eased in and out, so the roll and the drop do not jump the frame a
## survivor went down or got up.
func _ease_down(delta: float) -> float:
	_down_eased = move_toward(_down_eased, 1.0 if player.is_down() else 0.0, delta / DOWN_EASE_SECONDS)
	return smoothstep(0.0, 1.0, _down_eased)


## The motion cues this frame for the body drawn at [param drawn]: roll (x) and pitch (y) in radians and the eye's
## drop (z) in metres; the widening goes to [member _motion_fov]. None in third person, down or held.
func _motion_cues(drawn: GSFpsState, delta: float) -> Vector3:
	_motion_fov = 0.0
	if third_person or player.is_down() or player.is_held():
		_motion.snap()
		return Vector3.ZERO

	_motion.advance(drawn, delta)
	_motion_fov = _motion.fov_added()
	return Vector3(deg_to_rad(_motion.roll()), deg_to_rad(_motion.pitch()), _motion.eye_drop())


## Whether this client watches someone else (the view arms hide then).
func is_spectating() -> bool:
	return player != null and game != null and game.spectate != null \
		and game.spectate.is_spectating(player.player_id)


## Your crawling arms while down in first person. The pivot turns with the yaw only: under the pitch they would swing with the look.
var cl_viewarms_held: bool = true
var _held_grip: GSViewGrip = null
var _held_arms_script: Script = null
var _held_on: bool = false
var _held_pose: StringName = &""
var _held_medieval := preload("zz_held_grips.gd").new()
var _slide_view := ZzSlideView.new()
var _arms_downed: bool = false


func _present_view_arms(delta: float, yaw: float) -> void:
	if view_arms == null or not is_instance_valid(view_arms):
		# Under the camera, so the arms stay with the eye wherever it is moved after this: the gun they grip is under it too.
		_arms_yaw = Node3D.new()
		_arms_yaw.name = "ViewArmsYaw"
		camera.add_child(_arms_yaw)
		view_arms = GSPlayerViewArms.new()
		view_arms.hide_until_fitted = true
		view_arms.name = "ViewArms"
		tune_view_arms(view_arms)
		_arms_yaw.add_child(view_arms)
		view_arms.build(player.view_look(game.side_colour(ZzGame.SURVIVORS)), ZzPlayer.BODY_HEIGHT)

	# Holding a weapon the arms follow the look's pitch too: the gun they grip is under the camera.
	_arms_yaw.global_rotation = Vector3(camera.global_rotation.x if _held_on else 0.0, yaw, 0.0)
	# The empty crawling hands only while crawling with the gun put away. Still down (propped) or crawling with the weapon out, the
	# weapon's own hands are the ones drawn, and the crawl arms on top of them made two pairs.
	var on := player.is_crawling() and player.is_holstered() and player.is_alive() and not third_person \
		and not is_spectating() and _end_weight < 0.3

	if on != _arms_downed:
		_arms_downed = on
		view_arms.set_downed(on)

	_arms_yaw.visible = on or _held_on

	_present_held_hands()

	var velocity := player.controller.state.velocity
	view_arms.tick(Vector2(velocity.x, velocity.z).length(), delta)


## The held arms' fit, set before the build: the family's ([method GSHeldViewArms.tune]). A shell older than it keeps this game's earlier numbers.
# hot-script: runs once per arms rig, as it is built; sets rig properties or calls gs-player-char
static func tune_view_arms(rig: GSPlayerViewArms) -> void:
	if shared_fit_available():
		load(HELD_ARMS_SCRIPT).call(&"tune", rig)  # perf-lint: allow dynamic_call gs-player-char 136 API, once per rig
		return
	rig.arm_girth = 0.8
	rig.forearm_taper = 0.8
	rig.reach_extend_max = 0.7
	rig.sleeve_smooth_levels = 2
	if &"swap_ease" in rig:  # gs-player-char 71
		rig.swap_ease = 0.15


# hot-script: an addon version lookup through GSAddonApi and ResourceLoader, no math or loop
static func shared_fit_available() -> bool:
	return held_arms_available() and GSAddonApi.build_level("gs_player_char") >= SHARED_FIT_LEVEL


## `cl_viewarms_held 1` (the default; 0 for the view model's own arms): the survivor's arms hold the weapon where the view model measured its grip, in place of
## the view model's own hands.
func _on_hands_reached(anchor: Node3D, grip: Vector3, fore: Vector3, pose: StringName) -> void:
	if _held_arms_script == null:
		_held_arms_script = load(HELD_ARMS_SCRIPT)
	_held_pose = pose
	# The gun is drawn metres away and the arms at life size: without this the arms draw over all of it and hide a pistol.
	if GSAddonApi.build_level("gs_player_char") >= DRAWN_DEPTH_LEVEL:
		view_arms.draw_depth = _held_arms_script.call(&"drawn_depth", anchor)  # perf-lint: allow dynamic_call gs-player-char 135 API
	var own := _held_medieval.grip(anchor)
	if own != null:
		_held_grip = own
		return
	_held_grip = _held_arms_script.call(&"grip_for", _held_grip, anchor, grip, fore, pose)


## A fresh grip for each weapon: a medieval one's axes must not outlive it into a gun's.
func _on_model_ready(id: StringName, weapon: Node3D) -> void:
	_held_grip = null
	_held_medieval.hold(id, weapon)


## Takes [param model]'s hands for the held arms and sizes its hands frame for them, when this shell has them.
# hot-script: runs once, when the view model is made; connects signals
func _take_held_hands(model: Node3D) -> void:
	if not held_arms_available():
		return
	model.connect(&"hands_reached", _on_hands_reached)
	model.connect(&"model_ready", _on_model_ready)
	load(HELD_ARMS_SCRIPT).call(&"fit_view_model", model)  # perf-lint: allow dynamic_call gs-player-char 64 API, once per weapon


## Whether this shell's gs-player-char has the held view arms.
static func held_arms_available() -> bool:
	return GSAddonApi.build_level("gs_player_char") >= HELD_ARMS_LEVEL and ResourceLoader.exists(HELD_ARMS_SCRIPT)


# hot-script: one local view: flag tests and calls into the view model and gs-player-char's GDScript, no loop
func _present_held_hands() -> void:
	var opted := cl_viewarms_held and held_arms_available()
	if view_model != null and is_instance_valid(view_model):
		view_model.show_arms = not opted

	var want := opted and _held_grip != null and player.is_alive() and not third_person \
		and not is_spectating() and _end_weight < 0.3 and (view_model == null or (view_model.visible and not _scope_hides_hands()))
	if want != _held_on:
		_held_on = want
		if not want:
			_held_grip = null
	view_arms.set_held(_held_grip if want else null)
	# The gun sits and shrinks to the arms as Fatal Contact's does: at its authored depth, nearer down the sights.
	if want and shared_fit_available():
		_held_arms_script.call(&"size_model", view_arms, view_model, view_model.aim_fraction(), _held_pose)  # perf-lint: allow dynamic_call gs-player-char 136 API


## Looked through a scope the view model puts its gun and hands away; the held arms go with them, or they hold nothing
## across the lens.
# hot-script: asks the GDScript view model three yes/no questions, nothing to compute
func _scope_hides_hands() -> bool:
	return view_model.is_scoped() or view_model.scope_picture_up() or view_model.arms_hidden_by_scope()
