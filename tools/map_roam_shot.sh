#!/usr/bin/env bash
# The on-box half of tools/map_roam.sh (gpu.sh runs only a game's tools/*.sh).
cd "$(dirname "$0")/.." || exit 2
exec bash addons/gs_game/tools/gs_game_visual_qa_shot.sh --script tools/map_roam.gd --out screenshots/map_roam --fps 5 \
  --keep '^ROAM|map_roam:' -- "$@"
