extends RefCounted

## A game for `feed_uis`: nobody holds the controls, so the ui is fed nothing held.

var ui_holders := {}
var asked := 0


func player_by_id(_id: StringName) -> Object:
	asked += 1
	return null
