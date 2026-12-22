#!/usr/bin/env bash
# Map roam (addons/gs_game/tools/gs_game_map_roam.sh has the options). The drawn worlds read shared art from .stores/{model,pbr}-library, which
# gs-bootstrap links into a full checkout; a worktree lacks them, so they are linked from the checkout zombie-zone-maps is in (ZZ_STORES).
cd "$(dirname "$0")/.." || exit 2
stores=${ZZ_STORES:-/home/gamedev/godot/zombie-zone-maps/.stores}
for s in model-library pbr-library; do
  [[ -e .stores/$s || ! -d $stores/$s ]] || { mkdir -p .stores && ln -s "$stores/$s" ".stores/$s"; }
done
exec bash addons/gs_game/tools/gs_game_map_roam.sh "$@"
