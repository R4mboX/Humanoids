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
const PAGES := ["Darstellung","Steuerung","Ton","settings.general"]
var old_language := ""
var page := 0
var original := {}
var selected := ""
var saving := false
var account
const GOLD := Color("ffd08a")
const PAPER := Color("fffaef")
const SUB := Color("c8c3d9")
const NIGHT := Color("201f35")
var columns := BoxContainer.new()
var scroll := ScrollContainer.new()
var profiles: Array[Button] = []
var panel := PanelContainer.new()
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
	items.add_theme_constant_override("separation",7 if page==1 else 11)
	columns.add_child(items)
	return items


func _paint(btn: Button, active := false, tab := false, primary := false) -> void:
	var color := NIGHT if primary else GOLD if active else SUB if tab else PAPER
	for state in ["normal","hover","pressed","focus"]:
		var key: String = "" if state=="normal" else state+"_"
		btn.add_theme_color_override("font_"+key+"color",color)
		btn.add_theme_color_override("icon_"+state+"_color",color)
		if state=="focus":
			continue
		var bg := GOLD if primary else Color("42364a") if active else Color("302e47")
		if tab:
			bg = NIGHT
		var box := _style(bg if state=="normal" else bg.lightened(0.1),GOLD if active else Color("504c68"),0 if tab else 1)
		box.set_corner_radius_all(0 if tab else 9)
		if tab and active:
			box.border_width_bottom = 3
		btn.add_theme_stylebox_override(state,box)


func _action(label: String, icon := -1, primary := false) -> Button:
	var btn := _button(label,primary)
	btn.custom_minimum_size.y = 42
	btn.add_theme_constant_override("h_separation",9)
	if icon>=0:
		btn.icon = _symbol(icon)
	_paint(btn,false,false,primary)
	return btn


func _layout() -> void:
	var view := get_viewport().get_visible_rect().size
	var narrow := get_window().size.x<850 or view.x<990
	columns.vertical = narrow
	panel.custom_minimum_size.x = minf(view.x-36,760 if narrow else 968)
	scroll.custom_minimum_size.y = minf(view.y-320,440 if narrow else 351)


func _toggle(parent: Control, label: String, on: bool, action: Callable) -> void:
	var row := _row(parent)
	var name_label := _text(label,16,PAPER,body)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var toggle := CheckButton.new()
	toggle.accessibility_name = label
	toggle.button_pressed = on
	toggle.add_theme_color_override("button_checked_color",GOLD)
	toggle.add_theme_color_override("button_unchecked_color",SUB)
	toggle.toggled.connect(action)
	row.add_child(toggle)


func _profiles() -> void:
	for i in profiles.size():
		var active: bool = Prefs.values.grass==0 and Prefs.values.radius==[4,2][i] and Prefs.values.resolution==[100,50][i]
		profiles[i].icon = _symbol(4) if active else null
		_paint(profiles[i],active)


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
	center.add_child(panel)
	var style := _style(NIGHT)
	style.set_corner_radius_all(18)
	style.set_content_margin_all(0)
	style.shadow_color = Color("09081777")
	style.shadow_size = 24
	panel.add_theme_stylebox_override("panel",style)
	var frame := VBoxContainer.new()
	frame.add_theme_constant_override("separation",0)
	panel.add_child(frame)
	var banner := TextureRect.new()
	banner.texture = preload("res://ui/art/abendrot.svg")
	banner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	banner.custom_minimum_size.y = 104
	frame.add_child(banner)
	var brand := _text("H U M A N O I D S",13,GOLD,bold)
	brand.position = Vector2(68,20)
	banner.add_child(brand)
	var sun := TextureRect.new()
	sun.texture = _symbol(5)
	sun.modulate = GOLD
	sun.position = Vector2(34,17)
	banner.add_child(sun)
	var heading := _text("Einstellungen",34,PAPER,title)
	heading.position = Vector2(34,40)
	banner.add_child(heading)
	var inset := MarginContainer.new()
	for side in ["left","right"]:
		inset.add_theme_constant_override("margin_"+side,34)
	inset.add_theme_constant_override("margin_bottom",18)
	frame.add_child(inset)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation",12)
	inset.add_child(stack)
	stack.add_child(tabs)
	for i in PAGES.size():
		var tab := _action(PAGES[i],i if i<3 else 5)
		tab.custom_minimum_size = Vector2(160,54)
		tab.pressed.connect(_show_page.bind(i))
		tabs.add_child(tab)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	stack.add_child(scroll)
	columns.add_theme_constant_override("separation",44)
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(columns)
	hint = _text("",15,SUB,body)
	hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	stack.add_child(hint)
	stack.add_child(HSeparator.new())
	var actions := _row(stack)
	var reset := _action("Standardwerte",3)
	actions.add_child(reset)
	reset.pressed.connect(func():
		Prefs.install(null)
		_show_page(page)
		hint.text = "Alle Kontoeinstellungen auf Standard gesetzt. Speichern übernimmt die Änderung.")
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(spacer)
	var cancel := _action("Abbrechen")
	cancel.pressed.connect(discard)
	actions.add_child(cancel)
	save = _action("Speichern",4,true)
	save.custom_minimum_size.x = 180
	save.pressed.connect(_save)
	actions.add_child(save)
	block.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	block.color = Color("13112466")
	block.hide()
	add_child(block)
	get_viewport().size_changed.connect(_layout)
	_layout()


func open(section: int) -> void:
	if visible:
		return
	previous = get_viewport().gui_get_focus_owner()
	old_language = Lang.choice
	original = Prefs.values.duplicate(true)
	Prefs.modal = true
	show()
	_layout()
	_show_page(section)
	tabs.get_child(section).grab_focus()


func _description(parent: Control, value: String) -> void:
	var line := _text(value,16,SUB,body)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.custom_minimum_size.x = 250
	parent.add_child(line)


func _show_page(section: int) -> void:
	page = section
	selected = ""
	keys.clear()
	profiles.clear()
	scroll.scroll_vertical = 0
	for child in columns.get_children():
		columns.remove_child(child)
		child.queue_free()
	for i in PAGES.size():
		_paint(tabs.get_child(i),i==page,true)
	var a := _column()
	var b := _column()
	hint.text = "Änderungen sind sofort sichtbar. Speichern übernimmt sie für dein Konto."
	match section:
		3:
			a.add_child(_text("settings.language",21,GOLD,title))
			var languages := ["auto"]
			languages.append_array(Array(Lang.available))
			for tag in languages:
				var button := _action("language.auto" if tag=="auto" else tr("language.name") if tag==TranslationServer.get_locale() else TranslationServer.get_locale_name(tag))
				_paint(button,tag==Lang.choice)
				button.pressed.connect(func():
					Lang.select_language(tag)
					_show_page(3))
				a.add_child(button)
			_description(b,"language.help")
			hint.text = "language.local"
		0:
			for id in ["radius","resolution","fov","brightness","grass","scale"]:
				_slider(a,id)
			b.add_child(_text("G R A F I K P R O F I L",13,SUB,bold))
			var graphics := _row(b)
			for compact in [false,true]:
				var choose := _action("Sparsam" if compact else "Standard")
				choose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				choose.tooltip_text = ("2 Chunks · 50 %" if compact else "4 Chunks · 100 %")+" · Gras automatisch"
				choose.pressed.connect(_graphics.bind(compact))
				graphics.add_child(choose)
				profiles.append(choose)
			_profiles()
			for id in ["hints","motion","flashes"]:
				_toggle(b,NAMES[id],Prefs.values[id],func(on: bool):
					Prefs.values[id] = on
					Prefs.apply())
			if not Prefs.web:
				_toggle(b,"Vollbild",Prefs.fullscreen,func(_on: bool): Prefs.switch_screen())
			b.add_child(HSeparator.new())
			_description(b,"Die 3D-Auflösung betrifft nur die Spielwelt. Menüs und Schrift bleiben scharf.")
		1:
			hint.text = "Taste anklicken und neu belegen. Doppelte Tasten tauschen die Plätze. Esc bricht die Eingabe ab."
			for id in ["forward","back","left","right","jump","run","sneak"]:
				_key(a,id)
			_slider(a,"sensitivity")
			for id in ["inv","craft","skills","map","use","drop","rotate"]:
				_key(b,id)
			_description(b,"1–0 oder Mausrad wählen aus. Enter öffnet den Chat, %s das Menü und F3 die Diagnose." % ("Tab" if Prefs.web else "Tab oder Esc"))
		2:
			a.add_child(_text("Lautstärke",21,GOLD,title))
			for id in ["volume","effects","ambient","music"]:
				_slider(a,id)
			b.add_child(_text("Hörprobe",21,GOLD,title))
			_description(b,"Die Gesamtlautstärke gilt für alle drei Kanäle. Wähle einen Kanal, um seine Lautstärke zu testen.")
			for id in ["effects","ambient","music"]:
				var play := _action(NAMES[id]+" testen",2)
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
	var name_label := _text(NAMES[id],16,PAPER,bold)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var value := _text(_format(id),16,GOLD,bold)
	row.add_child(value)
	var slider := HSlider.new()
	slider.custom_minimum_size.y = 22
	slider.accessibility_name = NAMES[id]
	for state in ["grabber","grabber_highlight"]:
		slider.add_theme_icon_override(state,preload("res://ui/art/diamond.svg"))
	for state in ["slider","grabber_area","grabber_area_highlight"]:
		var track := _style(Color("504e66") if state=="slider" else GOLD)
		track.set_content_margin_all(3)
		track.set_corner_radius_all(3)
		slider.add_theme_stylebox_override(state,track)
	var rule: Array = Prefs.rules.ranges[id]
	slider.min_value = 4 if id=="grass" else rule[0]
	slider.max_value = rule[1]
	slider.step = rule[3]
	slider.value = Prefs.values[id]
	slider.value_changed.connect(func(n: float):
		Prefs.values[id] = 0 if id=="grass" and n<5 else snappedf(n,0.001)
		value.text = _format(id)
		if id in ["radius","resolution","grass"]:
			_profiles()
		Prefs.apply())
	group.add_child(slider)


func _key(parent: Control, id: String) -> void:
	var row := _row(parent)
	var label := _text(NAMES[id],16,PAPER,bold)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var bind := _action(Prefs.label(id))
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
	elif event.is_action_pressed("inv") and get_parent().get("page")=="play":
		get_viewport().set_input_as_handled()
		discard()
		get_parent().game.dialog.back()
	elif event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		discard()


func _save() -> void:
	if saving:
		return
	if get_parent().get("page")!="play":
		_finish_save()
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
	_finish_save()


func _finish_save() -> void:
	if old_language!=Lang.choice and not Lang.save():
		hint.text = "language.failed"
		return
	saved.emit()
	_close()


func discard(force := false) -> void:
	if visible and (force or not saving):
		Lang.select_language(old_language)
		Prefs.install(original)
		_close()


func _close() -> void:
	Prefs.modal = false
	selected = ""
	hide()
	if is_instance_valid(previous) and previous.is_visible_in_tree():
		previous.grab_focus()
