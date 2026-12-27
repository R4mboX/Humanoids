extends RefCounted
const W = preload("res://ui/workshop.gd")
const BOOK = preload("res://ui/art/journal.svg")
const LINK := Rect2(790,474,192,46)
var recipe := -1


func tab(bag,r: Rect2,active: bool) -> void:
	var tint := W.GOLD if active else W.WHITE
	if active:
		bag.draw_line(Vector2(r.position.x,59),Vector2(r.end.x,59),W.GOLD,2)
	bag.draw_texture_rect(BOOK,Rect2(r.position+Vector2(19,14),Vector2(30,30)),false,tint)
	bag._text(r.position+Vector2(56,35),tr("quest.book"),16,tint,127)


var selected := ""
var entries := {}


func handle(bag,event: InputEvent) -> void:
	if not event is InputEventMouseButton or not event.pressed or event.button_index!=MOUSE_BUTTON_LEFT:
		return
	var p: Vector2 = bag.local_mouse()
	for key in entries:
		if entries[key].has_point(p):
			selected = key
			bag.queue_redraw()
			return
	if recipe>=0 and LINK.has_point(p):
		bag._tab(1)
		bag.workshop.recipe = recipe
		bag.workshop.quantity = 1
		bag.workshop._update(bag)
		for i in bag.workshop.rows.size():
			if bag.workshop.rows[i].code==recipe:
				bag.workshop.scroll = maxi(0,i-4)


func _active(bag) -> Dictionary:
	for q in Contract.catalog.quests:
		if bag.quests.get(q.id,0)<q.goal:
			return q
	return {}


func _title(q: Dictionary) -> String:
	return tr("quest."+str(q.id)+".title").format({"goal":int(q.goal)})


func _data(bag,q: Dictionary) -> Dictionary:
	var count := int(bag.quests.get(q.id,0))
	var key := "quest."+str(q.id)
	var data := {"title":_title(q),"count":count,"goal":int(q.goal),
			"materials":[],"recipe":{},"tip":"","ratio":count/float(q.goal)}
	if q.has("research"):
		return _research(bag,q,data)
	var args := {"goal":int(q.goal)}
	if q.has("output"):
		data.icon = int(q.output)
		data.item = Contract.items[data.icon].name
		data.progress = tr(key+".progress").format(data)
		data.description = tr(key+".description").format(args)
		return data
	for r in Contract.catalog.recipes:
		if r.code!=q.recipe:
			continue
		data.recipe = r
		data.icon = int(r.out)
		data.item = Contract.items[data.icon].name
		for cost in r.cost:
			var part := _material(bag,cost)
			data.materials.append(part)
			var name = Contract.catalog.ids.find_key(cost[0])
			if name!=null:
				args[name] = part.need
		break
	if q.id=="workbench":
		var wood: Dictionary = data.materials[0]
		var missing := maxi(0,wood.need-wood.have)
		if bag.workshop.jobs.any(func(job): return job.recipe==q.recipe):
			data.tip = tr("quest.running")
		elif missing==0:
			data.tip = tr("quest.available").format({"key":Prefs.label("craft")})
		else:
			data.tip = tr_n(key+".tip",key+".tip.other",missing).format({"count":missing,"key":Prefs.label("use")})
	data.description = tr(key+".description").format(args)
	return data


func _material(bag,cost: Array) -> Dictionary:
	var id := int(cost[0])
	var have: int = bag.workshop._count(bag.slots,id)
	var need := int(cost[1])
	return {"id":id,"item":Contract.items[id].name,"have":have,"need":need,"ratio":minf(1,have/float(need))}


func _research(bag,q: Dictionary,data: Dictionary) -> Dictionary:
	for node in Contract.catalog.research:
		if node.id!=q.research:
			continue
		var cost: Array = node.cost[0]
		var minutes := int(node.duration_ms/60000.0)
		var key := "quest."+str(q.id)+".description"
		data.item = tr("research.node."+node.key+".title")
		data.icon = int(node.icon)
		data.description = tr_n(key,key+".other",minutes).format({"fish":int(cost[1]),"minutes":minutes})
		if bag.research.get("id")==q.research:
			data.progress = bag.lab.remaining(bag)
			var left: float = int(bag.research.end_ms)-Time.get_ticks_msec()-bag.workshop.clock_delta
			data.ratio = clampf(1-left/node.duration_ms,0,1)
		else:
			data.materials.append(_material(bag,cost))
		break
	return data


func _bar(canvas,p: Vector2,width: int,h: int,ratio: float) -> void:
	canvas.draw_line(p,p+Vector2.RIGHT*width,W.LINE,h)
	if ratio>0:
		canvas.draw_line(p,p+Vector2.RIGHT*width*ratio,W.GOLD,h)


func hud(m,bag) -> void:
	var q := _active(bag)
	if q.is_empty():
		return
	var data := _data(bag,q)
	m.draw_style_box(m.background,Rect2(198,0,323,62))
	m.draw_texture_rect(BOOK,Rect2(211,17,28,28),false,W.GOLD)
	m.draw_string(m.font,Vector2(249,25),data.title,HORIZONTAL_ALIGNMENT_LEFT,256,Lang.fit(m.font,data.title,16,252),W.WHITE)
	var labels := PackedStringArray()
	for part in data.materials:
		labels.append(tr("quest.material").format(part))
	var text: String = data.get("progress","  ·  ".join(labels))
	var width := 253
	if labels.size()<=1:
		width = clampi(ceili(m.font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x),120,205)
		var ratio: float = data.ratio if labels.is_empty() else data.materials[0].ratio
		_bar(m,Vector2(261+width,42),240-width,5,ratio)
	m.draw_string(m.font,Vector2(249,47),text,HORIZONTAL_ALIGNMENT_LEFT,width,Lang.fit(m.font,text,14,width),W.GOLD)


func draw(bag) -> void:
	recipe = -1
	entries.clear()
	var current := _active(bag)
	var done := []
	var chosen := current
	for q in Contract.catalog.quests:
		if bag.quests.get(q.id,0)>=q.goal:
			done.append(q)
			if q.id==selected:
				chosen = q
	if chosen.is_empty() and not done.is_empty():
		chosen = done.back()
	bag._box(Vector2(1,60),Vector2(297,478),W.BG,5,W.LINE,1)
	bag.draw_texture_rect(W.SKY,Rect2(2,458,294,79),false)
	bag._text(Vector2(27,139),tr("quest.book"),28,W.WHITE,251)
	bag._text(Vector2(28,186),tr("quest.current").to_upper(),14,W.DIM)
	if not current.is_empty():
		var active := _data(bag,current)
		entries[""] = Rect2(21,205,255,77)
		bag._box(Vector2(21,205),Vector2(255,77),W.ACTIVE,8,W.GOLD,1 if chosen==current else 0)
		bag.workshop.icon(bag,active.icon,Rect2(31,213,62,62))
		bag._text(Vector2(104,250),active.item,18,W.GOLD,165)
	else:
		bag._text(Vector2(28,246),tr("quest.complete"),18,W.GREEN,240)
	bag._text(Vector2(28,302),tr("quest.done"),16,W.DIM,207)
	bag._text(Vector2(235,302),str(done.size()),16,W.GOLD,35,HORIZONTAL_ALIGNMENT_RIGHT)
	for i in done.size():
		var id: String = done[i].id
		var rect := Rect2(20,314+i*35,256,35)
		entries[id] = rect
		if chosen.id==id:
			bag._box(rect.position,rect.size,W.WELL,5,W.GREEN,1)
		bag._text(rect.position+Vector2(8,23),_title(done[i]),14,W.GREEN,240)
	if chosen.is_empty():
		return
	var data := _data(bag,chosen)
	var finished: bool = data.count>=data.goal
	bag.draw_texture_rect(W.SKY,Rect2(298,60,720,166),false)
	bag.draw_rect(Rect2(298,60,720,166),Color("18162c88"))
	bag._text(Vector2(337,103),"◇   "+tr("quest.done" if finished else "quest.active").to_upper(),16,W.GOLD,400)
	bag.draw_multiline_string(bag.font,Vector2(337,143),data.title,HORIZONTAL_ALIGNMENT_LEFT,425,24,3,W.WHITE)
	bag.workshop.icon(bag,data.icon,Rect2(800,67,148,148))
	bag.draw_multiline_string(bag.font,Vector2(337,258),data.description,HORIZONTAL_ALIGNMENT_LEFT,642,16,3,W.WHITE)
	if not finished:
		if data.has("progress"):
			bag._text(Vector2(337,360),data.progress,18,W.GOLD,628)
			_bar(bag,Vector2(337,383),645,9,data.ratio)
		for i in data.materials.size():
			var part: Dictionary = data.materials[i]
			var y: int = 340+i*55+(26 if chosen.has("research") else 0)
			bag.workshop.icon(bag,part.id,Rect2(331,y-25,48,48))
			bag._text(Vector2(393,y),tr("quest.inventory").format(part),17,W.WHITE,400)
			bag._text(Vector2(804,y),"%d / %d"%[part.have,part.need],17,W.GOLD,178,HORIZONTAL_ALIGNMENT_RIGHT)
			_bar(bag,Vector2(393,y+15),589,7,part.ratio)
		bag.draw_multiline_string(bag.font,Vector2(337,403),data.tip,HORIZONTAL_ALIGNMENT_LEFT,642,14,2,W.DIM)
	bag.draw_line(Vector2(336,443),Vector2(982,443),W.LINE)
	bag._text(Vector2(337,503),"◇   "+tr("quest.goal").format(data),18,W.GREEN if finished else W.WHITE,438)
	if not finished and data.recipe.get("hand_ms",0)>0 and bag.lab.unlocked(bag,data.recipe):
		recipe = int(data.recipe.code)
		bag.workshop.button(bag,LINK,tr("quest.recipe"),true)
