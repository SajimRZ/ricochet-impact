extends Control
class_name CharacterSpotlight

@export var color: Color = UITheme.CYAN:
	set(v):
		color = v
		queue_redraw()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

func _draw() -> void:
	var w := size.x
	var h := size.y
	var s := w * 0.12
	var poly := PackedVector2Array([
		Vector2(w * 0.5, 0),
		Vector2(w - s, h * 0.08),
		Vector2(w * 0.85, h),
		Vector2(w * 0.15, h),
		Vector2(s, h * 0.08),
		Vector2(w * 0.5, 0),
	])
	var c := Color(color.r, color.g, color.b, 0.16)
	draw_colored_polygon(poly, c)
	draw_polyline(poly, Color(color.r, color.g, color.b, 0.35), 2.0, true)
