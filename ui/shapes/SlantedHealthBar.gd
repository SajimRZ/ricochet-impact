extends Control
class_name SlantedHealthBar

@export var max_value: float = 100.0:
	set(value):
		max_value = maxf(0.001, value)
		queue_redraw()

@export var value: float = 100.0:
	set(v):
		value = clampf(v, 0.0, max_value)
		queue_redraw()

@export var fill_color: Color = UITheme.CYAN:
	set(v):
		fill_color = v
		queue_redraw()

@export var slant: float = UITheme.SLANT:
	set(v):
		slant = v
		queue_redraw()

var show_percentage: bool = false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

func _draw() -> void:
	var s := slant * size.y
	var shadow := PackedVector2Array([
		Vector2(s, 0) + UITheme.SHADOW_OFFSET,
		Vector2(size.x, 0) + UITheme.SHADOW_OFFSET,
		Vector2(size.x - s, size.y) + UITheme.SHADOW_OFFSET,
		Vector2(0, size.y) + UITheme.SHADOW_OFFSET,
		Vector2(s, 0) + UITheme.SHADOW_OFFSET,
	])
	draw_colored_polygon(shadow, Color(UITheme.BLACK.r, UITheme.BLACK.g, UITheme.BLACK.b, 0.9))
	var bg := PackedVector2Array([
		Vector2(s, 0), Vector2(size.x, 0), Vector2(size.x - s, size.y), Vector2(0, size.y), Vector2(s, 0)
	])
	draw_colored_polygon(bg, Color(UITheme.INK.r, UITheme.INK.g, UITheme.INK.b, 0.95))
	var ratio := clampf(value / max_value, 0.0, 1.0)
	if ratio > 0.0:
		var fill_right_top := lerpf(s, size.x, ratio)
		var fill_right_bottom := lerpf(0.0, size.x - s, ratio)
		var fill := PackedVector2Array([
			Vector2(s, 0), Vector2(fill_right_top, 0), Vector2(fill_right_bottom, size.y), Vector2(0, size.y), Vector2(s, 0)
		])
		draw_colored_polygon(fill, fill_color)
	draw_polyline(bg, UITheme.WHITE, 2.0, true)
