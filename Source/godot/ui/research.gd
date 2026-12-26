extends RefCounted
## Category order follows the shared catalogue. Rows are tiers, columns are branches.
const W = preload("res://ui/workshop.gd")
const SUBMIT := Rect2(752,538,240,40)
var category := ""
var selected := ""
var buttons := {}
var categories := {}
var scroll := 0
var last_row := 0
var enabled := false


func unlocked(bag,r: Dictionary) -> bool:
	var mapped := false
	for node in Contract.catalog.research:
		if r.code in node.recipes:
			mapped = true
			if node.id not in bag.researched:
				return false
	return mapped or (r.level<=bag.level() and r.get("mining",0)<=bag.mining_level())


func handle(bag,event: InputEvent) -> void:
	bag.queue_redraw()
	if not event is InputEventMouseButton or not event.pressed:
		return
	var p: Vector2 = bag.workshop.local(bag)
	if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		scroll = clampi(scroll+(-1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1),0,maxi(0,last_row-3))
	if event.button_index!=MOUSE_BUTTON_LEFT:
		return
	if W.CLOSE.has_point(p):
		bag.toggle()
	elif enabled and SUBMIT.has_point(p):
		bag.request("research",{"id":selected})
	for key in categories:
		if categories[key].has_point(p):
			category = key
			selected = ""
			scroll = 0
	for key in buttons:
		if buttons[key].has_point(p):
			selected = key


func _missing(bag,node) -> Array:
	return node.requires.filter(func(id): return id not in bag.researched)


func _title(id: String) -> String:
	return tr("research.node."+id+".title")


func draw(bag) -> void:
	bag.workshop.frame(bag)
	bag._text(Vector2(24,52),tr("research.title"),30)
	buttons.clear()
	categories.clear()
	enabled = false
	var groups := {}
	for node in Contract.catalog.research:
		if not groups.has(node.category):
			groups[node.category] = []
		groups[node.category].append(node)
	for section in [[14,191,"categories"],[215,506,"tree"],[731,275,"details"]]:
		bag._box(Vector2(section[0],95),Vector2(section[1],492),W.WELL,7,W.LINE,1)
		bag._text(Vector2(section[0]+14,125),tr("research."+section[2]),17,W.GOLD,section[1]-28)
	if groups.is_empty():
		bag.draw_arc(Vector2(468,269),32,0,TAU,48,W.GOLD,2,true)
		bag.draw_circle(Vector2(468,269),9,W.GOLD)
		bag.draw_circle(Vector2(496,253),5,W.GREEN)
		bag._text(Vector2(220,351),tr("research.empty"),21,W.WHITE,496,HORIZONTAL_ALIGNMENT_CENTER)
		bag.draw_multiline_string(bag.font,Vector2(258,383),tr("research.wait"),HORIZONTAL_ALIGNMENT_CENTER,420,15,3,W.DIM)
		return
	if category not in groups:
		category = groups.keys()[0]
	for key in groups:
		var r := Rect2(22,144+categories.size()*55,175,49)
		categories[key] = r
		var done: int = groups[key].filter(func(n): return n.id in bag.researched).size()
		bag._box(r.position,r.size,W.ACTIVE if category==key else W.BG,5,W.GOLD if category==key else W.LINE,1)
		bag._text(r.position+Vector2(9,21),tr("research.category."+key),15,W.WHITE,157)
		bag._text(r.position+Vector2(9,40),"%d / %d"%[done,groups[key].size()],13,W.GREEN)
	var positions := {}
	var active: Dictionary = groups[category][0]
	last_row = 0
	for node in groups[category]:
		last_row = maxi(last_row,int(node.row))
		if selected==node.id:
			active = node
		if node.row>=scroll and node.row<scroll+4:
			positions[node.id] = Vector2(231+162*node.column,150+109*(node.row-scroll))
	selected = active.id
	for node in groups[category]:
		if node.id not in positions:
			continue
		var p: Vector2 = positions[node.id]
		for parent in node.requires:
			var start: Vector2 = positions[parent]+Vector2(75,77) if parent in positions else p+Vector2(75,-16)
			var end := p+Vector2(75,0)
			bag.draw_polyline(PackedVector2Array([start,Vector2(start.x,end.y-16),end-Vector2(0,16),end]),W.GREEN if parent in bag.researched else W.LINE,2)
	for node in groups[category]:
		if node.id not in positions:
			continue
		var p: Vector2 = positions[node.id]
		var r := Rect2(p,Vector2(150,77))
		buttons[node.id] = r
		var done: bool = node.id in bag.researched
		var locked := not _missing(bag,node).is_empty()
		var tint := W.GREEN if done else W.DIM if locked else W.GOLD
		bag._box(p,r.size,W.ACTIVE if selected==node.id else W.BG,6,tint,2 if selected==node.id else 1)
		bag.workshop.icon(bag,int(node.icon),Rect2(p+Vector2(6,7),Vector2(35,35)))
		bag._text(p+Vector2(42,30),_title(node.id),14,W.WHITE,104)
		bag._text(p+Vector2(11,63),"◆  "+tr("research.done") if done else "×  "+tr("research.locked") if locked else "+  "+tr("research.ready"),13,tint,134)
	_details(bag,active)


func _details(bag,node) -> void:
	bag.workshop.icon(bag,int(node.icon),Rect2(745,142,58,58))
	bag._text(Vector2(812,177),_title(node.id),17,W.WHITE,180)
	bag.draw_multiline_string(bag.font,Vector2(749,223),tr("research.node."+node.id+".description"),HORIZONTAL_ALIGNMENT_LEFT,245,14,4,W.DIM)
	var missing := _missing(bag,node)
	if not missing.is_empty():
		bag._text(Vector2(749,305),tr("research.need"),14,W.GOLD,245)
		bag.draw_multiline_string(bag.font,Vector2(749,327),", ".join(missing.map(_title)),HORIZONTAL_ALIGNMENT_LEFT,245,14,2,W.RED)
	bag._text(Vector2(749,374),tr("research.materials"),14,W.GOLD,245)
	var y := 380
	enabled = missing.is_empty() and selected not in bag.researched and not bag.waiting
	for cost in node.cost:
		var id := int(cost[0])
		var have: int = bag.workshop._count(bag.slots,id)
		enabled = enabled and have>=cost[1]
		bag.workshop.icon(bag,id,Rect2(749,y,31,31))
		bag._text(Vector2(783,y+21),Contract.items[id].name,13,W.WHITE,134)
		bag._text(Vector2(919,y+21),"%d / %d"%[have,cost[1]],14,W.GREEN if have>=cost[1] else W.RED,72,HORIZONTAL_ALIGNMENT_RIGHT)
		y+=31
	bag._text(Vector2(749,526),bag.message,13,W.RED,245)
	bag.workshop.button(bag,SUBMIT,tr("research.done") if selected in bag.researched else tr("research.unlock"),enabled)
