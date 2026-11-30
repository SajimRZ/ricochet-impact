extends Node2D

@export var item_data: LoadoutItemData

func get_item_name() -> String:
	return item_data.name if item_data != null else ""

func get_item_description() -> String:
	return item_data.description if item_data != null else ""

@export var Preview_offset: Vector2 = Vector2(-101, -74)
@export var Frame_offset: Vector2 = Vector2(-16, 0)

var tracked_collisions: int = 0

func get_preview_offset() -> Vector2:
	return Preview_offset

func get_preview_texture() -> Texture2D:
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	return sprite.texture if sprite != null else null

func get_preview_transform() -> Transform2D:
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	return sprite.transform if sprite != null else Transform2D.IDENTITY

func get_frame_offset() -> Vector2:
	return Frame_offset

func on_turn_collision() -> void:
	tracked_collisions += 1

func reset_turn_counters() -> void:
	tracked_collisions = 0

func get_tracked_collisions() -> int:
	return tracked_collisions

func _get_attacker_attk(attacker: Node) -> float:
	if attacker == null:
		return 0.0
	var atk_value = attacker.get("Attk")
	return float(atk_value) if atk_value != null else 0.0

func calculate_damage(attacker: Node, _speed: float) -> float:
	return _damage_for_collision_count(attacker, tracked_collisions)

func calculate_damage_with_context(attacker: Node, _speed: float, context: Dictionary = {}) -> float:
	var collision_count: int = tracked_collisions
	if bool(context.get("simulated", false)):
		if context.has("collision_count"):
			collision_count = maxi(0, int(context["collision_count"]))
		elif context.has("bounces"):
			collision_count = maxi(0, int(context["bounces"]) + 1)
	return _damage_for_collision_count(attacker, collision_count)

func _damage_for_collision_count(attacker: Node, collision_count: int) -> float:
	var atk: float = _get_attacker_attk(attacker)
	if atk <= 0.0 or collision_count <= 0:
		return 0.0
	return 0.5 * atk * float(collision_count)

func apply_hit(attacker: Node, receiver: Node, impact_speed: float = -1.0) -> float:
	if receiver == null or not receiver.has_method("take_damage"):
		return 0.0
	var damage: float = calculate_damage(attacker, impact_speed)
	if damage > 0.0:
		receiver.take_damage(damage, attacker)
		return damage
	return 0.0
