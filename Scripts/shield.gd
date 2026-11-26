extends "res://Scripts/kogetsu.gd"

@export var block_multiplier: float = 1.0
@export var guard_distance: float = 24.0
@export var damage_threshold: float = 100.0
@export var absorb_visible_duration: float = 1.5
@export var break_fly_duration: float = 0.5
@export var break_fly_distance: float = 150.0

var owner_body: Node2D = null

@onready var block_area: Area2D = $BlockArea
@onready var block_shape: CollisionShape2D = $BlockArea/BlockShape

var _aiming: bool = false
var _guard_active: bool = false
var _broken: bool = false
var _visible_requested: bool = false
var _absorb_flash_time: float = 0.0
var _absorb_tween: Tween = null
var _break_tween: Tween = null
var _initial_damage_threshold: float = 100.0
var _initial_position: Vector2 = Vector2.ZERO
var _initial_rotation: float = 0.0

func _ready() -> void:
	_initial_damage_threshold = damage_threshold
	_initial_position = position
	_initial_rotation = rotation
	if owner_body == null:
		owner_body = get_parent() as Node2D
	set_visible_for_body(null)

func get_facing_direction() -> Vector2:
	return Vector2.DOWN.rotated(block_area.global_rotation).normalized()

func calculate_damage(_attacker: Node, _speed: float) -> float:
	return 0.0

func calculate_damage_with_context(_attacker: Node, _speed: float, _context: Dictionary = {}) -> float:
	return 0.0

func apply_hit(_attacker: Node, _receiver: Node, _impact_speed: float = -1.0) -> float:
	return 0.0

func set_owner_body(body: Node2D) -> void:
	owner_body = body
	set_visible_for_body(body)

func get_owner_body() -> Node2D:
	return owner_body

func is_owner_body(body: Node) -> bool:
	return is_instance_valid(owner_body) and body == owner_body

func set_visible_for_body(active_body: Node2D) -> void:
	var show_guard: bool = is_instance_valid(owner_body) and active_body == owner_body
	set_guard_visible(show_guard)
	set_guard_active(show_guard)

func set_shield_visible(value: bool) -> void:
	set_guard_visible(value)
	set_guard_active(value)

func set_guard_visible(value: bool) -> void:
	_visible_requested = value and not _broken
	_refresh_visibility()

func _refresh_visibility() -> void:
	if _broken:
		visible = false
		return
	visible = _visible_requested or _absorb_flash_time > 0.0

func flash_absorb(amount: float) -> void:
	if _broken or amount <= 0.0:
		return
	_absorb_flash_time = absorb_visible_duration
	_refresh_visibility()
	if _absorb_tween != null and _absorb_tween.is_valid():
		_absorb_tween.kill()
	_absorb_tween = create_tween()
	_absorb_tween.tween_property(self, "scale", Vector2(1.12, 1.12), 0.08).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_absorb_tween.tween_property(self, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _process(delta: float) -> void:
	if _absorb_flash_time <= 0.0:
		return
	_absorb_flash_time = maxf(0.0, _absorb_flash_time - delta)
	_refresh_visibility()

func set_guard_active(value: bool) -> void:
	_guard_active = value and not _broken
	_apply_block_state()

func _apply_block_state() -> void:
	if is_instance_valid(block_area):
		block_area.monitoring = _guard_active
		block_area.monitorable = _guard_active
	if is_instance_valid(block_shape):
		block_shape.disabled = not _guard_active

func begin_aiming() -> void:
	if _broken:
		return
	if owner_body == null:
		owner_body = get_parent() as Node2D
	_aiming = true
	set_guard_visible(true)
	set_guard_active(true)

func aim_at(world_target: Vector2) -> void:
	if _broken or not _aiming or not is_instance_valid(owner_body):
		return
	var local_target: Vector2 = owner_body.to_local(world_target)
	if local_target.length_squared() < 0.0001:
		return
	var direction: Vector2 = local_target.normalized()
	position = direction * guard_distance
	rotation = direction.angle()

func aim_in_world_direction(world_direction: Vector2) -> void:
	if _broken or not _aiming or not is_instance_valid(owner_body):
		return
	if world_direction.length_squared() < 0.0001:
		return
	var direction: Vector2 = world_direction.normalized()
	if absf(owner_body.global_rotation) > 0.0001:
		direction = world_direction.rotated(-owner_body.global_rotation).normalized()
	position = direction * guard_distance
	rotation = direction.angle()

func set_guard_direction(world_direction: Vector2, keep_visible: bool = false) -> bool:
	if _broken or world_direction.length_squared() < 0.0001:
		return false
	if not _aiming:
		begin_aiming()
	aim_in_world_direction(world_direction)
	lock_aim()
	if keep_visible:
		set_guard_visible(true)
	return true

func lock_aim() -> void:
	if _broken or not _aiming:
		return
	_aiming = false
	set_guard_visible(false)
	set_guard_active(true)

func cancel_aim() -> void:
	if not _aiming:
		return
	_aiming = false
	set_guard_visible(false)
	set_guard_active(false)

func is_aiming() -> bool:
	return _aiming

func is_guard_active() -> bool:
	return _guard_active

func is_broken() -> bool:
	return _broken

func get_damage_threshold() -> float:
	return damage_threshold

func consume_damage(amount: float) -> float:
	if _broken or amount <= 0.0:
		return damage_threshold
	damage_threshold = maxf(0.0, damage_threshold - amount)
	if damage_threshold <= 0.0:
		_break_shield()
	return damage_threshold

func reset_damage_threshold() -> void:
	if _absorb_tween != null and _absorb_tween.is_valid():
		_absorb_tween.kill()
	if _break_tween != null and _break_tween.is_valid():
		_break_tween.kill()
	_broken = false
	damage_threshold = _initial_damage_threshold
	_aiming = false
	_guard_active = false
	_visible_requested = false
	_absorb_flash_time = 0.0
	position = _initial_position
	rotation = _initial_rotation
	scale = Vector2.ONE
	modulate.a = 1.0
	z_index = 0
	visible = false
	_apply_block_state()

func _break_shield() -> void:
	if _broken:
		return
	_broken = true
	damage_threshold = 0.0
	_aiming = false
	_guard_active = false
	_visible_requested = false
	_absorb_flash_time = 0.0
	_apply_block_state()
	_start_break_flight()

func _start_break_flight() -> void:
	if _absorb_tween != null and _absorb_tween.is_valid():
		_absorb_tween.kill()
	if _break_tween != null and _break_tween.is_valid():
		_break_tween.kill()
	visible = true
	modulate.a = 1.0
	scale = Vector2.ONE
	z_index = 50
	var start_position: Vector2 = position
	var flight_offset: Vector2 = get_facing_direction() * break_fly_distance + Vector2.UP * (break_fly_distance * 0.35)
	_break_tween = create_tween()
	_break_tween.set_parallel(true)
	_break_tween.tween_property(self, "position", start_position + flight_offset, break_fly_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_break_tween.tween_property(self, "rotation", rotation + deg_to_rad(540.0), break_fly_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_break_tween.tween_property(self, "scale", Vector2(0.25, 0.25), break_fly_duration).set_ease(Tween.EASE_IN)
	_break_tween.tween_property(self, "modulate:a", 0.0, break_fly_duration).set_ease(Tween.EASE_IN)
	_break_tween.set_parallel(false)
	_break_tween.tween_callback(_finish_break_flight)

func _finish_break_flight() -> void:
	visible = false

func is_hit_guarded(attacker: Node2D, incoming_velocity: Vector2 = Vector2.ZERO, contact_position: Variant = null) -> bool:
	if not _guard_active or attacker == null or is_owner_body(attacker):
		return false
	if not is_instance_valid(owner_body) or not is_instance_valid(block_area) or not is_instance_valid(block_shape):
		return false
	var rect := block_shape.shape as RectangleShape2D
	if rect == null or rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return false
	var facing := get_facing_direction()
	if facing.length_squared() < 0.0001:
		return false
	var attacker_to_guard: Vector2 = attacker.global_position - owner_body.global_position
	if attacker_to_guard.length_squared() > 0.0001 and attacker_to_guard.normalized().dot(facing.normalized()) > 0.0:
		if _is_world_point_in_block(attacker.global_position, _get_body_radius(attacker)):
			return true
	if incoming_velocity.length_squared() < 0.0001:
		return false
	var source_direction: Vector2 = -incoming_velocity.normalized()
	if source_direction.dot(facing.normalized()) <= 0.0:
		return false
	if contact_position is Vector2:
		return _is_world_point_in_block(contact_position, _get_body_radius(attacker))
	return true

func _is_world_point_in_block(world_position: Vector2, radius: float) -> bool:
	var rect := block_shape.shape as RectangleShape2D
	if rect == null:
		return false
	var half_size: Vector2 = rect.size * 0.5
	var center: Vector2 = block_shape.position
	var point_local: Vector2 = block_area.to_local(world_position)
	var closest: Vector2 = point_local.clamp(center - half_size, center + half_size)
	return point_local.distance_squared_to(closest) <= radius * radius

func _get_body_radius(body: Node2D) -> float:
	var collision := body.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collision == null or collision.shape == null:
		return 32.0
	var circle := collision.shape as CircleShape2D
	if circle != null:
		return circle.radius
	var rect := collision.shape as RectangleShape2D
	if rect != null:
		return rect.size.length() * 0.5
	return 32.0
