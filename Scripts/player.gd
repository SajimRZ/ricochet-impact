extends Node2D

signal body_changed(previous_body: CharacterBody2D, current_body: CharacterBody2D)

@export var player_label: String = "Player"

@onready var body: CharacterBody2D = $Body

func get_body() -> CharacterBody2D:
	if not is_instance_valid(body):
		body = get_node_or_null("Body") as CharacterBody2D
	return body

func assign_body(new_body: CharacterBody2D) -> void:
	if new_body == null or new_body == body:
		return
	var previous_body: CharacterBody2D = body
	if is_instance_valid(previous_body):
		previous_body.call("set_turn_active", false)
	body = new_body
	new_body.add_to_group("body")
	if new_body.get_parent() == null:
		add_child(new_body)
	else:
		new_body.reparent(self, true)
	body_changed.emit(previous_body, new_body)

func is_turn_active() -> bool:
	var current_body: CharacterBody2D = get_body()
	return current_body != null and bool(current_body.get("turn_active"))

func can_end_turn() -> bool:
	var current_body: CharacterBody2D = get_body()
	return current_body != null and bool(current_body.call("can_end_turn"))
