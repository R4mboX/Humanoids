extends Control
## A held stack is a local selection. Only a confirmed destination changes a slot.

signal station_closed
signal action(kind: String, args: Dictionary)
const HANDS := preload("res://ui/items/hands.svg")
const INK := Color("192e2a")
const GOLD := Color("ffcb80")
const WHITE := Color("fff3dc")
const MUTED := Color("cdc7dc")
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
var research := {}
var last_display := 0
var journal := preload("res://ui/journal.gd").new()
var quests := {}
var book := false
var lab := preload("res://ui/research.gd").new()
var researched := []
var lab_open := false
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
const SLOT := Vector2(61,58)
const EDGE := Color("48445e")
const TABS := ["inv","craft","skills"]
const LABELS := ["inventory.bag","inventory.craft","inventory.skills"]


func mouse() -> Vector2:
	return pointer.point if pointer and pointer.enabled else get_viewport().get_mouse_position()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_WM_WINDOW_FOCUS_OUT,NOTIFICATION_WM_MOUSE_EXIT] and workshop:
		workshop.release()
		wardrobe.piece_drag = -1
		wardrobe.dragging = false


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	font.base_font = preload("res://ui/art/manrope.ttf")
	font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"):640}
	resized.connect(queue_redraw)


func receive(m: Dictionary) -> void:
	if m.rev < rev or m.slots.size() != Contract.catalog.inventory.slots:
		return
	if not workshop.held.is_empty() and m.rev!=rev:
		workshop.release()
	confirmed = int(m.selected)
	rev = int(m.rev)
	quests = m.get("quests",{})
	researched = m.get("researched",[])
	slots = m.slots
	xp = int(m.xp)
	mining_xp = int(m.get("mining_xp",0))
	if not research.is_empty() and research.id in researched and lab.selected==research.id:
		lab.selected = ""
	research = m.research if m.get("research")!=null else {}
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
	if opened and (crafting or ((book or lab_open) and not research.is_empty())) and Time.get_ticks_msec()-last_display>=150:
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
	if not workshop.held.is_empty() and m.rev!=workshop.held.bench_rev:
		workshop.release()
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
	book = false
	lab_open = false
	opened = not opened
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if opened else CanvasItem.TEXTURE_FILTER_NEAREST
	if not opened:
		workshop.reset()
		close_station()
		skills = false
		wardrobe.dragging = false
		wardrobe.piece_drag = -1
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


func local_mouse() -> Vector2:
	return workshop.local(self)


func _tab(index: int) -> void:
	if not opened:
		toggle()
	workshop.release()
	crafting = index==1
	skills = index==2
	book = index==3
	if book:
		journal.selected = ""
	wardrobe.dragging = false
	wardrobe.piece_drag = -1
	_cancel()
	hover = -1
	message = ""
	queue_redraw()


func _active() -> int:
	return 3 if book else 2 if skills else 1 if crafting else 0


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
			_tab(posmod(_active()+(1 if event.physical_keycode==KEY_RIGHT else -1),4))
			return true
	if opened and event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		var p := local_mouse()
		if workshop.BAG_CLOSE.has_point(p):
			toggle()
			return true
		for i in 4:
			if _tab_rect(i).has_point(p):
				_tab(i)
				return true
	return false


func _tab_rect(i: int) -> Rect2:
	return Rect2([1,169,353,556][i],1,[168,184,203,176][i],58)


func _frame() -> void:
	workshop.frame(self)
	var p := local_mouse()
	for i in 4:
		var r := _tab_rect(i)
		var active := i==_active()
		var tint := GOLD if active else MUTED
		if active or r.has_point(p):
			_box(r.position,r.size,Color("52405388"),1)
		if i==3:
			journal.tab(self,r,active)
			continue
		workshop.icon(self,[125,85,122][i],Rect2(r.position+Vector2(16,12),Vector2(34,34)))
		var key := Prefs.label(TABS[i])
		var w := clampf(font.get_string_size(key,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x+11,23,68)
		var k := Vector2(r.end.x-w-18,20)
		_text(r.position+Vector2(56,35),tr(LABELS[i]),16 if w<35 else 13,tint,int(k.x-r.position.x-62))
		_box(k,Vector2(w,19),workshop.WELL,3,Color("766b83"),1)
		_text(k+Vector2(0,14),key,12,tint,int(w),HORIZONTAL_ALIGNMENT_CENTER)
		if active:
			draw_line(Vector2(r.position.x,59),Vector2(r.end.x,59),GOLD,2)
			var m := Vector2(r.get_center().x,59)
			draw_colored_polygon(PackedVector2Array([m+Vector2.UP*6,m+Vector2.RIGHT*6,m+Vector2.LEFT*6]),GOLD)


func _pos(i: int) -> Vector2:
	var n := int(Contract.catalog.inventory.hotbar)
	if not opened:
		return Vector2(floorf(size.x * 0.5 - (n+1)*32) + i*PITCH, size.y-78)
	if i<n:
		return Vector2(396+i*67.5,106)
	return Vector2(396+(i%n)*67.5,209+floori(float(i-n)/n)*64)


func _hit() -> int:
	if not opened:
		return -1
	var p := local_mouse()
	for i in slots.size():
		if Rect2(_pos(i),SLOT).has_point(p):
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
	if lab_open:
		if event.is_action_pressed("inv") or event.is_action_pressed("ui_cancel"):
			toggle()
		else:
			lab.handle(self,event)
		return true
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
	if book:
		journal.handle(self,event)
		return true
	if skills:
		return true
	if opened and not crafting and wardrobe.viewport and wardrobe.handle(self,event):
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
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT and Rect2(889,65,120,36).has_point(local_mouse()):
		_choose(int(Contract.catalog.inventory.empty_hand))
		return true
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
	draw_string(font, p, text, align, length, Lang.fit(font,text,px,length), tint)


func _stack(p: Vector2, id: int, n: int) -> void:
	draw_texture_rect(Contract.icon(id), Rect2(p+Vector2(9,9), Vector2(42,42)), false)
	if n > 1:
		_box(p+Vector2(29,36), Vector2(28,21), INK, 6)
		_text(p+Vector2(29,52), str(n), 15, WHITE, 28, HORIZONTAL_ALIGNMENT_CENTER)


func _draw() -> void:
	if slots.is_empty():
		return
	if lab_open:
		lab.draw(self)
		return
	var hot := int(Contract.catalog.inventory.hotbar)
	if opened:
		if workshop.station.is_empty():
			_frame()
		if crafting:
			workshop.draw(self)
		elif book:
			journal.draw(self)
		elif skills:
			wardrobe.draw_skills(self)
		else:
			wardrobe.draw(self)
			_draw_bag(hot)
		return
	_box(_pos(0)-Vector2(6,6), Vector2((hot+1)*PITCH+7,71), Color("10211fea"), 16)
	for i in hot+1:
		var hands := i == hot
		var p := _pos(i)
		var chosen := i == selected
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
		_text(p+Vector2(6,16), "0" if hands else str(i+1), 13, GOLD if chosen else WHITE)


func _draw_bag(hot: int) -> void:
	var p := local_mouse()
	_text(Vector2(396,92),tr("inventory.belt"),16)
	var hands := selected==hot or Rect2(889,65,120,36).has_point(p)
	_box(Vector2(894,76),Vector2(19,19),workshop.WELL,3,GOLD if hands else EDGE,1)
	_text(Vector2(899,90),"0",13,GOLD if hands else MUTED)
	_text(Vector2(919,90),tr("inventory.hands"),14,GOLD if hands else MUTED)
	_text(Vector2(396,194),tr("inventory.backpack"),16)
	_text(Vector2(896,194),"%d / %d"%[slots.size()-hot-slots.slice(hot).count(null),slots.size()-hot],13,MUTED,104,HORIZONTAL_ALIGNMENT_RIGHT)
	for i in slots.size():
		var r := Rect2(_pos(i),SLOT)
		var active := (i==selected and i<hot) or i==carrying
		_box(r.position,r.size,workshop.ACTIVE if active or i==hover else workshop.WELL,5,GOLD if active or i==hover else EDGE,2 if active else 1)
		if slots[i]!=null:
			var n := int(slots[i].n)-(amount if i==carrying else 0)
			if n>0:
				workshop.icon(self,slots[i].id,Rect2(r.position+Vector2(7,6),Vector2(47,47)),n)
		if i<hot:
			_text(r.position+Vector2(5,14),str(i+1),11,WHITE)
	draw_line(Vector2(396,473),Vector2(1000,473),EDGE)
	var focus := carrying if carrying>=0 else hover
	if focus<0 or slots[focus]==null:
		focus = selected if selected<hot else -1
	var stack = slots[focus] if focus>=0 else null
	for i in gear.size():
		if Rect2(wardrobe._slot(i),wardrobe.GEAR).has_point(p) and gear[i]!=null:
			stack = gear[i]
	if stack!=null:
		var item: Dictionary = Contract.items[int(stack.id)]
		workshop.icon(self,stack.id,Rect2(396,481,48,48))
		_text(Vector2(452,498),item.name,15,GOLD,540)
		_text(Vector2(452,520),message if message else item.info.format({"key":Prefs.label("rotate")}),13,WHITE,540)
	else:
		_text(Vector2(396,510),message if message else tr("inventory.hands") if selected==hot else tr("inventory.select"),16,MUTED,590)
	if carrying>=0:
		workshop.icon(self,slots[carrying].id,Rect2(p-Vector2(25,25),Vector2(50,50)),amount)
	elif wardrobe.piece_drag>=0 and gear[wardrobe.piece_drag]!=null:
		workshop.icon(self,gear[wardrobe.piece_drag].id,Rect2(p-Vector2(25,25),Vector2(50,50)))
