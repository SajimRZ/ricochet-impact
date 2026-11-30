extends Control
class_name CatalogToggleVisual

@export var open: bool = false:
	set(v):
		open = v
		queue_redraw()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

func _draw() -> void:
	var w := size.x
	var h := size.y
	var cy := h * 0.5
	var tri_h := 48.0
	var tri_w := 18.0
	var shadow_off := Vector2(3, 3)
	var points: PackedVector2Array
	if open:
		points = PackedVector2Array([
			Vector2(w - 6, cy - tri_h * 0.5),
			Vector2(6, cy),
			Vector2(w - 6, cy + tri_h * 0.5),
			Vector2(w - 6, cy - tri_h * 0.5),
		])
	else:
		points = PackedVector2Array([
			Vector2(6, cy - tri_h * 0.5),
			Vector2(w - 6, cy),
			Vector2(6, cy + tri_h * 0.5),
			Vector2(6, cy - tri_h * 0.5),
		])
	var shadow := PackedVector2Array()
	for p in points:
		shadow.append(p + shadow_off)
	draw_colored_polygon(shadow, Color(UITheme.BLACK.r, UITheme.BLACK.g, UITheme.BLACK.b, 0.9))
	draw_colored_polygon(points, UITheme.CYAN)
	draw_polyline(points, UITheme.WHITE, 2.0, true)
