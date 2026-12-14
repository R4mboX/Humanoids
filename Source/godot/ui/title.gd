extends "res://ui/widgets.gd"
## Persistent title art. Only the small form below the wordmark is rebuilt.

var night: TextureRect
var twilight: TextureRect
var dusk: Tween
var dark := false
var sound := false
var volume: Button
var status: Button
var dot: ColorRect
var form := VBoxContainer.new()
var fields := {}
var buttons := []
var heading: Label
var logo := TextureRect.new()
var error: Label
var stack := VBoxContainer.new()
var submit: Callable
var back: Callable
var first: Control
var busy := false
signal sound_changed(enabled: bool)


func _cover(texture: Texture2D) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = texture
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rect)
	return rect


func _fade(a: Vector2, b: Vector2, colors: PackedColorArray) -> void:
	var gradient := GradientTexture2D.new()
	gradient.gradient = Gradient.new()
	if colors.size() == 3:
		gradient.gradient.offsets = PackedFloat32Array([0.0, 0.48, 1.0])
	gradient.gradient.colors = colors
	gradient.width = 512
	gradient.height = 256
	gradient.fill_from = a
	gradient.fill_to = b
	_cover(gradient).stretch_mode = TextureRect.STRETCH_SCALE


func _ready() -> void:
	super()
	_cover(preload("res://ui/art/light.webp"))
	twilight = _cover(preload("res://ui/art/dusk.webp"))
	twilight.modulate.a = 0
	night = _cover(preload("res://ui/art/night.webp"))
	night.modulate.a = 0
	_fade(Vector2.ZERO, Vector2(0.69, 0), [Color("101027d1"), Color("18163484"), Color("19193500")])
	_fade(Vector2.DOWN, Vector2(0, 0.74), [Color("101326ae"), Color("10132600")])
	var bar := HBoxContainer.new()
	add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	bar.offset_left = 55
	bar.offset_right = -55
	bar.offset_top = 30
	bar.add_theme_constant_override("separation", 10)
	status = _button("     Verbinde …", false)
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.focus_mode = Control.FOCUS_NONE
	bar.add_child(status)
	dot = ColorRect.new()
	dot.size = Vector2(9, 9)
	dot.position = Vector2(16, 15)
	status.add_child(dot)
	server("Verbinde …")
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	var theme_button := _button("Nachtansicht", false)
	bar.add_child(theme_button)
	theme_button.pressed.connect(func():
		dark = not dark
		theme_button.text = "Tagansicht" if dark else "Nachtansicht"
		if dusk:
			dusk.kill()
		dusk = create_tween().set_trans(Tween.TRANS_SINE)
		var duration := 0.94 if Prefs.values.motion else 0.0
		if dark:
			dusk.tween_property(twilight, "modulate:a", 1.0, duration)
			dusk.tween_property(night, "modulate:a", 1.0, duration)
		else:
			dusk.tween_property(night, "modulate:a", 0.0, duration)
			dusk.tween_property(twilight, "modulate:a", 0.0, duration))
	volume = _button("Ton an", false)
	bar.add_child(volume)
	volume.pressed.connect(func():
		sound = not sound
		volume.text = "Ton aus" if sound else "Ton an"
		sound_changed.emit(sound))
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	center.offset_left = 67
	center.offset_right = 487
	center.offset_top = 76
	center.offset_bottom = -63
	center.add_child(stack)
	stack.custom_minimum_size.x = 420
	stack.add_theme_constant_override("separation", 22)
	stack.add_child(logo)
	logo.texture = preload("res://ui/art/title.svg")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size.y = 100
	stack.add_child(form)
	form.add_theme_constant_override("separation", 11)
	var version := _text("Humanoids   /   " + Contract.version + "   ·   Alpha", 16, PALE, bold)
	add_child(version)
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	version.position += Vector2(56, -28)
	begin_form("Verbinde …")


func server(value: String, color := SUN) -> void:
	status.text = "     " + value
	dot.color = color


func begin_form(caption: String) -> void:
	for child in form.get_children():
		form.remove_child(child)
		child.queue_free()
	fields.clear()
	buttons.clear()
	first = null
	back = Callable()
	submit = Callable()
	busy = false
	logo.custom_minimum_size.y = 100
	heading = _text(caption, 28, Color("fff8e9"), title)
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	form.add_child(heading)


func note(value: String, color := PALE, font_size := 16) -> Label:
	var label := _text(value, font_size, color, body)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(label)
	return label


func field(key: String, placeholder: String, secret := true, initial := "") -> void:
	var edit := LineEdit.new()
	edit.placeholder_text = placeholder
	edit.secret = secret
	edit.max_length = 256 if secret else 48
	edit.text = initial
	edit.custom_minimum_size.y = 48
	edit.add_theme_font_override("font", body)
	edit.add_theme_font_size_override("font_size", 17)
	edit.add_theme_color_override("font_placeholder_color", Color("d3cfe1"))
	edit.add_theme_stylebox_override("normal", _style(GLASS, Color("ffffff55"), 1))
	edit.add_theme_stylebox_override("focus", _style(Color.TRANSPARENT, SUN, 2))
	form.add_child(edit)
	fields[key] = edit
	if not first or initial.is_empty() and first is LineEdit and not first.text.is_empty():
		first = edit
	edit.text_submitted.connect(func(_value: String):
		var order := fields.keys()
		var index := order.find(key) + 1
		if busy:
			return
		if index < order.size():
			fields[order[index]].grab_focus()
		elif submit.is_valid():
			submit.call())


func action(value: String, callback: Callable, primary := false, row: Container = null) -> Button:
	var btn := _button(value, primary)
	btn.pressed.connect(func():
		if not busy:
			callback.call())
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	(row if row else form).add_child(btn)
	buttons.append(btn)
	if primary:
		submit = callback
		if not first:
			first = btn
	return btn


func pair() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	form.add_child(row)
	return row


func finish(message := "") -> void:
	error = note(message, Color("ffdfa0"))
	error.visible = not message.is_empty()
	if first:
		first.grab_focus.call_deferred()
	_fit.call_deferred()


func _fit() -> void:
	if form.get_combined_minimum_size().y > 449:
		logo.custom_minimum_size.y = 56


func lock(value: bool) -> void:
	busy = value
	for control in buttons:
		control.disabled = value
	for edit in fields.values():
		edit.editable = not value


func failure(message: String) -> void:
	lock(false)
	error.text = message
	error.show()
	_fit.call_deferred()
	if fields.has("password"):
		fields.password.clear()
		fields.password.grab_focus()


func _input(event: InputEvent) -> void:
	if visible and not busy and not Prefs.modal and event.is_action_pressed("ui_cancel") and back.is_valid():
		get_viewport().set_input_as_handled()
		back.call()
