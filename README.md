![Zombie Zone banner](https://raw.githubusercontent.com/zees-games/game-zombie-zone/main/docs/banner.png)

Zombie Zone is a 3D co-operative game for a team of survivors. You fight through a city at night, from one shelter to the next, or hold a school, a mall or a ballpark through ten waves of the horde. The zombies are directed rather than random, and the special infected each have one nasty trick. Zombies drop boxes that do something random when you open them, good or very bad. It is inspired by the co-operative zombie shooters and the big community servers that ran them with twenty-odd players.

It is built on [Godot 4](https://godotengine.org/), the [**GameSpice**](https://gamespice.net) platform and addon collection.

Everything in this repository is open source under the MIT license. The only closed part is the website back-end it can sign in through. If you do not want to use GameSpice, you can plug in your own sign-in back-end.

Zombie Zone is one of Zee's Games, a collection of open source multiplayer games on the GameSpice platform that run on live servers. It was built with Claude Code and is released under the MIT license. Bug reports go on the [issue tracker](https://github.com/zees-games/game-zombie-zone/issues).

## Screenshots

<table>
<tr>
<td><img src="https://raw.githubusercontent.com/zees-games/game-zombie-zone/main/docs/screenshots/horde.png" alt="A horde of mixed zombies closing on the team in a shop room."><br>A horde of mixed zombies closing on the team in a shop room.</td>
<td><img src="https://raw.githubusercontent.com/zees-games/game-zombie-zone/main/docs/screenshots/specials.png" alt="Special infected, including a bloater, among the common horde."><br>Special infected, including a bloater, among the common horde.</td>
</tr>
<tr>
<td><img src="https://raw.githubusercontent.com/zees-games/game-zombie-zone/main/docs/screenshots/shop.png" alt="Trading at the shop between waves."><br>Trading at the shop between waves.</td>
<td><img src="https://raw.githubusercontent.com/zees-games/game-zombie-zone/main/docs/screenshots/pickup-night.png" alt="Weapon pickups and the pre-wave countdown on a night map."><br>Weapon pickups and the pre-wave countdown on a night map.</td>
</tr>
<tr>
<td><img src="https://raw.githubusercontent.com/zees-games/game-zombie-zone/main/docs/screenshots/night-street.png" alt="A starlit street in Blackout 1 with the survivor HUD."><br>A starlit street in Blackout 1 with the survivor HUD.</td>
<td><img src="https://raw.githubusercontent.com/zees-games/game-zombie-zone/main/docs/screenshots/coop-team.png" alt="The co-op team HUD with name tags and health bars."><br>The co-op team HUD with name tags and health bars.</td>
</tr>
</table>

## Download / Getting started

Download the bundle from the [Releases page](https://github.com/zees-games/game-zombie-zone/releases). It needs nothing but Godot: every addon is already inside, copied at a pinned commit. Bundles are attached from the next release on; until the Releases page lists a `-bundle.zip`, use the developer path below.

1. Install [Godot 4.7+](https://godotengine.org/download).
2. Download `game-zombie-zone-<version>-bundle.zip` and unzip it.
3. In Godot, choose Import, pick `project.godot` in the unzipped folder, and press play. The first open imports every asset, which takes a few minutes.

| File in the bundle | What it is |
| --- | --- |
| `README-FIRST.txt` | These steps |
| `REQUIRED_ADDONS.md` | Every addon the game needs: repository, ref, exact commit and licence |
| `SHA256SUMS` (beside the zip) | Checksums of every release file |

The bundle holds the game and the content it ships with. Large map, model and sound packs stay on the content server and are not in the download.

A plain `git clone` of this repository does not run on its own: the addons are separate repositories and are not in it. Started that way, the game names the missing addons and links here.

### For developers: GameSpice bootstrap

You need [Godot 4.7+](https://godotengine.org/download). The game is built from many GameSpice addons, each in its own repository, so the easiest way to get everything is [gs-bootstrap](https://github.com/gamespice-platform/bootstrap). It clones every project and links the addons into each one:

```bash
git clone https://github.com/gamespice-platform/bootstrap.git
cd bootstrap
./bootstrap.sh
cd projects/game-zombie-zone
./game.sh
```

On Windows, run `bootstrap.ps1` instead and open the project in Godot.

The maps come from the zombie-zone-maps checkout, which bootstrap links into `maps/` for you. On a deployed server they come from the server instead: the game ships only its built-in practice street, and the server owner picks the maps pack (`gamemann/zombie-zone-maps`, or their own) in gs-server-deploy's `cfg/content.yml`.

`game.sh` does everything else:

| Command | What it does |
| --- | --- |
| `./game.sh` | Play offline with three stand-ins |
| `./game.sh online` | Start a local server and the browser client, and print the link to open |
| `./game.sh online down` | Stop them |
| `./game.sh server` | Start a local dedicated server only |
| `./game.sh test` | Check every script and run every test suite |
| `./game.sh shot` | Save a screenshot to `screenshots/`. `tools/shot.sh` lists the views |
| `./game.sh help` | All of the options |

`online` and `server` use [gs-server-deploy](https://github.com/gamespice-platform/server-deploy), which bootstrap clones next to this one. Run its `./setup.sh` once first.

## What works today

| Feature | State |
| --- | --- |
| Co-operative play, shelter to shelter or ten-wave holdouts | works |
| Directed zombies, special infected, random loot boxes | works |
| Offline play against bots and local dedicated server | works |
| Bile jars turning the horde on itself | partial |
| Finales with a rescue vehicle, multi-floor maps | planned |
| Headless test suite (`./game.sh test`) | works |

## How it plays

There are two kinds of map.

- **Exodus maps** go from a start shelter to an end shelter. On the way there is usually something to do: cut a lock, raise a shutter, radio a boat. Doing it is loud, and you have to hold out while everything that heard it comes for you. Get everybody who is still standing into the end shelter and the map is won, and the next one in the series starts. Lose and you play it again, a couple of times, before the server moves on.
- **Survival maps** are big places to hold with a big team: a high school, a shopping mall, a ballpark, a relief camp in the woods. Everybody starts inside, the doors and windows are boarded up, and the horde comes from the car park, the outfield and the tree line.

**Survival, by default, is ten waves.** You get half a minute to find the doors, the caches and each other, then the first wave comes. A wave is a crowd that has to be killed, and each one is bigger and arrives faster than the last. Between waves there is a breather: everybody who is down gets up, the dead come back, everybody gets some health back, and the supply caches restock with better guns as the waves go on. From the third wave each wave can have a twist (sprinters, a swarm of weaker ones, heavies that take a lot of killing, or twice the specials), and every fifth wave brings a brute. Clear the tenth and the map is won.

**The barricades are the clock that matters.** The zombies come to the doors and windows and tear the boards down; hold **E** on one to mend it, or to rebuild it once it is broken. Windows are boarded to chest height, so you can shoot over them, but a zombie at the boards can reach you too. A team that spends the breather looting comes back to open windows.

A server owner can hold survival maps another way instead (`zz_survival`): **nights** (a day to get ready, then a night to live through, five of them, each worse; the light changes with them) or **clock** (one stretch that gets worse the longer it runs). The number of waves, the breather, the days and nights and how fast it all grows are settings too.

**Many survivors.** Each map says how big a team it is built for (four on a street, twelve in the school, sixteen in the ballpark), and stand-ins fill the team up to that when there are not enough people. On a survival map they each hold a post, mend the barricade nearest it, and go to a cache in the breather when they are short of ammunition.

**The horde.** Commons stand about the map, sit, feed and shamble. They see you, scream, and the scream wakes everybody near them. Every minute and a half to three minutes a mob comes from somewhere you cannot see, and the director paces it: it builds up, peaks, and gives you a breather. Only six of them swing at one survivor at a time; the rest circle round. They hit for a little on normal and for a lot on expert.

**The specials.** One trick each, and they wait for a good moment to use it.

| Special | What it does |
| --- | --- |
| Leaper | Pounces from cover and pins you to the floor |
| Strangler | Grabs you with a tongue from far away and drags you to it |
| Bloater | Bursts when it dies (or when it gets close) and covers everybody near in bile, which draws the horde |
| Ram | Charges through the team, carries one of you off and pounds you into the ground |
| Spitter | Spits acid that pools on the floor and burns more the longer you stand in it |
| Rider | Jumps on your back and steers you away from your friends |
| Brute | Huge, slow to kill, throws rocks, and knocks people across the street |
| Sleeper | Sits crying in the dark. Leave her alone. If you get too close she goes for whoever woke her |
| Screamer | Keeps its distance and screams when it sees you, and a mob comes for whoever it saw. Easy to kill, if you notice it first |
| Crawler | Drags itself along the ground with no legs and grabs the ankle of whoever walks past. You cannot move, but you can shoot it |
| Riot | A zombie in riot gear behind a shield that stops most of a bullet. Shoot it from the side or behind, or shove it round |

Anybody pinned needs a friend: shoot what holds them or shove it off. Every special has its own shape, so you can tell what is coming from its outline, and its own sound.

**The zombies are animated models**: they walk, shamble, run with their arms out, swing, flinch when hit, stagger, crawl, jump down from ledges, and fall when they die (thrown back by a headshot, folded up, or launched by something heavy). The crowd is five different bodies in different skin, clothes, height and blood, so a horde is not one person repeated.

**What each zombie animates.** Every kind is the same rigged kit body (Quaternius Zombie Apocalypse Kit, CC0) with its own proportions; the clips are the kit's, and the states the kit has no clip for are bone poses written over a clip in `npcs/zz_zombie_view.gd`. `headless_run` checks that every state of every kind resolves to a clip and that each pose moves the arms.

| Kind | Idle | Walk / run | Attack | Leap | Hold | Stagger | Death | Crawl |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Common | idle, sit, feed | walk, shamble, run | swing (three clips, own tempo), ground strike on a downed survivor | jump | - | hit | death, ragdoll | feed (crawl clip) |
| Leaper | crawl clip, low | crawl clip, fast | swing, ground strike | pounce pose | pounce: alternate claws | hit | death | its walk |
| Strangler | idle | run | swing | - | choke: hands at the throat; tongue: hand over hand reel | hit | death | - |
| Bloater | idle | walk | swing, vomit | - | - | hit | death | - |
| Ram | idle, rage | run, charge | swing | - | carry (run), then fists slamming the floor | hit | death | - |
| Spitter | idle | run | swing, spit (open jaw) | - | - | hit | death | - |
| Rider | idle | run (arms), crouch | swing | leap pose | ride: legs wrapped round the head, arms gripping, rocking | hit | death | crouch |
| Brute | idle | run | swing, ground strike on a downed survivor, throw | - | - | hit | death | - |
| Sleeper | sitting, crying (still on purpose) | run | swing, rage | - | - | hit | death | sitting |
| Screamer | idle | run | swing, scream (open jaw) | - | - | hit | death | - |
| Crawler | crawl | crawl | lunge on the crawl clip, ground strike | - | grab: one arm hooked to the ankle, the other clawing | crawl | death | crawl |
| Riot | idle | walk, run | swing | - | shield block | hit | death | - |

**Downs.** At zero health you go down, not out: you can still shoot your pistol while you bleed out, and a friend holding **E** on you gets you up on borrowed health that drains away. Go down a third time and you are dead. Dead survivors are rescued beside the team after a while. A medkit heals most of what is missing and clears your downs; pills give borrowed health now.

**Drops.** A dead zombie can leave things where it falls:

| Who | Chance per kill | Items | What it can leave |
| --- | --- | --- | --- |
| Common zombie, sleeper | 20% | 1 | ammunition |
| Special, brute | 100% | 1 to 5 | ammunition, health, now and then a weapon the shop does not sell, a box or a backpack |

| Setting | Default | Meaning |
| --- | --- | --- |
| `zz_drop_common_chance` | 0.2 | chance a common leaves something |
| `zz_drop_mutant_chance` | 1.0 | the same for a special or brute |
| `zz_drop_mutant_min` / `_max` | 1 / 5 | items per drop |
| `zz_drop_multiplier` | 1.0 | times every chance; 0 turns drops off |
| `zz_drop_despawn_seconds` | 90 | how long a drop lies |
| `zz_drop_max_lying` | 40 | most drops on the ground; the oldest goes first |

Per-type odds are in `cfg/addon/zombie_zone/drops.yml` (a server keeps its changes in `cfg/server/addon/zombie_zone/90-drops.yml`).

**Boxes.** Specials often drop boxes. A box does not say what it is until it is opened; then the chat and a notice bottom right name who opened which. A box you pick up (E) comes into your hands in place of the gun: hold primary fire to set it down and open it (about a second, `zz_box_deploy_seconds`; walk off, let go or switch weapon to cancel). X puts it away and takes it out again. Both keys are rebindable on the Controls page.

`boxes/boxes.json` defines 34 box types and 19 of them are built; a type with no built outcome is never dropped or sold. A server owner tunes the numbers with `zz_box_*` cvars or the `box` profiles.

**Friendly fire is on**, at a tenth of the damage on normal and much more on expert. Stand-ins fill the team when there are not enough people (four, or the team the map is built for), and they shoot, revive, heal, mend and pick things up, and they do not shoot through you.

**Modern weapons.** The game hands out [zz-modern-weapons](https://github.com/zees-games/zz-modern-weapons) (twenty-eight guns, blades and a grenade, each with a real CC0 or CC-BY model credited in its CREDITS.md); the maps, boxes, shop and stand-ins draw from it alone. zee-gs-weapons carries only its fists here (`ZeeWeaponPack.keep_only`); its toy blasters are not in the catalogue and an old id in data resolves to its modern successor.

There are ten maps: the **practice street** built into the game, and from [zombie-zone-maps](https://github.com/zees-games/zombie-zone-maps) the three-map **Blackout** exodus (Corner Shop, The Depot, The Pier) and six survival maps: **Westbrook High** (a school at night, twenty-one boarded doors and windows, for twelve), **Riverside Galleria** (a shopping mall with sixteen shops, a food court and eight ways in, for fourteen), **Harbor Park** (a ballpark under its floodlights: the concourse is theirs, the field is yours while the tunnels hold, for sixteen), **Relief Camp** (tents and trucks behind a plywood wall in the woods, for ten), **Parking Lot** and **Chapel Yard**. At the end of an exodus series or a survival map the players vote for what is next, and **M** opens the map list.

### Defibrillators

A defibrillator brings a dead teammate back where they lie. Pick one up (the world, a zombie's drop, or a spawner or shop with `kind: defib`), walk to the body and hold E: a charge bar fills while you stand still, then the shock revives them on a share of their health with a short shield. Taking a hit or drifting away cancels it and costs nothing. The server decides everything, so it works on a dedicated server. Each is a config key (cvar `zz_defib_<key>`, the start one is `zz_defib_start`):

| Key | Default | Meaning |
| --- | --- | --- |
| `start_defibs` | 0 | 1 to start each life with one |
| `defib_charge_seconds` | 4.0 | Hold time to charge |
| `defib_range` | 2.0 | Metres from the body |
| `defib_revive_fraction` | 0.4 | Share of maximum health they come back with |
| `defib_invulnerable_seconds` | 2.0 | Shield after the shock |
| `defib_charges` | 1 | Shocks per item. Any value from 1 |
| `defib_cooldown_seconds` | 8.0 | Recharge between shocks |
| `defib_max_body_age` | 60.0 | Seconds after death a body can be saved (0 never expires) |
| `defib_move_tolerance` | 0.6 | Metres the user may drift while charging |
| `defib_price` | 400 | Trader price (also a shelf defibrillator with no site price); 0 not sold |
| `defib_hear_range` | 25.0 | Metres from which others hear it charging (0 only the user) |

Drop odds are the `defib` entry under `items` in `cfg/addon/zombie_zone/drops.yml` (0 by default for ordinary kills, higher for specials). A map places one with an item `kind: "defib"`, and a spawner sells one with `kind: defib` and `data: {price: N}`. The mechanic's numbers live in gs-combat's `GSDefib`; `tests: ./game.sh test headless_defib`.

## Controls

| Key | Action |
| --- | --- |
| **WASD** / mouse | Move and look |
| **Space** | Jump |
| **Ctrl** | Duck |
| **Mouse 1** / **R** | Fire / reload |
| **Mouse 2** | Aim down the sights (hold) |
| **1**-**5** / mouse wheel | Weapons |
| **E** | Use, pick up, revive a friend (hold) |
| **F** | Shove |
| **G** | Medkit: on yourself, or on the friend you are looking at (hold) |
| **P** | Take pills (hold; a bottle each, up to `zz_pills_max`) |
| **N** | Give the friend you aim at a bottle of pills |
| **K** | Give the friend you aim at a medkit |
| **Q** | Throw the weapon in hand (server `sv_weapon_drop*`); an empty slot picks up a weapon in reach by itself, a full one swaps |
| **V** | Talk (voice) |
| **F5** | First or third person |
| **Tab** | Scoreboard (hold) |
| **H** | Help: the goal, the rules and every key as you have it bound |
| **Esc** | Menu: settings (every key above can be rebound), help, and leave |

Pills and medkits have their own slots. These are server settings:

| Setting | Default | What it does |
| --- | --- | --- |
| `zz_medkit_max` | 3 | Medkits a survivor holds at most. 0 = unlimited; a negative or non-numeric value is refused with an error |
| `zz_pills_max` | 4 | Bottles of pills a survivor holds at most. 0 = unlimited; a negative or non-numeric value is refused with an error |
| `zz_pills_seconds`, `zz_heal_range`, `zz_give_range` | see `cvarlist zz_` | How long taking pills takes, and how close you must be to heal or give |
| `zz_heal_others`, `zz_give_pills`, `zz_give_medkits` | see `cvarlist zz_` | Whether you can heal a friend, or hand them pills or a medkit |

The two limits are what the network messages have room for (`game/zz_consumables.gd`), so a value outside them is brought back inside. Taking damage, moving away or looking away cancels a heal.

## Running a server

Settings are cvars. Set them in the server's config, on the command line, or live from the console. Most of them take effect straight away; the ones about a map's layout take effect from the next map.

```
zz_difficulty 1                // 0 easy, 1 normal, 2 advanced, 3 expert
zz_friendly_fire 0.1           // a teammate's bullet as a share of what it does to a zombie, before difficulty
zz_max_incaps 2                // downs before the next one is death
zz_rescue_seconds 75           // seconds before a dead survivor is rescued beside the team (0 never)
zz_prestart_time 30            // survival: setup seconds before the first wave; no zombie exists until it ends (0 skips); zz_survival_warmup overrides it when 0 or more
zz_respawn_on_wave_end 1       // survival: the dead return as each breather begins
zz_timed_respawn 0             // 1: a dead survivor returns after a computed delay instead of the rescue clock (formula below)
zz_respawn_base 30             // timed respawn: base seconds
zz_respawn_min 8               // timed respawn: shortest delay
zz_respawn_max 90              // timed respawn: longest delay
zz_respawn_healthy_scale 0.5   // timed respawn: multiplier with the whole team up
zz_respawn_scarce_scale 2.0    // timed respawn: multiplier with nobody else up (linear between)
zz_respawn_per_wave 2          // timed respawn: seconds added per wave after the first
zz_respawn_difficulty_step 0   // timed respawn: delay fraction per difficulty step above normal (below it, less)
zz_respawn_protect 3           // timed respawn: seconds of invulnerability after returning
zz_start_grace 60              // seconds the start room holds the horde off unless somebody leaves it
zz_survive_seconds 480         // how long a survival map is held when the map does not say
zz_map_on_loss 0               // after a lost map: 0 play it again, 1 move on
zz_retries 2                   // times a lost map is played again before moving on
zz_commons 24                  // commons alive at once for one survivor
zz_commons_per_survivor 6      // and for each survivor more
zz_wanderers 0.55              // commons standing about a map, per 100 square metres
zz_mob_min 90                  // seconds between mobs, from
zz_mob_max 180                 // seconds between mobs, to
zz_mob_size 14                 // commons in a mob, for one survivor
zz_specials 2                  // specials alive at once for one survivor
zz_special_min 18              // seconds between specials, from
zz_special_max 40              // seconds between specials, to
zz_special_kinds ""            // which specials the director sends, comma separated (empty: all eleven)
zz_screamer_mob 10             // commons a screamer's scream sends at whoever it saw
zz_screamer_cooldown 20        // seconds between one screamer's screams
zz_crawler_grab_dps 6          // what a crawler's hold on an ankle does a second, on normal
zz_riot_shield 0.1             // share of a hit on a riot zombie's shield that gets through
zz_brute_min 300               // seconds between brutes, from (0 with zz_brute_max 0: never)
zz_brute_max 480               // seconds between brutes, to
zz_director 1                  // whether the build-up, peak and relax pacing runs
zz_sleepers 1                  // whether the maps' sleepers are there
zz_box_drops 1                 // whether zombies drop boxes
zz_box_common 0.04             // chance a common drops a box
zz_box_special 0.3             // chance a special drops a box
zz_gravity 20                  // metres per second squared, for everything
mp_teammate_passthrough 1      // shots and team-mates: 0 a team-mate is hit and blocks, 1 through one at the muzzle, 2 through every team-mate
bot_quota 4                    // players a round is kept at with bots; each person who joins replaces one
bot_quota_mode fill            // fill (as above), fixed (that many bots), per_player (that many per person) or off
bot_difficulty medium          // how the stand-ins aim and shoot: easy, medium, hard or nightmare
bot_reaction 0.3               // any single setting of the preset, e.g. seconds before a stand-in fires at a new zombie
zz_bots 1                      // 0 to turn the stand-ins off
```

**Setup time and respawns (survival).** A survival map starts with a setup stage of `zz_prestart_time` seconds (the HUD counts it down as "Get ready"): no zombie exists in it, not a sleeper or a wanderer, and the horde and the map's own zombies appear when the first wave begins. `zz_respawn_on_wave_end` brings the dead back beside the team as each breather begins. Timed respawn (`zz_timed_respawn 1`, off by default) replaces the slow rescue clock: a survivor who dies returns after `delay = (base + per_wave x (wave - 1)) x lerp(scarce_scale, healthy_scale, fraction_up) x (1 + difficulty_step x (difficulty - 1))`, clamped to `[min, max]`, where `fraction_up` is the share of the other survivors still alive when they died (a healthy team brings them back sooner, a collapsing one later), and they are invulnerable for `zz_respawn_protect` seconds. The formula is `ZzRespawn.delay` in `game/zz_respawn.gd`. Start-early-when-all-ready is not built.

Every dead body, a survivor's or a zombie's, drops as a ragdoll ([gs-player-char](https://github.com/gamespice-platform/player-char)); the server picks how each one goes down and everybody sees the same fall, and past the machine's limit (four in a browser) a zombie falls by its death animation instead. `sv_ragdoll 0` makes every death that animated or scripted fall with no physics, `sv_ragdoll_style` picks ragdoll, stiff, topple or hide, `sv_ragdoll_time` (6 here) and `sv_ragdoll_max` say how long and how many, and `sv_ragdoll_reactions` weights the falls (`limp`, `face_plant`, `crumple`, `headshot_launch`, `power_launch`; 0 turns one off).

**The trader, the navigation graph and the ambience.** Each survivor can start a map with points (`zz_start_points`) and spend them at a trader during the setup window (`zz_trader`, `zz_trader_when`, `zz_trader_despawn`): E near it opens a menu of weapons, grenades, ammo, supplies and deployable boxes, and the server prices and sells ([operators](docs/operators.md#the-trader-at-the-start)). A large map's navigation graph takes a minute or more to build, so a hosted game builds it off the frame (`zz_nav_threads` worker tasks, or `zz_nav_budget_ms` slices with 0), shows a percentage while the round waits to start, and keeps the finished graph in `user://nav_cache` (`zz_nav_cache`, on by default) for the next time. Each map plays a mood of creepy ambience under its sound (`zz_ambient`, `zz_ambient_volume`, `zz_ambient_frequency`, `zz_ambient_mood`); right mouse aims down the sights, with the numbers set in `cfg/addon/zee_weapons/ads.yml` and sent to every player.

Converted maps may carry moving doors and lifts, buttons, timers and counters, and hurt, teleport, push and gravity zones from the source map; the server runs them. Invisible clip boxes stop survivors and zombies but not bullets.

The bot cvars are the family's shared ones: how many is gs-server's `GSBotQuota`, how they aim and shoot is [gs-bot](https://github.com/gamespice-platform/bot)'s `bot_difficulty` and its `bot_*` settings (reaction, aim error and how fast it settles, turn speed, bursts and more; `bot_settings` lists them). The same names work at the console in solo, and `./game.sh -- --bot_difficulty hard` sets it at launch. `zz_min_players` still works and sets `bot_quota`, and `zz_bot_reaction` sets `bot_reaction`; both are deprecated.

`mp_teammate_passthrough` is the family's shared one from gs-combat, live from the next shot. At 2 a team-mate in the line never stops a shot; splash still reaches them.

```
zz_spectate_camera 0           // who somebody who is out may watch: 0 anybody, 1 their own side, 2 nobody
```

Console commands:

| Command | What it does |
| --- | --- |
| `zz_status` | What the map is doing: survivors, horde, director, objective |
| `zz_maps` | Every map, and any file that was refused and why |
| `zz_map <id>` | Play a map next, when this one ends |
| `zz_reload` | Read the map directory again (from the next map) |
| `zz_boxes` | Every box type and what it can do |
| `zz_net` | What the netcode is doing |
| `zz_say <text>` | Say something to everybody, as the server |

Admin commands, for seeing what happens (they need the `z` flag):

| Command | What it does |
| --- | --- |
| `zz_spawn <kind> [count]` | Spawn a zombie by your feet (or the team's): `common`, `leaper`, `strangler`, `bloater`, `ram`, `spitter`, `rider`, `brute`, `sleeper`, `screamer`, `crawler`, `riot` |
| `zz_box [type]` | Drop a box in front of you |
| `zz_mob [size]` | Send a mob now |
| `zz_panic [seconds]` | Mobs back to back |

## Writing a map

Maps are JSON documents. The format, and how to add one, is in [zombie-zone-maps](https://github.com/zees-games/zombie-zone-maps/blob/main/maps/README.md).

## Testing

`./game.sh test` checks that every script parses and then runs every suite:

| Suite | What it checks |
| --- | --- |
| `headless_run` | The game itself: the horde noticing, chasing and hitting, shots and headshots, downs and revives, borrowed health, the shove, every special, acid and fire, loot, every box outcome, objectives and gates, winning and losing, the stand-ins |
| `headless_maps` | Every map: it fits on the wire, every prop is known, every spawn has room, the zombies can reach everything that matters, every barricade is on the zombies' ground |
| `headless_net` | A client and a server in one process: zombies, downs, pins, loot, boxes, gates and the end of a map all reach the client |
| `dedicated` | The game as a real server runs it: the module, the console, a map played by stand-ins, the map vote, and a clean exit |
| `headless_survival` | Survival held each way (ten waves, the breather, days and nights, the clock), a wipe, a barricade torn down and mended, each big survival map played by a full team of stand-ins |
| `headless_config`, `headless_workbench`, `headless_mapcfg` | Settings, the workbench and per-map config |
| `headless_consumables`, `headless_defib`, `headless_downed`, `headless_stats` | Pills and medkits, defibrillators, downs, and the stats that are kept |
| `headless_weapons`, `headless_weapon_drop`, `headless_weapon_knife`, `headless_arsenal`, `headless_grenades` | Guns, dropping them, the knife, the arsenal and grenades |
| `headless_nav`, `headless_start`, `headless_buildonce`, `headless_prefetch`, `headless_packs` | The navigation graph, the start of a map, one-time builds, prefetching and content packs |
| `headless_phys_props` | A map's physics props and explosive barrels on both ends: shot, chained, walled off, pushed, torn down by a zombie, reset, and told to a joiner |
| `headless_propforce`, `headless_propcarry`, `headless_carry`, `headless_collide`, `headless_hazards`, `headless_box_effects` | Props, carrying things, collisions, map hazards and the boxes |
| `headless_classes`, `headless_mutant`, `headless_special_shapes`, `headless_mechanics`, `headless_look`, `headless_gait`, `headless_slide`, `headless_sprint`, `headless_ambience`, `headless_workshop` | Zombie kinds, the Mutant, movement, looking, ambience and the workshop |

`xvfb-run -a godot --path . res://tools/audio_probe.tscn` checks that the game actually makes a noise, which a headless run cannot.

## Built on

The addons in `addons/` come from the GameSpice platform: [gs-achievements](https://github.com/gamespice-platform/achievements), [gs-animation](https://github.com/gamespice-platform/animation), [gs-audio](https://github.com/gamespice-platform/audio), [gs-auth](https://github.com/gamespice-platform/auth), [gs-bot](https://github.com/gamespice-platform/bot), [gs-bot-record](https://github.com/gamespice-platform/bot-record), [gs-browser](https://github.com/gamespice-platform/browser), [gs-camera](https://github.com/gamespice-platform/camera), [gs-chat](https://github.com/gamespice-platform/chat), [gs-cloud](https://github.com/gamespice-platform/cloud), [gs-combat](https://github.com/gamespice-platform/combat), [gs-console](https://github.com/gamespice-platform/console), [gs-core](https://github.com/gamespice-platform/core), [gs-effects](https://github.com/gamespice-platform/effects), [gs-entity](https://github.com/gamespice-platform/entity), [gs-flashlight](https://github.com/gamespice-platform/flashlight), [gs-fx](https://github.com/gamespice-platform/fx), [gs-game](https://github.com/gamespice-platform/game), [gs-input](https://github.com/gamespice-platform/input), [gs-leaderboard](https://github.com/gamespice-platform/leaderboard), [gs-lighting](https://github.com/gamespice-platform/lighting), [gs-loadout](https://github.com/gamespice-platform/loadout), [gs-map](https://github.com/gamespice-platform/map), [gs-match](https://github.com/gamespice-platform/match), [gs-menu](https://github.com/gamespice-platform/menu), [gs-mobile](https://github.com/gamespice-platform/mobile), [gs-moderation](https://github.com/gamespice-platform/moderation), [gs-net](https://github.com/gamespice-platform/net), [gs-npc](https://github.com/gamespice-platform/npc), [gs-npc-ai](https://github.com/gamespice-platform/npc-ai), [gs-npc-ai-director](https://github.com/gamespice-platform/npc-ai-director), [gs-objective](https://github.com/gamespice-platform/objective), [gs-peer-to-peer](https://github.com/gamespice-platform/peer-to-peer), [gs-physics](https://github.com/gamespice-platform/physics), [gs-platform](https://github.com/gamespice-platform/platform), [gs-player](https://github.com/gamespice-platform/player), [gs-player-char](https://github.com/gamespice-platform/player-char), [gs-player-class](https://github.com/gamespice-platform/player-class), [gs-player-controller](https://github.com/gamespice-platform/player-controller), [gs-profile](https://github.com/gamespice-platform/profile), [gs-profiler](https://github.com/gamespice-platform/profiler), [gs-props](https://github.com/gamespice-platform/props), [gs-replay](https://github.com/gamespice-platform/replay), [gs-save](https://github.com/gamespice-platform/save), [gs-server](https://github.com/gamespice-platform/server), [gs-server-query](https://github.com/gamespice-platform/server-query), [gs-settings](https://github.com/gamespice-platform/settings), [gs-sim](https://github.com/gamespice-platform/sim), [gs-spawn](https://github.com/gamespice-platform/spawn), [gs-spectate](https://github.com/gamespice-platform/spectate), [gs-sql](https://github.com/gamespice-platform/sql), [gs-stats](https://github.com/gamespice-platform/stats), [gs-team](https://github.com/gamespice-platform/team), [gs-ui](https://github.com/gamespice-platform/ui), [gs-user](https://github.com/gamespice-platform/user), [gs-user-avatar](https://github.com/gamespice-platform/user-avatar), [gs-voice](https://github.com/gamespice-platform/voice), [gs-vote](https://github.com/gamespice-platform/vote), [gs-weapon](https://github.com/gamespice-platform/weapon), [gs-workbench](https://github.com/gamespice-platform/workbench).

Game-specific content packs: [fc-weapons](https://github.com/zees-games/fc-weapons), [natural-disasters](https://github.com/zees-games/natural-disasters), [zee-gs-weapons](https://github.com/zees-games/zee-gs-weapons), [zz-historical-monsters](https://github.com/zees-games/zz-historical-monsters), [zz-medieval-weapons](https://github.com/zees-games/zz-medieval-weapons), [zz-modern-weapons](https://github.com/zees-games/zz-modern-weapons), [zz-ply-class-pack](https://github.com/zees-games/zz-ply-class-pack). The SQLite records backend uses the [godot-sqlite](https://github.com/2shady4u/godot-sqlite) extension.

## More from Zee's Games

These games run on the same GameSpice addons as Zombie Zone. They are the best place to see what the platform can do.

| Game | What it is | Source |
| --- | --- | --- |
| [Fatal Contact](https://zeesgames.com/fatal-contact) | Fast first-person deathmatch with GunGame and classic Surf Deathmatch maps. | [game-fatal-contact](https://github.com/zees-games/game-fatal-contact) |
| [Airdrift](https://zeesgames.com/airdrift) | Bunny hop and surf timer runs with Source-style movement and leaderboards. | [game-airdrift](https://github.com/zees-games/game-airdrift) |
| [Playlot](https://zeesgames.com/playlot) | A physics sandbox: spawn props, NPCs and weapons and build whatever you like. | [game-playlot](https://github.com/zees-games/game-playlot) |
| [Hungario](https://zeesgames.com/hungario) | Steer a hungry monster, eat to grow and outlast everyone else. | [game-hungario](https://github.com/zees-games/game-hungario) |
| [Buses From Hell](https://zeesgames.com/buses-from-hell) | Survive one or more crazy bus drivers trying to run you over. | [mg-buses-from-hell](https://github.com/zees-games/mg-buses-from-hell) |
| [Smash Copter](https://zeesgames.com/smash-copter) | Stay on wobbly platforms while a cannon rains props down on you. | [mg-smash-copter](https://github.com/zees-games/mg-smash-copter) |
| [Hide n Seek](https://zeesgames.com/hide-n-seek) | Hide as yourself; every hider caught joins the hunt. | [game-hide-n-seek](https://github.com/zees-games/game-hide-n-seek) |
| [Prop Hunt](https://zeesgames.com/prop-hunt) | Disguise as furniture and keep still while blindfolded hunters search. | [game-prop-hunt](https://github.com/zees-games/game-prop-hunt) |
| [Murder Mystery](https://zeesgames.com/murder-mystery) | Everybody looks the same. One of them has a knife. | [game-murder-mystery](https://github.com/zees-games/game-murder-mystery) |
| [Deathrun](https://zeesgames.com/deathrun) | Run a trap-filled course while the activators press every button they have. | [game-deathrun](https://github.com/zees-games/game-deathrun) |
| [Wipeout](https://zeesgames.com/wipeout) | Obstacle courses over water: sweeper arms, big balls and a fight at the finish. | [mg-wipeout](https://github.com/zees-games/mg-wipeout) |
| [Dangerous Delivery](https://zeesgames.com/dangerous-delivery) | Haul loads up mountain roads with no guard rails. Riskier runs pay more. | [mg-dangerous-delivery](https://github.com/zees-games/mg-dangerous-delivery) |
| [Look At Me](https://zeesgames.com/look-at-me) | Two dark houses, fifty levels, and witches walking every room. | [mg-look-at-me](https://github.com/zees-games/mg-look-at-me) |

Every game, its maps and its servers: [zeesgames.com](https://zeesgames.com).

## Documentation

- [`docs/ambience-audit.md`](docs/ambience-audit.md): python3 -I tools/audit_ambience.py --md docs/ambience-audit.md measures every file of gs-audio's stock/moods/ with ffmpeg (ebur128 loudness and...
- [`docs/comment-notes.md`](docs/comment-notes.md): The longer reasoning that used to sit above code in the files below, kept here when the comment was cut to its summary.
- [`docs/design.md`](docs/design.md): The decisions behind the rules in CLAUDE.md: the netcode split, the zombies' ground, the director, downs, boxes, weapon packs, stand-ins, the HUD,...
- [`docs/history.md`](docs/history.md): Bug stories worth keeping because the bug could come back.
- [`docs/hud-judge-brief.md`](docs/hud-judge-brief.md): The HUD spec the visual judge reads first (gs_game_visual_judge.sh --shots ...
- [`docs/hud-loadout.md`](docs/hud-loadout.md): GSLoadoutBar (gs-ui hud/gs_loadout_bar.gd, a GSHudPiece, API 26; promoted from this game on 2026-11-26) draws one horizontal row of slots, with...
- [`docs/not-yet.md`](docs/not-yet.md): What this game does not do yet, each with where the detail is.
- [`docs/operators.md`](docs/operators.md): Everything here is configuration.
- [`docs/soak.md`](docs/soak.md): ./game.sh soak [map] [minutes] runs tools/soak.tscn: the map's team of stand-in survivors (survivors in the map document; --bots N overrides)...
- [`docs/survival.md`](docs/survival.md): Survival maps: the schedule, the breather, barricades, team size, the light by day, the crowd's cost, and ten waves played and tuned.
- [`docs/visual-qa.md`](docs/visual-qa.md): Zombie Zone's use of the family's visual QA loop.
- [`docs/zombies.md`](docs/zombies.md): The animated zombie models: where they come from, rigs, what a special wears, how it moves and falls, what a horde costs.

## Status

- This game is still a big work in progress and in development. A lot of it works, but it is not ready for general release or use yet.
- [GameSpice](https://gamespice.net) and the games together are now over 1.5 million lines of code as a whole. There is a lot to it, and that is a big part of why things take time.
- It is developed by one person right now, [gamemann](https://github.com/gamemann).
- Expect rough edges, crashes and breaking changes.
- Report problems on the [issue tracker](https://github.com/zees-games/game-zombie-zone/issues).

## Credits

Each kit's licence is next to its files. `sounds/CREDITS.md`, `sounds/real/CREDITS.md`, `assets/surfaces/CREDITS.md` and `addons/gs_audio/stock/moods/CREDITS.md` list every file with URL, author and licence.

| Asset | Author / source | License | Where |
| --- | --- | --- | --- |
| Godot Engine logo (boot splash) | Andrea Calabró, [godotengine.org](https://godotengine.org/press/) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | `branding/splash.png` |
| Zombies (three zombies, four survivors turned zombies) and survivors | [Quaternius](https://quaternius.com), [Zombie Apocalypse Kit](https://quaternius.com/packs/zombieapocalypsekit.html), simplified and recoloured by `tools/build_zombie_models.py` | CC0 | gs-player-char |
| Special zombie bodies (`brute`, `bloater`, `strangler`, `spitter`, `sleeper`, `screamer`) | Made for this game on the Quaternius CC0 kit's rig, clips and base meshes (`art-src/zombie_specials.py`: procedural gear, procedurally baked albedo and normal maps) | MIT (kit parts CC0) | `art-src/` |
| Construction-worker zombie gear, sentry turret | Made for this game (`art-src/zombie_worker.py`, `art-src/turret.py`) | MIT | `art-src/` |
| Realistic common infected | [Male City Zombie](https://opengameart.org/node/111870), OpenGameArt; decimated and rigged by `art-src/zombie_city.py` | CC0 | `art-src/` |
| Walking-dead commons (`gent`, `cop`, `punk`, `convict`) | [Animated Zombie Characters Walking Dead loop](https://sketchfab.com/3d-models/animated-zombie-characters-walking-dead-loop-8088449c35634de18cbf531c58544f26) by LasquetiSpice, modified | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | `art-src/zombie_sketchfab.py` |
| `hazmat` common | [Zombie Hazmat](https://sketchfab.com/3d-models/zombie-hazmat-49b3b4307f6a4d2386fdb02354158d04) by LxNazarov, modified | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | `art-src/zombie_sketchfab.py` |
| `walker` common | [Zombie Walk Test](https://sketchfab.com/3d-models/zombie-walk-test-165fd9342c364216bfdd8c2f1102223c) by OSCAR CREATIVO, modified (scoreboard header names the authors) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | `art-src/zombie_sketchfab.py` |
| Defibrillator | [Defibrillator (Low Poly)](https://sketchfab.com/3d-models/defibrillator-low-poly-54d46d07faab45778b10304fbc9debc3) by yellowbeebee, scaled and re-pivoted | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | `assets/defib/LICENSE-defibrillator.txt` |
| The Mutant | [Buff Mutant 2.0](https://sketchfab.com/3d-models/buff-mutant-20-8933f1f4a728486e8bcbe09714b842be) by Zeldrix, re-rigged and split | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | `art-src/mutant.py` |
| The oil monster | [Scary, Lovcraftian, Toothy, Oil-monster](https://sketchfab.com/3d-models/scary-lovcraftian-toothy-oil-monster-7b89564025b94fceb3153668f538f8f5) by lealeelu, modified | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | `art-src/oil_monster.py` |
| Oil monster teeth | [Tooth and spike collection](https://blendswap.com/blend/12455) by mStuff | CC0 | `art-src/oil_monster.py` |
| Cars, street furniture, crates, gravestones, furniture, shop fittings, first-person arms | Kenney: Car Kit, Retro Urban Kit, City Kit (Roads), Survival Kit, Graveyard Kit, Nature Kit, Furniture Kit, Mini Market, Blocky Characters ([kenney.nl](https://kenney.nl)) | CC0 | each kit's licence |
| Zombie moans | [Darsycho](https://opengameart.org/content/zombie-moans) and [ianzazz](https://opengameart.org/content/zombie-noises-and-moans), OpenGameArt; specials' voices are made from them | CC0 | `sounds/CREDITS.md` |
| Recorded zombie, special, Mutant and gore sounds | OpenGameArt packs by artisticdude, ArcadeParty, saturn91, Darsycho, rubberduck, Ogrebane, StarNinjas, trazzz123, Zane Little, Eldritch Grim, qubodup and EZduzziteh; Freesound sounds by OwNathan, ArriGD, JollyGreenZ, perrybassin, GaryQ, jacksonacademyashmore, velcronator, MostyXS, michael_grinnell, elliott.klein, FlashTrauma and harrisonlace | CC0 | `sounds/real/CREDITS.md` |
| Zombie Pain | [Zombie Pain](https://opengameart.org/content/zombie-pain) by Vinrax | [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/) | `sounds/real/CREDITS.md` |
| Other sounds and music | Freesound authors (tbrook, LukaCafuka, torn.rugged.audio.35, MVMTech, xkeril, Blankened, zmobie, vhschool2019, deleted_user_2104797, Kinoton, newagesoup, denalwa and those of gs-audio's stock), cleytonkauffman, indieteur, faxcorp; the voiced call-outs by Kenney | CC0 | `sounds/CREDITS.md` |
| Weapons | [zee-gs-weapons](https://github.com/zees-games/zee-gs-weapons) and the recommended [zz-modern-weapons](https://github.com/zees-games/zz-modern-weapons) (Kenney's Blaster, Weapon, Survival and Food Kits; kitbashed guns use parts of Quaternius' [Ultimate Low Poly Guns Pack](https://opengameart.org/content/low-poly-guns-pack)) | CC0 | `assets/low-poly-guns/LICENSE.txt` |
| Modern weapons | [zz-modern-weapons](https://github.com/zees-games/zz-modern-weapons): M4 by SpatialNeglect (Mateusz Woliński), Sniper by DJMaesen, Ka-Bar knife by vitvitskyi, SMG-M32 by Frostoise, M69 grenade by Riley Lewand, Colt Python by HYQQM, MP5, SPAS 12 and AK-47 by quick_loop, M249 by Kendrick Russell, M14 by Ecler, M79 by denis1.eremin, SCAR-H by notcplkerry, Bren 2 by D_U, Glock 17 by Friendly, Desert Eagle by ELIZION, P90 by TastyTony, AA-12 by Jawa, RPG-7 by Tactical_Beard (Sketchfab) | CC BY 4.0 | that repo's `CREDITS.md` |
| Modern weapons, public domain | VSS Vintorez by Arms Museum, P35 pistol and shotgun by Virtual Museums of Małopolska (Sketchfab), machete from Poly Haven (Ulan Cabanilla) | CC0 | that repo's `CREDITS.md` |
| Walls, floors, roads, roofs | [ambientCG](https://ambientcg.com) (Lennart Demes and contributors): Concrete047A, Concrete034, PaintedPlaster017, Bricks097, Tiles107, Tiles074, WoodFloor041, Planks039, Asphalt012, Metal063, CorrugatedSteel009, Grass004, Ground037, each at `https://ambientcg.com/view?id=<name>` | CC0 | `assets/surfaces/CREDITS.md` |
| Fallback textures (carpet, lockers, hedges, rubber) | Kenney, Prototype Textures | CC0 | `assets/` |
| Glass, water, lines | Drawn in code | none | in code |
| Footsteps | Kenney, Impact Sounds | CC0 | `addons/gs_audio/stock/CREDITS.md` |
| Ambience under each map (eight moods) | 51 recordings from OpenGameArt, normalised and looped with ffmpeg | CC0 | `addons/gs_audio/stock/moods/CREDITS.md` |
| Toys (barrels, tyres, balls, a bowling set) | [gs-props](https://github.com/gamespice-platform/props), drawn in code; recorded sounds | CC0 | `sounds/CREDITS.md` |

If you made one of these assets and want it removed, open an issue.

## License

MIT. See [LICENSE](LICENSE). The Kenney and Quaternius art and the OpenGameArt sounds are CC0, which is public domain.
