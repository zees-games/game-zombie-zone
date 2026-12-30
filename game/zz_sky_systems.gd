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
var _ticks: RefCounted = preload("zz_native.gd").create(&"GSSimZzSmallTicks")


func _init(game: Node) -> void:
	field = ZzSkyField.new(game)
	airstrike = ZzAirstrike.new(field)
	meteors = ZzMeteors.new(field)


# native-twin: GSSimZzSmallTicks.sky
func tick(_delta: float) -> void:
	_ticks.call(&"sky", self)  # perf-lint: allow dynamic_call a native class reached by name


func clear() -> void:
	airstrike.clear()
	meteors.clear()
