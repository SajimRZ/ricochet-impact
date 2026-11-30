extends Control
class_name SlantedFrame

enum AccentEdge { TOP, BOTTOM, LEFT, RIGHT }

@export var fill_color: Color = UITheme.INK:
	set(value):
		fill_color = value
		queue_redraw()

@export var accent_color: Color = UITheme.CYAN:
	set(value):
		accent_color = value
		queue_redraw()

@export var outline_color: Color = UITheme.WHITE:
	set(value):
		outline_color = value
		queue_redraw()

@export var slant: float = UITheme.SLANT:
	set(value):
		slant = value
		queue_redraw()

@export var shadow_offset: Vector2 = UITheme.SHADOW_OFFSET:
	set(value):
		shadow_offset = value
		queue_redraw()

@export var accent_edge: AccentEdge = AccentEdge.TOP:
	set(value):
		accent_edge = value
		queue_redraw()

@export var cut_corners: bool = false:
	set(value):
		cut_corners = value
		queue_redraw()

@export var accent_alpha: float = 1.0:
	set(value):
		accent_alpha = clampf(value, 0.0, 1.0)
		queue_redraw()

@export var accent_width: float = 4.0:
	set(value):
		accent_width = maxf(value, 0.0)
		queue_redraw()

@export var accent_dashed: bool = false:
	set(value):
		accent_dashed = value
		queue_redraw()

@export var outline_dashed: bool = false:
	set(value):
		outline_dashed = value
		queue_redraw()

@export var outline_alpha: float = 1.0:
	set(value):
		outline_alpha = clampf(value, 0.0, 1.0)
		queue_redraw()

var _base_fill_color: Color = UITheme.INK
var _target_scale: Vector2 = Vector2.ONE
var _highlight_tween: Tween
var _pulse_tween: Tween

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_base_fill_color = fill_color
	_target_scale = scale
	resized.connect(queue_redraw)

func set_base_color(value: Color) -> void:
	_base_fill_color = value
	fill_color = value
	_target_scale = scale

func set_highlight(on: bool) -> void:
	if _highlight_tween != null and _highlight_tween.is_valid():
		_highlight_tween.kill()
	_target_scale = Vector2(1.08, 1.08) if on else Vector2.ONE
	_highlight_tween = create_tween()
	_highlight_tween.set_trans(Tween.TRANS_QUART)
	_highlight_tween.set_ease(Tween.EASE_OUT)
	if on:
		_highlight_tween.tween_property(self, "fill_color", UITheme.WHITE, UITheme.FLASH_DURATION)
		_highlight_tween.tween_property(self, "fill_color", UITheme.HOT, UITheme.HIGHLIGHT_DURATION)
	else:
		_highlight_tween.tween_property(self, "fill_color", _base_fill_color, UITheme.HIGHLIGHT_DURATION)
	_highlight_tween.parallel().tween_property(self, "scale", _target_scale, UITheme.HIGHLIGHT_DURATION)

func pulse() -> void:
	if _pulse_tween != null and _pulse_tween.is_valid():
		_pulse_tween.kill()
	_pulse_tween = create_tween()
	_pulse_tween.set_trans(Tween.TRANS_QUART)
	_pulse_tween.set_ease(Tween.EASE_OUT)
	_pulse_tween.tween_property(self, "scale", _target_scale * 1.04, UITheme.FLASH_DURATION)
	_pulse_tween.tween_property(self, "scale", _target_scale, UITheme.HIGHLIGHT_DURATION)

func _draw() -> void:
	var points := _frame_points(size)
	var shadow := PackedVector2Array()
	for point in points:
		shadow.append(point + shadow_offset)
	var shadow_color := Color(UITheme.BLACK.r, UITheme.BLACK.g, UITheme.BLACK.b, 0.88)
	draw_colored_polygon(shadow, shadow_color)
	draw_colored_polygon(points, fill_color)
	var outline_draw := Color(outline_color.r, outline_color.g, outline_color.b, outline_color.a * outline_alpha)
	if outline_dashed:
		_draw_dashed_polyline(points, outline_draw, 2.0)
	else:
		draw_polyline(points, outline_draw, 2.0, true)
	var segment := _accent_segment()
	if segment.size() == 2:
		var accent_draw_color := Color(accent_color.r, accent_color.g, accent_color.b, accent_color.a * accent_alpha)
		if accent_dashed:
			_draw_dashed_line(segment[0], segment[1], accent_draw_color, accent_width)
		else:
			draw_line(segment[0], segment[1], accent_draw_color, accent_width, true)

func _draw_dashed_line(from: Vector2, to: Vector2, color: Color, width: float = 4.0, on_len: float = 5.0, off_len: float = 4.0) -> void:
	var direction := to - from
	var length := direction.length()
	if length <= 0.0:
		return
	direction /= length
	var cursor := 0.0
	while cursor < length:
		var segment_end := minf(cursor + on_len, length)
		draw_line(from + direction * cursor, from + direction * segment_end, color, width, true)
		cursor += on_len + off_len

func _draw_dashed_polyline(points: PackedVector2Array, color: Color, width: float = 2.0) -> void:
	if points.size() < 2:
		return
	var on_len := 8.0
	var off_len := 6.0
	var drawing := true
	var seg_left := on_len
	for i in range(points.size()):
		var a: Vector2 = points[i]
		var b: Vector2 = points[(i + 1) % points.size()]
		var edge := b - a
		var edge_len := edge.length()
		if edge_len <= 0.0:
			continue
		var dir := edge / edge_len
		var cursor := 0.0
		while cursor < edge_len:
			var step := minf(seg_left, edge_len - cursor)
			if drawing:
				draw_line(a + dir * cursor, a + dir * (cursor + step), color, width, true)
			cursor += step
			seg_left -= step
			if seg_left <= 0.0001:
				drawing = not drawing
				seg_left = on_len if drawing else off_len

func _frame_points(s: Vector2) -> PackedVector2Array:
	var cut := _corner_cut(s)
	if cut_corners:
		return PackedVector2Array([
			Vector2(cut, 0.0),
			Vector2(s.x, 0.0),
			Vector2(s.x, s.y - cut),
			Vector2(s.x - cut, s.y),
			Vector2(0.0, s.y),
			Vector2(0.0, cut),
		])
	return PackedVector2Array([
		Vector2(cut, 0.0),
		Vector2(s.x, 0.0),
		Vector2(s.x - cut, s.y),
		Vector2(0.0, s.y),
	])

func _corner_cut(s: Vector2) -> float:
	var short_side := minf(s.x, s.y)
	return minf(short_side * clampf(slant, 0.0, 0.5) * 0.5, short_side * 0.22)

func _accent_segment() -> Array:
	var inset := _corner_cut(size)
	match accent_edge:
		AccentEdge.TOP:
			return [Vector2(inset, 0.0), Vector2(size.x, 0.0)]
		AccentEdge.BOTTOM:
			return [Vector2(0.0, size.y), Vector2(size.x - inset, size.y)]
		AccentEdge.LEFT:
			if cut_corners:
				return [Vector2(0.0, inset), Vector2(0.0, size.y)]
			return [Vector2(inset, 0.0), Vector2(0.0, size.y)]
		AccentEdge.RIGHT:
			if cut_corners:
				return [Vector2(size.x, 0.0), Vector2(size.x, size.y - inset)]
			return [Vector2(size.x, 0.0), Vector2(size.x - inset, size.y)]
	return []
