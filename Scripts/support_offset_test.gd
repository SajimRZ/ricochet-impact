extends Node2D

@onready var body: CharacterBody2D = $Body
@onready var grasshopper: Node2D = $Grasshopper

const AiSimulatorScript = preload("res://Scripts/ai/ai_simulator.gd")
const AiTypesScript = preload("res://Scripts/ai/ai_types.gd")

var _cases: Array[Dictionary] = []
var _case_index: int = 0
var _case_start: Vector2 = Vector2.ZERO
var _last_velocity: Vector2 = Vector2.ZERO
var _bounce_received: bool = false
var _bounce_position: Vector2 = Vector2.ZERO
var _bounce_incoming: Vector2 = Vector2.ZERO
var _bounce_outgoing: Vector2 = Vector2.ZERO
var _offsets: Array[Vector2] = []
var _corrected_offsets: Array[Vector2] = []
var _corrected_sim_errors: Array[float] = []

func _ready() -> void:
	body.allow_player_input = false
	body.set_turn_active(true)
	grasshopper.bounce_area.body_entered.connect(_on_bounce_area_body_entered)
	_add_test_wall()
	await get_tree().physics_frame
	if not _validate_wall_cast():
		get_tree().quit(1)
		return
	_build_cases()
	_run_next_case.call_deferred()

func _add_test_wall() -> void:
	var wall := StaticBody2D.new()
	wall.name = "CornerCastWall"
	wall.add_to_group("wall")
	wall.position = Vector2(700.0, 272.0)
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(12.0, 200.0)
	collision.shape = shape
	wall.add_child(collision)
	add_child(wall)

func _validate_wall_cast() -> bool:
	var simulator := AiSimulatorScript.new()
	simulator.configure(body, null, Callable())
	if not simulator.is_wall_between(Vector2(620.0, 390.0), Vector2(780.0, 390.0)):
		push_error("AI simulator missed a circular wall-corner cast")
		return false
	if simulator.is_wall_between(Vector2(620.0, 420.0), Vector2(780.0, 420.0)):
		push_error("AI simulator reported a clear path as blocked")
		return false
	var result: AiTypes.SimResult = simulator.simulate(Vector2(620.0, 390.0), Vector2.RIGHT * 800.0, [], 1.0, false, "wall corner regression")
	if result.bounces < 1 or result.final_velocity.x >= 0.0 or result.final_velocity.y <= 0.0:
		push_error("AI simulator reflected the ball incorrectly at a wall corner")
		return false
	return true

func _build_cases() -> void:
	for corrected in [false, true]:
		for speed in [800.0, 1400.0]:
			for angle in [-15.0, 0.0, 15.0]:
				for lateral in [-24.0, 0.0, 24.0]:
					_cases.append({"speed": speed, "angle": angle, "lateral": lateral, "corrected": corrected})

func _run_next_case() -> void:
	if _case_index >= _cases.size():
		_print_summary()
		get_tree().quit(0)
		return

	var case: Dictionary = _cases[_case_index]
	var facing: Vector2 = Vector2.DOWN
	var tangent: Vector2 = Vector2(-facing.y, facing.x)
	var incoming: Vector2 = (-facing).rotated(deg_to_rad(float(case["angle"]))).normalized()
	var corrected: bool = bool(case["corrected"])
	var shape := grasshopper.bounce_shape.shape as RectangleShape2D
	var entry_pad: float = (shape.size.y * 0.5 if shape != null else 4.5) + body.get_body_radius()
	var desired_contact: Vector2 = Vector2(320.0, 272.0) + tangent * float(case["lateral"])
	var body_radius: float = float(body.call("get_body_radius"))
	var placement_offset: float = float(grasshopper.call("get_ai_contact_offset", body_radius)) if corrected else 12.0

	grasshopper.global_position = desired_contact - facing * placement_offset
	grasshopper.rotation = facing.angle() - PI * 0.5
	grasshopper.set_owner_body(body)
	grasshopper.set_visible_for_body(body)

	var start: Vector2 = desired_contact - incoming * 220.0
	_case_start = start
	body.global_position = start
	body.velocity = Vector2.ZERO
	body.set("_turn_launched", false)
	body.set_turn_active(true)

	_last_velocity = incoming * float(case["speed"])
	_bounce_received = false
	_bounce_position = Vector2.ZERO
	_bounce_incoming = Vector2.ZERO
	_bounce_outgoing = Vector2.ZERO
	body.launch_with_velocity(_last_velocity)

	await _wait_for_bounce_or_timeout(90)
	_report_case(case, facing, tangent, desired_contact, entry_pad)

	_case_index += 1
	await get_tree().physics_frame
	_run_next_case.call_deferred()

func _wait_for_bounce_or_timeout(max_frames: int) -> void:
	for _frame in range(max_frames):
		if _bounce_received:
			return
		await get_tree().physics_frame

func _physics_process(_delta: float) -> void:
	if not _bounce_received and body.velocity.length() > 0.0:
		_last_velocity = body.velocity

func _on_bounce_area_body_entered(other: Node2D) -> void:
	if other != body or _bounce_received:
		return
	_bounce_received = true
	_bounce_position = body.global_position
	_bounce_incoming = _last_velocity
	_bounce_outgoing = body.velocity

func _report_case(case: Dictionary, facing: Vector2, tangent: Vector2, predicted: Vector2, entry_pad: float) -> void:
	var corrected: bool = bool(case["corrected"])
	if not _bounce_received:
		print("CASE corrected=%d angle=%d speed=%d lateral=%d BOUNCE_MISSED" % [int(corrected), int(case["angle"]), int(case["speed"]), int(case["lateral"])])
		return

	var placement := AiTypesScript.SupportPlacement.new()
	placement.position = grasshopper.global_position
	placement.facing = facing
	placement.contact_offset = float(grasshopper.call("get_ai_contact_offset", body.call("get_body_radius")))
	placement.multiplier = float(grasshopper.call("get_bounce_multiplier"))
	placement.half_length = 50.0
	var simulator := AiSimulatorScript.new()
	simulator.configure(body, null, Callable())
	var initial_velocity: Vector2 = _bounce_incoming.normalized() * float(case["speed"])
	var simulation_result: AiTypesScript.SimResult = simulator.simulate(_case_start, initial_velocity, [placement], 1.0, false, "support regression", true)
	if simulation_result.support_hits != 1:
		push_error("AI simulator missed grasshopper contact: %s" % str(case))
		get_tree().quit(1)
		return

	var simulated_bounce_position: Vector2 = Vector2.ZERO
	for event in simulation_result.trace_events:
		if str(event.get("kind", "")) == "support":
			simulated_bounce_position = event.get("position", Vector2.ZERO)
			break
	var simulated_bounce_error: float = simulated_bounce_position.distance_to(_bounce_position)
	if corrected and simulated_bounce_error > 0.1:
		push_error("Predicted support contact differs from runtime by %.2f px: %s" % [simulated_bounce_error, str(case)])
		get_tree().quit(1)
		return
	var offset: Vector2 = _bounce_position - predicted
	var geometric_entry: Vector2 = predicted if corrected else predicted + facing * entry_pad
	var entry_error: Vector2 = _bounce_position - geometric_entry
	var expected_outgoing: Vector2 = _bounce_incoming.bounce(facing) * grasshopper.bounce_multiplier
	if corrected:
		_corrected_offsets.append(offset)
		_corrected_sim_errors.append(simulated_bounce_error)
	else:
		_offsets.append(offset)
	print("CASE corrected=%d angle=%d speed=%d lateral=%d predicted=%s actual=%s offset=%s along=%.2f lateral=%.2f entry_pad=%.2f entry_error=%.2f sim_bounce=%s sim_error=%.2f incoming=%s outgoing=%s expected=%s error=%.2f" % [int(corrected), int(case["angle"]), int(case["speed"]), int(case["lateral"]), str(predicted), str(_bounce_position), str(offset), offset.dot(facing), offset.dot(tangent), entry_pad, entry_error.dot(facing), str(simulated_bounce_position), simulated_bounce_error, str(_bounce_incoming), str(_bounce_outgoing), str(expected_outgoing), _bounce_outgoing.distance_to(expected_outgoing)])

func _print_summary() -> void:
	_summarize("CURRENT", _offsets)
	_summarize("CORRECTED", _corrected_offsets)
	_summarize_errors("CORRECTED_SIM", _corrected_sim_errors)

func _summarize_errors(label: String, errors: Array[float]) -> void:
	if errors.is_empty():
		print("SUMMARY %s cases=0" % label)
		return
	var total: float = 0.0
	var maximum: float = 0.0
	for error in errors:
		total += error
		maximum = maxf(maximum, error)
	print("SUMMARY %s cases=%d avg=%.2f max=%.2f" % [label, errors.size(), total / float(errors.size()), maximum])

func _summarize(label: String, offsets: Array[Vector2]) -> void:
	if offsets.is_empty():
		print("SUMMARY %s cases=0" % label)
		return
	var along_total: float = 0.0
	var lateral_total: float = 0.0
	var along_min: float = INF
	var along_max: float = -INF
	for offset in offsets:
		var along: float = offset.dot(Vector2.DOWN)
		var lateral: float = offset.dot(Vector2.LEFT)
		along_total += along
		lateral_total += lateral
		along_min = minf(along_min, along)
		along_max = maxf(along_max, along)
	var count: float = float(offsets.size())
	print("SUMMARY %s cases=%d avg_along=%.2f avg_lateral=%.2f min_along=%.2f max_along=%.2f" % [label, offsets.size(), along_total / count, lateral_total / count, along_min, along_max])
