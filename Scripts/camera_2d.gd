extends Camera2D

signal reached_target

@export var target_path: NodePath = ^"../Body"
@export var transition_speed: float = 600.0
@export var normal_zoom: Vector2 = Vector2.ONE
@export var zoom_out_zoom: Vector2 = Vector2(0.6, 0.6)
@export var zoom_transition_speed: float = 6.0

var _target: Node2D
var _transition_target: Node2D
var _transitioning: bool = false
var _zoom_target: Vector2 = Vector2.ONE

func _clamp_to_limits(point: Vector2) -> Vector2:
	if not limit_enabled:
		return point
	var view_size: Vector2 = Vector2(
		get_viewport_rect().size.x / maxf(zoom.x, 0.0001),
		get_viewport_rect().size.y / maxf(zoom.y, 0.0001)
	)
	var half: Vector2 = view_size * 0.5
	var min_pos: Vector2 = Vector2(float(limit_left) + half.x, float(limit_top) + half.y)
	var max_pos: Vector2 = Vector2(float(limit_right) - half.x, float(limit_bottom) - half.y)
	if min_pos.x > max_pos.x:
		min_pos.x = float(limit_left + limit_right) * 0.5
		max_pos.x = min_pos.x
	if min_pos.y > max_pos.y:
		min_pos.y = float(limit_top + limit_bottom) * 0.5
		max_pos.y = min_pos.y
	return Vector2(clampf(point.x, min_pos.x, max_pos.x), clampf(point.y, min_pos.y, max_pos.y))

func _ready() -> void:
	zoom = normal_zoom
	_zoom_target = normal_zoom
	_target = get_node_or_null(target_path) as Node2D
	if _target != null:
		global_position = _clamp_to_limits(_target.global_position)

func set_zoom_out(zoomed_out: bool) -> void:
	_zoom_target = zoom_out_zoom if zoomed_out else normal_zoom

func follow_body(body: Node2D, snap: bool = false) -> bool:
	if body == null:
		return false
	if snap or _target == null:
		_target = body
		_transition_target = null
		_transitioning = false
		global_position = _clamp_to_limits(body.global_position)
		return true
	if body == _target and not _transitioning:
		return true
	_transition_target = body
	_transitioning = true
	return false

func _process(delta: float) -> void:
	zoom = zoom.lerp(_zoom_target, 1.0 - exp(-zoom_transition_speed * delta))
	if _transitioning:
		if _transition_target == null or not is_instance_valid(_transition_target):
			_transitioning = false
			return
		var destination: Vector2 = _clamp_to_limits(_transition_target.global_position)
		global_position = global_position.move_toward(destination, transition_speed * delta)
		if global_position.distance_squared_to(destination) < 0.0001:
			global_position = destination
			_target = _transition_target
			_transition_target = null
			_transitioning = false
			reached_target.emit()
		return
	if _target != null and is_instance_valid(_target):
		global_position = _clamp_to_limits(_target.global_position)
	else:
		global_position = _clamp_to_limits(global_position)
