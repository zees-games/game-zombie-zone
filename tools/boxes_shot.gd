extends "shot.gd"

## Every box opened in a running match with the stand-ins playing, frames of each (tools/boxes_shot.tscn):
##   ../gpu.sh shot --pull screenshots . xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --resolution 1280x720 res://tools/boxes_shot.tscn -- --view=boxes --out=res://screenshots/boxes.png --zz-warmup-seconds=0 --zz-start-grace-seconds=0
##   [--boxes=acid,fire] [--zz-map-ids=zz_mall]
## Prints `BOX <id> ... max_frame_ms=` per box and the sky's height over the ground in play.

## Seconds after the open a player's frame is taken.
const MARKS: Array[float] = [1.0, 4.0]
## The boxes that play out over a long time or from the sky: more frames, at these seconds.
const LONG: Array[String] = ["bombs-below", "meteor-strike", "time-bomb", "tick-tock", "danger-close", "burnt-alive", "electric", "med-supplies"]
const LONG_MARKS: Array[float] = [1.0, 4.0, 8.0, 13.0, 19.0, 27.0]

var _only := PackedStringArray()
var _worst := 0.0
var _last_usec := 0
var _skip_frames := 0
var _seen_kinds := {}
var _seen_loot := {}
## Loot that lay there before the box was opened: the map's own, not the box's.
var _old_loot := {}
## `--timing`: no screenshot or free camera while a box plays, so max_frame_ms is the box's own.
var _timing := false


func _take_arg(arg: String) -> void:
	if arg.begins_with("--boxes="):
		_only = arg.trim_prefix("--boxes=").split(",", false)
	elif arg == "--timing":
		_timing = true
	else:
		super(arg)


func _process(delta: float) -> void:
	super(delta)
	var now := Time.get_ticks_usec()
	# A screenshot's own readback and encode is not the box's stall.
	if _skip_frames > 0:
		_skip_frames -= 1
	elif _last_usec > 0:
		_worst = maxf(_worst, float(now - _last_usec) / 1000.0)
	_last_usec = now


func _run() -> void:
	var game: ZzGame = _client.get("game")
	await _until_a_round(game)
	var local = _client.get("player")
	_settled = true
	await _await_shootable(game)
	var stand := _stage(game, local)
	for player in game.survivors():
		player.is_bot = player != local
	# Each box is judged as itself: no chaos swapping it for another or opening a second one.
	for rule in ["box_chaos_wild", "box_chaos_double", "box_chaos_extreme"]:
		game.config.set(rule, 0.0)
		game.config.set(rule + "_max", 0.0)
	await _seconds_of(3.0)
	var ids: Array = Array(_only) if not _only.is_empty() else game.boxes.order.duplicate()
	var ahead := stand + Vector3(0.0, 0.0, -5.0)
	print("map=%s sky altitude=%.1f ground_y=%.1f box_labels=%s" % [game.map.id(), game.sky.field.altitude(), stand.y, game.config.box_labels])
	var bad := PackedStringArray()
	var count := 0
	for file in DirAccess.get_files_at("res://sounds/box"):
		if file.ends_with(".ogg"):
			count += 1
			var stream := load("res://sounds/box/" + file) as AudioStream
			if stream == null or stream.get_length() <= 0.0:
				bad.append(file)
	print("SOUNDS loaded=%d bad=%s" % [count, bad])
	game.boxes.drop(&"acid", stand + Vector3(0.6, 0.0, -2.2))
	game.boxes.drop(&"heal", stand + Vector3(-0.6, 0.0, -2.2))
	_face(local, stand + Vector3(0.0, 0.2, -2.2))
	await _seconds_of(1.0)
	await _snap("_ground")
	for id_v in ids:
		var id := StringName(id_v)
		game.boxes.reset()
		game.sky.clear()
		await _seconds_of(0.5)
		for player in game.survivors():
			player.health.invulnerable = true
			player.health.health = player.health.max_health * 0.6
		local.place_at(stand, 0.0)
		_face(local, ahead + Vector3(0.0, 0.6, 0.0))
		_seen_kinds.clear()
		_seen_loot.clear()
		_old_loot = game.loot.entries.duplicate()
		_worst = 0.0
		_skip_frames = 0
		var started := Time.get_ticks_msec()
		var usec := Time.get_ticks_usec()
		game.boxes.open(id, local, ahead)
		var open_ms := float(Time.get_ticks_usec() - usec) / 1000.0
		var marks: Array[float] = LONG_MARKS if LONG.has(String(id)) else MARKS
		for mark in marks:
			while (Time.get_ticks_msec() - started) < int(mark * 1000.0):
				await get_tree().process_frame
				if _timing:
					continue
				await _close_ups(String(id))
				await _close_loot(String(id), game)
			if not _timing:
				await _snap("_%s_%02d" % [id, int(mark)])
		if not _timing:
			await _overhead(String(id), stand, ahead)
		print("BOX %s open_ms=%.1f max_frame_ms=%.1f effects=%s" % [id, open_ms, _worst, game.boxes.effects_summary()])
	get_tree().quit(0)


## One near frame of each kind of thing the sky sends (plane, meteor, missile, bomb), for judging the model.
func _close_ups(id: String) -> void:
	# A snap waits frames, so anything found before it may be gone after it.
	for view in _client.find_children("*", "Node3D", true, false):
		if not is_instance_valid(view):
			continue
		var script: Script = view.get_script()
		if script == null or not script.resource_path.ends_with("zz_sky_view.gd"):
			continue
		for item: Dictionary in view.get("_live"):
			var kind: int = item["kind"]
			if _seen_kinds.has(kind) or float(item["age"]) < float(item["seconds"]) * 0.3:
				continue
			_seen_kinds[kind] = true
			if not is_instance_valid(item["node"]):
				continue
			var node: Node3D = item["node"]
			var near := 9.0 if kind == 0 else maxf(float(item["size"]) * 4.0, 2.5)
			var camera := _free_camera()
			camera.look_at_from_position(node.global_position + Vector3(near, -near * 0.25, near * 0.6), node.global_position)
			print("SKY %s kind=%d at=%s from=%s to=%s" % [id, kind, node.global_position.snapped(Vector3.ONE * 0.1), (item["from"] as Vector3).snapped(Vector3.ONE * 0.1), (item["to"] as Vector3).snapped(Vector3.ONE * 0.1)])
			# Held still while the frame is taken: a snap lasts long enough for a missile to leave it.
			view.set_process(false)
			await _snap("_%s_sky%d" % [id, kind])
			view.set_process(true)
			_back_to_player()


## One near frame of the first bomb, pills and medkit the box itself puts on the floor.
func _close_loot(id: String, game: ZzGame) -> void:
	for loot_id: int in game.loot.entries.keys():
		var kind: StringName = game.loot.kind_of(loot_id)
		if not [&"bomb", &"pills", &"medkit"].has(kind) or _seen_loot.has(kind) or _old_loot.has(loot_id):
			continue
		# A few frames so the drawn one has eased to where the server has it. Few: a bomb's fuse is
		# about a second, and one that goes off first leaves the next to be taken.
		await _frames(3)
		if not game.loot.exists(loot_id):
			continue
		_seen_loot[kind] = true
		var at := game.loot.position_of(loot_id)
		print("LOOT %s kind=%s at=%s" % [id, kind, at.snapped(Vector3.ONE * 0.1)])
		var camera := _free_camera()
		camera.look_at_from_position(at + Vector3(0.7, 0.6, 0.7), at + Vector3(0.0, 0.1, 0.0))
		await _snap("_%s_loot_%s" % [id, kind])
		_back_to_player()


func _overhead(id: String, stand: Vector3, ahead: Vector3) -> void:
	var camera := _free_camera()
	camera.look_at_from_position(stand + Vector3(5.0, 4.0, 4.0), ahead)
	await _frames(3)
	await _snap("_%s_cam" % id)
	_back_to_player()


func _back_to_player() -> void:
	if _camera != null:
		_camera.current = false
		_camera.queue_free()
		_camera = null
	var hud: CanvasLayer = _client.get("hud")
	if hud != null:
		hud.visible = true
	var eye: Camera3D = _client.get("camera")
	if eye != null:
		eye.current = true


func _snap(suffix: String) -> void:
	await _frames(1)
	await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path(_out.trim_suffix(".png") + suffix + ".jpg")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var image := get_viewport().get_texture().get_image()
	print("wrote ", path, ": ", error_string(image.save_jpg(path, 0.85)))
	_skip_frames = 3
