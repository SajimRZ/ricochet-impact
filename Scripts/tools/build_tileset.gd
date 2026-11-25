extends SceneTree

func _initialize() -> void:
	var tile_set := TileSet.new()
	tile_set.tile_size = Vector2i(128, 128)
	tile_set.add_physics_layer(0)
	tile_set.set_physics_layer_collision_layer(0, 1)
	tile_set.set_physics_layer_collision_mask(0, 1)

	var source := TileSetAtlasSource.new()
	source.texture = load("res://Assets/Tiles/tile.png")
	source.texture_region_size = Vector2i(128, 128)
	source.create_tile(Vector2i(0, 0))
	var data := source.get_tile_data(Vector2i(0, 0), 0)
	var half := Vector2(64.0, 64.0)
	var square := PackedVector2Array([
		Vector2(-half.x, -half.y),
		Vector2(half.x, -half.y),
		Vector2(half.x, half.y),
		Vector2(-half.x, half.y),
	])
	data.set_collision_polygon_points(0, 0, square)
	tile_set.add_source(source, 0)

	var error := ResourceSaver.save(tile_set, "res://Assets/Tiles/floor_tileset.tres")
	if error != OK:
		push_error("Could not save floor tileset: %d" % error)
	quit()
