class_name CoreRegistry
extends RefCounted

const CORES: Dictionary = {
	"kogetsu": {
		"display_name": "Kogetsu",
		"scene_path": "res://Scenes/kogetsu.tscn",
		"side": "R",
		"unlocked_by_default": true,
		"difficulty_cost": 0,
		"min_level": 1,
		"icon_color": Color("#FF2D55"),
	},
	"shield": {
		"display_name": "Shield",
		"scene_path": "res://Scenes/shield.tscn",
		"side": "R",
		"unlocked_by_default": false,
		"difficulty_cost": 10,
		"min_level": 1,
		"icon_color": Color("#2FE6D6"),
	},
	"scorpion": {
		"display_name": "Scorpion",
		"scene_path": "res://Scenes/scorpion.tscn",
		"side": "R",
		"unlocked_by_default": false,
		"difficulty_cost": 15,
		"min_level": 1,
		"icon_color": Color("#FFB347"),
	},
	"grasshopper": {
		"display_name": "Grasshopper",
		"scene_path": "res://Scenes/grasshopper.tscn",
		"side": "L",
		"unlocked_by_default": false,
		"difficulty_cost": 8,
		"min_level": 1,
		"icon_color": Color("#2FE6D6"),
	},
	"thrustpad": {
		"display_name": "Thrustpad",
		"scene_path": "res://Scenes/thrustpad.tscn",
		"side": "L",
		"unlocked_by_default": false,
		"difficulty_cost": 8,
		"min_level": 1,
		"icon_color": Color("#FFB347"),
	},
}

static func get_all() -> Array:
	var result: Array = []
	for key in CORES.keys():
		result.append(get_def(str(key)))
	return result

static func get_def(id: String) -> Dictionary:
	if not CORES.has(id):
		return {}
	var entry: Dictionary = (CORES[id] as Dictionary).duplicate()
	entry["id"] = id
	return entry

static func get_scene(id: String) -> PackedScene:
	var def := get_def(id)
	if def.is_empty():
		return null
	var path := str(def.get("scene_path", ""))
	if path.is_empty():
		return null
	return load(path) as PackedScene

static func get_default_unlocked() -> Array[String]:
	var result: Array[String] = []
	for key in CORES.keys():
		var id := str(key)
		var def: Dictionary = CORES[key] as Dictionary
		if bool(def.get("unlocked_by_default", false)):
			result.append(id)
	return result

static func get_id_for_scene(scene: PackedScene) -> String:
	if scene == null:
		return ""
	return get_id_for_scene_path(scene.resource_path)

static func get_id_for_scene_path(path: String) -> String:
	if path.is_empty():
		return ""
	for key in CORES.keys():
		var def: Dictionary = CORES[key] as Dictionary
		if str(def.get("scene_path", "")) == path:
			return str(key)
	return ""
