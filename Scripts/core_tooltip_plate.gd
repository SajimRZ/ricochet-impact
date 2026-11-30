extends SlantedFrame
class_name CoreTooltipPlate

func _corner_cut(s: Vector2) -> float:
	var shift := tan(deg_to_rad(UITheme.GLOBAL_ANGLE_DEG)) * s.y
	return minf(shift, s.x * 0.5)
