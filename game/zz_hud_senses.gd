extends Node

## What the player's eyes do under the HUD: the flashbang stun and the adrenaline tunnel (`hud.senses`).

const ZzBoxSfx := preload("zz_box_sfx.gd")
const ZzPlayer := preload("zz_player.gd")
const STUN_SEC := 4.0

var _stun := GSFxScreenStun.new()
var _tunnel := GSFxScreenTunnel.new()
var _was_flashed := false


## Adds one under [param hud], its screens a layer below the HUD's own.
static func add_to(hud: CanvasLayer) -> Node:
	var senses: Node = new()
	senses.name = "Senses"
	senses._stun.layer = hud.layer - 1
	senses._tunnel.layer = hud.layer - 1
	senses.add_child(senses._stun)
	senses.add_child(senses._tunnel)
	hud.add_child(senses)
	return senses


## A flash stuns once, as it lands, and wears off by itself. Call every frame.
func flash(player: ZzPlayer) -> void:
	if player.flashed and not _was_flashed:
		_stun.stun(player.flash_strength, STUN_SEC)
		var _bang := ZzBoxSfx.once(self, "flashbang", linear_to_db(clampf(player.flash_strength, 0.1, 1.0)))
	_was_flashed = player.flashed


## Adrenaline tunnel vision, 0 off to 1 (mild is about 0.35).
func set_rush(amount: float) -> void:
	_tunnel.set_rush(amount)
