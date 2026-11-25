extends Node2D

const PLAYER_BUTTON_GAP := 20.0

@onready var player_anchor: Node2D = $PlayerAnchor
@onready var ready_button: Button = $UI/HUD/ReadyFrame/ReadyInner/ReadyButton
@onready var catalog: Control = $UI/HUD/Catalog
@onready var catalog_toggle: Button = $UI/HUD/CatalogToggle
@onready var right_equip_slots: Control = $UI/HUD/RightEquipSlots
@onready var left_equip_slots: Control = $UI/HUD/LeftEquipSlots

var _catalog_open := false
var _catalog_shown_x := 0.0
var _catalog_hidden_x := 0.0
var _catalog_travel := 0.0
var _player: Node2D
var _player_shown_x := 0.0
var _player_hidden_x := 0.0
var _catalog_tween: Tween

func _ready() -> void:
	_catalog_shown_x = catalog.position.x
	_catalog_hidden_x = _catalog_shown_x - maxf(catalog.size.x, 300.0) - 40.0
	_catalog_travel = _catalog_shown_x - _catalog_hidden_x
	catalog.position = Vector2(_catalog_hidden_x, catalog.position.y)
	right_equip_slots.visible = false
	left_equip_slots.visible = false
	catalog_toggle.text = ">"
	if not catalog_toggle.pressed.is_connected(_on_catalog_toggle_pressed):
		catalog_toggle.pressed.connect(_on_catalog_toggle_pressed)
	Game.mount_player(self, player_anchor.position)
	_player = Game.get_player()
	_player_shown_x = _player.position.x
	_player_hidden_x = _player_shown_x - _catalog_travel + PLAYER_BUTTON_GAP
	_player.position = Vector2(_player_hidden_x, _player.position.y)
	var body := Game.get_player_body()
	if body != null:
		body.set_turn_active(false)
		for slot_index in range(4):
			body.call("equip_slot", slot_index, null)
		body.call("equip_support_core", 2, "")
		body.call("equip_support_core", 3, "")
		Game.capture_player_loadout()
	for slot in find_children("*", "LoadoutSlot", true, false):
		var loadout_slot := slot as LoadoutSlot
		if not loadout_slot.item_dropped.is_connected(_on_slot_item_dropped):
			loadout_slot.item_dropped.connect(_on_slot_item_dropped)
		if not loadout_slot.item_cleared.is_connected(_on_slot_item_cleared):
			loadout_slot.item_cleared.connect(_on_slot_item_cleared)
	ready_button.pressed.connect(_on_ready_pressed)
	ready_button.grab_focus()

func _on_catalog_toggle_pressed() -> void:
	_catalog_open = not _catalog_open
	if _catalog_tween != null and _catalog_tween.is_valid():
		_catalog_tween.kill()
	var catalog_x := _catalog_shown_x if _catalog_open else _catalog_hidden_x
	var player_x := _player_shown_x if _catalog_open else _player_hidden_x
	_catalog_tween = create_tween()
	_catalog_tween.set_trans(Tween.TRANS_CUBIC)
	_catalog_tween.set_ease(Tween.EASE_OUT)
	_catalog_tween.tween_property(catalog, "position:x", catalog_x, 0.35)
	if is_instance_valid(_player):
		_catalog_tween.parallel().tween_property(_player, "position:x", player_x, 0.35)
	_catalog_tween.finished.connect(_on_catalog_slide_finished)
	catalog_toggle.text = "<" if _catalog_open else ">"
	if not _catalog_open:
		right_equip_slots.visible = false
		left_equip_slots.visible = false

func _on_catalog_slide_finished() -> void:
	if not _catalog_open:
		return
	right_equip_slots.visible = true
	left_equip_slots.visible = true

func _on_slot_item_dropped(slot: LoadoutSlot, scene: PackedScene, source: LoadoutSlot) -> void:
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

func _on_slot_item_cleared(slot: LoadoutSlot, _scene: PackedScene) -> void:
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

func _on_ready_pressed() -> void:
	Game.go_to_room()
