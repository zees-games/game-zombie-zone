# Survival

How a survival map is held, and why each piece is shaped the way it is. The first play test asked for it: "make sure there are maps that also act as survival where all the players spawn in big maps and the humans need to survive until the timer is up (or if configured, could have days, nights, or just rounds) ... By default, make it 10 rounds of hordes ... each round gets harder." And: "There should be many survivors, but it would require the map to be much larger."

## The two modes

A map is **exodus** (from the start shelter to the end one; called "campaign" until the play test asked for a name of its own, and a document that still says `campaign` is read as exodus) or **survival** (hold where you are). The rest of this file is survival.

## The schedule is the director's, the meaning is the game's

gs-npc-ai-director's `GSNpcDirectorWaves` is the schedule: quiet stretches and horde stretches in one of three styles. It spawns nothing; it says what is owed and how hard the stretch is. `game/zz_survival.gd` is what that means here, and `zz_survival` (cvar, `ZzConfig.survival_style`) picks the style:

| Style | Default | Horde stretch | Quiet stretch | Won when |
| --- | --- | --- | --- | --- |
| `waves` | yes, 10 waves | a wave: a count of commons (16 + 4 per survivor, growing), cleared by killing them | a 30 s breather (30 s before the first) | the last wave is cleared |
| `nights` | 5 nights | a night of 150 s: the horde's own pacing (director, mobs, specials, brute) at the night's strength | a 60 s day, the map's `day_environment` light | dawn after the last night |
| `clock` | `zz_survive_seconds` or the map's own | one stretch, harder as it runs (0: as long as anybody lasts) | none | the clock runs out |

**Why the stress cycle is not the hold.** The director's build-up / peak / relax ends its relax on distance travelled, and a team holding a school travels nowhere: the relax never ends. A hold is a schedule; the schedule lives beside the director, not inside it.

**A wave is released, never dropped.** `take()` hands out what the release rate has accrued (1.5 a second in wave 1, faster each wave), within the room the alive cap leaves (`commons_cap`), and what the spawner refuses is owed again (`give_back`). A wave of a hundred on one frame is a hitch and a crowd at one door.

**From the map's edges.** A wave comes from the map's `zombie_spawns` (the car park, the outfield, the tree line), out of sight, fifteen metres or more from everybody, and on ground that reaches somebody; only when no hint will do, from the graph's own points. Drawn from anywhere out of sight, the first school wave came out of the gym's back corner, which nobody was looking at.

**Cleared means dead, with a backstop.** A wave ends when all of it is out and none is alive, 30 s after its last release once three or fewer are left, or 150 s after it whatever is left (`overtime`); then what is left far from everybody is tidied away and the rest are sent at the team. Two commons bashing at a door nobody could see through held a camp's breather off past the minute.

## What makes it ours

- **The breather is a patch-up, not a shop.** The downed get up, the dead come back beside the team, everybody standing gets 30 health, and every cache (`caches` in the map) is cleared and restocked: ammunition, a medkit or pills, a gun from the tier the hold has reached (primaries, heavies past the middle), a throwable from wave 3. No money and no menu: what is on the table goes to whoever walks over.
- **The barricades are the clock that matters** (below). Mending is the breather's other job.
- **Twists** from wave 3, never the same twice running and one wave in three straight: sprinters (a quarter faster), swarm (half as many again, each at 60 % health), heavies (fewer, 180 % health), hunters (half as many specials again). A brute's wave draws none. Announced with the wave and on the HUD.
- **A brute every fifth wave, two with the last** (`zz_brute_every`), each arriving once another third of the wave is out; its wave is not over while it stands, and one left at the overtime leaves rather than carry on into the next.
- **Specials per wave**: one from the second wave and 0.6 more each wave after, for every six survivors, spread over the wave.

## Barricades

A box with a `barricade` id is part of one; `barricades` in the document names it (`label`, `health`). The builder puts them across doorways: planks to the lintel (`door`), planks to chest height (`window`, which the team shoots over and a zombie at the boards can reach across), or one steel sheet (`shutter`).

**On the zombies' ground, on purpose.** A shut gate is cut out of the nav graph so the horde goes round it; a barricade is left in (`"nav": false` on its boxes, and `ZzNpcs.nav_for` skips it), so the horde paths straight at it and is stopped by its boxes. Cut out, a school has no way in: every wave "cannot reach anybody" and nothing ever comes to a window. `headless_maps` checks both faces of every barricade are on the graph.

**Bashing is checked after every kind's own decision** (`zz_zombie_brain._bash_if_barred`): a zombie whose wish points into an intact barricade within 0.75 m of its face stops, faces it, plays its attack, and takes `barricade_bash` (6) a second off it, a special twice that, a brute ten times. The horde answers from a four-metre grid of barricade cells, so a zombie nowhere near one costs a dictionary lookup.

**A prop with physics in the way** (`phys_props`, pushed there by anybody) is torn at the same way: gs-sim's `GSSimPropField.crowd` finds the zombies it holds up, takes the same `barricade_bash` off it and shoves it. One that cannot break is only shoved. The map editor (F9) makes any prop static, physical or explosive on the running map: `ZzMap.map_phys_changed` rebuilds the bodies, boxes and drawing on both ends; the zombies' graph follows only the document.

**Mending** is E held on a barricade within reach (2 s, +120); a broken one is rebuilt by the same, unless a zombie stands in the gap, and **never while it is being torn at** (`ZzGame.MEND_LOCKOUT`, 1.5 s after the last blow; "They are tearing at it. Clear them off first."). Without the lockout a mend (60 a second) outran any crowd at a window (6 a second a zombie), and stand-ins behind boards they could not see through mended for ever: in the first long runs no wave on any big map was ever cleared, every one ended on overtime with nobody down. The boards are held by killing what tears at them; mending is the breather's job, or a lull's. Stand-ins skip a barricade being torn at, and shoot a zombie's head when only its head shows over a window's boards (aimed at the chest, every shot went into the planks). The server tells clients each change in sixteenths (BARRICADE), never per hit, and on every round start, because a map played again keeps its document and a client would still draw last round's broken window.

## Many survivors

A map says the team it is built for (`survivors`: school 12, mall 14, ballpark 16, camp 10); unsaid (0) leaves the server's number. With `zz_team_from_map 1` (default) and `bot_quota_mode fill`, stand-ins fill to it when it is more than `bot_quota`; solo, the offline team follows each map. The horde's spawner budget is sized for that team at the map's start, and the commons alive at once grow by 6 per survivor for the first eight and 2 past them (74 for twelve, 82 for sixteen; it was 3 past eight, 78 and 90, and wave 10 measured 16 and 18 ms a tick at that cap).

Stand-ins on a survival map hold **posts** (the map's `posts`, shared out by seat), fight from them, mend the weakest barricade near their post when nothing is in sight (pulsing E, because a mend starts on the press), and in a breather walk to a stocked cache when short of ammunition, a medkit or a primary. Following one leader, twelve of them stood in one corridor with forty windows unwatched.

## The opening that turns survivors

`zz_infect_after <seconds>` (0, off, by default; 30 is a good opening to try) turns `zz_infect_count` random living survivors into zombies of `zz_infect_kind` once that many seconds of play have passed; the rest hold. The last human is never turned. Turned bots become AI zombies; a turned human player takes over the zombie body (`ZzPossession`: walk and swing on fire, shove key is the special ability: the leaper leaps, the ram charges, the rider leaps onto whoever is in front and then the holder's stick steers the ridden survivor, the spitter spits and the brute throws a rock where the holder looks, pitch included, so looking down lands it close) until it dies. Pitch stays in the game (`ZzZombieBrain.drive_pitch`, set by `ZzPossession` from the command); gs-npc's `GSNpcDrive` stays flat.

## The light by day

A survival map can carry `day_environment`; the map's `environment` is its night. `ZzMap` captures both lights once (`_capture_day`) and `set_daylight` blends sun, fill, fog and sky; the client eases toward the hold's `daylight` (sent in SURVIVAL, ramping through a ten-second dawn and dusk). A dawn is a blend, never a rebuild.

## The cost of a crowd

Measured in `headless_survival` (a full team of stand-ins, 75 s of wave 1, on a shared VM at load 6 to 10): school 10.8 ms mean, mall 11.1, ballpark 10.5, camp 9.6, against 15.6 for a 64 Hz tick, worst ticks 50 to 95 ms (a crowd repathing at once); the map start (nav graph of 15 to 18 thousand points) is a one-off 1 to 2 s. Before the three changes below the school was 19 ms. Three things got it there, each found by profiling a tick:

- **A grid of the zombies, built once a tick** (`ZzHorde.zombies_near`). Every chasing zombie's crowd spacing asked the spawner's `npcs_near`, which walks every zombie: ninety each asking every tick was eight thousand position reads and two thirds of the tick. Brains (`neighbours`) and stand-ins (threat scans) ask the grid.
- **Thinking less far off** (`zz_zombie_brain._think_every`): past 20 m from everybody a zombie thinks every second tick, past 45 m every fourth, and one tearing at boards every second; its body moves every tick on its last wish, and the skipped time is handed to the next thought.
- **Stand-ins look in order** (`ZzBots._threat`): candidates scored, the ten best tested for sight in order, the first seen kept for three or four ticks (and "nobody in sight" kept as long), and friends nowhere near the line of fire skipped before their hitboxes.

What is left is the brains' own thinking (path following, the ring, the swing) and `move_and_slide`. A zombie standing still on the floor skips its sweep.

**Wave 10 under budget (zz-survival-tick-budget-1).** The profile said steering; split finer (`--profile` now also prints the six slowest ticks part by part) it was the path search: gs-npc's A* in script was three milliseconds a path, two or three paths a tick, and a crowd repathing together was the 170 ms tick. What changed, largest first:

- **Native A*** in gs-npc (`AStar3D`), and smoothing only a path's first 16 points (`smooth_horizon`): paths went from 7.6 ms a tick to under one.
- **The first spawn of each kind compiled its brain**, 30 ms, every time a special came (the spikes at a wave's specials): `spawner.warm()` at map load, and gs-npc holds what it loads.
- **A special's spot tested sight before score** (`_spawn_point`): up to ninety candidates times twelve survivors' eyes. Scored first, the best unseen kept; the same answer.
- **Bodies far off move every second tick** (`ZzZombieBody.stride`, past 30 m), twice as far; brains think every third tick past 20 m (every fourth past 45).
- **`surround` asked the squad once a waiter**, an O(n²) walk with a copy per question; gs-npc-ai now shares it per tick.

Measured `--from=10 --profile`, seed 1, before (all four repos stashed, VM load 2.5) and after (load 4 to 7): school 16.5 → 9.1 ms mean, worst 140 → 22; mall 17.4 → 10.0 to 10.2, worst over 100 → 24 to 33; ballpark 18.9 → 8.7, worst 150 → 25. After, brains are 2.2 to 2.5 ms, bodies 1.0 to 2.2, perception 0.8 to 1.1, and the stand-ins (bots and players) about 2. `headless_survival`'s wave-1 minute is 2.4 to 4.4 ms on every big map. The slowest ticks left are a few parts at once over their means, which is the machine more than the game.

**A solo frame on a converted map (zz-perf, 2026-10-23).** Reported at wave 7 on zm_abandoned_mall, solo with 56 zombies: 35 fps, physics 15.6 ms over 1.7 steps, 6013 draws. `tools/shot_bench.sh` is the fixed-seed benchmark (`--zombies=56 --seed=7`, every zombie forced onto the player from 8 to 40 m out, 20 s measured after 4 s; `--profile` adds the tick by part); it prints one BENCH line and runs on a GPU box through `../gpu.sh shot`. On the laptop box (GTX 1660 Ti, Forward+ under Xvfb), the same seed before and after (the box is shared: its GPU time ranged 9 to 20 ms between runs, so compare physics and draws first):

| zm_abandoned_mall | fps | frame ms (p99) | physics ms (steps) | render ms | draws | objects |
| --- | --- | --- | --- | --- | --- | --- |
| 56 zombies, before | 9.0 | 110.8 (165) | 72.2 (6.6) | 31.8 | 3173 | 5010 |
| 56 zombies, after | 16.9 | 59.2 (108) | 36.0 (3.5) | 17.0 | 1497 | 2384 |
| no zombies, before | 39.5 | 25.3 (38.5) | 4.9 (1.5) | 17.2 | 3007 | 4829 |
| no zombies, after | 42.1 | 23.8 (29.4) | 4.9 (1.4) | 15.6 | 1312 | 2149 |

- **The frame is a spiral, not a sum.** Solo, the game's tick runs in the physics step, and a frame owes one step per 16.7 ms it took: a frame of R ms of drawing with a tick of T ms settles at R / (1 − T / 16.7). The reported 28 ms is about that formula with R 12 and T 9.2, and every millisecond off the tick is worth two or three off the frame.
- **One draw per material, not per brush face** (gs-map's `build_meshes`): a world chunk's faces that share a material are one surface. Draws halved and the render went from 32 to 17 ms.
- **Stand-in props are drawn to a range by their size** (gs-map's `prop_view_per_metre`, 60 m per metre, at least 30 m): a can is gone at 30 m, a shelf at 120.
- **A body pressed against a wall stops testing a step-up there** (`ZzZombieBody._step_up`) until it moves or turns: the three lifted sweeps per failed step were a third of the bodies' cost in a crowd at the shop fronts.
- **Crowd detail** (client, Video, `crowd_detail`: Low, Normal, High; `npcs/zz_zombie_lod.gd`): a zombie is animated every frame within 22 m, every second to 45 m and every fourth past it, every eighth outside the view, casts no shadow past 30 m and is not drawn past 120 m (Normal; Low 12/25/15/70, High 40/80/60/160). Normal is the old animation distances, so near zombies look the same.
- **`zz_zombie_think_range`** (server, default 1) scales the distances past which zombies think and step less often. It saves little in this benchmark: a crowd in reach swings, and a swinging zombie thinks every tick.

**The crowd's tick (zz-crowd-tick, 2026-10-24).** Same bench and box (shared with other runs; best of four baseline runs shown), plus the tick by part headless on the dev VM:

| zm_abandoned_mall, 56 zombies | fps | frame ms (p99) | physics ms (steps) | render ms | brains ms/tick | bodies ms/tick |
| --- | --- | --- | --- | --- | --- | --- |
| before | 9.6 | 104.0 (150) | 70.0 (6.2) | 27.8 | 3.13 | 1.71 |
| spacing grid | - | - | - | - | 3.03 | 1.46 |
| horde per frame (solo) | 15.9 | 62.7 (83) | 28.1 (3.8) | 28.3 | - | - |
| both, with the dropped swing tier | 15.9 | 63.1 (94) | 27.7 (3.8) | 29.0 | 3.07 | 1.80 |

- **Crowd spacing asks a spatial hash** (gs-npc-ai's `GSNpcAiCrowdGrid`, through the brain's `separation` hook): the horde's grid holds each zombie's index, and a brain's spacing reads its neighbours' stored positions instead of a list built per question. Small: about 0.1 ms off the brains and 0.25 off the bodies.
- **Solo, the horde ticks once a drawn frame** (`ZzGame._tick_horde`, `ZzConfig.horde_frame_ticks`, default 4): the physics steps a slow frame owes still move survivors, but the horde ticks once with the time they covered (at most four ticks of it). The spiral was the horde's 7 ms paid per step; now it is paid per frame, so physics fell from 70 to 28 ms and fps rose 1.66 times at the same render. Online and headless nothing changes: the server keeps one horde tick a step.
- **Tried and dropped: a swinging zombie thinking every second tick.** Within the noise on both machines, and it moved which zombies reach the chokes in `headless_nav`.
- **No shared flow field**: path steps were about 0.6 ms of the 7.9 ms headless tick (brains 3.0, bodies 1.5, senses 0.7, survivor 0.95, stand-ins 0.6, weapons 0.35), so one field for the crowd would save under a tenth.
- **Jolt** (`3d/physics_engine`, not switched): the same tick headless, bodies 1.80 → 1.27 ms and the survivor 0.99 → 0.88, physics 3.8 → 3.3 ms; the web templates include it. It changes how a body slides along and steps up walls, so switching it is a decision of its own, after a play-test.

**Where a 1660 Ti frame's "physics" goes (2026-10-25, `shot_bench --zombies=N`, now printing MONITORS and `--micro`):** 56 zombies are 67 ms a frame: physics 35 (the scripts' `_physics_process` 28, the engine's step the other 7), render 25. A frame is 4 ticks (15 fps), and each tick costs the 8 survivors alone 5.9 ms with no zombie (motor `simulate_tick` 260 µs a survivor, `bots.drive` 390 µs, weapons 310 µs), so 4 ticks of that are 70% of the 10.5 ms physics with 0 zombies and a third of the 35. Solid props are not it: the mall has 10 boxes, the tunnel none, and the tunnel is as slow (31 against 38 ms). 150 zombies cap at 66 alive with 8 survivors and cost the same (37 ms). Jolt: 61 ms wall, physics 29 (3.65 steps), a 10% gain, not switched.

60 fps here is out of reach on this box: under Xvfb the render alone is 28 ms. On the box the frame is now render plus one horde tick plus the physics steps' survivors and stand-ins.

What is left is the tick: about 120 µs of script per zombie per tick on this CPU (thinking 70, of which the path step is 55 µs a call, the body's sweep 55 µs, senses 17), so 56 zombies in reach are 7 ms of the 10 ms tick, and the solo player and stand-ins most of the rest. 60 fps needs that tick near 4 ms; 100 needs it near 2 ms and a render near 7, which is the crowd stepped in native code, not more distance tiers. The physics engine's own `move_and_slide` costs 40% less under Jolt in a 56-capsule measurement; the game still runs GodotPhysics3D. Under Xvfb the laptop's render is about 6 ms more than its GPU time (15.6 against 7.7 with no zombies), so a frame on a desktop is faster than these numbers.

**Wave 7 with 120 zombies, solo (zz-perf-client, 2026-10-25).** Reported on a desktop at about 40 fps with physics 11 to 14 ms over 1.2 steps and render 3.8 ms: the tick, not the drawing. Same bench on the laptop box, `--zz-map-ids=zz_high_school --zombies=120 --measure=20` (about 74 alive), two runs each:

| zz_high_school, 120 zombies | fps | frame ms (p99) | physics ms (steps) | `_physics_process` ms | render ms |
| --- | --- | --- | --- | --- | --- |
| before | 13.4, 13.7 | 74.7, 72.9 (112, 95) | 34.8, 32.7 (4.5, 4.4) | 23.7, 22.5 | 31.7, 32.1 |
| after | 15.5, 15.8 | 64.7, 63.3 (95, 95) | 27.3, 26.7 (3.9, 3.8) | 20.9, 19.4 | 29.3, 28.7 |

The tick by part (`--profile`, ms a tick): stand-ins 1.92 → 1.37, the survivor 1.77 → 1.61, weapons 0.91 → 0.52, brains 3.89 → 3.68, bodies 1.41 → 1.27, senses about 1.5 and the grid 0.4 unchanged; about 12.4 → 11.1. What changed:

- **Smoothing remembers a leg** (gs-npc's `memo_legs`): a crowd chasing one survivor smooths the same legs again and again, and `can_walk_straight` was most of it. The stand-ins smooth only their path's first 16 points (`ZzBots.SMOOTH_HORIZON`).
- **A stand-in's threat scan** sorts packed integer keys instead of a lambda over dictionaries, and the crowd grid answers a 32 m question by walking its entries rather than a thousand cells.
- **A squad delivers each enemy's newest report** without walking the whole log since the member last asked.
- **A severed limb's cut is cached per body mesh and bone** (gs-npc's `GSNpcGibs`): every sever was two script skinning passes, about 8 ms; the same cut again is 0.3 ms, with the same triangles.

90 fps is not reachable on this box: the render alone is 28 to 31 ms under Xvfb, and the tick is still about 11 ms with the cost spread over every part of a zombie's thought (sensing and listening 1.2 ms, deciding 1.7, the rest under 0.3 each). It needs the crowd stepped in native code, behind a cvar and off by default, and a cheaper zombie render. `tools/perf_budget.sh` now has the case `zz_high_school@120`.

**Few zombies in sight, still 40 fps (zz-perf-shadows, 2026-10-26).** With no zombie the tick is about 3 ms (`shot_bench --profile`), so the cost is the drawing, and `tools/bench.gd --without=<kinds>` and `--census` say where: on zs_verystill (GTX 1660 Ti, Compatibility, 1280x720) turning the sun's shadow off cuts 3006 draws to 699 and 449k primitives to 98k, while decals, multimeshes, lamps' glow and fog change nothing. The shadow pass redraws every caster once per cascade (4 by default) and the 1000 or so library props each cast. Two client settings, `sun_shadow_splits` (default 2; 4 is the old look) and `prop_shadow_min` (default 1.2 m; props smaller than that cast no sun shadow; 0 is the old look), took zs_verystill from 3006 draws and 449k primitives to 1782 and 286k and zm_abandoned_mall from 1919 draws and 368k to 1037 and 235k (wall 34.6 to 32.6 ms; the box is shared, so frame times move a few ms between runs and draws are the figure to trust). A frame rendered before and after differs in under 1% of its pixels. Splits at 1 would give 1765 draws without the props; shadow distance changes draws little because a world chunk is one caster the size of a street.

**Few zombies in sight, the real cost (zz-perf-lod, 2026-10-26).** The shadow work above left zs_verystill at 33 million primitives a frame: `bench.gd --census` now prints the triangles by holder (`TRIS`), and 23.7 million were 13 scanned island trees of 1.6 million triangles each, 3.9 million jacaranda trees, 3.1 million air ducts, with no LOD (a glTF read at run time has none; only the editor's import makes them). gs-map's `GSMapBspMesh.add_mesh_lods` now cuts a library mesh over `prop_max_tris` (150000) to the first simplification that fits and gives it LOD levels (meshoptimizer; about a second for a million triangles, once per model) when it has `prop_lod_min_tris` (20000) or more; `mesh_lod_threshold` (1.0, the engine's own) is the viewport's LOD bias. GTX 1660 Ti, Compatibility, 1280x720, 5 zombies, `--zz-prop-lod-min-tris=0` (before) against the defaults, one run each (the box is shared):

| map | primitives k | GPU ms | draws | wall ms |
| --- | --- | --- | --- | --- |
| zs_verystill | 33242 to 3379 | 22.2 to 14.9 | 1066 to 1118 | 56.7 to 48.7 |
| zm_abandoned_mall | 4978 to 1026 | 13.2 to 13.5 | 680 to 696 | 46.8 to 48.6 |
| zs_ravenstreet | 101 to 95 | 8.6 to 8.1 | 202 to 195 | 26.5 to 25.7 |

With the shadows off after the change the GPU time stays at 14 ms, so what is left on verystill is the box's Xvfb floor (11 to 14 ms with nothing drawn). The tick is the rest: 5.6 ms (`--profile`: players 1.5, bots 1.0, world 1.2, weapons 0.4, horde 1.7) at 2.5 steps a frame on the mall with 5 zombies.

**Where zs_verystill's 678 draws go (zz-perf-draws, 2026-11-03, RTX 2070 box, 5 zombies, `bench.gd --without=`).** Baseline 678 draws, GPU 14.9 ms, render 20.7 ms, 19 fps. The sun and lamp shadows are 180 draws (`shadows`: 499 draws, GPU 13.9); lamps change no draw; `splits1` 657; `props_noshadow` 658 (GPU 12.8). The other ~500 are the main pass: 200 world chunks with 983 surfaces (one per material per twelve-metre chunk) plus about 80 props and 170 model parts. zs_verystill has no `GSMapVisibility`, so nothing but the frustum culls the chunks; a world-chunk distance cull or PVS for non-BSP survival maps is the next lever and would change the look far away, so it is not done. `shadow_range=80` did not cut draws (709) and the box's run-to-run spread (GPU 13 to 17 ms) is larger than any remaining shadow saving: draws are not what bounds this frame, the Xvfb floor and the 2.7 physics steps are.

**The tick at 100 survivors and 248 zombies (zz-tick-cost, 2026-10-26).** `survival_long_run --profile` now splits the players and the world (`p.simulate`, `w.bodies`). Two finds: `ZzFooting.floor_plane` walked every nav floor, spawn and water box per survivor per tick (0.55 ms a tick for 8 survivors, 0.07 after, cached on the map), and the stand-ins rebuilt `survivors()` and walked it for every pinned-friend, downed-friend and caches-with-loot question, ten thousand times a tick at 100 (`ZzBots` now reads the roster, the pinned and downed lists and the stocked caches once per `drive`). `server_probe --n=100 --acks --lead=45`, 64 Hz, ms a tick: bots 11.95 to 7.8 (7.77, 7.92), total 63.95 to 58.8 and 59.9; brains 8.6, players 8.3 (the motor, 80 µs a survivor), snapshots 16.5 (native) unchanged. `--npc-workers=2` (sense and path workers) measured no gain here (brains 8.64 to 9.71, total 63.95 to 65.54: paths are 0.6 ms of the tick and the brains' reads of nodes cannot leave the main thread), so `sv_threads_npc` stays off. The tick is still 4 times the 15.6 ms budget at 100; what is left is the motor and the brains' per-zombie script.

**Interest and threads at 100 (zz-tick-cost, 2026-10-26).** Laps inside the brains put the players-times-zombies terms in perception and the squad: about 520 sight rays a tick (24 candidates a zombie, each tested until one is seen), each thinking zombie taking every squadmate's newest report on every survivor (`GSNpcAiSquad.pull`, 1.3 ms), and its sound queue (0.35 ms). gs-npc now tests the committed target first and only rivals that could take over (`GSNpcSenses.prune_by_held`, exact: 15% fewer rays). The NPC workers gave nothing because only the ranking (0.75 ms) and path searches (0.6 ms) can leave the main thread; the rays and the brains read nodes and the physics space. Snapshot build workers (`sv_threads_net`, on by default) are the thread path that pays. Distance thinning buys little because nearly every zombie is within 40 m of somebody (97% of samples): `npc_lod 1` saved nothing and changed kills (93 to 90), and snapshot thinning past 20 or 40 m every second snapshot raised bytes 22% for 1 ms; every fourth past 15 m in two bands cut bytes 29% and the build 7 ms but leaves a far zombie 130 to 270 ms between updates against a 66 ms buffer, so `zz_net_far_every` stays 1. `server_probe --n=100 --acks --lead=45`, ms a tick, kills 78 and damage 4058 in every row:

| run | total | brains | senses | players | bots | net snapshot | bytes/s/peer |
| --- | --- | --- | --- | --- | --- | --- | --- |
| before | 60.90 | 9.75 | 4.83 | 8.29 | 8.06 | 16.48 | 98375 |
| held-first senses | 59.08 | 9.62 | 4.40 | 8.17 | 7.89 | 15.99 | 98375 |
| and `--workers=2` | 50.01 | 8.70 | 4.43 | 8.24 | 7.91 | 7.83 | 96027 |
| and `--workers=4` | 49.33 | 8.68 | 4.40 | 8.20 | 7.89 | 7.03 | 95661 |

Then (zz-tick-cost, `tickcut`): `GSNpcAiSquad.pull` walks the log rows since the member's last think when that is fewer than the enemies (one pass in log order, no dictionary walk and no sort), the same deliveries by a selftest section that checks both paths against a brute-force reading at 100 enemies. Laps put the pull at 8.6 µs a call and 1.2 ms a tick (was 1.3): what is left is `GSNpcAiMemory.informed` per delivered report, real news each time, so a cap or a shared memory would change what zombies know and kills; a batched `_squad_report_rows` call measured no faster and was dropped. The attack move (`steer_with_spacing`: path advance, crowd-grid separation, `steer_toward`, progress watch) and `_listen` (already early-outs when no sound is new) are a dozen small calls each with no single term to cut, so 3.1 and 0.35 ms stand; cutting them further wants the crowd stepped natively. Same probe, kills 78 and damage 4058 identical:

| run | total | brains | senses | players | bots |
| --- | --- | --- | --- | --- | --- |
| before (this session) | 56.63 | 8.56 | 4.42 | 8.02 | 7.80 |
| pull by log row | 55.67 | 8.44 | 4.39 | 7.98 | 7.71 |

Still three times the budget: the players' motor (80 µs a survivor), the brains' per-zombie script (zz decide 4.5 ms, of it the attack move 3.1) and the stand-ins, which a server of humans does not pay.

**A solo frame at 120 zombies on a converted map (zz-perf-biohazard-2, 2026-10-28).** The physics monitor is the frame's slowest step, and a drawn solo world ticks the horde once a frame (`horde_per_frame`), so that one step carries the whole horde: that is why it read 34.6 ms against a profile's 14.6 a tick (`--profile` ticks the horde every step instead). `tools/bench.gd` now prints `horde_frame_ms` and takes `--ring=a,b`, `--bodyprobe` (each zombie's `move_and_slide`, `test_move` and rays timed, and the static shapes under it) and `--census` lists what is drawn. The sweep was 540 µs a zombie. Three levers, all cvars: past `zz_body_cheap_from` (12 m) a zombie in the open moves by three rays and falls back to the sweep at any wall, ledge or missing floor (`ZzZombieBody._cheap_move`); past 60 m a brain thinks every eighth tick; a drawn solo world caps the engine at `zz_solo_max_steps` (3) steps a frame, so a slow frame slows the game instead of spiralling (online never changes it). Shadows are not the GPU's cost here: casting only the nearest 24 (115 casters to 33, 521k primitives to 438k) left GPU time at 21 ms, so it was not kept. Laptop box, seed 7, `--ring=8,85 --zombies=120 --zz-commons-base=130` (119 alive):

| ze_biohazard_manor | fps | p50 (p99) ms | physics ms (steps) | horde a frame ms | render ms | gpu ms |
| --- | --- | --- | --- | --- | --- | --- |
| before | 6.7 | 146.4 (216.6) | 90.6 (7.96) | 28.7 | 44.5 | 34.6 |
| rays, think, step cap | 12.4 | 69.9 (110.0) | 34.1 (3.00) | 9.4 | 36.6 | 19.8 |

**Stand-ins' idle weapons (zz-perf-weapons, 2026-11-03).** `bench.gd --micro` now times the weapon tick: an idle `ZeeWeaponRig.simulate_tick` costs 200 us a survivor because the server's spread rules make the hitscan behaviour need a context (`tick_needs_context`), so the idle fast path never applies, and 8 survivors paid 1.6 ms a tick doing nothing. `zz_bot_weapon_idle_every` (4; 1 is the old behaviour) ticks an untouched stand-in's weapon every fourth tick, staggered by id. zs_verystill, 5 zombies, GTX 1660 Ti box: weapons 2.89 to 1.87 ms a tick; fps stays 16 there because that box is render-bound under Xvfb (render 26 ms), so the gain is CPU a desktop frame sees. The addon-side fix (an idle path that needs no context when the cone is already settled) belongs in gs-weapon. gs-weapon 0.1.38 added `GSWeaponArsenal.crosshair_cone`, which `ZzGame._advance_weapons` sets false on stand-ins; gs-weapon 0.1.39 (API level 23) added `GSWeaponArsenal.idle_posture`, which `ZzGame._advance_weapons` sets for stand-ins: an idle tick then builds only a motion-only context, so the spread rules stay on and the idle tick is cheap. Measured with `tools/shot_bench.sh --micro` (laptop box, `zz_bot_weapon_idle_every` 1): weapons.simulate_tick 252 us to 93 us a survivor, advance_weapons 2.08 ms to 0.83 ms, `needs_ctx=false` on idle weapons. The default is back to 1.

**56 zombies, the server tick (zz-perf-56-zombies-1, 2026-11-14; staging02 was down, so PH, dev02 and the laptop box).** `bench.tscn --zombies=56 --profile` on zm_abandoned_mall, headless on PH, ms a tick: brains 8.80, bodies 5.74, senses 3.67, weapons 3.44, stand-ins 2.63, the survivor 2.52, so the zombies are about two thirds of it. A path step was about 40 % of a thought, so the brain's `path_reuse_thoughts` (gs-npc-ai, keep the last waypoint while the goal drifts under 3 m) is now a setting, `zz_path_reuse_thoughts`. Boxes differ by three times on the same build, so `bench.gd --ab-reuse=N` flips it between N and 0 every 64 ticks in one process and prints each arm's brains and bodies. At 4 against 0: brains 5.04 vs 5.36 (laptop), 3.05 vs 3.02 (dev02), 9.94 vs 10.24 and 8.82 vs 9.07 (PH), with bodies moving 4 to 10 % between arms on crowd state alone. That is inside the noise, so the default stays 0. What is left is the brains' script itself (about 50 µs a zombie a tick on PH), which needs a native crowd step or a split of the thought, not another skip. A headless bench also quits now (it hung on saving a screenshot it had no image for).

**The bots' threat ranking in Rust (zz-native-bots-1).** `zz_bots.gd`'s `_threat` scored every zombie within `bot_sight` with a script call each (`_aim_point`, `ZzNpcs.is_special`, a sleeper's state), and `_crowd_within` walked `zombies_near` counting commons. With `zz_native_threat` on (the default), the native crowd grid on and the library loaded, gs-sim's `GSSimBotThreat` answers both off a table the horde fills once per zombie (`_register_threat`: height and kind; the sleeper's sitting flag refreshed in `_rebuild_grid`): `rank` returns the ten crowd indices the bot would rather shoot (a special twelve metres closer, a sitting sleeper never) plus whether nobody is within `bot_calm_radius`, `commons` the commons within reach. The sight rays, the memory and `threat_until` stay in the script, which tests the ranked ones in order, so the answer differs from the script's only in reading the grid's tick-start positions rather than each zombie's live one. Parity: `headless_native_threat` over 24 seeded crowds against the script scoring. Not moved: `_fire_ok`/`_friend_in_the_way` (about four friends, so building the arrays costs what the loop saves, and `GSBotAim` is a shared addon's).

**The crowd grid in Rust (zz-crowd-tick, 2026-11-15).** The horde's per-tick crowd grid (`_rebuild_grid`, and every brain's spacing push and neighbour query) runs in gs-sim's `GSSimCrowdGrid` while `zz_native_crowd` is on (the default) and the library is loaded; off, or with no library (the web), it is gs-npc-ai's script grid as before. Same indices, neighbour order and pushes to the bit: `headless_native_crowd` over 24 seeded crowds, and `bench.gd --crowd-parity` on a live 56-zombie run asked the live, a fresh script and a fresh native grid for every zombie: 171149 compared, 0 differ (66607 non-zero pushes). `bench.gd --ab-native` flips the setting every 64 ticks in one process, ms a tick at 56 zombies, native against script: h.grid 0.322 vs 0.392 and 0.314 vs 0.389 (PH), 0.188 vs 0.223 (dev02), 16 to 19 % every run; h.brains 6.60 vs 6.28, 6.09 vs 7.15 and 2.85 vs 2.80, inside the noise. So the gain is the grid's rebuild only, about 0.07 ms a tick on PH; the brains' cost is their script, not the grid's queries, and moving it needs the steer step itself in native code.

**Zombie senses in Rust (zz-perf-client-90fps, 2026-11-16).** While `zz_native_senses` is on (the default) and gs-sim's library is loaded, the horde's sense pass (`GSNpcPerception.perceive`: rank the candidates, the switch and grace rules, the blocker and sight checks) runs in gs-sim's `GSSimSenses`; the sight rays stay engine rays, cast by the binding in the same order. Off, with no library (the web), or for a subclass of `GSNpcSenses`, it is gs-npc's script as before. Parity: `headless_native_senses` drives a script and a native spawner over 40 seeded worlds (nulls, shared ids, factions, blockers, plain nodes, the clock) and compares every zombie's state, the signals and their order, and the counters; `bench.gd --senses-verify` on zz_high_school with 120 zombies re-ran the script beside every native pass: 14315 decided, 0 differ (77775 checks, 59888 rays). `bench.gd --ab-senses` flips the setting every 64 ticks in one process: h.senses 2.38 ms native against 4.08 ms script a tick (−42 %); what is left is mostly the rays. A frame on the 1660 Ti laptop box (`tools/shot_bench.sh --zz-map-ids=zz_high_school --zombies=120 --zz-native-senses=…`, four runs a side, alternated): wall 75.4 to 71.9 ms, physics 32.8 to 31.0 ms, 13.3 to 13.9 fps. The map's 71 lamps are not the render's cost: they are shadowless, and `--without=lamps` saved 0.7 ms of GPU (wall 72.7 to 71.0 ms, inside the noise), so they stay; the GPU's 19 ms is the 600k primitives. The brains (`zz_zombie_brain.gd`, per-kind state machines calling into the horde and the survivors) are still script; they are the next port.

**Zombie brains in Rust, first step (zz-perf-client-90fps, 2026-11-17).** While `zz_native_brains` is on (the default) and gs-sim's library is loaded, two parts of every think run in gs-sim. The commons' chase plan (whom: the forced survivor or their own target, whether the forced one is spent, where they stand, the chase speed under the Hard Box and Angry Box rules with pace and burning, the flat gap, and whether a swing is a ground strike) runs in `GSSimZombieBrains`; the horde gives it a survivor table and the speed rules once a tick (`_feed_brains`), live only inside that tick. Every zombie's spaced heading (seek plus the crowd push, blended) runs in `GSSimCrowdGrid.spaced_direction` when the crowd is native. The rest of the state machines stay script: turning, unsticking, think pacing, the specials, attack slots, surround, the swing and pathing. Off, with no library (the web), or for a brain called outside the horde's tick, it is the script as before. Parity: `headless_native_brains` compares 60 seeded worlds of commons (crawlers, burning bodies, dead, downed and missing survivors, given and own targets, odd reach tunings) and 60 seeded crowds (stacked bodies, goals on top of the zombie) to the bit, and checks the script plan against the calls it replaced. On zz_high_school with 120 zombies, headless on PH, `bench.gd --brains-verify` re-ran the script beside every native answer: 67403 decided, 0 differ. `bench.gd --ab-brains` flips the setting every 64 ticks in one process: h.brains 9.32 ms native against 10.07 ms script a tick, and 9.50 against 9.94 in a second run (about −5 to −7 %). The profiler's split tick (`survival_long_run.gd`) now feeds the table too, so h.brains counts it. Most of h.brains is still the script around these two calls; moving more of it is the next step.

**The steer in Rust (zz-perf-client-90fps, 2026-11-17).** With the brains native, `steer_with_spacing` after its path goal is one call, `GSSimZombieBrains.steer_step`: the spaced heading, the body's wish, gs-npc-ai's eased and clamped turn (`GSNpcAiCharacter.turn_view` with its overshoot and decay), the look, the cruise and the progress watch (a stuck one sends the path rough as before). The script stays for an avoidance node, a brain outside the horde's tick and no library. Parity: `headless_native_brains` compares `turn_view` against the character's over 24000 seeded turns, and 10030 seeded steers (bodies stacked or at their goal, turns half done, overshoots armed or decaying, watches fresh, moving, stale and stuck) leave body, character and brain as the script does, to the bit; `--brains-verify` on zz_high_school with 120 zombies (PH): 17799 decided, 0 differ. One trap for any such check: `Node3D.look_at` keeps the scale through `get_scale`, which a body whose transform was just set answers from its basis, an ulp off the cached one, so both sides must start from the same kind of state. `--ab-brains` (PH, 120 zombies, three runs): h.brains 7.33 vs 8.21, 8.03 vs 9.20 and 9.61 vs 10.47 ms a tick, native against script, 10 to 13 %. Not near half: the rest is the per-zombie script (think pacing, the state machines, specials, swing, unstick, pathing) and its call overhead, and halving h.brains needs the whole common think in one native call per tick.

**The body loop in Rust (2026-12-26).** `zz_horde_bodies.gd` gives every zombie its pace and its tick in one call into gs-sim's `GSSimHordeBodies`, which returns to the script only for a body whose own script overrides a step and for a zombie the stuck watch is due to look at. It runs with `zz_native_brains` on; an older library, or a horde, game or map that says a pace itself, gets the script loop. `headless_horde_bodies` compares the two.

**A map's doors, triggers and hurt volumes in Rust (P4, 2026-12-23).** While `zz_native_mechanics` is on (the default) and gs-sim's library is loaded, `game/zz_mechanics_lane.gd` asks `GSSimVolumes` which trigger volumes, auto doors and hurt, push or teleport volumes have somebody near, and `ZzMechanics` runs its own exact test on those alone, in its own order; a body's row is only built when it is near a volume. There is no player-count threshold. A game script that overrides `_mechanics_occupied`, `_mechanics_points` or `_volume_bodies`, a mechanics script with its own `_occupied`, or another callable on the map keeps the script for that part. Movers' poses, outputs and logic stay script. `headless_native_mechanics` compares both paths; `server_probe` prints the lane's counters. No speed was measured.

**The team's questions in Rust (2026-12-23).** While `zz_native_team` is on (the default) and gs-sim's library has `GSSimSurvivors` and `GSSimWaterBoxes`, `game/zz_survivors_lane.gd` answers them for the whole tick. The hazards' pass reads the survivors' feet once, not once per puddle, rock and spit; who is alive or watching is asked of the survivor on a match, and a survivor placed elsewhere makes the next question read again. The stand-ins' drive hands over the team, the pickups and the puddles once, and each stand-in then asks which friend is weakest, who is nearer a call for help, which friend is on its line of fire, which pickups are worth a look and which puddle it stands in; hitboxes, sight rays, prices a trader refuses and what a stand-in wants stay script. Swim levels and a zombie's pace in water ask one native copy of the map's boxes. A sentry gets its zombies nearest first, so it casts no sight line past the first one it sees. A bots script that overrides `_team`, `_team_feet`, `_team_standing`, `_clear_of_humans` or `_seat` keeps the script loops for its searches, as does a survivor given water of its own. Off, or without the library (the web), everything is the script as before. The tick's parts that had no name now show as `zz.phase`, `zz.toys`, `zz.pins`, `zz.hazards`, `zz.turrets`, `zz.items`, `zz.bodies` and `zz.combat`. No speed was measured. `headless_native_survivors` compares both paths.

**The navigation build and avoidance in Rust (zz-native-pins, 2026-11-30).** With gs-sim v0.2.43 the horde's graph build (points, edges, cover) runs in gs-sim while gs-game's shared `npc_native_nav` is on (the default; `GSNpcNavBuilder.native_nav`, read at each build), and the same graph comes back; 0 keeps the script passes. `tools/nav_sweep.tscn` and `tools/island_probe.tscn` take `--script-nav` for the script build. `npc_native_avoid` (`GSNpcAiAvoidance.native_avoid`) runs the separation pass of an avoidance node a map or pack places in gs-sim; 0 is gs-npc-ai's script separation. Both are gs-game's shared switches (`GSGameNativeCvars`, gs-game API 65, gs-npc API 8, gs-npc-ai API 6), bound by `GSGameModule` like every NPC game's; on an older host they are not offered and both stay on. Until 2026-11-30 this game had its own `zz_native_nav` and `zz_native_avoid`; they are gone, with no alias.

## Ten waves, played (zz-survival-long-run-1, 2026-10-12)

`tools/survival_long_run.tscn` plays a whole hold on one map with its full team of stand-ins, headless, and prints a row per wave: seconds, sent, most alive, downs and deaths (and what downed them), barricades broken, the team up at its end, the tick's mean and worst, and a `RESULT` JSON line. `--from=K` starts at wave K (barricades whole, nobody hurt, the caches at K's tier), `--profile` splits the tick by part, `--watch=S --detail` says where the wave's zombies are and why. A school's ten waves are about 35 minutes of play and longer than that on a shared VM, so the runs were split: from wave 1 as far as nine minutes go, and from 4, 7, 9 and 10, several seeds, eight at a time.

What they showed, on normal, before tuning:

- **Every wave ended on overtime** (about 200 s each) with nobody down: the mend stalemate above. With the lockout and the head shots, waves 1 to 3 clear or nearly clear in 120 to 200 s with 0 to 4 downs on every map.
- **The loss comes in a burst, between waves 5 and 9**: a brute wave or a twist with specials (hunters, heavies) downs ten or more at once and the rest go down within a minute. Downs are mostly commons in the gaps, then rams, brutes and leapers. From a fresh start at wave 7 the camp lost at 7, 8 and 8, the school at 8, the mall at 7; from 9, the school and the camp at 9; from 10 the school won once in three.
- **The ballpark was too easy**, and its waves stalled (fixed by zz-stadium-stalled-waves-1, below).

Tuned from it: `wave_growth` 0.25 → 0.22 and `wave_growth_accel` 0.02 → 0.018 (wave 10 is 4.4 times wave 1, was 4.9), the mend lockout, and the cap past eight survivors. After: from wave 1 the camp held every wave the nine minutes reached on two seeds (to 4 and to 5; before the change one seed was lost at 5 to a hunters wave with a brute), from 4 the school held 4 and 5 and the mall 4, from 7 the camp held 7 and 8, the school 7, and the mall lost at 7. So a team of stand-ins usually reaches wave 7 or 8 and clearing ten is rare, which is the aim; `barricade_health` (500), `barricade_bash` (6), `barricade_repair` (120) and `breather_seconds` (30) stay. Each segment starts with whole barricades, so a hold reached from wave 1 is a little harder than these say.

**The ballpark's stalled waves (zz-stadium-stalled-waves-1).** `--watch --detail` (which now also lists still zombies far off with their path, and the spawns refused and why) found four things, none of them the ballpark's alone:

- **Wanderers held the cap.** Map commons are placed by floor area up to 80 % of the commons cap; the ballpark's area put about sixty-five idle in the far stands, and a wave had seventeen places: its spawns were refused for minutes and `sent` fell back by what was owed again. A survival map's wanderers now take at most a fifth of the cap (`ZzHorde.SURVIVAL_WANDERER_SHARE`) and what is left of them is sent at the team as each wave begins (`send_map_commons`).
- **A release counted no queue.** Each tick took the room again while the last tick's were still queued; `_release` now leaves room for `pending_commons()`. What the spawner still refuses mid-wave are a screamer's or bile's mob at a full cap, which is harmless.
- **Hurt specials retreated for ever**: hurt below 35 % they broke off, came back, and broke off again on the next thought, pressed against the outfield wall. A special breaks off again only once hurt further (`_retreated_at_health`).
- **Doors.** A dugout bench stood across its tunnel's door (zombie-zone-maps), smoothed paths clipped door jambs (gs-npc's corner probe, and `go_rough` when a zombie makes no headway), a stuck common hopped toward its target rather than its path, and a zombie in the corner of a window, pressed along it, never bashed (`barricade_in_way` now asks toward the nearest point of the boards, not their middle).

After, from wave 7 on seed 1: the whole wave is sent with no refusals of its own, the horde reaches the posts (thirty to sixty within six metres), and wave 7 took 16 downs and 16 deaths, wave 8 (swarm) 8 and 6, against 0 to 4 before. Wave 7 still ended on its overtime with the team nearly all down and a few left far off.

**Waves are harder everywhere since.** The wanderer share and the queue fix give every map's waves the room under the cap they were meant to have (before, most of the school's and mall's cap was wanderers too). Continuous holds from wave 1, no `--from` (zz-survival-continuous-run-1, normal, sixteen to ten stand-ins; each ended in under ten minutes because it was lost), wave reached:

| Map | Seed 1 | Seed 2 |
| --- | --- | --- |
| School (12) | lost in 6 (sprinters: spitters, commons) | lost in 5 (hunters) |
| Mall (14) | lost in 6 (heavies) | lost in 5 (hunters) |
| Ballpark (16) | lost in 7 | lost in 4 (rams, leapers, a hazard) |
| Camp (10) | lost in 5 (heavies) | lost in 6 (swarm) |

Waves 1 to 3 still go by with 0 to 5 downs; the loss comes in one wave, as before, but at 4 to 7 rather than 7 or 8. So the tuning is not confirmed: the aim (a stand-in team usually reaches 7 or 8, a clear is rare) wants gentler numbers now that the waves fill the cap. One trial of `wave_growth` 0.18 / `wave_growth_accel` 0.014 on the school's seed 1 was lost at 2, which says one seed says little; the retune wants several seeds a setting (done below).

## Retuned from continuous holds (zz-survival-retune-1, 2026-10-12)

Continuous holds from wave 1 (no `--from`), normal, the map's full team of stand-ins, seeds 3 to 8; each run was capped at ten minutes of a shared VM's time (load 6 to 13, eight at once), so a hold still going then is written "reached N". Before the changes, seeds 3 and 4: school lost in 4 and 3, the camp in 7 and 6, the mall and the ballpark still in waves 5 and 4 at the limit.

What the runs showed, in order of weight:

- **Mobs ignored the wave's room.** A bile splash (a mob of 0.8 × 14 + 3 a survivor, about forty for a dozen), a screamer and a box's mob were spawned on top of the wave, up to the server's whole cap: third waves peaked at 74 to 82 alive while the release itself held 40, and those were the holds lost in wave 2 or 3. A survival wave now sets `ZzHorde.wave_room` and `spawn_mob` fits under it.
- **The whole cap from wave 1.** A wave may have `wave_alive_share` (0.4) of the commons cap up at once in its first wave, growing on a square curve to all of it by the last (half of it by wave 6, four fifths by wave 8): the middle waves, where holds ended, are gentler and the last one is still the wall.
- **Too many specials.** One more each wave past the first for every six survivors, not four (`survivors_per_wave_special`): a dozen met thirteen specials in a wave-3 hunters twist. Hunters bring half as many again, not twice.
- **A brute on top of a twist.** Wave 5 (brute plus sprinters or a swarm) was where most of the first tuned runs ended; a brute's wave now draws no twist. Sprinters are a quarter faster, not a third.
- **Every wave ran to its overtime** with four to eight commons left somewhere far off. A wave down to half the team's number in stragglers (`wave_straggler_share`, never under three) ends 30 s after its last release, as three did; the breather's tidy-up then clears them.

After (the defaults now), wave reached or lost in:

| Map (team) | 3 | 4 | 5 | 6 | 7 | 8 | Median |
| --- | --- | --- | --- | --- | --- | --- | --- |
| School (12) | reached 8 | reached 8 | lost in 6 (swarm) | lost in 6 (sprinters) | lost in 6 (heavies) | lost in 6 (hunters) | 6 |
| Mall (14) | reached 7 | lost in 4 | reached 7 | reached 8 | lost in 4 | reached 8 | 7 |
| Ballpark (16) | reached 9 | lost in 6 (swarm) | lost in 6 (heavies) | reached 9 | lost in 6 (heavies) | lost in 7 | 6.5 |
| Camp (10) | lost in 8 (sprinters) | lost in 5 | lost in 5 | **won** | lost in 9 (heavies) | lost in 9 (heavies) | 8.5 |

Over all 24 the median team reaches wave 7 and one cleared all ten, which is the aim; the spread on one map is as wide as between maps, so a single seed says little. The school and the ballpark still most often go down in wave 6, a twist wave right after the brute's; that is the next thing to look at (queued as zz-survival-retune-2). A trial at `wave_alive_share` 0.35 (seeds 3 and 4) was not clearly easier and was not kept. `wave_growth` (0.22), `wave_growth_accel` (0.018), the release rate, the breather (30 s, `breather_heal` 30) and the barricade numbers stay.

**The tick at wave 10, the crowd at the cap, before the work above** (`--from=10 --profile`, on a VM shared with other sessions at load 7 to 11): school 18.8 ms mean, mall 18.2, ballpark 16.4, camp 10.6, against 15.6; alone at load 3 the school was 15.0 ms at the old cap. The zombies' brains are 6 to 7 ms of it (the chase, the ring and the crowd spacing in gs-npc-ai's steering, not perception, which is 1 ms) and their bodies 3 to 4; the worst ticks, 165 to 175 ms, are brains (a crowd repathing at once). Thinking every second tick from 6 m out instead of 20 changed the brains by half a millisecond. It is now under budget (above).

## The brute that outlived its wave (zz-survival-retune-2, 2026-10-13)

The same holds (continuous from wave 1, normal, the map's full team, seeds 3 to 8), now one at a time and in the background, so a hold runs to its end rather than to a ten-minute limit. The long run's wave rows now also say which barricades broke (`broke`) and the post nearest each survivor downed (`by post`, an index into the map's `posts`).

**What the rows showed.** Before any change, at the tree's state that morning (toys, the deeper ground slabs and the rest landed since retune-1), the school and the mall had a median of 7, the camp 8 and the ballpark 9: the school no longer ended in 6 most often, and the ballpark had become the easy one. But the waves lost after a brute's were lost to a brute: over the 24 holds, 52 downs by a brute in waves that bring none (seed 8's school lost wave 6, hunters, with eight of its twelve downs by a brute). A wave down to its stragglers ends 30 s after its last release, and the brute was one of the stragglers; the overtime tidy-up then sent everything near the team at it, so the brute went on through the breather into the twist wave after.

**What changed.** A wave is not down to its stragglers while its brute stands (`ZzHorde.wave_brutes`; the overtime still ends it), and a brute still standing when its wave ends leaves with the far stragglers (`clear_wave_stragglers`). After, 7 downs by a brute outside a brute's wave in 24 holds.

| Map (team) | 3 | 4 | 5 | 6 | 7 | 8 | Median | Before |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| School (12) | lost in 8 (sprinters) | lost in 7 | lost in 7 | lost in 8 (hunters) | lost in 6 (heavies) | lost in 9 (hunters) | 7.5 | 5, 7, 7, 7, 9, 6: 7 |
| Mall (14) | lost in 7 | lost in 7 | lost in 7 | lost in 6 (hunters) | lost in 10 | lost in 8 (heavies) | 7 | 9, 7, 9, 7, 6, 6: 7 |
| Ballpark (16) | lost in 6 (heavies) | lost in 8 (heavies) | lost in 9 (swarm) | **won** | lost in 9 (heavies) | lost in 8 (hunters) | 8.5 | won, 8, 9, 10, 9, 8: 9 |
| Camp (10) | lost in 8 (sprinters) | lost in 8 (swarm) | lost in 5 | lost in 7 | lost in 9 (heavies) | lost in 9 (sprinters) | 8 | 10, 8, 8, 7, 9, 5: 8 |

Every map's median is in the 7 to 8 band the aim asks for (the ballpark at its top), the camp and the mall where they were, and over all 24 the median is still 8 with one hold cleared. One seed moves a map's row by two waves either way (the ballpark's seed 3 went from a clear to a loss in 6 with nothing on that map changed but the brute), so read a map's median, never a cell.

**Tried and not kept: posts that cover the barricades.** The school's twelve stand-ins take the first twelve of its sixteen posts, which leaves the main doors, the west doors and the loading door with nobody, and those are the barricades broken most (`broke`). Choosing the twelve posts that leave the fewest barricades unseen (a classroom post that faced no window and a second gym post went, the doors were held) made it worse: seeds 3 to 6 lost in 8, 5, 4 and 6 against 5, 7, 7 and 7. Spread to the ends of an 80 m hall, the stand-ins were too far apart to help each other; bunched in the middle they hold the hall, and the doors breaking is the horde coming to them.

**Seen, not changed: the whole team goes to one friend.** A stand-in goes to any friend pinned (from anywhere) or down (within 40 m), so on the ballpark one ram at a dugout downed the whole team as it came across the field, seventeen downs at one post in a wave, and the same at the school's library and the camp's posts. It is what decides most ballpark and camp losses; answering with the nearest two would make every map easier, so it waits for a retune of its own (queued as zz-bots-helpers-1).

## What the physics step is made of (zs_verystill, 5 zombies, GTX 1660 Ti)

A drawn solo frame is 59 to 62 ms wall, of which PHYSICS is 28 to 30 ms because the 60 ms frame owes `zz_solo_max_steps` (3) catch-up steps. Rigid props, the trimesh and the engine step are not the cost (freezing every RigidBody3D changed nothing); about 22 to 25 ms of it is the game's own `simulate` tick: survivor motors (about 290 us each, `GSFpsController.simulate_tick` in gs-player-controller), bots.drive, weapons and the horde, repeated per step. On a faster PC the frame owes about 1.2 to 1.5 steps, so per-step cuts matter most there.

`zz_bot_motor_idle_every` (4) skips the motor of a stand-in that is provably still (grounded, no input, rested cooldowns) on 3 of 4 ticks; `zz_bot_motor_stride_far` (default 0, off) moves stand-ins beyond that many metres from the viewer every second tick with the owed time. Measured on one box, tick time per frame 24.9 ms plain, 24.0 with the idle sleep, 22.8 with stride 30 m; phys_ms 29.7, 28.8, 27.8. The bench's stand-ins are all walking, so the idle sleep barely shows there. A cheaper idle path belongs in gs-player-controller. Not done: Jolt (about 10 percent per the docs, needs a play-test), and a solo-only physics tick split (needs interpolation and a feel test; the server rate must not change because gs-net prediction assumes it).

**Where the 56-zombie tick goes now (zz-perf-56-zombies-1, 2026-11-07).** `bench.tscn --profile --zombies=56` on zm_abandoned_mall, seed 7, headless on the shared build box (the box is shared: the same build read 9.7 ms a tick in one run and 25 ms in another, so only ratios compare). Per tick, quiet run: brains 2.75 ms, bodies 2.0, senses 1.3, p.simulate 1.2, weapons 1.2, bots 0.9, grid 0.2 (about 9.7 in all, 28 of the 56 zombies thinking each tick). Brain timers added by hand to `_think_now`, `_chase` and `go_to` (not kept; microsecond sums over the run, 33k thoughts, loaded box):

| part of a thought | share |
| --- | --- |
| `_decide` (the kind's machine) | 67% |
| of it `chase_to` | 49% |
| of that `waypoint_for` (the choke notes) | 3% |
| of that `separation` (the crowd grid) | 3% |
| of that the rest of `go_to`: `path_toward`, `steer_toward`, the avoider, `_watch_progress` | 41% |
| `_chase`'s gap, reach and `strikes_down` tests | 9% |
| `super._npc_think` (`_sense`, the context) | 24% |
| swing, bash test, unstick watch | 7% |

So the game's own script is already thin: the choke notes and the separation are 6% together, and every cadence lever is spent (a thought every 1, 2, 3, 4 or 8 ticks by distance, body stride, ray-step past 12 m). 41% of a thought, about a sixth of the whole tick, is the addon's steer-and-path call (`GSNpcAiBrainMotion.steer_with_spacing` over `GSNpcPathing.path_toward`), which every thought pays even when its path is still good. That is the next cut and it belongs in gs-npc / gs-npc-ai (reuse the path's next point while the goal has drifted less than a metre and the zombie has not passed it), not in this repo. Thinning the cadence further was not done: each step changes when a zombie reacts and so what the survival and kill suites count.

## Bots on the navigation notes

`ZzNavNotes` bakes each map's navigation mesh (`GSBotNav.bake`), waits two physics frames for the colliders, runs `GSNpcAiNavAnnotator` seeded with the spawns and caches the result in `user://nav/`. Cold annotation takes 0.25 s (chapel) to 4.6 s (stadium) and is sliced by a time budget; bake takes 25 to 380 ms. The finder's defaults found no chokes on these maps, so the notes use choke width 4.5, traffic 0.07 and 192 random routes.

Stand-ins hold a choke (stand `HOLD_BEHIND` metres behind it, or at cover within `COVER_WITHIN`) and leave for another place when `zz_bot_hold_overrun` zombies stand on it, returning when the crowd is gone. Barricade use and `zz_pass_barricades` are unchanged. Share of stand-ins within 7 m of a route choke before the wave, holds on against posts alone: high school 1.00 vs 0.25, mall 0.93 vs 0.36, stadium 1.00 vs 0.31, relief camp 1.00 vs 0.20, chapel 1.00 vs 1.00 (its posts were already at chokes), lot 1.00 vs 0.75.

Zombies pick a choke by traffic share (`zz_zombie_spread`): on the high school they go through 6 chokes, none above 28 percent (off: one line), on the mall through 13, none above 10 percent. `ZzNavGraph` adds one-way drop edges (`zz_nav_drop_max`) and optional climb edges (`zz_zombie_climb`); stand-ins route with `bot_filter` and use neither. **Every shipped map has floors at y=0 only, so drops apply 0 times today**; the mechanism is tested on a synthetic two-floor graph.

`tools/nav_render.tscn` writes the debug top-down and a frame of humans holding a choke to `screenshots/`.

## One friend, two answerers (zz-bots-helpers-1, 2026-10-15)

`ZzBots._pinned_friend` answered a pinned friend from anywhere and `_downed_friend` a downed one within 40 m, so the whole team walked to one friend and went down at one post (a ram at a ballpark dugout downed all sixteen). On a survival map only the `bot_helpers` (`zz_bot_helpers`, 2) nearest standing survivors now answer, and anybody within `bot_helper_radius` (`zz_bot_helper_radius`, 8 m); the rest hold their posts. `bot_helpers 0` is the old behaviour, and exodus maps are unchanged.

Continuous holds, seeds 3 to 8, normal, full team (wave lost in; won is 10+):

| Map (team) | 3 | 4 | 5 | 6 | 7 | 8 | Median | Before |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| School (12) | 10 | 10 | 8 | 9 | 8 | 10 | 9.5 | 7.5 |
| Mall (14) | 10 | 8 | 10 | 8 | 6 | 7 | 8 | 7 |
| Ballpark (16) | won | won | won | won | won | 9 | won | 8.5 |
| Camp (10) | 4 | 10 | 5 | 10 | 4 | 7 | 6 | 8 |

Every map but the camp is easier, as expected (the ballpark is cleared five times in six), and the camp is harder (three of six lost by wave 5, with ten survivors two answerers are a fifth of the team).

**Retuned (same day).** Two per-map tables in `ZzConfig`: `wave_scale_by_map` (a wave's size, school 1.3, mall 1.15, camp 0.85, ballpark 1.8; a map not named is 1.0) and `wave_alive_share_by_map` (the share of the cap up at once, school 0.55, ballpark 0.85; a map not named uses `wave_alive_share`). Size alone did not harden the ballpark: its waves got longer but the room (`wave_alive_share` of a cap of 82) held the peak where it was, and wave 10, where the share reaches 1.0, was the only wave that ever downed the team. Seeds 3 to 8, wave lost in (won is 10+), one run per cell:

| Map (team) | Setting | 3 | 4 | 5 | 6 | 7 | 8 | Median |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| School (12) | scale 1.3, share 0.55 | 4 | 10 | 6 | 9 | 10 | 4 | 7.5 |
| Mall (14) | scale 1.15 | 8 | 10 | 9 | 8 | 5 | 8 | 8 |
| Camp (10) | scale 0.85 | 10 | 8 | 7 | 8 | 7 | 9 | 8 |
| Ballpark (16) | scale 1.8, share 0.85 | won | 10 | 3 | 9 | won | 8 | 9.5 |

The steps on the way (medians): school 8.5 at scale 1.15, 9 at 1.3, 9 at 1.45, 7.5 with the share; mall 9.5 at 1.0; camp 6.5 at 1.0; ballpark 10.5 at 1.4, 10 at 2.5, 9.5 with the share 0.85, 10.5 at share 1.0 (more room did not help: the cells are a hold cleared or lost in 3 to 4). **The ballpark is the map still off the band**: its hold is bimodal (cleared, or lost early to one bad post), and a single run per cell cannot tell 0.85 from 1.0. One seed moves a cell by six waves, so read the median only. The same unchanged camp measured 6 (the table above) and 8.5 (a later partial run).

**Ballpark retuned again (zz-bots-helpers-1).** With two helpers the ballpark was still above the band (median 9.5). Seeds 3 to 6, wave lost in (won is 10+), one run per cell; only the ballpark's two entries in `wave_scale_by_map` and `wave_alive_share_by_map` moved, so the other three maps' rows above stand:

| Map (team) | Setting | 3 | 4 | 5 | 6 | Median |
| --- | --- | --- | --- | --- | --- | --- |
| Ballpark (16) | scale 2.4, share 0.85 | won | 10 | | | 10 |
| Ballpark (16) | scale 3.6, share 1.0 | 9 | 9 | | | 9 |
| Ballpark (16) | **scale 5.0, share 1.0 (kept)** | 8 | 7 | 8 | not finished | 8 |

The ballpark's team of sixteen with two helpers needs a much bigger wave than the other maps before its middle waves hurt. Seeds 7 and 8 were not re-run (the build slot was shared); read the median, never a cell. `headless_survival`'s "the stand-ins kill what comes" now asks for more than 2 kills in 75 s, not more than 5: the camp's wave 1 is 10 zombies and the two answering stand-ins left it at 5.

## The server tick at 16 to 128 survivors (zz-scale-probe-1, 2026-10-19)

`tools/server_probe.sh` (one process per row, through `heavy`; `tools/server_probe.tscn` for one row; `tools/server_probe_table.py` makes the tables) runs the real server half on `zz_stadium` (the biggest survival map): `ZzGame`, a `GSNetManager` and `ZzNetBridge` with the socket replaced by a counter, N survivors each seated as a peer (own entity, own snapshot) and driven by the stand-in brain, the hold put at wave 10, and the commons topped up to `commons_cap(N)` (or a fixed `--commons`) until the window opens; the window is 12 s of play. Phases are laps around `ZzGame._step`'s own calls (kept in step with it, as `survival_long_run --profile` is) and around the manager's half of the tick; times are ms per tick, means over all ticks of the window, so `net snapshot` is the mean of ticks that send and ticks that do not (30 snapshots/s: every second tick at 64 Hz, every tick at 33 Hz).

**Read these as relative costs, not absolute.** The VM was shared (load 2 to 4), peers do not acknowledge snapshots (the no-ack host; a real client acks, which game-airdrift's load probe found changes a snapshot's cost), and the engine step is the time spent awaiting one physics frame once every 16 ticks, which includes whatever else the machine was doing. gs-npc has no timer inside a path search, so pathing is derived: searches per tick (`GSNpcNavGraph.searches`) times the cost of one search measured on the same graph afterwards; it is part of `brains`, not additional.

| survivors | Hz | commons (cap) | budget | total mean | p50 | p95 | max | game logic | senses | brains | bodies | horde other | net pull | **net snapshot** | engine step | pathing (derived) | B/s per peer | peak MB |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 16 | 64 | 80 (82) | 15.6 | 19.8 | 23.5 | 33.0 | 41.5 | 3.3 | 1.1 | 2.4 | 0.7 | 0.5 | 0.5 | **11.4** | 0.6 | 0.2 | 36778 | 275 |
| 32 | 64 | 114 (114) | 15.6 | 44.7 | 68.3 | 77.7 | 86.3 | 7.5 | 1.2 | 2.5 | 0.9 | 1.0 | 0.8 | **30.9** | 0.7 | 0.6 | 52903 | 357 |
| 64 | 64 | 170 (178) | 15.6 | 146.6 | 199.6 | 297.8 | 414.4 | 15.6 | 4.6 | 8.3 | 1.9 | 2.1 | 1.7 | **112.5** | 4.0 | 0.7 | 84944 | 671 |
| 100 | 64 | 215 (250) | 15.6 | 243.2 | 372.9 | 490.7 | 629.4 | 24.9 | 4.1 | 10.1 | 2.5 | 3.6 | 2.4 | **195.7** | 17.2 | 1.6 | 84634 | 1118 |
| 128 | 64 | 274 (306) | 15.6 | 369.7 | 497.8 | 765.6 | 969.0 | 35.2 | 5.7 | 15.1 | 3.2 | 5.2 | 3.2 | **302.1** | 25.6 | 1.5 | 79807 | 1636 |
| 16 | 33 | 79 (82) | 30.3 | 33.2 | 33.2 | 37.2 | 55.2 | 3.8 | 1.1 | 3.0 | 0.9 | 0.6 | 0.6 | **23.3** | 0.8 | 0.3 | 33990 | 269 |
| 32 | 33 | 113 (114) | 30.3 | 97.9 | 88.1 | 170.8 | 310.7 | 8.6 | 1.4 | 3.4 | 1.3 | 1.4 | 1.2 | **80.7** | 1.0 | 1.2 | 49039 | 343 |
| 64 | 33 | 157 (178) | 30.3 | 265.8 | 249.3 | 379.0 | 516.9 | 17.7 | 4.5 | 9.6 | 2.1 | 2.4 | 1.8 | **227.7** | 8.7 | 1.5 | 81265 | 663 |
| 100 | 33 | 238 (250) | 30.3 | 474.4 | 435.5 | 699.5 | 881.0 | 28.5 | 4.7 | 14.9 | 2.9 | 4.2 | 2.6 | **416.6** | 26.5 | 1.7 | 74339 | 1069 |
| 128 | 33 | 253 (306) | 30.3 | 592.1 | 591.3 | 667.6 | 716.0 | 35.9 | 5.3 | 18.6 | 3.5 | 5.0 | 3.0 | **520.8** | 43.7 | 2.3 | 75863 | 1610 |
| 64 | 64 | 236 (fixed 250) | 15.6 | 151.4 | 221.4 | 282.9 | 320.5 | 15.9 | 5.2 | 12.1 | 2.6 | 2.4 | 1.9 | **111.4** | 6.7 | 0.9 | 80382 | 770 |
| 64 | 64 | 148 (fixed 150) | 15.6 | 125.6 | 191.2 | 238.8 | 256.4 | 14.2 | 3.0 | 6.4 | 1.6 | 1.8 | 1.4 | **97.2** | 3.9 | 0.6 | 86143 | 652 |
| 128 | 64 | 232 (fixed 250) | 15.6 | 313.4 | 458.2 | 679.7 | 880.0 | 34.1 | 5.5 | 11.7 | 2.6 | 4.2 | 2.8 | **252.4** | 16.2 | 1.6 | 77271 | 1538 |
| 128 | 64 | 147 (fixed 150) | 15.6 | 258.0 | 400.8 | 497.3 | 527.4 | 31.8 | 3.8 | 5.6 | 1.5 | 3.1 | 2.1 | **210.0** | 4.4 | 0.9 | 79690 | 1272 |

Every row is over its budget, the 16-survivor row too (19.8 ms against 15.6; the 10 to 11 ms measured above was `headless_survival` without the net half, where the snapshot is 11 of these 20). Memory fits: 1.6 GB at 128 survivors, so nothing had to be stopped for it; the cost is time (a 128 row takes about 15 minutes of wall clock for 12 s of play).

**The three costs at 128 survivors and 64 Hz** (of 370 ms a tick): (1) **snapshot build and send, 302 ms (82 %)**, growing with the square of the team (11, 31, 112, 196, 302 ms at 16, 32, 64, 100, 128): every peer is sent every relevant entity, and the horde's 274 zombies are always relevant (`zz_npc_net`); `net_history` is nothing (0.01), `net_pull` 3 ms. (2) **Game logic, 35 ms**: the stand-ins' decisions (`bots.drive`), 128 survivors' controllers and hands, weapons, combat, the world; linear in the team. (3) **Zombie brains, 15 ms** (senses another 6, bodies' `move_and_slide` 3): linear in the horde; path searches are only 1.5 ms of it (9 a tick at 160 us), so the pathing is not what costs. The engine's physics step comes fourth (26 ms, noisy). The fixed-crowd rows say the same from the other side: at 128 survivors going from 150 to 250 commons adds 6 ms of brains and 42 ms of snapshot; the team, not the horde, sets the tick. The first lever for a bigger team is therefore the snapshot (interest filtering for the zombies, a lower snapshot rate, a measured acking host), the second the stand-ins' logic.

### Relevance by distance (zz-scale-levers-1, the first lever, 2026-10-19)

Zombies are no longer all `always_relevant`. `ZzNetBridge.make_interest` is a `GSNetInterestDistance` (not the grid: it has one radius, and a special wants a wider one than a common; the distance rule has one per tag and its query over a few hundred entities is cached a quarter of a second per peer): commons 80 m (`TAG_COMMON`), specials and the sleeper 260 m (`TAG_SPECIAL`), the brute always, players always (a teammate's outline, health and position are the HUD), everything else 200 m. A zombie that leaves a peer's radius is still sent for three seconds (`interest_linger_sec`, the time half of hysteresis; gs-net's strategies have one radius each). A client hides a zombie mirror 12 m past its kind's radius from its own survivor, because the server has stopped telling it where the body is and it would otherwise stand frozen. `headless_net` has an armed section (a far boss still tracked, a far common not sent, a teammate tracked).

| survivors | Hz | commons | total mean / p95 | net snapshot (mean) | B/s per peer | before: net snapshot | before: B/s per peer |
|---|---|---|---|---|---|---|---|
| 16 | 64 | 80 | 34.8 / 91.3 | 20.4 | 33332 | 11.4 | 36778 |
| 32 | 64 | 114 | 59.4 / 160.5 | 42.1 | 47943 | 30.9 | 52903 |
| 64 | 64 | 170 | 239.8 / 674.6 | 191.1 | 84201 | 112.5 | 84944 |
| 100 | 64 | 215 | 269.7 / 528.9 | 222.9 | 94366 | 195.7 | 84634 |

**Read this as: the lever does almost nothing on this map, and the times above are not comparable to the old ones.** The "after" rows ran with the VM at load 8 (the old ones at 2 to 4): the whole tick, game logic included, is 1.5 to 2 times slower, so milliseconds say nothing; bytes per peer do not depend on load. The reason is geometry: `zz_stadium` is 170 by 175 m, and the survivors are spread over all of it with the horde on them, so an 80 m radius leaves a peer most of the horde. Counted at the end of the 64 row (`relevant_per_peer` in the RESULT line): 239 entities in the world, **191 sent to each peer**, of which 64 are the survivors themselves (always relevant, a third of what a peer is sent) and 127 of 175 zombies. Relevance pays on a map larger than its radius with the team spread out, which no map here is yet; at 100 survivors on this one it does not shrink the snapshot enough to matter. What would: the per-entity cost of a snapshot (the same 191 entities cost 190 ms across 64 peers, 1 ms each), which is gs-net's threading (net-snapshot-threads-1) and the snapshot rate; and, for the 64 survivors in every peer's set, a cheaper description of a faraway teammate than a full entity (a low-rate roster channel, then players could be tagged by distance too). Not done: spectators see a teammate's surroundings only if they are near their own body, so a downed survivor watching a friend across a large map would see no zombies there.


### Caps past sixteen survivors (zz-scale-levers-1, 2026-11-04)

`ZzConfig.commons_cap` now adds `commons_per_survivor / commons_far_divisor` (`zz_commons_far_divisor`, default 9) per survivor past sixteen instead of a third: 16 survivors 82 commons as before, 64 survivors 114 (was 178), 100 survivors 138 (was 250). The team sets the tick (the fixed-crowd rows above), and a big team is spread over a big map, so the horde near any one survivor stays about what 16 meet. Probe on `zz_stadium`, 64 Hz, a quiet VM (load under 2), gs-net's native snapshot on, no-ack host, 12 s window, mean ms per tick (budget 15.6):

| survivors | commons | total mean / p95 / max | logic | brains | senses | net snapshot | B/s per peer |
|---|---|---|---|---|---|---|---|
| 16 | 80 (cap 82) | 9.1 / 11.9 / 18.0 | 1.57 | 1.88 | 0.72 | 1.0 | 19922 |
| 64 | 110 (cap 114) | 27.2 / 33.3 / 48.5 | 4.76 | 2.92 | 1.64 | 4.8 | 41628 |
| 100 | 137 (cap 138) | 41.9 / 49.7 / 70.1 | 7.26 | 3.86 | 2.13 | 9.3 | 44714 |
| 100, old curve | 247 (cap 250) | 58.9 / 73.1 / 837.8 | 9.17 | 7.37 | 5.07 | 12.9 | 75664 |

**Read this as: the snapshot is no longer the problem, the survivors are.** With the native snapshot the 100-survivor snapshot is 9 ms (was 196 to 223 in the table above, a different build and a busier VM, so not a like-for-like gain), and the new curve takes 17 ms off the 100 row (29 %) and halves the brains. What is left is linear in the team: the stand-ins' `bots` (6.4), `players` (7.9) and `logic` (7.3) together are 21 ms of 42, which no horde cap touches. 100 survivors at 64 Hz is 2.7 times the budget (p95 3.2) with the stand-ins driving all of them; at 33 Hz the budget is 30.3 ms, so the rate change is the lever that would bring it inside, and that is the owner's call (not measured in this pass). NPC simulation LOD is not new work: brains already think every 1, 2, 3, 4 or 8 ticks and bodies move every 1, 2 or 4 by distance to the nearest survivor (`ZzZombieBrain._think_every`, `zz_body_stride_*`), and gs-game ships `GSGameNpcLod`; with the horde this size brains are 4 of 42 ms, so a further LOD buys little before the survivors' own cost is cut. Next: a cheaper stand-in tick for far-from-action bots (`bots` plus `players`).

### Far stand-ins and the weapon lever (zz-scale-levers-1, 2026-11-04)

Profile at 100 survivors, 64 Hz, `GPU_OFFLOAD=0`, VM load 2 to 4: total 45.0 ms mean against the 15.6 ms budget, bots 8.0, players 8.7 (motor 7.6, simulate 7.8), logic 6.6 (weapons 4.2, toys 1.1, bodies 0.9), brains 4.8, snapshot 9.5. The stand-ins are about two thirds of the tick; the snapshot is a fifth.

`bot_motor_stride_far` (now honoured on a server too, and per `ZzGame.stand_in_far`) lets a calm stand-in (no zombie within `bot_calm_radius`, not pinned, not using) that is farther than the stride radius from every human run its motor on every second tick with the delta carried, and decide every `bot_decide_every_far` ticks. It is off by default (0): it saves 1 to 2 ms of 28 to 45, and it changes the run, since `engaged_mean` falls by a fifth to a half and survivor damage taken falls to zero, so it is not the "no behaviour change" lever the item asked for. Stand-ins sleeping near no human is the same trade a player would notice, so it stays a server choice (`--cfg=bot_motor_stride_far=30` in the probe).

`bot_weapon_idle_every=4` (already there, default 1) takes `logic.weapons` from 5.0 to 3.2 ms at 100 survivors with the same engagement (75 against 80, 56 kills against 62, inside run-to-run noise); the total did not separate from noise (43.1 against 45.0) on a shared VM.

| survivors | Hz | stride_far | total mean / p95 | bots | players | brains | logic | net snapshot | engaged_mean |
|---|---|---|---|---|---|---|---|---|---|
| 16 | 64 | off | 10.5 / 13.8 | 1.27 | 1.45 | 2.09 | 2.26 | 1.1 | 47 |
| 16 | 64 | 30 | 8.8 / 11.9 | 1.13 | 1.14 | 1.78 | 1.61 | 1.0 | 44 |
| 64 | 64 | off | 27.5 / 34.4 | 4.80 | 4.89 | 3.32 | 4.78 | 4.7 | 68 |
| 64 | 64 | 30 | 25.7 / 32.3 | 4.39 | 3.91 | 2.75 | 4.97 | 4.8 | 53 |
| 100 | 64 | off | 45.0 / 51.8 | 7.99 | 8.68 | 4.76 | 6.57 | 9.5 | 80 |

**Read this as: the far lever is not worth turning on, and what is left is not a cheaper tick.** Even sleeping every far stand-in, the three stand-in phases still cost about 21 ms at 100 survivors because most of them are near a human or a zombie on this map. Getting to 15.6 ms at 100 needs fewer simulated stand-ins per server (a server of fifty survivors and fifty stand-ins), not a cheaper one. 33 Hz was not re-measured on this build: the heavy queue was full of other suites, so that number stays open.

## Stuck movers by map

`headless_nav --only=stuck` plays each shipped map for 150 simulated seconds with a team of stand-ins against its horde, and `tools/stuck_meter.gd` counts the seconds a mover with a goal stayed within 0.75 m for 4 s (a zombie fighting, bashing or with no path does not count). Percent of the seconds a mover of that kind had a goal; one run per map each side, and a kind with a few dozen goal seconds swings by tens of points between two runs of the same code (a single wedged stand-in), so read the commons columns and the large moves. Specials have no goal time in 150 s and are unmeasured.

Three changes: props from 0.3 m are cut from the graph (was 0.5: a 0.41 m pallet wedged every zombie that met its corner), a mover that hops twice without freeing itself is nudged sideways (`game/zz_unstick.gd`), and the loot rate. A fourth, dropping importer links that cross a wall, was tried and removed: it fixed atix and broke ground connectivity on four maps (`headless_maps`), because those links are the only connection the document has.

| map | stand-in before | after | common before | after | worst stretch before (s) | after |
| --- | --- | --- | --- | --- | --- | --- |
| zz_blackout_2 | 0.0% | 0.0% | 3.0% | 6.8% | 18 | 8 |
| zz_blackout_3 | 0.0% | 15.6% | 2.8% | 3.7% | 4 | 8 |
| zz_high_school | 22.9% | 9.6% | 3.5% | 3.2% | 19 | 10 |
| zz_lot | 40.5% | 2.7% | 0.0% | 0.0% | 23 | 4 |
| zz_mall | 17.5% | 49.0% | 1.8% | 0.0% | 10 | 28 |
| zz_stadium | 14.7% | 0.0% | 9.9% | 0.3% | 60 | 4 |
| zs_ravenstreet | 6.5% | 25.1% | 0.0% | 0.0% | 7 | 25 |
| zm_atix_helicopter | 56.5% | 58.5% | 4.4% | 15.2% | 26 | 27 |
| zm_house_outbreak | 0.0% | 0.0% | 43.4% | 1.5% | 68 | 8 |
| zm_officeattack | 0.0% | 0.0% | 11.6% | 7.6% | 14 | 9 |
| ze_blackmesa_escape | 10.8% | 10.8% | 29.6% | 0.0% | 38 | 4 |
| ze_death_star_escape | 0.0% | 0.0% | 17.9% | 0.5% | 42 | 4 |
| ze_nuke_beta | 50.1% | 50.0% | 4.7% | 10.6% | 20 | 42 |

The other ten maps are at or under 13% for both kinds before and after. Open: the atix stand-ins walk into a window sill the importer linked across (zombie-zone-maps `import_bsp.py`), the nuke stand-in on a sill doorway, and zm_antarctic_hospital (unshipped, imported to a scratch directory only) stands commons at 27% against a window counter with a pillar over it.

Reach after the steep-edge rule, floor-piercing link cut and stuck rescue (`special_reach --all`, 30 maps, 148 origins): commons path 132, reached 136 (was 88 of 119, 74%; now 92%), brute path 137, reached 116. `zm_roy_the_ship` commons 2 of 5 reached (was 0): its drop links were read upward (`zz_nav_steep`, default 1.2 m, walks them downhill only). The importer (`zombie-zone-maps/tools/import_bsp.py`, `cut_blocked`) now cuts doc links that pierce a floor slab, as `ZzNpcs._link_through_floor` does at load; ze_nuke_beta and ze_boat_escape are left uncut, because the cut disconnects their routes. Open: `zs_krusty_krab_large` (a drop lands in a pit at 3.9, -15.8, 6.5 with no nav points), `zs_slugde` (no links, 4 components, 5 of 8 wave hints in one island), `zm_roy_highway` and `zs_lens` (island hints; 42 posts need the unwired ladders). Ladders are not exempt from `zz_nav_steep` yet.

## Sprint and stamina

Hold Shift to sprint (slow walk is Alt). The logic is gs-player-controller's (`GSFpsMotor._tick_stamina`, state in `GSFpsState.stamina`), so it is server-simulated and predicted by the client like the rest of the movement; ZZ only sets defaults (`ZzConfig`: `sprint_enabled`, `sprint_speed_scale` 1.22, `stamina_enabled`, `stamina_drain` 0.2/s, `stamina_recover` 0.15/s, `stamina_resume_at` 0.3, `stamina_exhaust_delay` 1.5 s, `sprint_load_speed`, `sprint_load_drain`) and draws the bar over the health plate. Running out sets exhausted: sprint refuses until stamina is back at `stamina_resume_at`, and refill waits `stamina_exhaust_delay`. The carried share of the weight limit (`motor.load_fraction`, set from the carry rules on the server and from the CARRY event on a client) cuts the sprint bonus by `load x sprint_load_speed` and raises the drain by `load x sprint_load_drain`; 0 turns either off. The addon-side cvars are `sv_sprint`, `sv_sprintspeed`, `sv_stamina*`, `sv_sprint_loadspeed`, `sv_sprint_loaddrain`, `sv_sprint_noaim` in `GSFpsTunables`. They are live and replicated through `GSFpsSprintRules` (a change on the server reaches every client's prediction); `sv_sprint_toggle` makes Shift a latch that standing still clears, and `sv_sprint_noaim` (default 1) stops aiming and reloading while sprinting. Sprinting also widens weapon spread (the combat-feel spread rules read the motion's `sprinting`). The stamina value rides in the owner-only `net_stamina` of `ZzPlayerNet`.

`tools/special_reach.tscn` (`-- --all|--map=ID [--origins=3] [--seconds=30] [--static] [--ai]`, through `heavy`) places the common walker (the control) and each special at wave origins and reports per map origins with a path / origins reached within 4 m / median seconds, and `!n` for misses that had time to walk the path and stood still the last 8 s. Default it drives the shared steering straight at the nearest survivor (the kinds' ground limits); `--ai` lets each kind's tactics run. Driven, all 30 survival maps: every special matches the common (82-88 of 119 origins; the misses are shared map snags: zm_lila_panic, zm_roy_the_ship, zs_krusty_krab_large, zz_high_school, zz_mall, zz_relief_camp, zz_stadium reach nothing) except the brute, which is worse (72 of 119; chaos_city 0/4, officeattack 0/4, 16chambres 1/4 where commons arrive). With `--ai` specials park in `approach` 20 to 60 m short on a clumped team (hidden-spot search, `ready_to_strike`), which is tactics, not ground.

special_reach also takes `--kinds=a,b` (the common always runs), `--trace` (position, state, path every 2 s) and `--edges=x,y,z` (graph edges and ray hits around a place). Barricades are opened by default (`--held` keeps them): zz_high_school, zz_mall, zz_relief_camp and zz_stadium were barricades the probe never broke, not nav snags. Real causes found and fixed: the brute's NARROW test used the common's capsule (now its own radius and `fit_height` 2.1, with a relaxed retry in `ZzNavGraph.find_path`), imported `nav.links` piercing floor slabs (zm_lila_panic; rejected by `_link_through_floor`, converter `tools/nav_emulate.py` still emits them), and solid-prop head cuts measured from sea level instead of the floor under them. Still open: zm_roy_the_ship and zs_krusty_krab_large commons stop at geometry the graph does not mark, and the `--ai` approach stall.

## Wave sets

`sv_waves <id>` (or a rotation entry `- zz_school: {waves: <id>}` in maps.yml, or a map document's `survival.waves`) plays `cfg/game/game-zombie-zone/waves/<id>.yml` (gs-npc-ai-director `docs/waves.md`) instead of the `zz_*` cvars; a set that does not load is a WARN and the next candidate, and none leaves the cvars in charge. `cfg/server/game/game-zombie-zone/waves/<id>.yml` overrides keys of it; the workbench lists the sets. `extra.zz.wave_scale_by_map` replaces `wave_scale_by_map` for a set.

### The 33 Hz probe and the idle-weapon default (zz-scale-levers-1, 2026-11-04)

`server_probe --n=100 --rate=33` on `zz_stadium`, `GPU_OFFLOAD=0`, native snapshot, no-ack host, 12 s window, five runs each in one `heavy` slot (VM busy, load 4 to 8), ms a tick, budget 30.3 at 33 Hz. Median of five (range of the total in brackets): `bot_weapon_idle_every=1` total 50.2 (47.6 to 58.4), p95 62.0, logic 7.7, bots 9.2, players 8.6, brains 4.7, snapshot 11.6, kills 88, damage to zombies 4364; `bot_weapon_idle_every=4` total 47.8 (46.0 to 53.9), p95 57.8, logic 5.7, bots 9.1, players 8.5, brains 4.9, snapshot 11.9, kills 61, damage to zombies 3258.

**Read this as: 33 Hz does not bring 100 survivors inside the budget (1.6 times it), and `bot_weapon_idle_every` stays 1.** The logic phase falls 2.0 ms for certain, but the total only moves 2.4 ms inside a 10 ms run-to-run spread, and the stand-ins' kills fall by a third (4 of 5 runs below every default run but one) while `engaged_mean` stays level (74 against 71): sleeping the untouched weapon changes what the stand-ins do, so it is a server choice, not a default.

The remaining ~21 ms is linear in stand-ins: bots 9.2 (decisions), players 8.6 (motor, about 76 us a survivor) and the weapons share of logic (about 4), roughly 0.2 ms a stand-in per tick, with no single term left to cut without changing the run (the two levers that cut it, `bot_motor_stride_far` and `bot_weapon_idle_every`, both change engagement or kills). The behaviour-neutral lever is fewer stand-ins: `zz_bot_max` (default 0, no cap) limits the stand-ins a server keeps whatever `bot_quota` or the map's team size asks for, so a box that cannot carry 100 runs people plus that many. The probe seats every survivor itself, so it cannot measure the cap; the per-stand-in figure above is what it saves.

**Where the 100-survivor tick goes now (zz-100p-tick, 2026-11-07, `server_probe --n=100 --rate=33 --acks --detail`, shared box so only the shares count; the gameplay line is identical run to run: 102 kills, 5356 damage).** Shares of the tick: snapshot 20 percent (native submit), players/motor 21, bots 16 (probe stand-in brains), brains 10, logic 17, senses 5, horde_other 5. `--detail` now also times the horde's own steps (`horde.candidates` about 1.5 percent, `horde.grid`, `horde.alerts`, `horde.prune_release`, whose spikes are the probe topping the horde up). Inside `logic.weapons` (17 ms of the loaded tick): 79,000 of 80,000 `simulate_tick` calls are idle ones at about 95 us each in that load (9 ms a tick; the context-free idle path already runs, the cost is the call chain `is_idle_for`, `GSWeaponPlayerBridge.posture_for`, the hitscan `_tick`), `weapon_command_for` 21 us a survivor, and each shot costs about 3 ms in `resolve_shot` (`_trace_shot` 1.8 ms, which includes `pass_through_sets` walking every hitbox set, and `_apply_damages` 1.3 ms). Nothing in game-zombie-zone itself is left that is both exact and above noise: `pull_reports` is already true here (`squad_pull_reports`), the idle weapon and motor sleeps are the existing `bot_*_idle_every` cvars, and the nearest-survivor histogram (under 40 m for 780 of 791 zombie samples) means distance tiers for senses have nothing far to thin at this density. The remaining levers are addon-side: an exact rest-state skip for an idle hitscan tick (gs-weapon `idle_tick`: no motion, no bloom, nothing pending), a spatial prefilter in `GSCombatManager.pass_through_sets` and `_trace_shot`, and the motor's shape queries (gs-player-controller).

`tools/nav_sweep.tscn` (`-- --map=ID`) reports `pairs=N unreachable=M` (every zombie spawn to every survivor spawn on the built, physics-pruned graph) plus island spawns and posts. Options: `--points` (every point with its piece id), `--links`, `--bridges --reach=N`, `--gaps --area=x0,z0,x1,z1`, `--between=ax,ay,az,bx,by,bz` (builder obstacles on a line). 2026-11-17 nav follow-up: `zm_roy_the_ship` 368 of 368 pairs unreachable to 0 (zombie spawns sat in sealed decks; they and the 8 top-deck survivor spawns now sit on the connected piece, 7 physics-clear links added). `zm_roy_highway` 248 of 1892 to 0 of 1760: the pocket at x 27 to 33, z -98 to -90 stays unjoined (builder obstacle boxes cover its west, so added floors give no points), so its post and 3 survivor spawns moved to the main tunnel and 3 pocket zombie spawns were dropped. The specs carry `extra_links`/`extra_floors`/`zombie_start`/`nav_note`.
