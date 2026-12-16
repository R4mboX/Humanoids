extends RefCounted

const Figure = preload("res://world/figure.gd")
const GOLD := Color("f4cf84")
const INK := Color("192e2a")
const MUTED := Color("b4c6b6")
const FRAME := Rect2(18,73,203,291)
var viewport: SubViewport
var figure: Figure
var camera: Camera3D
var dragging := false
var previous := 0.0


func refresh(bag) -> void:
	if not viewport:
		viewport = SubViewport.new()
		viewport.size = Vector2i(FRAME.size*2)
		viewport.world_3d = World3D.new()
		viewport.transparent_bg = true
		viewport.msaa_3d = Viewport.MSAA_2X
		bag.add_child(viewport)
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color.TRANSPARENT
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color("e1e9ff")
		env.ambient_light_energy = 0.66
		viewport.world_3d.environment = env
		camera = Camera3D.new()
		viewport.add_child(camera)
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = 2.19
		camera.position = Vector3(0,1.42,-3.6)
		camera.look_at(Vector3(0,0.94,0))
		var sun := DirectionalLight3D.new()
		viewport.add_child(sun)
		sun.rotation_degrees = Vector3(-38,144,0)
		sun.light_energy = 0.79
		figure = Figure.new()
		viewport.add_child(figure)
		figure.setup(bag.nickname,false)
		figure.rotation.y = -0.34
		figure.arms[0].rotation.z = -0.09
		figure.arms[1].rotation.z = 0.09
	figure.dress(bag.gear)
	figure.carried.equip(bag.hand())
	figure.arms[1].rotation.x = (figure.carried.ROD_ARM if bag.hand()==Contract.catalog.ids.rod else 0.63) if bag.hand() else 0.0
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _slot(i: int) -> Vector2:
	return Vector2(240,78+i*73)


func _piece(slot: int,id: int):
	for a in Contract.catalog.armor:
		if a.slot==slot and a.id==id:
			return a
	return null


func _maximum() -> int:
	var best := [0,0,0,0]
	for a in Contract.catalog.armor:
		best[int(a.slot)] = maxi(best[int(a.slot)],a.points)
	return best.reduce(func(x,y): return x+y)


func _place(bag, i: int) -> void:
	var remove: bool = bag.gear[i]!=null
	var index := -1
	if remove:
		index = bag.slots.find(null)
	else:
		for j in bag.slots.size():
			if bag.slots[j] and _piece(i,bag.slots[j].id)!=null and (bag.carrying<0 or bag.carrying==j):
				index = j
				break
	bag._cancel()
	if index < 0:
		bag.complete("Kein Platz im Inventar." if remove else "Dieses Teil fehlt im Inventar.")
	else:
		bag.request("equip",{"slot":i,"place":index,"remove":remove})


func handle(bag,event: InputEvent,o: Vector2) -> bool:
	var p: Vector2 = bag.mouse()-o
	if event is InputEventMouseMotion and dragging:
		figure.rotation.y += (p.x-previous)*0.022
		previous = p.x
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		bag.queue_redraw()
		return true
	if not event is InputEventMouseButton:
		return false
	if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		if dragging:
			dragging = false
			return true
		if bag.drag and p.x<325:
			for i in 4:
				if Rect2(_slot(i),bag.CELL).has_point(p):
					_place(bag,i)
					return true
	if not event.pressed or p.x>=325 or bag.waiting:
		return false
	if FRAME.has_point(p):
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			camera.size = clampf(camera.size*(0.88 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1.14),1.18,2.7)
			camera.position.y = 1.42+maxf(0,2.15-camera.size)*0.31
			viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
			bag.queue_redraw()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			dragging = true
			previous = p.x
		return true
	if event.button_index != MOUSE_BUTTON_LEFT:
		return false
	for i in 4:
		if Rect2(_slot(i),bag.CELL).has_point(p):
			_place(bag,i)
			return true
	for i in 2:
		if Rect2(18+148*i,418,140,43).has_point(p):
			bag.request("equip_all",{"remove":i==1})
			return true
	if Rect2(18,472,288,40).has_point(p):
		bag._tab(2)
		bag.queue_redraw()
		return true
	return false


func draw(bag,o: Vector2) -> void:
	if not viewport:
		refresh(bag)
	bag._box(o,Vector2(325,528),INK,1)
	bag._text(o+Vector2(21,48),"Ausrüstung",24)
	bag._text(o+Vector2(219,46),"%d / %d" % [bag.armor,_maximum()],20,GOLD,78,HORIZONTAL_ALIGNMENT_RIGHT)
	bag._box(o+FRAME.position,FRAME.size,Color("10211f"),16)
	bag.draw_circle(o+Vector2(119,208),90,Color("233b33"))
	bag.draw_texture_rect(viewport.get_texture(),Rect2(o+FRAME.position,FRAME.size),false)
	for i in 4:
		var p := o+_slot(i)
		var equipped: bool = bag.gear[i]!=null
		var piece: Dictionary = _piece(i,bag.gear[i].id) if equipped else Contract.catalog.armor[i]
		var tint := Color.WHITE if equipped else Color("ffffff4c")
		var active := Rect2(p,bag.CELL).has_point(bag.mouse())
		bag._box(p,bag.CELL,Color("364e39") if active else Color("10211f"),10,GOLD if equipped else MUTED,2 if equipped else 0)
		bag.draw_texture_rect(Contract.icon(int(piece.id)),Rect2(p+Vector2(7,7),Vector2(45,45)),false,tint)
		bag._text(p+Vector2(37,54),"+%d" % piece.points,13,GOLD if equipped else MUTED)
	bag._text(o+Vector2(18,392),"Ziehen zum Drehen   ·   Mausrad für Zoom",14,MUTED,288,HORIZONTAL_ALIGNMENT_CENTER)
	for i in 2:
		var p := o+Vector2(18+148*i,418)
		var over := Rect2(p,Vector2(140,43)).has_point(bag.mouse())
		bag._box(p,Vector2(140,43),Color("365040") if over else Color("30493b"),10)
		bag._text(p+Vector2(0,27),"Alle anlegen" if i==0 else "Alle ablegen",16,GOLD,140,HORIZONTAL_ALIGNMENT_CENTER)
	bag._text(o+Vector2(20,497),Prefs.label("skills")+"    Holzfällen   ·   Stufe %d" % bag.level(),17,MUTED,285,HORIZONTAL_ALIGNMENT_CENTER)


func _skill(bag, o: Vector2, id: int, title: String, level: int, xp: int, goal: int) -> void:
	bag._box(o,Vector2(307,468),Color("122621"),1,bag.EDGE,1)
	bag.draw_texture_rect(Contract.icon(id),Rect2(o+Vector2(14,18),Vector2(64,64)),false)
	bag._text(o+Vector2(86,55),title,24)
	bag._text(o+Vector2(26,104),"Stufe %d"%level,19,GOLD)
	var points := "%d / %d EP"%[xp,goal] if goal else "%d EP"%xp
	bag._text(o+Vector2(104,104),points,19,GOLD,176,HORIZONTAL_ALIGNMENT_RIGHT)
	bag._box(o+Vector2(32,124),Vector2(243,11),Color("233b33"),2)
	var ratio := minf(1,xp/float(goal)) if goal else 1.0
	if ratio>0:
		bag._box(o+Vector2(32,124),Vector2(243*ratio,11),Color("97e6b6"),2)
	var next := "Noch %d EP bis Stufe %d"%[goal-xp,level+1] if goal>xp else "Höchste Stufe erreicht"
	bag._text(o+Vector2(26,162),next,16,MUTED)


func draw_skills(bag) -> void:
	var o: Vector2 = bag.panel_origin()+Vector2(30,119)
	_skill(bag,o,Contract.catalog.ids.axe,"Holzfällen",bag.level(),bag.xp,Contract.catalog.logging_level_one)
	bag._text(o+Vector2(24,215),"1 EP pro Stammabschnitt",16)
	bag._text(o+Vector2(24,261),"Stufe 1   ·   Holzrüstung",17,GOLD)
	for i in 4:
		var id: int = Contract.catalog.armor[i].id
		bag.draw_texture_rect(Contract.icon(id),Rect2(o+Vector2(18+i*68,293),Vector2(63,63)),false)
	o.x += 323
	var levels: Array = Contract.catalog.fishing_xp
	var level: int = mini(bag.fishing_level,levels.size())
	_skill(bag,o,Contract.catalog.ids.rod,"Angeln",level,bag.fishing_xp,levels[level] if level<levels.size() else 0)
	bag._text(o+Vector2(24,215),"1 EP pro gefangenem Fisch",16)
	bag._text(o+Vector2(24,261),"Fangbereich pro Stufe",17,GOLD)
	var heights: Array = Contract.catalog.fishing_height
	for i in heights.size():
		var p := o+Vector2(19+i*55,295)
		var h := float(heights[i])*90
		bag._box(p,Vector2(49,112),Color("193b42"),2,GOLD,2 if i==level else 0)
		bag._box(p+Vector2(10,46-h/2),Vector2(29,h),Color("9adc46") if i<=level else Color("4a6957"),1)
		bag._text(p+Vector2(0,95),str(i),15,GOLD if i==level else MUTED,49,HORIZONTAL_ALIGNMENT_CENTER)
	o.x += 323
	level = bag.mining_level()
	levels = Contract.catalog.mining_xp
	var base := int(levels[level-1]) if level>0 else 0
	_skill(bag,o,111,"Bergbau",level,bag.mining_xp-base if level<3 else bag.mining_xp,int(levels[level])-base if level<3 else 0)
	for i in 4:
		bag._text(o+Vector2(24,215+i*28),"%d EP   ·   %s"%[i+1,["Fels, Lehm, Dolomit","Kohleerz","Kupfererz","Eisenerz"][i]],16)
	bag._text(o+Vector2(24,365),"Stufe 2   ·   Eisenwerkzeuge",17,GOLD if level>=2 else MUTED)
	bag._text(o+Vector2(24,402),"Stufe 3   ·   Eisenrüstung",17,GOLD if level>=3 else MUTED)
