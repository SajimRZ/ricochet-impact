class_name RunState
extends RefCounted

signal changed

var unlocked_cores: Array[String] = []
var level: int = 1
var gold: int = 0
var stat_bonuses: Dictionary = {}

func _init() -> void:
	reset()

func is_unlocked(id: String) -> bool:
	return unlocked_cores.has(id)

func unlock(id: String) -> void:
	if id.is_empty() or unlocked_cores.has(id):
		return
	if CoreRegistry.get_def(id).is_empty():
		return
	unlocked_cores.append(id)
	changed.emit()

func reset() -> void:
	unlocked_cores = CoreRegistry.get_default_unlocked()
	level = 1
	gold = 0
	stat_bonuses = {}
	changed.emit()
