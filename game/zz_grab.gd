extends RefCounted

## A common zombie's swing that takes hold instead: the survivor cannot use their hands until a shove
## (or a blow with a melee weapon) throws it off, or a friend does. The hold itself is [ZzPins].

const ZzController := preload("zz_controller.gd")
const ZzGame := preload("zz_game.gd")
const ZzNpcs := preload("zz_npcs.gd")
const ZzPins := preload("zz_pins.gd")
const ZzPlayer := preload("zz_player.gd")
const ZzWeaponSounds := preload("zz_weapon_sounds.gd")

## Seconds after one hold ends before the same survivor can be taken again.
const AGAIN_SECONDS := 6.0


## A common's swing landed: it tags them (slows), and now and then grabs on. Deterministic from the tick.
# hot-script: game rule, one swing landing
static func landed(game: ZzGame, npc: GSNpcInstance, entity: int, player: ZzPlayer) -> void:
	if npc == null or npc.def.id != ZzNpcs.COMMON or not player.is_up():
		return
	var _tagged := player.controller.add_modifier(ZzController.TAGGED)
	if game.pins == null or game.now() < float(player.get_meta(&"zz_grab_free_at", 0.0)):
		return
	if float(posmod(hash(Vector2i(game.current_tick(), entity)), 1000)) >= game.config.grab_chance * 1000.0:
		return
	if game.pins.pin(entity, npc, player.player_id, ZzPins.HOLD):
		player.set_meta(&"zz_grab_free_at", game.now() + AGAIN_SECONDS)


## Down, watching or held: whatever was in use stops. Held by a common, the shove key or the trigger with
## a melee weapon still throws it off.
# hot-script: game rule, only while held or down
static func hands_tied(game: ZzGame, player: ZzPlayer, shove_pressed: bool, fire_pressed: bool) -> void:
	game.cancel_use(player)
	game.weapon_layer.reset_key(player)
	if not player.is_up() or (player.pin_kind != ZzPins.HOLD and player.pin_kind != ZzPins.GRAB):
		return
	if shove_pressed or (fire_pressed and ZzWeaponSounds.is_melee(player.held_id())):
		game._shove(player)


## The pins a shove breaks: first what has hold of the shover, thrown back harder than the crowd, then a
## friend in reach with something on them (or their something in reach), which scores.
# hot-script: one-off event, a shove
static func shove_off(game: ZzGame, player: ZzPlayer) -> void:
	var pins := game.pins
	if pins == null:
		return
	if player.is_pinned():
		var _freed := pins.shoved(player.player_id)

	var origin := player.feet()
	var reach := game.config.shove_range + 0.5
	for victim: StringName in pins.pins.keys():
		var friend := game.player_by_id(victim)
		var holder := pins.holder_of(victim)

		if friend == null or friend == player:
			continue

		var near_friend := friend.feet().distance_to(origin) <= reach
		var near_holder := holder != null and holder.position().distance_to(origin) <= reach

		if (near_friend or near_holder) and pins.shoved(victim):
			player.points += 2

			if game.progress != null:
				game.progress.on_saved(player.player_id)


## A held bot taps shove until it is free. True when a shove is all it can do.
# hot-script: game rule, two compares per bot
static func bot_hold(game: ZzGame, player: ZzPlayer) -> bool:
	if player.pin_kind != ZzPins.HOLD and player.pin_kind != ZzPins.GRAB:
		return false
	player.shove_held = (game.current_tick() % 8) < 2
	return player.pin_kind == ZzPins.HOLD
