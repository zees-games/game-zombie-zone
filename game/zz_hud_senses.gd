extends Node

## What the player's eyes do under the HUD: the flashbang stun and the adrenaline tunnel (`hud.senses`).

const ZzBoxSfx := preload("zz_box_sfx.gd")
const ZzPlayer := preload("zz_player.gd")
const FLASH_CAP := 0.85

## The player's flashing-lights setting (gs-menu binds it): off keeps the blur, sway and dark rim, with no white.
var allow_flashes := true:
	set(value):
		allow_flashes = value
		_stun.flash_cap = FLASH_CAP if value else 0.0

var _stun := GSFxScreenStun.new()
var _tunnel := GSFxScreenTunnel.new()
var _was_flashed := false
var _rush := 0.0


## Adds one under [param hud], its screens a layer below the HUD's own.
static func add_to(hud: CanvasLayer) -> Node:
	var senses: Node = new()
	senses.name = "Senses"
	senses._stun.layer = hud.layer - 1
	senses._tunnel.layer = hud.layer - 1
	senses.add_child(senses._stun)
	senses.add_child(senses._tunnel)
	# gs-fx never sets the parameter, so there is nothing for its tween to move until somebody does.
	senses._tunnel._material.set_shader_parameter("amount", 0.0)
	hud.add_child(senses)
	return senses


## A flash stuns once, as it lands, and wears off by itself. Call every frame.
func flash(player: ZzPlayer) -> void:
	if player.flashed and not _was_flashed:
		_stun.stun(player.flash_strength, player.flash_sec)
		var _bang := ZzBoxSfx.once(self, "flashbang", linear_to_db(clampf(player.flash_strength, 0.1, 1.0)))
	_was_flashed = player.flashed


## Adrenaline tunnel vision, 0 off to 1 (mild is about 0.35).
func set_rush(amount: float) -> void:
	# Called every frame: a new tween each time would never get anywhere.
	if amount == _rush or not _tunnel.is_inside_tree():
		return
	_rush = amount
	_tunnel.set_rush(amount)
