extends Panel
class_name LoadoutSlot

signal item_dropped(slot: LoadoutSlot, scene: PackedScene, source: LoadoutSlot)
signal item_cleared(slot: LoadoutSlot, scene: PackedScene)

const FRAME_OFFSET_REFERENCE_SIZE := Vector2(78.0, 78.0)

class TransformedPreview:
	extends Control

	var texture: Texture2D
	var preview_transform: Transform2D = Transform2D.IDENTITY

	func configure(value_texture: Texture2D, value_transform: Transform2D) -> void:
		texture = value_texture
		preview_transform = value_transform
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		queue_redraw()

	func _draw() -> void:
		if texture == null:
			return
		draw_set_transform_matrix(preview_transform)
		draw_texture(texture, Vector2.ZERO)

@export var slot_kind: String = "catalog"
@export var side: String = "right"
@export var slot_index: int = 0
@export var item_scene: PackedScene
@export var item_texture: Texture2D

@onready var icon: TextureRect = $ItemIcon

var _drag_payload: Dictionary = {}

func _ready() -> void:
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	refresh()

func refresh() -> void:
	if icon == null:
		return
	var transformed := get_node_or_null("ItemIcon/TransformedPreview") as TransformedPreview
	if transformed != null:
		transformed.visible = false
	icon.z_index = 0
	icon.texture = item_texture
	icon.visible = item_texture != null
	if item_scene == null or item_texture == null:
		return
	var probe := item_scene.instantiate()
	if probe == null:
		return
	var preview_transform: Variant = null
	var frame_offset := Vector2.ZERO
	if probe.has_method("get_preview_transform"):
		preview_transform = probe.call("get_preview_transform")
	if probe.has_method("get_frame_offset"):
		var offset: Variant = probe.call("get_frame_offset")
		if offset is Vector2:
			frame_offset = offset
	probe.free()
	if preview_transform is Transform2D:
		var texture_size := item_texture.get_size()
		if texture_size.x <= 0.0 or texture_size.y <= 0.0:
			return
		var fit_scale := minf(icon.size.x / texture_size.x, icon.size.y / texture_size.y)
		var centered := Transform2D(0.0, (icon.size - texture_size * fit_scale) * 0.5).scaled(Vector2(fit_scale, fit_scale))
		var final_transform := centered * (preview_transform as Transform2D)
		final_transform.origin += frame_offset * (icon.size / FRAME_OFFSET_REFERENCE_SIZE)
		if transformed == null:
			transformed = TransformedPreview.new()
			transformed.name = "TransformedPreview"
			transformed.set_anchors_preset(Control.PRESET_FULL_RECT)
			transformed.z_index = 10
			transformed.z_as_relative = false
			icon.add_child(transformed)
		transformed.configure(item_texture, final_transform)
		transformed.visible = true
		icon.z_index = 10
		icon.texture = null

func get_core_id() -> String:
	var core_id := CoreRegistry.get_id_for_scene(item_scene)
	if not core_id.is_empty():
		return core_id
	return get_support_core_id()

func is_core_unlocked() -> bool:
	var core_id := get_core_id()
	if core_id.is_empty():
		return true
	return Game.debug_show_all_cores or Game.run.is_unlocked(core_id)

func refresh_lock_state() -> void:
	if slot_kind != "catalog":
		return
	visible = item_scene != null and is_core_unlocked()

func get_support_core_id() -> String:
	if item_scene == null:
		return ""
	var probe := item_scene.instantiate()
	if probe == null:
		return ""
	var core_id := ""
	if probe.has_method("get_support_core_id"):
		core_id = str(probe.call("get_support_core_id"))
	probe.free()
	return core_id

func get_item_name() -> String:
	if item_scene == null:
		return ""
	var probe := item_scene.instantiate()
	if probe == null:
		return ""
	var value := ""
	if probe.has_method("get_item_name"):
		value = str(probe.call("get_item_name"))
	probe.free()
	return value

func get_item_description() -> String:
	if item_scene == null:
		return ""
	var probe := item_scene.instantiate()
	if probe == null:
		return ""
	var value := ""
	if probe.has_method("get_item_description"):
		value = str(probe.call("get_item_description"))
	probe.free()
	return value

func set_item(scene: PackedScene, texture: Texture2D) -> void:
	item_scene = scene
	item_texture = texture
	refresh()

func clear_item() -> void:
	item_scene = null
	item_texture = null
	refresh()

func _create_drag_preview(scene: PackedScene, texture: Texture2D) -> Control:
	var root := Control.new()
	root.name = "DragPreview"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.z_index = 100
	root.z_as_relative = false

	var preview_texture := texture
	var preview_transform: Variant = null
	var preview_offset := Vector2.ZERO
	if scene != null:
		var probe := scene.instantiate()
		if probe != null:
			if probe.has_method("get_preview_texture"):
				preview_texture = probe.call("get_preview_texture") as Texture2D
			if probe.has_method("get_preview_offset"):
				var offset: Variant = probe.call("get_preview_offset")
				if offset is Vector2:
					preview_offset = offset
			if probe.has_method("get_preview_transform"):
				preview_transform = probe.call("get_preview_transform")
			probe.free()

	var preview_size := Vector2(64, 64)
	if preview_texture != null:
		preview_size = preview_texture.get_size()

	var image: Control
	if preview_transform is Transform2D and preview_texture != null:
		var transformed := TransformedPreview.new()
		transformed.name = "PreviewImage"
		transformed.position = preview_offset
		transformed.configure(preview_texture, preview_transform as Transform2D)
		image = transformed
	else:
		var rect := TextureRect.new()
		rect.name = "PreviewImage"
		rect.texture = preview_texture
		rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.custom_minimum_size = preview_size
		rect.size = preview_size
		rect.position = preview_offset
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		image = rect

	image.z_index = 100
	image.z_as_relative = false
	root.custom_minimum_size = preview_size
	root.size = preview_size
	root.add_child(image)
	return root

func _get_drag_data(_at_position: Vector2) -> Variant:
	if item_scene == null:
		return null
	if not is_core_unlocked():
		return null
	set_drag_preview(_create_drag_preview(item_scene, item_texture))
	_drag_payload = {"side": side, "scene": item_scene, "texture": item_texture, "source": self}
	return _drag_payload

func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	if slot_kind != "equip":
		return false
	if typeof(data) != TYPE_DICTIONARY:
		return false
	var payload := data as Dictionary
	if payload.get("side", "") != side:
		return false
	var scene := payload.get("scene") as PackedScene
	if scene == null or not _is_scene_unlocked(scene):
		return false
	return not _scene_equipped_elsewhere(scene, payload.get("source") as LoadoutSlot)

func _drop_data(_at_position: Vector2, data: Variant) -> void:
	if not _can_drop_data(_at_position, data):
		return
	var payload := data as Dictionary
	var scene := payload.get("scene") as PackedScene
	var texture := payload.get("texture") as Texture2D
	var source := payload.get("source") as LoadoutSlot
	item_dropped.emit(self, scene, source)
	if source != null and source != self and source.slot_kind == "equip":
		var scene_removed := source.item_scene
		source.clear_item()
		item_cleared.emit(source, scene_removed)
	set_item(scene, texture)

func _notification(what: int) -> void:
	if what != NOTIFICATION_DRAG_END:
		return
	if is_drag_successful():
		_drag_payload.clear()
		return
	var source := _drag_payload.get("source") as LoadoutSlot
	if source == self and slot_kind == "equip" and item_scene != null:
		var scene_removed := item_scene
		clear_item()
		item_cleared.emit(self, scene_removed)
	_drag_payload.clear()

func _is_scene_unlocked(scene: PackedScene) -> bool:
	var core_id := CoreRegistry.get_id_for_scene(scene)
	if core_id.is_empty():
		return true
	return Game.debug_show_all_cores or Game.run.is_unlocked(core_id)

func _scene_equipped_elsewhere(scene: PackedScene, source: LoadoutSlot) -> bool:
	var current_scene := get_tree().current_scene
	if current_scene == null:
		return false
	for child in current_scene.find_children("*", "LoadoutSlot", true, false):
		var other := child as LoadoutSlot
		if other == null or other.slot_kind != "equip" or other == self:
			continue
		if source != null and source != self and other == source:
			continue
		if other.item_scene == scene:
			return true
	return false
