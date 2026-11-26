extends Node2D

const BODY_SCENE: PackedScene = preload("res://Scenes/body.tscn")
const KOGESTU_SCENE: PackedScene = preload("res://Scenes/kogetsu.tscn")
const SCORPION_SCENE: PackedScene = preload("res://Scenes/scorpion.tscn")
const SHIELD_SCENE: PackedScene = preload("res://Scenes/shield.tscn")
const InventoryScript = preload("res://Scripts/ai/ai_inventory.gd")
const PlannerScript = preload("res://Scripts/ai/ai_planner.gd")
const SimulatorScript = preload("res://Scripts/ai/ai_simulator.gd")
const Types = preload("res://Scripts/ai/ai_types.gd")

var _player: CharacterBody2D
var _enemy: CharacterBody2D
var _captured_damage_context: Dictionary = {}

func _ready() -> void:
	_player = BODY_SCENE.instantiate() as CharacterBody2D
	_enemy = BODY_SCENE.instantiate() as CharacterBody2D
	_player.allow_player_input = false
	_enemy.allow_player_input = false
	add_child(_player)
	add_child(_enemy)
	_player.global_position = Vector2(400.0, 400.0)
	_enemy.global_position = Vector2(1000.0, 800.0)
	_player.call("equip_slot", 0, KOGESTU_SCENE)
	_add_test_wall()
	await get_tree().physics_frame
	if not _validate_scorpion_context_damage() or not _validate_scorpion_turn_counts() or not _validate_simulator_damage_context():
		get_tree().quit(1)
		return
	if not _validate_damage_priority() or not _validate_defensive_threat_score():
		get_tree().quit(1)
		return
	if not _validate_lethal_attack_threshold():
		get_tree().quit(1)
		return
	if not _validate_defensive_lethal_override():
		get_tree().quit(1)
		return
	if not _validate_wall_bypass_threat() or not _validate_shield_threat_reduction():
		get_tree().quit(1)
		return
	if not _validate_post_hit_position():
		get_tree().quit(1)
		return
	print("AI_PLANNER_REGRESSION passed")
	get_tree().quit(0)

func _add_test_wall() -> void:
	var wall := StaticBody2D.new()
	wall.add_to_group("wall")
	wall.position = Vector2(700.0, 400.0)
	var collision := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(2.0, 2.0)
	collision.shape = shape
	wall.add_child(collision)
	add_child(wall)

func _validate_damage_priority() -> bool:
	var planner := PlannerScript.new()
	var lower_damage := Types.SimResult.new()
	lower_damage.hit_target = true
	lower_damage.damage = 25.0
	lower_damage.impact_speed = 1400.0
	lower_damage.support_hits = 1
	var higher_damage := Types.SimResult.new()
	higher_damage.hit_target = true
	higher_damage.damage = 26.0
	higher_damage.impact_speed = 500.0
	higher_damage.support_hits = 0
	if planner._score_aggressive(higher_damage) <= planner._score_aggressive(lower_damage):
		push_error("Aggressive scoring preferred speed/support count over higher damage")
		return false
	return true

func _validate_defensive_threat_score() -> bool:
	var planner := PlannerScript.new()
	planner.enemy_body = _enemy
	var safer := Types.SimResult.new()
	safer.threat_damage = 12.0
	safer.distance_from_player = 500.0
	var exposed := Types.SimResult.new()
	exposed.threat_damage = 60.0
	exposed.distance_from_player = 500.0
	if planner._score_defensive(safer, true) <= planner._score_defensive(exposed, true):
		push_error("Defensive scoring ignored simulated player damage")
		return false
	return true

func _validate_lethal_attack_threshold() -> bool:
	var planner := PlannerScript.new()
	planner.player_body = _player
	var current_hp: float = float(_player.get("Hp"))
	_player.set("Hp", 25.0)
	var lethal := Types.Plan.new()
	lethal.valid = true
	lethal.result = Types.SimResult.new()
	lethal.damage = 25.0
	var nonlethal := Types.Plan.new()
	nonlethal.valid = true
	nonlethal.result = Types.SimResult.new()
	nonlethal.damage = 24.9
	var invalid := Types.Plan.new()
	invalid.damage = 100.0
	var passed: bool = planner._is_lethal_attack(lethal) and not planner._is_lethal_attack(nonlethal) and not planner._is_lethal_attack(invalid)
	_player.set("Hp", current_hp)
	if not passed:
		push_error("Defensive override did not use valid damage against current player HP")
		return false
	return true

func _validate_defensive_lethal_override() -> bool:
	_enemy.call("equip_slot", 0, KOGESTU_SCENE)
	var inventory := InventoryScript.new()
	inventory.configure(self, _enemy)
	var simulator := SimulatorScript.new()
	simulator.configure(_enemy, _player, Callable(inventory, "calculate_damage"))
	var planner := PlannerScript.new()
	planner.configure(self, _enemy, _player, inventory, simulator)
	planner.aggressive_probability = 0.0
	planner.tricky = false
	planner.rng.seed = 1234
	var previous_hp: float = float(_player.get("Hp"))
	_player.set("Hp", 1.0)
	var lethal_plan: Types.Plan = planner.plan()
	_player.set("Hp", 1000.0)
	var defensive_plan: Types.Plan = planner.plan()
	_player.set("Hp", previous_hp)
	if lethal_plan.behavior != Types.Behavior.AGGRESSIVE or lethal_plan.damage < 1.0:
		push_error("Defensive behavior failed to take a lethal aggressive shot")
		return false
	if defensive_plan.behavior != Types.Behavior.DEFENSIVE or defensive_plan.damage >= 1000.0:
		push_error("A nonlethal aggressive plan did not continue to defense")
		return false
	return true

func _validate_wall_bypass_threat() -> bool:
	var enemy_simulator := SimulatorScript.new()
	enemy_simulator.configure(_enemy, _player, Callable())
	var planner := PlannerScript.new()
	planner.configure(self, _enemy, _player, null, enemy_simulator)
	planner._player_support_placements = planner._get_player_support_placements()
	var target_position := Vector2(800.0, 400.0)
	if planner._estimate_player_damage_at(target_position) > 0.0:
		push_error("Direct-only threat estimate did not detect the test wall")
		return false
	var simulated_damage: float = planner._estimate_simulated_player_threat_damage(target_position)
	if simulated_damage <= 0.0:
		push_error("Simulated player threat missed a reachable shot around the wall")
		return false
	return true

func _validate_shield_threat_reduction() -> bool:
	_enemy.call("equip_slot", 1, SHIELD_SCENE)
	var shield: Node = _enemy.call("get_equipped_shield") as Node
	if not is_instance_valid(shield) or not shield.has_method("begin_aiming"):
		push_error("Shield threat regression could not equip a Shield")
		return false
	shield.call("reset_damage_threshold")
	var inventory := InventoryScript.new()
	inventory.configure(self, _enemy)
	var simulator := SimulatorScript.new()
	simulator.configure(_enemy, _player, Callable(inventory, "calculate_damage"))
	var planner := PlannerScript.new()
	planner.configure(self, _enemy, _player, inventory, simulator)
	var guard_position := Vector2(800.0, 600.0)
	var raw_damage: float = planner._estimate_raw_player_damage_at(guard_position)
	if raw_damage <= 0.0:
		push_error("Shield threat regression had no raw player damage to reduce")
		return false
	shield.set("damage_threshold", raw_damage + 10.0)
	var threat: Dictionary = planner._evaluate_player_threat_at(guard_position)
	var adjusted_damage: float = float(threat.get("damage", raw_damage))
	var absorbed: float = float(threat.get("absorbed", 0.0))
	var direction: Vector2 = threat.get("shield_direction", Vector2.ZERO)
	var expected_direction: Vector2 = (_player.global_position - guard_position).normalized()
	if not bool(threat.get("shield_available", false)):
		push_error("Shield threat regression did not detect the equipped Shield")
		return false
	if adjusted_damage >= raw_damage or absf(absorbed - raw_damage) > 0.01:
		push_error("Shield threat regression did not reduce predicted player damage")
		return false
	if direction.dot(expected_direction) < 0.99:
		push_error("Shield threat regression produced an incorrect guard direction")
		return false
	var plan: Types.Plan = planner.plan()
	if not plan.shield_available or plan.shield_direction.length_squared() < 0.0001:
		push_error("Shield threat regression plan omitted the guard direction")
		return false
	print("SHIELD_THREAT raw=%.1f adjusted=%.1f absorbed=%.1f dir=%.1f,%.1f" % [raw_damage, adjusted_damage, absorbed, direction.x, direction.y])
	_enemy.call("equip_slot", 1, null)
	return true

func _validate_post_hit_position() -> bool:
	var simulator := SimulatorScript.new()
	simulator.configure(_player, _enemy, Callable(self, "_test_damage"))
	var result: Types.SimResult = simulator.simulate(
		Vector2(400.0, 900.0),
		Vector2.RIGHT * 900.0,
		[],
		10.5,
		false,
		"post-hit regression",
		false,
		Vector2(900.0, 950.0),
		true
	)
	if not result.hit_target or result.damage <= 0.0:
		push_error("Post-hit regression failed to detect and score target impact")
		return false
	if result.final_position.distance_to(result.impact_position) < 100.0:
		push_error("Post-hit simulation did not continue to a distinct resting position")
		return false
	if result.final_velocity.length() >= 0.5:
		push_error("Post-hit simulation did not decay to rest")
		return false
	return true

func _validate_scorpion_context_damage() -> bool:
	_enemy.call("set_turn_active", true)
	_enemy.call("equip_slot", 0, SCORPION_SCENE)
	var inventory := InventoryScript.new()
	inventory.configure(self, _enemy)
	var expected: float = 0.5 * float(_enemy.get("Attk")) * 3.0
	var from_count: float = inventory.calculate_damage(900.0, {"simulated": true, "collision_count": 3})
	var from_bounces: float = inventory.calculate_damage(900.0, {"simulated": true, "bounces": 2})
	if expected <= 0.0 or absf(from_count - expected) > 0.01 or absf(from_bounces - expected) > 0.01:
		push_error("Scorpion prediction did not use simulated collision context")
		return false
	print("SCORPION_CONTEXT expected=%.1f from_count=%.1f from_bounces=%.1f" % [expected, from_count, from_bounces])
	var scorpion: Node = _enemy.get("rslot1_instance")
	if scorpion != null and int(scorpion.call("get_tracked_collisions")) != 0:
		push_error("Simulated collision context bled into the live Scorpion count")
		return false
	var live_damage: float = inventory.calculate_damage(900.0)
	if absf(live_damage) > 0.01:
		push_error("Live Scorpion damage changed after simulated damage prediction")
		return false
	_enemy.call("equip_slot", 0, KOGESTU_SCENE)
	return true

func _validate_scorpion_turn_counts() -> bool:
	_enemy.call("equip_slot", 0, SCORPION_SCENE)
	_enemy.call("equip_slot", 1, SCORPION_SCENE)
	_enemy.call("set_turn_active", true)
	var slot_a: Node = _enemy.get("rslot1_instance")
	var slot_b: Node = _enemy.get("rslot2_instance")
	if slot_a == null or slot_b == null or slot_a == slot_b:
		push_error("Scorpion instances were not equipped separately")
		return false
	_enemy.call("notify_turn_collision")
	_enemy.call("notify_turn_collision")
	if int(slot_a.call("get_tracked_collisions")) != 2 or int(slot_b.call("get_tracked_collisions")) != 2:
		push_error("Scorpion collision counts were not tracked independently")
		return false
	slot_a.call("on_turn_collision")
	if int(slot_a.call("get_tracked_collisions")) != 3 or int(slot_b.call("get_tracked_collisions")) != 2:
		push_error("Scorpion instances shared a single collision count")
		return false
	var atk: float = float(_enemy.get("Attk"))
	var damage_a: float = float(slot_a.call("calculate_damage", _enemy, 900.0))
	var damage_b: float = float(slot_b.call("calculate_damage", _enemy, 900.0))
	if absf(damage_a - 0.5 * atk * 3.0) > 0.01 or absf(damage_b - 0.5 * atk * 2.0) > 0.01:
		push_error("Scorpion live damage did not use its own collision count")
		return false
	print("SCORPION_LIVE expected_a=%.1f damage_a=%.1f expected_b=%.1f damage_b=%.1f" % [0.5 * atk * 3.0, damage_a, 0.5 * atk * 2.0, damage_b])
	_enemy.call("set_turn_active", false)
	if int(slot_a.call("get_tracked_collisions")) != 0 or int(slot_b.call("get_tracked_collisions")) != 0:
		push_error("Scorpion counts did not reset at end of turn")
		return false
	var reset_damage: float = float(slot_a.call("calculate_damage", _enemy, 900.0))
	if absf(reset_damage) > 0.01:
		push_error("Scorpion damage did not reset with its collision count")
		return false
	print("SCORPION_RESET expected=0.0 damage=%.1f" % [reset_damage])
	_enemy.call("equip_slot", 0, KOGESTU_SCENE)
	_enemy.call("equip_slot", 1, null)
	return true

func _validate_simulator_damage_context() -> bool:
	_captured_damage_context = {}
	var simulator := SimulatorScript.new()
	simulator.configure(_enemy, _player, Callable(self, "_capture_damage_context"))
	var direction: Vector2 = (_player.global_position - _enemy.global_position).normalized()
	var result: Types.SimResult = simulator.simulate(
		_enemy.global_position,
		direction * simulator.max_speed,
		[],
		4.5,
		false,
		"damage context regression",
		false
	)
	if not result.hit_target:
		push_error("Damage-context regression failed to hit the target")
		return false
	if not bool(_captured_damage_context.get("simulated", false)):
		push_error("Simulator damage callback did not receive a simulation context")
		return false
	if int(_captured_damage_context.get("collision_count", 0)) < 1:
		push_error("Simulator damage context omitted the target contact collision")
		return false
	return true

func _test_damage(speed: float) -> float:
	return speed

func _capture_damage_context(speed: float, context: Dictionary) -> float:
	_captured_damage_context = context
	return speed
