extends RefCounted
class_name AiInventory

class SupportEntry:
	var slot: int = 2
	var core_id: String = ""
	var node: Node = null
	var remaining: int = 3
	var limit: int = 3
	var multiplier: float = 1.3
	var half_length: float = 50.0
	var contact_offset: float = 0.0
	var response_kind: String = "reflect"
	var boost_direction: Vector2 = Vector2.UP
	var boost_multiplier: float = 1.0
	var max_entry_angle_degrees: float = 90.0

var room: Node = null
var body: CharacterBody2D = null
var attack_items: Array = []
var support_entries: Array = []

static func damage_for_item(attacker: Node, item: Node, speed: float, context: Dictionary = {}) -> float:
	if item == null or not is_instance_valid(item):
		return 0.0
	if item.has_method("calculate_damage_with_context"):
		return float(item.call("calculate_damage_with_context", attacker, speed, context))
	if item.has_method("calculate_damage"):
		return float(item.call("calculate_damage", attacker, speed))
	return 0.0

func configure(target_room: Node, target_body: CharacterBody2D) -> void:
	room = target_room
	body = target_body
	refresh()

func refresh() -> void:
	attack_items = []
	support_entries = []
	if body == null:
		return
	_collect_attack("rslot1_instance")
	_collect_attack("rslot2_instance")
	_collect_support(2, "lslot1_instance")
	_collect_support(3, "lslot2_instance")
	_sync_body_core_ids()

func _collect_attack(property: String) -> void:
	var item: Node = body.get(property) as Node
	if item != null and item.has_method("calculate_damage"):
		attack_items.append(item)

func _collect_support(slot_index: int, property: String) -> void:
	var item: Node = body.get(property) as Node
	if item == null:
		return
	var core_id: String = ""
	if item.has_method("get_support_core_id"):
		core_id = str(item.call("get_support_core_id"))
	if core_id.is_empty():
		core_id = str(body.call("get_support_core", slot_index))
	if core_id.is_empty():
		return
	var entry := SupportEntry.new()
	entry.slot = slot_index
	entry.core_id = core_id
	entry.node = item
	entry.limit = _limit_for_core(core_id)
	entry.remaining = mini(_remaining_for_slot(slot_index - 2), entry.limit)
	if item.has_method("get_bounce_multiplier"):
		entry.multiplier = maxf(0.1, float(item.call("get_bounce_multiplier")))
	if item.has_method("get_ai_contact_offset"):
		var radius: float = float(body.call("get_body_radius")) if body.has_method("get_body_radius") else 32.0
		entry.contact_offset = float(item.call("get_ai_contact_offset", radius))
	if item.has_method("get_ai_response_kind"):
		entry.response_kind = str(item.call("get_ai_response_kind"))
	if item.has_method("get_ai_boost_direction"):
		var boost_direction: Vector2 = item.call("get_ai_boost_direction")
		if boost_direction.length_squared() > 0.000001:
			entry.boost_direction = boost_direction.normalized()
	if item.has_method("get_ai_boost_multiplier"):
		entry.boost_multiplier = maxf(0.1, float(item.call("get_ai_boost_multiplier")))
	if item.has_method("get_ai_max_entry_angle_degrees"):
		entry.max_entry_angle_degrees = maxf(1.0, float(item.call("get_ai_max_entry_angle_degrees")))
	if item.has_method("get_bounce_shape") and item.has_method("get_facing_direction"):
		entry.half_length = 50.0
	entry.half_length = _half_length_for_scene(core_id, entry.half_length)
	support_entries.append(entry)

func _sync_body_core_ids() -> void:
	if body == null or not body.has_method("equip_support_core"):
		return
	for entry in support_entries:
		body.call("equip_support_core", entry.slot, entry.core_id)

func _remaining_for_slot(slot: int) -> int:
	if room != null and room.has_method("get_support_counts"):
		var counts: Array = room.call("get_support_counts", body)
		if counts.size() > slot:
			return maxi(0, int(counts[slot]))
	return 3

func _limit_for_core(core_id: String) -> int:
	if room != null and room.has_method("get_support_limit"):
		return maxi(0, int(room.call("get_support_limit", core_id)))
	if core_id == "thrustpad":
		return 2
	return 3

func _half_length_for_scene(core_id: String, fallback: float) -> float:
	var scene := scene_for(core_id)
	if scene == null:
		return fallback
	var state: Object = scene.get_state()
	for i in range(state.get_node_count()):
		if state.get_node_type(i) != "CollisionShape2D":
			continue
		for property_index in range(state.get_node_property_count(i)):
			if state.get_node_property_name(i, property_index) != "shape":
				continue
			var shape: Resource = state.get_node_property_value(i, property_index) as Resource
			if shape is RectangleShape2D:
				return maxf(1.0, (shape as RectangleShape2D).size.x * 0.5)
	return fallback

func scene_for(core_id: String) -> PackedScene:
	if room != null and room.has_method("get_support_scene"):
		return room.call("get_support_scene", core_id) as PackedScene
	if core_id == "grasshopper":
		return load("res://Scenes/grasshopper.tscn") as PackedScene
	if core_id == "thrustpad":
		return load("res://Scenes/thrustpad.tscn") as PackedScene
	return null

func calculate_damage(speed: float, context: Dictionary = {}) -> float:
	var total: float = 0.0
	for item in attack_items:
		total += damage_for_item(body, item, speed, context)
	return total

func get_max_speed() -> float:
	if body == null:
		return 1100.0
	if body.has_method("get_max_launch_speed"):
		return float(body.call("get_max_launch_speed"))
	return float(body.get("max_drag")) * float(body.get("launch_force"))

func get_available_support_entries() -> Array:
	var result: Array = []
	for entry in support_entries:
		if entry.remaining > 0 and entry.limit > 0 and scene_for(entry.core_id) != null:
			result.append(entry)
	return result

func total_available_supports() -> int:
	var core_totals: Dictionary = {}
	var core_limits: Dictionary = {}
	for entry in get_available_support_entries():
		core_totals[entry.core_id] = int(core_totals.get(entry.core_id, 0)) + entry.remaining
		if not core_limits.has(entry.core_id):
			core_limits[entry.core_id] = maxi(0, entry.limit)
		else:
			core_limits[entry.core_id] = mini(int(core_limits[entry.core_id]), maxi(0, entry.limit))
	var total: int = 0
	for core_id in core_totals.keys():
		total += mini(int(core_totals[core_id]), int(core_limits[core_id]))
	return total

func has_multiple_support_types() -> bool:
	var slots: Dictionary = {}
	for entry in get_available_support_entries():
		slots[entry.slot] = true
	return slots.size() > 1
