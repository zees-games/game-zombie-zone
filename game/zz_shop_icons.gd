extends Node

## The HUD's and the killcam's way to [ZzWeaponPictures] (zz_weapon_pictures.gd), which draws and keeps the pictures.

const ZzWeaponPictures := preload("zz_weapon_pictures.gd")


## The picture of weapon [param id], or null where nothing can be drawn (a headless run, a weapon with no model).
func icon_for(id: StringName) -> Texture2D:
	return ZzWeaponPictures.texture(id)
