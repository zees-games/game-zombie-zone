<p align="right"><a href="README.md">← Back to docs</a></p>

# Visual QA

Zombie Zone's use of the family's visual QA loop. The loop (three views at 60 fps, sheets and clips, the report, posting, the defect checklist, notes until clean) is written down once in gs-game's `docs/visual-qa.md`, and its driver, shot and post tools are gs-game's (`addons/gs_game/tools/gs_game_visual_qa*.sh`). This page says only what is different here. The question for every clip is: **does this look like a real game?**

## Capture

Run as gamedev from the checkout or a `~/wt` worktree:

```
bash addons/gs_game/tools/gs_game_visual_qa.sh --shot tools/visual_qa_shot.sh [--fresh all|zz_m4,zombie_common] -- \
    [--only zz_m4,zz_glock|all|all:K/N|none] [--clips idle,fire] [--avatar] [--zombies common,brute|all]
```

- Items are `ZzWeapons` ids (`zz_m4`, `zz_glock`, `zz_bat`; `all` is `ZzWeapons.offered_defs()`), held in turn with the carry weight limit off. Each one's clips: idle, draw (from the knife, or the pistol for a melee weapon), sprint, ads, fire (trigger held 0.8 s), reload (3.2 s), inspect, shove (the shove key's 0.1 s, every weapon), carry (a walk into a sprint and a stop: the `tp`/`op` carry strip). Melee and thrown weapons have no ads or reload. The first-person view is the game's own: the client camera's FOV, view model, arms and map light, sampled every drawn frame.
- `--avatar` adds the survivor's locomotion with the M4 held, driven through the real input actions: walk, strafe, run, crouch, jump, downed (the game's `_go_down`, a crawl, `_revive`), heal (hurt to 40 % with a medkit, the heal key held) (item `avatar`); then each of the six skins (`ZzAvatars.SKINS`) idle and walking (item `skin_a` and so on).
- `--zombies` plays every infected kind (`all` is the fourteen `ZzPacks.RESERVED` kinds) on a bare grey stage: idle, walk, run, attack, stagger, strike_down, flinch (hit at 0.4 s and 1.1 s), die (limp at 0.4 s), plus every Anim the kind's own brain sets (`KIND_CLIPS`: the common's shamble, feed, sit; the leaper's crouch, leap, pin; and so on). Item `zombie_<kind>`.
- `tools/visual_qa.gd` is its own capture scene, not a `GSGameVisualQaCapture`: the survivor is staged in the real offline client, which needs awaited setup (client start, world draw, weapon switch over physics ticks) that the capture class's synchronous `_build`/`_stage` hooks cannot wait on. Its outside views are the shared `GSGameVisualQaViews`, as FC's are. One process cannot hold both the client and the stage, so `tools/visual_qa_shot.sh` runs gs-game's shot twice, once for the survivor and once with `--zombies`.

| | survivor | infected |
|---|---|---|
| `fp` | the client's own camera: arms and view model, your own body left out | the victim's eye, 1.8 m in front at 1.6 m |
| `tp` | behind-right of your body, which the client hides in first person and the capture poses and shows (`ZzPlayer.present_body`) | behind-right |
| `op` | an opponent 4 m in front at eye height | the same |

`--only all:K/N` runs the K-th of N slices of the weapon list, so the full matrix can be sharded across the GPU boxes (full coverage = `all:1/4`..`all:4/4`, plus `--only none --avatar` and `--only none --zombies all`). `tools/visual_qa_shot.sh` passes `--zz-director-enabled=false --zz-wanderer-density=0 --zz-escape-grace-seconds=600 --zz-survival-warmup-seconds=300` so no horde disturbs a clip.

Output is the shared layout under `screenshots/visual_qa/`. Every frame's numbers are an `ANIMFRAMES {json}` line in `capture.log`. Post with `bash addons/gs_game/tools/gs_game_visual_qa_post.sh <review-key> --variant before|after [--only zz_m4,zombie_common] [--clips fire] [--fails]`.

## The metrics

| Metric | Fails when |
|---|---|
| view pop | a view-model part (hand, arm, weapon piece) jumps more than 0.04 m per 1/30 s in the eye's frame (0.09 m in a fire clip, where a shot kicks by design), and at least 2.5 times both neighbouring frames' moves: a draw, aim or reload is fast but smooth, a pop is one frame's jump. A frame where the wall retract moved is not judged. |
| weapon hidden | the weapon is not shown for more than 3 frames at 30 fps (scaled to `--fps`), outside a draw; not judged for fists |
| bone_pop, floor, slide | gs-core's `GSClipMetrics` on the third-person body, with `tools/filmstrip_thresholds.json`. An infected's foot slide is judged for the common one only: the stage moves every kind at the common pace, so a special's slide is printed as a note. A dead infected is not judged on floor contact: it lies down. |

Each frame's line has `hop` (the largest part move, `part` names it), `shown`, `wall`, and the muzzle and weapon in camera space (x right, y up, -z ahead). A muzzle that sits off the barrel or a weapon that jumps shows up in those fields.

## Where a fix lives

ZZ owns the client's presentation (`game/zz_client*.gd`), the infected's views and bodies (`npcs/zz_zombie_view.gd`, `npcs/zz_zombie_body.gd`, `assets/zombies/`) and its weapon defs (`game/zz_weapons.gd`). Fixes elsewhere get a nightly item with the clip, the frame numbers and the sheet:
- the view model, weapon poses and the held world gun and its flash (`ZeeWorldModel`): zee-gs-weapons;
- the weapon art: zz-modern-weapons;
- the figure, arms, grip and hold pose: gs-player-char.

## The scene matrix

`tools/scene_matrix.preset.json` lists what ZZ uses: the 28 modern-pack weapons and fists by every clip (melee and thrown ones waive ads and reload), the survivor's locomotion and states, the six skins, and each of the fourteen infected kinds by the Anims its brains set (`npcs/zz_zombie_brain*.gd` for all, `addons/zz_mutants/brains/<kind>.gd` and `npcs/zz_common_brain.gd` for each). `bash addons/gs_game/tools/gs_game_scene_matrix.sh` runs `tools/visual_qa.gd --list`, writes `tools/scene_matrix.json` and exits 0 only when every pair is planned or waived (gs-game's `docs/visual-qa.md`, "The scene matrix"). A new Anim in a brain or a new weapon fails it until `tools/visual_qa_plan.gd` (the lists the capture and `--list` share) has it.
