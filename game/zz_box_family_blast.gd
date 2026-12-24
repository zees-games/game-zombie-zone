extends RefCounted

## Blast boxes (bombs-below, meteor-strike, time-bomb, tick-tock, danger-close).
## A box handler (`zz_box_<id>.gd`, extends `zz_box_effect.gd`) is listed here under its id and
## from then on drops; its numbers are its boxes.json row (`boxes.number` / `boxes.count`).

const HANDLERS := {
	"bombs-below": preload("zz_box_bombs_below.gd"),
	"meteor-strike": preload("zz_box_meteor_strike.gd"),
	"time-bomb": preload("zz_box_time_bomb.gd"),
	"tick-tock": preload("zz_box_tick_tock.gd"),
	"danger-close": preload("zz_box_danger_close.gd"),
}
