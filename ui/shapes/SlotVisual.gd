extends SlantedFrame
class_name SlotVisual

@export var empty_fill_color: Color = UITheme.INK
@export var filled_fill_color: Color = UITheme.CYAN

var _slot: LoadoutSlot
var _icon: Control
var _icon_plate: SlantedFrame
var _idle_tween: Tween
var _state_tween: Tween
static var _current_hover: SlotVisual = null

var _dragging := false
var _pending_drop_flash := false

func _ready() -> void:
	super._ready()
	set_process(true)
	cut_corners = true
	accent_edge = AccentEdge.TOP
	accent_alpha = 1.0
	accent_dashed = false
	outline_dashed = false
	outline_alpha = 1.0
	outline_color = UITheme.WHITE
	shadow_offset = UITheme.SHADOW_OFFSET
	_slot = get_parent() as LoadoutSlot
	if _slot == null:
		return
	filled_fill_color = UITheme.AMBER if _slot.side == "left" else UITheme.CYAN
	accent_color = filled_fill_color
	outline_color = filled_fill_color
	_icon = _slot.get_node_or_null("ItemIcon") as Control
	_ensure_icon_plate()
	if not _slot.mouse_entered.is_connected(_on_mouse_entered):
		_slot.mouse_entered.connect(_on_mouse_entered)
	if not _slot.mouse_exited.is_connected(_on_mouse_exited):
		_slot.mouse_exited.connect(_on_mouse_exited)
	if not _slot.item_dropped.is_connected(_on_item_dropped):
		_slot.item_dropped.connect(_on_item_dropped)
	if not _slot.item_cleared.is_connected(_on_item_cleared):
		_slot.item_cleared.connect(_on_item_cleared)
	if _slot.has_signal("item_changed") and not _slot.item_changed.is_connected(_on_item_changed):
		_slot.item_changed.connect(_on_item_changed)
	call_deferred("_refresh_state", false)

func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_BEGIN:
		_dragging = true
		_pending_drop_flash = false
		call_deferred("_apply_drag_state")
	elif what == NOTIFICATION_DRAG_END:
		call_deferred("_finish_drag")
	elif what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_VISIBILITY_CHANGED:
		if _current_hover == self and (what == NOTIFICATION_EXIT_TREE or not is_visible_in_tree()):
			_clear_current_hover()

func _process(_delta: float) -> void:
	if _slot == null:
		return
	if _dragging or not _slot.is_visible_in_tree():
		if _current_hover == self:
			_clear_current_hover()
		return
	var mouse_pos := _slot.get_global_mouse_position()
	if _slot.get_global_rect().has_point(mouse_pos):
		if _current_hover != self:
			_set_current_hover(self)
		return
	if _current_hover == self and not _current_hover._slot.get_global_rect().has_point(mouse_pos):
		_clear_current_hover()

func _on_mouse_entered() -> void:
	if _dragging or _slot == null:
		return
	_set_current_hover(self)

func _on_mouse_exited() -> void:
	# Actual hover ownership is reconciled in _process using global mouse position.
	pass

func _on_item_dropped(_dropped_slot: LoadoutSlot, _scene: PackedScene, _source: LoadoutSlot) -> void:
	if _dragging:
		_pending_drop_flash = true
		return
	call_deferred("_refresh_state", true)

func _on_item_cleared(_cleared_slot: LoadoutSlot, _scene: PackedScene) -> void:
	if _dragging:
		return
	call_deferred("_refresh_state", false)

func _on_item_changed(_changed_slot: LoadoutSlot, _scene: PackedScene, _texture: Texture2D) -> void:
	if _dragging:
		return
	call_deferred("_refresh_state", false)

func _apply_drag_state() -> void:
	if not _dragging or _slot == null:
		return
	var data: Variant = get_viewport().gui_get_drag_data()
	var valid := false
	if _slot.slot_kind == "equip":
		valid = bool(_slot.call("_can_drop_data", Vector2.ZERO, data))
	if valid:
		_apply_bright_state(not _is_empty())
	else:
		_apply_dim_state()

func _finish_drag() -> void:
	if not _dragging:
		return
	_dragging = false
	var should_flash := _pending_drop_flash
	_pending_drop_flash = false
	call_deferred("_refresh_after_drag", should_flash)

func _refresh_state(flash: bool = false) -> void:
	if _slot == null:
		return
	if _dragging:
		_apply_drag_state()
		return
	if _slot.is_visible_in_tree() and _slot.get_global_rect().has_point(_slot.get_global_mouse_position()):
		_set_current_hover(self)
		return
	if _current_hover == self:
		_current_hover = null
	var empty := _is_empty()
	_kill_state_tweens()
	set_highlight(false)
	scale = Vector2.ONE
	_target_scale = Vector2.ONE
	accent_color = filled_fill_color
	outline_color = filled_fill_color
	accent_dashed = false
	accent_alpha = 1.0
	outline_dashed = empty
	outline_alpha = 0.7 if empty else 1.0
	modulate.a = 1.0
	if empty:
		set_base_color(UITheme.INK)
		fill_color = UITheme.INK
		_set_plate_visible(false)
		_set_icon_state(1.0, true)
		_start_idle_pulse()
	else:
		set_base_color(filled_fill_color)
		fill_color = filled_fill_color
		_set_plate_visible(true)
		_set_icon_state(1.0, true)
		if flash:
			pulse()

func _apply_bright_state(with_plate: bool) -> void:
	_kill_state_tweens()
	outline_dashed = false
	outline_alpha = 1.0
	accent_dashed = false
	accent_alpha = 1.0
	modulate.a = 1.0
	set_highlight(true)
	_set_icon_state(1.0, true)
	_set_plate_visible(with_plate and not _is_empty())

func _apply_dim_state() -> void:
	_kill_state_tweens()
	outline_dashed = _is_empty()
	outline_alpha = 0.7 if _is_empty() else 1.0
	accent_dashed = false
	accent_alpha = 1.0
	set_highlight(false)
	fill_color = UITheme.INK
	modulate.a = 0.55
	_set_icon_state(0.6, true)
	_set_plate_visible(false)

func _start_idle_pulse() -> void:
	if _idle_tween != null and _idle_tween.is_valid():
		_idle_tween.kill()
	_idle_tween = create_tween()
	_idle_tween.set_loops()
	_idle_tween.set_trans(Tween.TRANS_SINE)
	_idle_tween.set_ease(Tween.EASE_IN_OUT)
	_idle_tween.tween_property(self, "modulate:a", 1.0, UITheme.IDLE_DURATION * 0.5)
	_idle_tween.tween_property(self, "modulate:a", 0.78, UITheme.IDLE_DURATION * 0.5)

func _set_icon_state(alpha: float, bright: bool) -> void:
	if _icon == null:
		return
	var color := UITheme.WHITE if bright else UITheme.WHITE
	color.a = alpha
	_icon.modulate = color

func _ensure_icon_plate() -> void:
	if _icon == null or _slot == null:
		return
	_icon_plate = _slot.get_node_or_null("IconPlate") as SlantedFrame
	if _icon_plate == null:
		_icon_plate = SlantedFrame.new()
		_icon_plate.name = "IconPlate"
		_icon_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_icon_plate.fill_color = UITheme.INK
		_icon_plate.outline_color = UITheme.BLACK
		_icon_plate.outline_alpha = 0.0
		_icon_plate.accent_alpha = 0.0
		_icon_plate.shadow_offset = Vector2.ZERO
		_icon_plate.cut_corners = true
		_icon_plate.visible = false
		_slot.add_child.call_deferred(_icon_plate)
		call_deferred("_place_icon_plate")
		return
	_sync_icon_plate()

func _place_icon_plate() -> void:
	if _icon_plate == null or _icon == null or _slot == null or not is_instance_valid(_icon_plate):
		return
	if _icon_plate.get_parent() != _slot:
		return
	_slot.move_child(_icon_plate, mini(_icon.get_index(), _slot.get_child_count() - 1))
	_sync_icon_plate()

func _sync_icon_plate() -> void:
	if _icon_plate == null or _icon == null:
		return
	_icon_plate.anchor_left = _icon.anchor_left
	_icon_plate.anchor_top = _icon.anchor_top
	_icon_plate.anchor_right = _icon.anchor_right
	_icon_plate.anchor_bottom = _icon.anchor_bottom
	_icon_plate.offset_left = _icon.offset_left + 8.0
	_icon_plate.offset_top = _icon.offset_top + 8.0
	_icon_plate.offset_right = _icon.offset_right - 8.0
	_icon_plate.offset_bottom = _icon.offset_bottom - 8.0
	_icon_plate.size_flags_horizontal = _icon.size_flags_horizontal
	_icon_plate.size_flags_vertical = _icon.size_flags_vertical

func _set_plate_visible(plate_visible: bool) -> void:
	_ensure_icon_plate()
	_sync_icon_plate()
	if _icon_plate != null:
		_icon_plate.visible = plate_visible
		_icon_plate.fill_color = UITheme.INK

func _is_empty() -> bool:
	return _slot == null or _slot.item_scene == null or _slot.item_texture == null

func _set_current_hover(slot_visual: SlotVisual) -> void:
	if slot_visual == null or not is_instance_valid(slot_visual):
		_clear_current_hover()
		return
	if _current_hover == slot_visual:
		if not slot_visual._dragging:
			slot_visual._apply_bright_state(true)
		return
	var previous := _current_hover
	_current_hover = slot_visual
	if previous != null and is_instance_valid(previous) and not previous._dragging:
		previous._refresh_state(false)
	if not slot_visual._dragging:
		slot_visual._apply_bright_state(true)

func _clear_current_hover() -> void:
	var previous := _current_hover
	_current_hover = null
	if previous != null and is_instance_valid(previous) and not previous._dragging:
		previous._refresh_state(false)

func _refresh_after_drag(flash: bool) -> void:
	if _slot != null and _slot.is_visible_in_tree() and _slot.get_global_rect().has_point(_slot.get_global_mouse_position()):
		_set_current_hover(self)
		return
	_refresh_state(flash)

func _kill_state_tweens() -> void:
	if _idle_tween != null and _idle_tween.is_valid():
		_idle_tween.kill()
	if _state_tween != null and _state_tween.is_valid():
		_state_tween.kill()
