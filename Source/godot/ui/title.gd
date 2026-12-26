extends "res://ui/widgets.gd"
## Persistent title art. Only the small form below the wordmark is rebuilt.
const Servers = preload("res://net/servers.gd")

var coast: SubViewport
var background: TextureRect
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


func _background() -> void:
	if visible and not coast:
		coast = preload("res://ui/coast.gd").new()
		add_child(coast)
		background.texture = coast.get_texture()
	elif not visible and coast:
		background.texture = null
		coast.queue_free()
		coast = null


func set_sound(enabled: bool) -> void:
	sound = enabled
	volume.icon = _symbol(2 if sound else 6)
	volume.tooltip_text = tr("title.mute") if sound else tr("title.enable")
	volume.accessibility_name = volume.tooltip_text


func _ready() -> void:
	super()
	background = _cover(null)
	visibility_changed.connect(_background)
	_background()
	_fade(Vector2.ZERO, Vector2(0.69, 0), [Color("101027d1"), Color("18163484"), Color("19193500")])
	_fade(Vector2.DOWN, Vector2(0, 0.74), [Color("101326ae"), Color("10132600")])
	var bar := HBoxContainer.new()
	add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	bar.offset_left = 55
	bar.offset_right = -55
	bar.offset_top = 30
	bar.add_theme_constant_override("separation", 10)
	status = _button("     "+tr("title.connecting"), false)
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.focus_mode = Control.FOCUS_NONE
	bar.add_child(status)
	dot = ColorRect.new()
	dot.size = Vector2(9, 9)
	dot.position = Vector2(16, 15)
	status.add_child(dot)
	server(tr("title.connecting"))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	volume = _button("", false)
	volume.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bar.add_child(volume)
	set_sound(false)
	volume.pressed.connect(func(): sound_changed.emit(not sound))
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
	var version := _text(tr("title.version").format({"version":Contract.version}), 16, PALE, bold)
	add_child(version)
	Lang.changed.connect(func():
		version.text = tr("title.version").format({"version":Contract.version})
		set_sound(sound))
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	version.position += Vector2(56, -28)
	begin_form(tr("title.connecting"))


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
		first.grab_focus()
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


func server_list(servers: Servers) -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 68 if servers.entries.size()==1 else 148
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	form.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation",6)
	scroll.add_child(list)
	var group := ButtonGroup.new()
	for url: String in servers.entries:
		var official := url==Servers.OFFICIAL
		var row := _button("",false)
		row.toggle_mode = true
		row.button_group = group
		row.custom_minimum_size.y = 68
		row.add_theme_stylebox_override("pressed",_style(Color("42364a"),SUN,2))
		row.add_theme_stylebox_override("hover_pressed",_style(Color("564252"),SUN,2))
		var address := url.trim_prefix("https://")
		row.accessibility_name = address
		row.tooltip_text = address
		var name_label := _text("Humanoids" if official else address,19,Color("fff7ec"),bold)
		var detail := _text(address if official else tr("title.custom"),14,PALE,body)
		for label in [name_label,detail]:
			label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row.add_child(label)
			label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
			label.offset_left = 20
			label.offset_right = -50
			label.offset_top = 9 if label==name_label else 37
		var mark := TextureRect.new()
		mark.texture = _symbol(4)
		mark.modulate = SUN
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(mark)
		mark.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		mark.position.x -= 20
		mark.visible = servers.selected==url
		row.button_pressed = mark.visible
		row.toggled.connect(func(on: bool):
			mark.visible = on
			if on:
				servers.choose(url))
		list.add_child(row)
		buttons.append(row)
		if mark.visible:
			scroll.ensure_control_visible.call_deferred(row)
