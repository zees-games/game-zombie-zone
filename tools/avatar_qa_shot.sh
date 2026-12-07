#!/usr/bin/env bash
# Zombie Zone's avatar QA capture (docs/visual-qa.md, "Avatar, animation and view-model checks"), run by Nightly's "Avatar QA"
# schedule through gs-game's gs_game_qa_nightly.sh: the survivor (every skin, the weapon view model and the third-person body)
# and all infected kinds, each clip with the shared avatar_*, smooth_* and vm_* rows (tools/visual_qa.gd adds them to its verdicts).
#   bash addons/gs_game/tools/gs_game_qa_nightly.sh --shot tools/avatar_qa_shot.sh --item fc-test-scenes-all-1
# A shard (tools/avatar_qa_shards.sh) names its own part with --only, --avatar and --zombies; without --only it is the whole pass.
[[ " $* " == *" --only "* ]] && exec bash "$(dirname "$0")/visual_qa_shot.sh" "$@"
exec bash "$(dirname "$0")/visual_qa_shot.sh" --avatar --zombies all "$@"
