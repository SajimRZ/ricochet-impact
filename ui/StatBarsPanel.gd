extends Control
class_name StatBarsPanel

const PANEL_WIDTH: float = 460.0
const PANEL_HEIGHT: float = 288.0
const INSET: float = 20.0
const ROW_HEIGHT: float = 52.0
const TITLE_HEIGHT: float = 52.0
const NAME_WIDTH: float = 56.0
const VALUE_WIDTH: float = 84.0
const ROW_GAP: float = 12.0
const BAR_HEIGHT: float = 22.0
const ROW_CONTENT_WIDTH: float = PANEL_WIDTH - 2.0 * INSET
const BAR_MAX_WIDTH: float = ROW_CONTENT_WIDTH - NAME_WIDTH - VALUE_WIDTH - 3.0 * ROW_GAP
const HEALTH_GREEN: Color = Color(0.2, 0.85, 0.3)
const STAT_FULL_VALUES: Dictionary = {
	"hp": 180.0,
	"attk": 30.0,
	"deff": 20.0,
	"init": 15.0,
}
const HIDE_DURATION: float = 0.18
const SHOW_DURATION: float = 0.22

var _bars: Dictionary = {}
var _values: Dictionary = {}
var _visible: bool = false
var _tween: Tween = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_set_anchors_and_margins()
	_build_backdrop()
	_build_title()
	_build_rows()
	hide_panel(true)

func _set_anchors_and_margins() -> void:
	anchors_preset = Control.PRESET_TOP_RIGHT
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_left = 1.0
	anchor_bottom = 0.0
	offset_right = -140.0
	offset_left = -140.0 - PANEL_WIDTH
	offset_top = 221.0
	offset_bottom = 221.0 + PANEL_HEIGHT

func _build_backdrop() -> void:
	var backdrop := SlantedFrame.new()
	backdrop.name = "Backdrop"
	backdrop.fill_color = UITheme.INK
	backdrop.outline_color = UITheme.WHITE
	backdrop.accent_color = UITheme.CYAN
	backdrop.accent_edge = SlantedFrame.AccentEdge.TOP
	backdrop.cut_corners = true
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _build_title() -> void:
	var title := Label.new()
	title.name = "TitleLabel"
	title.text = "STATS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.custom_minimum_size = Vector2(PANEL_WIDTH, TITLE_HEIGHT)
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", UITheme.WHITE)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title)

func _build_rows() -> void:
	var stats: Array[Dictionary] = [
		{"name": "HP", "id": "hp", "color": HEALTH_GREEN},
		{"name": "ATK", "id": "attk", "color": UITheme.HOT},
		{"name": "DEF", "id": "deff", "color": UITheme.CYAN},
		{"name": "INIT", "id": "init", "color": UITheme.BG_MID},
	]
	for i in range(stats.size()):
		var stat := stats[i]
		var row := HBoxContainer.new()
		row.name = "%sRow" % stat["id"].to_upper()
		row.custom_minimum_size = Vector2(ROW_CONTENT_WIDTH, ROW_HEIGHT)
		row.add_theme_constant_override("separation", int(ROW_GAP))
		row.alignment = HBoxContainer.ALIGNMENT_BEGIN
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.position = Vector2(INSET, TITLE_HEIGHT + i * ROW_HEIGHT)
		add_child(row)
		
		var name_label := Label.new()
		name_label.text = stat["name"]
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_label.custom_minimum_size = Vector2(NAME_WIDTH, ROW_HEIGHT)
		name_label.add_theme_font_size_override("font_size", 20)
		name_label.add_theme_color_override("font_color", UITheme.WHITE)
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(name_label)
		
		var bar := SlantedHealthBar.new()
		bar.name = "%sBar" % stat["id"].to_upper()
		bar.fill_color = stat["color"]
		bar.custom_minimum_size = Vector2(BAR_MAX_WIDTH, BAR_HEIGHT)
		bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(bar)
		
		var spacer := Control.new()
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(spacer)
		
		var value_label := Label.new()
		value_label.text = ""
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		value_label.custom_minimum_size = Vector2(VALUE_WIDTH, ROW_HEIGHT)
		value_label.add_theme_font_size_override("font_size", 18)
		value_label.add_theme_color_override("font_color", UITheme.WHITE)
		value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(value_label)
		_bars[stat["id"]] = bar
		_values[stat["id"]] = value_label

func refresh() -> void:
	var body := Game.get_player_body()
	if body == null:
		return
	var max_hp: float = _read_float(body, "maxHP", 100.0)
	var cur_hp: float = _read_float(body, "Hp", max_hp)
	var max_attk: float = _read_float(body, "maxAttk", 10.0)
	var cur_attk: float = _read_float(body, "Attk", max_attk)
	var max_deff: float = _read_float(body, "maxDeff", 5.0)
	var cur_deff: float = _read_float(body, "Deff", max_deff)
	var max_init: float = _read_float(body, "maxInitiative", 5.0)
	var cur_init: float = _read_float(body, "Initiative", max_init)
	
	_update_stat_row("hp", cur_hp, max_hp)
	_update_stat_row("attk", cur_attk, max_attk)
	_update_stat_row("deff", cur_deff, max_deff)
	_update_stat_row("init", cur_init, max_init)

func _read_float(source: Object, property: String, fallback: float) -> float:
	var value = source.get(property)
	if value == null:
		return fallback
	if not (value is float or value is int):
		return fallback
	return float(value)

func _update_stat_row(stat_id: String, current: float, maximum: float) -> void:
	var full: float = STAT_FULL_VALUES[stat_id]
	var bar: SlantedHealthBar = _bars.get(stat_id)
	var value_label: Label = _values.get(stat_id)
	if bar == null or value_label == null:
		return
	bar.custom_minimum_size.x = BAR_MAX_WIDTH
	bar.max_value = full
	bar.value = clampf(current, 0.0, full)
	
	var label_text: String
	if stat_id == "hp":
		label_text = "%.0f/%.0f" % [current, maximum]
	else:
		label_text = "%.0f" % current
	value_label.text = label_text

func show_panel(immediate: bool = false) -> void:
	if _visible and not immediate:
		return
	_visible = true
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if immediate:
		modulate.a = 1.0
		visible = true
		return
	visible = true
	modulate.a = 0.0
	_tween = create_tween()
	_tween.set_trans(Tween.TRANS_CUBIC)
	_tween.set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "modulate:a", 1.0, SHOW_DURATION)

func hide_panel(immediate: bool = false) -> void:
	if not _visible and not immediate:
		return
	_visible = false
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if immediate:
		modulate.a = 0.0
		visible = false
		return
	_tween = create_tween()
	_tween.set_trans(Tween.TRANS_CUBIC)
	_tween.set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "modulate:a", 0.0, HIDE_DURATION)
	_tween.finished.connect(_on_hide_finished)

func _on_hide_finished() -> void:
	if not _visible:
		visible = false