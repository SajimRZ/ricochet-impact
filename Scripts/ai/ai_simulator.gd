extends RefCounted
class_name AiSimulator

const Types = preload("res://Scripts/ai/ai_types.gd")

const MAX_STEPS: int = 700

var body: CharacterBody2D = null
var target_body: CharacterBody2D = null
var damage_func: Callable = Callable()
var friction: float = 0.9
var wall_bounce_loss: float = 0.25
var object_bounce_loss: float = 0.1
var wall_min_slide_angle: float = deg_to_rad(15.0)
var max_speed: float = 1100.0
var body_radius: float = 32.0
var target_radius: float = 0.0
var _body_shape: CircleShape2D = null
var _shape_query: PhysicsShapeQueryParameters2D = null
var _body_rid: RID
var _target_rid: RID
var _query_exclusions: Array[RID] = []
var _query_includes_target: bool = true
var simulated_launch_speed: float = 0.0

func configure(attacker: CharacterBody2D, target: CharacterBody2D, damage_callable: Callable) -> void:
	body = attacker
	target_body = target
	damage_func = damage_callable
	_body_shape = null
	_shape_query = null
	_body_rid = RID()
	_target_rid = RID()
	target_radius = 0.0
	if body == null:
		return
	body_radius = _body_radius(body)
	if target_body != null and is_instance_valid(target_body):
		target_radius = _body_radius(target_body)
	_body_shape = CircleShape2D.new()
	_body_shape.radius = body_radius
	_shape_query = PhysicsShapeQueryParameters2D.new()
	_shape_query.shape = _body_shape
	_shape_query.collision_mask = int(body.get("collision_mask"))
	_shape_query.collide_with_bodies = true
	_shape_query.collide_with_areas = false
	_body_rid = body.get_rid()
	if target_body != null and is_instance_valid(target_body):
		_target_rid = target_body.get_rid()
	_query_includes_target = true
	_update_query_exclusions(false)
	friction = float(body.get("friction"))
	wall_bounce_loss = float(body.get("wall_bounce_loss"))
	object_bounce_loss = float(body.get("object_bounce_loss"))
	wall_min_slide_angle = float(body.get("wall_min_slide_angle"))
	if body.has_method("get_max_launch_speed"):
		max_speed = float(body.call("get_max_launch_speed"))
	else:
		max_speed = float(body.get("max_drag")) * float(body.get("launch_force"))

func simulate(start_position: Vector2, launch_velocity: Vector2, placements: Array, max_time: float = 4.5, record_points: bool = true, kind: String = "sim", record_trace: bool = false, target_position_override: Variant = null, continue_after_target: bool = false) -> Types.SimResult:
	var result := Types.SimResult.new()
	result.kind = kind
	result.max_speed = max_speed
	var pos: Vector2 = start_position
	var vel: Vector2 = launch_velocity
	simulated_launch_speed = launch_velocity.length()
	var has_target: bool = target_body != null and is_instance_valid(target_body)
	var simulated_target_position: Vector2 = target_body.global_position if has_target else Vector2.ZERO
	if typeof(target_position_override) == TYPE_VECTOR2:
		simulated_target_position = target_position_override
	var target_resolved: bool = false
	var step_dt: float = 1.0 / float(maxi(1, Engine.physics_ticks_per_second))
	result.trace_step = step_dt if record_trace else 0.0
	if record_trace:
		result.trace.append(pos)
		result.trace_velocities.append(vel)
	var points := PackedVector2Array()
	if record_points:
		points.append(pos)
	var space := body.get_world_2d().direct_space_state if body != null else null
	var support_cooldown: Dictionary = {}
	var pending_support_index: int = -1
	var pending_support_normal: Vector2 = Vector2.ZERO
	var pending_support_multiplier: float = 1.3
	var pending_support_step: int = -1
	var pending_support_kind: String = "reflect"
	var pending_support_boost_direction: Vector2 = Vector2.ZERO
	var pending_support_boost_multiplier: float = 1.0
	var pending_support_incoming_speed: float = 0.0
	var steps: int = mini(int(ceil(max_time / step_dt)), MAX_STEPS)

	for step in range(steps):
		if vel.length() < 0.5:
			break
		vel *= exp(-friction * step_dt)
		result.max_speed = maxf(result.max_speed, vel.length())
		var from: Vector2 = pos
		var to: Vector2 = pos + vel * step_dt
		var segment: Vector2 = to - from
		var best_t: float = 1.0
		var best_kind: String = ""
		var best_normal: Vector2 = Vector2.ZERO
		var best_collider: Object = null
		var best_support_index: int = -1

		for i in range(placements.size()):
			var placement: Types.SupportPlacement = placements[i] as Types.SupportPlacement
			if placement == null or placement.facing.length_squared() < 0.000001:
				continue
			if int(support_cooldown.get(i, -99)) + 3 >= step:
				continue
			var facing: Vector2 = placement.facing.normalized()
			if vel.dot(-facing) <= 0.0:
				continue
			if str(placement.response_kind) == "boost":
				var boost_direction: Vector2 = placement.boost_direction
				if boost_direction.length_squared() < 0.000001:
					boost_direction = -facing
				boost_direction = boost_direction.normalized()
				if vel.length_squared() < 0.000001:
					continue
				var alignment: float = vel.normalized().dot(boost_direction)
				var max_angle_degrees: float = maxf(0.0, placement.max_entry_angle_degrees)
				if alignment < cos(deg_to_rad(max_angle_degrees)):
					continue
			var tangent: Vector2 = facing.orthogonal()
			var half: float = maxf(1.0, placement.half_length)
			var face_center: Vector2 = placement.position + facing * (placement.contact_offset - body_radius)
			var support_t: float = _segment_capsule_entry(from, to, face_center, facing, tangent, half, body_radius)
			if support_t >= 0.0 and support_t < best_t:
				best_t = support_t
				best_kind = "support"
				best_normal = facing
				best_collider = placement
				best_support_index = i

		if has_target and not target_resolved:
			var combined_radius: float = target_radius + body_radius
			var target_t: float = _segment_circle_entry(from, to, simulated_target_position, combined_radius)
			if target_t >= 0.0 and target_t <= best_t:
				best_t = target_t
				best_kind = "target"
				best_normal = Vector2.ZERO
				best_collider = target_body

		if space != null and segment.length_squared() > 0.000001:
			var hit: Dictionary = _shape_cast_hit(space, from, to, false)
			if not hit.is_empty():
				var collider: Object = hit.get("collider")
				if collider != null and collider != target_body and not _is_descendant(collider, target_body):
					var hit_t: float = float(hit.get("t", 1.0))
					if hit_t < best_t:
						best_t = hit_t
						best_normal = hit.get("normal", -segment.normalized())
						best_collider = collider
						best_kind = str(hit.get("kind", "obstacle"))
						if best_kind == "wall":
							if absf(best_normal.x) > 0.98 and absf(best_normal.y) < 0.05:
								best_normal = Vector2(signf(best_normal.x), 0.0)
							elif absf(best_normal.y) > 0.98 and absf(best_normal.x) < 0.05:
								best_normal = Vector2(0.0, signf(best_normal.y))

		var travel: Vector2 = to - from
		var contact_position: Vector2 = from + travel * best_t
		var incoming_velocity: Vector2 = vel
		pos = contact_position

		if best_kind == "target":
			result.hit_target = true
			result.impact_speed = vel.length()
			result.impact_position = pos
			result.impact_velocity = vel
			if damage_func.is_valid():
				var damage_context: Dictionary = {
					"simulated": true,
					"impact_speed": result.impact_speed,
					"bounces": result.bounces,
					"support_hits": result.support_hits,
					"collision_count": result.bounces + 1,
					"contact_kind": best_kind,
				}
				if damage_func.get_argument_count() >= 2:
					result.damage = float(damage_func.call(result.impact_speed, damage_context))
				else:
					result.damage = float(damage_func.call(result.impact_speed))
			if record_points:
				points.append(pos)
			if continue_after_target:
				var line: Vector2 = simulated_target_position - pos
				if line.length_squared() < 0.0001:
					line = vel.normalized()
				line = line.normalized()
				var relative_velocity: Vector2 = vel - target_body.velocity
				var along: float = relative_velocity.dot(line)
				if along > 0.0:
					var restitution: float = 1.0 - object_bounce_loss
					var impulse: float = -(1.0 + restitution) * along * 0.5
					vel += line * impulse
				result.post_hit_velocity = vel
				target_resolved = true
				if record_trace:
					_append_trace_event(result, step, best_kind, contact_position, best_normal, incoming_velocity, vel)
					_append_trace_sample(result, pos, vel)
				continue
			if record_trace:
				_append_trace_event(result, step, best_kind, contact_position, best_normal, incoming_velocity, vel)
				_append_trace_sample(result, pos, vel)
			break
		if best_kind == "support":
			var placement: Types.SupportPlacement = best_collider as Types.SupportPlacement
			pending_support_index = best_support_index
			pending_support_normal = best_normal
			pending_support_multiplier = 1.3 if placement == null else maxf(0.1, placement.multiplier)
			pending_support_kind = "reflect" if placement == null else str(placement.response_kind)
			pending_support_boost_direction = Vector2.ZERO if placement == null else placement.boost_direction
			pending_support_boost_multiplier = 1.0 if placement == null else maxf(0.1, placement.boost_multiplier)
			pending_support_incoming_speed = incoming_velocity.length()
			pending_support_step = step + 1
			var support_cooldown_delay: int = 10 if str(placement.response_kind) == "boost" else 0
			support_cooldown[best_support_index] = step + support_cooldown_delay
			pos = to
			if record_points and (points.is_empty() or points[points.size() - 1].distance_squared_to(pos) > 1.0):
				points.append(pos)
			if record_trace:
				_append_trace_sample(result, pos, vel)
			continue
		if best_kind == "wall" or best_kind == "body" or best_kind == "obstacle":
			if best_normal.length_squared() < 0.000001:
				best_normal = -travel.normalized()
			best_normal = best_normal.normalized()
			if vel.dot(best_normal) > 0.0:
				best_normal = -best_normal
			var remaining_motion: Vector2 = travel * (1.0 - best_t)
			var slide_motion: Vector2 = remaining_motion.slide(best_normal)
			if slide_motion.length_squared() > 0.000001:
				var angle_from_normal: float = acos(clampf(absf(remaining_motion.normalized().dot(best_normal)), 0.0, 1.0))
				if angle_from_normal > wall_min_slide_angle:
					pos += slide_motion.normalized() * remaining_motion.length()
			var loss: float = object_bounce_loss if best_kind == "body" else wall_bounce_loss
			vel = vel.bounce(best_normal) * (1.0 - loss)
			result.bounces += 1
			pos += vel.normalized() * 0.5
			if record_trace:
				_append_trace_event(result, step, best_kind, contact_position, best_normal, incoming_velocity, vel)
		if pending_support_index >= 0 and step >= pending_support_step:
			var pending_incoming_velocity: Vector2 = vel
			var trace_normal: Vector2 = pending_support_normal
			if pending_support_kind == "boost":
				var boost_direction: Vector2 = pending_support_boost_direction
				if boost_direction.length_squared() < 0.000001:
					boost_direction = -pending_support_normal
				boost_direction = boost_direction.normalized()
				var boost_speed: float = maxf(simulated_launch_speed, pending_support_incoming_speed)
				vel = boost_direction * boost_speed * pending_support_boost_multiplier
				trace_normal = -boost_direction
			else:
				vel = vel.bounce(pending_support_normal) * pending_support_multiplier
			result.support_hits += 1
			result.max_speed = maxf(result.max_speed, vel.length())
			if record_trace:
				_append_trace_event(result, step + 1, "support", pos, trace_normal, pending_incoming_velocity, vel)
			pending_support_index = -1
			pending_support_step = -1
			pending_support_kind = "reflect"
		if record_points and (points.is_empty() or points[points.size() - 1].distance_squared_to(pos) > 1.0):
			points.append(pos)
		if record_trace:
			_append_trace_sample(result, pos, vel)

	result.points = points
	result.final_position = pos
	result.final_velocity = vel
	return result

func _append_trace_sample(result: Types.SimResult, position: Vector2, velocity: Vector2) -> void:
	result.trace.append(position)
	result.trace_velocities.append(velocity)

func _append_trace_event(result: Types.SimResult, step: int, kind: String, position: Vector2, normal: Vector2, incoming: Vector2, outgoing: Vector2) -> void:
	result.trace_events.append({
		"step": step,
		"kind": kind,
		"position": position,
		"normal": normal,
		"incoming": incoming,
		"outgoing": outgoing,
	})

func is_wall_between(from: Vector2, to: Vector2, include_target: bool = false) -> bool:
	if body == null:
		return false
	var space := body.get_world_2d().direct_space_state
	var hit: Dictionary = _shape_cast_hit(space, from, to, include_target)
	if hit.is_empty():
		return false
	var collider: Object = hit.get("collider")
	if collider == null:
		return false
	if not include_target and (collider == target_body or _is_descendant(collider, target_body)):
		return false
	if collider is CharacterBody2D:
		return false
	return collider is Node and collider.is_in_group("wall")

func _shape_cast_hit(space: PhysicsDirectSpaceState2D, from: Vector2, to: Vector2, include_target: bool) -> Dictionary:
	if space == null or _shape_query == null:
		return {}
	var segment: Vector2 = to - from
	if segment.length_squared() <= 0.000001:
		return {}
	var direction: Vector2 = segment.normalized()
	_update_query_exclusions(include_target)
	_shape_query.transform = Transform2D(0.0, from)
	_shape_query.motion = segment
	var fractions: PackedFloat32Array = space.cast_motion(_shape_query)
	if fractions.size() < 2 or fractions[0] >= 1.0:
		return {}

	var safe_t: float = fractions[0]
	_shape_query.transform = Transform2D(0.0, from + segment * fractions[1])
	_shape_query.motion = Vector2.ZERO
	var rest_info: Dictionary = space.get_rest_info(_shape_query)
	if rest_info.is_empty():
		return {
			"t": safe_t,
			"collider": null,
			"normal": -direction,
			"kind": "obstacle",
		}

	var collider_id: int = int(rest_info.get("collider_id", 0))
	var collider: Object = instance_from_id(collider_id) if collider_id > 0 else null
	var kind: String = "obstacle"
	if collider is CharacterBody2D:
		kind = "body"
	elif collider is Node and collider.is_in_group("wall"):
		kind = "wall"
	return {
		"t": safe_t,
		"collider": collider,
		"normal": rest_info.get("normal", -direction),
		"kind": kind,
	}

func _update_query_exclusions(include_target: bool) -> void:
	if _shape_query == null or _query_includes_target == include_target:
		return
	_query_exclusions.clear()
	if _body_rid.is_valid():
		_query_exclusions.append(_body_rid)
	if not include_target and _target_rid.is_valid():
		_query_exclusions.append(_target_rid)
	_shape_query.exclude = _query_exclusions
	_query_includes_target = include_target

func _body_radius(candidate: CharacterBody2D) -> float:
	if candidate.has_method("get_body_radius"):
		return float(candidate.call("get_body_radius"))
	return 32.0

func _segment_circle_entry(from: Vector2, to: Vector2, center: Vector2, radius: float) -> float:
	if center.x < minf(from.x, to.x) - radius or center.x > maxf(from.x, to.x) + radius:
		return -1.0
	if center.y < minf(from.y, to.y) - radius or center.y > maxf(from.y, to.y) + radius:
		return -1.0
	var d: Vector2 = to - from
	var a: float = d.dot(d)
	if a <= 0.000001:
		return -1.0
	var f: Vector2 = from - center
	var c: float = f.dot(f) - radius * radius
	if c <= 0.0:
		return 0.0
	var b: float = f.dot(d)
	if b >= 0.0:
		return -1.0
	var discriminant: float = b * b - a * c
	if discriminant < 0.0:
		return -1.0
	var root: float = sqrt(discriminant)
	var entry_t: float = (-b - root) / a
	return entry_t if entry_t <= 1.0 else -1.0

func _segment_capsule_entry(from: Vector2, to: Vector2, center: Vector2, facing: Vector2, tangent: Vector2, half_length: float, radius: float) -> float:
	var edge_a: Vector2 = center - tangent * half_length
	var edge_b: Vector2 = center + tangent * half_length
	var edge: Vector2 = edge_b - edge_a
	var edge_length_squared: float = edge.length_squared()
	var projection: float = 0.0
	if edge_length_squared > 0.000001:
		projection = clampf((from - edge_a).dot(edge) / edge_length_squared, 0.0, 1.0)
	if from.distance_squared_to(edge_a + edge * projection) <= radius * radius:
		return 0.0

	var best_t: float = _segment_intersection_t(
		from,
		to,
		edge_a + facing * radius,
		edge_b + facing * radius
	)
	for endpoint in [edge_a, edge_b]:
		var cap_t: float = _segment_circle_entry(from, to, endpoint, radius)
		if cap_t >= 0.0 and (best_t < 0.0 or cap_t < best_t):
			best_t = cap_t
	return best_t

func _segment_intersection_t(a1: Vector2, a2: Vector2, b1: Vector2, b2: Vector2) -> float:
	var r: Vector2 = a2 - a1
	var s: Vector2 = b2 - b1
	var denominator: float = r.x * s.y - r.y * s.x
	if absf(denominator) <= 0.000001:
		return -1.0
	var qp: Vector2 = b1 - a1
	var t: float = (qp.x * s.y - qp.y * s.x) / denominator
	var u: float = (qp.x * r.y - qp.y * r.x) / denominator
	if t >= 0.0 and t <= 1.0 and u >= 0.0 and u <= 1.0:
		return t
	return -1.0

func _is_descendant(node: Object, ancestor: Object) -> bool:
	if ancestor == null:
		return false
	var current: Object = node
	while current != null:
		if current == ancestor:
			return true
		if current is Node:
			current = (current as Node).get_parent()
		else:
			return false
	return false
