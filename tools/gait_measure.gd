extends Node

## How each kind walks and runs, in numbers: a planted foot's slide, how deep a sole sinks, how often no foot is down, the pace the feet
## keep (`own`, m/s), the head's bob, and an ankle's fastest move in one frame (`jump`, m/s: a foot put somewhere, not carried, shows as tens).
## godot --headless --path . res://tools/gait_measure.tscn -- [--kinds=common,brute] [--speeds=1.1,6.3] [--turn=90]

const ZzPacks := preload("../game/zz_packs.gd")
const ZzWorldView := preload("../game/zz_world_view.gd")
const ZzZombieBody := preload("../npcs/zz_zombie_body.gd")
const ZzZombieView := preload("../npcs/zz_zombie_view.gd")
const GaitSoles := preload("gait_soles.gd")

const STEP := 1.0 / 30.0
## A sole point this close to the floor bears weight.
const DOWN := 0.05

## Radians a second the walk turns by.
var _turn := 0.0
## Look keys tried on every body, from `--look=run_duty:0.3,run_stance:1.0`.
var _override := {}


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	ZzPacks.root = "res://addons"
	ZzPacks.scan()
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var kinds: PackedStringArray = str(args.get("kinds", "common,brute,leaper,strangler,bloater,ram,spitter,rider,sleeper,screamer,riot,mutant")).split(",")
	for pair in str(args.get("look", "")).split(",", false):
		_override[pair.get_slice(":", 0)] = float(pair.get_slice(":", 1))

	_turn = deg_to_rad(float(args.get("turn", "0")))
	var speeds: PackedStringArray = str(args.get("speeds", "1.1,2.4,4.3,6.3")).split(",")

	await _warm(kinds)

	var tries: PackedStringArray = str(args.get("tries", "")).split(";", false)

	for t in maxi(tries.size(), 1):
		if not tries.is_empty():
			_override.clear()
			for pair in tries[t].split(",", false):
				_override[pair.get_slice(":", 0)] = float(pair.get_slice(":", 1))
			print("gait look %s" % tries[t])

		for kind in kinds:
			for speed in speeds:
				_measure(StringName(kind), float(speed), 1)
			await get_tree().process_frame

	get_tree().quit()


## Bodies load in the background: a first view of a kind has no mesh to find its soles in for some frames.
func _warm(kinds: PackedStringArray) -> void:
	var first: Array[Node] = []

	for kind in kinds:
		var view: Node3D = ZzWorldView.view_for(StringName(kind))
		add_child(view)
		view.call(&"build", StringName(kind), 1)
		first.append(view)

	for _f in 60:
		await get_tree().process_frame

	for view in first:
		view.queue_free()


func _measure(kind: StringName, speed: float, variant: int) -> void:
	var view := _built(kind, variant)

	var skeleton: Skeleton3D = view.get(&"_skeleton")

	if skeleton == null:
		print("gait %-10s no skeleton" % kind)
		view.queue_free()
		return

	var soles: Array = GaitSoles.of(view) if view is ZzZombieView and (view as ZzZombieView)._limbs.has("Foot.L") else bone_soles(skeleton)

	if soles.is_empty():
		print("gait %-10s no foot bones: %s" % [kind, _names(skeleton)])
		view.queue_free()
		return

	var slides: Array[float] = []
	var sunk := 0.0
	var airborne := 0
	var frames := 0
	var prior: Array = []
	var own: Array[float] = []
	var head := skeleton.find_bone("Head")
	var high := -INF
	var lowest := INF
	var jump := 0.0
	var ankles := PackedVector3Array()
	var split := 0.0

	for i in 210:
		view.rotation.y += _turn * STEP
		view.global_position += -view.global_basis.z * speed * STEP
		var held: Variant = view.get(&"_bone_prev")

		if held is Dictionary:
			(held as Dictionary).clear()

		view.call(&"present", STEP, ZzZombieBody.Anim.RUN, 0)
		advance_own(view)
		var now: Array = []

		for s: Array in soles:
			now.append_array(GaitSoles.world(skeleton, s))

		var legs := GaitSoles.ankles(view) if view is ZzZombieView else PackedVector3Array()

		if i >= 60:
			frames += 1

			jump = maxf(jump, _fastest(ankles, legs))

			if legs.size() == 2:
				split = maxf(split, absf((legs[0] - legs[1]).dot(-view.global_basis.z)))

			if head >= 0:
				var top := (skeleton.global_transform * skeleton.get_bone_global_pose(head)).origin.y
				high = maxf(high, top)
				lowest = minf(lowest, top)

			var low := _lowest(now)
			var y := (now[low] as Vector3).y
			sunk = minf(sunk, y)

			if y > DOWN + 0.03:
				airborne += 1
			elif not prior.is_empty() and (prior[low] as Vector3).y <= DOWN + 0.03:
				var d: Vector3 = (now[low] as Vector3) - (prior[low] as Vector3)
				slides.append(Vector2(d.x, d.z).length() / STEP)
				own.append(speed - d.dot(-view.global_basis.z) / STEP)

		prior = now
		ankles = legs

	_report(view, kind, speed, slides, own, {"sunk": sunk, "air": float(airborne) / maxf(float(frames), 1.0), "bob": high - lowest, "jump": jump, "split": split, "skeleton": skeleton})
	view.free()


func _built(kind: StringName, variant: int) -> Node3D:
	var view: Node3D = ZzWorldView.view_for(kind)
	add_child(view)
	view.call(&"build", kind, variant)

	if view is ZzZombieView:
		var look := (view as ZzZombieView)._look.duplicate()
		look.merge(_override, true)
		(view as ZzZombieView)._look = look
	return view


func _report(view: Node3D, kind: StringName, speed: float, slides: Array[float], own: Array[float], seen: Dictionary) -> void:
	var current: Variant = view.get(&"_clip")
	var clip: StringName = current if current is StringName else &""
	slides.sort()
	own.sort()
	print("gait %-10s %4.1f m/s clip %-18s slide med %5.2f p90 %5.2f m/s (n %3d) sole %6.2f m air %3.0f%% own %5.2f bob %.2f m jump %5.1f m/s rate %.2f" % [
		kind, speed, clip, _at(slides, 0.5), _at(slides, 0.9), slides.size(), seen["sunk"],
		100.0 * float(seen["air"]), _at(own, 0.5), seen["bob"], seen["jump"], float(view.get(&"_rate")) if view.get(&"_rate") != null else -1.0])
	if view is ZzZombieView and not (view as ZzZombieView)._leg_chains().is_empty():
		var body := view as ZzZombieView
		var leg := float(body._legs[0][4]) * (seen["skeleton"] as Skeleton3D).global_basis.get_scale().y
		print("gait %-10s %4.1f m/s leg %.2f m split %.2f m (%.2f legs) cycle %.2f m" % [kind, speed, leg, seen["split"], float(seen["split"]) / leg, body._cycle_metres()])


static func _fastest(before: PackedVector3Array, now: PackedVector3Array) -> float:
	var most := 0.0

	for a in now.size():
		most = maxf(most, now[a].distance_to(before[a]) / STEP)

	return most


static func _lowest(points: Array) -> int:
	var low := 0

	for p in points.size():
		if (points[p] as Vector3).y < (points[low] as Vector3).y:
			low = p

	return low


## Steps the clip player of a view that keeps its own (the mutant's): it runs on process frames, which a measuring loop does not wait for.
static func advance_own(view: Node) -> void:
	for child in view.get_children():
		if child is AnimationPlayer:
			(child as AnimationPlayer).advance(STEP)


## Heel and toe of a body that is not the shared one, from its foot bones at rest.
static func bone_soles(skeleton: Skeleton3D) -> Array:
	var out: Array = []

	for side: String in ["L", "R"]:
		var foot := _bone(skeleton, "Foot", side)
		foot = _bone(skeleton, "Leg", side) if foot < 0 else foot
		if foot < 0:
			continue

		var rest := skeleton.get_bone_global_rest(foot)
		var ankle := rest.origin
		var back := rest.affine_inverse()
		out.append([foot, [back * Vector3(ankle.x, 0.0, ankle.z), back * Vector3(ankle.x, 0.0, ankle.z + 0.16)]])

	return out


static func _at(sorted: Array[float], q: float) -> float:
	return sorted[int(q * float(sorted.size() - 1))] if not sorted.is_empty() else -1.0


static func _bone(skeleton: Skeleton3D, part: String, side: String) -> int:
	for name in ["%s.%s" % [part, side], "%s_%s" % [part, side], "%s%s" % [part, side], "%s.%s" % [part.to_lower(), side]]:
		var i := skeleton.find_bone(name)

		if i >= 0:
			return i

	return -1


static func _names(skeleton: Skeleton3D) -> String:
	var out := PackedStringArray()

	for i in skeleton.get_bone_count():
		out.append(skeleton.get_bone_name(i))

	return ",".join(out)
