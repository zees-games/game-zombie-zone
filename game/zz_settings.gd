extends GSMenuGameSettings

const ZzBindings := preload("zz_bindings.gd")
const ZzViewMotion := preload("zz_view_motion.gd")

## A player's own settings and the menu that changes them: how fast the view turns, how wide
## it is, how loud things are, the window, and the look of the menu itself.
##
## [codeblock]
## var settings := ZzSettings.new()
## add_child(settings)
## settings.setup()                    # loads, and pushes every value at what reads it
## settings.bind_look(sampler.tunables)
## settings.bind_camera(camera)
## settings.bind_audio(audio.manager)
## settings.open()                     # Escape does this in the client
## [/codeblock]
##
## [b]gs-menu's `GSMenuGameSettings` with this game's spec[/b] (2026-11-07). It was a 250-line
## copy of mg-wipeout's file, then a [GSMenuSettings] subclass; what is left is the spec: where the
## document lives, its extra settings and rows, the view transform, the v1 migration and the help text.
##
## [b]The scopes are the family's, not this game's.[/b] `sensitivity` is ACCOUNT under the
## shared `tmc_account` namespace — a person's hand, the same number in every game here.
## `field_of_view` is SERVER_CLAMPED: a wide view is an advantage a server may cap, and
## gs-settings gives a server no way to READ it. The volumes are this machine's.

const SCHEMA_VERSION := 2

## Where this game's own document lives. The shared account document is gs-settings'.
const SETTINGS_DIR := "user://zombiezone_settings"

## The app's namespace. ACCOUNT settings are shared under gs-menu's `tmc_account`.
const APP_NAMESPACE := &"zombiezone"

## Horizontal degrees on a 4:3 frame (the family's measure), Fatal Contact's default: 83.6 vertical.
const DEFAULT_FOV := 100

## Stock keys nothing here applies: every sound is on the SFX bus, the client binds no
## effects beyond the flashbang's flash, and the chat box has no switch.
const NOT_APPLIED: Array[StringName] = [
	&"ui_volume", &"shake_scale", &"chat_window",
]


func _init() -> void:
	super(spec_for())


## The document's schema, as the spec declares it.
static func schema_for() -> GSSettingsSchema:
	return spec_for().make_schema()


## The game's settings as data. Help and Leave are gs-menu's stock: H opens help, Leave leaves the server or quits a solo game.
static func spec_for() -> GSMenuGameSpec:
	var s := GSMenuGameSpec.new()
	s.schema_version = SCHEMA_VERSION
	s.brand_name = "Zombie Zone"
	s.settings_dir = SETTINGS_DIR
	s.app_namespace = APP_NAMESPACE
	s.default_fov = DEFAULT_FOV
	s.reduce_motion_text = "The end-of-map announcement appears at once, with nothing sliding, rising or bursting."
	s.comfort_row_text = "The end-of-map announcement appears at once."
	s.gore_text = "Blood splatters on the surface behind a zombie or survivor you hit."
	s.ambient_text = "The quiet creepy sounds under a map: beds and distant one-shots."
	s.not_applied = NOT_APPLIED
	s.bindings_maker = func() -> GSMenuBindings: return ZzBindings.make()
	s.extra_defs = [
		GSSettingsDef.integer(&"crowd_detail", 1, 0, 2, &"video").with_description(
			"How near a zombie must be to be animated every frame, cast a shadow and be drawn at all."),
		GSSettingsDef.integer(&"vis_mode", 3, 0, 3, &"video").with_description(
			"Which hidden parts of a map are skipped when drawing: none, by precomputed visibility, by occluders, or both."),
	]
	var legs: Variant = GSOwnBodySetting.def()
	if legs != null:
		s.extra_defs.append(legs)
	s.late_defs = [GSSettingsDef.number(&"ambient_frequency", 1.0, 0.0, 2.0, &"audio")]
	# The fitting screen's choices, per weapon (zz_fittings.gd); last, so the older keys keep their order. No row shows it.
	var fittings := GSSettingsDef.text(&"weapon_fittings", "", &"general")
	fittings.max_length = 2048
	# hitmarker_hp: the damage number off a confirmed hit (cvar cl_hitmarker_hp); the marker always shows. No row.
	s.late_defs.append_array([fittings, GSSettingsDef.boolean(&"hitmarker_hp", false, &"general")])  # perf-lint: allow all the settings spec is built once
	# Camera motion, each 0 (off) to 2, 1 being the game's pick ([ZzViewMotion]). One each: a player who cannot take the roll may want the dip.
	for key: StringName in ZzViewMotion.SETTING_KEYS:
		s.late_defs.append(GSSettingsDef.number(key, 1.0, 0.0, 2.0, &"accessibility", 0.05).with_scope(
			GSSettingsDef.Scope.ACCOUNT).with_description(ZzViewMotion.SETTING_KEYS[key][1]))
	s.extra_rows = []
	for key: StringName in ZzViewMotion.SETTING_KEYS:
		s.extra_rows.append([&"general", "Comfort", GSMenuRow.slider(key, ZzViewMotion.SETTING_KEYS[key][0], ZzViewMotion.SETTING_KEYS[key][1])
			.formatted(GSMenuRow.FORMAT_PERCENT_OR_OFF)])
	s.extra_rows += [
		[&"video", "Image", GSMenuRow.select(&"crowd_detail", "Crowd detail",
			"Low animates, shadows and draws far zombies less: faster in a big horde.",
			[[0, "Low"], [1, "Normal"], [2, "High"]])],
		[&"video", "Image", GSMenuRow.select(&"vis_mode", "Map culling",
			"Skips the parts of a map you cannot see. Off draws everything (slower, for checking).",
			[[0, "Off"], [1, "Precomputed"], [2, "Occluders"], [3, "Both"]])],
		[&"video", "Image", GSMenuRow.toggle(GSOwnBodySetting.KEY, "Own legs", "See your own legs and body when you look down.")],
		[&"audio", "Ambience", GSMenuRow.toggle(&"ambient", "Creepy ambience", "Quiet beds and distant sounds under the map.")],
		[&"audio", "Ambience", GSMenuRow.slider(&"ambient_volume", "Ambience volume", "Turns the server's level down; it cannot turn it up.")],
		[&"audio", "Ambience", GSMenuRow.slider(&"ambient_frequency", "Distant sounds", "How often the one-shots come.")],
	]
	# v1 stored the vertical angle; a stored value would now mean a different view.
	s.migrations = {1: func(doc: Dictionary) -> Dictionary:
		doc.erase("field_of_view")
		return doc}
	s.fov_transform = GSMenuApplier.vertical_from_horizontal_4_3
	s.help_about = "Get the team from the shelter at the start to the one at the end, or hold a survival map through its waves. Stay together: the specials go for whoever is alone."
	s.help_sections = [
		["Maps", ["An exodus map is crossed shelter to shelter, opening gates and finishing objectives on the way. A survival map is held where you start: by default ten waves, each bigger than the last, with a breather between in which the downed get up, the dead come back and the caches restock. Hold Use on a damaged door or window to mend it, or to rebuild one that is down."], &"text"],
		["Staying alive", ["At no health you go down, not out: a friend holds Use on you to get you up. After two downs the next one is death, and the dead are rescued beside the team a little later. Pills and revives give borrowed health, the white part of the bar, which drains away. Friendly fire is on."], &"text"],
		["Mouse", [["Left", "Fire"], ["Right", "Shove"], ["Wheel", "Next or previous weapon"]], &"keys"],
		["Boxes", ["Zombies sometimes drop a box. Open it with Use and something random happens to you, your team or the horde; the HUD lists what is still in effect."], &"text"],
	]
	return s


## The cvar over the damage numbers, on the console's local source.
# hot-script: registered once, when the console is bound
func add_cvars(source: GSConsoleLocal) -> void:  # perf-lint: allow all a console variable, registered once
	source.add_var(&"cl_hitmarker_hp", "1 also raises the damage number (HP counter) off what you hit, 0 shows none (the default)",
		func() -> String: return "1" if settings.get_bool(&"hitmarker_hp", false) else "0",
		func(v: String) -> void: var _set := settings.set_value(&"hitmarker_hp", v.strip_edges() == "1"))
