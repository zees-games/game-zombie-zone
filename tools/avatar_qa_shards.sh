#!/usr/bin/env bash
# The shards of Zombie Zone's Avatar QA pass (tools/avatar_qa_shot.sh runs it whole): one line each, NAME then the capture
# arguments, read by Nightly's avatar-qa.sh, which runs every shard as its own heavy job on a GPU box through
# gs_game_qa_nightly.sh --shard. The full pass is ~570 clips, past the 3500 s capture timeout and heavy's 45 min cap; a shard is
# 10 to 70 clips. Together the shards are exactly `--avatar --zombies all` plus every weapon:
#   weapons-K   the Kth eighth of every weapon (--only all:K/8, ~35 clips, under 35 min), the survivor's view model and third-person body
#   avatar      the survivor's locomotion and states, and every skin
#   zombie-KIND each built-in infected kind (read from tools/visual_qa_plan.gd, so a new kind gets its own shard)
#   zombie-packs  every monster an installed pack adds (zz_historical_monsters: parasite_host, zhm_*)
set -euo pipefail
cd "$(dirname "$0")/.."
for k in 1 2 3 4 5 6 7 8; do echo "weapons-$k --only all:$k/8"; done
echo "avatar --only none --avatar"
kinds=$(sed -n '/^const ZOMBIE_KINDS/,/^[^\t]*\]$/p' tools/visual_qa_plan.gd | grep -o '&"[a-z_0-9]*"' | tr -d '&"')
[[ -n $kinds ]] || { echo "avatar_qa_shards.sh: no ZOMBIE_KINDS in tools/visual_qa_plan.gd" >&2; exit 1; }
for kind in $kinds; do echo "zombie-$kind --only none --zombies $kind"; done
echo "zombie-packs --only none --zombies packs"
