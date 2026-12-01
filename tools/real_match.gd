extends GSGameRealMatch

## Zombie Zone's real-match capture: res://game/zz.tscn offline with bots (gs-game's docs/real-match.md). The game has no map picker, so it plays the map it boots into.
## ZZ's weapons are the shared zee-gs-weapons pack; the clip is one stretch of play.


func _scene() -> String:
	return "res://game/zz.tscn"
