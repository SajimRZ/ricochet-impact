extends Node2D

@export var item_data: LoadoutItemData

func get_item_name() -> String:
	return item_data.name if item_data != null else ""

func get_item_description() -> String:
	return item_data.description if item_data != null else ""

@export var Preview_offset: Vector2 = Vector2(-128, -128)
@export var Frame_offset: Vector2 = Vector2.ZERO

var tracked_speed: float = 0.0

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
	if carrier != null:
		tracked_speed = carrier.velocity.length()
	else:
		tracked_speed = 0.0

func get_tracked_speed() -> float:
	return tracked_speed

func calculate_damage(attacker: Node, speed: float) -> float:
	var atk: float = 0.0
	var max_speed: float = 1100.0
	if attacker != null:
		var atk_value = attacker.get("Attk")
		if atk_value != null:
			atk = float(atk_value)
		var max_drag = attacker.get("max_drag")
		var launch_force = attacker.get("launch_force")
		if max_drag != null and launch_force != null:
			max_speed = float(max_drag) * float(launch_force)
	if speed <= 0.0 or max_speed <= 0.0 or atk <= 0.0:
		return 0.0
	var ratio: float = maxf(speed / max_speed, 0.0)
	# Exponential (power) curve
	return 3.0 * atk * pow(ratio, 2.0)

func calculate_damage_with_context(attacker: Node, speed: float, _context: Dictionary = {}) -> float:
	return calculate_damage(attacker, speed)

func apply_hit(attacker: Node, receiver: Node, impact_speed: float = -1.0) -> float:
	if receiver == null or not receiver.has_method("take_damage"):
		return 0.0
	var speed: float = tracked_speed
	if speed <= 0.0 and impact_speed >= 0.0:
		speed = impact_speed
	var damage: float = calculate_damage(attacker, speed)
	if damage > 0.0:
		receiver.take_damage(damage, attacker)
		return damage
	return 0.0
