extends GSGameCheckSuite

const ZzConfig := preload("../game/zz_config.gd")
const ZzNpcs := preload("../game/zz_npcs.gd")
const ZzPacks := preload("../game/zz_packs.gd")
const ZzZombieBody := preload("../npcs/zz_zombie_body.gd")
const ZzZombieView := preload("../npcs/zz_zombie_view.gd")
const GaitSoles := preload("../tools/gait_soles.gd")

## How a zombie moves: the locomotion style is chosen from the speed it really has, so a
## zombie at a walking or slow chasing pace shambles and only one at running pace runs.

const SECTIONS := 9
const CHECKS := 137
## The least a standing zombie's knees are open (degrees, 180 is straight) and its hips are high (of the rest pose's).
const STAND_KNEE_MIN := 160.0
const STAND_HIP_MIN := 0.95
const STEP := 1.0 / 30.0
## A sole lower than this (m) is standing; how fast it may then slide (m/s, median) and how deep it may sink (m).
const SOLE_DOWN := 0.04
const SLIDE_MAX := 0.5
## The rider's and the leaper's standing foot also holds in its worst tenth of samples (m/s): their slide hid under the median.
const SLIDE_P90_MAX := 1.0
## The most ground one gait cycle (two steps) of theirs covers, in body heights: past it the legs are thrown into splits.
const CYCLE_HEIGHTS_MAX := 2.0
## ... and the leaper's and the rider's at a sprint, whose small bodies made the common limit's strides look like bounds.
const RUN_CYCLE_HEIGHTS_MAX := 1.6
const SUNK_MAX := -0.04
## The most a head goes up and down over the steps (m).
const BOB_MAX := 0.15
## The fastest a foot goes against its body, of the ground speed: a swing that waits too long, or a foot put down again elsewhere, is thrown.
const THROW_MAX := 3.2

var _sections_entered := 0
var _sections_finished := 0
## Of the last _footing: the slide's 90th percentile (m/s) and the gait cycle in body heights.
var _slide_p90 := INF
var _cycle_heights := INF


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	ZzPacks.root = "res://addons"
	ZzPacks.scan()
	print("zombiezone gait")
	print("")
	_test_bands()
	_test_view()
	_test_feet()
	_test_speeds()
	_test_looks()
	_test_poses()
	_test_footing()
	_test_standing()
	_test_climbs()
	await get_tree().process_frame
	_report_sections(_sections_entered, _sections_finished, SECTIONS, CHECKS)


func _test_bands() -> void:
	_sections_entered += 1
	print("the style follows the speed, with a margin so the edge does not flicker")
	var shamble := ZzZombieView.GAIT_SHAMBLE
	var run := ZzZombieView.GAIT_RUN
	_check(ZzZombieView.gait_for(1.1, run) == shamble, "a walking pace shambles")
	_check(ZzZombieView.gait_for(2.2, run) == shamble, "a slow chase shambles")
	_check(ZzZombieView.gait_for(6.3, shamble) == run, "a sprint runs")
	_check(ZzZombieView.gait_for(2.9, shamble) == shamble and ZzZombieView.gait_for(2.9, run) == run, "between the bands it keeps what it did")
	_check(ZzZombieView.gait_for(4.0, shamble, {"shamble_below": 4.5, "run_from": 5.0}) == shamble, "a kind's own gait moves the bands")
	_sections_finished += 1


## Drives a real view along the ground the way the brain does: RUN as the state, whatever the pace.
func _drive(speed: float, seconds: float, variant: int = 3) -> ZzZombieView:
	var view := ZzZombieView.new()
	add_child(view)
	view.build(ZzNpcs.COMMON, variant)

	for i in int(seconds / STEP):
		view.global_position = Vector3(speed * STEP * float(i), 0.0, 0.0)
		view.present(STEP, ZzZombieBody.Anim.RUN, 0)

	return view


func _test_view() -> void:
	_sections_entered += 1
	print("a common told to RUN at a walking pace draws the shamble; at a run it draws the run")
	var slow := _drive(1.1, 1.5)
	_check(slow._gait == ZzZombieView.GAIT_SHAMBLE, "at 1.1 m/s the gait is the shamble")
	_check(slow._clip in [&"walk", ZzZombieView.UAL_FOR[&"walk"]], "at 1.1 m/s the clip is the walk, not the run cycle slowed down")
	_check(slow._shamble > 0.95, "the shamble pose is fully applied")
	var chase := _drive(2.2, 1.5)
	_check(chase._gait == ZzZombieView.GAIT_SHAMBLE and chase._clip in [&"walk", ZzZombieView.UAL_FOR[&"walk"]], "at the slow chase speed (2.2 m/s) it still shambles")
	var fast := _drive(6.3, 1.5)
	_check(fast._gait == ZzZombieView.GAIT_RUN, "at 6.3 m/s the gait is the run")
	_check(fast._clip in [&"run_arms", ZzZombieView.UAL_FOR[&"run_arms"]], "at 6.3 m/s the clip is the run cycle")
	_check(fast._shamble < 0.01, "the shamble pose is gone at a run")

	for view: ZzZombieView in [slow, chase, fast]:
		view.queue_free()

	_sections_finished += 1


## The height of the lowest point of either sole (floor 0) over a walk, as [min, max].
func _foot_band(kind: StringName, speed: float) -> Vector2:
	var view := ZzZombieView.new()
	add_child(view)
	view.build(kind, 1)
	var soles: Array = GaitSoles.of(view)
	var band := Vector2(99.0, -99.0)

	for i in 150:
		view.global_position = Vector3(speed * STEP * float(i), 0.0, 0.0)
		# Every step here is inside one process frame, which the leg turn limit would read as one frame's turn for the whole walk.
		view._bone_prev.clear()
		view.present(STEP, ZzZombieBody.Anim.RUN, 0)

		if i < 45:
			continue

		var low := 99.0

		for sole: Array in soles:
			for point in GaitSoles.world(view._skeleton, sole):
				low = minf(low, point.y)

		band = Vector2(minf(band.x, low), maxf(band.y, low))

	view.queue_free()
	return band


func _test_feet() -> void:
	_sections_entered += 1
	print("a walking zombie's planted foot stays on the floor, and none sinks through it")
	for kind: StringName in [ZzNpcs.COMMON, ZzNpcs.BRUTE]:
		var slow := _foot_band(kind, 1.1)
		var chase := _foot_band(kind, 2.2)
		var detail := "1.1 m/s %s, 2.2 m/s %s" % [slow, chase]
		_check(maxf(slow.y, chase.y) < 0.08, "%s: a foot is always within 8 cm of the floor while walking (none floats)" % kind, detail)
		_check(minf(slow.x, chase.x) > -0.1, "%s: no foot sinks more than 10 cm under the floor while walking" % kind, detail)
		var sprint := _foot_band(kind, 6.3)
		_check(sprint.x > -0.1, "%s: no foot sinks more than 10 cm under the floor at a sprint (6.3 m/s)" % kind, "6.3 m/s %s" % sprint)
		var gaps := _foot_gaps(kind)
		_check(gaps.x < 0.1, "%s: a walking foot stays on its leg" % kind, "walk, then run: %s m" % gaps)
		_check(gaps.y < 0.05, "%s: a running foot stays on its leg" % kind, "walk, then run: %s m" % gaps)
	# A tall body covers more ground a step: at its own top speed it jogs, where the sprint clip held to its lowest rate skated.
	var brute := ZzZombieView.new()
	add_child(brute)
	brute.build(ZzNpcs.BRUTE, 1)
	for i in 45:
		brute.global_position = Vector3(6.1 * STEP * float(i), 0.0, 0.0)
		brute.present(STEP, ZzZombieBody.Anim.RUN, 0)
	_check(brute._clip == &"ual_jog", "a brute at 6.1 m/s jogs", "%s" % brute._clip)
	brute.queue_free()
	_sections_finished += 1


## The furthest a foot bone (which the foot's mesh follows, and hangs from Root) is from the ankle of its leg over a walk, then the same
## after the body breaks into a run: a foot seated by the shamble must not be left behind by the next clip.
func _foot_gaps(kind: StringName) -> Vector2:
	var view := ZzZombieView.new()
	add_child(view)
	view.build(kind, 1)
	var skeleton: Skeleton3D = view._skeleton
	var gaps := Vector2.ZERO
	var at := 0.0

	for i in 300:
		var running := i >= 150
		at += (6.3 if running else 1.1) * STEP
		view.global_position = Vector3(at, 0.0, 0.0)
		view.present(STEP, ZzZombieBody.Anim.RUN, 0)

		if i < 45 or (running and i < 240):
			continue

		for leg: Array in view._leg_chains():
			var ankle: Vector3 = GSHumanoidIk.global_pose(skeleton, leg[1]) * (leg[2] as Vector3)
			var gap := (skeleton.global_basis * (ankle - GSHumanoidIk.global_pose(skeleton, leg[5]).origin)).length()

			if running:
				gaps.y = maxf(gaps.y, gap)
			else:
				gaps.x = maxf(gaps.x, gap)

	view.queue_free()
	return gaps


func _test_speeds() -> void:
	_sections_entered += 1
	print("the game's own speeds land in the right band")
	var c := ZzConfig.new()
	var below: float = ZzZombieView.GAIT["shamble_below"]
	var from: float = ZzZombieView.GAIT["run_from"]
	_check(c.common_walk_speed < below, "the walking speed is a shamble")
	_check(ZzNpcs.common_chase_speed(c, 0, false) < below, "the base chase speed is a shamble")
	_check(ZzNpcs.common_chase_speed(c, 0, true) >= from, "a runner's speed is a run")
	_check(c.common_run_speed >= from, "the full run speed is a run")
	_sections_finished += 1


func _test_looks() -> void:
	_sections_entered += 1
	var common := ZzZombieView.shamble_numbers(ZzZombieView.look_for(&"common", 0))
	var brute := ZzZombieView.shamble_numbers(ZzZombieView.look_for(&"brute", 0))
	_check(common["swing"] == ZzZombieView.SHAMBLE["swing"], "a look without its own numbers gets the defaults")
	_check(brute["stoop"] != common["stoop"], "the brute has its own stoop")
	_check(float(brute["drag"]) > float(common["drag"]), "the brute drags less than the common: a heavy lurch, not a limp")
	_check(float(common["swing"]) < 1.0 and float(common["drag"]) < float(common["swing"]), "the common's stride is cut short and the dragged leg is cut further")
	_check(not ZzZombieView.SHAMBLE.is_empty() and float(ZzZombieView.SHAMBLE["stoop"]) == float(common["stoop"]), "the defaults are not overwritten by a look")
	_sections_finished += 1


## Every bone's pose rotation, so a pose that writes none of them shows as an empty difference.
func _snapshot(view: ZzZombieView) -> Array:
	var out: Array = []

	for i in view._skeleton.get_bone_count():
		out.append(view._skeleton.get_bone_pose_rotation(i))

	return out


func _moved(view: ZzZombieView, before: Array) -> int:
	var n := 0

	for i in before.size():
		if not (before[i] as Quaternion).is_equal_approx(view._skeleton.get_bone_pose_rotation(i)):
			n += 1

	return n


## A pose that pitches a bone the view never found does nothing; each one must move a limb.
func _test_poses() -> void:
	_sections_entered += 1
	print("each attack pose moves bones")
	var cases := [
		[&"common", &"_pose_ground_strike"], [&"crawler", &"_pose_lunge"], [&"crawler", &"_pose_reach"],
		[&"rider", &"_pose_hold"], [&"strangler", &"_pose_hold"], [&"ram", &"_pose_hold"], [&"leaper", &"_pose_hold"],
		[&"strangler", &"_pose_reel"], [&"leaper", &"_pose_leap"], [&"brute", &"_pose_leap"],
	]

	for c in cases:
		var view := ZzZombieView.new()
		add_child(view)
		view.build(c[0], 2)
		view.present(STEP, ZzZombieBody.Anim.IDLE, 0)
		view._strike_phase = ZzZombieView.HIT_AT + 0.05
		# present() leaves a body that is not kneeling at _kneel 0, where the kneel eases in from the clip's own pose and moves nothing; the
		# poses are checked at the settled kneel (_kneel 1), which is what a strike_down holds a moment after it starts.
		view._kneel = 1.0
		var before := _snapshot(view)
		view.call(c[1])
		var arms := 0

		for bone in ["UpperArm.L", "UpperArm.R", "UpperLeg.L", "UpperLeg.R"]:
			var index: int = view._limbs.get(bone, -1)
			arms += 1 if index >= 0 and not (before[index] as Quaternion).is_equal_approx(view._skeleton.get_bone_pose_rotation(index)) else 0

		_check(_moved(view, before) > 0 and arms > 0, "%s %s moves a limb" % [c[0], c[1]], "%d bones, %d limbs" % [_moved(view, before), arms])
		view.queue_free()

	_sections_finished += 1


## How a walking or running body's shoes meet the ground, straight or turning: x the deepest sole (m), y the median slide (m/s) of
## the sole that carries it, z how far the head goes up and down (m), w the fastest an ankle goes against its body (m/s). Run at 30 Hz past a second of settling, as the measure tool does.
func _footing(kind: StringName, speed: float, turn: float) -> Vector4:
	var view := ZzZombieView.new()
	add_child(view)
	view.build(kind, 1)
	var soles: Array = GaitSoles.of(view)

	if soles.any(func(sole: Array) -> bool: return (sole[1] as Array).is_empty()):
		# Nothing to measure is a failure of every target, never a pass.
		view.queue_free()
		return Vector4(-INF, INF, INF, INF)

	var sunk := 0.0
	var slides: Array[float] = []
	var prior := PackedVector3Array()
	var head := view._skeleton.find_bone("Head")
	var top := -INF
	var bottom := INF
	var thrown := 0.0
	var ankles := PackedVector3Array()

	for i in 150:
		view.rotation.y += turn * STEP
		view.global_position += -view.global_basis.z * speed * STEP
		view._bone_prev.clear()
		view.present(STEP, ZzZombieBody.Anim.RUN, 0)
		var now := PackedVector3Array()

		for sole: Array in soles:
			now.append_array(GaitSoles.world(view._skeleton, sole))

		var legs := GaitSoles.ankles(view)

		if i >= 45:
			for a in legs.size():
				thrown = maxf(thrown, legs[a].distance_to(ankles[a]) / STEP)

			var height := (view._skeleton.global_transform * view._skeleton.get_bone_global_pose(head)).origin.y
			top = maxf(top, height)
			bottom = minf(bottom, height)
			var low := 0

			for p in now.size():
				low = p if now[p].y < now[low].y else low

			sunk = minf(sunk, now[low].y)

			if now[low].y < SOLE_DOWN and prior[low].y < SOLE_DOWN:
				var d := now[low] - prior[low]
				slides.append(Vector2(d.x, d.z).length() / STEP)

		prior = now
		ankles = legs

	slides.sort()
	_slide_p90 = slides[int(0.9 * float(slides.size() - 1))] if not slides.is_empty() else INF
	_cycle_heights = view._cycle_metres() / float(view._look.get("height", 1.75))
	view.queue_free()
	return Vector4(sunk, slides[slides.size() / 2] if not slides.is_empty() else INF, top - bottom, thrown)


## A standing shoe neither skates nor sinks and a head does not bounce, at each kind's own speeds: [kind, speed, turn, the targets it
## does not meet yet]. An unmet target is printed as OPEN with its number, never counted as a pass; take it off the list once met.
func _test_footing() -> void:
	_sections_entered += 1
	print("shoes stand still on the ground")
	var cases := [
		[&"common", 2.4, 0.0, []],
		[&"common", 5.0, 0.0, []],
		[&"common", 5.0, 1.5, []],
		[&"brute", 3.4, 0.0, []],
		[&"brute", 6.1, 0.0, []],
		[&"rider", 2.2, 0.0, []],
		[&"rider", 7.0, 0.0, []],
		[&"leaper", 7.4, 0.0, []],
	]

	for c: Array in cases:
		var got := _footing(c[0], c[1], c[2])
		var what := "%s at %.1f m/s%s" % [c[0], c[1], ", turning" if c[2] != 0.0 else ""]
		_footing_target(c[3], "slide", got.y < SLIDE_MAX, "%s: a standing foot does not skate" % what, "%.2f m/s" % got.y)
		_footing_target(c[3], "sole", got.x > SUNK_MAX, "%s: no shoe sinks into the floor" % what, "%.3f m" % got.x)
		_footing_target(c[3], "head", got.z < BOB_MAX, "%s: its head does not bounce" % what, "%.2f m" % got.z)
		_footing_target(c[3], "thrown", got.w < THROW_MAX * float(c[1]), "%s: no foot is thrown" % what, "%.1f m/s" % got.w)

	# The pack's two runners, at their stalking (or riding) pace and at the run.
	for c: Array in [[&"rider", 3.4], [&"rider", 7.0], [&"leaper", 3.4], [&"leaper", 7.4]]:
		var got := _footing(c[0], c[1], 0.0)
		var what := "%s at %.1f m/s" % [c[0], c[1]]
		_check(_slide_p90 < SLIDE_P90_MAX, "%s: nor in its worst tenth" % what, "%.2f m/s" % _slide_p90)
		_check(_cycle_heights < CYCLE_HEIGHTS_MAX, "%s: its strides are not splits" % what, "%.2f heights" % _cycle_heights)

		if c[0] == &"leaper" and c[1] < 7.0:
			_check(got.y < SLIDE_MAX, "%s: a standing foot does not skate" % what, "%.2f m/s" % got.y)
			_check(got.x > SUNK_MAX, "%s: no shoe sinks into the floor" % what, "%.3f m" % got.x)

	# The leaper's slow crawl, under its `shamble_below`: its feet step over the floor instead of being towed along it.
	for speed: float in [0.8, 1.2, 1.5]:
		var got := _footing(&"leaper", speed, 0.0)
		var what := "leaper crawling at %.1f m/s" % speed
		_check(got.y < SLIDE_MAX, "%s: its toes do not drag" % what, "%.2f m/s" % got.y)
		_check(_slide_p90 < SLIDE_P90_MAX, "%s: nor in their worst tenth" % what, "%.2f m/s" % _slide_p90)
		_check(got.x > SUNK_MAX, "%s: no shoe sinks into the floor" % what, "%.3f m" % got.x)

	for c: Array in [[&"rider", 7.0], [&"leaper", 7.4]]:
		var _got := _footing(c[0], c[1], 0.0)
		_check(_cycle_heights < RUN_CYCLE_HEIGHTS_MAX, "%s at %.1f m/s: its stride is not a bound" % [c[0], c[1]], "%.2f heights" % _cycle_heights)

	_sections_finished += 1


func _test_standing() -> void:
	_sections_entered += 1
	print("a zombie that stops stands on its legs, not in a crouch")

	for native: bool in [true, false]:
		ZzZombieView.native_legs = native
		var legs_by := "native" if native else "script"
		for kind: StringName in [&"common", &"brute", &"spitter", &"rider"]:
			var view := ZzZombieView.new()
			add_child(view)
			view.build(kind, 3)
			var skeleton := view._skeleton
			var legs: Array = view._leg_chains()
			var rest_hip := skeleton.get_bone_global_rest(int(legs[0][0])).origin.y
			var knee := 180.0
			var hip := INF

			for i in int(1.0 / STEP):
				view.global_position = Vector3(1.1 * STEP * float(i), 0.0, 0.0)
				view._bone_prev.clear()
				view.present(STEP, ZzZombieBody.Anim.RUN, 0)

			# Seven seconds standing, the longest one was seen crouched; the first second is the stop easing in.
			for i in int(8.0 / STEP):
				view._bone_prev.clear()
				view.present(STEP, ZzZombieBody.Anim.IDLE, 0)

				if i * STEP < 1.0:
					continue

				for leg: Array in legs:
					var top := skeleton.get_bone_global_pose(int(leg[0])).origin
					var middle := skeleton.get_bone_global_pose(int(leg[1])).origin
					var ankle: Vector3 = skeleton.get_bone_global_pose(int(leg[1])) * (leg[2] as Vector3)
					knee = minf(knee, rad_to_deg((top - middle).angle_to(ankle - middle)))
					hip = minf(hip, top.y / rest_hip)

			_check(knee >= STAND_KNEE_MIN, "%s standing keeps its knees open (%s legs)" % [kind, legs_by], "%.0f deg" % knee)
			_check(hip >= STAND_HIP_MIN, "%s standing keeps its hips up (%s legs)" % [kind, legs_by], "%.2f of rest" % hip)
			var idle := view._anim.get_animation(view._qualified(view._clip))
			_check(idle.loop_mode != Animation.LOOP_NONE, "%s standing keeps breathing (%s legs)" % [kind, legs_by], "%s plays once and freezes" % view._clip)
			view.queue_free()

	ZzZombieView.native_legs = true

	_sections_finished += 1


## Ramps and steps keep the gait, a ladder is climbed limb over limb, and a turn on the spot does not cross the feet.
func _test_climbs() -> void:
	_sections_entered += 1
	print("going up and down: a ramp or a step keeps the gait, a ladder is climbed, a turn keeps the feet apart")

	# [what, ground speed, rise a second, height of a step taken once a second]
	for c: Array in [["up a ramp", 5.4, 3.1, 0.0], ["down a ramp", 5.4, -3.1, 0.0], ["up steps", 1.1, 0.0, 0.3], ["up tall steps", 4.0, 0.0, 0.45]]:
		var view := ZzZombieView.new()
		add_child(view)
		view.build(&"common", 1)
		var popped := 0

		for i in 120:
			var t := float(i) * STEP
			view.global_position = Vector3(0.0, float(c[2]) * t + float(c[3]) * floorf(t), -float(c[1]) * t)
			view.present(STEP, ZzZombieBody.Anim.RUN, 0)
			popped += 1 if view._want_clip == &"jump_idle" else 0

		_check(popped == 0, "%s at %.1f m/s keeps its gait clip" % [c[0], c[1]], "%d of 120 frames in the jump pose" % popped)
		view.queue_free()

	var faller := ZzZombieView.new()
	add_child(faller)
	faller.build(&"common", 1)
	var fell := 0

	for i in 30:
		faller.global_position = Vector3(0.0, -10.0 * float(i * i) * STEP * STEP, -2.0 * float(i) * STEP)
		faller.present(STEP, ZzZombieBody.Anim.RUN, 0)
		fell += 1 if faller._want_clip == &"jump_idle" else 0

	_check(fell > 10, "a drop off a ledge still takes the jump pose", "%d of 30 frames" % fell)
	faller.queue_free()
	_test_ladder()
	_test_half_turn()
	_test_knees()
	_sections_finished += 1


func _test_ladder() -> void:
	for kind: StringName in [&"common", &"brute"]:
		var view := ZzZombieView.new()
		add_child(view)
		view.build(kind, 1)
		var low := PackedFloat32Array([INF, INF, INF, INF])
		var high := PackedFloat32Array([-INF, -INF, -INF, -INF])
		var apart := 0.0
		var jumping := 0

		for i in 120:
			view.global_position = Vector3(0.0, 3.0 * float(i) * STEP, 0.0)
			view._bone_prev.clear()
			view.present(STEP, ZzZombieBody.Anim.RUN, 0)

			if i < 15:
				continue

			jumping += 1 if view._want_clip == &"jump_idle" else 0
			var at: Array[float] = []

			for b in 4:
				var y := _ankle_of(view, b).y if b < 2 else _tip_of(view, "LowerArm.L" if b == 2 else "LowerArm.R").y
				low[b] = minf(low[b], y)
				high[b] = maxf(high[b], y)
				at.append(y)

			apart = maxf(apart, absf(at[0] - at[1]))

		var foot := minf(high[0] - low[0], high[1] - low[1])
		var arm := minf(high[2] - low[2], high[3] - low[3])
		_check(jumping == 0, "%s on a ladder is not in the jump pose" % kind, "%d frames" % jumping)
		_check(foot >= 0.15 and apart >= 0.15, "%s on a ladder steps up it" % kind, "feet travel %.2f m, %.2f m apart" % [foot, apart])
		_check(arm >= 0.15, "%s on a ladder reaches hand over hand" % kind, "forearms travel %.2f m" % arm)
		view.queue_free()


func _test_half_turn() -> void:
	for native: bool in [true, false]:
		ZzZombieView.native_legs = native
		var view := ZzZombieView.new()
		add_child(view)
		view.build(&"common", 1)
		var worst := INF

		for i in 90:
			view.rotation.y = PI * clampf(float(i - 15) * STEP / 2.0, 0.0, 1.0)
			view._bone_prev.clear()
			view.present(STEP, ZzZombieBody.Anim.IDLE, 0)
			worst = minf(worst, _ankle_of(view, 0).x - _ankle_of(view, 1).x) if i >= 5 else worst

		var legs: Array = view._leg_chains()
		var rest := (legs[0][3] as Vector3).x - (legs[1][3] as Vector3).x
		_check(worst * signf(rest) >= absf(rest) * 0.5, "a half turn on the spot keeps the feet apart (%s legs)" % ("native" if native else "script"),
				"%.2f m at the narrowest, %.2f at rest" % [worst, rest])
		view.queue_free()

	ZzZombieView.native_legs = true


func _test_knees() -> void:
	# Knees bend forward and the chest is not folded, walking and running.
	for c: Array in [[&"common", 1.1], [&"common", 6.3], [&"brute", 1.1], [&"spitter", 1.1], [&"rider", 6.3]]:
		var view := ZzZombieView.new()
		add_child(view)
		view.build(c[0], 1)
		var back := 0.0
		var lean := 0.0

		for i in 120:
			view.global_position = Vector3(0.0, 0.0, -float(c[1]) * float(i) * STEP)
			view._bone_prev.clear()
			view.present(STEP, ZzZombieBody.Anim.RUN, 0)

			if i < 30:
				continue

			for side: String in [".L", ".R"]:
				var hip := _joint_of(view, "UpperLeg" + side)
				var knee := _joint_of(view, "LowerLeg" + side)
				var ankle := _ankle_of(view, 0 if side == ".L" else 1)
				var share := clampf(inverse_lerp(hip.y, ankle.y, knee.y), 0.0, 1.0)
				back = minf(back, knee.z - lerpf(hip.z, ankle.z, share))

			var chest := _joint_of(view, "Head") - _joint_of(view, "UpperLeg.L")
			lean = maxf(lean, rad_to_deg(atan2(chest.z, chest.y)))

		_check(back >= -0.04, "%s at %.1f m/s bends its knees forward" % [c[0], c[1]], "%.2f m backward at worst, chest %.0f deg forward" % [back, lean])
		view.queue_free()


## Where a bone starts, in the skeleton's space (the kit faces +Z).
func _joint_of(view: ZzZombieView, bone: String) -> Vector3:
	var index: int = view._bones.get(StringName(bone), view._limbs.get(bone, view._skeleton.find_bone(bone)))
	return view._skeleton.get_bone_global_pose(index).origin if index >= 0 else Vector3.ZERO


## Where a bone ends: its first child's joint; [param rest] the rest pose's.
func _tip_of(view: ZzZombieView, bone: String) -> Vector3:
	var index: int = view._bones.get(StringName(bone), view._limbs.get(bone, -1))

	if index < 0:
		return Vector3.ZERO

	var children := view._skeleton.get_bone_children(index)
	var end: int = children[0] if not children.is_empty() else index
	return view._skeleton.get_bone_global_pose(end).origin


func _ankle_of(view: ZzZombieView, side: int) -> Vector3:
	var leg: Array = view._leg_chains()[side]
	return view._skeleton.get_bone_global_pose(int(leg[1])) * (leg[2] as Vector3)


func _footing_target(open: Array, id: String, met: bool, what: String, detail: String) -> void:
	if open.has(id):
		print("  OPEN  %s: %s, %s" % [what, detail, "met" if met else "not met"])
		return

	_check(met, what, detail)
