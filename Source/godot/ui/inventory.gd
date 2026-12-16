extends Control
## A held stack is a local selection. Only a confirmed destination changes a slot.

signal station_closed
signal action(kind: String, args: Dictionary)
const HANDS := preload("res://ui/items/hands.svg")
const INK := Color("192e2a")
const GOLD := Color("f4cf84")
const WHITE := Color("fff3dc")
const MUTED := Color("b4c6b6")
const PITCH := 64
const CELL := Vector2(59, 59)
var font := FontVariation.new()
var slots := []
# Show the latest local choice, but keep the server's slot for gameplay.
var confirmed := 0
var _wanted := -1
var _sent := -1
var selected: int:
	get:
		return confirmed if _wanted < 0 else _wanted
var injured := false
var rev := -1
var owner_id := ""
var crafting := false
var workshop = preload("res://ui/workshop.gd").new()
var nickname := ""
var gear := []
var armor := 0
var skills := false
var wardrobe = preload("res://ui/wardrobe.gd").new()
var xp := 0
var mining_xp := 0
var fishing_level := 0
var fishing_xp := 0
var last_display := 0
var opened := false
var waiting := false
var station_id := ""
var carrying := -1
var amount := 0
var hover := -1
var drag := false
var pointer: Node
var message := ""
var boxes := {}
const PANEL := Vector2(1020,640)
const EDGE := Color("92784f")
const TABS := ["inv","craft","skills"]
const LABELS := ["Inventar","Herstellen","Fertigkeiten"]


func mouse() -> Vector2:
	return pointer.point if pointer and pointer.enabled else get_viewport().get_mouse_position()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_WM_WINDOW_FOCUS_OUT,NOTIFICATION_WM_MOUSE_EXIT] and workshop:
		workshop.release()


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	font.base_font = preload("res://ui/art/manrope.ttf")
	font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"):700}
	resized.connect(queue_redraw)


func receive(m: Dictionary) -> void:
	if m.rev < rev or m.slots.size() != Contract.catalog.inventory.slots:
		return
	confirmed = int(m.selected)
	rev = int(m.rev)
	slots = m.slots
	xp = int(m.xp)
	mining_xp = int(m.get("mining_xp",0))
	fishing_level = int(m.get("fishing_level",0))
	fishing_xp = int(m.get("fishing_xp",0))
	gear = m.gear
	armor = int(m.armor)
	if opened and wardrobe.viewport:
		wardrobe.refresh(self)
	workshop.jobs = m.jobs
	workshop.clock_delta = int(m.now)-Time.get_ticks_msec()
	if carrying >= 0:
		_cancel()
	queue_redraw()


func complete(reason: String) -> void:
	waiting = false
	message = reason
	# The server publishes the new inventory before the corresponding result.
	# A rejected request must also release its preview. Never retry it forever.
	if _sent >= 0 and _wanted == _sent:
		_wanted = -1
	_sent = -1
	_flush_choice()
	if opened and wardrobe.viewport:
		wardrobe.refresh(self)
	queue_redraw()


func _choose(slot: int) -> void:
	if rev < 0 or slot == selected:
		return
	_wanted = slot
	_flush_choice()
	if opened and wardrobe.viewport:
		wardrobe.refresh(self)
	queue_redraw()


func _flush_choice() -> void:
	if waiting or _wanted < 0:
		return
	if _wanted == confirmed:
		_wanted = -1
		return
	_sent = _wanted
	request("select", {"slot":_sent})


func _cancel() -> void:
	carrying = -1
	drag = false
	amount = 0


func mining_level() -> int:
	return Contract.catalog.mining_xp.bsearch(mining_xp,false)


func level() -> int:
	return int(xp>=Contract.catalog.logging_level_one)


func _process(_delta: float) -> void:
	if opened and crafting:
		workshop.tick(self)
	if opened and crafting and Time.get_ticks_msec()-last_display>=150:
		last_display = Time.get_ticks_msec()
		queue_redraw()


func station(m: Dictionary) -> void:
	if station_id.is_empty() or m.id!=station_id:
		return
	if m.closed:
		station_id = ""
		if workshop.station.get("id")==m.id:
			workshop.station = {}
			if crafting:
				toggle()
		return
	workshop.clock_delta = int(m.now)-Time.get_ticks_msec()
	var fresh: bool = workshop.station.get("id","") != m.id
	workshop.station = m
	if fresh:
		workshop.reset()
		_tab(1)
	queue_redraw()


func close_station() -> void:
	if not station_id.is_empty():
		station_id = ""
		workshop.station = {}
		station_closed.emit()


func toggle() -> void:
	opened = not opened
	if not opened:
		workshop.reset()
		close_station()
		skills = false
		wardrobe.dragging = false
		crafting = false
	elif wardrobe.viewport:
		wardrobe.refresh(self)
	_cancel()
	message = ""
	hover = -1
	queue_redraw()


func hand() -> int:
	if selected == Contract.catalog.inventory.empty_hand or slots.is_empty() or slots[selected] == null:
		return 0
	return int(slots[selected].id)


func _origin() -> Vector2:
	return panel_origin()+Vector2(365,78)


func panel_origin() -> Vector2:
	return ((size-PANEL)*0.5).floor()


func _tab(index: int) -> void:
	if not opened:
		toggle()
	workshop.release()
	crafting = index==1
	skills = index==2
	wardrobe.dragging = false
	_cancel()
	hover = -1
	message = ""
	queue_redraw()


func _active() -> int:
	return 2 if skills else 1 if crafting else 0


func _tabs(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo:
		if opened and (event.is_action_pressed("ui_cancel") or event.physical_keycode==KEY_ESCAPE):
			toggle()
			return true
		for i in TABS.size():
			if event.is_action_pressed(TABS[i]):
				if opened and (i==0 or i==_active()):
					toggle()
				else:
					_tab(i)
				return true
		if opened and event.physical_keycode in [KEY_LEFT,KEY_RIGHT]:
			_tab(posmod(_active()+(1 if event.physical_keycode==KEY_RIGHT else -1),3))
			return true
	if opened and event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		if crafting:
			for i in 3:
				if Rect2(14+184*i,18,176,44).has_point(workshop.local(self)):
					_tab(i)
					return true
			return false
		var p := mouse()-panel_origin()
		if Rect2(878,8,134,60).has_point(p):
			toggle()
			return true
		for i in 3:
			if Rect2(8+i*290,8,290,60).has_point(p):
				_tab(i)
				return true
	return false


func _frame() -> void:
	var o := panel_origin()
	draw_rect(Rect2(Vector2.ZERO,size),Color("061512a6"))
	_box(o,PANEL,INK,1,EDGE,2)
	for i in 3:
		var p := o+Vector2(8+i*290,8)
		var active := i==_active()
		var over := Rect2(p,Vector2(290,60)).has_point(mouse())
		_box(p,Vector2(290,60),Color("30493b") if active or over else Color("10211f"),1,Color("475a4a"),1)
		draw_texture_rect(Contract.icon([89,85,83][i]),Rect2(p+Vector2(19,11),Vector2(38,38)),false)
		_text(p+Vector2(68,39),LABELS[i],22,GOLD if active else WHITE)
		_text(p+Vector2(215,37),Prefs.label(TABS[i]),16,MUTED,56,HORIZONTAL_ALIGNMENT_RIGHT)
		if active:
			draw_line(p+Vector2(0,59),p+Vector2(290,59),GOLD,3)
			var m := p+Vector2(145,59)
			draw_colored_polygon(PackedVector2Array([m+Vector2.UP*8,m+Vector2.RIGHT*8,m+Vector2.DOWN*8,m+Vector2.LEFT*8]),GOLD)
	_text(o+Vector2(880,45),"Schließen  ×",18,GOLD,129,HORIZONTAL_ALIGNMENT_CENTER)


func _pos(i: int) -> Vector2:
	var n := int(Contract.catalog.inventory.hotbar)
	if not opened:
		return Vector2(floorf(size.x * 0.5 - (n+1)*32) + i*PITCH, size.y-78)
	if i < n:
		return _origin() + Vector2(35+i*PITCH, 55)
	return _origin() + Vector2(35+(i%n)*PITCH, 161+floori(float(i-n)/n)*PITCH)


func _hit() -> int:
	if not opened:
		return -1
	var p := mouse()
	for i in slots.size():
		if Rect2(_pos(i), CELL).has_point(p):
			return i
	return -1


func request(kind: String, args: Dictionary) -> void:
	if waiting or rev < 0:
		return
	if kind=="use":
		station_id = args.target
	waiting = true
	message = ""
	args.rev = rev
	action.emit(kind, args)
	queue_redraw()


func handle(event: InputEvent) -> bool:
	if not workshop.station.is_empty():
		if event is InputEventKey and event.pressed and not event.echo and (event.is_action_pressed("inv") or event.is_action_pressed("ui_cancel") or event.physical_keycode==KEY_ESCAPE):
			toggle()
		else:
			workshop.handle(self,event)
		return true
	if _tabs(event):
		return true
	if opened and event is InputEventMouseMotion:
		queue_redraw()
	if skills:
		return true
	if opened and not crafting and wardrobe.viewport and wardrobe.handle(self,event,_origin()-Vector2(340,0)):
		return true
	if crafting:
		workshop.handle(self,event)
		return true
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.physical_keycode
		if key >= KEY_0 and key <= KEY_9:
			var to := int(Contract.catalog.inventory.empty_hand) if key == KEY_0 else key-KEY_1
			_choose(to)
			return true
		if event.is_action_pressed("drop"):
			var i := hover if opened else selected
			if i >= 0 and i < slots.size() and (opened or hand()) and slots[i] != null:
				request("drop", {"slot":i, "count":int(slots[i].n) if event.shift_pressed else 1})
			return true
	if not opened:
		if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var step := 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
			_choose(posmod(selected+step, int(Contract.catalog.inventory.hotbar)+1))
			return true
		return false
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		hover = _hit()
		queue_redraw()
	if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT] and not waiting:
		if event.pressed:
			_click(event.button_index == MOUSE_BUTTON_RIGHT, event.shift_pressed)
		elif drag:
			drag = false
			if hover >= 0 and hover != carrying:
				_place(false)
	return true


func _click(right: bool, shift: bool) -> void:
	message = ""
	if hover < 0 or hover == carrying:
		_cancel()
	elif carrying >= 0:
		_place(right)
	elif slots[hover] != null:
		if shift:
			request("shift", {"from":hover})
		else:
			carrying = hover
			amount = ceili(slots[hover].n * 0.5) if right else int(slots[hover].n)
			drag = true


func _place(single: bool) -> void:
	request("move", {"from":carrying, "to":hover, "count":1 if single else amount})
	_cancel()


func _box(p: Vector2, dimensions: Vector2, fill: Color, radius: int, edge := Color.TRANSPARENT, width := 0) -> void:
	radius = mini(radius,10) if opened else mini(radius,1)
	var key := [fill,radius,edge,width]
	if not boxes.has(key):
		var style := StyleBoxFlat.new()
		style.bg_color = fill
		style.border_color = edge
		style.set_border_width_all(width)
		style.set_corner_radius_all(radius)
		boxes[key] = style
	draw_style_box(boxes[key], Rect2(p, dimensions))


func _text(p: Vector2, text: String, px: int, tint := WHITE, length := -1, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(font, p, text, align, length, px, tint)


func _stack(p: Vector2, id: int, n: int) -> void:
	draw_texture_rect(Contract.icon(id), Rect2(p+Vector2(9,9), Vector2(42,42)), false)
	if n > 1:
		_box(p+Vector2(29,36), Vector2(28,21), INK, 6)
		_text(p+Vector2(29,52), str(n), 15, WHITE, 28, HORIZONTAL_ALIGNMENT_CENTER)


func _draw() -> void:
	if slots.is_empty():
		return
	if crafting:
		if workshop.station.is_empty():
			workshop.frame(self)
			for i in 3:
				workshop.button(self,Rect2(14+184*i,18,176,44),LABELS[i]+"   "+Prefs.label(TABS[i]),i==1)
		workshop.draw(self)
		return
	if opened:
		_frame()
	if skills:
		wardrobe.draw_skills(self)
		return
	var o := _origin()
	var hot := int(Contract.catalog.inventory.hotbar)
	if opened:
		wardrobe.draw(self,o-Vector2(340,0))
		draw_line(o+Vector2(5,16),o+Vector2(5,518),EDGE,1)
		_text(o+Vector2(35,40),"Schnellleiste",19,GOLD)
		_text(o+Vector2(390,40),"0   Freie Hände",16,MUTED,215,HORIZONTAL_ALIGNMENT_RIGHT)
		_text(o+Vector2(35,147),"Rucksack",19,GOLD)
		_text(o+Vector2(390,147),"%d / %d Plätze" % [slots.slice(hot).size()-slots.slice(hot).count(null),slots.size()-hot],16,MUTED,215,HORIZONTAL_ALIGNMENT_RIGHT)
		_box(o+Vector2(35,429),Vector2(571,79),Color("10211f"),1,EDGE,1)
		var focus := carrying if carrying >= 0 else hover
		if focus < 0:
			focus = selected if selected<hot else -1
		var title := "Gegenstand auswählen"
		var text := "Klicken oder ziehen   ·   Umschalt zum Verschieben"
		if focus >= 0 and slots[focus] != null:
			var item: Dictionary = Contract.items[int(slots[focus].id)]
			title = "%s     × %d" % [item.name, slots[focus].n]
			text = item.info
		if waiting or not message.is_empty():
			text = "Warte auf Bestätigung …" if waiting else message
		_text(o+Vector2(51,459),title,20,GOLD,540)
		_text(o+Vector2(51,489),text,16,WHITE,540)
		_text(o+Vector2(35,537),"Rechts   Teilen / einzeln     ·     Umschalt   Verschieben     ·     %s   Ablegen" % Prefs.label("drop"),15,MUTED)
	else:
		_box(_pos(0)-Vector2(6,6), Vector2((hot+1)*PITCH+7,71), Color("10211fea"), 16)
	for i in (slots.size() if opened else hot+1):
		var hands := not opened and i == hot
		var p := _pos(i)
		var chosen := (i == selected and (hands or i < hot)) or (opened and i == carrying)
		var fill := Color("365040") if chosen else Color("10211f")
		if i == hover:
			fill = Color("375547")
		_box(p, CELL, fill, 10, GOLD if chosen else Color("b59761") if hover == i else Color("475a4a"), 3 if chosen else 1)
		if hands:
			if injured:
				_box(p,CELL,Color("641f3c"),10,Color("ff7f73"),2)
			draw_texture_rect(HANDS,Rect2(p+Vector2(13,10), Vector2(38,38)),false,Color("ff5656") if injured else Color.WHITE)
		elif slots[i] != null:
			var n := int(slots[i].n) - (amount if carrying == i else 0)
			if n > 0:
				_stack(p,int(slots[i].id),n)
		if hands or i < hot:
			_text(p+Vector2(6,16), "0" if hands else str(i+1), 13, GOLD if chosen else WHITE)
	if opened and carrying >= 0:
		_stack(mouse()-Vector2(22,22), int(slots[carrying].id), amount)
