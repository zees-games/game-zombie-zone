extends Node

## The navigation build on the shared bottom progress bar ([GSBusyIndicator]), from the start of the build until it is done. The HUD makes one and hands it [method ZzGame.nav_percent] every frame: the server's own build on an authoritative world and the server process's on a linked client, so solo play shows it too.

const SOURCE := &"navigation"
## How often, in milliseconds, the build takes the bar's title back.
const RETITLE_MSEC := 250

## The percent on the bar, -1 while it is not up.
var shown_percent: int = -1

var _bar: GSBusyIndicator = null
## [member GSBusyIndicator.blocks_play] as it was before this asked for the bar in play.
var _blocked_before: bool = false

## Milliseconds tick of the next look at whether a later source has taken the bar's title.
var _retitle_due: int = 0


func _exit_tree() -> void:
	show_percent(-1)


## Puts the build on the bar at [param percent] (0 to 99), or takes it off for -1. Called every frame.
# hot-script: HUD glue, one comparison a frame and engine calls only when something changed
func show_percent(percent: int) -> void:
	if percent == shown_percent:
		if percent >= 0 and Time.get_ticks_msec() >= _retitle_due:
			_retitle()

		return

	if percent < 0:
		shown_percent = -1

		if is_instance_valid(_bar):
			_bar.blocks_play = _blocked_before
			_bar.end(SOURCE)

		return

	if not is_instance_valid(_bar):
		_bar = GSBusyIndicator.current()

		if _bar == null:
			_bar = GSBusyIndicator.new()
			add_child(_bar)

	if shown_percent < 0:
		_blocked_before = _bar.blocks_play

	shown_percent = percent
	_begin()


## The bar names its newest source, and a download or a mount that starts during the build is newer: ask again.
# hot-script: four times a second while a build runs, a look at the shared bar's sources
func _retitle() -> void:
	_retitle_due = Time.get_ticks_msec() + RETITLE_MSEC
	var sources := PackedStringArray(_bar.describe()["sources"])

	if not sources.is_empty() and sources[-1] != String(SOURCE):
		_bar.end(SOURCE)
		_begin()


# hot-script: runs only when the percent or the bar's newest source changes
func _begin() -> void:
	# The panel keeps off the HUD in play unless something stops it, and nothing walks until this is done.
	_bar.blocks_play = true
	# A sweep, not a fill: the build reports only between passes, and a fill would stand still for tens of seconds.
	_bar.begin(SOURCE, "Building navigation: %d%%" % shown_percent, -1.0, "Zombies arrive when it is finished.")  # perf-lint: allow string_build only when the percent moves
