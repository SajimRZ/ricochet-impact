extends Node2D

@onready var camera: Camera2D = $Camera2D
@onready var end_turn_button: Button = $UI/EndTurnButton
@onready var restart_level_button: Button = $UI/RestartLevelButton
@onready var player_spawn: Node2D = $PlayerSpawn
@onready var support_core_slots: Control = $UI/SupportCoreSlots
@onready var slot1_button: Button = $UI/SupportCoreSlots/Slot1Button
@onready var slot2_button: Button = $UI/SupportCoreSlots/Slot2Button
@onready var slot1_count: Label = $UI/SupportCoreSlots/Slot1Count
@onready var slot2_count: Label = $UI/SupportCoreSlots/Slot2Count
@onready var turn_announcement: Control = $UI/TurnAnnouncement
@onready var round_start_label: Label = $UI/TurnAnnouncement/TurnAnnouncementBox/RoundStartLabel
@onready var turn_label: Label = $UI/TurnAnnouncement/TurnAnnouncementBox/TurnLabel

@export var window_size: Vector2i = Vector2i(512, 512)
@export var room_size: Vector2 = Vector2(512, 512)

const BODY_GROUP: String = "body"
const SUPPORT_LIMIT_PER_CORE: int = 3
const SUPPORT_CORE_LIMITS: Dictionary = {
	"grasshopper": 3,
	"thrustpad": 2,
}
const SUPPORT_SCENES: Dictionary = {
	"grasshopper": preload("res://Scenes/grasshopper.tscn"),
	"thrustpad": preload("res://Scenes/thrustpad.tscn")
}
const SUPPORT_ROTATION_STEP: float = PI / 12.0
const ANNOUNCEMENT_HOLD_SECONDS: float = 0.6
const ANNOUNCEMENT_FADE_SECONDS: float = 1.0

var _bodies: Array[CharacterBody2D] = []
var _turn_index: int = -1
var _active_body: CharacterBody2D = null
var _waiting_for_camera: bool = false
var _support_states: Dictionary = {}
var _selected_support_slot: int = -1
var _support_rotation: float = 0.0
var _last_support_instance: Node2D = null
var _zoom_toggled: bool = false
var _announcing_turn: bool = false
var _announcement_tween: Tween = null
var _round_start_shown: bool = false
var _shield_aim_instance: Node2D = null
var _shield_aim_pending: bool = false
var _shield_aim_locked: bool = true

func _ready() -> void:
	_apply_room_size()
	camera.connect("reached_target", _on_camera_reached_target)
	end_turn_button.pressed.connect(_on_end_turn_pressed)
	restart_level_button.pressed.connect(_on_restart_level_pressed)
	slot1_button.pressed.connect(_on_support_slot_pressed.bind(0))
	slot2_button.pressed.connect(_on_support_slot_pressed.bind(1))
	child_entered_tree.connect(_on_child_tree_changed)
	child_exiting_tree.connect(_on_child_tree_changed)
	Game.mount_player(self, player_spawn.position)
	Game.capture_player_loadout()
	_sync_bodies(true)

func _apply_room_size() -> void:
	window_size.x = maxi(window_size.x, 128)
	window_size.y = maxi(window_size.y, 128)
	room_size.x = maxf(room_size.x, float(window_size.x))
	room_size.y = maxf(room_size.y, float(window_size.y))
	get_window().size = window_size

	var bigger_than_view: bool = room_size.x > float(window_size.x) or room_size.y > float(window_size.y)
	camera.limit_enabled = bigger_than_view
	if bigger_than_view:
		camera.limit_left = 0
		camera.limit_top = 0
		camera.limit_right = int(room_size.x)
		camera.limit_bottom = int(room_size.y)
	else:
		camera.limit_left = -10000000
		camera.limit_top = -10000000
		camera.limit_right = 10000000
		camera.limit_bottom = 10000000

func _process(_delta: float) -> void:
	_update_shield_aim()
	_update_button()
	_update_support_ui()
	_update_camera_zoom()

func _is_player_turn() -> bool:
	return _active_body != null and is_instance_valid(_active_body) and bool(_active_body.get("allow_player_input"))

func _update_camera_zoom() -> void:
	camera.set_zoom_out(_zoom_toggled and _is_player_turn())

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if key_event.keycode != KEY_TAB:
		return
	if key_event.pressed and not key_event.echo:
		_zoom_toggled = not _zoom_toggled
		_update_camera_zoom()
	if _is_player_turn():
		get_viewport().set_input_as_handled()

func _refresh_bodies() -> void:
	_bodies.clear()
	for node in get_tree().get_nodes_in_group(BODY_GROUP):
		var body := node as CharacterBody2D
		if body == null or not body.has_method("set_turn_active"):
			continue
		if not is_ancestor_of(body):
			continue
		_bodies.append(body)

func _sync_bodies(snap: bool) -> void:
	if not is_inside_tree():
		return
	_refresh_bodies()
	if _active_body != null and (not is_instance_valid(_active_body) or not _active_body in _bodies):
		var next_index: int = clampi(_turn_index, 0, maxi(_bodies.size() - 1, 0))
		_active_body = null
		_waiting_for_camera = false
		if _bodies.is_empty():
			_turn_index = -1
			_update_button()
			return
		_start_turn(next_index, snap)
		return
	if _active_body != null:
		_turn_index = _bodies.find(_active_body)
	elif not _waiting_for_camera and not _bodies.is_empty():
		_start_turn(0, snap)
	_update_button()

func _start_turn(index: int, snap: bool) -> void:
	if _announcement_tween != null and _announcement_tween.is_valid():
		_announcement_tween.kill()
	_announcing_turn = false
	if _bodies.is_empty():
		_reset_shield_aim()
		_active_body = null
		_turn_index = -1
		_waiting_for_camera = false
		turn_announcement.visible = false
		_update_button()
		return

	_turn_index = posmod(index, _bodies.size())
	var next_body: CharacterBody2D = _bodies[_turn_index]
	_recharge_support(next_body)
	if next_body.has_method("deactivate_equipped_shield"):
		next_body.call("deactivate_equipped_shield")
	if _active_body != null and is_instance_valid(_active_body) and _active_body != next_body:
		_active_body.call("set_turn_active", false)
		_zoom_toggled = false

	_active_body = next_body
	_reset_shield_aim()
	if _is_player_turn() and _active_body.has_method("get_equipped_shield"):
		var shield := _active_body.call("get_equipped_shield") as Node2D
		if is_instance_valid(shield) and not _is_shield_broken(shield):
			_shield_aim_instance = shield
	_shield_aim_pending = is_instance_valid(_shield_aim_instance)
	_shield_aim_locked = not _shield_aim_pending
	_update_support_visibility()
	_waiting_for_camera = true
	var arrived: bool = bool(camera.call("follow_body", next_body, snap))
	if arrived:
		_waiting_for_camera = false
		_begin_turn_announcement()

func _activate_body() -> void:
	if _active_body == null or not is_instance_valid(_active_body):
		return
	_active_body.call("set_turn_active", true)
	_update_button()

func _begin_turn_announcement() -> void:
	if _active_body == null or not is_instance_valid(_active_body):
		_activate_body()
		return
	if _announcement_tween != null and _announcement_tween.is_valid():
		_announcement_tween.kill()
	_announcing_turn = true
	round_start_label.visible = not _round_start_shown
	turn_label.text = "%s TURN" % _turn_owner_name(_active_body)
	turn_announcement.modulate.a = 1.0
	turn_announcement.visible = true
	_round_start_shown = true
	var announced_body: CharacterBody2D = _active_body
	_announcement_tween = create_tween()
	_announcement_tween.tween_interval(ANNOUNCEMENT_HOLD_SECONDS)
	_announcement_tween.tween_property(turn_announcement, "modulate:a", 0.0, ANNOUNCEMENT_FADE_SECONDS)
	_announcement_tween.tween_callback(_finish_turn_announcement.bind(announced_body))

func _finish_turn_announcement(body: CharacterBody2D) -> void:
	if _active_body != body:
		return
	_announcing_turn = false
	turn_announcement.visible = false
	_activate_body()

func _turn_owner_name(body: Node) -> String:
	if body == null or not is_instance_valid(body):
		return ""
	var turn_owner: Node = body.get_parent()
	if turn_owner == null or turn_owner == self:
		turn_owner = body
	return turn_owner.name.to_upper()

func _reset_shield_aim() -> void:
	if is_instance_valid(_shield_aim_instance) and _shield_aim_instance.has_method("cancel_aim"):
		_shield_aim_instance.call("cancel_aim")
	_shield_aim_instance = null
	_shield_aim_pending = false
	_shield_aim_locked = true

func _is_shield_broken(shield: Node2D) -> bool:
	return is_instance_valid(shield) and shield.has_method("is_broken") and bool(shield.call("is_broken"))

func _is_shield_aim_ready() -> bool:
	if _shield_aim_pending and _is_shield_broken(_shield_aim_instance):
		return true
	return not _shield_aim_pending or _shield_aim_locked

func _update_shield_aim() -> void:
	if not _shield_aim_pending or _shield_aim_locked:
		return
	if not is_instance_valid(_shield_aim_instance):
		_shield_aim_pending = false
		_shield_aim_locked = true
		return
	if _is_shield_broken(_shield_aim_instance):
		_shield_aim_instance = null
		_shield_aim_pending = false
		_shield_aim_locked = true
		return
	if _waiting_for_camera or _announcing_turn or _active_body == null:
		return
	if not bool(_active_body.call("can_end_turn")):
		return
	if not bool(_shield_aim_instance.call("is_aiming")):
		_shield_aim_instance.call("begin_aiming")
	_shield_aim_instance.call("aim_at", get_global_mouse_position())

func _lock_shield_aim() -> void:
	if _shield_aim_locked or not is_instance_valid(_shield_aim_instance):
		return
	if not bool(_shield_aim_instance.call("is_aiming")):
		return
	_shield_aim_instance.call("lock_aim")
	_shield_aim_locked = true
	_update_button()

func _update_support_visibility() -> void:
	for child in get_children():
		if child.has_method("set_visible_for_body"):
			child.call("set_visible_for_body", _active_body)

func _on_camera_reached_target() -> void:
	if not _waiting_for_camera:
		return
	_waiting_for_camera = false
	_begin_turn_announcement()

func _on_end_turn_pressed() -> void:
	if _active_body == null or not is_instance_valid(_active_body) or _waiting_for_camera or _announcing_turn:
		return
	if not bool(_active_body.call("can_end_turn")) or not _is_shield_aim_ready():
		return
	_active_body.call("set_turn_active", false)
	_start_turn(_turn_index + 1, false)

func request_end_turn(body: CharacterBody2D) -> bool:
	if body == null or not is_instance_valid(body):
		return false
	if body != _active_body or _waiting_for_camera or _announcing_turn:
		return false
	if not bool(body.call("can_end_turn")) or not _is_shield_aim_ready():
		return false
	_active_body.call("set_turn_active", false)
	_start_turn(_turn_index + 1, false)
	return true

func is_free_support_position(world_pos: Vector2, exclude_node: Node = null) -> bool:
	return _is_free_world_position(world_pos, exclude_node)

func _reset_shield_thresholds() -> void:
	for body in _bodies:
		if is_instance_valid(body) and body.has_method("reset_shield_threshold"):
			body.call("reset_shield_threshold")

func _on_restart_level_pressed() -> void:
	_reset_shield_thresholds()
	Game.reset_player()
	Game.unmount_player()
	get_tree().reload_current_scene()

func _update_button() -> void:
	var can_end: bool = _active_body != null and is_instance_valid(_active_body) and not _waiting_for_camera and not _announcing_turn and bool(_active_body.call("can_end_turn")) and _is_shield_aim_ready()
	end_turn_button.visible = can_end
	end_turn_button.disabled = not can_end

func _on_child_tree_changed(_node: Node) -> void:
	_sync_bodies.call_deferred(false)

func get_support_limit(core_id: String) -> int:
	if SUPPORT_CORE_LIMITS.has(core_id):
		return maxi(0, int(SUPPORT_CORE_LIMITS[core_id]))
	return maxi(0, SUPPORT_LIMIT_PER_CORE)

func get_support_counts(body: Node) -> Array:
	var result: Array = []
	for slot in range(2):
		var core_id: String = ""
		if body != null and body.has_method("get_support_core"):
			core_id = str(body.call("get_support_core", 2 + slot))
		result.append(0 if core_id.is_empty() else get_support_limit(core_id))
	return result

func get_support_scene(core_id: String) -> PackedScene:
	return SUPPORT_SCENES.get(core_id) as PackedScene

func _get_support_state(body: Node) -> Dictionary:
	var key := body.get_instance_id()
	if not _support_states.has(key):
		_support_states[key] = {
			"counts": get_support_counts(body),
			"placed": {}
		}
	return _support_states[key]

func _recharge_support(body: Node) -> void:
	var state := _get_support_state(body)
	state["counts"] = get_support_counts(body)

func _update_support_ui() -> void:
	var can_place := _active_body != null and is_instance_valid(_active_body) and not _waiting_for_camera and not _announcing_turn
	if can_place:
		can_place = bool(_active_body.get("turn_active")) and not bool(_active_body.get("_turn_launched"))
	support_core_slots.visible = can_place
	if not can_place:
		_selected_support_slot = -1
		slot1_button.disabled = true
		slot2_button.disabled = true
		return
	var state := _get_support_state(_active_body)
	var counts: Array = state["counts"]
	slot1_count.text = str(int(counts[0]))
	slot2_count.text = str(int(counts[1]))
	var core1 := str(_active_body.call("get_support_core", 2))
	var core2 := str(_active_body.call("get_support_core", 3))
	slot1_button.disabled = core1.is_empty() or int(counts[0]) <= 0
	slot2_button.disabled = core2.is_empty() or int(counts[1]) <= 0
	if _selected_support_slot == 0 and slot1_button.disabled:
		_selected_support_slot = -1
	if _selected_support_slot == 1 and slot2_button.disabled:
		_selected_support_slot = -1
	slot1_button.modulate = Color(1.0, 1.0, 1.0, 1.0) if _selected_support_slot == 0 else Color(0.7, 0.7, 0.7, 1.0)
	slot2_button.modulate = Color(1.0, 1.0, 1.0, 1.0) if _selected_support_slot == 1 else Color(0.7, 0.7, 0.7, 1.0)

func _on_support_slot_pressed(slot: int) -> void:
	if not support_core_slots.visible or _active_body == null or not is_instance_valid(_active_body):
		return
	var core_id := str(_active_body.call("get_support_core", 2 + slot))
	if core_id.is_empty():
		return
	var state := _get_support_state(_active_body)
	var counts: Array = state["counts"]
	if int(counts[slot]) <= 0:
		return
	_selected_support_slot = slot

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo:
			if key_event.keycode == KEY_1:
				_on_support_slot_pressed(0)
				get_viewport().set_input_as_handled()
			elif key_event.keycode == KEY_2:
				_on_support_slot_pressed(1)
				get_viewport().set_input_as_handled()
		return
	if not (event is InputEventMouseButton):
		return
	var mouse_event := event as InputEventMouseButton
	if not mouse_event.pressed:
		return
	var shield_aim_visible: bool = (
		_shield_aim_pending
		and not _shield_aim_locked
		and is_instance_valid(_shield_aim_instance)
		and bool(_shield_aim_instance.call("is_aiming"))
	)
	if mouse_event.button_index == MOUSE_BUTTON_LEFT and shield_aim_visible:
		_lock_shield_aim()
		get_viewport().set_input_as_handled()
		return
	if mouse_event.button_index == MOUSE_BUTTON_WHEEL_UP or mouse_event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		if not support_core_slots.visible:
			return
		var direction: float = 1.0 if mouse_event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
		_support_rotation += direction * SUPPORT_ROTATION_STEP
		if is_instance_valid(_last_support_instance):
			_last_support_instance.rotation = _support_rotation
		get_viewport().set_input_as_handled()
		return
	if mouse_event.button_index == MOUSE_BUTTON_LEFT:
		_try_place_support_core(get_global_mouse_position())

func _try_place_support_core(world_pos: Vector2) -> void:
	if _selected_support_slot < 0 or not support_core_slots.visible:
		return
	place_support_core(_active_body, _selected_support_slot, world_pos, _support_rotation)

func place_support_core(body: CharacterBody2D, slot: int, world_pos: Vector2, support_rotation: float) -> bool:
	if body == null or not is_instance_valid(body) or body != _active_body:
		return false
	if slot < 0 or slot > 1 or _waiting_for_camera:
		return false
	if bool(body.get("_turn_launched")) or not bool(body.get("turn_active")):
		return false
	var core_id := str(body.call("get_support_core", 2 + slot))
	if core_id.is_empty():
		return false
	var state := _get_support_state(body)
	var counts: Array = state["counts"]
	if int(counts[slot]) <= 0:
		return false
	if not _is_free_world_position(world_pos):
		return false
	var scene := SUPPORT_SCENES.get(core_id) as PackedScene
	if scene == null:
		return false
	counts[slot] = int(counts[slot]) - 1
	var inst := scene.instantiate() as Node2D
	add_child(inst)
	inst.global_position = world_pos
	inst.rotation = support_rotation
	if inst.has_method("set_owner_body"):
		inst.call("set_owner_body", body)
	_last_support_instance = inst
	var placed: Dictionary = state["placed"]
	if not placed.has(core_id):
		placed[core_id] = []
	var list: Array = placed[core_id]
	if list.size() >= get_support_limit(core_id):
		var oldest := list.pop_front() as Node2D
		if is_instance_valid(oldest):
			oldest.queue_free()
	list.append(inst)
	return true

func _is_free_world_position(world_pos: Vector2, exclude_node: Node = null) -> bool:
	var space := get_world_2d().direct_space_state
	var query := PhysicsPointQueryParameters2D.new()
	query.position = world_pos
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hits := space.intersect_point(query, 32)
	for hit in hits:
		var collider := hit.collider as Node
		if collider == null:
			continue
		if exclude_node != null and (collider == exclude_node or _is_descendant_of(collider, exclude_node)):
			continue
		if collider.is_in_group("body") or collider.is_in_group("wall"):
			return false
	return true

func _is_descendant_of(node: Node, ancestor: Node) -> bool:
	var current: Node = node
	while current != null:
		if current == ancestor:
			return true
		current = current.get_parent()
	return false
