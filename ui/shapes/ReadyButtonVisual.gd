extends SlantedFrame
class_name ReadyButtonVisual

@export var second_outline_offset: Vector2 = Vector2(-5.0, -5.0)

var _button: Button
var _press_tween: Tween

func _ready() -> void:
	super._ready()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	cut_corners = true
	fill_color = UITheme.HOT
	accent_alpha = 0.0
	outline_color = UITheme.WHITE
	outline_alpha = 1.0
	shadow_offset = UITheme.SHADOW_OFFSET
	pivot_offset = size * 0.5
	resized.connect(func(): pivot_offset = size * 0.5)
	_button = get_node_or_null("../ReadyInner/ReadyButton") as Button
	if _button == null:
		_button = get_parent().get_node_or_null("ReadyButton") as Button
	if _button != null:
		_button.mouse_entered.connect(_on_hover)
		_button.mouse_exited.connect(_on_unhover)
		_button.pressed.connect(_on_pressed)
		_button.button_down.connect(_on_pressed)
		_button.focus_entered.connect(_on_hover)
		_button.focus_exited.connect(_on_unhover)

func _draw() -> void:
	var points := _frame_points(size)
	var back := PackedVector2Array()
	for p in points:
		back.append(p + second_outline_offset)
	draw_polyline(back, Color(UITheme.WHITE.r, UITheme.WHITE.g, UITheme.WHITE.b, 0.95), 3.0, true)
	super._draw()

func _on_hover() -> void:
	if _press_tween != null and _press_tween.is_valid():
		_press_tween.kill()
	var t := create_tween()
	t.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(self, "scale", Vector2(1.05, 1.05), UITheme.HIGHLIGHT_DURATION)

func _on_unhover() -> void:
	if _press_tween != null and _press_tween.is_valid():
		_press_tween.kill()
	var t := create_tween()
	t.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	t.tween_property(self, "scale", Vector2.ONE, UITheme.HIGHLIGHT_DURATION)

func _on_pressed() -> void:
	if _press_tween != null and _press_tween.is_valid():
		_press_tween.kill()
	_press_tween = create_tween()
	_press_tween.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	_press_tween.tween_property(self, "scale", Vector2(0.95, 0.95), UITheme.FLASH_DURATION)
	_press_tween.tween_property(self, "scale", Vector2(1.1, 1.1), UITheme.HIGHLIGHT_DURATION)
	_press_tween.tween_property(self, "scale", Vector2(1.05, 1.05), UITheme.HIGHLIGHT_DURATION)
