extends RefCounted

const Figure = preload("res://world/figure.gd")
const GOLD := Color("ffcb80")
const MUTED := Color("cdc7dc")
const FRAME := Rect2(18,108,250,353)
const GEAR := Vector2(74,74)
var piece_drag := -1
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
		camera.size = 2.35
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
	return Vector2(282,108+i*93)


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


func _place(bag,i: int,destination:=-1) -> void:
	var remove: bool = bag.gear[i]!=null and bag.carrying<0
	var index := destination
	if remove and destination<0:
		index = bag.slots.find(null)
	elif not remove:
		for j in bag.slots.size():
			if bag.slots[j] and _piece(i,bag.slots[j].id)!=null and (bag.carrying<0 or bag.carrying==j):
				index = j
				break
	bag._cancel()
	if index<0:
		bag.complete(tr("wardrobe.full") if remove else tr("wardrobe.missing"))
	else:
		bag.request("equip",{"slot":i,"place":index,"remove":remove})


func _all(i: int) -> Rect2:
	return Rect2(18+174*i,491,165,33)


func handle(bag,event: InputEvent) -> bool:
	var p: Vector2 = bag.local_mouse()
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
		if piece_drag>=0:
			var source := piece_drag
			piece_drag = -1
			var target: int = bag._hit()
			if target>=0 or Rect2(_slot(source),GEAR).has_point(p):
				_place(bag,source,target)
			bag.queue_redraw()
			return true
		if bag.drag:
			for i in 4:
				if Rect2(_slot(i),GEAR).has_point(p):
					_place(bag,i)
					return true
	if not event.pressed or p.x>=375 or bag.waiting:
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
		if Rect2(_slot(i),GEAR).has_point(p):
			if bag.carrying<0 and bag.gear[i]!=null:
				piece_drag = i
			else:
				_place(bag,i)
			return true
	for i in 2:
		if _all(i).has_point(p):
			bag.request("equip_all",{"remove":i==1})
			return true
	return false


func draw(bag) -> void:
	if not viewport:
		refresh(bag)
	var ui = bag.workshop
	var mouse: Vector2 = bag.local_mouse()
	bag.draw_line(Vector2(376,60),Vector2(376,539),ui.LINE)
	bag._text(Vector2(18,92),tr("wardrobe.title"),16)
	var max_points := _maximum()
	var shield := PackedVector2Array([Vector2(285,75),Vector2(293,78),Vector2(293,87),Vector2(285,93),Vector2(277,87),Vector2(277,78),Vector2(285,75)])
	bag.draw_polyline(shield,GOLD,1.5,true)
	bag.draw_line(Vector2(285,79),Vector2(285,89),GOLD,1.5,true)
	bag._text(Vector2(244,92),"%d / %d"%[bag.armor,max_points],14,GOLD,113,HORIZONTAL_ALIGNMENT_RIGHT)
	bag._box(FRAME.position,FRAME.size,ui.WELL,7,ui.LINE,1)
	for i in 12:
		bag.draw_circle(FRAME.get_center(),123-i*4,Color("ffab6e09"),true,-1,true)
	for dot in [Vector2(61,189),Vector2(217,377),Vector2(238,229),Vector2(64,345)]:
		bag.draw_line(dot-Vector2(2,0),dot+Vector2(2,0),GOLD,1)
		bag.draw_line(dot-Vector2(0,3),dot+Vector2(0,3),GOLD,1)
	var shadow := Transform2D(0,Vector2(143,432)).scaled_local(Vector2(1.0,0.12))
	bag.draw_set_transform_matrix(Transform2D(0,ui.origin(bag)).scaled_local(Vector2.ONE*ui.zoom(bag))*shadow)
	bag.draw_circle(Vector2.ZERO,87,Color("100f2280"))
	bag.draw_set_transform(ui.origin(bag),0,Vector2.ONE*ui.zoom(bag))
	bag.draw_texture_rect(viewport.get_texture(),FRAME,false)
	bag._text(Vector2(31,448),"↻",24,MUTED)
	for i in 4:
		var p := _slot(i)
		var equipped: bool = bag.gear[i]!=null
		var piece: Dictionary = _piece(i,bag.gear[i].id) if equipped else Contract.catalog.armor[i]
		var active := Rect2(p,GEAR).has_point(mouse)
		bag._box(p,GEAR,ui.ACTIVE if active else ui.WELL,6,GOLD if equipped or active else ui.LINE,1)
		bag.draw_texture_rect(Contract.icon(int(piece.id)),Rect2(p+Vector2(11,11),Vector2(52,52)),false,Color.WHITE if equipped else Color("ffffff50"))
		if equipped:
			bag._box(p+Vector2(46,55),Vector2(26,18),ui.WELL,3)
			bag._text(p+Vector2(49,69),"+%d"%piece.points,13,GOLD)
	var pitch := 343.0/max_points
	for i in max_points:
		bag._box(Vector2(18+pitch*i,474),Vector2(pitch-4,6),GOLD if i<bag.armor else ui.LINE,2)
	for i in 2:
		ui.button(bag,_all(i),tr("wardrobe.equip") if i==0 else tr("wardrobe.remove"),i==0)


func _skill(bag,x: int,id: int,title: String,level: int,xp: int,goal: int,source: String) -> void:
	var ui = bag.workshop
	ui.icon(bag,id,Rect2(x+113,81,72,72))
	bag._text(Vector2(x,188),title,21,ui.WHITE,296,HORIZONTAL_ALIGNMENT_CENTER)
	bag._text(Vector2(x,222),tr("wardrobe.level").format({"level":int(level)}),16,GOLD)
	var points := tr("wardrobe.points").format({"xp":int(xp),"goal":int(goal)}) if goal else tr("wardrobe.xp").format({"xp":xp})
	bag._text(Vector2(x+90,222),points,16,MUTED,206,HORIZONTAL_ALIGNMENT_RIGHT)
	bag._box(Vector2(x,238),Vector2(296,8),ui.LINE,3)
	var ratio := minf(1,xp/float(goal)) if goal else 1.0
	if ratio>0:
		bag._box(Vector2(x,238),Vector2(296*ratio,8),GOLD,3)
	var next := tr("wardrobe.next").format({"xp":int(goal-xp),"level":int(level+1)}) if goal else tr("wardrobe.max")
	bag._text(Vector2(x,273),next,15,MUTED,296)
	bag.draw_line(Vector2(x,295),Vector2(x+296,295),ui.LINE)
	bag._text(Vector2(x,326),source,15,ui.WHITE,296)


func _unlock(bag,x: int,y: int,label: String,ids: Array,unlocked: bool) -> void:
	var ui = bag.workshop
	bag._text(Vector2(x,y),label,16,ui.GREEN if unlocked else GOLD,296)
	for i in ids.size():
		var p := Vector2(x+i*64,y+12)
		bag._box(p,Vector2(58,58),ui.WELL,4)
		bag.draw_texture_rect(Contract.icon(ids[i]),Rect2(p+Vector2(5,5),Vector2(48,48)),false,Color.WHITE if unlocked else Color("b2aebe99"))


func draw_skills(bag) -> void:
	var ui = bag.workshop
	var c := Contract.catalog
	bag.draw_line(Vector2(510,60),Vector2(510,539),ui.LINE)
	_skill(bag,107,c.ids.axe,tr("wardrobe.logging"),bag.level(),bag.xp,c.logging_level_one if bag.level()==0 else 0,tr("wardrobe.log_gain"))
	var armor: Array = c.armor.map(func(a): return int(a.id))
	_unlock(bag,107,360,tr("wardrobe.wood_armor"),armor.slice(0,4),bag.level()>=1)
	var level: int = bag.mining_level()
	var levels: Array = c.mining_xp
	var base := int(levels[level-1]) if level>0 else 0
	var last := level>=levels.size()
	_skill(bag,617,111,tr("wardrobe.mining"),level,bag.mining_xp if last else bag.mining_xp-base,0 if last else int(levels[level])-base,tr("wardrobe.mining_gain"))
	var tools: Array = []
	for r in c.recipes:
		if r.get("mining",0)==2:
			tools.append(int(r.out))
	_unlock(bag,617,360,tr("wardrobe.tools"),tools,level>=2)
	_unlock(bag,617,450,tr("wardrobe.armor"),armor.slice(4),level>=3)
