extends "res://ui/widgets.gd"

signal saved

const NAMES := {
	"radius":"Sichtweite", "resolution":"3D-Auflösung", "fov":"Sichtfeld", "brightness":"Helligkeit",
	"grass":"Gras bis", "scale":"Menügröße", "sensitivity":"Mausgeschwindigkeit",
	"volume":"Gesamtlautstärke", "effects":"Geräusche", "music":"Musik", "ambient":"Umgebung",
	"hints":"Spielhinweise", "motion":"Bewegte Details", "flashes":"Blitze",
	"forward":"Vorwärts","back":"Rückwärts","left":"Links","right":"Rechts",
	"jump":"Springen","run":"Rennen","sneak":"Schleichen","use":"Benutzen",
	"inv":"Inventar","craft":"Herstellen","skills":"Fertigkeiten","rotate":"Werkbank drehen",
	"map":"Karte","drop":"Ablegen"
}
const PAGES := ["Darstellung","Steuerung","Ton"]
var page := 0
var original := {}
var selected := ""
var saving := false
var account
var columns := HBoxContainer.new()
var tabs := HBoxContainer.new()
var keys := {}
var hint: Label
var save: Button
var previous: Control
var block := ColorRect.new()


func _row(parent: Control, spacing := 14) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",spacing)
	parent.add_child(row)
	return row


func _column() -> VBoxContainer:
	var items := VBoxContainer.new()
	items.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	items.add_theme_constant_override("separation",10)
	columns.add_child(items)
	return items


func _ready() -> void:
	super()
	layer = 16
	hide()
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color("1011279b")
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var style := _style(Color("1d2039"),Color("535779"),2)
	style.set_corner_radius_all(24)
	style.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel",style)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation",12)
	stack.custom_minimum_size.x = 920
	panel.add_child(stack)
	var top := _row(stack)
	var heading := _text("Einstellungen",30,Color("fff5df"),title)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(heading)
	top.add_child(tabs)
	for i in PAGES.size():
		var tab := _button(PAGES[i],false)
		tab.pressed.connect(_show_page.bind(i))
		tabs.add_child(tab)
	columns.add_theme_constant_override("separation",36)
	columns.custom_minimum_size.y = 361
	stack.add_child(columns)
	hint = _text("",16,SUN,bold)
	stack.add_child(hint)
	var actions := _row(stack)
	var reset := _button("Standardwerte",false)
	actions.add_child(reset)
	reset.pressed.connect(func():
		Prefs.install(null)
		_show_page(page)
		hint.text = "Alle Kontoeinstellungen auf Standard gesetzt. Speichern übernimmt die Änderung.")
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(spacer)
	var cancel := _button("Abbrechen",false)
	cancel.pressed.connect(discard)
	actions.add_child(cancel)
	save = _button("Speichern",true)
	save.custom_minimum_size.x = 180
	save.pressed.connect(_save)
	actions.add_child(save)
	block.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	block.color = Color("13112466")
	block.hide()
	add_child(block)


func open(section: int) -> void:
	if visible:
		return
	previous = get_viewport().gui_get_focus_owner()
	original = Prefs.values.duplicate(true)
	Prefs.modal = true
	show()
	_show_page(section)
	tabs.get_child(section).grab_focus()


func _description(parent: Control, value: String) -> void:
	var line := _text(value,16,Color("bdc6e5"),body)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.custom_minimum_size.x = 420
	parent.add_child(line)


func _show_page(section: int) -> void:
	page = section
	selected = ""
	keys.clear()
	for child in columns.get_children():
		columns.remove_child(child)
		child.queue_free()
	for i in PAGES.size():
		tabs.get_child(i).add_theme_color_override("font_color",SUN if i==page else PALE)
	var a := _column()
	var b := _column()
	hint.text = "Änderungen sind sofort sichtbar. Speichern übernimmt sie für dein Konto."
	match section:
		0:
			for id in ["radius","resolution","fov","brightness","grass","scale"]:
				_slider(a,id)
			var graphics := _row(b)
			for compact in [false,true]:
				var choose := _button("Sparsam" if compact else "Standardgrafik",false)
				choose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				choose.tooltip_text = ("2 Chunks · 50 %" if compact else "4 Chunks · 100 %")+" · Gras automatisch"
				choose.pressed.connect(_graphics.bind(compact))
				graphics.add_child(choose)
			for id in ["hints","motion","flashes"]:
				var toggle := CheckBox.new()
				toggle.text = NAMES[id]
				toggle.add_theme_font_override("font",bold)
				toggle.button_pressed = Prefs.values[id]
				toggle.toggled.connect(func(on: bool):
					Prefs.values[id] = on
					Prefs.apply())
				b.add_child(toggle)
			_description(b,"Die 3D-Auflösung betrifft nur die Spielwelt. Menüs und Schrift bleiben scharf.")
			if not Prefs.web:
				var full := CheckBox.new()
				full.text = "Vollbild"
				full.add_theme_font_override("font",bold)
				full.button_pressed = Prefs.fullscreen
				full.toggled.connect(func(_on: bool): Prefs.switch_screen())
				b.add_child(full)
				_description(b,"Das Spiel startet im Vollbild. Die Fenstergröße bleibt auf diesem Gerät gespeichert.")
		1:
			hint.text = "Taste anklicken und neu belegen. Doppelte Tasten tauschen die Plätze. Esc bricht die Eingabe ab."
			for id in ["forward","back","left","right","jump","run","sneak"]:
				_key(a,id)
			_slider(a,"sensitivity")
			for id in ["inv","craft","skills","map","use","drop","rotate"]:
				_key(b,id)
			_description(b,"1–0 oder Mausrad wählen aus. Enter öffnet den Chat, Tab das Menü und F3 die Diagnose.")
		2:
			a.add_child(_text("Lautstärke",21,SUN,title))
			for id in ["volume","effects","ambient","music"]:
				_slider(a,id)
			b.add_child(_text("Hörprobe",21,SUN,title))
			_description(b,"Die Gesamtlautstärke gilt für alle drei Kanäle. Wähle einen Kanal, um seine Lautstärke zu testen.")
			for id in ["effects","ambient","music"]:
				var play := _button(NAMES[id]+" testen",false)
				b.add_child(play)
				play.pressed.connect(func():
					var chime = get_parent().get_node("Chime")
					chime.bus = id
					chime.play())


func _graphics(compact: bool) -> void:
	Prefs.graphics(compact)
	_show_page(0)
	hint.text = ("Sparsam" if compact else "Standardgrafik")+"   ·   "+_format("radius")+"   ·   "+_format("resolution")+"   ·   Gras automatisch"


func _format(id: String) -> String:
	var n: float = Prefs.values[id]
	match id:
		"radius": return "%d Chunks" % n
		"grass": return "%d Blöcke" % n if n else "Automatisch"
		"fov": return "%d°" % n
		"resolution": return "%d %%" % n
	return "%d %%" % roundi(n*100)


func _slider(parent: Control, id: String) -> void:
	var group := VBoxContainer.new()
	group.add_theme_constant_override("separation",1)
	parent.add_child(group)
	var row := _row(group)
	var name_label := _text(NAMES[id],16,PALE,bold)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var value := _text(_format(id),16,SUN,bold)
	row.add_child(value)
	var slider := HSlider.new()
	slider.custom_minimum_size.y = 23
	var rule: Array = Prefs.rules.ranges[id]
	slider.min_value = 4 if id=="grass" else rule[0]
	slider.max_value = rule[1]
	slider.step = rule[3]
	slider.value = Prefs.values[id]
	slider.value_changed.connect(func(n: float):
		Prefs.values[id] = 0 if id=="grass" and n<5 else snappedf(n,0.001)
		value.text = _format(id)
		Prefs.apply())
	group.add_child(slider)


func _key(parent: Control, id: String) -> void:
	var row := _row(parent)
	var label := _text(NAMES[id],16,PALE,bold)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var bind := _button(Prefs.label(id),false)
	bind.custom_minimum_size = Vector2(192,33)
	keys[id] = bind
	row.add_child(bind)
	bind.pressed.connect(func():
		_stop_binding()
		selected = id
		bind.text = "Taste drücken …"
		hint.text = "Neue Taste für „"+NAMES[id]+"“ wählen. Esc bricht ab.")


func _stop_binding() -> void:
	for id in keys:
		keys[id].text = Prefs.label(id)
	selected = ""


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey:
		return
	var key: int = event.physical_keycode
	if saving:
		get_viewport().set_input_as_handled()
		return
	if event.pressed and not event.echo and not selected.is_empty():
		get_viewport().set_input_as_handled()
		if key==KEY_ESCAPE:
			hint.text = "Belegung beibehalten."
		else:
			var other := Prefs.rebind(selected,event)
			if other=="reserved":
				hint.text = "Diese Taste ist reserviert. Wähle eine andere Taste."
				return
			hint.text = "Tasten getauscht mit „"+NAMES[other]+"“." if other else "Neue Belegung übernommen."
		_stop_binding()
	elif event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		discard()


func _save() -> void:
	if saving:
		return
	saving = true
	block.show()
	hint.text = "Speichere …"
	var answer: Dictionary = await account.call_api("settings",{"settings":Prefs.values.duplicate(true)})
	saving = false
	block.hide()
	if not visible:
		return
	if answer.has("error"):
		hint.text = answer.error
		return
	account.profile.settings = Prefs.values.duplicate(true)
	saved.emit()
	_close()


func discard(force := false) -> void:
	if visible and (force or not saving):
		Prefs.install(original)
		_close()


func _close() -> void:
	Prefs.modal = false
	selected = ""
	hide()
	if is_instance_valid(previous) and previous.is_visible_in_tree():
		previous.grab_focus()
