extends Control
class_name PersonaShardBackground

@export var angle_deg: float = UITheme.GLOBAL_ANGLE_DEG:
	set(v):
		angle_deg = v
		queue_redraw()
		_update_shader_params()

@export var cyan_slash_width: float = 8.0:
	set(v):
		cyan_slash_width = v
		queue_redraw()

var _halftone: ColorRect
var _vignette: ColorRect

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = -100
	z_as_relative = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	offset_left = 0
	offset_top = 0
	offset_right = 0
	offset_bottom = 0
	resized.connect(_on_resized)
	_ensure_overlays()
	_sync_to_viewport()
	_update_shader_params()
	_debug_print_boundaries()

func _on_resized() -> void:
	_sync_to_viewport()
	queue_redraw()

func _sync_to_viewport() -> void:
	var vp := get_viewport_rect().size
	if vp.x > 0 and vp.y > 0:
		set_anchors_preset(Control.PRESET_TOP_LEFT)
		position = Vector2.ZERO
		size = vp
	for overlay: ColorRect in [_halftone, _vignette]:
		if overlay == null:
			continue
		overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
		overlay.offset_left = 0
		overlay.offset_top = 0
		overlay.offset_right = 0
		overlay.offset_bottom = 0

func _ensure_overlays() -> void:
	if _halftone == null:
		_halftone = ColorRect.new()
		_halftone.name = "HalftoneOverlay"
		_halftone.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_halftone.z_index = -100
		_halftone.z_as_relative = false
		_halftone.set_anchors_preset(Control.PRESET_FULL_RECT)
		_halftone.material = ShaderMaterial.new()
		(_halftone.material as ShaderMaterial).shader = _build_halftone_shader()
		add_child(_halftone)
	if _vignette == null:
		_vignette = ColorRect.new()
		_vignette.name = "VignetteOverlay"
		_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_vignette.z_index = -100
		_vignette.z_as_relative = false
		_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
		_vignette.material = ShaderMaterial.new()
		(_vignette.material as ShaderMaterial).shader = _build_vignette_shader()
		add_child(_vignette)

func _update_shader_params() -> void:
	if _halftone != null and _halftone.material is ShaderMaterial:
		var m := _halftone.material as ShaderMaterial
		m.set_shader_parameter("angle_deg", angle_deg)
		m.set_shader_parameter("cell_size", 14.0)
		m.set_shader_parameter("dot_alpha", 0.06)
		m.set_shader_parameter("stripe_alpha", 0.05)
		m.set_shader_parameter("stripe_speed", 0.02)
		m.set_shader_parameter("stripe_spacing", 28.0)

func _boundary_x(x_mid: float, y: float, h: float, t: float) -> float:
	return x_mid + (h * 0.5 - y) * t

func _band_poly(x_left_mid: float, x_right_mid: float, w: float, h: float, t: float) -> PackedVector2Array:
	var ext := 40.0
	var top := -ext
	var bottom := h + ext
	var left_pad := -ext
	var right_pad := w + ext
	var tlx: float
	var blx: float
	var trx: float
	var brx: float
	if is_nan(x_left_mid):
		tlx = left_pad
		blx = left_pad
	else:
		tlx = _boundary_x(x_left_mid, top, h, t)
		blx = _boundary_x(x_left_mid, bottom, h, t)
	if is_nan(x_right_mid):
		trx = right_pad
		brx = right_pad
	else:
		trx = _boundary_x(x_right_mid, top, h, t)
		brx = _boundary_x(x_right_mid, bottom, h, t)
	return PackedVector2Array([
		Vector2(tlx, top),
		Vector2(trx, top),
		Vector2(brx, bottom),
		Vector2(blx, bottom),
	])

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	draw_rect(Rect2(Vector2.ZERO, size), UITheme.BG_DEEP)

	var t := tan(deg_to_rad(angle_deg))
	var b45 := w * 0.45
	var b75 := w * 0.75

	var deep := _band_poly(NAN, b45, w, h, t)
	var mid := _band_poly(b45, b75, w, h, t)
	var blk := _band_poly(b75, NAN, w, h, t)
	draw_colored_polygon(deep, UITheme.BG_DEEP)
	draw_colored_polygon(mid, UITheme.BG_MID)
	draw_colored_polygon(blk, UITheme.BLACK)

	var half := cyan_slash_width * 0.5
	var shadow := _band_poly(b45 - half + 6.0, b45 + half + 6.0, w, h, t)
	var slash := _band_poly(b45 - half, b45 + half, w, h, t)
	if shadow.size() >= 3:
		draw_colored_polygon(shadow, Color(UITheme.BLACK.r, UITheme.BLACK.g, UITheme.BLACK.b, 0.85))
	if slash.size() >= 3:
		draw_colored_polygon(slash, Color(UITheme.CYAN.r, UITheme.CYAN.g, UITheme.CYAN.b, 0.8))

func _debug_print_boundaries() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	var t := tan(deg_to_rad(angle_deg))
	var b45 := w * 0.45
	var x0 := _boundary_x(b45, 0.0, h, t)
	var x720 := _boundary_x(b45, h, h, t)
	print("[PersonaShardBackground] GLOBAL_ANGLE_DEG=", angle_deg)
	print("[PersonaShardBackground] 45% boundary x_mid=", b45, " x_at_y0=", x0, " x_at_y720=", x720, " delta=", x0 - x720)





func _build_halftone_shader() -> Shader:
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;

uniform float angle_deg = 16.0;
uniform float cell_size = 14.0;
uniform float dot_alpha = 0.06;
uniform float stripe_alpha = 0.05;
uniform float stripe_speed = 0.02;
uniform float stripe_spacing = 28.0;

void fragment() {
	vec2 uv = FRAGCOORD.xy;
	float a = radians(angle_deg);
	// Steep direction from vertical: (sin(a), -cos(a)); perpendicular: (cos(a), sin(a))
	vec2 dir = vec2(sin(a), -cos(a));
	vec2 perp = vec2(cos(a), sin(a));
	vec2 r = vec2(dot(uv, perp), dot(uv, dir));
	vec2 cell = fract(r / cell_size) - 0.5;
	float d = length(cell);
	float t = 1.0 - clamp(SCREEN_UV.x, 0.0, 1.0); // grows on left
	float radius = 0.4 * t;
	float dot_mask = 1.0 - smoothstep(radius - 0.02, radius + 0.02, d);
	float dots = dot_mask * dot_alpha;
	float stripe_pos = fract(r.x / stripe_spacing + TIME * stripe_speed);
	float stripe = step(0.92, stripe_pos) * stripe_alpha;
	float alpha = clamp(dots + stripe, 0.0, 1.0);
	COLOR = vec4(1.0, 1.0, 1.0, alpha);
}
"""
	return shader

func _build_vignette_shader() -> Shader:
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;

uniform float vignette_alpha = 0.5;
uniform float inner = 0.35;
uniform float outer = 0.95;

void fragment() {
	vec2 uv = SCREEN_UV * 2.0 - 1.0;
	float d = length(uv);
	float v = smoothstep(inner, outer, d);
	COLOR = vec4(0.0, 0.0, 0.0, v * vignette_alpha);
}
"""
	return shader
