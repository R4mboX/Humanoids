extends "res://ui/widgets.gd"

var game
var writing := false
var field := LineEdit.new()
var log_area := ScrollContainer.new()
var history := VBoxContainer.new()
var panel := PanelContainer.new()
var live := VBoxContainer.new()
var serial := 0
var counter: Label


func _ready() -> void:
	super()
	layer = 9
	game = get_parent()
	Lang.changed.connect(_translate_history)
	var margin := _style(Color("171a32f5"),Color("626486"),2)
	margin.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel",margin)
	panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	panel.offset_left = 24
	panel.offset_right = 633
	panel.offset_top = -531
	panel.offset_bottom = -128
	add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation",10)
	panel.add_child(stack)
	stack.add_child(_text("chat.world",23,SUN,title))
	log_area.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	log_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	history.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	history.add_theme_constant_override("separation",7)
	log_area.add_child(history)
	stack.add_child(log_area)
	field.add_theme_font_override("font",body)
	field.add_theme_font_size_override("font_size",18)
	field.add_theme_stylebox_override("normal",_style(Color("333851")))
	field.add_theme_stylebox_override("focus",_style(Color.TRANSPARENT,SUN,2))
	field.custom_minimum_size.y = 48
	field.max_length = int(Contract.wire.limits.text_chars)
	field.placeholder_text = "chat.placeholder"
	field.text_changed.connect(_count)
	stack.add_child(field)
	counter = _text("",15,PALE,bold)
	stack.add_child(counter)
	panel.hide()
	live.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	live.offset_left = 24
	live.offset_right = 550
	live.offset_top = -417
	live.offset_bottom = -177
	live.alignment = BoxContainer.ALIGNMENT_END
	live.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(live)


func _count(text: String) -> void:
	var length := text.to_utf16_buffer().size()/2
	counter.text = tr("chat.counter").format({"length":int(length),"limit":int(field.max_length)})
	counter.modulate = Color("ff8979") if length>field.max_length else Color.WHITE


func _translate_history() -> void:
	for parent in [live,history]:
		for row in parent.get_children():
			if row.has_meta("packet"):
				row.text = _content(row.get_meta("packet"))
	_count(field.text)


func _content(m: Dictionary) -> String:
	if not m.system:
		return "%s    %s" % [m.from,m.text]
	var sender: String = tr(m.sender_id) if m.get("sender_id") in ["server.world","server.staff","server.sender"] else m.from
	return "%s    %s" % [sender,Lang.server(m,"text")]


func _line(m: Dictionary) -> Label:
	var color := SUN if m.system else Color("fff7e2")
	var row := _text(_content(m),17,color,bold if m.system else body)
	if m.system:
		row.set_meta("packet",m)
	row.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return row


func _pop(parent: Control) -> void:
	var child := parent.get_child(0)
	parent.remove_child(child)
	child.queue_free()


func receive(m: Dictionary) -> void:
	var bar := log_area.get_v_scroll_bar()
	var at_end := bar.value+bar.page>=bar.max_value-5
	if history.get_child_count()>=60:
		_pop(history)
	history.add_child(_line(m))
	if at_end and writing:
		_bottom.call_deferred()
	if live.get_child_count()>=3:
		_pop(live)
	var notice := _line(m)
	notice.max_lines_visible = 3
	notice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var box := _style(Color("171a32d9"))
	box.content_margin_top = 6
	box.content_margin_bottom = 6
	notice.add_theme_stylebox_override("normal",box)
	notice.set_meta("expires",Time.get_ticks_msec()+8000)
	live.add_child(notice)


func _bottom() -> void:
	await get_tree().process_frame
	if is_inside_tree():
		log_area.scroll_vertical = ceili(log_area.get_v_scroll_bar().max_value)


func _process(_delta: float) -> void:
	while live.get_child_count() and live.get_child(0).get_meta("expires")<=Time.get_ticks_msec():
		_pop(live)
	live.visible = not writing and game.playing and not game.bag.opened and not game.atlas.visible and not game.dialog.visible


func start() -> void:
	writing = true
	game.aim.cancel()
	game._controls(Time.get_ticks_usec()/1000.0)
	_count("")
	panel.show()
	field.grab_focus()
	_bottom.call_deferred()


func end(send: bool, _restore := true) -> void:
	var text := field.text.strip_edges()
	if send and text.to_utf16_buffer().size()>2*field.max_length:
		return
	writing = false
	field.release_focus()
	field.clear()
	panel.hide()
	if send and not text.is_empty():
		serial+=1
		game.connection.send({"t":"chat","uid":game.action_prefix+"-c"+str(serial),"text":text})


func clear() -> void:
	if writing:
		end(false,false)
	for list in [history,live]:
		while list.get_child_count():
			_pop(list)


func _input(event: InputEvent) -> void:
	if not writing or not event is InputEventKey or not event.pressed:
		return
	var key: int = event.physical_keycode
	if key==KEY_TAB and (event.alt_pressed or event.ctrl_pressed or event.meta_pressed or event.shift_pressed):
		return
	if key in [KEY_ENTER,KEY_KP_ENTER,KEY_ESCAPE,KEY_TAB]:
		get_viewport().set_input_as_handled()
		if not event.echo:
			end(key in [KEY_ENTER,KEY_KP_ENTER])
