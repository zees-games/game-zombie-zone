extends Node

## Numbers for how each zombie kind walks and runs at its own speeds, headless: how fast a planted
## foot slides (m/s, median and 90th percentile), how deep a sole goes under the floor, how often no
## foot is down.
## godot --headless --path . res://tools/gait_measure.tscn -- [--kinds=common,brute] [--speeds=1.1,6.3]

const ZzPacks := preload("../game/zz_packs.gd")
const ZzWorldView := preload("../game/zz_world_view.gd")
const ZzZombieBody := preload("../npcs/zz_zombie_body.gd")
const ZzZombieView := preload("../npcs/zz_zombie_view.gd")

const STEP := 1.0 / 30.0
## A sole point this close to the floor bears weight.
const DOWN := 0.05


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
	var speeds: PackedStringArray = str(args.get("speeds", "1.1,2.4,4.3,6.3")).split(",")

	for kind in kinds:
		for speed in speeds:
			_measure(StringName(kind), float(speed), 1)
		await get_tree().process_frame

	get_tree().quit()


func _measure(kind: StringName, speed: float, variant: int) -> void:
	var view: Node3D = ZzWorldView.view_for(kind)
	add_child(view)
	view.call(&"build", kind, variant)
	var skeleton: Skeleton3D = view.get(&"_skeleton")

	if skeleton == null:
		print("gait %-10s no skeleton" % kind)
		view.queue_free()
		return

	var soles: Array = []

	for side in ["L", "R"]:
		var foot := _bone(skeleton, "Foot", side)
		if foot < 0:
			continue

		var rest := skeleton.global_transform * skeleton.get_bone_global_rest(foot)
		var ankle := rest.origin
		var back := rest.affine_inverse()
		var toe := Vector3(ankle.x, 0.0, ankle.z) + Vector3.FORWARD * 0.16 * rest.basis.get_scale().y / maxf(skeleton.global_basis.get_scale().y, 0.001)
		soles.append([foot, back * Vector3(ankle.x, 0.0, ankle.z), back * toe])

	if soles.is_empty():
		print("gait %-10s no foot bones: %s" % [kind, _names(skeleton)])
		view.queue_free()
		return

	var slides: Array[float] = []
	var sunk := 0.0
	var airborne := 0
	var frames := 0
	var prior: Array = []
	var clip := &""

	for i in 210:
		view.global_position = Vector3(0.0, 0.0, -speed * STEP * float(i))
		var held: Variant = view.get(&"_bone_prev")

		if held is Dictionary:
			(held as Dictionary).clear()

		view.call(&"present", STEP, ZzZombieBody.Anim.RUN, 0)
		var now: Array = []

		for s: Array in soles:
			var at := skeleton.global_transform * GSHumanoidIk.global_pose(skeleton, s[0])
			now.append(at * (s[1] as Vector3))
			now.append(at * (s[2] as Vector3))

		if i >= 60:
			frames += 1
			var low := 0

			for p in now.size():
				if (now[p] as Vector3).y < (now[low] as Vector3).y:
					low = p

			var y := (now[low] as Vector3).y
			sunk = minf(sunk, y)

			if y > DOWN + 0.03:
				airborne += 1
			elif not prior.is_empty() and (prior[low] as Vector3).y <= DOWN + 0.03:
				var d: Vector3 = (now[low] as Vector3) - (prior[low] as Vector3)
				slides.append(Vector2(d.x, d.z).length() / STEP)

		prior = now

	var current: Variant = view.get(&"_clip")
	clip = current if current is StringName else &""
	slides.sort()
	print("gait %-10s %4.1f m/s clip %-18s slide med %5.2f p90 %5.2f m/s (n %3d) sole %6.2f m air %3.0f%%" % [
		kind, speed, clip, _at(slides, 0.5), _at(slides, 0.9), slides.size(), sunk,
		100.0 * float(airborne) / maxf(float(frames), 1.0)])
	view.free()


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
