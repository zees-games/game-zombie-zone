extends "zz_zombie_view_fade.gd"

## A zombie's legs: the leg chains, the pelvis, feet held to the floor and the shamble's planted steps. The layer under zz_zombie_view_hits.gd.

func _qualified(clip: StringName) -> StringName:
	return StringName("zz/" + String(clip))


## The leg chains of [member _legs], found once per body; empty when a bone is missing.
func _leg_chains() -> Array:
	if _legs.is_empty() and _skeleton != null:
		for side in [".L", ".R"]:
			var upper: int = _limbs.get("UpperLeg" + side, -1)
			var lower: int = _limbs.get("LowerLeg" + side, -1)
			var foot: int = _limbs.get("Foot" + side, -1)
			if upper < 0 or lower < 0 or foot < 0:
				_legs.clear()
				break
			var rest := _skeleton.get_bone_global_rest(foot).origin
			var ankle := _skeleton.get_bone_global_rest(lower).affine_inverse() * rest
			var length := _skeleton.get_bone_rest(lower).origin.length() + ankle.length()
			# The sole's two ends (heel under the ankle, toe ahead of it), in the foot bone's own space.
			var back := _skeleton.get_bone_global_rest(foot).affine_inverse()
			var heel := back * Vector3(rest.x, 0.0, rest.z - length * HEEL_PER_LEG)
			var toe := back * Vector3(rest.x, 0.0, rest.z + length * TOE_PER_LEG)
			_legs.append([upper, lower, ankle, rest, length, foot, heel, toe])
	return _legs


## Moves the bone the thighs hang from by [param up] (skeleton space) from the clip's key of it, or
## its rest when the clip keys none: an earlier clip's key otherwise stays and sinks the legs.
func _lift_pelvis(up: Vector3) -> void:
	var pelvis := _skeleton.get_bone_parent(int(_legs[0][0]))
	var above := _skeleton.get_bone_parent(pelvis)
	var base := _skeleton.get_bone_rest(pelvis).origin
	var playing := _anim.get_animation(_qualified(_clip)) if _anim != null and _anim.has_animation(_qualified(_clip)) else null
	if playing != null:
		var t := pelvis_track(playing, _skeleton.get_bone_name(pelvis))
		if t >= 0:
			base = playing.position_track_interpolate(t, _anim.current_animation_position)
	if above >= 0:
		up = GSHumanoidIk.global_pose(_skeleton, above).basis.inverse() * up
	_skeleton.set_bone_pose_position(pelvis, base + up)


## The position track of [param bone] in [param clip], or -1: found once per clip and bone, since
## scanning a clip's tracks by path on every posed frame was much of a shambling body's pose cost.
static func pelvis_track(clip: Animation, bone: String) -> int:
	var by_bone: Dictionary = _pelvis_tracks.get(clip, {})
	if by_bone.has(bone):
		return int(by_bone[bone])
	var found := -1
	var suffix := ":" + bone
	for t in clip.get_track_count():
		if clip.track_get_type(t) == Animation.TYPE_POSITION_3D and String(clip.track_get_path(t)).ends_with(suffix):
			found = t
			break
	by_bone[bone] = found
	_pelvis_tracks[clip] = by_bone
	return found


## Whether the playing clip keys [param bone]'s rotation. A bone it leaves alone keeps what the last pose wrote, so a pose that
## turns it from its current rotation each frame turns it further every frame instead of holding one angle.
func _clip_keys_rotation(bone: int) -> bool:
	if _anim == null or not _anim.has_animation(_qualified(_clip)):
		return false
	var clip := _anim.get_animation(_qualified(_clip))
	var name := "rot:" + _skeleton.get_bone_name(bone)
	var by_bone: Dictionary = _pelvis_tracks.get(clip, {})
	if not by_bone.has(name):
		var found := false
		var suffix := ":" + name.substr(4)
		for t in clip.get_track_count():
			if clip.track_get_type(t) == Animation.TYPE_ROTATION_3D and String(clip.track_get_path(t)).ends_with(suffix):
				found = true
				break
		by_bone[name] = found
		_pelvis_tracks[clip] = by_bone
	return bool(by_bone[name])


## A standing clip's legs: the bone the thighs hang from back on the clip's key (or rest), then
## each ankle the clip puts under the floor bent up onto it, the hips left where the clip has them.
func _ground_feet() -> void:
	if _leg_chains().is_empty():
		return
	_lift_pelvis(Vector3.ZERO)
	var still := _speed < START_SPEED
	if not still or _hold.size() != _legs.size():
		_hold.clear()
		_hold.resize(_legs.size())
		_hold.fill(Vector3.INF)
	var to_world := _skeleton.global_transform
	for i in _legs.size():
		var leg: Array = _legs[i]
		var ankle := GSHumanoidIk.global_pose(_skeleton, leg[1]) * (leg[2] as Vector3)
		var floor_y := (leg[3] as Vector3).y
		# A body standing still keeps a foot the clip has down where it first stood, instead of letting the clip's sway drag it.
		if still and ankle.y < floor_y + HOLD_HEIGHT:
			if _hold[i] == Vector3.INF:
				_hold[i] = to_world * Vector3(ankle.x, floor_y, ankle.z)
			var target := to_world.affine_inverse() * _hold[i]
			var hip := GSHumanoidIk.global_pose(_skeleton, leg[0]).origin
			if Vector2(target.x - hip.x, target.z - hip.z).length() > float(leg[4]) * 0.8:
				_hold[i] = to_world * Vector3(ankle.x, floor_y, ankle.z)
				target = Vector3(ankle.x, floor_y, ankle.z)
			GSHumanoidIk.two_bone_to(_skeleton, leg[0], leg[1], leg[2], target, Vector3(0.0, 0.0, 1.0), 1.0)
			_set_foot(leg, 1.0)
			continue
		_hold[i] = Vector3.INF
		if ankle.y < floor_y:
			GSHumanoidIk.two_bone_to(_skeleton, leg[0], leg[1], leg[2], Vector3(ankle.x, floor_y, ankle.z), Vector3(0.0, 0.0, 1.0), 1.0)
		_set_foot(leg, 1.0)


const SEATED := 0.01
## The sole's reach ahead of the ankle and behind it, of the leg's length, measured on the bodies' own shoes: a toe taken too
## short stayed 13 cm under the floor through a whole step.
const TOE_PER_LEG := 0.5
const HEEL_PER_LEG := 0.12
## The least a stepping toe is ahead of its ankle, of the sole's reach.
const TOE_AHEAD := 0.3
## The clips whose legs the planted feet carry, and the phase of each at which its left foot lands.
const RUN_CLIPS := {&"ual_jog": 0.93, &"ual_sprint": 0.96, &"run_arms": 0.58, &"run": 0.58, &"attack_run": 0.58}
## The most a leg bone turns in a second through the shamble's IK (see _limit_leg_steps).
const LEG_TURN_DEG_PER_S := 1500.0
var _bone_prev := {}


## A kneeling pose's hips lowered until the lowest ankle is on the floor: the fixed drop of the pose leaves the feet of a tall or
## long-legged body (the historical monsters' trex and raptor) a third of a metre in the air.
func _seat_on_floor() -> void:
	var legs := _leg_chains()
	var hips: int = _bones.get(&"Hips", -1)
	if legs.is_empty() or hips < 0:
		return
	# The bone that carries the thighs: the hips when they are above the thigh, else the thigh's own parent.
	var mover := _skeleton.get_bone_parent(int(legs[0][0]))
	var walk := mover
	while walk >= 0:
		if walk == hips:
			mover = hips
			break
		walk = _skeleton.get_bone_parent(walk)
	var above := _skeleton.get_bone_parent(mover)
	# A few passes: the hips' own parent may be scaled or tilted, so one move can fall short of the drop it was asked for.
	for _pass in 4:
		var gap := INF
		for leg: Array in legs:
			var ankle := GSHumanoidIk.global_pose(_skeleton, leg[1]) * (leg[2] as Vector3)
			gap = minf(gap, ankle.y - (leg[3] as Vector3).y)
		if gap <= SEATED or is_inf(gap):
			return
		var down := Vector3(0.0, -gap, 0.0)
		if above >= 0:
			down = GSHumanoidIk.global_pose(_skeleton, above).basis.inverse() * down
		_skeleton.set_bone_pose_position(mover, _skeleton.get_bone_pose_position(mover) + down)


## The shamble's legs: each foot stands still on the floor for its stance and swings to its next
## step (gs-player-char's GSFootPlant over the clip's own phase), the hips lowered where a leg
## would not reach and both legs bent to their feet. Weighted by [member _legs_held].
func _plant_feet() -> void:
	var legs := _leg_chains()
	if legs.is_empty() or _anim == null:
		return
	_lift_pelvis(Vector3.ZERO)
	var length := maxf(_anim.current_animation_length, 0.01)
	var to_world := _skeleton.global_transform
	var to_skeleton := to_world.affine_inverse()
	var homes: Array[Vector3] = []
	var ahead := Vector3(0.0, 0.0, _hips_ahead(legs))
	for leg: Array in legs:
		homes.append(to_world * ((leg[3] as Vector3) + ahead))
	# The legs keep their own cadence, from the ground covered (see step_length), not the clip's: the real walk's stride at the
	# pace of a shamble is over a metre a step, further than a leg reaches, and playing the clip faster to shorten it popped the bones.
	var speed := maxf(_velocity.length(), 0.05)
	var stride := _cycle_metres()
	_plant.duty = run_duty(_pace()) if _running else walk_duty(_pace())
	# A planted foot's stance drifts duty * stride from where it landed; past `reach` it is re-planted (a visible skate).
	_plant.reach = maxf(0.6, _plant.duty * stride * 1.15)
	# A lifted foot clears the floor (LIFT, more on a taller body) before it moves forward, and lands from above it: a foot kept
	# low through its swing looks like a planted foot skating.
	_plant.lift = LIFT * maxf(1.0, float(_look.get("height", 1.75)) / 1.75)
	_plant.settle = SETTLE
	var feet := _plant.step(fposmod(_stride_phase, 1.0), homes, _velocity, stride / speed)
	var drop := _lean * LEAN_DROP * float(legs[0][4])
	for i in legs.size():
		var hip := GSHumanoidIk.global_pose(_skeleton, legs[i][0]).origin
		var gap := to_skeleton * feet[i] - hip
		var flat := Vector2(gap.x, gap.z).length()
		var longest := float(legs[i][4]) * 0.97
		if gap.length() > longest and flat < longest:
			drop = maxf(drop, -gap.y - sqrt(longest * longest - flat * flat))
	# A run's legs reach furthest at each landing and push-off; hips let up at once between them bounce a quarter of a metre a step.
	if _running:
		drop = maxf(drop, _drop_kept)
		_drop_kept = drop
	else:
		drop = minf(drop, WALK_DIP * float(legs[0][4]))
	if drop > 0.0:
		_lift_pelvis(Vector3(0.0, -drop * _legs_held, 0.0))
	for i in legs.size():
		var _reached := GSHumanoidIk.two_bone_to(_skeleton, legs[i][0], legs[i][1], legs[i][2], to_skeleton * feet[i], Vector3(0.0, 0.0, 1.0), _legs_held)
	_limit_leg_steps(legs)
	for leg: Array in legs:
		_set_foot(leg, _legs_held)


## The share of it the steps follow: all of it dips the toes at a sprint.
const HIPS_AHEAD_SHARE := 0.8


## How far a running common's clip carries its hips ahead of the spot its feet stand on at rest (behind it is negative): its steps
## are centred under the hips, or every stride is asked past the leg's reach at one end.
func _hips_ahead(legs: Array) -> float:
	if not _running or kind != &"common":
		return 0.0
	var ahead := 0.0
	for leg: Array in legs:
		ahead += GSHumanoidIk.global_pose(_skeleton, leg[0]).origin.z - (leg[3] as Vector3).z
	return HIPS_AHEAD_SHARE * ahead / legs.size()


## The foot bone hangs from Root, not from the shin, so it is carried to the ankle its leg reached, by [param weight]: left on the
## clip's key the feet walk off without the legs (over a metre on a brute, and the retargeted sprint's feet slid at the body's own
## pace). Then it is turned up about the ankle until neither end of its sole is under the floor.
func _set_foot(leg: Array, weight: float) -> void:
	var foot: int = leg[5]
	var ankle := GSHumanoidIk.global_pose(_skeleton, leg[1]) * (leg[2] as Vector3)
	var above := GSHumanoidIk.global_pose(_skeleton, _skeleton.get_bone_parent(foot))
	var gap := (ankle - GSHumanoidIk.global_pose(_skeleton, foot).origin) * weight
	_skeleton.set_bone_pose_position(foot, _skeleton.get_bone_pose_position(foot) + above.basis.inverse() * gap)
	for end: int in [6, 7]:
		var pose := GSHumanoidIk.global_pose(_skeleton, foot)
		var arm := pose * (leg[end] as Vector3) - pose.origin
		var reach := arm.length()
		var height := arm.y
		var flat := Vector2(arm.x, arm.z)
		if end == 7 and _legs_held > 0.01 and arm.z < TOE_AHEAD * reach:
			# A walking toe hangs down but never points back: lifted off the floor from there, it would flip end for end in one frame.
			flat.y = TOE_AHEAD * reach
			height = -sqrt(maxf(reach * reach - flat.length_squared(), 0.0))
		height = clampf(maxf(height, -pose.origin.y), -reach, reach)
		if reach < 0.001 or (is_equal_approx(height, arm.y) and is_equal_approx(flat.y, arm.z)):
			continue
		flat = flat.normalized() * sqrt(reach * reach - height * height)
		var turn := Quaternion(arm / reach, Vector3(flat.x, height, flat.y) / reach)
		var parent := above.basis.get_rotation_quaternion()
		_skeleton.set_bone_pose_rotation(foot, (parent.inverse() * turn * pose.basis.get_rotation_quaternion()).normalized())


## A planted foot's lift or landing can swing the IK's knee through most of a half turn in a frame or two (a short-legged body's
## reach runs out mid-step); each leg bone is let turn only so far a second, so that swing is a few frames' turn, not a pop.
func _limit_leg_steps(legs: Array) -> void:
	# The common infected's legs reach the floor as the plant expects; held back, its feet lag and skate.
	if kind == &"common" or _running:
		return
	var frame := Engine.get_process_frames()
	var most := deg_to_rad(LEG_TURN_DEG_PER_S) * get_process_delta_time()
	for leg: Array in legs:
		for k in 2:
			var bone: int = leg[k]
			var now := _skeleton.get_bone_pose_rotation(bone)
			var before: Array = _bone_prev.get(bone, [])
			if not before.is_empty() and int(before[1]) >= frame - 1 and _legs_held > 0.01:
				var turn := (before[0] as Quaternion).angle_to(now)
				if turn > most:
					now = (before[0] as Quaternion).slerp(now, most / turn)
					_skeleton.set_bone_pose_rotation(bone, now)
			_bone_prev[bone] = [now, frame]


## Share of a gait cycle a foot stands: over half in a walk, under half in a run, when both are off the floor between steps.
const WALK_DUTY := 0.6
## The most a walk lowers its hips for a leg to reach, of the leg's length: past it the trailing foot comes up instead.
const WALK_DIP := 0.12


## A brisk shamble stands on each foot for less of its step, so a leg is not asked past its reach at either end.
static func walk_duty(pace: float) -> float:
	return clampf(remap(pace, 1.2, 2.4, WALK_DUTY, 0.45), 0.45, WALK_DUTY)


static func run_duty(pace: float) -> float:
	return clampf(remap(pace, 2.5, 6.5, 0.5, 0.28), 0.2, WALK_DUTY)


## The ground speed as a 1.75 m body would feel it.
func _pace() -> float:
	return _speed * 1.75 / float(_look.get("height", 1.75))


## Metres of ground one gait cycle (two steps) covers. A running foot can only stay down while its leg still reaches it, so a run's
## cycle is what the leg covers in a stance over the share of the cycle that stance is.
func _cycle_metres() -> float:
	if not _running or _leg_chains().is_empty():
		return 2.0 * step_length(_speed, float(_look.get("height", 1.75)))
	var pace := _pace()
	var stance := float(_legs[0][4]) * _skeleton.global_basis.get_scale().y * clampf(remap(pace, 1.0, 6.0, 0.6, 1.05), 0.5, 1.1)
	return stance / run_duty(pace)


## Whether the planted feet carry the legs this frame: all of a shamble and all of a run, taken at once when the body sets off (a foot
## half on the clip, half on the floor, skates through the blend) and let go over a third of a second.
func _carry_legs(shambling: bool, delta: float) -> void:
	_running = RUN_CLIPS.has(_want_clip) and _speed > 0.2 and _legs_gone == 0 and not _leg_chains().is_empty()
	_legs_held = 1.0 if shambling or _running else move_toward(_legs_held, 0.0, delta * 3.0)
	if _want_clip == &"jump_idle":
		_legs_held = 0.0
	_drop_kept = move_toward(_drop_kept, 0.0, delta * DROP_EASE) if _running else 0.0
	_lean = move_toward(_lean, float(_look.get("run_lean", 0.0)) if _running else 0.0, delta * 3.0)


## How low a look with a `run_lean` runs: the chest pitched over its knees, the face up at what it chases.
var _lean := 0.0
## The hips' drop at a full lean, of the leg's length.
const LEAN_DROP := 0.22
## How far a run's hips are held down for its reach, and the metres a second they come back up.
var _drop_kept := 0.0
const DROP_EASE := 0.2


## Where in its loop a run's clip belongs for its legs and arms to swing with the planted feet.
func _clip_phase() -> float:
	return fposmod(_stride_phase + float(RUN_CLIPS.get(_clip, 0.0)), 1.0)


## Seconds of clip that bring a [param length] second loop up to [method _clip_phase]; none when it is already ahead.
func _stride_advance(length: float) -> float:
	var ahead := fposmod(_clip_phase() - _anim.current_animation_position / maxf(length, 0.01), 1.0)
	return ahead * length if ahead < 0.75 else 0.0


## Metres between one footfall and the next of a body [param height] tall going [param speed]: short shuffling steps at a
## shamble's pace, lengthening toward a leg's reach with the pace.
static func step_length(speed: float, height: float) -> float:
	return clampf(0.25 + 0.3 * speed, 0.4, 0.8) * height / 1.75
