extends RefCounted
class_name AiTypes

enum Behavior { AGGRESSIVE, DEFENSIVE }

enum Difficulty { NIGHTMARE, HARD, NORMAL, EASY, NOVICE }

class SupportPlacement:
	var core_id: String = ""
	var slot: int = 2
	var position: Vector2 = Vector2.ZERO
	var rotation: float = 0.0
	var facing: Vector2 = Vector2.DOWN
	var contact_offset: float = 0.0
	var multiplier: float = 1.3
	var half_length: float = 50.0
	var response_kind: String = "reflect"
	var boost_direction: Vector2 = Vector2.UP
	var boost_multiplier: float = 1.0
	var max_entry_angle_degrees: float = 90.0

class SimResult:
	var points: PackedVector2Array = PackedVector2Array()
	var trace: PackedVector2Array = PackedVector2Array()
	var trace_velocities: PackedVector2Array = PackedVector2Array()
	var trace_events: Array[Dictionary] = []
	var trace_step: float = 0.0
	var final_position: Vector2 = Vector2.ZERO
	var final_velocity: Vector2 = Vector2.ZERO
	var impact_position: Vector2 = Vector2.ZERO
	var impact_velocity: Vector2 = Vector2.ZERO
	var post_hit_velocity: Vector2 = Vector2.ZERO
	var hit_target: bool = false
	var impact_speed: float = 0.0
	var damage: float = 0.0
	var threat_damage: float = 0.0
	var bounces: int = 0
	var support_hits: int = 0
	var max_speed: float = 0.0
	var distance_from_player: float = 0.0
	var risk: float = 1.0
	var score: float = -INF
	var kind: String = ""
	var shield_available: bool = false
	var shield_direction: Vector2 = Vector2.ZERO
	var shield_target: Vector2 = Vector2.ZERO
	var threat_raw_damage: float = 0.0
	var threat_absorbed: float = 0.0

class Plan:
	var behavior: int = Behavior.AGGRESSIVE
	var launch_velocity: Vector2 = Vector2.ZERO
	var placements: Array = []
	var path: PackedVector2Array = PackedVector2Array()
	var damage: float = 0.0
	var final_position: Vector2 = Vector2.ZERO
	var score: float = -INF
	var valid: bool = false
	var used_support_count: int = 0
	var threat_damage: float = 0.0
	var shield_available: bool = false
	var shield_direction: Vector2 = Vector2.ZERO
	var shield_target: Vector2 = Vector2.ZERO
	var threat_raw_damage: float = 0.0
	var threat_absorbed: float = 0.0
	var switched: bool = false
	var notes: String = ""
	var simulation_count: int = 0
	var support_hits: int = 0
	var impact_speed: float = 0.0
	var max_speed: float = 0.0
	var result: SimResult = null
	var difficulty_class: String = ""
	var difficulty_rank: int = 0
