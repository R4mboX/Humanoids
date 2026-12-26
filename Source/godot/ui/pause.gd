extends "res://ui/widgets.gd"
## Multiplayer continues behind the menu. The server alone can replace a character.

signal quit_requested
signal manage(operation: String, data: Dictionary)
var server := ""
var game
var stack := VBoxContainer.new()
var mode := ""
var waiting := ""
var error: Label


func _ready() -> void:
	super()
	layer = 12
	game = get_parent()
	Lang.changed.connect(func():
		if visible and mode=="pause":
			pause_game())
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color("11132999")
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var panel := PanelContainer.new()
	var background := _style(Color("1d2039"), Color("626486"), 2)
	background.set_corner_radius_all(24)
	background.set_content_margin_all(32)
	panel.add_theme_stylebox_override("panel",background)
	center.add_child(panel)
	stack.custom_minimum_size.x = 450
	stack.add_theme_constant_override("separation",14)
	panel.add_child(stack)
	hide()


func _page(kind: String, heading: String) -> void:
	game.aim.cancel()
	if game.bag.opened:
		game.bag.toggle()
	mode = kind
	waiting = ""
	for child in stack.get_children():
		stack.remove_child(child)
		child.queue_free()
	show()
	var label := _text(heading,29,Color("fff5df"),title)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if kind=="pause":
		label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	stack.add_child(label)
	error = _text("",16,Color("ffa494"),bold)
	error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	error.hide()
	stack.add_child(error)


func _note(text: String, color := PALE) -> void:
	var label := _text(text,18,color,body)
	label.custom_minimum_size.x = 448
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(label)


func _add(text: String, callback: Callable, primary := false) -> Button:
	var btn := _button(text,primary)
	btn.pressed.connect(callback)
	stack.add_child(btn)
	return btn


func pause_game() -> void:
	_page("pause",game.profile.get("world_name","Humanoids"))
	_note(tr("pause.continues"))
	_add(tr("pause.resume"),close,true).grab_focus()
	_add(tr("pause.controls"),game.options_requested.emit.bind(1))
	_add(tr("pause.settings"),game.options_requested.emit.bind(0))
	_add(tr("pause.account"),_account)
	_add(tr("pause.reset"),confirm_reset)
	_add(tr("pause.list"),game.leave.emit)
	_add(tr("pause.quit"),quit_requested.emit)


func _account() -> void:
	_page("account",tr("pause.account"))
	_note(game.profile.name+"  ·  "+server,SUN)
	_add(tr("pause.password"),_account_form.bind("password")).grab_focus()
	_add(tr("pause.logout"),_manage.bind("logout",{}))
	_add(tr("pause.remove"),_account_form.bind("delete"))
	_add(tr("pause.back"),pause_game)


func _secret(label: String) -> LineEdit:
	var field := LineEdit.new()
	field.placeholder_text = label
	field.secret = true
	field.max_length = 256
	field.custom_minimum_size.y = 44
	field.add_theme_font_override("font",body)
	field.add_theme_font_size_override("font_size",17)
	stack.add_child(field)
	return field


func _account_form(operation: String) -> void:
	var deleting := operation=="delete"
	_page(operation,tr("pause.confirm_remove") if deleting else tr("pause.password"))
	_note(game.profile.name+"  ·  "+server,SUN)
	if deleting:
		_note(tr("pause.remove_warning"))
	var old := _secret(tr("pause.current_password"))
	old.grab_focus()
	if deleting:
		_add(tr("pause.cancel"),_account,true)
		_add(tr("pause.delete"),func():
			_manage("delete",{"password":old.text,"name":game.profile.name,"confirm_delete":true}))
	else:
		var password := _secret(tr("pause.new_password"))
		var confirm := _secret(tr("pause.repeat"))
		_add(tr("pause.save"),func():
			if password.text!=confirm.text:
				error.text = tr("pause.mismatch")
				error.show()
				return
			_manage("password",{"old":old.text,"password":password.text}),true)
		_add(tr("pause.cancel"),_account)


func _manage(operation: String, data: Dictionary) -> void:
	if not waiting.is_empty():
		return
	if operation!="logout" and data.get("old",data.get("password","")).is_empty():
		error.text = tr("pause.required")
		error.show()
		return
	waiting = "account"
	for child in stack.get_children():
		if child is Button:
			child.disabled = true
		elif child is LineEdit:
			child.clear()
			child.editable = false
	manage.emit(operation,data)


func account_result(message: String) -> void:
	if waiting!="account":
		return
	if message.is_empty():
		_account()
		_note(tr("pause.changed"),SUN)
		return
	waiting = ""
	error.text = message
	error.show()
	for child in stack.get_children():
		if child is Button:
			child.disabled = false
		elif child is LineEdit:
			child.editable = true


func confirm_reset() -> void:
	_page("reset",tr("pause.reset_title"))
	_note(tr("pause.lost"))
	_note(tr("pause.respawn"))
	_note(tr("pause.unchanged"),SUN)
	_add(tr("pause.cancel"),pause_game,true).grab_focus()
	_add(tr("pause.confirm_reset"),_send.bind("reset"))


func death(place: String) -> void:
	_page("death",tr("pause.died"))
	_note(place,SUN)
	_note(tr("pause.death_help"))
	_add(tr("pause.rejoin"),_send.bind("respawn"),true).grab_focus()
	_add(tr("pause.list"),game.leave.emit)


func _send(kind: String) -> void:
	if not waiting.is_empty():
		return
	waiting = game._action(kind,{"confirmed":true,"rev":game.bag.rev} if kind=="reset" else {})
	for child in stack.get_children():
		if child is Button:
			child.disabled = true


func result(m: Dictionary) -> void:
	if not visible or waiting!=m.uid or m.ok:
		return
	waiting = ""
	error.text = m.reason
	error.show()
	for child in stack.get_children():
		if child is Button:
			child.disabled = false


func back() -> void:
	if waiting.is_empty():
		if mode in ["password","delete"]:
			_account()
		elif mode in ["reset","account"]:
			pause_game()
		elif mode=="pause":
			close()


func close(_recapture := true) -> void:
	waiting = ""
	mode = ""
	hide()
