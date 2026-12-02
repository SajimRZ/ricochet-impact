extends Node

const PLAYER_SCENE: String = "res://Scenes/player.tscn"
const BODY_SCENE: String = "res://Scenes/body.tscn"
const ROOM_SCENE: String = "res://Scenes/room.tscn"

var player: Node2D = null
var run: RunState = RunState.new()
var debug_show_all_cores: bool = false
var _transitioning: bool = false
var _player_loadout: Dictionary = {}

func get_player() -> Node2D:
	if not is_instance_valid(player):
		var packed := load(PLAYER_SCENE) as PackedScene
		player = packed.instantiate() as Node2D
		add_child(player)
	return player

func get_player_body() -> CharacterBody2D:
	var instance := get_player()
	if instance.has_method("get_body"):
		return instance.call("get_body") as CharacterBody2D
	return null

func capture_player_loadout() -> void:
	var body := get_player_body()
	if body == null:
		return
	_player_loadout = {
		"Rslot1": body.get("Rslot1"),
		"Rslot2": body.get("Rslot2"),
		"Lslot1": body.get("Lslot1"),
		"Lslot2": body.get("Lslot2"),
		"lslot1_core": str(body.get("lslot1_core")),
		"lslot2_core": str(body.get("lslot2_core")),
	}

func ensure_player_body() -> CharacterBody2D:
	var instance := get_player()
	var body := instance.call("get_body") as CharacterBody2D
	if is_instance_valid(body):
		return body
	var packed := load(BODY_SCENE) as PackedScene
	if packed == null:
		return null
	body = packed.instantiate() as CharacterBody2D
	if body == null:
		return null
	body.set("Rslot1", _player_loadout.get("Rslot1", null))
	body.set("Rslot2", _player_loadout.get("Rslot2", null))
	body.set("Lslot1", _player_loadout.get("Lslot1", null))
	body.set("Lslot2", _player_loadout.get("Lslot2", null))
	body.set("lslot1_core", str(_player_loadout.get("lslot1_core", "")))
	body.set("lslot2_core", str(_player_loadout.get("lslot2_core", "")))
	instance.call("assign_body", body)
	return body

func start_new_run() -> void:
	run.reset()
	reset_player()


func debug_unlock_core(core_id: String) -> void:
	run.unlock(core_id)


func reset_player() -> void:
	capture_player_loadout()
	var instance := get_player()
	var current_body := instance.call("get_body") as CharacterBody2D
	if is_instance_valid(current_body):
		current_body.call("set_turn_active", false)
		current_body.remove_from_group("body")
		var parent := current_body.get_parent()
		if parent != null:
			parent.remove_child(current_body)
		current_body.queue_free()
	instance.set("body", null)
	ensure_player_body()

func mount_player(target: Node, local_position: Vector2) -> void:
	ensure_player_body()
	var instance := get_player()
	if instance.get_parent() != self:
		instance.reparent(self, false)
	if target != null and is_instance_valid(target):
		instance.reparent(target, false)
	instance.position = local_position

func unmount_player() -> void:
	if is_instance_valid(player) and player.get_parent() != self:
		player.reparent(self, false)
		player.position = Vector2.ZERO

func go_to_room() -> void:
	if _transitioning:
		return
	_transitioning = true
	capture_player_loadout()
	unmount_player()
	get_tree().change_scene_to_file(ROOM_SCENE)
	await get_tree().process_frame
	_transitioning = false
