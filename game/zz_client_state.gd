extends Node

## The declarations of [zz_client.gd]: constants, signals and variables, so the file that extends this holds behaviour only.

const ZzEvents := preload("net/zz_events.gd")
const ZzEventsMapFx := preload("net/zz_events_map_fx.gd")
const ZzAudio := preload("zz_audio.gd")
const ZzSpawnEdit := preload("zz_spawn_edit.gd")
const ZzBindings := preload("zz_bindings.gd")
const ZzBots := preload("zz_bots.gd")
const ZzCarry := preload("zz_carry.gd")
const ZzTouch := preload("zz_touch.gd")
const ZzSimHost := preload("zz_sim_host.gd")
const ZzBoxes := preload("zz_boxes.gd")
const ZzBoxHands := preload("zz_box_hands.gd")
const ZzDefibHands := preload("zz_defib_hands.gd")
const ZzFigure := preload("zz_figure.gd")
const ZzSettings := preload("zz_settings.gd")
const ZzBlood := preload("zz_blood.gd")
const ZzBreakFx := preload("zz_break_fx.gd")
const ZzServices := preload("zz_services.gd")
const ZzNetBridge := preload("net/zz_net_bridge.gd")
const ZzSupplyView := preload("zz_supply_view.gd")
const ZzNetCommand := preload("net/zz_net_command.gd")
const ZzConfig := preload("zz_config.gd")
const ZzGame := preload("zz_game.gd")
const ZzHud := preload("zz_hud.gd")
const ZzKillcam := preload("zz_killcam.gd")
const ZzShopIcons := preload("zz_shop_icons.gd")
const ZzLoot := preload("zz_loot.gd")
const ZzLateArt := preload("zz_late_art.gd")
const ZzMapDoc := preload("zz_map_doc.gd")
const MapThreads := preload("res://addons/gs_game/runtime/gs_game_map_threads.gd")
const ZzNpcs := preload("zz_npcs.gd")
const ZzPaths := preload("zz_paths.gd")
const ZzImpactMarks := preload("zz_impact_marks.gd")
const ZzPlayer := preload("zz_player.gd")
const ZzWeapons := preload("zz_weapons.gd")
const ZzThrowables := preload("zz_throwables.gd")
const ZzGrenadeHand := preload("zz_grenade_hand.gd")
const ZzClientKit := preload("zz_client_kit.gd")
const ZzItemSlots := preload("zz_item_slots.gd")
const ZzWorldView := preload("zz_world_view.gd")
const ZzShopMenu := preload("zz_shop_menu.gd")
const ZzBestiaryMenu := preload("zz_bestiary_menu.gd")
const ZzInventoryMenu := preload("zz_inventory_menu.gd")
const ZzPacks := preload("zz_packs.gd")
const ZzFittings := preload("zz_fittings.gd")
const ZzZombieBody := preload("../npcs/zz_zombie_body.gd")
const ZzZombieView := preload("../npcs/zz_zombie_view.gd")
const ZzWeaponIcons := preload("zz_weapon_icons.gd")

## One local survivor, a camera, a HUD and the world drawn round them, over a [ZzGame], offline or on a server.
## Offline is the same world class with `authoritative` true and stand-ins for a team; only [ZzNetBridge] changes where answers come from.
## First person (F5 for third); down, the camera drops to the floor; dead, it watches the others.

const CHANNEL := "zz.client"

const CHASE_BACK := 2.6
const CHASE_UP := 0.6

@export var config_file: String = "user://cfg/zombiezone.json"
@export var force_offline: bool = false
## Off for tests and tools: the offline gate otherwise waits on the content download.
@export var standalone_content: bool = true

## How many stand-ins an offline map gets beside you.
@export_range(0, 12, 1, "or_greater") var offline_bots: int = 3

## A number key named a weapon that was moved to it: bring it up.
signal weapon_wanted(id: StringName)

var game: ZzGame = null
## Maps dropped on the window or the executable, named by --map-path=, or picked from the settings menu (gs-map's GSMapImport).
var map_import: GSMapImport = null
var player: ZzPlayer = null
## The flashlight on the eye and the other survivors' beams (gs-flashlight); the server owns on/off.
var flash: GSFlashlight = null
var flash_crowd: GSFlashlightCrowd = null
var _flash_ticks := 0
## Ticks left to hold ACT_FIRE_MODE after the fire-mode key was pressed.
var _fire_mode_ticks := 0
## Ticks left to hold ACT_CYCLE after the slot key was pressed twice.
var _cycle_ticks := 0
## Ticks left to hold ACT_DROP after the drop-weapon key was pressed.
var _drop_ticks := 0
## Whether the drop-weapon key is down now: the server holds it for `sv_weapon_drop_key_hold`.
var _drop_down := false
var _give_pills_ticks := 0
var _give_kit_ticks := 0
## This end's copy of the carry rules: stows several per slot like the server, never refuses on weight.
var _mirror := ZzCarry.new()
var _flash_msec := -100000

## Keeps the screen covered, and the local body and the input still, until the map, the
## player and the camera are all in. The platform's; see [GSGameClient].
var gate: GSLoadGate = null

## gs-game's client platform: the cover, settings and menu, console, Tab, M, the pointer, the
## input block and the browser's filesystem flush.
var platform: GSGameClient = null
## The solo game's server as a loopback server process this client joined ([ZzSimHost]), else null.
var _sim_host: ZzSimHost = null
var camera: Camera3D = null
var hud: ZzHud = null
var board: GSMenuScoreboard = null
var chat: GSGameChatClient = null
var audio: ZzAudio = null
var settings: ZzSettings = null

## The player's console (the platform's).
var console: GSConsoleController = null
var world_view: ZzWorldView = null
## Blood behind a body the local shooter hit (see zz_blood.gd).
var blood: ZzBlood = null
## Splinters where a barricade or a support breaks.
var break_fx: ZzBreakFx = null

## Your own gun, drawn. Never decides anything: every shot is the server's.
var weapons: ZeeWeaponRig = null
var view_model: ZeeViewModel = null
## The supply in your hands, drawn instead of the gun (zz_supply_view.gd).
var supply_view: ZzSupplyView = null
var defib_hands: Node3D = null
var _defib_sound: bool = false
## Survivors other than this one heard charging a defibrillator now, by player key.
var _onlookers: RefCounted = preload("zz_native.gd").create(&"GSSimZzOnlookers")
## The client's frame in gs-sim (`zz_frame.rs`).
var _frame: RefCounted = preload("zz_native.gd").create(&"GSSimZzFrame")
## A physics tick of this client: the command, the hands' bits and the drawn gun.
var _tick_native: Object = preload("zz_native.gd").create(&"GSSimZzClientTick")
## The crate in the hands while a box is out, a sibling of the gun under the camera.
var box_hands: Node3D = null

var net: GSNetManager = null
var bridge: ZzNetBridge = null
var link: Node = null
## Asks a server whether this player may edit it (sv_workbench_remote); null offline.
var workbench_remote: GSGameWorkbenchRemoteClient = null
## The tuning panel's host: F9 solo or hosting, the admin's remote panel on a server that allows it.
var workbench: GSGameWorkbench = null
## Records every frame and replays the map's last moment ([ZzKillcam]); then the reveal.
var killcam: ZzKillcam = null
var winner_reveal: GSWinnerReveal = null

var third_person: bool = false

var _offline: bool = true
## The server's `mp_killcam_time`; -1 until it has said, so the config's number stands.
var _killcam_sec: float = -1.0

## The server's `mp_killview_camera` ([enum GSKillViewRules.Camera]); the eye until it has said.
var _killcam_camera: int = GSKillViewRules.Camera.EYE

## Weapon pictures for the killcam banner, drawn from the weapon models on first ask.
var _killcam_icons: ZzShopIcons = null
var _map_ending: bool = false
var _end_point := Vector3.ZERO
var _end_left := 0.0
## The longest an ending holds the clock slow or the camera away, in real seconds (the window cvar's own ceiling).
const END_HOLD_MAX := 20.0
## Lets a headless run apply the slow motion, which it skips by default.
var slowmo_in_headless := false
var _slowed := false
var _slow_gen := 0
var _end_elapsed := 0.0
var _end_weight := 0.0
var _end_active := false
var _map_won: bool = false
var _map_why: String = ""
var _board_opened: bool = false
var _covered_by_reveal: Dictionary = {}
var _sampler: GSFpsSampler = null
## The hit flinch the platform drives; `blocked()` refuses the sights for a moment after a hit (sv_unscope_hit).
var _hit_flinch: GSGameHitFlinch = null
## The phone's on-screen buttons ([code]zz_touch.gd[/code]); null off touch.
var _touch: RefCounted = null
var _prewarmed := false
var _watch_id: int = -1
var _arm: GSCameraBoom = null
## The local survivor's crawling arms in first person while down, under a yaw-only pivot at the eye.
var view_arms: GSPlayerViewArms = null
var _arms_yaw: Node3D = null
var _fade: GSCameraFade = null
var _rig_height: float = 0.0
var _started_msec: int = Time.get_ticks_msec()

var _firing: bool = false
var _shoving: bool = false
## The Aim key held (`ZzBindings.AIM`, right mouse): the view model comes up and the lens zooms.
var _aiming: bool = false

## The lens before an aim zooms it: the menu's field of view lands here, not on the camera, so
## the zoom always scales the player's own setting and never compounds frame to frame.
var base_fov: float = GSMenuApplier.vertical_from_horizontal_4_3(ZzSettings.DEFAULT_FOV)
var _reloading: bool = false
var _using: bool = false
## The trader's list as the server last said it ({menu, open, radius, at, items}), and its menu.
var shop_state: Dictionary = {}
var _shop_menu: PanelContainer = null
var _bestiary_menu: PanelContainer = null
## The inventory (I, which also fits attachments), and the fittings it saves in the settings ([constant ZzFittings.SETTING]):
## one dictionary for the session, which the local arsenal's watcher holds by reference.
var _inventory: ZzInventoryMenu = null
## The last CARRY document the server sent (online; offline it is asked of the game).
var _carry_state: Dictionary = {}  # perf-lint: allow all inventory UI, only while the menu is open
var _fittings: Dictionary = {}
var _fittings_read: bool = false
var _healing: bool = false
var _pills: bool = false
var _box_key: bool = false
var _slot: int = 0
## Keys 5 to 9 and what is in the hand from them.
var _items := ZzItemSlots.new()
## gs-sim's hands rules: the supply keys here.
var _hands: RefCounted = preload("zz_hands.gd").create()
var _wheel: GSWeaponWheel

## Box types' colours, offline from the catalogue, connected from the file the server also has.
var _box_colours: Dictionary = {}
var _box_order: Array[StringName] = []
## The water the local survivor was in last frame (a ZzPlayer.WaterLevel), for the splash; the
## low-pass the SFX bus wears under water, and the slot it took (-1 when not worn).
var _last_water_level: int = 0
var _muffler_slot: int = -1
var _box_titles: Dictionary = {}

## A brute is alive: its music plays.
var _brutes: int = 0
