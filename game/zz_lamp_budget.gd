extends RefCounted
## Which of a map's lamps are lit at once. The document keeps every lamp (the bake lights with all of them); a frame
## lights only the [code]limit[/code] nearest the camera, each eased in and out so none pops. gs-sim's
## [code]GSSimZzLampBudget[/code] does both.

const ZzNative := preload("zz_native.gd")

const FADE_PER_SECOND := 3.0
## Metres a lit lamp is favoured by, so two lamps at the same distance do not swap every pass.
const KEEP_BONUS := 4.0

var limit := 128
var _native: Object = null


## Starts the lamps in [param lamps]: the brightest [member limit] lit, the rest dark.
func setup(lamps: Array[Light3D]) -> void:
	if _native == null:
		_native = ZzNative.create(&"GSSimZzLampBudget")

	if _native != null:
		_native.call(&"setup", lamps, limit, FADE_PER_SECOND, KEEP_BONUS)


## Lets go of the lamps: whoever took them over draws them.
func clear() -> void:
	if _native != null:
		_native.call(&"clear")


## Moves toward the [member limit] lamps nearest [param focus]; call it every frame.
# native-twin: GSSimZzLampBudget.update
func update(focus: Vector3, delta: float) -> void:
	if _native != null:
		_native.call(&"update", focus, delta)  # perf-lint: allow dynamic_call a native class reached by name


# native-twin: GSSimZzLampBudget.lit_count
func lit_count() -> int:
	return _native.call(&"lit_count") if _native != null else 0  # perf-lint: allow dynamic_call a native class reached by name
