extends GSNetMessage

const ZzEvents := preload("zz_events.gd")

## Anything a client asks the authority for. Reliable, rare, to the server only.
##
## [b]None of these is a per-tick intent.[/b] Firing is a BUTTON, because it has to be
## ordered against the movement it was made with; this is for the other kind — "my world
## exists", "I am ready", "I want to watch somebody else" — each of which
## happens once and must not be lost. Nothing here carries a position: the
## server already has the player's eyes and casts any ray from them.

const NAME := &"zz.request"
const KIND_BITS := 4
const MAX_BODY := 256

var _kind_limit: int = ZzEvents.Ask.size()
var kind: int = 0
var body: PackedByteArray = PackedByteArray()


## [b]Built with [code]new(kind, body)[/code], and this file does not preload itself.[/b]
## It used to, for a typed [code]static func of() -> ZzRequest[/code] factory. A script that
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

## Whether every [enum ZzEvents.Ask] fits in [constant KIND_BITS]. What a check reads: the writer
## masks a value to its field, so a kind past it goes out as a smaller one and nothing errors.
static func fits() -> bool:
	return int(ZzEvents.Ask.values().max()) < (1 << KIND_BITS)

func _to_string() -> String:
	return "ZzRequest(%s, %d bytes)" % [ZzEvents.ask_name(kind), body.size()]
