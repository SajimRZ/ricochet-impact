extends Control
class_name ShardBackground

var _drift: Vector2 = Vector2.ZERO:
	set(value):
		_drift = value
		queue_redraw()

var _drift_tween: Tween

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	_sync_to_viewport()
	_drift_tween = create_tween().set_loops()
	_drift_tween.set_trans(Tween.TRANS_LINEAR)
	_drift_tween.tween_property(self, "_drift", Vector2(10.0, -6.0), UITheme.SHARD_DRIFT_DURATION)
	_drift_tween.tween_property(self, "_drift", Vector2.ZERO, UITheme.SHARD_DRIFT_DURATION)

func _on_viewport_size_changed() -> void:
	_sync_to_viewport()

func _sync_to_viewport() -> void:
	position = Vector2.ZERO
	size = get_viewport_rect().size

func _draw() -> void:
	var w := size.x
	var h := size.y
	draw_rect(Rect2(Vector2.ZERO, size), UITheme.BLACK)
	var shards: Array = [
		{"points": [Vector2(0.00, 0.10), Vector2(0.42, 0.00), Vector2(0.30, 0.36), Vector2(0.00, 0.42)], "color": _with_alpha(UITheme.BG_DEEP, 0.92), "parallax": 0.4},
		{"points": [Vector2(0.58, 0.00), Vector2(1.00, 0.00), Vector2(0.86, 0.28), Vector2(0.62, 0.20)], "color": _with_alpha(UITheme.BG_MID, 0.72), "parallax": 0.8},
		{"points": [Vector2(0.00, 0.58), Vector2(0.24, 0.46), Vector2(0.40, 0.78), Vector2(0.10, 1.00), Vector2(0.00, 0.92)], "color": _with_alpha(UITheme.BG_MID, 0.66), "parallax": 0.5},
		{"points": [Vector2(0.72, 0.54), Vector2(1.00, 0.42), Vector2(1.00, 0.96), Vector2(0.82, 1.00)], "color": _with_alpha(UITheme.BG_DEEP, 0.88), "parallax": 1.0},
		{"points": [Vector2(0.30, 0.18), Vector2(0.48, 0.10), Vector2(0.56, 0.32), Vector2(0.36, 0.44)], "color": _with_alpha(UITheme.CYAN, 0.08), "parallax": 0.9},
		{"points": [Vector2(0.46, 0.66), Vector2(0.70, 0.56), Vector2(0.76, 0.84), Vector2(0.52, 0.94)], "color": _with_alpha(UITheme.WHITE, 0.04), "parallax": 1.2},
	]
	for shard in shards:
		var points := PackedVector2Array()
		var parallax := float(shard.get("parallax", 1.0))
		for point in shard.points:
			points.append(Vector2(point.x * w, point.y * h) + _drift * parallax)
		draw_colored_polygon(points, shard.color)
	var stripe_color := _with_alpha(UITheme.CYAN, 0.05)
	for i in range(-8, 16):
		var x := float(i) * 112.0 + _drift.x * 0.35
		draw_line(Vector2(x, 0.0), Vector2(x - h * 0.42, h), stripe_color, 1.0, true)

func _with_alpha(base: Color, alpha: float) -> Color:
	return Color(base.r, base.g, base.b, alpha)
