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
	_note("Die Welt läuft weiter.")
	_add("Weiterspielen",close,true).grab_focus()
	_add("Steuerung",game.options_requested.emit.bind(1))
	_add("Einstellungen",game.options_requested.emit.bind(0))
	_add("Account verwalten",_account)
	_add("Charakter zurücksetzen",confirm_reset)
	_add("Zur Serverliste",game.leave.emit)
	_add("Spiel beenden",quit_requested.emit)


func _account() -> void:
	_page("account","Account verwalten")
	_note(game.profile.name+"  ·  "+server,SUN)
	_add("Passwort ändern",_account_form.bind("password")).grab_focus()
	_add("Abmelden",_manage.bind("logout",{}))
	_add("Account löschen …",_account_form.bind("delete"))
	_add("Zurück",pause_game)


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
	_page(operation,"Account löschen?" if deleting else "Passwort ändern")
	_note(game.profile.name+"  ·  "+server,SUN)
	if deleting:
		_note("Dein Konto, deine Einstellungen und alle deine Charaktere samt Inventar und Karte auf diesem Server werden dauerhaft gelöscht. Gemeinsame Bauwerke bleiben erhalten.")
	var old := _secret("Aktuelles Passwort")
	old.grab_focus()
	if deleting:
		_add("Abbrechen",_account,true)
		_add("Account endgültig löschen",func():
			_manage("delete",{"password":old.text,"name":game.profile.name,"confirm_delete":true}))
	else:
		var password := _secret("Neues Passwort · mindestens 4 Zeichen")
		var confirm := _secret("Passwort wiederholen")
		_add("Änderung speichern",func():
			if password.text!=confirm.text:
				error.text = "Die Passwörter stimmen nicht überein."
				error.show()
				return
			_manage("password",{"old":old.text,"password":password.text}),true)
		_add("Abbrechen",_account)


func _manage(operation: String, data: Dictionary) -> void:
	if not waiting.is_empty():
		return
	if operation!="logout" and data.get("old",data.get("password","")).is_empty():
		error.text = "Bitte gib dein aktuelles Passwort ein."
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
		_note("Passwort geändert.",SUN)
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
	_page("reset","Charakter zurücksetzen?")
	_note("Dein Inventar, deine Ausrüstung, deine persönlichen Aufträge, deine Erfahrung und deine Karte in dieser Welt gehen dauerhaft verloren.")
	_note("Du erwachst im Kryopod deines Schiffs. Falls du noch kein Schiff hast, erhältst du eines.")
	_note("Die Welt, dein Konto und deine Einstellungen bleiben erhalten.",SUN)
	_add("Abbrechen",pause_game,true).grab_focus()
	_add("Charakter dauerhaft zurücksetzen",_send.bind("reset"))


func death(place: String) -> void:
	_page("death","Du bist gestorben")
	_note(place,SUN)
	_note("Du erwachst in deinem Kryopod. Inventar, Ausrüstung und Karte bleiben erhalten. Nach dem Ausstieg bist du zwölf Sekunden geschützt.")
	_add("Wieder einsteigen",_send.bind("respawn"),true).grab_focus()
	_add("Zur Serverliste",game.leave.emit)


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
