extends CanvasLayer

## Blood on your eyes when something claws you: up to [constant SPOTS] splashes drawn by one shader toward
## the screen's edges, fading out. Hidden and not processing while there is none.

const SPOTS := 6
const HOLD_SECONDS := 1.2
const FADE_PER_SECOND := 0.45
const SHADER := '''shader_type canvas_item;
uniform vec4 spots[6];
uniform float aspect = 1.78;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
	vec2 at = vec2(UV.x * aspect, UV.y);
	float cover = 0.0;
	for (int n = 0; n < 6; n++) {
		if (spots[n].w <= 0.0) { continue; }
		vec2 d = at - vec2(spots[n].x * aspect, spots[n].y);
		float r = spots[n].z;
		float far = length(d) / r;
		if (far > 2.2) { continue; }
		float ragged = noise(d * 38.0 + float(n) * 7.0) * 0.55 + noise(d * 11.0 + float(n)) * 0.8;
		float body = smoothstep(1.0, 0.75, far + ragged - 0.6);
		float drops = smoothstep(0.74, 0.8, noise(d * 55.0 + float(n) * 13.0)) * smoothstep(2.2, 1.0, far);
		cover = max(cover, max(body, drops) * spots[n].w);
	}
	float thick = noise(at * 23.0);
	COLOR = vec4(mix(vec3(0.24, 0.0, 0.0), vec3(0.52, 0.02, 0.01), thick), cover * (0.66 + 0.24 * thick));
}
'''

var _rect := ColorRect.new()
var _paint := ShaderMaterial.new()
var _spots := PackedVector4Array()
var _ages := PackedFloat32Array()
var _next := 0


## Splashes [param hud]'s screen for a hit of [param amount], adding the layer under the HUD on the first.
static func splatter(hud: CanvasLayer, amount: float) -> void:
	var blood := hud.get_node_or_null(^"Blood")  # perf-lint: allow node_lookup once per hit taken
	if blood == null:
		blood = new()
		blood.name = "Blood"
		blood.layer = hud.layer - 1
		hud.add_child(blood)
	blood.add_hit(amount)


func _init() -> void:
	var shader := Shader.new()
	shader.code = SHADER
	_paint.shader = shader
	_rect.material = _paint
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_rect)
	var _sized := _spots.resize(SPOTS)
	var _aged := _ages.resize(SPOTS)
	visible = false
	set_process(false)


func add_hit(amount: float) -> void:
	var weight := clampf(amount / 25.0, 0.0, 1.0)
	# Toward an edge, so the middle of the screen stays readable.
	var around := Vector2.from_angle(randf() * TAU)
	around /= maxf(absf(around.x), absf(around.y))
	var at := Vector2(0.5, 0.5) + around * randf_range(0.34, 0.48)
	_spots[_next] = Vector4(at.x, at.y, lerpf(0.09, 0.2, weight), 1.0)
	_ages[_next] = 0.0
	_next = (_next + 1) % SPOTS
	var size := get_viewport().get_visible_rect().size
	_paint.set_shader_parameter(&"aspect", size.x / maxf(size.y, 1.0))
	_paint.set_shader_parameter(&"spots", _spots)
	visible = true
	set_process(true)


# hot: only while there is blood on the screen
func _process(delta: float) -> void:
	var showing := false
	for index in SPOTS:
		var spot := _spots[index]
		if spot.w <= 0.0:
			continue
		_ages[index] += delta
		if _ages[index] > HOLD_SECONDS:
			spot.w = maxf(spot.w - FADE_PER_SECOND * delta, 0.0)
			_spots[index] = spot
		showing = true
	_paint.set_shader_parameter(&"spots", _spots)  # perf-lint: allow dynamic_call only while blood shows
	if not showing:
		visible = false
		set_process(false)
