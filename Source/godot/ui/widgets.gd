extends CanvasLayer

const Manrope = preload("res://ui/art/manrope.ttf")
const Space = preload("res://ui/art/space-grotesk.ttf")
const SUN := Color("ffda78")
const PALE := Color("e6e3f6")
const INK := Color("252135")
const GLASS := Color("12132cde")
var body: FontVariation
var bold: FontVariation
var title: FontVariation

func _font(base: Font, weight: int) -> FontVariation:
	var font := FontVariation.new()
	font.base_font = base
	font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"):weight}
	return font


func _style(bg: Color, edge := Color.TRANSPARENT, border := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.set_corner_radius_all(12)
	style.set_border_width_all(border)
	style.border_color = edge
	style.content_margin_left = 16
	style.content_margin_right = 16
	return style


func _text(value: String, size: int, color: Color, font: Font) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color("171126da"))
	label.add_theme_constant_override("shadow_offset_y", 2)
	label.add_theme_constant_override("shadow_outline_size", 2)
	return label


func _button(value: String, primary: bool) -> Button:
	var btn := Button.new()
	btn.text = value
	btn.custom_minimum_size.y = 51 if primary else 40
	btn.add_theme_font_override("font", bold)
	btn.add_theme_font_size_override("font_size", 18 if primary else 16)
	var bg := SUN if primary else GLASS
	btn.add_theme_color_override("font_focus_color", INK if primary else Color("fffaf0"))
	var normal := _style(bg, Color("ffffff30"), 1)
	if primary:
		normal.shadow_color = Color("a85e38")
		normal.shadow_offset = Vector2(0, 4)
		normal.shadow_size = 1
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var box := normal
		if state == "hover":
			box = _style(bg.lightened(0.17), Color("ffffffe0"), 1)
		elif state == "pressed":
			box = _style(bg.darkened(0.12))
		btn.add_theme_stylebox_override(state, box)
		var key: String = "font_color" if state == "normal" else "font_" + state + "_color"
		btn.add_theme_color_override(key, INK if primary else Color("fffaf0"))
	var focus := _style(Color.TRANSPARENT, Color("fff7db"), 2)
	focus.set_expand_margin_all(3)
	btn.add_theme_stylebox_override("focus", focus)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return btn


func _ready() -> void:
	body = _font(Manrope, 580)
	bold = _font(Manrope, 800)
	title = _font(Space, 700)


func _symbol(index: int) -> AtlasTexture:
	var icon := AtlasTexture.new()
	icon.atlas = preload("res://ui/art/options.svg")
	icon.region = Rect2(index*24,0,24,24)
	return icon
