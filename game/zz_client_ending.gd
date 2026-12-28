extends "zz_client_fitting.gd"
## How a map's ending shows on the client: the slow clock and the ending camera.


## A map's own ending slows the client's time for a moment and, with a camera point, takes the view there;
## the game's clock is the server's, so only what is drawn and heard slows.
func _on_map_ending(_won: bool, raw_scale: float, raw_seconds: float, raw_point: Variant) -> void:
	var sane := ZzEventsMapFx.sane_end(raw_scale, raw_seconds, raw_point)
	var time_scale: float = sane["time_scale"]
	var seconds: float = sane["seconds"]
	var camera_point: Variant = sane["camera"]
	var slow := time_scale < 1.0 and seconds > 0.0
	var real_seconds := minf(seconds * time_scale if slow else seconds, END_HOLD_MAX)
	if camera_point is Vector3 and game != null and game.end_camera_rules.is_on():
		begin_end_camera(camera_point, real_seconds if real_seconds > 0.0 else game.end_camera_rules.window)
	if not slow or (DisplayServer.get_name() == "headless" and not slowmo_in_headless):
		return
	reset_slowmo()
	_slowed = true
	Engine.time_scale = time_scale
	# Only the newest ending's timer may restore the clock: an older one would end this one early.
	_reset_slowmo_after(real_seconds, _slow_gen)


## Waits on the clock and at least 2 frames: a SceneTreeTimer counts frame time, so one long frame would end the slow motion at once.
func _reset_slowmo_after(real_seconds: float, gen: int) -> void:
	var until := Time.get_ticks_msec() + int(real_seconds * 1000.0)
	var frames := 0
	while gen == _slow_gen and is_inside_tree() and (frames < 2 or Time.get_ticks_msec() < until):
		await get_tree().process_frame
		frames += 1
	if gen == _slow_gen:
		reset_slowmo()


## Gives the clock back to normal speed and drops any pending slow-motion timer.
func reset_slowmo() -> void:
	_slow_gen += 1
	if _slowed:
		Engine.time_scale = 1.0
		_slowed = false


## Starts the ending camera at [param point] for [param real_seconds] of unscaled time.
func begin_end_camera(point: Vector3, real_seconds: float) -> void:
	_end_point = point
	_end_left = maxf(real_seconds, 0.1)
	_end_elapsed = 0.0
	_end_active = true


## 0 on the survivor's own eyes, 1 on the map's ending camera.
func end_camera_weight() -> float:
	return _end_weight


## Where the ending camera stands and looks: [param point] seen from [param focus], circling it [param orbit_deg] degrees.
static func end_camera_pose(point: Vector3, focus: Vector3, orbit_deg: float) -> Transform3D:
	return ZzNative.create(&"GSSimZzFrame").end_camera_pose(point, focus, orbit_deg)
