extends RefCounted

## Support boxes (med-supplies, help, back-from-the-dead, heal, refill, 9-lives, im-the-upgrade, hit-the-gym, more-wishes, real-life).
##
## A box is built by writing a handler (`zz_box_<id>.gd`, extends `zz_box_effect.gd`) and listing it
## here under the box's id: `"acid": preload("zz_box_acid.gd")`. From then on it drops. Its numbers
## are its row in boxes/boxes.json; read them with `boxes.number(fx["box"], key)` / `boxes.count`.

const HANDLERS := {}
