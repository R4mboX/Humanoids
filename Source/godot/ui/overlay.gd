extends CanvasLayer

var clock = preload("res://ui/star_clock.gd").new()
var hint: Label
var meters = preload("res://ui/meters.gd").new()


func _label(text: String, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Color("fff7db"))
	label.add_theme_color_override("font_shadow_color", Color("192b35b0"))
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.add_theme_constant_override("shadow_outline_size", 2)
	label.add_theme_color_override("font_outline_color", Color("15132fc7"))
	label.add_theme_constant_override("outline_size", 4)
	add_child(label)
	return label


func _ready() -> void:
	add_child(clock)
	add_child(meters)
	var cursor := _label("+", 24)
	cursor.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	hint = _label("", 18)
	Prefs.changed.connect(_controls)
	Lang.changed.connect(_controls)
	_controls()
	var ink := StyleBoxFlat.new()
	ink.bg_color = Color("18182bd6")
	ink.set_corner_radius_all(14)
	ink.set_content_margin_all(6)
	ink.content_margin_left = 15
	ink.content_margin_right = 15
	hint.add_theme_stylebox_override("normal",ink)
	hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hint.position.y -= 36


func _controls() -> void:
	hint.text = tr("overlay.controls").format({"move":"/".join(["forward","left","back","right"].map(Prefs.label)),"jump":Prefs.label("jump")})


func hide_hint() -> void:
	hint.hide()
