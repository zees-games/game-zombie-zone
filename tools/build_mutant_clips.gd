extends SceneTree

## Writes addons/zz_mutants/zombies/mutant_clips.tres: the Mutant's clips on its part rig, as rest * delta, so they survive a re-rig that keeps the bone names.
## Run: godot --headless --path . --script tools/build_mutant_clips.gd [-- --out=res://...]
## --print also writes the file to the log, gzipped, as one "CLIPS <base64>" line: a build box hands back its log only.

const MODEL := "res://addons/zz_mutants/zombies/zombie_mutant.glb"
const OUT := "res://addons/zz_mutants/zombies/mutant_clips.tres"
const STEPS := 12
## The legs are keyed finer: between two keys a standing foot leaves the floor and slides by the error.
const LEG_STEPS := 24
## Hip joint to sole, and how far behind and ahead of the hip each sole reaches (the model's own feet).
const LEG := 1.253
const SOLES := {"LegL": Vector2(-0.116, 0.219), "LegR": Vector2(0.086, 0.34)}
## Gaits: the share of a cycle a foot stands, how far it carries the body, the leg's angle as it lands, how high it is
## lifted, the height, bob and sideways sway of the hips. A clip's own pace is stride / (duty * length), and
## views/mutant_view.gd plays it at that pace (WALK_PACE, RUN_PACE).
const WALK_GAIT := {"duty": 0.62, "stride": 1.2, "land": 0.46, "lift": 0.14, "height": 1.2, "bob": 0.02, "sway": 0.05}
const RUN_GAIT := {"duty": 0.5, "stride": 1.5, "land": 0.55, "lift": 0.2, "height": 1.17, "bob": 0.04, "sway": 0.02}

var _rest_q: Dictionary = {}
var _rest_p: Dictionary = {}


## The walk above the legs: the left foot lands at p = 0. A heavy body rolls over the standing foot, and the
## shoulders and arms swing against the hips.
func _walk(bone: String, p: float) -> Vector3:
	var c := cos(p * TAU)
	match bone:
		"ArmL": return Vector3(0.38 * cos((p - 0.04) * TAU) - 0.1, 0.0, 0.0)
		"ArmR": return Vector3(-0.38 * cos((p - 0.04) * TAU) - 0.1, 0.0, 0.0)
		"Spine": return Vector3(0.12 + 0.03 * cos(2.0 * p * TAU), 0.2 * c, 0.05 * sin(p * TAU))
		"Head": return Vector3(-0.08, -0.12 * c, -0.02 * sin(p * TAU))
		"Hips": return Vector3(0.0, -0.08 * c, -0.04 * sin(p * TAU))
	return Vector3.ZERO


func _run(bone: String, p: float) -> Vector3:
	var c := cos(p * TAU)
	match bone:
		"ArmL": return Vector3(0.8 * c - 0.4, 0.0, 0.0)
		"ArmR": return Vector3(-0.8 * c - 0.4, 0.0, 0.0)
		"Spine": return Vector3(0.3, 0.26 * c, 0.0)
		"Head": return Vector3(-0.2, -0.14 * c, 0.0)
		"Hips": return Vector3(0.0, -0.1 * c, 0.0)
	return Vector3.ZERO


## How deep under the hip the lowest point of a straight leg is, swung [param angle] forward (radians).
static func _depth(sole: Vector2, angle: float) -> float:
	return LEG * cos(angle) - sin(angle) * (sole.x if angle > 0.0 else sole.y)


## How far a standing leg has carried the body on when it has rolled from [param from] to [param angle]: over its heel
## until the foot is flat, then over its toe.
static func _carried(sole: Vector2, from: float, angle: float) -> float:
	var on_heel := LEG * (sin(from) - sin(maxf(angle, 0.0))) + sole.x * (cos(from) - cos(maxf(angle, 0.0)))
	return on_heel - LEG * sin(minf(angle, 0.0)) + sole.y * (1.0 - cos(minf(angle, 0.0)))


## The angle at which a leg that landed at [param from] has carried the body [param distance].
static func _angle_after(sole: Vector2, from: float, distance: float) -> float:
	var low := -1.2
	var high := from

	for i in 40:
		var mid := (low + high) * 0.5
		if _carried(sole, from, mid) > distance:
			low = mid
		else:
			high = mid

	return (low + high) * 0.5


## Adds the tracks of legs that have no knee: a standing foot stays where it is on the floor while the body passes
## over it at one even pace, and the other is drawn up into the hip as it comes through.
func _legs(prefix: String, a: Animation, f: Callable, gait: Dictionary) -> void:
	var duty: float = gait["duty"]
	var hips_t := a.add_track(Animation.TYPE_POSITION_3D)
	a.track_set_path(hips_t, NodePath("%s:Hips" % prefix))
	var hips: Array[Transform3D] = []

	for k in LEG_STEPS + 1:
		var p := float(k) / LEG_STEPS
		var up: float = gait["height"] - float(gait["bob"]) * cos((p - duty * 0.5 + 0.25) * TAU * 2.0)
		var at := (_rest_p["Hips"] as Vector3) * Vector3(1, 0, 1) + Vector3(float(gait["sway"]) * sin(p * TAU), up, 0.0)
		a.position_track_insert_key(hips_t, p * a.length, at)
		hips.append(Transform3D(Basis(_q("Hips", f.call("Hips", p))), at))

	for bone: String in SOLES:
		var sole: Vector2 = SOLES[bone]
		var land: float = gait["land"]
		var leave := _angle_after(sole, land, float(gait["stride"]))
		var turn_t := _rot(prefix, a, bone)
		var move_t := a.add_track(Animation.TYPE_POSITION_3D)
		a.track_set_path(move_t, NodePath("%s:%s" % [prefix, bone]))

		for k in LEG_STEPS + 1:
			var p := float(k) / LEG_STEPS
			var own := fposmod(p + (0.0 if bone == "LegL" else 0.5), 1.0)
			var angle := 0.0
			var clear := 0.0

			if own < duty:
				angle = _angle_after(sole, land, float(gait["stride"]) * own / duty)
			else:
				var through := (own - duty) / (1.0 - duty)
				angle = lerpf(leave, land, smoothstep(0.0, 1.0, through))
				clear = float(gait["lift"]) * sin(through * PI)

			var rest := _rest_p[bone] as Vector3
			# The model stands with one foot ahead; walking, both work from under the body.
			var hip := Vector3(rest.x, _depth(sole, angle) + clear, -(sole.x + sole.y) * 0.4)
			var world := Transform3D(Basis(Vector3.RIGHT, -angle) * Basis(_rest_q["Hips"] * _rest_q[bone]), hip)
			var local := hips[k].affine_inverse() * world
			a.rotation_track_insert_key(turn_t, p * a.length, local.basis.get_rotation_quaternion())
			a.position_track_insert_key(move_t, p * a.length, local.origin)


func _idle(bone: String, p: float) -> Vector3:
	var s := sin(p * TAU)
	match bone:
		"Spine": return Vector3(0.03 * s, 0.0, 0.0)
		"ArmL": return Vector3(0.05 * s, 0.0, 0.03)
		"ArmR": return Vector3(0.05 * s, 0.0, -0.03)
		"Head": return Vector3(-0.03 * s, 0.0, 0.0)
	return Vector3.ZERO


## Keyed poses: [time fraction, {bone: delta}], linear in between after smoothing.
func _attack_keys() -> Array:
	return [
		[0.0, {}],
		[0.35, {"ArmR": Vector3(-2.7, 0, 0), "ArmL": Vector3(-0.6, 0, 0), "Spine": Vector3(-0.2, -0.35, 0), "Head": Vector3(-0.2, 0, 0)}],
		[0.5, {"ArmR": Vector3(-2.9, 0, 0), "ArmL": Vector3(-0.6, 0, 0), "Spine": Vector3(-0.25, -0.4, 0), "Head": Vector3(-0.2, 0, 0)}],
		[0.62, {"ArmR": Vector3(-0.3, 0, 0), "ArmL": Vector3(-0.2, 0, 0), "Spine": Vector3(0.45, 0.45, 0), "Head": Vector3(0.2, 0, 0)}],
		[0.78, {"ArmR": Vector3(-0.2, 0, 0), "Spine": Vector3(0.4, 0.35, 0), "Head": Vector3(0.15, 0, 0)}],
		[1.0, {}],
	]


func _hit_keys() -> Array:
	return [
		[0.0, {}],
		[0.2, {"Head": Vector3(-0.9, 0.2, 0), "Spine": Vector3(-0.45, 0.0, 0.0), "Hips": Vector3(-0.15, 0, 0), "ArmL": Vector3(0.9, 0, 0), "ArmR": Vector3(0.9, 0, 0)}],
		[0.55, {"Head": Vector3(-0.35, 0.05, 0), "Spine": Vector3(-0.15, 0, 0), "Hips": Vector3(-0.05, 0, 0)}],
		[1.0, {}],
	]


func _death_keys() -> Array:
	return [
		[0.0, {}],
		[0.25, {"Spine": Vector3(-0.3, 0, 0), "Head": Vector3(-0.5, 0, 0), "ArmL": Vector3(0.6, 0, 0), "ArmR": Vector3(0.6, 0, 0), "LegL": Vector3(0.2, 0, 0)}],
		[0.7, {"Hips": Vector3(-1.15, 0, 0), "HipsY": Vector3(0, -0.55, 0), "Spine": Vector3(-0.25, 0, 0), "Head": Vector3(-0.5, 0, 0), "ArmL": Vector3(1.0, 0, -0.5), "ArmR": Vector3(1.0, 0, 0.5), "LegL": Vector3(0.5, 0, 0), "LegR": Vector3(-0.3, 0, 0)}],
		[1.0, {"Hips": Vector3(-1.5708, 0, 0), "HipsY": Vector3(0, -1.0, 0), "Spine": Vector3(-0.15, 0, 0), "Head": Vector3(-0.3, 0, 0), "ArmL": Vector3(1.4, 0, -0.7), "ArmR": Vector3(1.2, 0, 0.7), "LegL": Vector3(0.2, 0, 0), "LegR": Vector3(-0.1, 0, 0)}],
	]


func _init() -> void:
	var scene := (load(MODEL) as PackedScene).instantiate()
	var skel := scene.find_children("*", "Skeleton3D", true, false).front() as Skeleton3D
	var prefix := String(scene.get_path_to(skel))

	for i in skel.get_bone_count():
		var n := skel.get_bone_name(i)
		_rest_q[n] = skel.get_bone_rest(i).basis.get_rotation_quaternion()
		_rest_p[n] = skel.get_bone_rest(i).origin

	var lib := AnimationLibrary.new()
	lib.add_animation(&"idle", _loop(prefix, 2.4, _idle, ["Spine", "ArmL", "ArmR", "Head"]))
	var moving := ["ArmL", "ArmR", "Spine", "Head", "Hips"]
	var walk := _loop(prefix, 1.2, _walk, moving)
	var run := _loop(prefix, 0.62, _run, moving)
	_legs(prefix, walk, _walk, WALK_GAIT)
	_legs(prefix, run, _run, RUN_GAIT)
	lib.add_animation(&"walk", walk)
	lib.add_animation(&"run", run)
	lib.add_animation(&"attack", _keyed(prefix, 1.1, _attack_keys(), false))
	lib.add_animation(&"hit", _keyed(prefix, 0.5, _hit_keys(), false))
	lib.add_animation(&"death", _keyed(prefix, 1.3, _death_keys(), true))
	var out := OUT

	for a in OS.get_cmdline_user_args():
		out = a.trim_prefix("--out=") if a.begins_with("--out=") else out

	var err := ResourceSaver.save(lib, out)
	print("mutant clips: ", out, " err=", err, " tracks=", lib.get_animation(&"walk").get_track_count())
	if OS.get_cmdline_user_args().has("--print"):
		print("CLIPS ", Marshalls.raw_to_base64(FileAccess.get_file_as_bytes(out).compress(FileAccess.COMPRESSION_GZIP)))
	scene.free()
	quit(0 if err == OK else 1)


func _rot(prefix: String, a: Animation, bone: String) -> int:
	var t := a.add_track(Animation.TYPE_ROTATION_3D)
	a.track_set_path(t, NodePath("%s:%s" % [prefix, bone]))
	return t


func _q(bone: String, d: Vector3) -> Quaternion:
	return (_rest_q[bone] as Quaternion) * Quaternion.from_euler(d)


func _loop(prefix: String, length: float, f: Callable, bones: Array) -> Animation:
	var a := Animation.new()
	a.length = length
	a.loop_mode = Animation.LOOP_LINEAR

	for bone: String in bones:
		var t := _rot(prefix, a, bone)
		for k in STEPS + 1:
			var p := float(k) / STEPS
			a.rotation_track_insert_key(t, p * length, _q(bone, f.call(bone, p)))

	return a


func _keyed(prefix: String, length: float, keys: Array, hold: bool) -> Animation:
	var a := Animation.new()
	a.length = length
	var bones := {}

	for k: Array in keys:
		for b: String in (k[1] as Dictionary):
			if b != "HipsY":
				bones[b] = true

	for bone: String in bones:
		var t := _rot(prefix, a, bone)
		a.track_set_interpolation_type(t, Animation.INTERPOLATION_CUBIC)
		for k: Array in keys:
			var d: Vector3 = (k[1] as Dictionary).get(bone, Vector3.ZERO)
			a.rotation_track_insert_key(t, float(k[0]) * length, _q(bone, d))

	if hold:
		var t := a.add_track(Animation.TYPE_POSITION_3D)
		a.track_set_path(t, NodePath("%s:Hips" % prefix))
		for k: Array in keys:
			var d: Vector3 = (k[1] as Dictionary).get("HipsY", Vector3.ZERO)
			a.position_track_insert_key(t, float(k[0]) * length, (_rest_p["Hips"] as Vector3) + d)

	return a
