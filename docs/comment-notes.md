# Design notes moved out of the code

The longer reasoning that used to sit above code in the files below, kept here when the comment was cut to its summary. Each entry starts with the line that stayed in the code.

## `examples/dedicated_base.gd`

- The game as a deployed server runs it. What neither of the other suites can reach: `headless_run` drives a world by hand and `headless_net` joins two halves with no server; this is the only place [ZzModule] loads, [GSGameModule]'s order runs, a cvar is typed at a console and a round is played by nothing but the stand-ins the module seats itself.

## `examples/headless_native_brains.gd`

- The zombies' brains in gs-sim decide as the script over seeded worlds, to the bit. The commons' chase plan (whom, whether the forced survivor is spent, where, how fast, how far, how near a swing lands) under Hard Box stacks, Angry runners, downed, dead and missing survivors, crawlers and burning bodies, and every zombie's spaced heading off the native crowd, stacked bodies included. The script plan is checked against the calls it replaced (quarry, survivor_at, _chase_speed, strikes_down) too. The fused steer ([code]steer_walk[/code], and [code]steer_step[/code] that reads and writes the brain itself: the heading, wish, eased turn, look and progress watch) leaves every body, character and brain as the script's steer does, stuck ones and paths gone rough included. The native decide (`chase`: the plan and what the common does with it, whether it asks for a slot; `barricade_in_way` off the horde's barricades; `nearest`) answers as `_chase_choice`, `ZzHorde.barricade_in_way` and `nearest_survivor_distance` do, pressed against boards, inside them and clear, mid-swing or not. A far zombie's move in the open (`GSSimZombieBody.open_move`) moves or leaves to the sweep as `_cheap_move` does, to the same place, over seeded boxes, slopes and ledges.

## `examples/headless_horde_bodies.gd`

- The horde's body loop in gs-sim (`GSSimHordeBodies`) leaves every body as `zz_horde_bodies.gd`'s script loop does, to the bit. Two hordes of the same bodies over the same seeded ground: walking, strided, shoved, leaping, hovering, climbing, held, wading, maimed and with a `_sweep` of their own, one of them freed half way. The stuck watch is shown the same zombies on the same ticks, and a horde that says a pace itself is left to the script loop. Without the class it compares script with script; `GS_SIM_REQUIRE_NATIVE=1` fails instead.

## `examples/headless_native_nav.gd`

- The horde's navigation graph built in gs-sim is the script build's on real maps. The whole job (strict pass, prune, reach) gives the same points, areas, flags, edges and cover. The shared switches: on by default, the builder follows `npc_native_nav`, and gs-game's `npc_native_nav` and `npc_native_avoid` rows each name a static that is there.

## `examples/headless_native_think.gd`

- The zombies' think glue in gs-sim (`GSSimZombieThink`) answers as its script twin to the bit. The script twin `zz_think_core.gd` is what the brains run without the library. Compared: ten thousand random-walk rows of the swing clock, the stuck watchdog and the think rate (boundary values and INF included), every state against every condition of the common's kind machine, and replays of random condition streams through both, state and action for state and action. The brains' wiring is covered by the other zombie suites.

## `examples/headless_native_threat.gd`

- The stand-ins' look at the crowd in gs-sim answers as `zz_bots.gd`'s script. The same ten zombies in the same order (specials twelve metres closer, a sitting sleeper never), the same calm, the same commons count.

## `examples/headless_nav_mend.gd`

- A ladder whose foot and head the grid left without a point gets both seeded off its face. A stray doc line that sat above it, from the door-panel case: the lot's leaning door panel (0.22 x 1.26 m, turned 147 degrees) closed the whole corner of the doorway in one box, so a stand-in beside it had no line to the graph.

## `examples/headless_nav_stall.gd`

- No single tick may stall while a map's navigation is built. The owner's native build froze for about two minutes at "Navigation regenerating 99%" on gm_balkans: the build itself runs on a thread, but the graph's physics prune (a shape query along every edge of a 50 000 point graph) ran in one call on the main thread when the build ended.

## `game/zz_bots_base.gd`

- Whether a friend's hitboxes hold the eye with room to spare, not by a hair. An eye 2 cm inside a friend's capsule when it decided was 2 cm outside when the pellets left, so the pass-through no longer applied and a shotgun volley hit that friend at 7 mm (86 damage in one shot, the "102 friendly damage" that failed headless_run whenever the loot pool let a stand-in pick the shotgun up).

## `game/zz_config.gd`

- The file that says which maps this server ROTATES. `GSMapRotationFile` takes named rotations, `random` or `cycle`, wildcards and command names. A map the rotation leaves out stays installed: `zz_map <id>` and the map menu load it.

- Highest of the capped zz_* cvars, the zz_map_* map limits and zz_tick_rate. A key not listed keeps its default. Because the server tells clients its zz_map_* limits and zz_tick_rate, a client takes a map or a rate the server allows.

## `ZzMapImport.wire` (game/zz_map_import.gd)

- Maps handed to Zombie Zone outside the game, through gs-map's GSMapImport (drop, `--map-path=`, the settings menu's "Import a map" row). Each document is checked by [method ZzMapDoc.parse_json], copied to `user://maps/<id>.json` (read on every start) and joins the open catalogue at once, so M offers it as "<name> (local)". A map document may also sit in a .zip (read in place). Anything else (a converted BSP folder, a text file) is refused out loud with what the game takes: this game loads no converted maps. The document finding is gs-map's GSMapDocDrop.

## `game/zz_map_light.gd`

- The gs-lighting document a map's `environment` describes. The sun: 380 (game-fatal-contact's daylight) times the square of `sun_energy`, which for a night map's 0.12 is a faint moon (drawn below the rig's floor, see [method ZzMap._build_environment]) and leaves the lamps to light the street. The fill: a night map's ambient is a deep blue that, at the strength the dark needs to stay readable, tinted everything navy and lost every zombie against every wall; halfway to neutral keeps the moonlit cool (and the pier's dusk rose) without the cast. The fog: its horizon colour from 14 m, reaching full at about 2 / `fog` metres further on and never quite opaque, so what comes out of the dark comes out at a distance a survivor can still shoot, and the map's `fog` (the chapel's 0.05 is twice the street's) still says how thick.

- What this machine draws of a map's light. `painted()` is the family's profile for hand-built worlds. Shadows stay on in the browser: a moonlit street without them is every face lit alike, and the boxes are batched into a few dozen meshes. `painted()` matches its light to the renderer (the Compatibility renderer this game and the client shell use has no headroom above white), lowers the exposure, grades, and trades ambient for a shadowless fill from the side the sun is not on, turned with the map's sun ([method ZzMap._aim_fill]) and blended between night and day with it ([method ZzMap.set_daylight]). AMBIENT and FILL were chosen from rendered frames under Compatibility (the family's 4 and 2.8 scaled by this game's 1.2 against their 1.4): a night street stays dusky with the lamps pooling and a zombie a dark figure against a lighter wall, and the school by day loses the glare that washed its field white.

## `game/zz_nav_graph.gd`

- The zombies' graph with the one thing the grid cannot say: a way that only goes one way (a drop). Why a subclass and not edges in the data: gs-npc's edge list is undirected by declaration, and a drop is not: a zombie steps off a balcony and cannot step back up it. A graph that let it would route a horde to the foot of a wall and leave it pushing on the brick. So the drops (`ZzNavNotes`, from gs-npc-ai's annotations) live here, beside the adjacency. Ladders are both ways for zombies with `allow_ladders`; a stand-in walks the stairs the map has and never falls off a balcony. The filter is per search for the reason gs-npc gives for filters: one graph serves everybody.

## `game/zz_nav_ladder_floors.gd`

- Floors under a ladder's ends that the document's nav floors leave out. zs_krusty_krab_large: a sump at -15.85, a room at -8.84, a landing at -5.8, while the solid slab each stands on is in `boxes`; with no floor the grid has no point there.

## `game/zz_nav_prune_thread.gd`

- Prunes a landed graph on a worker thread, then builds its [ZzNavGraph] there too. The capsule queries ask a private physics space that nothing steps, holding copies of the world's bodies on the prune's mask as they stood when [method advance] copied them (a prop that moves afterward is pruned where it stood), so the worker never reads the space the main thread steps. The copy itself is sliced over ticks by [method advance]'s budget: one tick of it was 0.55 to 0.8 s on gm_balkans on a loaded box (headless_nav_stall). The answers are the ones [ZzNavPrune] gets on the main thread: the same shapes at the same places, with the passable bodies left out of the copy instead of excluded from each query.

## `game/zz_nav_warm_thread.gd`

- Builds a landed graph's stand-in search on a worker. A cached load of a ladder map links on the main thread (the ladder sides ask the live space), so [ZzNavDerive] could not warm it, and the first stand-in's walk built it on tick 1: 1.4 s on gm_valley.

## `game/zz_shot_sound.gd`

- A gun's report: gs-audio's recorded, layered shot ([GSShotPlayer]) in the game's own mixer. The layers are attack, body, the room's tail and a far report delayed by the speed of sound. It replaces the single synthesised `weapon_shot` voice for every gun. A kind with no class falls back to the kind's own default. It reads nothing back.

## `game/zz_sim_host.gd`

- Solo play with the simulation off the render thread. This process only predicts its own survivor, draws the horde from snapshots and renders. A failure at any step leaves [member up] false and the client plays the stock in-process solo game.

## `game/zz_sim_server.gd`

- The authoritative game of a solo session in its own process. The simulation never runs on the render thread; the world, [GSServer] and module boot in the order `dedicated` boots them. The `--zz-*` flags are the client's config. It writes the --ready PATH once it accepts players, and quits a few seconds after its player left.

## `npcs/zz_common_brain.gd`

- The common infected: the crowd. States: idle (standing, sitting, feeding, milling or shambling about where it was put); alert (a scream and a turn, under a second; wakes the commons round it); investigate (runs to where the noise was, looks round, gives up after a while); chase (one of the few on that survivor at once closes in and swings; the rest hold a ring round the survivor, worked round to their back); lure (something beeping or burning: it goes there and stays). What makes a crowd frightening is not one smart zombie; it is forty that are not stupid in the same way. Each one's idle, speed and reactions come off its own seed, so a room of them does not stand up together; they wake each other a beat apart, which reads as a room waking rather than a trigger firing; and only attackers_per_survivor go at one person while the rest circle, so a survivor backed into a corner is hit by six and watched by twenty, and the twenty are behind them. Asleep, it is easy to sneak past, and that is a choice: an idle common sees at under half its alert range and a feeding one at a third; crouching survivors are quiet. A team that goes slowly through a street of idle commons can get through it; one that runs and shoots wakes the street.

## `npcs/zz_zombie_brain_move.gd`

- The whole move in one [code]GSSimZombieBrains.walk[/code]. _steer_goal here is gs-npc's [code]path_toward[/code]: its repath test and the path's advance. The brain's, character's, path's and spawner's members are handed in by value. Only where the script's own [code]_steer_goal[/code] is exactly [code]path_toward[/code] (a nav graph and a path, no scheduler, no path reuse). A path due a repath goes to the script's [code]path_toward[/code] (which queues or searches) and the steer after it, as [method _steer_from].

## `tools/visual_qa.gd`

- Zombie Zone's visual QA capture. Every weapon's clips in the survivor's hands, the survivor's own locomotion, and every infected kind's walk, run, attack, flinch and death, each saved frame by frame in three views at --fps (60 by default) for tools/visual_qa_shot.sh (gs-game's shot tool) to turn into contact sheets and clips. Survivor: f = first person (the main viewport), t = behind-right of your own body, o = an opponent four metres in front. Infected: f = the victim's eye in front of it, t = behind-right, o = an opponent four metres in front. The outside views and frame saving are gs-game's GSGameVisualQaViews. The scene itself stays here, not a GSGameVisualQaCapture: the survivor is staged in the real offline client, which needs awaited setup (client start, world draw, weapon switch). Per clip it prints `VISUALQA {json}` (the shared verdict line) and `ANIMFRAMES {json}` (every frame's numbers) on stdout. --zombies runs the infected on a bare stage instead of the survivor in the offline client (one process cannot hold both).
