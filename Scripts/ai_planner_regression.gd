extends Node2D

const BODY_SCENE: PackedScene = preload("res://Scenes/body.tscn")
const KOGESTU_SCENE: PackedScene = preload("res://Scenes/kogetsu.tscn")
const SCORPION_SCENE: PackedScene = preload("res://Scenes/scorpion.tscn")
const SHIELD_SCENE: PackedScene = preload("res://Scenes/shield.tscn")
const GRASSHOPPER_SCENE: PackedScene = preload("res://Scenes/grasshopper.tscn")
const THRUSTPAD_SCENE: PackedScene = preload("res://Scenes/thrustpad.tscn")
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
	if not _validate_shield_pressure_prediction():
		get_tree().quit(1)
		return
	var wall_aware_ok: bool = await _validate_wall_aware_shield_direction()
	if not wall_aware_ok:
		get_tree().quit(1)
		return
	if not _validate_post_hit_position():
		get_tree().quit(1)
		return
	if not _validate_difficulty_selection():
		get_tree().quit(1)
		return
	if not _validate_thrustpad_metadata() or not _validate_thrustpad_visibility() or not _validate_thrustpad_inventory_and_chains():
		get_tree().quit(1)
		return
	if not _validate_thrustpad_simulator() or not _validate_player_thrustpad_threat():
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

func get_support_counts(body: Node) -> Array:
	var result: Array = []
	for slot in range(2):
		var core_id: String = ""
		if body != null and body.has_method("get_support_core"):
			core_id = str(body.call("get_support_core", 2 + slot))
		result.append(0 if core_id.is_empty() else get_support_limit(core_id))
	return result

func get_support_limit(core_id: String) -> int:
	if core_id == "thrustpad":
		return 2
	if core_id == "grasshopper":
		return 3
	return 3

func get_support_scene(core_id: String) -> PackedScene:
	if core_id == "thrustpad":
		return THRUSTPAD_SCENE
	if core_id == "grasshopper":
		return GRASSHOPPER_SCENE
	return null

func is_free_support_position(_position: Vector2, _owner_node: Node) -> bool:
	return true

func _equip_support(body: CharacterBody2D, slot: int, scene: PackedScene, core_id: String) -> Node2D:
	var item := scene.instantiate() as Node2D
	if item == null:
		return null
	body.add_child(item)
	if item.has_method("set_owner_body"):
		item.call("set_owner_body", body)
	var property_name: String = "lslot1_instance" if slot == 2 else "lslot2_instance"
	body.set(property_name, item)
	body.call("equip_support_core", slot, core_id)
	return item

func _clear_support(body: CharacterBody2D, slot: int, item: Node) -> void:
	if item != null and is_instance_valid(item):
		item.queue_free()
	var property_name: String = "lslot1_instance" if slot == 2 else "lslot2_instance"
	body.set(property_name, null)
	body.call("equip_support_core", slot, "")

func _clear_player_support_test(pad: Node, was_active: bool) -> void:
	_clear_support(_player, 2, pad)
	_player.set("turn_active", was_active)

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

func _validate_shield_pressure_prediction() -> bool:
	_player.call("equip_slot", 1, SHIELD_SCENE)
	var shield: Node = _player.call("get_equipped_shield") as Node
	if not is_instance_valid(shield):
		push_error("Shield pressure regression could not equip a Shield")
		return false
	shield.call("reset_damage_threshold")
	var facing: Vector2 = (_enemy.global_position - _player.global_position).normalized()
	if not bool(shield.call("set_guard_direction", facing, true)):
		push_error("Shield pressure regression could not activate the guard")
		_clear_player_shield_test(null)
		return false
	var support: Node2D = GRASSHOPPER_SCENE.instantiate() as Node2D
	if support == null:
		push_error("Shield pressure regression could not create a support core")
		_clear_player_shield_test(null)
		return false
	_player.add_child(support)
	support.call("set_owner_body", _player)
	_player.set("lslot1_instance", support)
	_player.set("lslot1_core", "grasshopper")
	var inventory := InventoryScript.new()
	inventory.configure(self, _enemy)
	var simulator := SimulatorScript.new()
	simulator.configure(_enemy, _player, Callable(inventory, "calculate_damage"))
	var planner := PlannerScript.new()
	planner.configure(self, _enemy, _player, inventory, simulator)
	planner.rng.seed = 4321
	if not planner._is_player_shield_facing_enemy():
		push_error("Shield pressure regression did not detect a player guard facing the enemy")
		_clear_player_shield_test(support)
		return false
	var block_area: Area2D = shield.get_node_or_null("BlockArea") as Area2D
	var block_shape: CollisionShape2D = shield.get_node_or_null("BlockArea/BlockShape") as CollisionShape2D
	if block_area == null or block_shape == null:
		push_error("Shield pressure regression could not locate the guard block")
		_clear_player_shield_test(support)
		return false
	var contact_position: Vector2 = block_area.to_global(block_shape.position)
	var guarded := Types.SimResult.new()
	guarded.hit_target = true
	guarded.damage = 30.0
	guarded.distance_from_player = 650.0
	guarded.impact_speed = 900.0
	guarded.impact_velocity = -facing * 900.0
	guarded.impact_position = contact_position
	var flank := Types.SimResult.new()
	flank.hit_target = true
	flank.damage = 30.0
	flank.distance_from_player = 650.0
	flank.impact_speed = 900.0
	flank.impact_velocity = facing * 900.0
	flank.impact_position = contact_position
	var guarded_score: float = planner._score_aggressive(guarded)
	var flank_score: float = planner._score_aggressive(flank)
	if guarded_score >= flank_score:
		push_error("Aggressive scoring did not prune a player-shield-guarded hit")
		_clear_player_shield_test(support)
		return false
	var chain: Array = planner._shield_flank_chain(1, 0)
	if chain.is_empty():
		push_error("Shield pressure regression did not produce a flank support path")
		_clear_player_shield_test(support)
		return false
	var flank_position: Vector2 = chain[0]
	if (flank_position - _player.global_position).dot(facing) >= 0.0:
		push_error("Shield flank path did not move behind the player guard")
		_clear_player_shield_test(support)
		return false
	var source: Vector2 = planner.predict_player_threat_source(_enemy.global_position)
	if source.length_squared() < 0.0001:
		push_error("Shield pressure regression produced no predicted threat source")
		_clear_player_shield_test(support)
		return false
	if planner.simulation_count <= 7:
		push_error("Multi-support threat prediction did not add extra simulations")
		_clear_player_shield_test(support)
		return false
	print("SHIELD_PRESSURE guarded=%.0f flank=%.0f sims=%d" % [guarded_score, flank_score, planner.simulation_count])
	_clear_player_shield_test(support)
	return true

func _validate_wall_aware_shield_direction() -> bool:
	var original_position: Vector2 = _enemy.global_position
	var planner := PlannerScript.new()
	planner.room = self
	planner.enemy_body = _enemy
	planner.player_body = _player
	var near_position := Vector2(760.0, 400.0)
	_enemy.global_position = near_position
	await get_tree().physics_frame
	var wall_facing: Vector2 = planner.choose_shield_direction(near_position, Vector2.LEFT, _enemy)
	if wall_facing.dot(Vector2.LEFT) > 0.5 or wall_facing.dot(Vector2.RIGHT) < 0.5:
		push_error("Wall-aware shield direction still faced the nearby test wall")
		_enemy.global_position = original_position
		return false
	var far_position := Vector2(1000.0, 800.0)
	_enemy.global_position = far_position
	await get_tree().physics_frame
	var open_direction: Vector2 = planner.choose_shield_direction(far_position, Vector2.LEFT, _enemy)
	if open_direction.dot(Vector2.LEFT) < 0.99:
		push_error("Wall-aware shield direction changed a clear preferred direction")
		_enemy.global_position = original_position
		return false
	print("WALL_SHIELD near=(%.2f,%.2f) far=(%.2f,%.2f)" % [wall_facing.x, wall_facing.y, open_direction.x, open_direction.y])
	_enemy.global_position = original_position
	return true

func _clear_player_shield_test(support: Node) -> void:
	if support != null and is_instance_valid(support):
		support.queue_free()
	_player.set("lslot1_instance", null)
	_player.set("lslot1_core", "")
	_player.call("equip_slot", 1, null)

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

func _validate_thrustpad_metadata() -> bool:
	var pad := THRUSTPAD_SCENE.instantiate() as Node2D
	if pad == null:
		push_error("Thrustpad AI regression could not instantiate the support")
		return false
	add_child(pad)
	pad.rotation = 0.0
	var kind: String = str(pad.call("get_ai_response_kind"))
	var boost_direction: Vector2 = pad.call("get_ai_boost_direction")
	var contact_offset: float = float(pad.call("get_ai_contact_offset", 32.0))
	var boost_multiplier: float = float(pad.call("get_ai_boost_multiplier"))
	var max_angle: float = float(pad.call("get_ai_max_entry_angle_degrees"))
	var core_id: String = str(pad.call("get_support_core_id"))
	var trigger_shape := pad.get_node_or_null("TriggerArea/TriggerShape") as CollisionShape2D
	var expected_offset: float = 32.0 + 32.0
	if trigger_shape != null and trigger_shape.shape is RectangleShape2D:
		expected_offset = 32.0 + (trigger_shape.shape as RectangleShape2D).size.y * 0.5 + trigger_shape.position.y
	pad.queue_free()
	if kind != "boost" or core_id != "thrustpad":
		push_error("Thrustpad AI regression exposed incorrect response or core metadata")
		return false
	if boost_direction.length_squared() < 0.000001 or boost_direction.normalized().dot(Vector2.UP) < 0.99:
		push_error("Thrustpad AI regression exposed an incorrect boost direction")
		return false
	if absf(contact_offset - expected_offset) > 0.6:
		push_error("Thrustpad AI regression exposed an incorrect contact offset")
		return false
	if absf(boost_multiplier - 1.8) > 0.01 or absf(max_angle - 18.0) > 0.01:
		push_error("Thrustpad AI regression exposed incorrect boost strength or angle gate")
		return false
	print("THRUSTPAD_META kind=%s offset=%.1f multiplier=%.2f angle=%.1f" % [kind, contact_offset, boost_multiplier, max_angle])
	return true

func _validate_thrustpad_visibility() -> bool:
	var test_body := BODY_SCENE.instantiate() as CharacterBody2D
	if test_body == null:
		push_error("Thrustpad visibility regression could not instantiate a body")
		return false
	add_child(test_body)
	test_body.call("equip_slot", 2, THRUSTPAD_SCENE)
	var pad := test_body.get("lslot1_instance") as Node2D
	if pad == null:
		push_error("Thrustpad visibility regression could not equip the support")
		test_body.free()
		return false
	var trigger_area := pad.get_node_or_null("TriggerArea") as Area2D
	var trigger_shape := pad.get_node_or_null("TriggerArea/TriggerShape") as CollisionShape2D
	if trigger_area == null or trigger_shape == null:
		push_error("Thrustpad visibility regression could not find the trigger")
		test_body.free()
		return false
	if pad.visible or trigger_area.monitoring or trigger_area.monitorable or not trigger_shape.disabled:
		push_error("Equipped thrustpad was visible or active before placement")
		test_body.free()
		return false
	if pad.has_method("set_owner_body"):
		pad.call("set_owner_body", _player)
	if not pad.visible or not trigger_area.monitoring or not trigger_area.monitorable or trigger_shape.disabled:
		push_error("Placed thrustpad was hidden or inactive on its owner's turn")
		test_body.free()
		return false
	if pad.has_method("set_visible_for_body"):
		pad.call("set_visible_for_body", _enemy)
	if pad.visible or trigger_area.monitoring or trigger_area.monitorable or not trigger_shape.disabled:
		push_error("Placed thrustpad stayed visible or active on another body's turn")
		test_body.free()
		return false
	test_body.free()
	print("THRUSTPAD_VISIBILITY equipped=hidden owner=visible other=hidden")
	return true

func _validate_thrustpad_inventory_and_chains() -> bool:
	var pad := _equip_support(_enemy, 2, THRUSTPAD_SCENE, "thrustpad")
	if pad == null:
		push_error("Thrustpad AI regression could not equip the support")
		return false
	var inventory := InventoryScript.new()
	inventory.configure(self, _enemy)
	var entries: Array = inventory.get_available_support_entries()
	if inventory.total_available_supports() != 2 or entries.size() != 1:
		push_error("Thrustpad inventory did not apply the per-core limit of two")
		_clear_support(_enemy, 2, pad)
		return false
	var entry: Object = entries[0]
	if str(entry.get("response_kind")) != "boost" or absf(float(entry.get("boost_multiplier")) - 1.8) > 0.01:
		push_error("Thrustpad inventory did not carry boost metadata")
		_clear_support(_enemy, 2, pad)
		return false
	var simulator := SimulatorScript.new()
	simulator.configure(_enemy, _player, Callable(self, "_test_damage"))
	var planner := PlannerScript.new()
	planner.configure(self, _enemy, _player, inventory, simulator)
	var lengths: Array = planner._chain_lengths()
	if lengths.size() != 2 or int(lengths[0]) != 1 or int(lengths[1]) != 2:
		push_error("Thrustpad chain lengths did not stop at the per-core inventory cap")
		_clear_support(_enemy, 2, pad)
		return false
	var positions: Array = [Vector2(1100.0, 800.0), Vector2(1250.0, 800.0)]
	var placements: Array = planner._create_placements(positions, Vector2(1600.0, 800.0), 2)
	if placements.size() != 2:
		push_error("Thrustpad chain did not create the expected placements")
		_clear_support(_enemy, 2, pad)
		return false
	for placement in placements:
		if str(placement.response_kind) != "boost" or placement.boost_direction.normalized().dot(Vector2.RIGHT) < 0.99:
			push_error("Thrustpad chain placement was not oriented along the incoming path")
			_clear_support(_enemy, 2, pad)
			return false
	_clear_support(_enemy, 2, pad)
	var grasshopper := _equip_support(_enemy, 3, GRASSHOPPER_SCENE, "grasshopper")
	pad = _equip_support(_enemy, 2, THRUSTPAD_SCENE, "thrustpad")
	if pad == null or grasshopper == null:
		push_error("Mixed-chain regression could not equip both support cores")
		_clear_support(_enemy, 2, pad)
		_clear_support(_enemy, 3, grasshopper)
		return false
	inventory = InventoryScript.new()
	inventory.configure(self, _enemy)
	if inventory.total_available_supports() != 5:
		push_error("Mixed support inventory did not combine per-core limits")
		_clear_support(_enemy, 2, pad)
		_clear_support(_enemy, 3, grasshopper)
		return false
	planner = PlannerScript.new()
	planner.configure(self, _enemy, _player, inventory, simulator)
	var mixed_positions: Array = [
		Vector2(1080.0, 800.0),
		Vector2(1200.0, 800.0),
		Vector2(1320.0, 800.0),
		Vector2(1440.0, 800.0),
		Vector2(1560.0, 800.0),
	]
	var mixed: Array = planner._create_placements(mixed_positions, Vector2(1750.0, 800.0), 5)
	var boost_count: int = 0
	for placement in mixed:
		if str(placement.response_kind) == "boost":
			boost_count += 1
	_clear_support(_enemy, 2, pad)
	_clear_support(_enemy, 3, grasshopper)
	if mixed.size() != 5 or boost_count != 2:
		push_error("Mixed support chain exceeded or ignored the thrustpad cap")
		return false
	print("THRUSTPAD_CHAIN lengths=%d mixed=%d boosts=%d" % [lengths.size(), mixed.size(), boost_count])
	return true

func _make_boost_placement(boost_direction: Vector2) -> Types.SupportPlacement:
	var placement := Types.SupportPlacement.new()
	placement.core_id = "thrustpad"
	placement.position = Vector2(500.0, 900.0)
	placement.contact_offset = 32.0
	placement.half_length = 64.0
	placement.response_kind = "boost"
	placement.boost_direction = boost_direction.normalized()
	placement.boost_multiplier = 1.8
	placement.max_entry_angle_degrees = 18.0
	placement.facing = -placement.boost_direction
	placement.rotation = placement.facing.angle() - Vector2.DOWN.angle()
	return placement

func _validate_thrustpad_simulator() -> bool:
	var simulator := SimulatorScript.new()
	simulator.configure(_enemy, _player, Callable(self, "_test_damage"))
	var accepted_result: Types.SimResult = simulator.simulate(
		Vector2(100.0, 900.0),
		Vector2.RIGHT * 700.0,
		[_make_boost_placement(Vector2.RIGHT)],
		2.0,
		false,
		"thrustpad boost accepted",
		true,
		Vector2(5000.0, 900.0),
		false
	)
	if accepted_result.support_hits != 1 or accepted_result.bounces != 0:
		push_error("Thrustpad simulator did not apply exactly one non-reflective boost")
		return false
	if accepted_result.max_speed < 1250.0 or accepted_result.max_speed > 1261.0:
		push_error("Thrustpad simulator boost speed did not match the runtime multiplier")
		return false
	var boost_events: int = 0
	for event in accepted_result.trace_events:
		if str(event.get("kind", "")) != "support":
			continue
		boost_events += 1
		var outgoing: Vector2 = event.get("outgoing", Vector2.ZERO)
		if outgoing.dot(Vector2.RIGHT) < 0.99:
			push_error("Thrustpad simulator boost trace pointed away from the pad direction")
			return false
	if boost_events != 1:
		push_error("Thrustpad simulator boost trace was missing")
		return false
	var incoming := Vector2.RIGHT.rotated(deg_to_rad(19.0))
	var rejected_start: Vector2 = Vector2(468.0, 900.0) - incoming * 368.0
	var rejected_result: Types.SimResult = simulator.simulate(
		rejected_start,
		incoming * 700.0,
		[_make_boost_placement(Vector2.RIGHT)],
		1.0,
		false,
		"thrustpad boost rejected",
		true,
		Vector2(5000.0, 900.0),
		false
	)
	if rejected_result.support_hits != 0 or rejected_result.final_velocity.length() > 700.0:
		push_error("Thrustpad simulator accepted an entry outside the 18 degree gate")
		return false
	print("THRUSTPAD_SIM accepted=%.1f hits=%d bounces=%d rejected_hits=%d" % [accepted_result.max_speed, accepted_result.support_hits, accepted_result.bounces, rejected_result.support_hits])
	return true

func _validate_player_thrustpad_threat() -> bool:
	var pad := THRUSTPAD_SCENE.instantiate() as Node2D
	if pad == null:
		push_error("Player threat regression could not instantiate a thrustpad")
		return false
	add_child(pad)
	pad.global_position = Vector2(600.0, 400.0)
	pad.rotation = 0.0
	if pad.has_method("set_owner_body"):
		pad.call("set_owner_body", _player)
	_player.set("lslot1_instance", pad)
	_player.call("equip_support_core", 2, "thrustpad")
	var was_active: bool = bool(_player.get("turn_active"))
	_player.set("turn_active", true)
	var inventory := InventoryScript.new()
	inventory.configure(self, _player)
	var simulator := SimulatorScript.new()
	simulator.configure(_enemy, _player, Callable(self, "_test_damage"))
	var planner := PlannerScript.new()
	planner.configure(self, _enemy, _player, inventory, simulator)
	var placements: Array = planner._get_player_support_placements()
	if placements.size() != 1:
		push_error("Player threat regression did not discover the thrustpad placement")
		_clear_player_support_test(pad, was_active)
		return false
	var placement: Types.SupportPlacement = placements[0]
	if str(placement.response_kind) != "boost" or placement.core_id != "thrustpad":
		push_error("Player threat regression lost the boost response metadata")
		_clear_player_support_test(pad, was_active)
		return false
	if placement.boost_direction.normalized().dot(Vector2.UP) < 0.99 or placement.facing.normalized().dot(Vector2.DOWN) < 0.99:
		push_error("Player threat regression oriented the thrustpad incorrectly")
		_clear_player_support_test(pad, was_active)
		return false
	if absf(placement.contact_offset - 74.0) > 0.6:
		push_error("Player threat regression used the wrong contact offset")
		_clear_player_support_test(pad, was_active)
		return false
	var simulations_before: int = planner.simulation_count
	planner._estimate_simulated_player_threat_damage(Vector2(900.0, 600.0))
	_clear_player_support_test(pad, was_active)
	if planner.simulation_count <= simulations_before + 7:
		push_error("Player thrustpad threat prediction did not add linear chain simulations")
		return false
	print("THRUSTPAD_THREAT placements=%d sims=%d" % [placements.size(), planner.simulation_count - simulations_before])
	return true

func _make_difficulty_candidate(damage: float, hit: bool, threat: float, score: float, velocity: Vector2, final_position: Vector2) -> Dictionary:
	var result := Types.SimResult.new()
	result.hit_target = hit
	result.damage = damage
	result.threat_damage = threat
	result.final_position = final_position
	return {
		"result": result,
		"velocity": velocity,
		"placements": [],
		"kind": "test",
		"note": "difficulty test",
		"score": score,
	}

func _validate_difficulty_selection() -> bool:
	var planner := PlannerScript.new()
	planner.room = self
	planner.enemy_body = _enemy
	planner.player_body = _player
	var original_max_hp: float = float(_player.get("maxHP"))
	_player.set("maxHP", 100.0)
	var strong := _make_difficulty_candidate(80.0, true, 0.0, 1000000.0, Vector2.RIGHT, _enemy.global_position + Vector2(400.0, 0.0))
	var weak := _make_difficulty_candidate(10.0, true, 0.0, 900000.0, Vector2.RIGHT, _enemy.global_position + Vector2(300.0, 0.0))
	var miss := _make_difficulty_candidate(0.0, false, 0.0, -100.0, Vector2.RIGHT, _enemy.global_position + Vector2(200.0, 0.0))
	var candidates: Array = [strong, weak, miss]
	planner.difficulty = Types.Difficulty.NIGHTMARE
	if planner._select_candidate(candidates, Types.Behavior.AGGRESSIVE) != strong:
		push_error("Nightmare difficulty did not preserve the global best candidate")
		return false
	if str(strong.get("difficulty_class", "")) != "strong_hit":
		push_error("Unguarded high damage hit was not classed as strong_hit")
		return false
	planner.difficulty = Types.Difficulty.EASY
	if planner._select_candidate(candidates, Types.Behavior.AGGRESSIVE) != weak:
		push_error("Easy difficulty did not select the weak hit")
		return false
	if str(weak.get("difficulty_class", "")) != "weak_hit":
		push_error("Low damage hit was not classed as weak_hit")
		return false
	planner.difficulty = Types.Difficulty.NOVICE
	if planner._select_candidate(candidates, Types.Behavior.AGGRESSIVE) != miss:
		push_error("Novice difficulty did not select the miss")
		return false
	planner.difficulty = Types.Difficulty.HARD
	if planner._select_candidate(candidates, Types.Behavior.AGGRESSIVE) != weak:
		push_error("Hard difficulty did not fall forward when only one strong hit existed")
		return false
	var strong_two := _make_difficulty_candidate(60.0, true, 0.0, 950000.0, Vector2.RIGHT, _enemy.global_position + Vector2(350.0, 0.0))
	candidates.append(strong_two)
	if planner._select_candidate(candidates, Types.Behavior.AGGRESSIVE) != strong_two:
		push_error("Hard difficulty did not select the second-ranked strong hit")
		return false
	if int(strong_two.get("difficulty_rank", -1)) != 1:
		push_error("Hard difficulty did not record the selected rank")
		return false
	var safe := _make_difficulty_candidate(0.0, false, 0.0, 100.0, Vector2.RIGHT, _enemy.global_position + Vector2(500.0, 0.0))
	var risky := _make_difficulty_candidate(0.0, false, 25.0, 90.0, Vector2.RIGHT, _enemy.global_position + Vector2(450.0, 0.0))
	var hold := _make_difficulty_candidate(0.0, false, 5.0, 50.0, Vector2.ZERO, _enemy.global_position)
	var defensive: Array = [safe, risky, hold]
	planner.difficulty = Types.Difficulty.NIGHTMARE
	if planner._select_candidate(defensive, Types.Behavior.DEFENSIVE) != safe:
		push_error("Nightmare difficulty did not preserve the best defensive candidate")
		return false
	if str(safe.get("difficulty_class", "")) != "safe_reposition":
		push_error("Safe reposition was not classed correctly")
		return false
	if planner._candidate_class(hold, Types.Behavior.DEFENSIVE) != "hold":
		push_error("Zero-velocity defensive candidate was not classed as hold")
		return false
	planner.difficulty = Types.Difficulty.NORMAL
	if planner._select_candidate(defensive, Types.Behavior.DEFENSIVE) != risky:
		push_error("Normal difficulty did not select the risky reposition")
		return false
	var plan: Types.Plan = planner._make_plan(risky, Types.Behavior.DEFENSIVE)
	if plan.difficulty_class != "risky_reposition" or plan.difficulty_rank != 0:
		push_error("Selected plan did not carry difficulty metadata")
		return false
	_player.set("maxHP", original_max_hp)
	print("DIFFICULTY_SELECT strong=%s weak=%s miss=%s" % [
		str(strong.get("difficulty_class", "")),
		str(weak.get("difficulty_class", "")),
		str(miss.get("difficulty_class", "")),
	])
	return true
