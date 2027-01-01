extends RefCounted

const ZzGame := preload("../zz_game.gd")

## The wire format for everything that is not a snapshot or an input.
##
## Encoders and decoders in pairs, and nothing checks that they are inverses for you —
## `headless_net` round-trips every one of them, because this family has already shipped a
## serialisation whose two ends never met: gs-moderation wrote `"voice muted"` and read
## back a warning, and the one thing that addon existed for silently did nothing.
##
## [b]The map is a document, and it travels whole.[/b] `MAP` carries the normalised document
## a server built (see [ZzMapDoc]), deflated: a client builds the identical map from it and
## needs no map files of its own.
##
## [b]A snapshot carries what moves; an event carries what happens.[/b] Survivors and zombies
## are entities in the snapshot. Everything else is said once, here: a zombie appearing (its
## kind and variant, which never change) and going; a survivor down, picked up, held, freed;
## something lying on the ground and picked up; a box's outcome; a pool of acid, a thrown
## rock and where it landed; an explosion; an objective; a gate. A pool and a rock are pure
## functions of how they began, so one event each draws all of their lives.

enum Kind {
	## Who you are and how fast the server ticks.
	HELLO,
	## The map, as a document. Build it from this.
	MAP,
	## A player is in the world: net id, name, side, face.
	JOIN,
	LEAVE,
	## A player changed sides.
	TEAM,
	## The clock and the numbers a client cannot count for itself.
	CLOCK,
	## A map began or ended, and how.
	ROUND,
	## The map moved on: in the start area, playing.
	PHASE,
	## Somebody is dead, and what did it.
	DEATH,
	## Somebody was handed a weapon.
	ARMED,
	## Text for one player, or for everybody.
	NOTICE,
	## One routed chat line.
	CHAT,
	## What this one player's camera is on now that they are out. To its owner only.
	SPECTATE,
	## A zombie appeared: its net id, kind, variant and where.
	NPC,
	## A zombie went: killed, or tidied away.
	NPC_GONE,
	## A survivor went down, and what did it.
	DOWN,
	## A survivor was picked up, and by whom (0: a box).
	REVIVE,
	## A dead survivor is back.
	RESCUE,
	## A survivor is held by a special: which zombie, and how.
	PIN,
	## Let go, and why.
	UNPIN,
	## Something is on the ground: an id, a kind, an item, a place.
	LOOT,
	## It is not any more, and who took it.
	LOOT_GONE,
	## A box was opened: by whom, which, what came out.
	BOX,
	## A pool of acid, a fire, a healing glow: an id, a kind, a place, a radius, a lifetime.
	HAZARD,
	HAZARD_GONE,
	## Something thrown or falling: an id, a kind, where from, how fast.
	THROW,
	## It landed, or hit somebody.
	LANDED,
	## An explosion: where, how big, what kind.
	BLAST,
	## A survivor was covered in bile, for so long.
	BILE,
	## An objective changed: which, and to what (`holding`, `done`).
	OBJECTIVE,
	## A gate opened.
	GATE,
	## What the boxes are doing to the game: one line per kind of effect.
	EFFECTS,
	## To one survivor: you were hurt, this much, from there.
	HURT,
	## To one survivor: your ammunition was filled. With player id 0 instead: you were healed.
	AMMO,
	## To one survivor: your hit landed on a zombie, this much, there, and whether it killed.
	HIT,
	## A survival map's hold: the style, the stage, which wave or night of how many, the
	## stage's seconds, the wave's zombies left, its twist, and the daylight.
	SURVIVAL,
	## A barricade's strength and whether it stands.
	BARRICADE,
	## The map's toys: the map's id, then their net ids in toy order (both ends build the toys
	## in the same order from the map). After MAP, and to a joiner after theirs.
	TOYS,
	## A sentry turret was set up: id, place, which way it faces, seconds it lasts.
	TURRET,
	## It fired at this point.
	TURRET_FIRE,
	## It ran out, or was taken down.
	TURRET_GONE,
	## A lift, door or other moving part of a converted map changed state: index, start tick,
	## fraction then, direction, locked.
	MOVER,
	## Blood on a surface: a point and the surface's normal, to everybody but the shooter, who
	## splatters it from their own HIT. An older client ignores a kind it does not know.
	SPLAT,
	## A dead survivor was shocked back by a defibrillator: who, and by whom (a pair).
	DEFIB,
	## The trader menu: whether it is open, where, how far it reaches, and the items with their prices (JSON).
	SHOP,
	## The map's navigation graph is being built: percent done, or none when it is not.
	NAV,
	## A brush the map's point_template copied, or removed: id, model, offset, alive.
	COPY,
	## A map's logic told its ears something: a sound fade or spin, or a beat (`MapFx`).
	MAP_FX,
	## Physics crates that moved: for each, the loot id, the place and the turn.
	LOOT_MOVED,
	## What this one player carries: weight, limit, backpack, speed scale and the weapons by slot (JSON). To its owner only.
	CARRY,
	## One piece of a map document too big for one message: which map, which piece of how many.
	MAP_PART,
	## A shootable support broke (its index in the map's list); what stood on it is the toys' own.
	SUPPORT,
	## A survivor's class and the skin it wears this spawn: player, class id, skin id (empty: their own avatar).
	CLASSED,
	## A weapon left a hand or a corpse: id, weapon, ammo, pose, throw, seconds left, lying still. Also one per lying weapon at signon.
	WEAPON_DROP,
	## A dropped weapon came to rest: its id and the pose to snap to.
	WEAPON_SETTLED,
	## A dropped weapon is gone: its id and who took it (0 for expiry, the cap or a new round).
	WEAPON_GONE,
	## Where a shot left marks on the map: up to a dozen points with a surface normal each (a bullet hole, both faces of a wall it went through, each bounce). To everybody.
	IMPACT,
	## A thrown knife flew, bounced, lay, stuck or was taken (gs-weapon's GSWeaponKnifeWire). Also one per knife out at signon.
	KNIFE,
	## Which zombie body this one player now drives (its net id), or 0 when they let go. To its owner only.
	POSSESS,
	## To its owner only: the fitting the server holds for a weapon (id, code), sent when it refused a fit so the menu shows what is true.
	FITTING,
	## A thrown grenade bounced: its id, where, and the velocity it left with.
	BOUNCE,
	HAND, SKY, WORLD, PROPS, ## Somebody else's dry click or blow ([code]zz_net_hands.gd[/code]). SKY: a plane pass or a falling missile, bomb or meteor ([code]zz_events_sky.gd[/code]). WORLD: disasters, weather and bullets (gs-sim's GSSimZzBallistics). PROPS: the map's physics props ([code]zz_events_props.gd[/code]).
}

## What a MAP_FX says.
enum MapFx { FADE, SPIN, BEAT, END }
## A MAP_FX names its entity and its length (tenths of a second) as varints: no limit on either.
## A map's ending (`MapFx.END`): the slow motion's scale and length, and the camera point, as far as a client believes them.
const END_SCALE_MIN := 0.05
const END_SECONDS_MAX := 15.0

enum Ask {
	## I have built my world and can receive. Tell me everything in it.
	READY,
	## I typed a line. The server decides what channel it lands on and who hears it.
	SAY,
	## I am out: show me the next person, the previous one, or the other camera.
	SPECTATE,
	## I want to buy this item from the trader. The server checks reach, window, stock and points.
	BUY,
	## Fit this weapon so (`GSWeaponAttachments.encode`; 0 takes everything off). The server
	## decodes against its own catalogue and refuses a fitting that is not legal.
	FIT,
	GEAR, ## Backpack, written as FIT: weapon id, then op 0 = to hand and front of its slot, 1 = drop.
}

## Every decoder returns an `ok` beside its fields, and every caller checks it.
##
## [b]A reader past its end returns plausible zeros rather than failing.[/b] gs-net shipped
## with exhaustion that was not sticky, so a decoder that skipped this check got a
## believable value for the field AFTER the overrun — and a truncated packet decodes as a
## valid message about nothing.
const NAME_BYTES := 64
const ID_BYTES := 64
const TEXT_BYTES := 256

## The largest map a reader accepts: [ZzMapDoc.WIRE_LIMIT] and its header.
const MAP_BYTES := 65536 + 16

## A map larger than this is sent as MAP_PART pieces of this size (a browser's outbound buffer is 64 KiB).
const MAP_PART_BYTES := 32768
## The most pieces a reader accepts for one map: a hostile server cannot make a client hold more than 64 MiB.
const MAP_PARTS_MAX := 2048

## The most an avatar document may take in a JOIN.
const AVATAR_BYTES := 1024

## The box effects list, as JSON.
const EFFECTS_BYTES := 2048

## Where a body may be, in metres, on the wire. Read from [ZzGame], not written here: a
## quantised position is decoded against this range, and two files holding two numbers put
## the thing somewhere else (game-fatal-contact: 256 against 128).
const WORLD_EXTENT := ZzGame.NET_WORLD_EXTENT
const POS_BITS := 24

## Velocities of thrown things, m/s.
const SPEED_MAX := 80.0
const SPEED_BITS := 14

## Clock seconds travel as a varint of hundredths: no ceiling (a 3-hour hold, a day), 10 ms steps.
const CLOCK_STEP := 100.0

const TEAM_BITS := 3
const PHASE_BITS := 3


static func kind_name(kind: int) -> String:
	var names := Kind.keys()
	return String(names[kind]) if kind >= 0 and kind < names.size() else "?"


static func ask_name(ask: int) -> String:
	var names := Ask.keys()
	return String(names[ask]) if ask >= 0 and ask < names.size() else "?"


static var _codec: Object = null


## `GSSimZzEvents`, which writes the frequent events (shots, hits, thrown things, movers, pushed crates) and reads them.
# hot-script: rules the process's one native object, made on first use
static func codec() -> Object:
	return _codec if _codec != null else _make_codec()


static func _make_codec() -> Object:
	_codec = preload("../zz_native.gd").create(&"GSSimZzEvents")
	_codec.call(&"configure", WORLD_EXTENT, PackedInt64Array([Kind.LOOT_MOVED, Kind.TURRET_FIRE, Kind.THROW,
		Kind.BOUNCE, Kind.LANDED, Kind.BLAST, Kind.MOVER, Kind.HURT, Kind.HIT, Kind.SPLAT, Kind.IMPACT]))
	return _codec


# native-twin: GSSimZzEvents.read
static func _read(kind: Kind, r: GSNetReader) -> Dictionary:  # perf-lint: allow untyped_array handed to gs-sim, which takes any row
	return codec().call(&"read", kind, r.get(&"_bytes"), r.get(&"_bit_pos"), r.get(&"_end_bits"))  # perf-lint: allow dynamic_call a native class reached by name


## Largest tick_rate the 9-bit field carries; above it the rate travels in a trailing varint after the caps.
const HELLO_RATE_MAX := 511


# The map's clock

## The clock: the map number, its phase and how long it has been in it, a survival hold's time
## and goal (0 for none), who is left, the objective in play and its state.
# hot-script: rules runs when a peer joins; the steady clock line is built natively. Per-tick work here: WRITE IT IN RUST.
static func write_clock(
	round_number: int, phase: int, elapsed: float, held: float, goal: float,
	alive: int, playable: bool, objective: int, objective_state: int, objective_ends: float,
	grace_left: float = 0.0
) -> PackedByteArray:
	return GSSimZzNetworkNode.write_clock(round_number, phase, elapsed, held, goal, alive,
		playable, objective, objective_state, objective_ends, grace_left)


static func read_clock(r: GSNetReader) -> Dictionary:
	return GSSimZzNetworkNode.read_clock(r)


## 127 on the wire: no navigation build is running.
const NAV_NONE := 127


static func write_nav(percent: int) -> PackedByteArray:
	return GSSimZzNetworkNode.write_nav(percent)


## `percent` is -1 when no build is running.
static func read_nav(r: GSNetReader) -> Dictionary:
	return GSSimZzNetworkNode.read_nav(r)


## Next (+1), previous (-1), or the other camera (0).
static func write_ask_spectate(direction: int) -> PackedByteArray:
	return GSSimZzNetworkNode.write_ask_spectate(direction)


static func read_ask_spectate(r: GSNetReader) -> Dictionary:
	return GSSimZzNetworkNode.read_ask_spectate(r)


## The most crates one LOOT_MOVED carries (the cap on awake crates is 256).
static func write_loot_moved(batch: Array) -> PackedByteArray:
	return codec().call(&"write_loot_moved", batch)  # perf-lint: allow dynamic_call a native class reached by name


static func read_loot_moved(r: GSNetReader) -> Dictionary:
	return _read(Kind.LOOT_MOVED, r)


static func write_turret_fire(id: int, target: Vector3) -> PackedByteArray:
	return codec().call(&"write_turret_fire", id, target)  # perf-lint: allow dynamic_call a native class reached by name


static func read_turret_fire(r: GSNetReader) -> Dictionary:
	return _read(Kind.TURRET_FIRE, r)


static func write_bounce(id: int, at: Vector3, velocity: Vector3) -> PackedByteArray:
	return codec().call(&"write_bounce", id, at, velocity)  # perf-lint: allow dynamic_call a native class reached by name


static func read_bounce(r: GSNetReader) -> Dictionary:
	return _read(Kind.BOUNCE, r)


static func write_blast(at: Vector3, radius: float, kind: StringName) -> PackedByteArray:
	return codec().call(&"write_blast", at, radius, kind)  # perf-lint: allow dynamic_call a native class reached by name


static func read_blast(r: GSNetReader) -> Dictionary:
	return _read(Kind.BLAST, r)


static func write_mover(state: Array, index: int) -> PackedByteArray:
	return codec().call(&"write_mover", state, index)  # perf-lint: allow dynamic_call a native class reached by name


static func read_mover(r: GSNetReader) -> Dictionary:
	return _read(Kind.MOVER, r)


## A survival map's hold, as [method ZzGame.survival_state] says it. `left` and `remaining` are
## -1 for none, sent one up; the twist is its index in [constant TWIST_NAMES] (0 none).
const TWIST_NAMES := ["", "sprinters", "swarm", "heavies", "hunters"]

static func write_survival(state: Dictionary) -> PackedByteArray:
	return GSSimZzNetworkNode.write_survival(state)


static func read_survival(r: GSNetReader) -> Dictionary:
	return GSSimZzNetworkNode.read_survival(r)


## Your hit landed: on which zombie (its entity serial, which only groups hits on one body: a
## whole entity id is a kind times 10^12 and does not fit the field), how
## much, where, and whether it was a kill or a head. For the shooter's hit marker and damage
## numbers, which are drawn from this and never from the local prediction.
static func write_hit(victim: int, amount: float, point: Vector3, killed: bool, headshot: bool) -> PackedByteArray:
	return codec().call(&"write_hit", victim, amount, point, killed, headshot)  # perf-lint: allow dynamic_call a native class reached by name


static func read_hit(r: GSNetReader) -> Dictionary:
	return _read(Kind.HIT, r)


static func write_splat(point: Vector3, normal: Vector3) -> PackedByteArray:
	return codec().call(&"write_splat", point, normal)  # perf-lint: allow dynamic_call a native class reached by name


static func read_splat(r: GSNetReader) -> Dictionary:
	return _read(Kind.SPLAT, r)


## A shot's marks: a count, then a point and an octahedral normal for each (SPLAT's encoding).
static func write_impact(marks: Array) -> PackedByteArray:
	return codec().call(&"write_impact", marks)  # perf-lint: allow dynamic_call a native class reached by name


static func read_impact(r: GSNetReader) -> Dictionary:
	return _read(Kind.IMPACT, r)
