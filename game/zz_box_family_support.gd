extends RefCounted

## Support boxes (med-supplies, help, back-from-the-dead, heal, refill, 9-lives, upgrade, gym, ...).
## A box handler (`zz_box_<id>.gd`, extends `zz_box_effect.gd`) is listed here under its id and
## from then on drops; its numbers are its boxes.json row (`boxes.number` / `boxes.count`).

const HANDLERS := {
	"med-supplies": preload("zz_box_med_supplies.gd"),
	"help": preload("zz_box_help.gd"),
	"back-from-the-dead": preload("zz_box_back_from_the_dead.gd"),
	"heal": preload("zz_box_heal.gd"),
	"refill": preload("zz_box_refill.gd"),
	"9-lives": preload("zz_box_9_lives.gd"),
	"im-the-upgrade": preload("zz_box_im_the_upgrade.gd"),
	"hit-the-gym": preload("zz_box_hit_the_gym.gd"),
	"more-wishes": preload("zz_box_more_wishes.gd"),
	"real-life": preload("zz_box_real_life.gd"),
	"lifeline": preload("zz_box_speed.gd"),
	"windfall": preload("zz_box_windfall.gd"),
	"famine": preload("zz_box_windfall.gd"),
}
