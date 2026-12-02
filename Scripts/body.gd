extends CharacterBody2D

@export var max_drag: float = 110.0
@export var launch_force: float = 10.0
@export var allow_player_input: bool = true
@export var friction: float = 0.9
@export var wall_bounce_loss: float = 0.25
@export var object_bounce_loss: float = 0.1
@export var aim_distance: float = 130.0
@export var dot_spacing: float = 13.0
@export var grab_radius: float = 40.0
@export var squash_amount: float = 0.14
@export var squash_stretch: float = 0.06
@export var squash_duration: float = 0.15
@export var idle_bob_amount: float = 0.04
@export var idle_bob_speed: float = 4.0
@export var damage_number_font_size: int = 26
@export var damage_number_distance: float = 30.0
@export var damage_number_duration: float = 0.45
@export var absorbed_damage_number_color: Color = Color(0.12, 0.62, 1.0, 1.0)
@export var death_spin_speed: float = 540.0
@export var death_move_fade_duration: float = 0.35
@export var death_fade_duration: float = 1.0
@export var death_stop_threshold: float = 5.0

# Stats (only max values are exported)
@export var maxHP: float = 100.0
@export var maxAttk: float = 10.0
@export var maxDeff: float = 5.0
@export var maxInitiative: float = 5.0
var Hp: float = 100.0
var Attk: float = 10.0
var Deff: float = 5.0
var Initiative: float = 5.0

# Slots
@export var Rslot1: PackedScene = preload("res://Scenes/kogetsu.tscn")
@export var Rslot2: PackedScene
@export var Lslot1: PackedScene
@export var Lslot2: PackedScene

var lslot1_core: String = ""
var lslot2_core: String = ""

@onready var ghost: Sprite2D = $Ghost
@onready var sprite: Sprite2D = $Sprite2D
@onready var health_bar: Control = $HealthBar

var dragging: bool = false
var drag_point: Vector2 = Vector2.ZERO
var anchor: Vector2 = Vector2.ZERO

var _sprite_pivot: Node2D
var _turn_outline: Sprite2D
var _squash_target: Vector2 = Vector2.ONE
var _squash_time: float = 0.0
var _idle_time: float = 0.0
var _was_idle: bool = false
var _was_colliding: bool = false
var turn_active: bool = false
var _turn_launched: bool = false
var _last_launch_speed: float = 0.0
var turn_collision_count: int = 0
var _pool_resolved: Dictionary = {}
var _dying: bool = false
var _fading: bool = false
var _move_fade_tween: Tween = null
var rslot1_instance: Node = null
var rslot2_instance: Node = null
var lslot1_instance: Node = null
var lslot2_instance: Node = null

func _ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	ghost.visible = false
	Hp = maxHP
	Attk = maxAttk
	Deff = maxDeff
	Initiative = maxInitiative
	_setup_sprite_pivot()
	_setup_slots()
	reset_shield_threshold()
	_update_health_bar()

func set_turn_active(value: bool) -> void:
	turn_active = value
	reset_turn_counters()
	if _turn_outline != null:
		_turn_outline.visible = turn_active
	if not turn_active:
		dragging = false
		ghost.visible = false
		_was_colliding = false
		queue_redraw()
	else:
		_turn_launched = false

func can_end_turn() -> bool:
	return turn_active and _turn_launched and not dragging and velocity.length() < 5.0

func launch_with_velocity(new_velocity: Vector2) -> bool:
	if not turn_active or dragging or _turn_launched or _dying:
		return false
	if velocity.length() >= 5.0:
		return false
	velocity = new_velocity
	_last_launch_speed = new_velocity.length()
	_turn_launched = true
	ghost.visible = false
	queue_redraw()
	return true

func is_launched() -> bool:
	return _turn_launched

func get_last_launch_speed() -> float:
	return _last_launch_speed

func get_turn_collision_count() -> int:
	return turn_collision_count

func notify_turn_collision() -> void:
	turn_collision_count += 1
	for item in _get_active_attack_items():
		if item.has_method("on_turn_collision"):
			item.call("on_turn_collision")

func reset_turn_counters() -> void:
	turn_collision_count = 0
	for item in _get_active_attack_items():
		if item.has_method("reset_turn_counters"):
			item.call("reset_turn_counters")

func get_max_launch_speed() -> float:
	return max_drag * launch_force

func get_body_radius() -> float:
	var shape := ($CollisionShape2D as CollisionShape2D).shape as CircleShape2D
	return shape.radius if shape != null else 32.0

func _setup_slots() -> void:
	rslot1_instance = _equip_slot(Rslot1)
	rslot2_instance = _equip_slot(Rslot2)
	lslot1_instance = _equip_slot(Lslot1)
	lslot2_instance = _equip_slot(Lslot2)

func _equip_slot(scene: PackedScene) -> Node:
	if scene == null:
		return null
	var inst := scene.instantiate()
	add_child(inst)
	return inst

func equip_slot(slot_index: int, scene: PackedScene) -> void:
	var instance_property: String
	var export_property: String
	match slot_index:
		0:
			instance_property = "rslot1_instance"
			export_property = "Rslot1"
		1:
			instance_property = "rslot2_instance"
			export_property = "Rslot2"
		2:
			instance_property = "lslot1_instance"
			export_property = "Lslot1"
		3:
			instance_property = "lslot2_instance"
			export_property = "Lslot2"
		_:
			return
	var current: Node = get(instance_property) as Node
	if is_instance_valid(current):
		current.queue_free()
	set(export_property, scene)
	set(instance_property, _equip_slot(scene))

func equip_support_core(slot_index: int, core_id: String) -> void:
	match slot_index:
		2:
			lslot1_core = core_id
		3:
			lslot2_core = core_id
		_:
			return

func get_support_core(slot_index: int) -> String:
	match slot_index:
		2:
			return lslot1_core
		3:
			return lslot2_core
		_:
			return ""

func _get_active_attack_items() -> Array[Node]:
	var items: Array[Node] = []
	if rslot1_instance != null:
		items.append(rslot1_instance)
	if rslot2_instance != null:
		items.append(rslot2_instance)
	return items

func get_equipped_shield() -> Node:
	for item in _get_active_attack_items():
		if is_instance_valid(item) and item.has_method("begin_aiming"):
			return item
	return null

func reset_shield_threshold() -> void:
	for item in _get_active_attack_items():
		if item != null and item.has_method("reset_damage_threshold"):
			item.call("reset_damage_threshold")

func deactivate_equipped_shield() -> void:
	var shield := get_equipped_shield()
	if not is_instance_valid(shield):
		return
	if shield.has_method("cancel_aim"):
		shield.call("cancel_aim")
	if shield.has_method("set_guard_active"):
		shield.call("set_guard_active", false)

func _get_receiver_shield(receiver: Node) -> Node:
	if receiver == null or not receiver.has_method("get_equipped_shield"):
		return null
	var shield := receiver.call("get_equipped_shield") as Node
	if not is_instance_valid(shield):
		return null
	return shield

func _is_receiver_guarding(receiver: Node, incoming_velocity: Vector2 = Vector2.ZERO, contact_position: Variant = null) -> bool:
	var shield := _get_receiver_shield(receiver)
	if not is_instance_valid(shield):
		return false
	if not shield.has_method("is_guard_active") or not bool(shield.call("is_guard_active")):
		return false
	if not shield.has_method("is_hit_guarded"):
		return false
	return bool(shield.call("is_hit_guarded", self, incoming_velocity, contact_position))

func _calculate_attack_damage(impact_speed: float) -> float:
	var total_damage: float = 0.0
	for item in _get_active_attack_items():
		if item == null or not item.has_method("calculate_damage"):
			continue
		var speed: float = 0.0
		var tracked = item.get("tracked_speed")
		if tracked != null:
			speed = float(tracked)
		if speed <= 0.0 and impact_speed >= 0.0:
			speed = impact_speed
		total_damage += float(item.call("calculate_damage", self, speed))
	return total_damage

func _apply_attack_to(receiver: Node, impact_speed: float, incoming_velocity: Vector2 = Vector2.ZERO, contact_position: Variant = null) -> float:
	if _is_receiver_guarding(receiver, incoming_velocity, contact_position):
		var shield := _get_receiver_shield(receiver)
		if is_instance_valid(shield) and shield.has_method("consume_damage"):
			var would_be_damage: float = _calculate_attack_damage(impact_speed)
			var threshold_before: float = 0.0
			if shield.has_method("get_damage_threshold"):
				threshold_before = float(shield.call("get_damage_threshold"))
			shield.call("consume_damage", would_be_damage)
			var threshold_after: float = 0.0
			if shield.has_method("get_damage_threshold"):
				threshold_after = float(shield.call("get_damage_threshold"))
			var absorbed_damage: float = maxf(0.0, threshold_before - threshold_after)
			if shield.has_method("flash_absorb"):
				shield.call("flash_absorb", absorbed_damage)
			var absorbed_direction := Vector2.UP
			if shield.has_method("get_facing_direction"):
				absorbed_direction = shield.call("get_facing_direction")
			if receiver is Node2D:
				_spawn_damage_number(receiver as Node2D, absorbed_damage, absorbed_direction, absorbed_damage_number_color)
		return 0.0
	var total_damage: float = 0.0
	for item in _get_active_attack_items():
		if item != null and item.has_method("apply_hit"):
			total_damage += float(item.call("apply_hit", self, receiver, impact_speed))
	return total_damage

func _spawn_damage_number(receiver: Node2D, amount: float, fly_direction: Vector2, font_color: Color = Color(1.0, 0.16, 0.12, 1.0)) -> void:
	if amount <= 0.0 or receiver == null or not is_instance_valid(receiver):
		return
	var parent: Node = get_tree().current_scene
	if parent == null:
		parent = get_tree().root
	var label := Label.new()
	label.name = "DamageNumber"
	label.text = str(roundi(amount))
	label.size = Vector2(80.0, 40.0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.z_index = 100
	var settings := LabelSettings.new()
	settings.font_size = damage_number_font_size
	settings.font_color = font_color
	settings.outline_size = 5
	settings.outline_color = Color(0.0, 0.0, 0.0, 1.0)
	settings.shadow_size = 2
	settings.shadow_color = Color(0.0, 0.0, 0.0, 0.4)
	settings.shadow_offset = Vector2(2.0, 2.0)
	label.label_settings = settings
	parent.add_child(label)

	var direction: Vector2 = fly_direction
	if direction.length_squared() < 0.0001:
		direction = Vector2.UP
	direction = direction.normalized()
	var start_global: Vector2 = receiver.global_position + Vector2(0.0, -36.0) - label.size * 0.5
	label.global_position = start_global
	var target_global: Vector2 = start_global + direction * damage_number_distance
	var target_local: Vector2 = target_global
	if parent is Node2D:
		target_local = (parent as Node2D).to_local(target_global)

	label.scale = Vector2(0.7, 0.7)
	label.rotation = deg_to_rad(randf_range(-6.0, 6.0))
	var tween := label.create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "position", target_local, damage_number_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, damage_number_duration).set_ease(Tween.EASE_IN)
	tween.set_parallel(false)
	tween.tween_callback(label.queue_free)

func take_damage(amount: float, _from: Node = null) -> void:
	if amount <= 0.0 or _dying:
		return
	Hp = maxf(0.0, Hp - amount)
	_update_health_bar()
	if Hp <= 0.0:
		_start_death()

func _start_death() -> void:
	_dying = true
	dragging = false
	ghost.visible = false
	set_turn_active(false)
	modulate.a = 1.0
	if _move_fade_tween != null and _move_fade_tween.valid():
		_move_fade_tween.kill()
	_move_fade_tween = create_tween()
	_move_fade_tween.tween_property(self, "modulate:a", 0.5, death_move_fade_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _start_fade() -> void:
	_fading = true
	velocity = Vector2.ZERO
	if _move_fade_tween != null:
		_move_fade_tween.kill()
	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 0.0, death_fade_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(_finish_death)

func _finish_death() -> void:
	var room: Node = get_tree().current_scene
	queue_free()
	if room != null and room.has_method("_sync_bodies"):
		room.call_deferred("_sync_bodies", false)

func _update_health_bar() -> void:
	if health_bar == null:
		return
	health_bar.max_value = maxHP
	health_bar.value = clampf(Hp, 0.0, maxHP)

func is_pool_pair_resolved(partner: Node, frame: int) -> bool:
	return _pool_resolved.get(partner.get_instance_id(), -1) == frame

func apply_pool_velocity(new_velocity: Vector2, partner: Node, frame: int) -> void:
	velocity = new_velocity
	_pool_resolved[partner.get_instance_id()] = frame

func _setup_sprite_pivot() -> void:
	_sprite_pivot = Node2D.new()
	_sprite_pivot.name = "SpritePivot"
	add_child(_sprite_pivot)
	_sprite_pivot.position = sprite.position + Vector2(0.0, sprite.get_rect().end.y)
	sprite.reparent(_sprite_pivot, true)

	_turn_outline = Sprite2D.new()
	_turn_outline.name = "TurnOutline"
	_turn_outline.texture = sprite.texture
	_turn_outline.centered = sprite.centered
	_turn_outline.position = sprite.position
	_turn_outline.material = _make_outline_material()
	_turn_outline.visible = turn_active
	_sprite_pivot.add_child(_turn_outline)
	_sprite_pivot.move_child(_turn_outline, 0)

func _make_outline_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;

void fragment() {
	if (texture(TEXTURE, UV).a < 0.01) {
		discard;
	}
	COLOR = vec4(0.20, 1.0, 0.35, 0.95);
}
"""
	var shader_material := ShaderMaterial.new()
	shader_material.shader = shader
	return shader_material

func _process(delta: float) -> void:
	if _dying:
		if velocity.length() >= death_stop_threshold and not _fading:
			rotation += deg_to_rad(death_spin_speed) * delta
		elif not _fading:
			_start_fade()
		return

	var idle_now: bool = not dragging and velocity.length() < 5.0
	if idle_now:
		if not _was_idle:
			_idle_time = 0.0
		_idle_time += delta
	else:
		_idle_time = 0.0
	_was_idle = idle_now

	var squash: Vector2 = Vector2.ONE
	if _squash_time > 0.0:
		_squash_time = maxf(0.0, _squash_time - delta)
		var t: float = _squash_time / squash_duration
		squash = Vector2.ONE.lerp(_squash_target, t)
		if _squash_time <= 0.0:
			_idle_time = 0.0
	else:
		_squash_target = Vector2.ONE

	var bob: float = 1.0
	if idle_now and _squash_time <= 0.0:
		bob = 1.0 - idle_bob_amount * (0.5 - 0.5 * cos(_idle_time * idle_bob_speed))
	sprite.scale = squash
	_turn_outline.scale = squash * 1.06
	_sprite_pivot.scale = Vector2(1.0, bob)

func _squash(normal: Vector2) -> void:
	if absf(normal.x) >= absf(normal.y):
		_squash_target = Vector2(1.0 - squash_amount, 1.0 + squash_stretch)
	else:
		_squash_target = Vector2(1.0 + squash_stretch, 1.0 - squash_amount)
	_squash_time = squash_duration

func _event_world_position(event: InputEventMouse) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * event.position

func _input(event: InputEvent) -> void:
	if not turn_active or not allow_player_input:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if not _turn_launched and velocity.length() < 5.0 and _event_world_position(event).distance_to(global_position) <= grab_radius:
				dragging = true
				anchor = global_position
				drag_point = anchor
				velocity = Vector2.ZERO
				ghost.global_position = drag_point
				ghost.visible = true
				queue_redraw()
				get_viewport().set_input_as_handled()
		elif dragging:
			dragging = false
			velocity = (anchor - drag_point) * launch_force
			_last_launch_speed = velocity.length()
			_turn_launched = true
			ghost.visible = false
			queue_redraw()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and dragging:
		var offset: Vector2 = _event_world_position(event) - anchor
		if offset.length() > max_drag:
			offset = offset.limit_length(max_drag)
		drag_point = anchor + offset
		ghost.global_position = drag_point
		queue_redraw()
		get_viewport().set_input_as_handled()

func _physics_process(delta: float) -> void:
	if dragging:
		velocity = Vector2.ZERO
		_was_colliding = false
		move_and_slide()
		return

	if velocity.length() > 0.5:
		velocity *= exp(-friction * delta)
	else:
		velocity = Vector2.ZERO

	var incoming: Vector2 = velocity
	move_and_slide()

	if incoming.length() < 1.0 or get_slide_collision_count() == 0:
		_was_colliding = false
		return

	var normal := Vector2.ZERO
	var hit_wall := false
	var hit_body := false
	var frame: int = Engine.get_physics_frames()
	for i in range(get_slide_collision_count()):
		var collision: KinematicCollision2D = get_slide_collision(i)
		var collision_normal: Vector2 = collision.get_normal()
		if _turn_launched and turn_active and incoming.length() >= 1.0 and collision_normal.length_squared() > 0.000001 and incoming.dot(collision_normal) < 0.0:
			notify_turn_collision()
		var other := collision.get_collider() as CharacterBody2D
		if other != null and other.has_method("apply_pool_velocity") and other.has_method("is_pool_pair_resolved"):
			hit_body = true
			if not bool(other.call("is_pool_pair_resolved", self, frame)):
				var line: Vector2 = other.global_position - global_position
				if line.length_squared() < 0.0001:
					line = -collision.get_normal()
				line = line.normalized()
				var relative: Vector2 = incoming - other.velocity
				var along: float = relative.dot(line)
				if along > 0.0:
					var restitution: float = 1.0 - object_bounce_loss
					var impulse: float = -(1.0 + restitution) * along * 0.5
					var self_velocity: Vector2 = incoming + line * impulse
					var other_velocity: Vector2 = other.velocity - line * impulse
					velocity = self_velocity
					_pool_resolved[other.get_instance_id()] = frame
					other.call("apply_pool_velocity", other_velocity, self, frame)
					_squash(-line)
					other.call("_squash", line)
					var impact_speed: float = relative.length()
					if _turn_launched and turn_active:
						var dealt_damage: float = _apply_attack_to(other, impact_speed, incoming, collision.get_position())
						var dealt_direction: Vector2 = -other.velocity.normalized() if other.velocity.length() > 0.01 else Vector2.UP
						_spawn_damage_number(other, dealt_damage, dealt_direction)
					elif bool(other.get("_turn_launched")) and bool(other.get("turn_active")):
						if other.has_method("_apply_attack_to"):
							var received_damage: float = float(other.call("_apply_attack_to", self, impact_speed, other.velocity, collision.get_position()))
							var received_direction: Vector2 = -velocity.normalized() if velocity.length() > 0.01 else Vector2.UP
							_spawn_damage_number(self, received_damage, received_direction)
					continue
		normal += collision.get_normal()
		var collider := collision.get_collider()
		if collider is Node and (collider.is_in_group("wall") or collider is TileMapLayer):
			hit_wall = true

	if hit_body:
		_was_colliding = true
		return

	if normal.length() < 0.001:
		_was_colliding = false
		return
	normal = normal.normalized()

	if not _was_colliding:
		_squash(normal)
	_was_colliding = true

	if incoming.dot(normal) >= 0.0:
		return

	var loss: float = wall_bounce_loss if hit_wall else object_bounce_loss
	velocity = incoming.bounce(normal) * (1.0 - loss)

func _draw() -> void:
	if not dragging:
		return
	var pull: Vector2 = anchor - drag_point
	if pull.length() < 1.0:
		return

	var direction: Vector2 = pull.normalized()
	var total: float = pull.length() + aim_distance
	var start: Vector2 = to_local(drag_point)
	var count: int = int(total / dot_spacing) + 1
	for i in range(count):
		var travelled: float = float(i) * dot_spacing
		var fade: float = 1.0 - travelled / (total + dot_spacing)
		var point: Vector2 = start + direction * travelled
		var radius: float = maxf(1.0, 3.0 * fade)
		var dot_alpha: float = 0.25 + 0.6 * fade
		draw_circle(point, radius + 1.5, Color(0.0, 0.0, 0.0, minf(1.0, dot_alpha + 0.2)))
		draw_circle(point, radius, Color(1.0, 1.0, 1.0, dot_alpha))
