extends "res://ui/widgets.gd"
## Multiplayer continues behind the menu. The server alone can replace a character.

var game
var stack := VBoxContainer.new()
var mode := ""
var waiting := ""
var error: Label
var captured := false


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
	if not visible:
		captured = Input.mouse_mode==Input.MOUSE_MODE_CAPTURED
	game.aim.cancel()
	if game.bag.opened:
		game.bag.toggle()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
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
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(label)


func _add(text: String, callback: Callable, primary := false) -> Button:
	var btn := _button(text,primary)
	btn.pressed.connect(callback)
	stack.add_child(btn)
	return btn


func pause_game() -> void:
	_page("pause",game.profile.get("world_name","R4Craft"))
	_note("Die Welt läuft weiter.")
	_add("Weiterspielen",close,true).grab_focus()
	_add("Zum Titel",game.leave.emit)
	_add("Charakter zurücksetzen …",confirm_reset)


func confirm_reset() -> void:
	_page("reset","Charakter zurücksetzen?")
	_note("Dein Inventar, deine Ausrüstung, deine persönlichen Aufträge, deine Erfahrung und deine Karte in dieser Welt gehen dauerhaft verloren.")
	_note("Die Welt, dein Konto und deine Einstellungen bleiben erhalten.",SUN)
	_add("Abbrechen",pause_game,true).grab_focus()
	_add("Charakter dauerhaft zurücksetzen",_send.bind("reset"))


func death(place: String) -> void:
	_page("death","Du bist gestorben")
	_note(place,SUN)
	_note("Inventar, Ausrüstung und Karte bleiben erhalten. Am Einstieg bist du zwölf Sekunden geschützt.")
	_add("Wieder einsteigen",_send.bind("respawn"),true).grab_focus()
	_add("Zum Titel",game.leave.emit)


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
		if mode=="reset":
			pause_game()
		elif mode=="pause":
			close()


func close(recapture := true) -> void:
	waiting = ""
	mode = ""
	hide()
	if captured and recapture:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
