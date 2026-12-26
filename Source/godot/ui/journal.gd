extends RefCounted
const W = preload("res://ui/workshop.gd")
const BOOK = preload("res://ui/art/journal.svg")
const LINK := Rect2(790,517,192,52)
var recipe := -1


func tab(bag,r: Rect2,active: bool) -> void:
	var tint := W.BG if active else W.DIM
	if active:
		bag._box(r.position+Vector2(4,14),r.size-Vector2(8,28),W.GOLD,7)
	bag.draw_texture_rect(BOOK,Rect2(r.position+Vector2(19,24),Vector2(30,30)),false,tint)
	bag._text(r.position+Vector2(59,46),tr("quest.book"),18,tint,127)


func handle(bag,event: InputEvent) -> void:
	if recipe>=0 and event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT and LINK.has_point(bag.local_mouse()):
		bag._tab(1)
		bag.workshop.recipe = recipe
		bag.workshop.quantity = 1
		bag.workshop._update(bag)
		for i in bag.workshop.rows.size():
			if bag.workshop.rows[i].code==recipe:
				bag.workshop.scroll = maxi(0,i-4)


func _data(bag) -> Dictionary:
	for q in Contract.catalog.quests:
		var count := int(bag.quests.get(q.id,0))
		if count>=q.goal:
			continue
		for r in Contract.catalog.recipes:
			if r.code!=q.recipe:
				continue
			var id := int(r.cost[0][0])
			var have: int = bag.workshop._count(bag.slots,id)
			var need := int(r.cost[0][1])
			return {"quest":q,"recipe":r,"title":tr("quest."+q.id+".title"),"count":count,
					"item":Contract.items[id].name,"have":have,"need":need,"ratio":minf(1,have/float(need)),
					"running":bag.workshop.jobs.any(func(job): return job.recipe==r.code)}
	return {}


func _bar(canvas,p: Vector2,width: int,h: int,ratio: float) -> void:
	canvas.draw_line(p,p+Vector2.RIGHT*width,W.LINE,h)
	if ratio>0:
		canvas.draw_line(p,p+Vector2.RIGHT*width*ratio,W.GOLD,h)


func hud(m,bag) -> void:
	var data := _data(bag)
	if data.is_empty():
		return
	m.draw_style_box(m.background,Rect2(198,0,323,62))
	m.draw_texture_rect(BOOK,Rect2(211,17,28,28),false,W.GOLD)
	var px := 16
	while px>11 and m.font.get_string_size(data.title,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>252:
		px-=1
	m.draw_string(m.font,Vector2(249,25),data.title,HORIZONTAL_ALIGNMENT_LEFT,256,px,W.WHITE)
	var text := tr("quest.material").format(data)
	m.draw_string(m.font,Vector2(249,47),text,HORIZONTAL_ALIGNMENT_LEFT,125,14,W.GOLD)
	_bar(m,Vector2(381,42),120,5,data.ratio)


func draw(bag) -> void:
	recipe = -1
	var data := _data(bag)
	var done := []
	for q in Contract.catalog.quests:
		if bag.quests.get(q.id,0)>=q.goal:
			done.append(q)
	bag._box(Vector2(1,80),Vector2(297,521),W.BG,5,W.LINE,1)
	bag.draw_texture_rect(W.SKY,Rect2(2,493,294,106),false)
	bag._text(Vector2(27,139),tr("quest.book"),28,W.WHITE,251)
	bag._text(Vector2(28,186),tr("quest.current").to_upper(),14,W.DIM)
	bag._text(Vector2(28,326),tr("quest.done"),16,W.DIM,207)
	bag._text(Vector2(235,326),str(done.size()),16,W.GOLD,35,HORIZONTAL_ALIGNMENT_RIGHT)
	for i in done.size():
		bag._text(Vector2(28,362+i*27),tr("quest."+done[i].id+".title"),14,W.GREEN,249)
	bag.draw_texture_rect(W.SKY,Rect2(298,80,720,195),false)
	bag.draw_rect(Rect2(298,80,720,195),Color("18162c88"))
	if data.is_empty():
		bag._text(Vector2(333,190),tr("quest.complete"),30,W.GOLD,635)
		return
	var r: Dictionary = data.recipe
	var name: String = Contract.items[int(r.out)].name
	bag._box(Vector2(21,205),Vector2(255,77),W.ACTIVE,8,W.GOLD,1)
	bag.workshop.icon(bag,r.out,Rect2(31,213,62,62))
	bag._text(Vector2(104,250),name,18,W.GOLD,165)
	bag._text(Vector2(337,132),"◇   "+tr("quest.active").to_upper(),16,W.GOLD,400)
	bag.draw_multiline_string(bag.font,Vector2(337,180),data.title,HORIZONTAL_ALIGNMENT_LEFT,405,27 if data.title.length()>40 else 31,3,W.WHITE)
	bag.workshop.icon(bag,r.out,Rect2(780,84,184,184))
	bag.workshop.icon(bag,int(r.cost[0][0]),Rect2(330,304,58,58))
	bag._text(Vector2(399,326),tr("quest.inventory").format(data),18,W.WHITE,400)
	bag._text(Vector2(804,326),"%d / %d"%[data.have,data.need],17,W.GOLD,178,HORIZONTAL_ALIGNMENT_RIGHT)
	_bar(bag,Vector2(399,349),583,9,data.ratio)
	var key := "quest."+str(data.quest.id)+".tip"
	var tip := tr_n(key,key+".other",maxi(0,data.need-data.have)).format({"count":data.need-data.have,"key":Prefs.label("use")})
	if data.running:
		tip = tr("quest.running")
	elif data.have>=data.need:
		tip = tr("quest.available").format({"key":Prefs.label("craft")})
	bag.draw_multiline_string(bag.font,Vector2(338,400),tip,HORIZONTAL_ALIGNMENT_LEFT,634,17,3,W.DIM)
	bag.draw_line(Vector2(336,487),Vector2(982,487),W.LINE)
	bag._text(Vector2(337,549),"○   "+tr("quest.goal").format({"item":name,"goal":int(data.quest.goal),"count":data.count}),18,W.WHITE,438)
	if r.hand_ms>0 and bag.lab.unlocked(bag,r):
		recipe = int(r.code)
		bag.workshop.button(bag,LINK,tr("quest.recipe"),true)
