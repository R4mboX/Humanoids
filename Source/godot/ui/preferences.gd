extends Node
## Convert the physical DOM codes of the original account to InputMap actions.
## Only the requested settings travel with the account.
signal changed
const SPECIAL := {
	"Space":KEY_SPACE,"Backspace":KEY_BACKSPACE,"Minus":KEY_MINUS,"Equal":KEY_EQUAL,
	"Backquote":KEY_QUOTELEFT,"Backslash":KEY_BACKSLASH,"IntlBackslash":KEY_LESS,
	"BracketLeft":KEY_BRACKETLEFT,"BracketRight":KEY_BRACKETRIGHT,"Semicolon":KEY_SEMICOLON,
	"Quote":KEY_APOSTROPHE,"Comma":KEY_COMMA,"Period":KEY_PERIOD,"Slash":KEY_SLASH,
	"ArrowUp":KEY_UP,"ArrowDown":KEY_DOWN,"ArrowLeft":KEY_LEFT,"ArrowRight":KEY_RIGHT,
	"Home":KEY_HOME,"End":KEY_END,"PageUp":KEY_PAGEUP,"PageDown":KEY_PAGEDOWN,
	"Insert":KEY_INSERT,"Delete":KEY_DELETE,"CapsLock":KEY_CAPSLOCK,
	"NumpadAdd":KEY_KP_ADD,"NumpadSubtract":KEY_KP_SUBTRACT,"NumpadDecimal":KEY_KP_PERIOD,
	"NumpadMultiply":KEY_KP_MULTIPLY,"NumpadDivide":KEY_KP_DIVIDE
}
const MODIFIERS := {"Shift":KEY_SHIFT,"Control":KEY_CTRL,"Alt":KEY_ALT,"Meta":KEY_META}
const WINDOW := "user://window.cfg"
var values := {}
var rules: Dictionary
var codes := SPECIAL.duplicate()
var web := OS.has_feature("web")
# The Full HD reference uses 1.5 output pixels per UI unit at default scale.
const REFERENCE := Vector2i(1920,1080)
const UI_DENSITY := 1.5
var size := REFERENCE
var timer: Timer
var modal := false
var fullscreen := false
var view_limit := 6


func _ready() -> void:
	rules = Contract.preferences
	for i in 26:
		codes["Key"+String.chr(65+i)] = 65+i
	for i in range(1,25):
		codes["F"+str(i)] = KEY_F1+i-1
	for i in 10:
		codes["Numpad"+str(i)] = KEY_KP_0+i
	for name in MODIFIERS:
		for side in ["Left","Right"]:
			codes[name+side] = MODIFIERS[name]
	for bus in ["effects","ambient","music"]:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count-1,bus)
	view_limit = mini(int(Contract.wire.limits.view_chunks),6)
	install(null)


func _valid(code: Variant) -> bool:
	return code is String and codes.has(code) and not rules.reserved.has(code)


func normalize(data: Variant) -> Dictionary:
	if not data is Dictionary:
		data = {}
	var clean := {"keys":{}}
	for key in rules.ranges:
		var r: Array = rules.ranges[key]
		var n: Variant = data.get(key)
		if typeof(n) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(n):
			n = r[2]
		if key=="grass" and n==0:
			clean[key] = 0
		else:
			n = clampf(n,r[0],r[1])
			clean[key] = roundi(n) if r[3]==1 else n
	for key in rules.flags:
		clean[key] = data.get(key)!=false
	var saved: Variant = data.get("keys")
	var used := {}
	if saved is Dictionary:
		for action in rules["keys"]:
			var code: Variant = saved.get(action)
			if _valid(code) and not used.has(code):
				used[code] = true
				clean["keys"][action] = code
	for action in rules["keys"]:
		if clean["keys"].has(action):
			continue
		var code: String = rules["keys"][action]
		if used.has(code):
			for other in rules["keys"].values():
				if not used.has(other):
					code = other
					break
		used[code] = true
		clean["keys"][action] = code
	return clean


func install(data: Variant) -> void:
	values = normalize(data)
	_bind()
	apply()


func _bind() -> void:
	for action in values["keys"]:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		Input.action_release(action)
		InputMap.action_erase_events(action)
		var event := InputEventKey.new()
		var code: String = values["keys"][action]
		event.physical_keycode = codes[code]
		if MODIFIERS.values().has(codes[code]):
			event.location = KEY_LOCATION_RIGHT if code.ends_with("Right") else KEY_LOCATION_LEFT
		InputMap.action_add_event(action,event)


func rebind(action: String, event: InputEventKey) -> String:
	var key: int = event.physical_keycode
	var code: Variant = codes.find_key(key)
	if MODIFIERS.values().has(key):
		code = MODIFIERS.find_key(key)+("Right" if event.location==KEY_LOCATION_RIGHT else "Left")
	if not _valid(code):
		return "reserved"
	var bindings: Dictionary = values["keys"]
	var other: Variant = bindings.find_key(code)
	if other!=null:
		bindings[other] = bindings[action]
	bindings[action] = code
	_bind()
	changed.emit()
	return other if other!=null and other!=action else ""


func label(action: String) -> String:
	var code: String = values["keys"][action]
	return {"Space":tr("preferences.space"),"ShiftLeft":tr("preferences.shift_left"),"ShiftRight":tr("preferences.shift_right"),"ControlLeft":tr("preferences.ctrl_left"),
			"ControlRight":tr("preferences.ctrl_right"),"AltLeft":tr("preferences.alt_left"),"AltRight":tr("preferences.alt_right"),"ArrowUp":"↑","ArrowDown":"↓",
			"ArrowLeft":"←","ArrowRight":"→"}.get(code,code.trim_prefix("Key"))


func graphics(compact: bool) -> void:
	# Leave the player's camera, comfort options and interface size untouched.
	values.resolution = 50 if compact else 100
	values.radius = 2 if compact else 4
	values.grass = 0
	apply()


func radius() -> int:
	return mini(view_limit,values.radius)


func apply() -> void:
	var win := get_window()
	# Keep inventory and workshop reachable on 4:3 and wide monitors alike.
	win.content_scale_size = REFERENCE
	win.content_scale_factor = minf(UI_DENSITY*values.scale,REFERENCE.y/650.0)
	win.scaling_3d_scale = values.resolution*0.01
	for channel in ["volume","effects","ambient","music"]:
		var bus := 0 if channel=="volume" else AudioServer.get_bus_index(channel)
		AudioServer.set_bus_mute(bus,values[channel]==0)
		var gain: float = values[channel] * (2.0 if channel=="music" else 1.0)
		AudioServer.set_bus_volume_db(bus,linear_to_db(maxf(0.0001,gain)))
	changed.emit()


func restore_window() -> void:
	if web or DisplayServer.get_name()=="headless":
		return
	var win := get_window()
	win.min_size = Vector2i(640,360)
	var config := ConfigFile.new()
	var path := WINDOW
	if not FileAccess.file_exists(path):
		path = OS.get_user_data_dir().get_base_dir().path_join("R4Craft/window.cfg")
	# Start fullscreen directly via project settings. A saved window size
	# is only applied when switching to windowed mode during this session.
	if config.load(path)==OK:
		var saved: Variant = config.get_value("display","size",size)
		if saved is Vector2i:
			size = saved
	size = size.clamp(win.min_size,DisplayServer.screen_get_usable_rect(win.current_screen).size.max(win.min_size))
	fullscreen = win.mode in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN]
	timer = Timer.new()
	timer.one_shot = true
	timer.wait_time = 0.35
	add_child(timer)
	timer.timeout.connect(save_window)
	win.size_changed.connect(timer.start.bind(0.35))


func switch_screen() -> void:
	var win := get_window()
	fullscreen = not fullscreen
	win.mode = Window.MODE_FULLSCREEN if fullscreen else Window.MODE_WINDOWED
	if not fullscreen:
		win.size = size
		win.move_to_center()
	timer.start()


func save_window() -> void:
	if not timer or not timer.is_inside_tree():
		return
	var win := get_window()
	if win.mode==Window.MODE_WINDOWED:
		size = win.size
	fullscreen = win.mode in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN]
	var config := ConfigFile.new()
	config.set_value("display","size",size)
	config.save(WINDOW)

