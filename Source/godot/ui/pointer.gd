extends CanvasLayer
## Keep pointer lock while browsing menus. Forward logical coordinates to Godot's
## existing GUI so sliders, mouse releases outside a slot and focus work together.
var game
var enabled := false
var forwarding := false
var locked := false
var request_at := -1
var manual := false
var middle := false
var point := Vector2.ZERO
var tip := Polygon2D.new()


func _ready() -> void:
	layer = 22
	game = get_parent()
	tip.polygon = PackedVector2Array([Vector2(0,0),Vector2(20,15),Vector2(11,16),Vector2(16,26),
			Vector2(11,28),Vector2(6,18),Vector2(0,24)])
	tip.color = Color("ffefb6")
	var edge := Line2D.new()
	edge.closed = true
	edge.points = tip.polygon
	edge.width = 2
	edge.default_color = Color("382d46")
	tip.add_child(edge)
	add_child(tip)
	hide()


func capture() -> void:
	if not game.focused:
		return
	request_at = Time.get_ticks_msec()
	manual = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_sync()


func release() -> void:
	manual = false
	locked = false
	middle = false
	request_at = -1
	enabled = false
	hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if game.playing and game.focused:
		game.interrupt()


func _sync() -> void:
	if not game.playing or not game.focused:
		hide()
		return
	var captured := Input.mouse_mode==Input.MOUSE_MODE_CAPTURED
	if captured:
		request_at = -1
		manual = false
	elif locked:
		release()
		if Prefs.values.hints:
			game.notice("Zum Umsehen ins Spiel klicken.")
	elif request_at>=0 and Time.get_ticks_msec()-request_at>800:
		manual = true
		request_at = -1
		game.notice("Zum Umsehen die mittlere Maustaste gedrückt halten.")
	locked = captured
	var in_menu: bool = game.dialog.visible or game.bag.opened or game.atlas.visible or game.chat.writing
	var bounds := get_viewport().get_visible_rect().size
	if captured and in_menu and not enabled:
		point = bounds*0.5
	enabled = captured and in_menu
	visible = enabled
	if enabled:
		point = point.clamp(Vector2.ZERO,bounds-Vector2.ONE)
		tip.position = point


func _process(_delta: float) -> void:
	_sync()


func _input(event: InputEvent) -> void:
	if forwarding or not game.playing or not game.focused:
		return
	_sync()
	if event is InputEventKey and event.pressed and not event.echo and not Prefs.modal and not game.chat.writing:
		# Let the GUI handle text and Tab focus inside account forms.
		if game.dialog.mode in ["password","delete"] and event.physical_keycode!=KEY_ESCAPE:
			return
		if event.physical_keycode==KEY_F3:
			game.stats.toggle()
			get_viewport().set_input_as_handled()
		var desktop_escape: bool = event.physical_keycode==KEY_ESCAPE and not Prefs.web and not game.fishing.locked()
		var menu_key: bool = (event.physical_keycode==KEY_TAB or desktop_escape) and not event.get_modifiers_mask()
		var menu_open: bool = game.bag.opened or game.atlas.visible or game.dialog.visible
		if menu_key or (menu_open and event.is_action_pressed("inv")):
			get_viewport().set_input_as_handled()
			if game.bag.opened:
				game.bag.toggle()
			elif game.atlas.visible:
				game.atlas.close()
			elif game.dialog.visible:
				game.dialog.back()
			else:
				game.dialog.pause_game()
	if not event is InputEventMouse:
		return
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_MIDDLE:
		middle = event.pressed
	if not enabled:
		return
	var mouse: InputEventMouse = event.duplicate()
	if event is InputEventMouseMotion:
		point = (point+event.relative).clamp(Vector2.ZERO,get_viewport().get_visible_rect().size-Vector2.ONE)
		tip.position = point
	mouse.position = point
	mouse.global_position = point
	forwarding = true
	get_viewport().push_input(mouse,true)
	forwarding = false
	get_viewport().set_input_as_handled()
