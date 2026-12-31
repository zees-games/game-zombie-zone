extends GSNetMessage

const ZzEvents := preload("zz_events.gd")

## Anything the authority tells a client that is not a snapshot. Reliable, to clients.

const NAME := &"zz.event"
## Room for 128 kinds: PROPS is the 65th, and in 6 bits it went out as HELLO.
## It was 5 bits while [enum ZzEvents.Kind] grew to 34, so HURT (32) and
## AMMO (33) went out as kinds 0 and 1, HELLO and MAP, from the first commit: an online
## survivor was never shown which way a hit came from, and each hit re-ran HELLO's decoder
## on the wrong bytes. headless_net checks the enum fits ([method fits]).
const KIND_BITS := 7
## Room for the largest MAP a reader accepts ([constant ZzEvents.MAP_BYTES]) and its length.
## It was 4096, and a body past the cap is read as EMPTY with no error: game-hide-n-seek's
## hs_park grew to 4100 bytes with its toys and every delivered client got a MAP of nothing and
## built no map. headless_net round-trips a MAP of the largest size through this message.
const MAX_BODY := ZzEvents.MAP_BYTES + 8

var _kind_limit: int = ZzEvents.Kind.size()
var kind: int = 0
var body: PackedByteArray = PackedByteArray()


## [b]Built with [code]new(kind, body)[/code], and this file does not preload itself.[/b]
## It used to, for a typed [code]static func of() -> ZzEvent[/code] factory. A script that
## [code]extends GSNetMessage[/code] and preloads ITSELF, first loaded from a module a
## running [GSServer] loads at runtime — which is how every deployed server loads this
## game — leaks the whole script graph at exit on Godot 4.7.2. Measured in
## mg-buses-from-hell (8ed866c) with a two-line reproduction. The registry decodes with a
## bare [code]new()[/code], which is why both arguments default.
func _init(p_kind: int = 0, p_body: PackedByteArray = PackedByteArray()) -> void:
	kind = p_kind
	body = p_body


@warning_ignore("native_method_override")
func _type_name() -> StringName:
	return NAME

## Whether every [enum ZzEvents.Kind] fits in [constant KIND_BITS]. What a check reads.
static func fits() -> bool:
	return ZzEvents.Kind.size() <= (1 << KIND_BITS)

func _to_string() -> String:
	return "ZzEvent(%s, %d bytes)" % [ZzEvents.kind_name(kind), body.size()]
