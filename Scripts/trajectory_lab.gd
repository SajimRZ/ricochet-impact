extends Node2D

signal physics_sampled(stop_case: bool)

const BODY_SCENE: PackedScene = preload("res://Scenes/body.tscn")
const GRASSHOPPER_SCENE: PackedScene = preload("res://Scenes/grasshopper.tscn")
const AiSimulatorScript = preload("res://Scripts/ai/ai_simulator.gd")
const AiTypesScript = preload("res://Scripts/ai/ai_types.gd")

const TRACE_PATH: String = "user://trajectory_lab.csv"
const LAB_DURATION: float = 3.0
const MAX_CASE_FRAMES: int = 180

var _cases: Array[Dictionary] = []
var _case_nodes: Array[Node] = []
var _case_index: int = 0
var _case_frame: int = 0
var _recording_case: bool = false
var _attacker: CharacterBody2D = null
var _target: CharacterBody2D = null
var _support: Node2D = null
var _support_event: Dictionary = {}
var _simulation: AiTypesScript.SimResult = null
var _trace_file: FileAccess = null
var _max_error: float = 0.0
var _error_total: float = 0.0
var _sample_count: int = 0
var _actual_wall_hits: int = 0
var _actual_support_hits: int = 0
var _actual_target_hits: int = 0
var _previous_actual_position: Vector2 = Vector2.ZERO

func _ready() -> void:
	process_physics_priority = 100
	_cases = _build_cases()
	_trace_file = FileAccess.open(TRACE_PATH, FileAccess.WRITE)
	if _trace_file == null:
		push_error("Trajectory lab could not open %s: %s" % [TRACE_PATH, error_string(FileAccess.get_open_error())])
		get_tree().quit(1)
		return
	_trace_file.store_line("case,pattern,frame,time,actual_x,actual_y,path_actual_x,path_actual_y,simulated_x,simulated_y,error,actual_vx,actual_vy,simulated_vx,simulated_vy,actual_event,actual_normal_x,actual_normal_y,actual_collision_count,actual_travel_x,actual_travel_y,actual_remainder_x,actual_remainder_y,actual_slide_trace,simulated_event,simulated_normal_x,simulated_normal_y")
	_run_next_case.call_deferred()

func _build_cases() -> Array[Dictionary]:
	return [
		{"label": "open_diagonal", "pattern": "open", "start": Vector2(150.0, 160.0), "velocity": Vector2(820.0, 260.0), "target": Vector2(500.0, 270.0)},
		{"label": "vertical_bounce", "pattern": "vertical", "start": Vector2(180.0, 250.0), "velocity": Vector2(900.0, 120.0), "target": Vector2(180.0, 330.0)},
		{"label": "corner_bounce", "pattern": "corner", "start": Vector2(180.0, 650.0), "velocity": Vector2(920.0, -520.0), "target": Vector2(180.0, 380.0)},
		{"label": "rounded_corner_bounce", "pattern": "point_corner", "start": Vector2(400.0, 250.0), "velocity": Vector2(800.0, 800.0), "target": Vector2(270.0, 120.0)},
		{"label": "zigzag_bounce", "pattern": "zigzag", "start": Vector2(180.0, 170.0), "velocity": Vector2(900.0, 300.0), "target": Vector2(180.0, 340.0)},
		{"label": "corridor_double_bounce", "pattern": "corridor", "start": Vector2(300.0, 180.0), "velocity": Vector2(900.0, 200.0), "target": Vector2(220.0, 360.0)},
		{"label": "support_down", "pattern": "open", "start": Vector2(440.0, 600.0), "velocity": Vector2(120.0, -900.0), "target": Vector2(520.0, 700.0), "support_position": Vector2(480.0, 360.0), "support_facing": Vector2.DOWN},
		{"label": "support_right", "pattern": "open", "start": Vector2(850.0, 360.0), "velocity": Vector2(-900.0, 100.0), "target": Vector2(820.0, 440.0), "support_position": Vector2(520.0, 360.0), "support_facing": Vector2.RIGHT},
		{"label": "support_diagonal", "pattern": "open", "start": Vector2(700.0, 530.0), "velocity": Vector2(-900.0, -500.0), "target": Vector2(820.0, 780.0), "support_position": Vector2(550.0, 360.0), "support_facing": Vector2(1.0, 1.0).normalized()},
	]

func _run_next_case() -> void:
	if _case_index >= _cases.size():
		_trace_file.flush()
		_trace_file.close()
		print("TRAJECTORY_TRACE_PATH=%s" % ProjectSettings.globalize_path(TRACE_PATH))
		get_tree().quit(0)
		return

	await _clear_case()
	var test_case: Dictionary = _cases[_case_index]
	_reset_summary()
	_create_walls(str(test_case["pattern"]))
	_attacker = _create_body(test_case["start"])
	_target = _create_body(test_case["target"])
	_target.set_physics_process(false)
	var placements: Array = []
	if test_case.has("support_position"):
		_create_support(test_case, placements)

	await get_tree().physics_frame
	await get_tree().physics_frame
	var simulator := AiSimulatorScript.new()
	simulator.configure(_attacker, _target, Callable())
	_simulation = simulator.simulate(
		_attacker.global_position,
		test_case["velocity"],
		placements,
		LAB_DURATION,
		false,
		str(test_case["label"]),
		true
	)
	_attacker.set_turn_active(true)
	if not _attacker.launch_with_velocity(test_case["velocity"]):
		push_error("Trajectory lab failed to launch case %s" % str(test_case["label"]))
		get_tree().quit(1)
		return

	_previous_actual_position = _attacker.global_position
	_case_frame = 0
	_recording_case = true
	for _frame in range(MAX_CASE_FRAMES):
		if await physics_sampled:
			break
	_recording_case = false

	_trace_file.flush()
	_print_case_summary(test_case)
	_case_index += 1
	_run_next_case.call_deferred()

func _physics_process(delta: float) -> void:
	if not _recording_case:
		return
	var frame: int = _case_frame
	_case_frame += 1
	var elapsed: float = float(_case_frame) * delta
	var predicted: Dictionary = _sample_simulation(elapsed)
	var actual_event: Dictionary = _actual_event()
	var actual_position: Vector2 = _attacker.global_position
	var actual_velocity: Vector2 = _attacker.velocity
	var path_position: Vector2 = actual_position
	if str(actual_event.get("kind", "")) == "target":
		path_position = _previous_actual_position + (actual_event.get("travel", Vector2.ZERO) as Vector2)
	var simulated_position: Vector2 = predicted.get("position", _simulation.final_position)
	var simulated_velocity: Vector2 = predicted.get("velocity", _simulation.final_velocity)
	var error: float = path_position.distance_to(simulated_position)
	_max_error = maxf(_max_error, error)
	_error_total += error
	_sample_count += 1
	var target_contact: bool = false
	match str(actual_event.get("kind", "")):
		"wall":
			_actual_wall_hits += 1
		"support":
			_actual_support_hits += 1
		"target":
			_actual_target_hits += 1
			target_contact = true

	var physics_step: float = 1.0 / float(Engine.physics_ticks_per_second)
	var simulated_event: Dictionary = _simulation_event(elapsed, physics_step)
	_trace_file.store_line(",".join([
		str(_cases[_case_index]["label"]),
		str(_cases[_case_index]["pattern"]),
		str(frame),
		_number(elapsed),
		_number(actual_position.x),
		_number(actual_position.y),
		_number(path_position.x),
		_number(path_position.y),
		_number(simulated_position.x),
		_number(simulated_position.y),
		_number(error),
		_number(actual_velocity.x),
		_number(actual_velocity.y),
		_number(simulated_velocity.x),
		_number(simulated_velocity.y),
		str(actual_event.get("kind", "")),
		_number((actual_event.get("normal", Vector2.ZERO) as Vector2).x),
		_number((actual_event.get("normal", Vector2.ZERO) as Vector2).y),
		str(actual_event.get("collision_count", 0)),
		_number((actual_event.get("travel", Vector2.ZERO) as Vector2).x),
		_number((actual_event.get("travel", Vector2.ZERO) as Vector2).y),
		_number((actual_event.get("remainder", Vector2.ZERO) as Vector2).x),
		_number((actual_event.get("remainder", Vector2.ZERO) as Vector2).y),
		str(actual_event.get("slide_trace", "")),
		str(simulated_event.get("kind", "")),
		_number((simulated_event.get("normal", Vector2.ZERO) as Vector2).x),
		_number((simulated_event.get("normal", Vector2.ZERO) as Vector2).y),
	]))
	_previous_actual_position = actual_position
	physics_sampled.emit(target_contact or actual_velocity.length() < 5.0)

func _create_body(spawn_position: Vector2) -> CharacterBody2D:
	var instance := BODY_SCENE.instantiate() as CharacterBody2D
	instance.allow_player_input = false
	instance.set("Rslot1", null)
	instance.set("Rslot2", null)
	instance.set("Lslot1", null)
	instance.set("Lslot2", null)
	add_child(instance)
	instance.global_position = spawn_position
	_case_nodes.append(instance)
	return instance

func _create_support(test_case: Dictionary, placements: Array) -> void:
	_support = GRASSHOPPER_SCENE.instantiate() as Node2D
	add_child(_support)
	_case_nodes.append(_support)
	_support.global_position = test_case["support_position"]
	var facing: Vector2 = test_case["support_facing"]
	_support.global_rotation = facing.angle() - Vector2.DOWN.angle()
	_support.call("set_owner_body", _attacker)
	_support.call("set_visible_for_body", _attacker)
	_support.bounce_area.body_entered.connect(_on_support_body_entered)

	var placement := AiTypesScript.SupportPlacement.new()
	placement.position = _support.global_position
	placement.facing = _support.call("get_facing_direction")
	placement.contact_offset = float(_support.call("get_ai_contact_offset", _attacker.call("get_body_radius")))
	placement.multiplier = float(_support.call("get_bounce_multiplier"))
	var shape := _support.bounce_shape.shape as RectangleShape2D
	if shape != null:
		placement.half_length = shape.size.x * 0.5
	placements.append(placement)

func _create_walls(pattern: String) -> void:
	var rectangles: Array[Rect2] = []
	match pattern:
		"vertical":
			rectangles.append(Rect2(480.0, 100.0, 18.0, 440.0))
		"corner":
			rectangles.append(Rect2(480.0, 200.0, 18.0, 440.0))
			rectangles.append(Rect2(480.0, 200.0, 340.0, 18.0))
		"zigzag":
			rectangles.append(Rect2(400.0, 60.0, 18.0, 360.0))
			rectangles.append(Rect2(250.0, 450.0, 320.0, 18.0))
			rectangles.append(Rect2(650.0, 290.0, 18.0, 300.0))
		"point_corner":
			rectangles.append(Rect2(500.0, 350.0, 120.0, 20.0))
		"corridor":
			rectangles.append(Rect2(100.0, 50.0, 18.0, 700.0))
			rectangles.append(Rect2(500.0, 50.0, 18.0, 700.0))
	for rectangle in rectangles:
		var wall := StaticBody2D.new()
		wall.add_to_group("wall")
		wall.position = rectangle.get_center()
		var collision := CollisionShape2D.new()
		var shape := RectangleShape2D.new()
		shape.size = rectangle.size
		collision.shape = shape
		wall.add_child(collision)
		var visual := Polygon2D.new()
		visual.polygon = PackedVector2Array([
			-rectangle.size * 0.5,
			Vector2(rectangle.size.x * 0.5, -rectangle.size.y * 0.5),
			rectangle.size * 0.5,
			Vector2(-rectangle.size.x * 0.5, rectangle.size.y * 0.5),
		])
		visual.color = Color(0.25, 0.32, 0.42, 1.0)
		wall.add_child(visual)
		add_child(wall)
		_case_nodes.append(wall)

func _sample_simulation(time: float) -> Dictionary:
	if _simulation == null or _simulation.trace.is_empty() or _simulation.trace_step <= 0.0:
		return {}
	var sample: float = clampf(time / _simulation.trace_step, 0.0, float(_simulation.trace.size() - 1))
	var first_index: int = int(floor(sample))
	var second_index: int = mini(first_index + 1, _simulation.trace.size() - 1)
	var fraction: float = sample - float(first_index)
	return {
		"position": _simulation.trace[first_index].lerp(_simulation.trace[second_index], fraction),
		"velocity": _simulation.trace_velocities[first_index].lerp(_simulation.trace_velocities[second_index], fraction),
	}

func _simulation_event(time: float, physics_step: float) -> Dictionary:
	var closest: Dictionary = {}
	var closest_delta: float = INF
	for event in _simulation.trace_events:
		var event_time: float = (float(event["step"]) + 1.0) * _simulation.trace_step
		var delta: float = absf(time - event_time)
		if delta < closest_delta:
			closest_delta = delta
			closest = event
	if closest_delta <= physics_step * 0.55:
		return closest
	return {}

func _actual_event() -> Dictionary:
	if not _support_event.is_empty():
		var event := _support_event
		_support_event = {}
		return event
	var kind: String = ""
	var normal := Vector2.ZERO
	var travel := Vector2.ZERO
	var remainder := Vector2.ZERO
	var collision_count: int = 0
	var slide_trace := PackedStringArray()
	for index in range(_attacker.get_slide_collision_count()):
		var collision: KinematicCollision2D = _attacker.get_slide_collision(index)
		var collider: Object = collision.get_collider()
		if collider == _target:
			kind = "target"
		elif collider is Node and (collider.is_in_group("wall") or collider is TileMapLayer):
			kind = "wall"
		if not kind.is_empty():
			collision_count += 1
			var collision_travel: Vector2 = collision.get_travel()
			var collision_remainder: Vector2 = collision.get_remainder()
			var collision_normal: Vector2 = collision.get_normal()
			travel += collision_travel
			remainder = collision_remainder
			var collider_name: String = str(collider.name) if collider is Node else str(collider)
			slide_trace.append("%d|%s|%s|%s|%s|%s|%s|%s" % [
				index,
				collider_name,
				_number(collision_normal.x),
				_number(collision_normal.y),
				_number(collision_travel.x),
				_number(collision_travel.y),
				_number(collision_remainder.x),
				_number(collision_remainder.y),
			])
		normal += collision.get_normal()
	if kind.is_empty():
		return {}
	return {
		"kind": kind,
		"normal": normal.normalized(),
		"collision_count": collision_count,
		"travel": travel,
		"remainder": remainder,
		"slide_trace": ";".join(slide_trace),
	}

func _on_support_body_entered(other: Node2D) -> void:
	if other != _attacker:
		return
	_support_event = {
		"kind": "support",
		"normal": _support.call("get_facing_direction"),
	}

func _print_case_summary(test_case: Dictionary) -> void:
	var average_error: float = _error_total / float(maxi(1, _sample_count))
	print("CASE %s pattern=%s samples=%d max_error=%.2f avg_error=%.2f wall_hits=%d support_hits=%d target_hits=%d predicted_target=%s" % [
		str(test_case["label"]),
		str(test_case["pattern"]),
		_sample_count,
		_max_error,
		average_error,
		_actual_wall_hits,
		_actual_support_hits,
		_actual_target_hits,
		str(_simulation.hit_target),
	])

func _reset_summary() -> void:
	_max_error = 0.0
	_error_total = 0.0
	_sample_count = 0
	_actual_wall_hits = 0
	_actual_support_hits = 0
	_actual_target_hits = 0
	_support_event = {}

func _clear_case() -> void:
	for node in _case_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_case_nodes.clear()
	_attacker = null
	_target = null
	_support = null
	await get_tree().process_frame

func _number(value: float) -> String:
	return "%.4f" % value
