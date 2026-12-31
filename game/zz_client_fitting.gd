extends "zz_client_board.gd"

const ZzNetHands := preload("net/zz_net_hands.gd")
const ZzNative := preload("zz_native.gd")

## The shop and fitting screens of [zz_client.gd], split off so each file stays a size the
## efficiency gate allows.


## The key an action is on, as the player has it bound.
func _key(action: StringName) -> String:
	if settings != null and settings.bindings != null:
		var text := settings.bindings.key_for(action)
		if text != "":
			return text

	var row := ZzBindings.make().row_for_action(action)
	return String(row.get("default", action))


func _suspend_input(suspended: bool) -> void:
	# The button's release goes to the menu, so the aim is let go here or it sticks up.
	if suspended:
		_aiming = false

	if _sampler != null:
		_sampler.suspended = suspended

	if player != null and player.sampler != null:
		player.sampler.suspended = suspended


## Whether the local survivor stands within reach of an open trader.
# native-twin: GSSimZzFrame.near_trader
func _near_trader(only_open := true) -> bool:
	return _frame.near_trader(self, only_open)


func is_shop_open() -> bool:
	return _shop_menu != null and _shop_menu.visible


func is_bestiary_open() -> bool:
	return _bestiary_menu != null and _bestiary_menu.is_open()


## The list of infected the installed packs offer. Holds the pointer and the input like the shop.
func open_bestiary() -> void:
	if _bestiary_menu == null or is_bestiary_open() or is_shop_open():
		return
	_using = false
	_firing = false
	_aiming = false
	_suspend_input(true)
	platform.hold_pointer(&"bestiary")
	_chat_shown(false)
	_bestiary_menu.open()


func close_bestiary() -> void:
	if not is_bestiary_open():
		return
	_bestiary_menu.close()
	_chat_shown(true)
	_suspend_input(false)
	platform.release_pointer(&"bestiary")


## A card was clicked: the server decides whether this player may spawn it.
func _bestiary_pick(kind: String) -> void:
	if console != null:
		console.submit("zz_spawn %s" % kind)


## The chat log is its own layer above the HUD and wrote over the menu's lower cards.
func _chat_shown(shown: bool) -> void:
	if chat != null and chat.window != null:
		chat.window.visible = shown


func close_shop() -> void:
	GSSimZzFrame.hide_trader(self)


func _saved_fittings() -> Dictionary:
	return GSSimZzInventoryPreviewNode.saved_fittings(self)


func _wear_fittings() -> void:
	GSSimZzInventoryPreviewNode.wear_fittings(self)


# The inventory (I). The names say "fitting" still: it began as the attachment screen, and callers ask the same of it.


func _build_inventory() -> void:
	_inventory = ZzInventoryMenu.new()
	_inventory.state_fn = _inventory_state
	_inventory.fitting_fn = _fitting_of
	_inventory.avatar_fn = _avatar_look
	_inventory.equip_requested.connect(GSSimZzFrame.gear_requested.bind(self, false))
	weapon_wanted.connect(GSSimZzFrame.gear_requested.bind(self, false))
	_inventory.drop_requested.connect(GSSimZzFrame.gear_requested.bind(self, true))
	_inventory.assign_requested.connect(GSSimZzInventoryPreviewNode.assign_item.bind(self))
	_inventory.fit_requested.connect(GSSimZzInventoryPreviewNode.fit_requested.bind(self))
	_inventory.close_requested.connect(close_fitting)
	hud.add_child(_inventory)


func is_fitting_open() -> bool:
	return _inventory != null and _inventory.visible


func open_fitting() -> void:
	GSSimZzInventoryPreviewNode.open_fitting(self)


func close_fitting() -> void:
	GSSimZzInventoryPreviewNode.close_fitting(self)


## What the inventory shows: the server's CARRY document plus what only this side knows. Empty closes it.
# hot-script: inventory UI, runs on open, change or a click, never per tick
func _inventory_state() -> Dictionary:
	return GSSimZzInventoryPreviewNode.inventory_state(self)


## The fitting [param weapon_id] wears: the saved one, or what the CARRY code says.
# hot-script: inventory UI, runs on open, change or a click, never per tick
func _fitting_of(weapon_id: StringName, code: int) -> GSWeaponFitting:
	var fitting: GSWeaponFitting = GSSimZzInventoryPreviewNode.inventory_fit(self, weapon_id, code)
	return fitting if fitting != null else GSWeaponFitting.new()


# hot-script: inventory UI, runs on open, change or a click, never per tick
func _avatar_look() -> Array:  # perf-lint: allow untyped_array atlas, colour and seed
	return [str(player.call("_atlas")), game.side_colour(ZzGame.SURVIVORS), hash(player.player_id)]  # perf-lint: allow all inventory UI, only while the menu is open


# hot-script: inventory UI, runs on open, change or a click, never per tick
## Finished prompt lines by (kind, id), rebuilt when the Use key's name or the words change, so a
## held prompt is the same String every frame instead of a new one.
var _prompt_lines: Dictionary = {}
var _prompt_key := ""
