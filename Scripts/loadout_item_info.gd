extends SlantedFrame

@onready var name_label: Label = $NameLabel
@onready var description_label: Label = $DescriptionLabel

func set_item_info(info_name: String, description: String, side: String = "right") -> void:
	name_label.text = info_name
	description_label.text = description
	var accent := UITheme.CYAN if side == "right" else UITheme.AMBER
	accent_color = accent
	fill_color = UITheme.BG_MID
	outline_color = UITheme.WHITE
	set_base_color(UITheme.BG_MID)
