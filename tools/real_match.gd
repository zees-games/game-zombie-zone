extends GSGameRealMatch

## Zombie Zone's real-match capture: res://game/zz.tscn offline with bots (gs-game's docs/real-match.md). The game has no map picker, so it plays the map it boots into.
## ZZ's weapons are the shared zee-gs-weapons pack; the clip is one stretch of play.


func _scene() -> String:
	return "res://game/zz.tscn"


## Live once the map's navigation graph is built: the "Navigation regenerating" meter (and its HOLD ON banner) is a loading screen, not play.
func _is_live() -> bool:
	if not super._is_live():
		return false
	var g: Object = client.get("game")
	return g == null or not g.has_method(&"nav_percent") or int(g.nav_percent()) < 0
