extends Control
class_name CoreTooltip

const TEXT_WIDTH: float = 260.0
const PADDING: float = 14.0
const NAME_HEIGHT: float = 36.0
const NAME_OVERLAP: float = 10.0
const NAME_SHIFT_LEFT: float = 14.0
const ANCHOR_GAP: float = 8.0
const SCREEN_MARGIN: float = 12.0
const SLIDE_DISTANCE: float = 20.0
const TITLE_FONT_PATH: String = "res://ui/fonts/BarlowCondensed-BlackItalic.ttf"
const TITLE_LABEL_X_SHIFT: float = -4.0

@onready var description_plate: CoreTooltipPlate = $DescriptionPlate
@onready var name_plate: CoreTooltipPlate = $NamePlate
@onready var description_label: Label = $DescriptionPlate/DescriptionLabel
@onready var name_label: Label = $NamePlate/NameLabel

var _description_target: Vector2 = Vector2.ZERO
var _name_target: Vector2 = Vector2.ZERO
var _tween: Tween
var _generation: int = 0
var _accent_side: String = ""

func _ready() -> void:
	add_to_group("core_tooltip")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	description_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var desc_settings := LabelSettings.new()
	desc_settings.font_size = 14
	desc_settings.line_spacing = 4.0
	desc_settings.font_color = Color(UITheme.WHITE.r, UITheme.WHITE.g, UITheme.WHITE.b, 0.9)
	description_label.label_settings = desc_settings
	description_label.clip_text = false
	var name_settings := LabelSettings.new()
	name_settings.font = load(TITLE_FONT_PATH) as FontFile
	name_settings.font_size = 22
	name_settings.font_color = UITheme.WHITE
	name_settings.outline_size = 7
	name_settings.outline_color = UITheme.BLACK
	name_label.label_settings = name_settings
	name_label.clip_text = false

static func show_debug(core_data: Variant, global_position: Vector2) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var tooltip := tree.get_first_node_in_group("core_tooltip") as CoreTooltip
	if tooltip != null:
		tooltip.show_debug_data(core_data, global_position)

func show_debug_data(core_data: Variant, global_position: Vector2) -> void:
	var values := _debug_values(core_data)
	if values.is_empty():
		return
	set_item_info(str(values.get("name", "")), str(values.get("description", "")), str(values.get("side", "right")))
	anchor_to_point(global_position)
	show_tooltip()

func set_item_info(info_name: String, description: String, side: String = "right") -> void:
	var upper_name := info_name.to_upper()
	if _accent_side == side and name_label.text == upper_name and description_label.text == description:
		return
	_accent_side = side
	var accent := UITheme.CYAN if side != "left" else UITheme.AMBER
	description_plate.set_base_color(UITheme.INK)
	description_plate.fill_color = UITheme.INK
	description_plate.accent_color = accent
	description_plate.accent_edge = SlantedFrame.AccentEdge.TOP
	description_plate.accent_width = 4.0
	description_plate.outline_alpha = 0.0
	description_plate.shadow_offset = UITheme.SHADOW_OFFSET
	name_plate.set_base_color(accent)
	name_plate.fill_color = accent
	name_plate.accent_color = UITheme.WHITE
	name_plate.accent_edge = SlantedFrame.AccentEdge.BOTTOM
	name_plate.accent_width = 2.0
	name_plate.outline_alpha = 0.0
	name_plate.shadow_offset = Vector2(5.0, 5.0)
	_apply_text(upper_name, description)

func anchor_to_button(button_rect: Rect2) -> void:
	var screen := get_viewport_rect()
	var desc_w := description_plate.size.x
	var x := button_rect.end.x + ANCHOR_GAP
	if x + desc_w + NAME_SHIFT_LEFT > screen.end.x - SCREEN_MARGIN:
		x = button_rect.position.x - ANCHOR_GAP - desc_w
	_set_clamped_position(Vector2(x, button_rect.position.y))

func anchor_to_point(global_position: Vector2) -> void:
	_set_clamped_position(global_position)

func show_tooltip() -> void:
	_generation += 1
	if _tween != null and _tween.is_valid():
		_tween.kill()
	visible = true
	var offset := Vector2(-SLIDE_DISTANCE, tan(deg_to_rad(UITheme.GLOBAL_ANGLE_DEG)) * SLIDE_DISTANCE)
	description_plate.position = _description_target + offset
	name_plate.position = _name_target + offset
	description_plate.modulate.a = 0.0
	name_plate.modulate.a = 0.0
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.set_trans(Tween.TRANS_BACK)
	_tween.set_ease(Tween.EASE_OUT)
	_tween.tween_property(description_plate, "position", _description_target, 0.15)
	_tween.tween_property(description_plate, "modulate:a", 1.0, 0.15)
	_tween.tween_property(name_plate, "position", _name_target, 0.15).set_delay(0.05)
	_tween.tween_property(name_plate, "modulate:a", 1.0, 0.15).set_delay(0.05)

func hide_tooltip(immediate: bool = false) -> void:
	_generation += 1
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if immediate or not visible:
		visible = false
		description_plate.position = _description_target
		name_plate.position = _name_target
		description_plate.modulate.a = 1.0
		name_plate.modulate.a = 1.0
		return
	var generation := _generation
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(description_plate, "modulate:a", 0.0, 0.08)
	_tween.tween_property(name_plate, "modulate:a", 0.0, 0.08)
	_tween.finished.connect(_finish_hide.bind(generation))

func _apply_text(upper_name: String, description: String) -> void:
	description_label.text = description
	description_label.custom_minimum_size = Vector2(TEXT_WIDTH, 0.0)
	description_label.size = Vector2(TEXT_WIDTH, 1.0)
	var text_size := description_label.get_minimum_size()
	var text_height := maxf(text_size.y, 18.0)
	var total_slant := tan(deg_to_rad(UITheme.GLOBAL_ANGLE_DEG)) * (text_height + 32.0)
	var desc_w := TEXT_WIDTH + PADDING * 2.0 + total_slant
	description_plate.size = Vector2(desc_w, text_height + 32.0)
	description_label.position = Vector2(PADDING + total_slant * 0.5, 16.0)
	description_label.size = Vector2(TEXT_WIDTH, text_height)
	name_label.text = upper_name
	name_label.custom_minimum_size = Vector2.ZERO
	name_label.size = Vector2(1.0, 1.0)
	var name_text_size := name_label.get_minimum_size()
	var name_slant := tan(deg_to_rad(UITheme.GLOBAL_ANGLE_DEG)) * NAME_HEIGHT
	name_plate.size = Vector2(name_text_size.x + PADDING * 2.0 + name_slant, NAME_HEIGHT)
	name_label.position = Vector2(PADDING + name_slant * 0.5 + TITLE_LABEL_X_SHIFT, (NAME_HEIGHT - name_text_size.y) * 0.5)
	name_label.size = Vector2(name_text_size.x, name_text_size.y)
	name_label.pivot_offset = name_label.size * 0.5
	name_label.rotation = deg_to_rad(-3.0)
	_description_target = Vector2.ZERO
	_name_target = Vector2(-NAME_SHIFT_LEFT, -(NAME_HEIGHT - NAME_OVERLAP))
	description_plate.position = _description_target
	name_plate.position = _name_target
	custom_minimum_size = Vector2(desc_w, text_height + 32.0)
	size = custom_minimum_size

func _set_clamped_position(desc_top_left: Vector2) -> void:
	var screen := get_viewport_rect()
	var desc_size := description_plate.size
	var min_x := screen.position.x + SCREEN_MARGIN + NAME_SHIFT_LEFT
	var min_y := screen.position.y + SCREEN_MARGIN + (NAME_HEIGHT - NAME_OVERLAP)
	var max_x := screen.end.x - SCREEN_MARGIN - desc_size.x
	var max_y := screen.end.y - SCREEN_MARGIN - desc_size.y
	var clamped := Vector2(
		clampf(desc_top_left.x, min_x, maxf(min_x, max_x)),
		clampf(desc_top_left.y, min_y, maxf(min_y, max_y))
	)
	var parent := get_parent() as Control
	if parent != null:
		position = parent.get_global_transform_with_canvas().affine_inverse() * clamped
	else:
		position = clamped

func _finish_hide(generation: int) -> void:
	if generation == _generation:
		visible = false

func _debug_values(core_data: Variant) -> Dictionary:
	if core_data is Dictionary:
		var data := core_data as Dictionary
		var side := str(data.get("side", "right"))
		if side.is_empty():
			side = "right"
		return {
			"name": str(data.get("name", "")),
			"description": str(data.get("description", "")),
			"side": side,
		}
	if core_data is LoadoutSlot:
		var slot := core_data as LoadoutSlot
		return {
			"name": slot.get_item_name(),
			"description": slot.get_item_description(),
			"side": slot.side if not slot.side.is_empty() else "right",
		}
	if core_data is LoadoutItemData:
		var item := core_data as LoadoutItemData
		return {
			"name": item.name,
			"description": item.description,
			"side": "right",
		}
	if core_data is Object:
		var object := core_data as Object
		var info_name := ""
		var description := ""
		if object.has_method("get_item_name"):
			info_name = str(object.call("get_item_name"))
		if object.has_method("get_item_description"):
			description = str(object.call("get_item_description"))
		var side_value: Variant = object.get("side")
		var side := str(side_value) if side_value != null else "right"
		if side.is_empty():
			side = "right"
		return {
			"name": info_name,
			"description": description,
			"side": side,
		}
	return {}
