extends RefCounted

## What play first draws, warmed under the loading cover: shots and the lights play turns on.

## gs-core's GSLoadGate.warm_lights: all three (omni, spot, shadowed). By name, so an older gs-core still runs.
const WARM_LIGHTS := 7


## [param items], the first shot's flash (489 ms) and its tracers, sparks, marks and brass (252 ms) go to [param gate];
## the cover draws them all again under an omni, a spot and a shadowed light (gs-core 62): a lamp or flashlight first
## lighting a material compiled 28 programs in one frame 2.5 s after the cover lifted (web cold).
static func warm(gate: GSLoadGate, items: Array) -> void:  # perf-lint: allow untyped_array GSLoadGate.warm_up takes mixed Material/Mesh items
	gate.set(&"warm_lights", WARM_LIGHTS)  # perf-lint: allow dynamic_call once at load, older gs-core
	if GSAddonApi.build_level("gs_weapon") >= 73:
		items.append_array((GSWeaponMuzzle as Script).call(&"warm_items"))  # perf-lint: allow dynamic_call once at load
	items.append_array(ZeeShotFx.warm())
	gate.warm_up(items)
