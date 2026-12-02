extends Node

## The bench's PERF line carries the GPU-memory keys: tools/bench.gd calls GSGameGpuMem.merge_into exactly once
## (a second copy is dead weight, none means the VRAM numbers silently vanish), and merging into a PERF dictionary adds the three keys.

func _ready() -> void:
	var failed := 0
	var src := FileAccess.get_file_as_string("res://tools/bench.gd")
	var calls := src.count("GSGameGpuMem.merge_into(")
	var ok := calls == 1
	print("  %s  tools/bench.gd calls GSGameGpuMem.merge_into %d time(s), want 1" % ["ok  " if ok else "FAIL", calls])
	failed += 0 if ok else 1
	var perf := {"p50_ms": 1.0}
	GSGameGpuMem.merge_into(perf)
	ok = perf.has("texture_mb") and perf.has("video_mb") and perf.has("buffer_mb") and perf["p50_ms"] == 1.0
	print("  %s  merge_into adds texture_mb, video_mb, buffer_mb and keeps the rest" % ["ok  " if ok else "FAIL"])
	failed += 0 if ok else 1
	print("%d failed" % failed)
	get_tree().quit(1 if failed > 0 else 0)
