extends RefCounted

const ZzConfig := preload("zz_config.gd")

const ZzMapDoc := preload("zz_map_doc.gd")

const ZzPackList := preload("zz_packs.gd")

const ZzNavGraph := preload("zz_nav_graph.gd")

const ZzNpcProfiles := preload("zz_npc_profiles.gd")

const ZzPaths := preload("zz_paths.gd")

const ZzNavJob := preload("zz_nav_job.gd")

const ZzNavLadderFloors := preload("zz_nav_ladder_floors.gd")

## What can come at you, and the ground it walks on. [b]Twelve kinds, and only one is the crowd.[/b] The common infected are most of what is ever alive; the eleven specials are each a different answer to "what does a team that sticks together and shoots straight still have to fear", which is the genre's whole design: [codeblock] common the crowd. Weak alone, a down in seconds when it surrounds you. leaper waits crouched out of sight, then jumps from twenty metres and pins whoever strayed. strangler a tongue from cover across a street: drags one survivor away and chokes them. bloater slow and soft. Its vomit blinds you and calls every common in earshot to
## you; so does its bursting, which is why you shove it rather than shoot it close. ram charges in a straight line, carries whoever it hit and beats them on the floor. spitter lobs acid where you are standing, or where your friend is lying pinned. rider leaps onto a head and steers its victim away from help. brute the boss. Throws a rock, then a car's worth of fists; you shoot it together. sleeper sits crying in the dark. Leave her alone. screamer keeps its distance and screams: a mob comes for whoever it saw. Thin, quick to kill, and the one to shoot first. crawler no legs, flat on the ground, slow; grabs the ankle of whoever walks past and holds them in
## place, gnawing, until somebody shoves it off (the victim can still shoot). riot a common in riot gear: a shield in front that a bullet barely gets through, so it walks into the team's fire. Shot from the side or behind, or shoved round. [/codeblock] [b]Every number here is a default the catalogue carries in `meta`.[/b] A brain reads its numbers with [method GSNpcBrain.tune], so a server owner who wants a faster leaper edits a definition rather than a brain; the difficulty scales on top (see [ZzConfig]). [b]A path, never a `class_name`, for every brain[/b], because a brain in a mounted gs-cloud pack cannot resolve one.

const CHANNEL := "zz.npcs"

## Where built navigation graphs are kept, keyed by the map's digest. Bump the version when the
## builder's output changes for the same document (the digest cannot see code).
const NAV_CACHE_DIR := "user://nav_cache"

const NAV_CACHE_VERSION := 14

## Metres across which two pieces of the graph are joined when nothing solid is between (a floor plan whose rooms stop short of each other); a map's `nav.bridge` overrides, 0 is off.
const NAV_BRIDGE_GAP := 2.5

const NAV_COVER_RANGE := 1.2

## How far from a post the graph's nearest point may be for a stand-in to path to it.
const POST_SNAP := 2.5

const COMMON := &"common"

const LEAPER := &"leaper"

const STRANGLER := &"strangler"

const BLOATER := &"bloater"

const RAM := &"ram"

const SPITTER := &"spitter"

const RIDER := &"rider"

const BRUTE := &"brute"

const SLEEPER := &"sleeper"

const SCREAMER := &"screamer"

const CRAWLER := &"crawler"

const RIOT := &"riot"

const MUTANT := &"mutant"

const OIL_MONSTER := &"oil_monster"

const FACTION := &"infected"

static var SCENE := ZzPaths.rebase("res://npcs/zz_zombie.tscn")
static var COMMON_BRAIN := ZzPaths.rebase("res://npcs/zz_common_brain.gd")

## Whether the navigation builder's point, edge and cover passes run in gs-sim ([member GSNpcNavBuilder.native_enabled]);
## false keeps the script passes, which build the same graph. The cvar `zz_native_nav`; read when a build begins.
static var native_nav: bool = true


## A navigation builder with [member native_nav] applied. Set by name: gs-npc before the builder's switch has none,
## and setting a missing property does nothing.
static func new_builder() -> GSNpcNavBuilder:
	var builder := GSNpcNavBuilder.new()
	builder.set(&"native_enabled", native_nav)  # perf-lint: allow dynamic_call once a build
	return builder


## This game's native switches, as gs-game's [constant GSGameNativeCvars.SWITCHES] rows, bound by the module through
## [method GSGameNativeCvars.register_one]: `[cvar, script path, static name, help]`.
static var NATIVE_SWITCHES: Array[Array] = [
	["zz_native_nav", ZzPaths.rebase("res://game/zz_npcs_base.gd"), "native_nav",
		"1: the horde's navigation graph builds its points, edges and cover in gs-sim when its library is installed (the same graph); 0: in script. Takes effect at the next build"],
	["zz_native_avoid", ZzPaths.rebase("res://npcs/zz_zombie_brain_move.gd"), "native_avoid",
		"1: a gs-npc-ai avoidance node a map or pack places runs its separation pass in gs-sim when its library is installed; 0: in script"],
]

## The 27 cells round a point's own, its own first: on a dense graph the point that rules a new one out
## is nearly always in the same cell, so most points stop at the first look-up. Order changes no answer.
const _NEIGHBOUR_CELLS: Array[Vector3i] = [
	Vector3i(0, 0, 0),
	Vector3i(-1, 0, 0), Vector3i(1, 0, 0), Vector3i(0, 0, -1), Vector3i(0, 0, 1), Vector3i(0, -1, 0), Vector3i(0, 1, 0),
	Vector3i(-1, 0, -1), Vector3i(-1, 0, 1), Vector3i(1, 0, -1), Vector3i(1, 0, 1),
	Vector3i(-1, -1, 0), Vector3i(1, -1, 0), Vector3i(0, -1, -1), Vector3i(0, -1, 1),
	Vector3i(-1, 1, 0), Vector3i(1, 1, 0), Vector3i(0, 1, -1), Vector3i(0, 1, 1),
	Vector3i(-1, -1, -1), Vector3i(-1, -1, 1), Vector3i(1, -1, -1), Vector3i(1, -1, 1),
	Vector3i(-1, 1, -1), Vector3i(-1, 1, 1), Vector3i(1, 1, -1), Vector3i(1, 1, 1),
]

## The points of [param nav] that pass [param filter], thinned so no two are closer than [param spacing]: what
## `GSNpcDirector.set_spawn_points_from_nav` returns, the same points in the same order (the first of two close ones wins), but through a
## grid of cells one spacing wide. The director's own loop compares every point with every kept one, which was 0.6 s a round on a big map.
static func thinned_points(nav: GSNpcNavData, spacing: float, filter: GSNpcNavFilter) -> PackedVector3Array:
	var kept := PackedVector3Array()

	if nav == null or nav.points.is_empty():
		return kept

	var spacing_sq := spacing * spacing
	var size := maxf(spacing, 0.001)
	var cells: Dictionary = {}

	for i in nav.points.size():
		if filter != null and not filter.passes(nav.area_of(i), nav.flags_of(i)):
			continue

		var point := nav.points[i]
		var cx := floori(point.x / size)
		var cy := floori(point.y / size)
		var cz := floori(point.z / size)
		var too_close := false
		var cell := Vector3i(cx, cy, cz)

		for offset in _NEIGHBOUR_CELLS:
			var bucket: Variant = cells.get(cell + offset)

			if bucket == null:
				continue

			for other: Vector3 in bucket:
				if other.distance_squared_to(point) < spacing_sq:
					too_close = true
					break

			if too_close:
				break

		if too_close:
			continue

		kept.append(point)

		# A packed array is a value: it goes back into the dictionary after the append.
		var bucket_in: PackedVector3Array = cells.get(cell, PackedVector3Array())
		bucket_in.append(point)
		cells[cell] = bucket_in

	return kept
