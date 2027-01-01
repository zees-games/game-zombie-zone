extends Timer

## Wakes a sleeping box with nothing under it. A body does not wake when what holds it up is
## destroyed or taken away, and the awake cap can stop one mid-air; twice a second is often enough
## to catch both without any per-tick work.

const SECONDS := 0.5

func _init(crates: RefCounted) -> void:
	name = "BoxSettle"
	wait_time = SECONDS
	autostart = true
	var _t: int = timeout.connect(GSSimStatic.of(&"GSSimZzTicks", &"settle_crates").bind(crates))
