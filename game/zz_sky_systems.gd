extends RefCounted

## The things that come out of the sky (server only, `game.sky`): a box handler calls
## `game.sky.airstrike.start(center, params, owner)` or `game.sky.meteors.start(center, params, owner)`,
## and `stop(id)` on either to end it early.

const ZzSkyField := preload("zz_sky_field.gd")
const ZzAirstrike := preload("zz_airstrike.gd")
const ZzMeteors := preload("zz_meteors.gd")

var field: ZzSkyField = null
var airstrike: ZzAirstrike = null
var meteors: ZzMeteors = null


func _init(game: Node) -> void:
	field = ZzSkyField.new(game)
	airstrike = ZzAirstrike.new(field)
	meteors = ZzMeteors.new(field)


func tick(delta: float) -> void:
	field.warm()
	airstrike.tick(delta)
	meteors.tick(delta)


func clear() -> void:
	airstrike.clear()
	meteors.clear()
