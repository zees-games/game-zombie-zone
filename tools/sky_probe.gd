extends Node

## Where each map's planes fly and whether anybody can see them (zz_sky_field.gd). One `SKY` line a map:
## `open` of the ground with nothing overhead up to the flying height, `seen` of the ground with a plane in
## view from somewhere on a pass, `run` of a pass's full length flown before a wall or tower ends it,
## `short` the passes so pulled in.
## Run: tools/sky_probe.tscn [-- map_id...]

const ZzGame := preload("../game/zz_game.gd")
const ZzConfig := preload("../game/zz_config.gd")
const ZzMapDoc := preload("../game/zz_map_doc.gd")

const PASSES := 24
const LOOKS := 12


func _ready() -> void:
	var ids := OS.get_cmdline_user_args()

	if ids.is_empty():
		for file in DirAccess.get_files_at("res://maps"):
			if file.ends_with(".json"):
				ids.append(file.get_basename())

	for id in ids:
		await _probe(StringName(id))

	print("SKY done %d" % ids.size())
	get_tree().quit()


func _probe(id: StringName) -> void:
	var config := ZzConfig.new()
	config.warmup_seconds = 0.0
	config.minimum_players = 0
	config.keep_progress = false
	config.map_ids = PackedStringArray([String(id)])
	var game := ZzGame.new()
	game.config = config
	game.tick_rate = 60
	game.authoritative = true
	game.draw_world = false
	game.register_service = false
	add_child(game)
	game.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame

	if game.map == null or game.sky == null:
		print("SKY %s no map" % id)
	else:
		_measure(id, game)

	remove_child(game)
	game.free()
	await get_tree().process_frame


func _measure(id: StringName, game: ZzGame) -> void:
	var field := game.sky.field
	field.rng.seed = 7
	seed(7)
	var began := Time.get_ticks_usec()
	var sky: AABB = field.extent()
	field.finish_pick()
	print("SKYMS %s detect_ms=%d hidden=%d" % [id, (Time.get_ticks_usec() - began) / 1000, field._hidden.size()])
	var height: float = field.altitude()
	var ground := field.play_ground()
	var open := 0
	var seen := 0
	var short := 0
	var flown := 0.0
	var passes := 0

	for at: Vector3 in ground:
		var eye := at + Vector3.UP * 1.6

		if field.sight(eye, Vector3(eye.x, maxf(height, eye.y + 1.0), eye.z)) == Vector3.INF:
			open += 1

		for i in LOOKS:
			var angle := TAU * float(i) / LOOKS
			# Three elevations of a pass as it comes in: near, mid and far.
			var reach: float = [12.0, 30.0, 70.0][i % 3]
			var plane := Vector3(at.x + cos(angle) * reach, height, at.z + sin(angle) * reach)

			if field.sight(eye, plane) == Vector3.INF:
				seen += 1
				break

	for i in mini(PASSES, ground.size()):
		var over: Vector3 = ground[i * ground.size() / mini(PASSES, ground.size())]
		var angle := field.rng.randf() * TAU
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		var half := clampf(maxf(sky.size.x, sky.size.z) * 0.5, 35.0, 140.0)
		var mid := Vector3(over.x, height, over.z)
		passes += 1

		var run := field.run_end(mid, mid - dir * half).distance_to(mid) + field.run_end(mid, mid + dir * half).distance_to(mid)
		flown += run / (half * 2.0)

		if run < half:
			short += 1

	var region: AABB = game.map.playable_region()
	var count := maxi(ground.size(), 1)
	print("SKY %s open=%d%% seen=%d%% run=%d%% short=%d/%d alt=%.1f floor=%.1f top=%.1f extent=%.0fx%.0f points=%d" % [
		id, open * 100 / count, seen * 100 / count, int(flown * 100.0 / maxi(passes, 1)), short, passes, height, region.position.y, region.end.y,
		sky.size.x, sky.size.z, ground.size()])
