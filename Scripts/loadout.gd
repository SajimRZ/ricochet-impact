extends Node2D

const PLAYER_BUTTON_GAP := 20.0

@export var debug_show_all_cores: bool = false

@onready var player_anchor: Node2D = $PlayerAnchor
@onready var ready_button: Button = $UI/HUD/ReadyFrame/ReadyInner/ReadyButton
@onready var catalog: Control = $UI/HUD/Catalog
@onready var catalog_toggle: Button = $UI/HUD/CatalogToggle
@onready var catalog_toggle_visual: Control = $UI/HUD/CatalogToggle/ToggleVisual
@onready var right_equip_slots: Control = $UI/HUD/RightEquipSlots
@onready var left_equip_slots: Control = $UI/HUD/LeftEquipSlots
@onready var _right_equip_frame: Control = $UI/HUD/RightEquipBackdrop/PanelFrame
@onready var _left_equip_frame: Control = $UI/HUD/LeftEquipBackdrop/PanelFrame
@onready var _right_equip_tag: Control = $UI/HUD/RightEquipBackdrop/TitleTag
@onready var _left_equip_tag: Control = $UI/HUD/LeftEquipBackdrop/TitleTag
@onready var _right_equip_accent: Control = $UI/HUD/RightEquipBackdrop/Accent
@onready var _left_equip_accent: Control = $UI/HUD/LeftEquipBackdrop/Accent
@onready var _character_spotlight: Control = $CharacterSpotlight
@onready var _core_tooltip: CoreTooltip = $UI/HUD/CoreTooltip
@onready var _right_catalog_column: Control = $UI/HUD/Catalog/RightCatalogColumn
@onready var _left_catalog_column: Control = $UI/HUD/Catalog/LeftCatalogColumn
@onready var _right_catalog_tag: Control = $UI/HUD/Catalog/RightTitleTag
@onready var _left_catalog_tag: Control = $UI/HUD/Catalog/LeftTitleTag
var _stat_bars: Control = null

var _catalog_open := false
var _catalog_shown_x := 0.0
var _catalog_hidden_x := 0.0
var _catalog_travel := 0.0
var _player: Node2D
var _player_shown_x := 0.0
var _player_hidden_x := 0.0
var _spotlight_shown_x := 0.0
var _spotlight_hidden_x := 0.0
var _catalog_tween: Tween
var _equip_tween: Tween
var _catalog_slots_tween: Tween
var _equip_backdrop_tween: Tween
var _catalog_slot_panels: Array[Control] = []
var _hover_slot: LoadoutSlot = null
var _hover_timer: Timer = null
var _drag_in_progress := false

func _ready() -> void:
	Game.debug_show_all_cores = debug_show_all_cores
	_catalog_shown_x = catalog.position.x
	_catalog_hidden_x = _catalog_shown_x - maxf(catalog.size.x, 300.0) - 40.0
	_catalog_travel = _catalog_shown_x - _catalog_hidden_x
	catalog.position = Vector2(_catalog_hidden_x, catalog.position.y)
	right_equip_slots.visible = false
	left_equip_slots.visible = false
	_set_equip_backdrop_alpha(0.0)
	catalog_toggle.text = ""
	_sync_catalog_toggle_visual()
	_catalog_slot_panels = _get_catalog_slot_panels()
	for panel in _catalog_slot_panels:
		panel.modulate.a = 0.0
		panel.scale = Vector2(0.82, 0.82)
		_set_panel_pivot(panel)
	if not catalog_toggle.pressed.is_connected(_on_catalog_toggle_pressed):
		catalog_toggle.pressed.connect(_on_catalog_toggle_pressed)
	Game.mount_player(self, player_anchor.position)
	_player = Game.get_player()
	_player_shown_x = _player.position.x
	_player_hidden_x = _player_shown_x - _catalog_travel + PLAYER_BUTTON_GAP
	_player.position = Vector2(_player_hidden_x, _player.position.y)
	_spotlight_shown_x = _character_spotlight.position.x
	_spotlight_hidden_x = _spotlight_shown_x - _catalog_travel + PLAYER_BUTTON_GAP
	_character_spotlight.position.x = _spotlight_hidden_x
	var body := Game.get_player_body()
	if body != null:
		body.set_turn_active(false)
		_clear_locked_equipment(body)
		_apply_fresh_run_loadout(body)
		Game.capture_player_loadout()
		_sync_equip_slots_from_body()
	_hover_timer = Timer.new()
	_hover_timer.name = "ItemInfoHoverTimer"
	_hover_timer.one_shot = true
	_hover_timer.wait_time = 1.0
	_hover_timer.timeout.connect(_on_item_info_hover_timeout)
	add_child(_hover_timer)
	for slot in find_children("*", "LoadoutSlot", true, false):
		var loadout_slot := slot as LoadoutSlot
		if not loadout_slot.item_dropped.is_connected(_on_slot_item_dropped):
			loadout_slot.item_dropped.connect(_on_slot_item_dropped)
		if not loadout_slot.item_cleared.is_connected(_on_slot_item_cleared):
			loadout_slot.item_cleared.connect(_on_slot_item_cleared)
		if loadout_slot.slot_kind == "catalog":
			loadout_slot.mouse_entered.connect(_on_catalog_slot_mouse_entered.bind(loadout_slot))
			loadout_slot.mouse_exited.connect(_on_catalog_slot_mouse_exited.bind(loadout_slot))
	if not Game.run.changed.is_connected(refresh_catalog_lock_state):
		Game.run.changed.connect(refresh_catalog_lock_state)
	refresh_catalog_lock_state()
	ready_button.pressed.connect(_on_ready_pressed)
	ready_button.grab_focus()
	var stat_bars_script := load("res://ui/StatBarsPanel.gd")
	if stat_bars_script != null:
		var stat_panel := Control.new()
		stat_panel.name = "StatBarsPanel"
		stat_panel.set_script(stat_bars_script)
		$UI/HUD.add_child(stat_panel)
		_stat_bars = stat_panel
	if _stat_bars != null:
		_stat_bars.refresh()
		_stat_bars.show_panel(true)

func _notification(what: int) -> void:
	if what == Node.NOTIFICATION_DRAG_BEGIN:
		_drag_in_progress = true
		_hide_item_info(true)
	elif what == Node.NOTIFICATION_DRAG_END:
		_drag_in_progress = false

func _on_catalog_toggle_pressed() -> void:
	_catalog_open = not _catalog_open
	_hide_item_info(true)
	_tween_equip_backdrop(_catalog_open)
	if _catalog_tween != null and _catalog_tween.is_valid():
		_catalog_tween.kill()
	if _equip_tween != null and _equip_tween.is_valid():
		_equip_tween.kill()
	if _catalog_slots_tween != null and _catalog_slots_tween.is_valid():
		_catalog_slots_tween.kill()
	var catalog_x := _catalog_shown_x if _catalog_open else _catalog_hidden_x
	var player_x := _player_shown_x if _catalog_open else _player_hidden_x
	var spotlight_x := _spotlight_shown_x if _catalog_open else _spotlight_hidden_x
	_catalog_tween = create_tween()
	_catalog_tween.set_trans(Tween.TRANS_CUBIC)
	_catalog_tween.set_ease(Tween.EASE_OUT)
	_catalog_tween.tween_property(catalog, "position:x", catalog_x, 0.35)
	if is_instance_valid(_player):
		_catalog_tween.parallel().tween_property(_player, "position:x", player_x, 0.35)
	if is_instance_valid(_character_spotlight):
		_catalog_tween.parallel().tween_property(_character_spotlight, "position:x", spotlight_x, 0.35)
	_catalog_tween.finished.connect(_on_catalog_slide_finished)
	catalog_toggle.text = ""
	_sync_catalog_toggle_visual()
	if not _catalog_open:
		_equip_tween = _animate_panels(_get_equip_panels(), false, 0.07)
		_catalog_slots_tween = _animate_panels(_catalog_slot_panels, false, 0.025)
	if _stat_bars != null:
		if _catalog_open:
			_stat_bars.hide_panel()
		else:
			_stat_bars.show_panel()
			_stat_bars.refresh()

func _sync_catalog_toggle_visual() -> void:
	if catalog_toggle_visual != null:
		catalog_toggle_visual.set("open", _catalog_open)
func _on_catalog_slide_finished() -> void:
	if not _catalog_open:
		return
	if _catalog_slots_tween != null and _catalog_slots_tween.is_valid():
		_catalog_slots_tween.kill()
	if _equip_tween != null and _equip_tween.is_valid():
		_equip_tween.kill()
	_catalog_slots_tween = _animate_panels(_catalog_slot_panels, true, 0.035)
	_equip_tween = _animate_panels(_get_equip_panels(), true, 0.1)

func _get_equip_backdrop_parts() -> Array[Control]:
	var parts: Array[Control] = []
	for part in [_right_equip_frame, _left_equip_frame, _right_equip_tag, _left_equip_tag, _right_equip_accent, _left_equip_accent]:
		if part != null and is_instance_valid(part):
			parts.append(part)
	return parts

func _set_equip_backdrop_alpha(alpha: float) -> void:
	for part in _get_equip_backdrop_parts():
		part.modulate.a = alpha

func _tween_equip_backdrop(opened: bool) -> void:
	if _equip_backdrop_tween != null and _equip_backdrop_tween.is_valid():
		_equip_backdrop_tween.kill()
	_equip_backdrop_tween = create_tween()
	_equip_backdrop_tween.set_trans(Tween.TRANS_CUBIC)
	_equip_backdrop_tween.set_ease(Tween.EASE_OUT)
	for part in _get_equip_backdrop_parts():
		_equip_backdrop_tween.parallel().tween_property(part, "modulate:a", 1.0 if opened else 0.0, 0.15)

func _get_equip_panels() -> Array[Control]:
	var panels: Array[Control] = []
	if right_equip_slots != null:
		panels.append(right_equip_slots)
	if left_equip_slots != null:
		panels.append(left_equip_slots)
	return panels

func _get_catalog_slot_panels() -> Array[Control]:
	var panels: Array[Control] = []
	var right_slots := get_node_or_null("UI/HUD/Catalog/RightCatalogColumn/Slots") as Container
	var left_slots := get_node_or_null("UI/HUD/Catalog/LeftCatalogColumn/Slots") as Container
	for column in [right_slots, left_slots]:
		if column == null:
			continue
		for child in column.get_children():
			if child is Control and (child as Control).visible:
				panels.append(child as Control)
	return panels


func refresh_catalog_lock_state() -> void:
	for child in find_children("*", "LoadoutSlot", true, false):
		var loadout_slot := child as LoadoutSlot
		if loadout_slot != null and loadout_slot.slot_kind == "catalog":
			loadout_slot.refresh_lock_state()
	_refresh_catalog_columns()
	_catalog_slot_panels = _get_catalog_slot_panels()
	for panel in _catalog_slot_panels:
		_set_panel_pivot(panel)
		if _catalog_open:
			panel.modulate.a = 1.0
			panel.scale = Vector2.ONE


func _refresh_catalog_columns() -> void:
	var right_slots := get_node_or_null("UI/HUD/Catalog/RightCatalogColumn/Slots")
	var left_slots := get_node_or_null("UI/HUD/Catalog/LeftCatalogColumn/Slots")
	_set_catalog_column_visible(_right_catalog_column, _right_catalog_tag, right_slots)
	_set_catalog_column_visible(_left_catalog_column, _left_catalog_tag, left_slots)


func _set_catalog_column_visible(column: Control, tag: Control, slots: Node) -> void:
	var has_unlocked := false
	if slots != null:
		for child in slots.get_children():
			var loadout_slot := child as LoadoutSlot
			if loadout_slot != null and loadout_slot.item_scene != null and loadout_slot.is_core_unlocked():
				has_unlocked = true
				break
	if column != null:
		column.visible = has_unlocked
	if tag != null:
		tag.visible = has_unlocked


func _clear_locked_equipment(body: CharacterBody2D) -> void:
	var scene_props: Array[String] = ["Rslot1", "Rslot2", "Lslot1", "Lslot2"]
	for slot_index in range(scene_props.size()):
		var scene := body.get(scene_props[slot_index]) as PackedScene
		if scene == null:
			continue
		var core_id := CoreRegistry.get_id_for_scene(scene)
		if core_id.is_empty() or Game.run.is_unlocked(core_id):
			continue
		body.call("equip_slot", slot_index, null)
	for slot_index in [2, 3]:
		var support_core_id := str(body.call("get_support_core", slot_index))
		if support_core_id.is_empty() or Game.run.is_unlocked(support_core_id):
			continue
		body.call("equip_support_core", slot_index, "")


func _apply_fresh_run_loadout(body: CharacterBody2D) -> void:
	if body.get("Rslot1") != null:
		return
	var starter_id := ""
	for core_id in Game.run.unlocked_cores:
		var def := CoreRegistry.get_def(core_id)
		if str(def.get("side", "")) == "R":
			starter_id = core_id
			break
	if starter_id.is_empty():
		return
	var starter_scene := CoreRegistry.get_scene(starter_id)
	if starter_scene == null:
		return
	body.call("equip_slot", 0, starter_scene)


func _sync_equip_slots_from_body() -> void:
	var body := Game.get_player_body()
	if body == null:
		return
	var scene_props: Array[String] = ["Rslot1", "Rslot2", "Lslot1", "Lslot2"]
	for child in find_children("*", "LoadoutSlot", true, false):
		var loadout_slot := child as LoadoutSlot
		if loadout_slot == null or loadout_slot.slot_kind != "equip":
			continue
		if loadout_slot.slot_index < 0 or loadout_slot.slot_index >= scene_props.size():
			continue
		var scene := body.get(scene_props[loadout_slot.slot_index]) as PackedScene
		if scene == null:
			loadout_slot.clear_item()
			continue
		var core_id := CoreRegistry.get_id_for_scene(scene)
		loadout_slot.set_item(scene, _find_catalog_texture(core_id))


func _find_catalog_texture(core_id: String) -> Texture2D:
	if core_id.is_empty():
		return null
	for child in find_children("*", "LoadoutSlot", true, false):
		var loadout_slot := child as LoadoutSlot
		if loadout_slot != null and loadout_slot.slot_kind == "catalog" and loadout_slot.get_core_id() == core_id:
			return loadout_slot.item_texture
	return null

func _set_panel_pivot(panel: Control) -> void:
	var size := panel.size
	if size.x <= 0.0 or size.y <= 0.0:
		size = panel.custom_minimum_size
	panel.pivot_offset = size * 0.5

func _animate_panels(panels: Array[Control], appear: bool, stagger: float) -> Tween:
	var tween := create_tween()
	tween.set_parallel(true)
	tween.set_trans(Tween.TRANS_BACK)
	tween.set_ease(Tween.EASE_OUT if appear else Tween.EASE_IN)
	var last_index := maxi(panels.size() - 1, 0)
	for index in range(panels.size()):
		var panel := panels[index]
		if panel == null or not is_instance_valid(panel):
			continue
		_set_panel_pivot(panel)
		var order := index if appear else last_index - index
		var delay := float(order) * stagger
		if appear:
			panel.visible = true
			panel.modulate.a = 0.0
			panel.scale = Vector2(0.82, 0.82)
		else:
			panel.modulate.a = 1.0
			panel.scale = Vector2.ONE
		tween.tween_property(panel, "modulate:a", 1.0 if appear else 0.0, 0.18).set_delay(delay)
		tween.tween_property(panel, "scale", Vector2.ONE if appear else Vector2(0.82, 0.82), 0.24).set_delay(delay)
	if not appear:
		tween.finished.connect(_hide_panels.bind(panels))
	return tween

func _hide_panels(panels: Array[Control]) -> void:
	for panel in panels:
		if is_instance_valid(panel):
			panel.visible = false

func _on_slot_item_dropped(slot: LoadoutSlot, scene: PackedScene, source: LoadoutSlot) -> void:
	_hide_item_info(true)
	if scene == null:
		return
	var body := Game.get_player_body()
	if body == null:
		return
	var core_id := ""
	if source != null:
		core_id = source.get_support_core_id()
	if not core_id.is_empty():
		body.call("equip_support_core", slot.slot_index, core_id)
	else:
		body.call("equip_slot", slot.slot_index, scene)
	Game.capture_player_loadout()
	if _stat_bars != null:
		_stat_bars.refresh()

func _on_slot_item_cleared(slot: LoadoutSlot, _scene: PackedScene) -> void:
	_hide_item_info(true)
	if slot == null or slot.slot_kind != "equip":
		return
	var body := Game.get_player_body()
	if body == null:
		return
	if slot.slot_index >= 2:
		body.call("equip_support_core", slot.slot_index, "")
	else:
		body.call("equip_slot", slot.slot_index, null)
	Game.capture_player_loadout()
	if _stat_bars != null:
		_stat_bars.refresh()

func _on_catalog_slot_mouse_entered(slot: LoadoutSlot) -> void:
	if not _catalog_open or slot == null or _drag_in_progress:
		return
	_hide_item_info(true)
	_hover_slot = slot
	_hover_timer.start()

func _on_catalog_slot_mouse_exited(slot: LoadoutSlot) -> void:
	if _hover_slot == slot:
		_hide_item_info()

func _on_item_info_hover_timeout() -> void:
	var slot := _hover_slot
	if slot == null or not is_instance_valid(slot) or not _catalog_open or _drag_in_progress:
		return
	var info_name := slot.get_item_name()
	var description := slot.get_item_description()
	if info_name.is_empty() and description.is_empty():
		return
	if _core_tooltip == null or not is_instance_valid(_core_tooltip):
		return
	_core_tooltip.set_item_info(info_name, description, slot.side)
	_core_tooltip.anchor_to_button(slot.get_global_rect())
	_core_tooltip.show_tooltip()

func _hide_item_info(immediate: bool = false) -> void:
	_hover_slot = null
	if _hover_timer != null and is_instance_valid(_hover_timer):
		_hover_timer.stop()
	if _core_tooltip != null and is_instance_valid(_core_tooltip):
		_core_tooltip.hide_tooltip(immediate)

func _on_ready_pressed() -> void:
	Game.go_to_room()
