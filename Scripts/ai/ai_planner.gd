extends RefCounted
class_name AiPlanner

const Types = preload("res://Scripts/ai/ai_types.gd")
const InventoryScript = preload("res://Scripts/ai/ai_inventory.gd")
const SimulatorScript = preload("res://Scripts/ai/ai_simulator.gd")

var room: Node = null
var enemy_body: CharacterBody2D = null
var player_body: CharacterBody2D = null
var inventory: InventoryScript = null
var simulator: SimulatorScript = null
var threat_simulator: SimulatorScript = null
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var aggressive_probability: float = 0.65
var tricky: bool = false
var debug_enabled: bool = false

var debug_paths: Array = []
var debug_placements: Array = []
var simulation_count: int = 0
var last_sample_count: int = 0
var last_chain_attempts: int = 0
var last_chain_successes: int = 0
var last_support_hits: int = 0
var last_impact_speed: float = 0.0
var last_max_speed: float = 0.0
var _player_support_placements: Array = []

func clear_debug() -> void:
	debug_paths = []
	debug_placements = []

func configure(target_room: Node, target_enemy: CharacterBody2D, target_player: CharacterBody2D, target_inventory: InventoryScript, target_simulator: SimulatorScript) -> void:
	room = target_room
	enemy_body = target_enemy
	player_body = target_player
	inventory = target_inventory
	simulator = target_simulator
	if threat_simulator == null:
		threat_simulator = SimulatorScript.new()
	if player_body != null and is_instance_valid(player_body):
		threat_simulator.configure(player_body, enemy_body, Callable(self, "_calculate_player_damage"))
	if rng == null:
		rng = RandomNumberGenerator.new()

func plan(consecutive_defensive: bool = false) -> Types.Plan:
	clear_debug()
	simulation_count = 0
	last_sample_count = 0
	last_chain_attempts = 0
	last_chain_successes = 0
	last_support_hits = 0
	last_impact_speed = 0.0
	last_max_speed = 0.0
	_player_support_placements = _get_player_support_placements()
	var initial_behavior: int = _choose_behavior()
	var chosen: Types.Plan = null
	if initial_behavior == Types.Behavior.AGGRESSIVE:
		chosen = _plan_aggressive()
		if (not chosen.valid) or _should_switch_defensive(chosen):
			var defensive_plan := _plan_defensive(false)
			defensive_plan.switched = true
			defensive_plan.notes = _add_note(defensive_plan.notes, "switched from aggressive")
			chosen = defensive_plan
	else:
		var lethal_attack := _plan_aggressive()
		if _is_lethal_attack(lethal_attack):
			lethal_attack.notes = _add_note(lethal_attack.notes, "lethal shot overrides defensive behavior")
			chosen = lethal_attack
		else:
			chosen = _plan_defensive(consecutive_defensive)
	chosen.simulation_count = simulation_count
	if chosen.result != null:
		last_support_hits = chosen.result.support_hits
		last_impact_speed = chosen.result.impact_speed
		last_max_speed = chosen.result.max_speed
		chosen.threat_damage = chosen.result.threat_damage
		_copy_shield_fields(chosen.result, chosen)
	return chosen

func _choose_behavior() -> int:
	if rng.randf() < clampf(aggressive_probability, 0.0, 1.0):
		return Types.Behavior.AGGRESSIVE
	return Types.Behavior.DEFENSIVE

func _plan_aggressive() -> Types.Plan:
	clear_debug()
	var candidates: Array = []
	last_sample_count = 0
	last_chain_attempts = 0
	last_chain_successes = 0
	var max_speed: float = inventory.get_max_speed()
	var direct_direction: Vector2 = _safe_direction(player_body.global_position - enemy_body.global_position)
	var aim_offsets: Array = [0.0, -8.0, 8.0]
	if tricky:
		aim_offsets = [-80.0, -65.0, -50.0, -35.0, -25.0, -15.0, -8.0, 0.0, 8.0, 15.0, 25.0, 35.0, 50.0, 65.0, 80.0]
	for angle in aim_offsets:
		var direct_velocity: Vector2 = direct_direction.rotated(deg_to_rad(float(angle))) * max_speed
		var direct_kind: String = "direct" if is_zero_approx(float(angle)) else "bank"
		var direct_note: String = "direct shot" if is_zero_approx(float(angle)) else "bank-angle shot"
		var direct_result: Types.SimResult = _run_sim(direct_velocity, [], direct_kind, direct_note)
		_register_candidate(candidates, direct_result, direct_velocity, [], direct_kind, direct_note, _score_aggressive(direct_result))

	var chain_lengths: Array = _chain_lengths()
	var pool: Array = _sample_positions(72)
	last_sample_count = pool.size()
	for chain_length in chain_lengths:
		var attempts: int = 42 if int(chain_length) == 1 else 30
		for variation in range(4):
			var corridor: Array = _corridor_chain(int(chain_length), player_body.global_position, variation)
			if corridor.is_empty():
				continue
			var corridor_placements: Array = _create_placements(corridor, player_body.global_position, int(chain_length))
			if corridor_placements.is_empty():
				continue
			var corridor_aim: Vector2 = _planned_contact_position(corridor_placements[0])
			var corridor_velocity: Vector2 = _safe_direction(corridor_aim - enemy_body.global_position) * max_speed
			var corridor_kind: String = "support_%d" % int(chain_length)
			var corridor_note: String = "%d-support corridor" % int(chain_length)
			var corridor_result: Types.SimResult = _run_sim(corridor_velocity, corridor_placements, corridor_kind, corridor_note)
			_register_candidate(candidates, corridor_result, corridor_velocity, corridor_placements, corridor_kind, corridor_note, _score_aggressive(corridor_result))
		for attempt in range(attempts):
			var positions: Array = _pick_chain(pool, int(chain_length), player_body.global_position)
			if positions.is_empty():
				continue
			var placements: Array = _create_placements(positions, player_body.global_position, int(chain_length))
			if placements.is_empty():
				continue
			var aim: Vector2 = _planned_contact_position(placements[0])
			var launch_velocity: Vector2 = _safe_direction(aim - enemy_body.global_position) * max_speed
			var kind: String = "support_%d" % int(chain_length)
			var note: String = "%d-support chain" % int(chain_length)
			var result: Types.SimResult = _run_sim(launch_velocity, placements, kind, note)
			_register_candidate(candidates, result, launch_velocity, placements, kind, note, _score_aggressive(result))

	_refine_aggressive_candidates(candidates)
	var best: Dictionary = _best_candidate(candidates)
	if best.is_empty():
		var failed := Types.Plan.new()
		failed.behavior = Types.Behavior.AGGRESSIVE
		failed.notes = "no aggressive path found"
		return failed
	_trace_selected_candidate(best)
	return _make_plan(best, Types.Behavior.AGGRESSIVE)

func _plan_defensive(evade: bool) -> Types.Plan:
	clear_debug()
	var candidates: Array = []
	last_sample_count = 0
	last_chain_attempts = 0
	last_chain_successes = 0
	var max_speed: float = inventory.get_max_speed()
	var supports: int = inventory.total_available_supports()
	var targets: Array = _sample_positions(96)
	last_sample_count = targets.size()
	_sort_positions_by_distance(targets, player_body.global_position, true)
	if (not tricky) or supports == 0:
		var direct_count: int = mini(24, targets.size())
		for i in range(direct_count):
			var destination: Vector2 = targets[i]
			var launch_velocity: Vector2 = _safe_direction(destination - enemy_body.global_position) * max_speed
			var result: Types.SimResult = _run_sim(launch_velocity, [], "defensive_direct", "defensive reposition")
			_register_candidate(candidates, result, launch_velocity, [], "defensive_direct", "defensive reposition", _score_defensive(result, evade))

	var chain_lengths: Array = _chain_lengths()
	for chain_length in chain_lengths:
		var attempts: int = 18 if int(chain_length) == 1 else 12
		for variation in range(3):
			if targets.is_empty():
				break
			var destination: Vector2 = targets[rng.randi_range(0, mini(20, targets.size()) - 1)]
			var corridor: Array = _corridor_chain(int(chain_length), destination, variation)
			if corridor.is_empty():
				continue
			var corridor_placements: Array = _create_placements(corridor, destination, int(chain_length))
			if corridor_placements.is_empty():
				continue
			var corridor_aim: Vector2 = _planned_contact_position(corridor_placements[0])
			var corridor_velocity: Vector2 = _safe_direction(corridor_aim - enemy_body.global_position) * max_speed
			var corridor_kind: String = "defensive_support_%d" % int(chain_length)
			var corridor_note: String = "defensive %d-support corridor" % int(chain_length)
			var corridor_result: Types.SimResult = _run_sim(corridor_velocity, corridor_placements, corridor_kind, corridor_note)
			_register_candidate(candidates, corridor_result, corridor_velocity, corridor_placements, corridor_kind, corridor_note, _score_defensive(corridor_result, evade))
		for attempt in range(attempts):
			if targets.is_empty():
				break
			var destination: Vector2 = targets[rng.randi_range(0, mini(20, targets.size()) - 1)]
			var positions: Array = _pick_chain(targets, int(chain_length), destination)
			if positions.is_empty():
				continue
			var placements: Array = _create_placements(positions, destination, int(chain_length))
			if placements.is_empty():
				continue
			var launch_velocity: Vector2 = _safe_direction(_planned_contact_position(placements[0]) - enemy_body.global_position) * max_speed
			var kind: String = "defensive_support_%d" % int(chain_length)
			var note: String = "defensive %d-support reposition" % int(chain_length)
			var result: Types.SimResult = _run_sim(launch_velocity, placements, kind, note)
			_register_candidate(candidates, result, launch_velocity, placements, kind, note, _score_defensive(result, evade))

	_refine_defensive_candidates(candidates, evade)
	var best: Dictionary = _best_candidate(candidates)
	if best.is_empty():
		var hold := Types.Plan.new()
		var hold_result := _empty_result()
		hold.behavior = Types.Behavior.DEFENSIVE
		hold.launch_velocity = Vector2.ZERO
		hold.final_position = enemy_body.global_position
		hold.valid = true
		hold.score = _score_defensive(hold_result, evade)
		hold.threat_damage = hold_result.threat_damage
		_copy_shield_fields(hold_result, hold)
		hold.notes = "hold position"
		return hold
	_trace_selected_candidate(best)
	return _make_plan(best, Types.Behavior.DEFENSIVE)

func _make_plan(candidate: Dictionary, behavior: int) -> Types.Plan:
	var result_plan := Types.Plan.new()
	var result: Types.SimResult = candidate.get("result")
	result_plan.behavior = behavior
	result_plan.launch_velocity = candidate.get("velocity", Vector2.ZERO)
	result_plan.placements = candidate.get("placements", [])
	result_plan.path = result.points
	result_plan.damage = result.damage
	result_plan.final_position = result.final_position
	result_plan.score = float(candidate.get("score", -INF))
	result_plan.valid = true
	result_plan.used_support_count = result_plan.placements.size()
	result_plan.threat_damage = result.threat_damage
	_copy_shield_fields(result, result_plan)
	result_plan.support_hits = result.support_hits
	result_plan.impact_speed = result.impact_speed
	result_plan.max_speed = result.max_speed
	var base_note: String = str(candidate.get("note", ""))
	result_plan.notes = "%s | dmg %.1f | threat %.1f | impact %.1f | peak %.1f | rest %.0f,%.0f | hits %d/%d" % [
		base_note,
		result.damage,
		result.threat_damage,
		result.impact_speed,
		result.max_speed,
		result.final_position.x,
		result.final_position.y,
		result.support_hits,
		result_plan.used_support_count,
	]
	result_plan.result = result
	return result_plan

func _run_sim(launch_velocity: Vector2, placements: Array, kind: String, _note: String, record_points: bool = false, continue_after_target: bool = false, max_time: float = 4.5) -> Types.SimResult:
	simulation_count += 1
	var result: Types.SimResult = simulator.simulate(enemy_body.global_position, launch_velocity, placements, max_time, record_points, kind, false, null, continue_after_target)
	result.distance_from_player = result.final_position.distance_to(player_body.global_position)
	_apply_threat_to_result(result, _evaluate_player_threat_at(result.final_position))
	return result

func _register_candidate(candidates: Array, result: Types.SimResult, velocity: Vector2, placements: Array, kind: String, note: String, score: float) -> void:
	var candidate: Dictionary = {
		"result": result,
		"velocity": velocity,
		"placements": placements,
		"kind": kind,
		"note": note,
		"score": score - float(maxi(0, placements.size() - result.support_hits)) * 35.0,
	}
	candidates.append(candidate)

func _trace_selected_candidate(candidate: Dictionary) -> void:
	if not debug_enabled:
		return
	var velocity: Vector2 = candidate.get("velocity", Vector2.ZERO)
	var placements: Array = candidate.get("placements", [])
	var kind: String = str(candidate.get("kind", ""))
	var note: String = str(candidate.get("note", ""))
	var evaluated_result: Types.SimResult = candidate.get("result")
	var result: Types.SimResult = _run_sim(velocity, placements, kind, note, true, true, 10.5)
	if evaluated_result != null:
		result.threat_damage = evaluated_result.threat_damage
		result.threat_raw_damage = evaluated_result.threat_raw_damage
		result.threat_absorbed = evaluated_result.threat_absorbed
		result.shield_available = evaluated_result.shield_available
		result.shield_direction = evaluated_result.shield_direction
		result.shield_target = evaluated_result.shield_target
		result.risk = evaluated_result.risk
	candidate["result"] = result
	_record_debug(result, placements)

func _record_debug(result: Types.SimResult, placements: Array) -> void:
	if debug_paths.size() < 120:
		debug_paths.append({
			"points": result.points,
			"kind": result.kind,
			"hit": result.hit_target,
			"damage": result.damage,
			"impact_speed": result.impact_speed,
			"support_hits": result.support_hits,
			"risk": result.risk,
			"threat_damage": result.threat_damage,
			"threat_raw_damage": result.threat_raw_damage,
			"threat_absorbed": result.threat_absorbed,
			"shield_available": result.shield_available,
			"shield_direction": result.shield_direction,
		})
	for placement in placements:
		if debug_placements.size() < 80 and not debug_placements.has(placement):
			debug_placements.append(placement)

func _best_candidate(candidates: Array) -> Dictionary:
	var best_index: int = -1
	var best_score: float = -INF
	for i in range(candidates.size()):
		var score: float = float(candidates[i].get("score", -INF))
		if best_index < 0 or score > best_score:
			best_index = i
			best_score = score
	if best_index < 0:
		return {}
	return candidates[best_index]

func _refine_aggressive_candidates(candidates: Array) -> void:
	var ranked: Array = candidates.duplicate()
	ranked.sort_custom(func(a, b): return float(a.get("score", -INF)) > float(b.get("score", -INF)))
	var refined_count: int = 0
	for candidate in ranked:
		var initial_result: Types.SimResult = candidate.get("result")
		if initial_result == null or not initial_result.hit_target:
			continue
		var velocity: Vector2 = candidate.get("velocity", Vector2.ZERO)
		var placements: Array = candidate.get("placements", [])
		var kind: String = str(candidate.get("kind", ""))
		var result: Types.SimResult = simulator.simulate(
			enemy_body.global_position,
			velocity,
			placements,
			10.5,
			false,
			kind,
			false,
			player_body.global_position,
			true
		)
		simulation_count += 1
		result.distance_from_player = result.final_position.distance_to(player_body.global_position)
		_apply_threat_to_result(result, _evaluate_player_threat_at(result.final_position))
		candidate["result"] = result
		candidate["score"] = _score_aggressive(result) - float(maxi(0, placements.size() - result.support_hits)) * 35.0
		refined_count += 1
		if refined_count >= 8:
			break

func _refine_defensive_candidates(candidates: Array, evade: bool) -> void:
	var ranked: Array = candidates.duplicate()
	ranked.sort_custom(func(a, b): return float(a.get("score", -INF)) > float(b.get("score", -INF)))
	var refined_count: int = mini(8, ranked.size())
	for i in range(refined_count):
		var candidate: Dictionary = ranked[i]
		var initial_result: Types.SimResult = candidate.get("result")
		if initial_result == null:
			continue
		var velocity: Vector2 = candidate.get("velocity", Vector2.ZERO)
		var placements: Array = candidate.get("placements", [])
		var kind: String = str(candidate.get("kind", ""))
		var result: Types.SimResult = simulator.simulate(
			enemy_body.global_position,
			velocity,
			placements,
			10.5,
			false,
			kind,
			false,
			player_body.global_position,
			true
		)
		simulation_count += 1
		result.distance_from_player = result.final_position.distance_to(player_body.global_position)
		_apply_threat_to_result(result, _evaluate_simulated_player_threat(result.final_position))
		candidate["result"] = result
		candidate["score"] = _score_defensive(result, evade) - float(maxi(0, placements.size() - result.support_hits)) * 35.0

func _score_aggressive(result: Types.SimResult) -> float:
	var score: float = -result.risk * 20.0 - minf(result.distance_from_player, 1000.0) * 0.02
	if result.hit_target:
		score += 100000.0 + result.damage * 10000.0
		score += result.impact_speed * 0.1 + float(result.support_hits) * 20.0
		score += (1.0 - clampf(result.risk, 0.0, 1.0)) * 100.0
	return score

func _score_defensive(result: Types.SimResult, evade: bool) -> float:
	var enemy_hp: float = maxf(1.0, float(enemy_body.get("Hp")))
	var safety: float = 1.0 - result.threat_damage / enemy_hp
	if evade:
		return safety * 2000.0 + result.distance_from_player * 0.12 - result.damage * 0.2
	return safety * 1000.0 + result.distance_from_player * 0.08 - result.damage * 0.2

func _should_switch_defensive(candidate_plan: Types.Plan) -> bool:
	if candidate_plan == null or not candidate_plan.valid or candidate_plan.result == null:
		return true
	if candidate_plan.result.risk < 1.0 or candidate_plan.result.damage <= 0.0:
		return false
	var player_hp: float = maxf(1.0, float(player_body.get("maxHP")))
	return candidate_plan.result.damage < player_hp * 0.25

func _is_lethal_attack(candidate_plan: Types.Plan) -> bool:
	if candidate_plan == null or not candidate_plan.valid or candidate_plan.result == null:
		return false
	if player_body == null or not is_instance_valid(player_body):
		return false
	var current_hp: float = maxf(0.0, float(player_body.get("Hp")))
	return current_hp > 0.0 and candidate_plan.damage >= current_hp

func _risk_for_damage(damage: float) -> float:
	var hp: float = maxf(1.0, float(enemy_body.get("Hp")))
	if damage <= 0.0:
		return 0.05
	return clampf(damage / hp, 0.0, 1.0)

func _get_enemy_shield() -> Node:
	if enemy_body == null or not is_instance_valid(enemy_body):
		return null
	if not enemy_body.has_method("get_equipped_shield"):
		return null
	var shield: Node = enemy_body.call("get_equipped_shield") as Node
	if not is_instance_valid(shield):
		return null
	if shield.has_method("is_broken") and bool(shield.call("is_broken")):
		return null
	return shield

func _estimate_raw_player_damage_at(position: Vector2) -> float:
	if player_body == null or not is_instance_valid(player_body):
		return 0.0
	var speed: float = float(player_body.get("max_drag")) * float(player_body.get("launch_force"))
	var friction: float = maxf(0.1, float(player_body.get("friction")))
	var reach: float = speed / friction
	if position.distance_to(player_body.global_position) > reach:
		return 0.0
	if simulator.is_wall_between(player_body.global_position, position, false):
		return 0.0
	var total: float = 0.0
	for property_name in ["rslot1_instance", "rslot2_instance"]:
		var item: Node = player_body.get(property_name) as Node
		total += InventoryScript.damage_for_item(player_body, item, speed, {"simulated": false})
	return total

func _apply_shield_to_threat(raw_damage: float, position: Vector2, source_direction: Vector2) -> Dictionary:
	var direction: Vector2 = _safe_direction(source_direction)
	var guard_distance: float = 48.0
	var shield: Node = _get_enemy_shield()
	if is_instance_valid(shield) and shield.get("guard_distance") != null:
		guard_distance = maxf(0.0, float(shield.get("guard_distance")))
	var threat: Dictionary = {
		"damage": raw_damage,
		"raw_damage": raw_damage,
		"absorbed": 0.0,
		"shield_available": is_instance_valid(shield),
		"shield_direction": direction,
		"shield_target": position + direction * guard_distance,
	}
	if not is_instance_valid(shield):
		return threat
	var capacity: float = INF
	if shield.has_method("get_damage_threshold"):
		capacity = maxf(0.0, float(shield.call("get_damage_threshold")))
	var absorbed: float = minf(raw_damage, capacity)
	threat["damage"] = maxf(0.0, raw_damage - absorbed)
	threat["absorbed"] = absorbed
	return threat

func _evaluate_player_threat_at(position: Vector2, source_direction: Vector2 = Vector2.ZERO) -> Dictionary:
	var direction: Vector2 = source_direction
	if direction.length_squared() < 0.0001 and player_body != null and is_instance_valid(player_body):
		direction = _safe_direction(player_body.global_position - position)
	return _apply_shield_to_threat(_estimate_raw_player_damage_at(position), position, direction)

func _estimate_player_damage_at(position: Vector2) -> float:
	return float(_evaluate_player_threat_at(position).get("damage", 0.0))

func _evaluate_simulated_player_threat(position: Vector2) -> Dictionary:
	if player_body == null or not is_instance_valid(player_body):
		return _apply_shield_to_threat(0.0, position, Vector2.ZERO)
	var fallback_direction: Vector2 = _safe_direction(player_body.global_position - position)
	if threat_simulator == null or not is_instance_valid(enemy_body):
		return _evaluate_player_threat_at(position, fallback_direction)
	var direction: Vector2 = _safe_direction(position - player_body.global_position)
	var max_speed: float = threat_simulator.max_speed
	var best_damage: float = 0.0
	var best_direction: Vector2 = fallback_direction
	var aim_offsets: Array[float] = [0.0, -8.0, 8.0, -20.0, 20.0, -38.0, 38.0]
	for angle in aim_offsets:
		var velocity: Vector2 = direction.rotated(deg_to_rad(angle)) * max_speed
		var result: Types.SimResult = threat_simulator.simulate(
			player_body.global_position,
			velocity,
			_player_support_placements,
			4.5,
			false,
			"player_threat",
			false,
			position,
			false
		)
		simulation_count += 1
		if result.hit_target and result.damage > best_damage:
			best_damage = result.damage
			if result.impact_velocity.length_squared() > 0.0001:
				best_direction = _safe_direction(-result.impact_velocity)
			else:
				best_direction = fallback_direction
	return _apply_shield_to_threat(best_damage, position, best_direction)

func _estimate_simulated_player_threat_damage(position: Vector2) -> float:
	return float(_evaluate_simulated_player_threat(position).get("damage", 0.0))

func _apply_threat_to_result(result: Types.SimResult, threat: Dictionary) -> void:
	if result == null:
		return
	result.threat_damage = float(threat.get("damage", 0.0))
	result.threat_raw_damage = float(threat.get("raw_damage", 0.0))
	result.threat_absorbed = float(threat.get("absorbed", 0.0))
	result.shield_available = bool(threat.get("shield_available", false))
	result.shield_direction = threat.get("shield_direction", Vector2.ZERO)
	result.shield_target = threat.get("shield_target", Vector2.ZERO)
	result.risk = _risk_for_damage(result.threat_damage)

func _copy_shield_fields(source: Object, target: Object) -> void:
	if source == null or target == null:
		return
	target.set("shield_available", bool(source.get("shield_available")))
	target.set("shield_direction", source.get("shield_direction"))
	target.set("shield_target", source.get("shield_target"))
	target.set("threat_raw_damage", float(source.get("threat_raw_damage")))
	target.set("threat_absorbed", float(source.get("threat_absorbed")))

func _get_player_support_placements() -> Array:
	var placements: Array = []
	if room == null or player_body == null or threat_simulator == null:
		return placements
	for child in room.get_children():
		var support_node := child as Node2D
		if support_node == null:
			continue
		if not child.has_method("is_owner_body") or not bool(child.call("is_owner_body", player_body)):
			continue
		if not child.has_method("get_facing_direction") or not child.has_method("get_ai_contact_offset"):
			continue
		var placement := Types.SupportPlacement.new()
		placement.position = support_node.global_position
		placement.facing = child.call("get_facing_direction")
		placement.contact_offset = float(child.call("get_ai_contact_offset", threat_simulator.body_radius))
		if child.has_method("get_bounce_multiplier"):
			placement.multiplier = maxf(0.1, float(child.call("get_bounce_multiplier")))
		var bounce_shape := child.get_node_or_null("BounceArea/BounceShape") as CollisionShape2D
		if bounce_shape != null and bounce_shape.shape is RectangleShape2D:
			var rectangle := bounce_shape.shape as RectangleShape2D
			placement.half_length = rectangle.size.x * 0.5
		placements.append(placement)
	return placements

func _calculate_player_damage(speed: float, context: Dictionary = {}) -> float:
	if player_body == null or not is_instance_valid(player_body):
		return 0.0
	var total: float = 0.0
	for property_name in ["rslot1_instance", "rslot2_instance"]:
		var item: Node = player_body.get(property_name) as Node
		total += InventoryScript.damage_for_item(player_body, item, speed, context)
	return total

func _chain_lengths() -> Array:
	var maximum: int = mini(inventory.total_available_supports(), 3)
	var result: Array = []
	if maximum <= 0:
		return result
	for i in range(1, maximum + 1):
		result.append(i)
	return result

func _corridor_chain(count: int, target: Vector2, variation: int) -> Array:
	var line: Vector2 = target - enemy_body.global_position
	var distance: float = line.length()
	var minimum_segment: float = maxf(80.0, simulator.body_radius * 2.0 + 16.0)
	if distance < minimum_segment * float(count + 1):
		return []
	var direction: Vector2 = line / distance
	var tangent: Vector2 = direction.orthogonal()
	var amplitude: float = minf(240.0, distance * 0.14) * (0.3 + float(variation) * 0.3)
	var positions: Array = []
	for i in range(count):
		var t: float = float(i + 1) / float(count + 1)
		var side: float = 1.0 if i % 2 == 0 else -1.0
		var offset: float = side * amplitude + rng.randf_range(-0.18, 0.18) * amplitude
		var position: Vector2 = enemy_body.global_position + direction * distance * t + tangent * offset
		if not _is_free_chain_position(position):
			return []
		positions.append(position)
	if not _chain_clear(positions, target):
		return []
	return positions

func _is_free_chain_position(position: Vector2) -> bool:
	var minimum_distance: float = maxf(80.0, simulator.body_radius * 2.0 + 16.0)
	if not _is_inside_room(position, simulator.body_radius + 16.0):
		return false
	if position.distance_to(enemy_body.global_position) < minimum_distance:
		return false
	if position.distance_to(player_body.global_position) < minimum_distance:
		return false
	if room != null and room.has_method("is_free_support_position"):
		return bool(room.call("is_free_support_position", position, enemy_body))
	return true

func _sample_positions(count: int) -> Array:
	var result: Array = []
	var room_size: Vector2 = _room_size()
	var margin: float = 180.0
	var width: float = maxf(400.0, room_size.x - margin * 2.0)
	var height: float = maxf(400.0, room_size.y - margin * 2.0)
	var cols: int = maxi(2, int(ceil(sqrt(float(count) * width / height))))
	var rows: int = maxi(2, int(ceil(float(count) / float(cols))))
	var cell_x: float = width / float(cols)
	var cell_y: float = height / float(rows)

	for row in range(rows):
		for col in range(cols):
			if result.size() >= count:
				break
			var position := Vector2(
				margin + cell_x * (float(col) + 0.5) + rng.randf_range(-cell_x * 0.3, cell_x * 0.3),
				margin + cell_y * (float(row) + 0.5) + rng.randf_range(-cell_y * 0.3, cell_y * 0.3)
			)
			_try_append_position(result, position)

	var line: Vector2 = player_body.global_position - enemy_body.global_position
	var tangent: Vector2 = line.normalized().orthogonal()
	for i in range(floori(float(count) / 3.0)):
		if result.size() >= count:
			break
		var t: float = rng.randf_range(0.12, 0.88)
		var offset: float = rng.randf_range(-320.0, 320.0)
		_try_append_position(result, enemy_body.global_position + line * t + tangent * offset)
	return result

func _try_append_position(target: Array, position: Vector2) -> void:
	var minimum_distance: float = maxf(80.0, simulator.body_radius * 2.0 + 16.0)
	if not _is_inside_room(position, simulator.body_radius + 16.0):
		return
	if position.distance_to(enemy_body.global_position) < minimum_distance:
		return
	if position.distance_to(player_body.global_position) < minimum_distance:
		return
	if room != null and room.has_method("is_free_support_position"):
		if not bool(room.call("is_free_support_position", position, enemy_body)):
			return
	for existing in target:
		if (existing as Vector2).distance_squared_to(position) < 6400.0:
			return
	target.append(position)

func _pick_chain(pool: Array, count: int, target: Vector2) -> Array:
	last_chain_attempts += 1
	var available: Array = pool.duplicate()
	var chosen: Array = []
	var previous: Vector2 = enemy_body.global_position
	for i in range(count):
		var reachable: Array = []
		for position in available:
			if not simulator.is_wall_between(previous, position, false):
				reachable.append(position)
		if reachable.is_empty():
			return []
		var remaining_distance: float = previous.distance_to(target)
		var desired_progress: float = remaining_distance / float(count - i + 1)
		var ranked: Array = []
		for position in reachable:
			var progress: float = remaining_distance - (position as Vector2).distance_to(target)
			var detour: float = previous.distance_to(position) + (position as Vector2).distance_to(target) - remaining_distance
			ranked.append({
				"position": position,
				"score": absf(progress - desired_progress) + maxf(0.0, detour) * 0.75,
			})
		ranked.sort_custom(func(a, b): return float(a.get("score", INF)) < float(b.get("score", INF)))
		var shortlist_size: int = mini(12, ranked.size())
		var selected: Dictionary = ranked[rng.randi_range(0, shortlist_size - 1)]
		var position: Vector2 = selected.get("position", previous)
		chosen.append(position)
		available.erase(position)
		previous = position
	if simulator.is_wall_between(previous, target, false):
		return []
	if not _chain_clear(chosen, target):
		return []
	last_chain_successes += 1
	return chosen

func _chain_clear(positions: Array, target: Vector2) -> bool:
	var previous: Vector2 = enemy_body.global_position
	for position in positions:
		if simulator.is_wall_between(previous, position, false):
			return false
		previous = position
	return not simulator.is_wall_between(previous, target, false)

func _create_placements(positions: Array, target: Vector2, required: int) -> Array:
	var entries: Array = inventory.get_available_support_entries()
	if inventory.total_available_supports() < required:
		return []
	var ordered: Array = []
	var seen_slots: Dictionary = {}
	for entry in entries:
		if not seen_slots.has(entry.slot):
			ordered.append(entry)
			seen_slots[entry.slot] = true
	for entry in entries:
		if not ordered.has(entry):
			ordered.append(entry)
	var usage: Dictionary = {}
	var placements: Array = []
	for i in range(required):
		var selected: InventoryScript.SupportEntry = null
		for entry in ordered:
			var used: int = int(usage.get(entry.slot, 0))
			if used < entry.remaining:
				selected = entry
				usage[entry.slot] = used + 1
				break
		if selected == null:
			return []
		var placement := Types.SupportPlacement.new()
		placement.core_id = selected.core_id
		placement.slot = selected.slot
		placement.position = positions[i]
		placement.contact_offset = selected.contact_offset
		placement.multiplier = selected.multiplier
		placement.half_length = selected.half_length
		placements.append(placement)
	_orient_chain(placements, target)
	for placement in placements:
		if not _is_free_support_position(placement.position):
			return []
	return placements

func _orient_chain(placements: Array, target: Vector2) -> void:
	var previous: Vector2 = enemy_body.global_position
	for i in range(placements.size()):
		var placement: Types.SupportPlacement = placements[i]
		var contact_position: Vector2 = placement.position
		var next: Vector2 = target
		if i + 1 < placements.size():
			next = placements[i + 1].position
		var incoming: Vector2 = (contact_position - previous).normalized()
		var outgoing: Vector2 = (next - contact_position).normalized()
		var facing: Vector2 = outgoing - incoming
		if facing.length_squared() < 0.0001:
			facing = incoming.orthogonal() * 0.95 - incoming * 0.1
		if facing.length_squared() < 0.0001:
			facing = Vector2.DOWN.orthogonal()
		facing = facing.normalized()
		placement.rotation = facing.angle() - Vector2.DOWN.angle()
		facing = Vector2.DOWN.rotated(placement.rotation).normalized()
		placement.facing = facing
		placement.position = contact_position - facing * placement.contact_offset
		previous = contact_position

func _planned_contact_position(placement: Types.SupportPlacement) -> Vector2:
	return placement.position + placement.facing * placement.contact_offset

func _is_free_support_position(position: Vector2) -> bool:
	if not _is_inside_room(position, simulator.body_radius + 16.0):
		return false
	if room != null and room.has_method("is_free_support_position"):
		return bool(room.call("is_free_support_position", position, enemy_body))
	return true

func _is_inside_room(world_position: Vector2, margin: float) -> bool:
	var local_position: Vector2 = world_position
	if room is Node2D:
		local_position = (room as Node2D).to_local(world_position)
	var size: Vector2 = _room_size()
	return local_position.x >= margin and local_position.y >= margin and local_position.x <= size.x - margin and local_position.y <= size.y - margin

func _room_size() -> Vector2:
	if room != null:
		var configured: Variant = room.get("room_size")
		if configured is Vector2:
			return configured
	return Vector2(2688.0, 1536.0)

func _sort_positions_by_distance(positions: Array, origin: Vector2, descending: bool) -> void:
	for i in range(positions.size()):
		for j in range(i + 1, positions.size()):
			var a: float = (positions[i] as Vector2).distance_squared_to(origin)
			var b: float = (positions[j] as Vector2).distance_squared_to(origin)
			var should_swap: bool = a > b if descending else a < b
			if should_swap:
				var temporary: Vector2 = positions[i]
				positions[i] = positions[j]
				positions[j] = temporary

func _safe_direction(direction: Vector2) -> Vector2:
	if direction.length_squared() < 0.0001:
		return Vector2.RIGHT
	return direction.normalized()

func _empty_result() -> Types.SimResult:
	var result := Types.SimResult.new()
	result.final_position = enemy_body.global_position
	result.distance_from_player = enemy_body.global_position.distance_to(player_body.global_position)
	_apply_threat_to_result(result, _evaluate_player_threat_at(enemy_body.global_position))
	return result

func _add_note(current: String, addition: String) -> String:
	if current.is_empty():
		return addition
	return (current + "\n" + addition).substr(0, 700)
