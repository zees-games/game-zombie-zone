#!/usr/bin/env bash
# The Nightly Performance tab's contract for this game: tools/perf.sh --platform native|web --role client|server [--bots N] [--map M]
# [--duration S] [--out report.json]; one perf report v1 out. See addons/gs_game/tools/gs_game_perf.sh for the modes and exit codes.
export PERF_GAME=zz
export PERF_SERVER_SCENE=res://tools/server_probe.tscn
export PERF_SERVER_BOTS_ARG='--n=%d'
export PERF_SERVER_MAP_ARG='--map=%s'
# tools/hotpath_capture.py (gs-profiler): the game's own tick with its native lanes, horde up before the window.
export HOTPATH_WARMUP=75
export HOTPATH_ARGS='--ship --seconds=150'
exec bash "$(dirname "$0")/../addons/gs_game/tools/gs_game_perf.sh" "$@"
