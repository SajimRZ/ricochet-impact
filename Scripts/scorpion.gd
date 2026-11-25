extends Node2D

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

func _physics_process(_delta: float) -> void:
	var carrier := get_parent() as CharacterBody2D
	if carrier != null and carrier.has_method("get_turn_collision_count"):
		tracked_collisions = int(carrier.call("get_turn_collision_count"))
	else:
		tracked_collisions = 0

func get_tracked_collisions() -> int:
	return tracked_collisions

func calculate_damage(attacker: Node, _speed: float) -> float:
	var atk: float = 0.0
	var collision_count: int = tracked_collisions
	if attacker != null:
		var atk_value = attacker.get("Attk")
		if atk_value != null:
			atk = float(atk_value)
		if attacker.has_method("get_turn_collision_count"):
			collision_count = int(attacker.call("get_turn_collision_count"))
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
