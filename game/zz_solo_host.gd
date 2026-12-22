extends RefCounted

## What a host with no server (the client shell's Solo play, gs-server-deploy's `client/tmc_solo.gd`) tells this game: the map packs it
## mounted and the map it was asked to open. Empty elsewhere. Duck-typed: a delivered game may not name a host's class. Read once, at start.

const SERVICE := &"gs_solo"


## The mounted map packs' `<pack>/<subdir>` directories, read as the module reads its server's.
static func map_dirs(subdir: String) -> PackedStringArray:
	var host: Object = GSRegistry.get_service(SERVICE)
	if host == null or not host.has_method(&"map_dirs"): # perf-lint: allow dynamic_call read once at start
		return PackedStringArray()
	return host.call(&"map_dirs", subdir) # perf-lint: allow dynamic_call read once at start


## The map a solo link names (`?map=`, `--solo-map`); empty when none was asked for.
static func start_map() -> StringName:
	var host: Object = GSRegistry.get_service(SERVICE)
	if host == null or not (&"start_map" in host):
		return &""
	var asked: StringName = host.get(&"start_map") # perf-lint: allow dynamic_call read once at start
	return asked
