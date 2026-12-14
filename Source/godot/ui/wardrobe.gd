extends RefCounted

const Figure = preload("res://world/figure.gd")
const GOLD := Color("ffda8b")
const INK := Color("1d2039")
const MUTED := Color("b1bbd4")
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
	figure.arms[1].rotation.x = 0.63 if bag.hand() else 0.0
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _slot(i: int) -> Vector2:
	return Vector2(240,78+i*73)


func _place(bag, i: int) -> void:
	var remove: bool = bag.gear[i]!=null
	var index := -1
	if remove:
		index = bag.slots.find(null)
	else:
		var id: int = Contract.catalog.armor[i].id
		for j in bag.slots.size():
			if bag.slots[j] and bag.slots[j].id==id and (bag.carrying<0 or bag.carrying==j):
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
		bag.skills = true
		bag.queue_redraw()
		return true
	return false


func draw(bag,o: Vector2) -> void:
	if not viewport:
		refresh(bag)
	bag._box(o,Vector2(325,528),INK,25,Color("626486"),2)
	bag._text(o+Vector2(21,48),"Ausrüstung",24)
	bag._text(o+Vector2(219,46),"%d / 6" % bag.armor,20,GOLD,78,HORIZONTAL_ALIGNMENT_RIGHT)
	bag._box(o+FRAME.position,FRAME.size,Color("313750"),16)
	bag.draw_circle(o+Vector2(119,208),90,Color("444661"))
	bag.draw_texture_rect(viewport.get_texture(),Rect2(o+FRAME.position,FRAME.size),false)
	for i in 4:
		var p := o+_slot(i)
		var equipped: bool = bag.gear[i]!=null
		var tint := Color.WHITE if equipped else Color("ffffff4c")
		var active := Rect2(p,bag.CELL).has_point(bag.mouse())
		bag._box(p,bag.CELL,Color("424461") if active else Color("313651"),10,GOLD if equipped else MUTED,2 if equipped else 0)
		bag.draw_texture_rect(Contract.icon(int(Contract.catalog.armor[i].id)),Rect2(p+Vector2(7,7),Vector2(45,45)),false,tint)
		bag._text(p+Vector2(37,54),"+%d" % Contract.catalog.armor[i].points,13,GOLD if equipped else MUTED)
	bag._text(o+Vector2(18,392),"Ziehen zum Drehen   ·   Mausrad für Zoom",14,MUTED,288,HORIZONTAL_ALIGNMENT_CENTER)
	for i in 2:
		var p := o+Vector2(18+148*i,418)
		var over := Rect2(p,Vector2(140,43)).has_point(bag.mouse())
		bag._box(p,Vector2(140,43),Color("565273") if over else Color("363755"),10)
		bag._text(p+Vector2(0,27),"Alle anlegen" if i==0 else "Alle ablegen",16,GOLD,140,HORIZONTAL_ALIGNMENT_CENTER)
	bag._text(o+Vector2(20,497),Prefs.label("skills")+"    Holzfällen   ·   Stufe %d" % bag.level(),17,MUTED,285,HORIZONTAL_ALIGNMENT_CENTER)


func draw_skills(bag) -> void:
	var o: Vector2 = (bag.size*0.5-Vector2(310,219)).floor()
	bag.draw_rect(Rect2(Vector2.ZERO,bag.size),Color("10162d99"))
	bag._box(o,Vector2(620,438),INK,25,Color("626486"),2)
	bag.draw_texture_rect(Contract.icon(int(Contract.catalog.ids.axe)),Rect2(o+Vector2(31,28),Vector2(75,75)),false)
	bag._text(o+Vector2(121,57),"Holzfällen",30)
	bag._text(o+Vector2(122,89),"Stufe %d" % bag.level(),20,GOLD)
	bag._text(o+Vector2(564,53),"×",28,GOLD)
	var limit: int = Contract.catalog.logging_level_one
	bag._text(o+Vector2(393,89),"%d / %d EP" % [bag.xp,limit],20,GOLD,183,HORIZONTAL_ALIGNMENT_RIGHT)
	bag._box(o+Vector2(40,123),Vector2(540,11),Color("444661"),6)
	if bag.xp>0:
		bag._box(o+Vector2(40,123),Vector2(540*minf(1,bag.xp/float(limit)),11),Color("97e6b6"),6)
	bag._text(o+Vector2(40,168),"Jeder zerlegte Stammabschnitt bringt einen Punkt.",18)
	bag._text(o+Vector2(40,222),"An der Werkbank freigeschaltet" if bag.level() else "Ab Stufe 1 an der Werkbank",20,GOLD)
	for i in 4:
		var p := o+Vector2(40+i*137,243)
		bag._box(p,Vector2(126,107),Color("313651"),12)
		var id: int = Contract.catalog.armor[i].id
		bag.draw_texture_rect(Contract.icon(id),Rect2(p+Vector2(29,6),Vector2(68,68)),false)
		bag._text(p+Vector2(0,94),Contract.items[id].name.trim_suffix(" (Holz)"),15,MUTED,126,HORIZONTAL_ALIGNMENT_CENTER)
	bag._text(o+Vector2(40,400),"%s   Schließen      ·      %s   Ausrüstung" % [Prefs.label("skills"),Prefs.label("inv")],17,MUTED)
