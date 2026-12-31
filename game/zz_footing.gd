extends RefCounted

## The safety net under every survivor: one who falls below the map's floor plane, or who
## pushes against the world for `zz_stuck_rescue_seconds` without moving, is put back on the last ground they
## stood on. The map is meant not to need this (tools/fall_probe.gd finds the places that do); a net catches
## the ones a converted world still has. Where the map's ground ends is `GSSimZzTick.floor_plane`.

const ZzMap := preload("zz_map.gd")

const CHANNEL := "zz.footing"

const ZzPlayer := preload("zz_player.gd")

var rescued: int = 0


## Puts [param player] on [param at], ground it stood on, or at a spawn when that is null. GSSimZzBodies finds who and where.
func _put_back(map: ZzMap, player: ZzPlayer, why: String, at: Variant) -> void:
	var feet := player.feet()
	var yaw := player.controller.state.yaw
	if at == null:
		var spot: Array = map.spawn("survivors", 0)
		at = spot[0]
		yaw = float(spot[1])
	var to: Vector3 = at
	player.place_at(to, yaw)
	rescued += 1
	GSLog.warn(CHANNEL, "a survivor was put back on the ground", {"player": String(player.player_id), "why": why,
		"from": "%.1f,%.1f,%.1f" % [feet.x, feet.y, feet.z] if feet.is_finite() else "nan", "to": "%.1f,%.1f,%.1f" % [to.x, to.y, to.z],
		"map": String(map.id())})
