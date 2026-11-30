extends Node2D

@export var item_data: LoadoutItemData

func get_item_name() -> String:
	return item_data.name if item_data != null else ""

func get_item_description() -> String:
	return item_data.description if item_data != null else ""

@export var Preview_offset: Vector2 = Vector2(-128, -128)
@export var Frame_offset: Vector2 = Vector2.ZERO
@export var support_core: String = "grasshopper"
@export var bounce_multiplier: float = 1.3

var owner_body: Node2D = null

@onready var bounce_area: Area2D = $BounceArea
@onready var bounce_shape: CollisionShape2D = $BounceArea/BounceShape

func _ready() -> void:
	if not bounce_area.body_entered.is_connected(_on_bounce_area_body_entered):
		bounce_area.body_entered.connect(_on_bounce_area_body_entered)
	set_visible_for_body(null)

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

func get_support_core_id() -> String:
	return support_core

func set_owner_body(body: Node2D) -> void:
	owner_body = body
	set_visible_for_body(body)

func get_owner_body() -> Node2D:
	return owner_body

func is_owner_body(body: Node) -> bool:
	return is_instance_valid(owner_body) and body == owner_body

func get_facing_direction() -> Vector2:
	return Vector2.DOWN.rotated(global_rotation).normalized()

func get_bounce_multiplier() -> float:
	return bounce_multiplier

func get_ai_contact_offset(body_radius: float) -> float:
	var rectangle := bounce_shape.shape as RectangleShape2D
	var half_depth: float = rectangle.size.y * 0.5 if rectangle != null else 0.0
	return bounce_shape.position.dot(Vector2.DOWN) + half_depth + body_radius

func set_visible_for_body(active_body: Node2D) -> void:
	@warning_ignore("shadowed_variable_base_class")
	var show: bool = is_instance_valid(owner_body) and active_body == owner_body
	visible = show
	if is_instance_valid(bounce_area):
		bounce_area.monitoring = show
		bounce_area.monitorable = show
	if is_instance_valid(bounce_shape):
		bounce_shape.disabled = not show

func _on_bounce_area_body_entered(body: Node2D) -> void:
	if not is_owner_body(body):
		return
	var ball := body as CharacterBody2D
	if ball == null:
		return
	var facing := get_facing_direction()
	if facing.length_squared() < 0.0001:
		return
	facing = facing.normalized()
	var offset: Vector2 = ball.global_position - global_position
	if offset.dot(facing) <= 0.0:
		return
	var incoming: Vector2 = ball.velocity
	if incoming.dot(-facing) <= 0.0:
		return
	if ball.has_method("notify_turn_collision"):
		ball.call("notify_turn_collision")
	ball.velocity = incoming.bounce(facing) * bounce_multiplier
	if ball.has_method("_squash"):
		ball.call("_squash", facing)
	if "_was_colliding" in ball:
		ball.set("_was_colliding", true)
