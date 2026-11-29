extends Node2D
class_name Enemy

const Types = preload("res://Scripts/ai/ai_types.gd")
const AiInventoryScript = preload("res://Scripts/ai/ai_inventory.gd")
const AiSimulatorScript = preload("res://Scripts/ai/ai_simulator.gd")
const AiPlannerScript = preload("res://Scripts/ai/ai_planner.gd")

@export var Rslot1: PackedScene = preload("res://Scenes/kogetsu.tscn")
@export var Rslot2: PackedScene = null
@export var Lslot1: PackedScene = preload("res://Scenes/grasshopper.tscn")
@export var Lslot2: PackedScene = null
@export var tricky: bool = false
@export_enum("Nightmare", "Hard", "Normal", "Easy", "Novice") var difficulty: int = Types.Difficulty.NIGHTMARE
@export var debug_enabled: bool = true

var _aggressive: float = 0.65
var _defensive: float = 0.35

@export_range(0.0, 1.0, 0.01) var aggressive: float = 0.65:
	get:
		return _aggressive
	set(value):
		_aggressive = clampf(value, 0.0, 1.0)
		_defensive = 1.0 - _aggressive

@export_range(0.0, 1.0, 0.01) var defensive: float = 0.35:
	get:
		return _defensive
	set(value):
		_defensive = clampf(value, 0.0, 1.0)
		_aggressive = 1.0 - _defensive

@onready var body: CharacterBody2D = $Body

var room: Node = null
var player_body: CharacterBody2D = null
var inventory: AiInventoryScript = null
var simulator: AiSimulatorScript = null
var planner: AiPlannerScript = null
var debug_label: Label = null
var current_plan: Types.Plan = null

var _last_turn_active: bool = false
var _turn_planned: bool = false
var _end_requested: bool = false
var _pending_plan: Types.Plan = null
var _placements_applied: bool = false
var _launch_attempts: int = 0
var _previous_behavior_defensive: bool = false

func get_body() -> CharacterBody2D:
	if not is_instance_valid(body):
		body = get_node_or_null("Body") as CharacterBody2D
	return body

func _ready() -> void:
	var current_body := get_body()
	if current_body == null:
		push_error("Enemy requires a Body child")
		set_process(false)
		return
	_apply_loadout(current_body)
	room = _find_room()
	player_body = _find_player_body(current_body)
	inventory = AiInventoryScript.new()
	simulator = AiSimulatorScript.new()
	planner = AiPlannerScript.new()
	inventory.configure(room, current_body)
	simulator.configure(current_body, player_body, Callable(inventory, "calculate_damage"))
	planner.configure(room, current_body, player_body, inventory, simulator)
	planner.aggressive_probability = aggressive
	planner.tricky = tricky
	planner.difficulty = difficulty
	planner.debug_enabled = debug_enabled
	planner.rng.seed = Time.get_ticks_usec()
	debug_label = get_node_or_null("DebugLabel") as Label
	if debug_label != null:
		debug_label.visible = debug_enabled
		debug_label.text = "enemy idle"

func _apply_loadout(current_body: CharacterBody2D) -> void:
	current_body.call("equip_slot", 0, Rslot1)
	current_body.call("equip_slot", 1, Rslot2)
	current_body.call("equip_slot", 2, Lslot1)
	current_body.call("equip_slot", 3, Lslot2)

func _process(_delta: float) -> void:
	var current_body := get_body()
	if current_body == null or not is_instance_valid(current_body):
		return
	var active: bool = bool(current_body.get("turn_active"))
	if active and not _last_turn_active:
		_begin_turn()
	if not active:
		if _last_turn_active:
			if planner != null:
				planner.clear_debug()
			current_plan = null
			queue_redraw()
		_last_turn_active = false
		return
	if _pending_plan != null:
		_try_launch_pending()
	elif _turn_planned and not _end_requested and bool(current_body.call("can_end_turn")):
		_commit_shield_aim(current_body)
		_request_end_turn(current_body)
	_last_turn_active = active

func _begin_turn() -> void:
	var current_body := get_body()
	_turn_planned = false
	_end_requested = false
	_pending_plan = null
	_placements_applied = false
	_launch_attempts = 0
	current_plan = null
	if room == null:
		room = _find_room()
	if player_body == null or not is_instance_valid(player_body):
		player_body = _find_player_body(current_body)
	if room == null or player_body == null:
		current_body.call("set_turn_active", false)
		return
	inventory.refresh()
	simulator.configure(current_body, player_body, Callable(inventory, "calculate_damage"))
	planner.configure(room, current_body, player_body, inventory, simulator)
	planner.aggressive_probability = aggressive
	planner.tricky = tricky
	planner.difficulty = difficulty
	planner.debug_enabled = debug_enabled
	planner.clear_debug()
	var plan: Types.Plan = planner.plan(_previous_behavior_defensive)
	_previous_behavior_defensive = plan.behavior == Types.Behavior.DEFENSIVE
	current_plan = plan
	_update_debug_label(plan)
	queue_redraw()
	_pending_plan = plan
	_try_launch_pending()

func _try_launch_pending() -> void:
	if _pending_plan == null:
		return
	var current_body := get_body()
	if not _placements_applied:
		_apply_placements(_pending_plan.placements)
		_placements_applied = true
	_launch_attempts += 1
	var launched: bool = bool(current_body.call("launch_with_velocity", _pending_plan.launch_velocity))
	if launched:
		_pending_plan = null
		_turn_planned = true
		return
	if _launch_attempts >= 30:
		_pending_plan = null
		current_body.call("set_turn_active", false)

func _apply_placements(placements: Array) -> void:
	if room == null or not room.has_method("place_support_core"):
		return
	for placement in placements:
		var support: Types.SupportPlacement = placement as Types.SupportPlacement
		if support == null or support.position == Vector2.ZERO:
			continue
		var ui_slot: int = support.slot - 2
		if ui_slot < 0 or ui_slot > 1:
			continue
		room.call("place_support_core", get_body(), ui_slot, support.position, support.rotation)

func _commit_shield_aim(current_body: CharacterBody2D) -> void:
	if current_plan == null or not current_plan.shield_available:
		return
	var threat_position: Vector2 = current_plan.final_position
	if threat_position.length_squared() < 0.0001:
		threat_position = current_body.global_position
	var direction: Vector2 = Vector2.ZERO
	if planner != null and planner.has_method("predict_player_threat_source"):
		direction = planner.call("predict_player_threat_source", threat_position)
	if direction.length_squared() < 0.0001:
		direction = current_plan.shield_direction
	if direction.length_squared() < 0.0001:
		var offsets: Array = [0.0, 28.0, -28.0, 55.0, -55.0]
		var offset_index: int = current_plan.used_support_count % offsets.size()
		var to_player: Vector2 = Vector2.RIGHT
		if player_body != null and is_instance_valid(player_body):
			to_player = _safe_direction(player_body.global_position - current_body.global_position)
		direction = to_player.rotated(deg_to_rad(float(offsets[offset_index])))
	if planner != null and planner.has_method("choose_shield_direction"):
		direction = planner.call("choose_shield_direction", current_body.global_position, direction, current_body)
	var shield: Node = current_body.call("get_equipped_shield") as Node
	if not is_instance_valid(shield):
		return
	if shield.has_method("is_broken") and bool(shield.call("is_broken")):
		return
	if shield.has_method("set_guard_direction"):
		shield.call("set_guard_direction", direction, debug_enabled)
		return
	if shield.has_method("begin_aiming"):
		shield.call("begin_aiming")
	if shield.has_method("aim_at"):
		shield.call("aim_at", current_body.global_position + direction * 64.0)
	if shield.has_method("lock_aim"):
		shield.call("lock_aim")
	if shield.has_method("set_guard_visible"):
		shield.call("set_guard_visible", debug_enabled)

func _safe_direction(direction: Vector2) -> Vector2:
	if direction.length_squared() < 0.0001:
		return Vector2.RIGHT
	return direction.normalized()

func _request_end_turn(current_body: CharacterBody2D) -> void:
	_end_requested = true
	if room != null and room.has_method("request_end_turn"):
		room.call_deferred("request_end_turn", current_body)
	else:
		current_body.call("set_turn_active", false)

func _find_room() -> Node:
	var candidate: Node = get_parent()
	if candidate != null and candidate.has_method("place_support_core"):
		return candidate
	candidate = get_tree().current_scene
	if candidate != null and candidate.has_method("place_support_core"):
		return candidate
	return null

func _find_player_body(exclude_body: CharacterBody2D) -> CharacterBody2D:
	if Game != null:
		var managed: CharacterBody2D = Game.get_player_body() as CharacterBody2D
		if managed != null and is_instance_valid(managed) and managed != exclude_body:
			return managed
	for node in get_tree().get_nodes_in_group("body"):
		var candidate := node as CharacterBody2D
		if candidate != null and candidate != exclude_body and bool(candidate.get("allow_player_input")):
			return candidate
	return null

func get_ai_debug_state() -> Dictionary:
	return {
		"enemy_tricky": tricky,
		"planner_tricky": planner.tricky if planner != null else false,
		"difficulty": difficulty,
		"difficulty_class": current_plan.difficulty_class if current_plan != null else "",
		"difficulty_rank": current_plan.difficulty_rank if current_plan != null else -1,
		"support_entries": inventory.support_entries.size() if inventory != null else -1,
		"total_supports": inventory.total_available_supports() if inventory != null else -1,
		"chain_lengths": planner._chain_lengths() if planner != null else [],
		"path_count": planner.debug_paths.size() if planner != null else -1,
		"sample_count": planner.last_sample_count if planner != null else -1,
		"chain_attempts": planner.last_chain_attempts if planner != null else -1,
		"chain_successes": planner.last_chain_successes if planner != null else -1,
		"support_hits": planner.last_support_hits if planner != null else -1,
		"impact_speed": planner.last_impact_speed if planner != null else -1.0,
		"max_speed": planner.last_max_speed if planner != null else -1.0,
		"threat_damage": current_plan.threat_damage if current_plan != null else -1.0,
		"threat_raw_damage": current_plan.threat_raw_damage if current_plan != null else -1.0,
		"threat_absorbed": current_plan.threat_absorbed if current_plan != null else -1.0,
		"shield_available": current_plan.shield_available if current_plan != null else false,
		"shield_direction": current_plan.shield_direction if current_plan != null else Vector2.ZERO,
		"shield_target": current_plan.shield_target if current_plan != null else Vector2.ZERO,
		"final_position": current_plan.final_position if current_plan != null else Vector2.ZERO,
	}

func _update_debug_label(plan: Types.Plan) -> void:
	if debug_label == null:
		return
	var behavior_name: String = "aggressive" if plan.behavior == Types.Behavior.AGGRESSIVE else "defensive"
	var difficulty_names: Array = ["Nightmare", "Hard", "Normal", "Easy", "Novice"]
	var level_name: String = str(difficulty_names[clampi(difficulty, 0, difficulty_names.size() - 1)])
	var shield_text: String = "none"
	if plan.shield_available:
		shield_text = "%.1f, %.1f" % [plan.shield_direction.x, plan.shield_direction.y]
	var description: String = "behavior: %s\nlevel: %s #%d\nlaunch: %.1f, %.1f\ndamage: %.1f\nimpact: %.1f | peak: %.1f\nsupports: %d/%d\nthreat: %.1f (raw %.1f, absorbed %.1f)\nshield: %s\nscore: %.1f\npaths: %d\n%s" % [
		behavior_name,
		level_name,
		plan.difficulty_rank,
		plan.launch_velocity.x,
		plan.launch_velocity.y,
		plan.damage,
		plan.impact_speed,
		plan.max_speed,
		plan.support_hits,
		plan.used_support_count,
		plan.threat_damage,
		plan.threat_raw_damage,
		plan.threat_absorbed,
		shield_text,
		plan.score,
		planner.simulation_count,
		plan.notes,
	]
	debug_label.text = description

func _draw() -> void:
	if not debug_enabled or planner == null:
		return
	var current_body := get_body()
	var body_radius: float = 32.0
	if current_body != null and current_body.has_method("get_body_radius"):
		body_radius = float(current_body.call("get_body_radius"))
	var path_width: float = maxf(2.0, body_radius * 2.0)
	for entry in planner.debug_paths:
		var points: PackedVector2Array = entry.get("points", PackedVector2Array())
		if points.size() < 2:
			continue
		var color: Color = Color(0.2, 0.65, 1.0, 0.055)
		if bool(entry.get("hit", false)):
			color = Color(1.0, 0.35, 0.25, 0.11)
		draw_polyline(_to_local_points(points), color, path_width, true)
	if current_plan != null and current_plan.path.size() > 1:
		draw_polyline(_to_local_points(current_plan.path), Color(1.0, 0.92, 0.3, 0.42), path_width, true)
	for placement in planner.debug_placements:
		var support: Types.SupportPlacement = placement as Types.SupportPlacement
		if support == null:
			continue
		var center: Vector2 = support.position + support.facing * support.contact_offset
		var tangent: Vector2 = support.facing.orthogonal()
		var a: Vector2 = center - tangent * support.half_length
		var b: Vector2 = center + tangent * support.half_length
		draw_line(to_local(a), to_local(b), Color(0.4, 1.0, 0.35, 0.9), 3.0, true)

func _to_local_points(points: PackedVector2Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in points:
		result.append(to_local(point))
	return result
