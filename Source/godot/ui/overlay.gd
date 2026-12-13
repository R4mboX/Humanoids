extends CanvasLayer

var clock = preload("res://ui/star_clock.gd").new()
var hint: Label
var air: Label


func _label(text: String, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Color("fff7db"))
	label.add_theme_color_override("font_shadow_color", Color("192b35b0"))
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.add_theme_constant_override("shadow_outline_size", 2)
	add_child(label)
	return label


func _ready() -> void:
	add_child(clock)
	var version := _label("R4Craft   /   " + Contract.version, 18)
	version.position = Vector2(26, 20)
	air = _label("", 19)
	air.position = Vector2(26, 52)
	air.hide()
	var cursor := _label("+", 24)
	cursor.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	hint = _label("Klicken zum Umsehen   ·   WASD zum Gehen   ·   Leertaste zum Springen   ·   Esc für den Mauszeiger", 18)
	hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hint.position.y -= 36


func hide_hint() -> void:
	hint.hide()


func show_air(value: float) -> void:
	air.visible = value < 100
	if air.visible:
		air.text = "Luft   %d %%" % ceili(value)
		air.add_theme_color_override("font_color", Color("ff996b") if value < 20 else Color("daffff"))
