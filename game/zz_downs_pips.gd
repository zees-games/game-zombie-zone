extends GSHudPiece

## The downs a survivor has left, as a chip over the health plate: DOWNS and one dot per life, filled
## while it is left. Values in ([method set_downs]); the game's rules stay outside.

const HEIGHT := 24.0
const DOT := 11.0
const DOT_GAP := 7.0
## More lives than this draw a count instead of dots.
const MAX_DOTS := 6
const EASE := 12.0

var _left: int = 0
var _total: int = 0
## 1 while a dot is filled, easing to 0 as a life goes.
var _fill: Array[float] = []


func _init() -> void:
	super._init()
	custom_minimum_size = Vector2(160.0, HEIGHT)


## [param left] of [param total] downs remain. Nothing drawn for a total of 0 or less.
func set_downs(left: int, total: int) -> void:
	if left == _left and total == _total:
		return
	_left = clampi(left, 0, maxi(total, 0))
	_total = maxi(total, 0)
	visible = _total > 0
	queue_redraw()


func downs_left() -> int:
	return _left


## What the chip says, for a check: "2 / 3".
func text() -> String:
	return "%d / %d" % [_left, _total]


func chip_width() -> float:
	var dots := minf(_total, MAX_DOTS) * (DOT + DOT_GAP) if _total <= MAX_DOTS else text_width(text(), 13) + DOT_GAP
	return 14.0 + text_width("DOWNS", 12) + 10.0 + dots + 4.0
