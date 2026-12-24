extends RefCounted

## Support boxes (med-supplies, help, back-from-the-dead, heal, refill, 9-lives, im-the-upgrade, hit-the-gym, more-wishes, real-life, lifeline).
##
## A box is built by writing a handler (`zz_box_<id>.gd`, extends `zz_box_effect.gd`) and listing it
## here under the box's id: `"acid": preload("zz_box_acid.gd")`. From then on it drops. Its numbers
## are its row in boxes/boxes.json; read them with `boxes.number(fx["box"], key)` / `boxes.count`.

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
}
