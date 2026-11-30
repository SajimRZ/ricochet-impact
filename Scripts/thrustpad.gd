extends Node2D

@export var item_data: LoadoutItemData

func get_item_name() -> String:
	return item_data.name if item_data != null else ""

func get_item_description() -> String:
	return item_data.description if item_data != null else ""

signal activated(body: Node2D)

@export var Preview_offset: Vector2 = Vector2(-94, -64)
@export var Frame_offset: Vector2 = Vector2.ZERO
@export var support_core: String = "thrustpad"
@export_range(0.0, 1.0, 0.01) var entry_angle_error_ratio: float = 0.2
@export_range(0.0, 2.0, 0.01) var speed_boost_ratio: float = 0.8

var is_activated: bool = false
var owner_body: Node2D = null

@onready var trigger_area: Area2D = $TriggerArea
@onready var trigger_shape: CollisionShape2D = $TriggerArea/TriggerShape

func _ready() -> void:
	if not trigger_area.body_entered.is_connected(_on_trigger_area_body_entered):
		trigger_area.body_entered.connect(_on_trigger_area_body_entered)
	set_visible_for_body(null)

func _process(_delta: float) -> void:
	_sync_z_to_owner()

func set_owner_body(body: Node2D) -> void:
	owner_body = body
	set_visible_for_body(body)
	_sync_z_to_owner()

func get_owner_body() -> Node2D:
	return owner_body

func is_owner_body(body: Node2D) -> bool:
	return is_instance_valid(owner_body) and body == owner_body

func set_visible_for_body(active_body: Node2D) -> void:
	@warning_ignore("shadowed_variable_base_class")
	var show: bool = is_instance_valid(owner_body) and active_body == owner_body
	visible = show
	if is_instance_valid(trigger_area):
		trigger_area.monitoring = show
		trigger_area.monitorable = show
	if is_instance_valid(trigger_shape):
		trigger_shape.disabled = not show

func _sync_z_to_owner() -> void:
	if not is_instance_valid(owner_body):
		return
	if owner_body.z_index <= 0:
		owner_body.z_index = 1
	z_as_relative = owner_body.z_as_relative
	z_index = owner_body.z_index - 1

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

func get_entry_direction() -> Vector2:
	return Vector2.UP.rotated(global_rotation).normalized()

func get_max_entry_angle_error_degrees() -> float:
	return 90.0 * clampf(entry_angle_error_ratio, 0.0, 1.0)

func get_ai_contact_offset(body_radius: float) -> float:
	var shape_node := get_node_or_null("TriggerArea/TriggerShape") as CollisionShape2D
	var half_depth: float = 6.0
	if shape_node != null and shape_node.shape is RectangleShape2D:
		half_depth = maxf(0.0, (shape_node.shape as RectangleShape2D).size.y * 0.5)
	if shape_node != null:
		half_depth += shape_node.position.dot(Vector2.DOWN)
	return half_depth + maxf(0.0, body_radius)

func get_ai_response_kind() -> String:
	return "boost"

func get_ai_boost_direction() -> Vector2:
	return get_entry_direction()

func get_ai_boost_multiplier() -> float:
	return 1.0 + clampf(speed_boost_ratio, 0.0, 2.0)

func get_ai_max_entry_angle_degrees() -> float:
	return get_max_entry_angle_error_degrees()

func reset_activation() -> void:
	is_activated = false

func _get_body_velocity(body: Node2D) -> Vector2:
	if body is CharacterBody2D:
		return (body as CharacterBody2D).velocity
	if body is RigidBody2D:
		return (body as RigidBody2D).linear_velocity
	return Vector2.ZERO

func _set_body_velocity(body: Node2D, value: Vector2) -> void:
	if body is CharacterBody2D:
		(body as CharacterBody2D).velocity = value
	elif body is RigidBody2D:
		(body as RigidBody2D).linear_velocity = value

func _get_launch_speed(body: Node2D) -> float:
	if body.has_method("get_last_launch_speed"):
		var last_speed := maxf(0.0, float(body.call("get_last_launch_speed")))
		if last_speed > 0.0:
			return last_speed
	if body.has_method("get_max_launch_speed"):
		return maxf(0.0, float(body.call("get_max_launch_speed")))
	return 0.0

func _boost_speed(body: Node2D) -> void:
	var entry_direction := get_entry_direction()
	if entry_direction.length_squared() < 0.0001:
		return
	var incoming_speed := _get_body_velocity(body).length()
	var base_speed := maxf(_get_launch_speed(body), incoming_speed)
	if base_speed <= 0.0001:
		return
	var boosted_speed := base_speed * (1.0 + clampf(speed_boost_ratio, 0.0, 2.0))
	_set_body_velocity(body, entry_direction * boosted_speed)

func _entered_from_one_way_side(body: Node2D) -> bool:
	var entry_direction := get_entry_direction()
	if entry_direction.length_squared() < 0.0001:
		return false
	var offset := body.global_position - trigger_shape.global_position
	if offset.dot(-entry_direction) <= 0.0:
		return false
	var incoming := _get_body_velocity(body)
	if incoming.length_squared() <= 0.0001:
		return false
	var alignment := incoming.normalized().dot(entry_direction)
	return alignment >= cos(deg_to_rad(get_max_entry_angle_error_degrees()))

func _on_trigger_area_body_entered(body: Node2D) -> void:
	if not is_owner_body(body):
		return
	if not _entered_from_one_way_side(body):
		return
	_boost_speed(body)
	is_activated = true
	activated.emit(body)
