extends RefCounted
## One ordering surface for a character or an open station. Coordinates are panel-local.
const BG := Color("27253c")
const WELL := Color("1e1c32")
const LINE := Color("48445e")
const GOLD := Color("ffcb80")
const WHITE := Color("fff7ec")
const DIM := Color("cdc7dc")
const GREEN := Color("96e8cc")
const RED := Color("ff9986")
const ACTIVE := Color("514045")
const SKY := preload("res://ui/art/abendrot.svg")
const PANEL := Vector2(1020,604)
const BAG_PANEL := Vector2(1020,540)
const BAG_CLOSE := Rect2(977,15,29,29)
const CLOSE := Rect2(970,22,34,34)
var list_rect: Rect2:
	get:
		return Rect2(15,96,222,430) if station.is_empty() else Rect2(15,120,222,465)
const LESS := Rect2(316,236,30,30)
const MORE := Rect2(558,236,30,30)
const BAR := Rect2(357,236,191,30)
const MAKE := Rect2(255,277,384,39)
const LIGHT := Rect2(713,366,140,24)
var station := {}
var jobs := []
var recipe := -1
var clock_delta := 0
var scroll := 0
var quantity := 1
var chosen := ""
var holding := ""
var started := 0
var dragging := ""
var held := {}
var offset := 0.0
var rows := []
var maximum := 0
var reason := ""
var free := {}


func reset() -> void:
	recipe = -1
	scroll = 0
	quantity = 1
	chosen = ""
	release()


func release() -> void:
	held = {}
	holding = ""
	dragging = ""


func _panel(bag) -> Vector2:
	return BAG_PANEL if station.is_empty() and not bag.lab_open else PANEL


func zoom(bag) -> float:
	if _panel(bag)==BAG_PANEL:
		return minf(1.173,minf((bag.size.x-12)/BAG_PANEL.x,(bag.size.y-12)/BAG_PANEL.y))
	return minf((bag.size.x-12)/PANEL.x,(bag.size.y-12)/PANEL.y)


func origin(bag) -> Vector2:
	return ((bag.size-_panel(bag)*zoom(bag))*0.5).floor()


func local(bag) -> Vector2:
	return (bag.mouse()-origin(bag))/zoom(bag)


func _queue() -> Array:
	return station.get("jobs",jobs)


func _args() -> Dictionary:
	return {"station":station.get("id",""),"bench_rev":int(station.get("rev",0))}


func _fuel() -> bool:
	return station.get("fire")!=null or station.get("kiln")!=null


func _area() -> Vector2:
	if station.is_empty():
		return Vector2(255,374)
	return Vector2(673,436 if _fuel() else 382)


func tile(i: int) -> Rect2:
	var pitch := 77 if station.is_empty() else 66
	return Rect2(_area()+Vector2(i*pitch,0),Vector2(pitch-4,66 if station.is_empty() else 62))


func _cell(i: int) -> Rect2:
	if station.is_empty():
		return Rect2(660+(i%9)*38,126+floorf(i/9.0)*40+(46 if i>=9 else 0),35,36)
	return Rect2(255+(i%9)*43,371+floorf(i/9.0)*43+(6 if i>=9 else 0),39,39)


func _slot(kind: String,i: int) -> Rect2:
	match kind:
		"input": return Rect2(673+i%8*41,120+floorf(i/8.0)*42,37,37)
		"fuel": return Rect2(873+i*67,323,62,62)
	return Rect2(673+i*66,237,62,62)


func _count(slots: Array,id: int) -> int:
	var total := 0
	for s in slots:
		if s!=null and int(s.id)==id:
			total+=int(s.n)
	return total


func _fits(r: Dictionary,n: int) -> bool:
	# Match server packing, including room for the running recipe's refund.
	var extra := {}
	for cost in r.cost:
		var id := int(cost[0])
		extra[id] = maxi(0,n*int(cost[1])-free[id].x)
	if not station.jobs.is_empty() and station.jobs[0].paid>0:
		for cost in station.jobs[0].cost:
			var id := int(cost[0])
			extra[id] = extra.get(id,0)+int(cost[1])
	var space: int = station.input.count(null)
	for id in extra:
		var limit := int(Contract.items[id].stack)
		for s in station.input:
			if s!=null and int(s.id)==id:
				extra[id]-=limit-int(s.n)
		space-=ceili(maxi(0,extra[id])/float(limit))
	return space>=0


func _update(bag) -> Dictionary:
	rows.clear()
	var current := {}
	for r in station.get("recipes",Contract.catalog.recipes):
		if (station.is_empty() and r.hand_ms<=0) or not bag.lab.unlocked(bag,r):
			continue
		rows.append(r)
		if int(r.code)==recipe:
			current = r
	scroll = clampi(scroll,0,maxi(0,rows.size()-10))
	maximum = 0
	if rows.is_empty():
		return {}
	if current.is_empty():
		current = rows.front()
		recipe = int(current.code)
		quantity = 1
	var stackable: bool = Contract.items[int(current.out)].stack>1
	var places: int = 5-_queue().size()
	for j in _queue():
		if stackable and j.owner==bag.owner_id and j.recipe==recipe:
			places = 1
	maximum = (65535 if stackable else places) if places>0 else 0
	reason = tr("workshop.queue_full") if places==0 else tr("workshop.missing")
	for cost in current.cost:
		var id := int(cost[0])
		var available := _count(station.get("input",[]),id)
		for j in station.get("jobs",[]):
			for c in j.cost:
				if int(c[0])==id:
					available-=int(c[1])*(int(j.count)-int(j.paid))
		var total := available+_count(station.get("output",[]),id)+_count(bag.slots,id)
		free[id] = Vector2i(available,total)
		maximum = mini(maximum,floori(float(total)/cost[1]))
	if not station.is_empty() and maximum>0:
		var lo := 0
		var hi := maximum
		while lo<hi:
			var mid := ceili((lo+hi)*0.5)
			if _fits(current,mid):
				lo = mid
			else:
				hi = mid-1
		maximum = lo
		if maximum==0:
			reason = tr("workshop.input_full")
	quantity = clampi(quantity,1,maxi(1,maximum))
	return current


func _pitch() -> float:
	return 43.0 if station.is_empty() else 46.0


func _thumb() -> Rect2:
	var h := list_rect.size.y*10/maxi(rows.size(),10)
	return Rect2(224,list_rect.position.y+(list_rect.size.y-h)*scroll/maxi(1,rows.size()-10),12,h)


func _drag(p: Vector2) -> void:
	if dragging=="scroll" and rows.size()>10:
		scroll = roundi(clampf((p.y-list_rect.position.y-offset)/(list_rect.size.y-_thumb().size.y),0,1)*(rows.size()-10))
	elif dragging=="amount":
		quantity = 1+roundi(clampf((p.x-BAR.position.x)/BAR.size.x,0,1)*maxi(0,maximum-1))


func tick(bag,up:=false) -> void:
	if holding.is_empty():
		return
	bag.queue_redraw()
	var queue := _queue()
	var i := queue.find_custom(func(j): return j.id==holding)
	if i<0 or not tile(i).has_point(local(bag)):
		release()
		return
	var all := Time.get_ticks_msec()-started>=1000
	if up or all:
		var args := _args()
		args.merge({"target":holding,"all":all})
		release()
		bag.request("cancel_job",args)


func _at(bag,p: Vector2) -> Dictionary:
	for area in ["bag","input","output","fuel"]:
		if area=="fuel" and not _fuel():
			continue
		var slots: Array = bag.slots if area=="bag" else station[area]
		for i in slots.size():
			var r := _cell(i) if area=="bag" else _slot(area,i)
			if r.has_point(p):
				return {"area":area,"index":i,"stack":slots[i],"rect":r}
	return {}


func _fuel_item(id: int) -> bool:
	return _fuel() and (id==80 or (station.kiln!=null and id==98))


func _quick(bag,src: Dictionary,single: bool) -> void:
	var args := _args()
	args.merge({"slot":src.index,"single":single})
	if src.area=="output":
		bag.request("withdraw",args)
	else:
		var put: bool = src.area=="bag"
		args.merge({"put":put,"fuel":_fuel_item(src.stack.id) if put else src.area=="fuel"})
		bag.request("transfer",args)


func _valid(dst: Dictionary) -> bool:
	if dst.is_empty() or dst.rect==held.rect:
		return false
	if dst.area=="output" and held.area!="output":
		return false
	if dst.area=="fuel" and not _fuel_item(held.stack.id):
		return false
	if dst.stack==null:
		return true
	if dst.stack.id==held.stack.id:
		return dst.stack.n<Contract.items[int(dst.stack.id)].stack
	if held.area=="output" and dst.area!="output":
		return false
	return held.area!="fuel" or _fuel_item(dst.stack.id)


func _drop(bag,p: Vector2) -> void:
	var dst := _at(bag,p)
	if held.rev==bag.rev and held.bench_rev==station.rev:
		if dragging!="stack" and held.rect.has_point(p):
			_quick(bag,held,false)
		elif _valid(dst):
			var args := _args()
			args.merge({"from":held.area,"slot":held.index,"to":dst.area,"target_slot":dst.index})
			bag.request("station_move",args)
	release()
	bag.queue_redraw()


func handle(bag,event: InputEvent) -> void:
	var p := local(bag)
	if not held.is_empty():
		if held.rev!=bag.rev or held.bench_rev!=station.rev:
			release()
			bag.queue_redraw()
			return
		if p.distance_to(held.point)>4:
			dragging = "stack"
		if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and not event.pressed:
			_drop(bag,p)
		bag.queue_redraw()
		return
	if event is InputEventMouseMotion:
		_drag(p)
		tick(bag)
		bag.queue_redraw()
		return
	if not event is InputEventMouseButton:
		return
	var right: bool = event.button_index==MOUSE_BUTTON_RIGHT
	if not event.pressed:
		if right:
			tick(bag,true)
		elif event.button_index==MOUSE_BUTTON_LEFT:
			dragging = ""
		return
	bag.queue_redraw()
	var current := _update(bag)
	if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		if list_rect.has_point(p):
			scroll = clampi(scroll+(1 if event.button_index==MOUSE_BUTTON_WHEEL_DOWN else -1),0,maxi(0,rows.size()-10))
		return
	if not right and event.button_index!=MOUSE_BUTTON_LEFT:
		return
	if CLOSE.has_point(p) and not right:
		bag.toggle()
		return
	var args := _args()
	for i in _queue().size():
		if tile(i).has_point(p):
			var job: Dictionary = _queue()[i]
			chosen = job.id
			if right and job.owner in ["",bag.owner_id] and not bag.waiting:
				started = Time.get_ticks_msec()
				holding = chosen
			return
	if not station.is_empty():
		var src := _at(bag,p)
		if not src.is_empty() and src.stack!=null and not bag.waiting:
			if right:
				_quick(bag,src,true)
			else:
				held = src
				held.point = p
				held.rev = bag.rev
				held.bench_rev = station.rev
			return
		if station.fire!=null and LIGHT.has_point(p) and not right:
			bag.request("extinguish" if station.fire.enabled else "ignite",args)
			return
	if right or current.is_empty():
		return
	bag.message = ""
	if list_rect.has_point(p):
		var idx := scroll+floori((p.y-list_rect.position.y)/_pitch())
		if p.x>=222 and rows.size()>10:
			dragging = "scroll"
			offset = p.y-_thumb().position.y if _thumb().has_point(p) else _thumb().size.y/2
			_drag(p)
		elif idx<mini(rows.size(),scroll+10) and recipe!=rows[idx].code:
			recipe = int(rows[idx].code)
			quantity = 1
	elif LESS.has_point(p):
		quantity = maxi(1,quantity-1)
	elif MORE.has_point(p):
		quantity = mini(maxi(maximum,1),quantity+1)
	elif BAR.grow(4).has_point(p):
		dragging = "amount"
		_drag(p)
	elif MAKE.has_point(p) and maximum>0:
		args.merge({"recipe":recipe,"count":quantity})
		bag.request("craft",args)


func button(bag,r: Rect2,label: String,accent:=false) -> void:
	var over := r.has_point(local(bag))
	bag._box(r.position,r.size,(Color("ffdf98") if over else GOLD) if accent else ACTIVE if over else WELL,4,GOLD if over else LINE,1)
	bag._text(r.position+Vector2(0,r.size.y/2+5),label,14,BG if accent else WHITE,int(r.size.x),HORIZONTAL_ALIGNMENT_CENTER)


func frame(bag) -> void:
	bag.draw_rect(Rect2(Vector2.ZERO,bag.size),Color("0f0b20b0"))
	bag.draw_set_transform(origin(bag),0,Vector2.ONE*zoom(bag))
	if _panel(bag)==BAG_PANEL:
		bag._box(Vector2.ZERO,BAG_PANEL,BG,9,LINE,1)
		bag.draw_texture_rect(SKY,Rect2(1,1,1018,58),false)
		bag.draw_rect(Rect2(1,1,731,58),Color("241d3999"))
		bag.draw_line(Vector2(1,59),Vector2(1019,59),Color("a08068"))
		button(bag,BAG_CLOSE,"×")
		return
	bag._box(Vector2.ZERO,PANEL,BG,10,LINE,2)
	bag.draw_texture_rect(SKY,Rect2(1,1,1018,78),false)
	bag.draw_line(Vector2(1,79),Vector2(1019,79),Color("a08068"))
	button(bag,CLOSE,"×")


func icon(bag,id: int,r: Rect2,n:=1) -> void:
	bag.draw_texture_rect(Contract.icon(id),r.grow(-3),false)
	if n>1:
		var p := r.end-Vector2(28,18)
		bag._box(p,Vector2(27,17),WELL,2)
		bag._text(p+Vector2(0,14),str(n),13,WHITE,25,HORIZONTAL_ALIGNMENT_RIGHT)


func _name(r: Dictionary) -> String:
	if station.get("fire")!=null:
		return tr("recipe.roast").format({"item":Contract.items[int(r.code)].name})
	return Contract.items[int(r.out)].name


func _details(bag,r: Dictionary) -> void:
	if r.is_empty():
		return
	icon(bag,r.out,Rect2(255,91,57,57))
	bag._text(Vector2(323,121),_name(r) if station.get("fire")==null else Contract.items[int(r.out)].name,21,WHITE,316)
	var n := int(r.n)*quantity
	var duration := int(r.hand_ms if station.is_empty() else r.bench_ms)*quantity
	bag._text(Vector2(324,143),tr("workshop.result").format({"count":int(n),"seconds":str(ceili(duration/1000.0)) if duration%1000==0 else str(duration/1000.0)}),14,GOLD)
	bag.draw_line(Vector2(255,159),Vector2(639,159),LINE)
	bag._text(Vector2(255,182),tr("workshop.ingredients"),15,WHITE)
	bag._text(Vector2(532,182),tr("workshop.cost"),13,DIM,107,HORIZONTAL_ALIGNMENT_RIGHT)
	var w: float = 384.0/r.cost.size()
	for i in r.cost.size():
		var id := int(r.cost[i][0])
		var need := int(r.cost[i][1])*quantity
		var have := int(free[id].y)
		var pos := Vector2(255+i*w,191)
		bag._box(pos,Vector2(w-3,36),Color("302e46"),4)
		icon(bag,id,Rect2(pos,Vector2(34,34)))
		bag._text(pos+Vector2(37,23),Contract.items[id].name,13,WHITE,int(w-112))
		bag._text(pos+Vector2(w-77,23),"%d / %d"%[have,need],13,GREEN if have>=need else RED,67,HORIZONTAL_ALIGNMENT_RIGHT)
	bag._text(Vector2(255,256),tr("workshop.quantity"),15,WHITE)
	button(bag,LESS,"−")
	button(bag,MORE,"+")
	var x := BAR.position.x+BAR.size.x*(quantity-1)/maxi(1,maximum-1)
	bag._box(Vector2(357,249),Vector2(191,5),LINE,2)
	bag._box(Vector2(357,249),Vector2(x-357,5),GOLD,2)
	bag.draw_circle(Vector2(x,251),7,GOLD,true,-1,true)
	bag._text(Vector2(588,256),"%d / %d"%[mini(maximum,quantity),maximum],12,GOLD,54,HORIZONTAL_ALIGNMENT_RIGHT)
	var label := tr("workshop.make").format({"count":int(n)}) if maximum else reason
	button(bag,MAKE,label if bag.message.is_empty() else bag.message,maximum>0 and bag.message.is_empty())


func _orders(bag,p: Vector2) -> void:
	var queue := _queue()
	var o := _area()
	var width := 381 if station.is_empty() else 328
	var idx := maxi(0,queue.find_custom(func(j): return j.id==chosen))
	bag._text(o+Vector2(0,-14),tr("workshop.orders"),17,WHITE)
	bag._text(o+Vector2(width-42,-14),"%d / 5"%queue.size(),14,DIM)
	var now := Time.get_ticks_msec()+clock_delta
	for i in 5:
		var r := tile(i)
		var active := i==idx and i<queue.size()
		bag._box(r.position,r.size,ACTIVE if active else WELL,4,GOLD if active or r.has_point(p) else LINE,1)
		if i>=queue.size():
			continue
		var j: Dictionary = queue[i]
		icon(bag,j.product.id,r,j.count)
		if j.end_ms>0:
			bag.draw_rect(Rect2(r.position+Vector2(0,r.size.y-4),Vector2(r.size.x*clampf(1-(j.end_ms-now)/float(j.ms),0,1),4)),GREEN)
		if holding==j.id:
			bag.draw_circle(r.get_center(),26,Color("141225b0"))
			bag.draw_arc(r.get_center(),24,-PI/2,-PI/2+TAU*minf(1,(Time.get_ticks_msec()-started)/1000.0),64,GOLD,4,true)
	if queue.is_empty():
		return
	var job: Dictionary = queue[idx]
	var left := maxi(0,job.end_ms-now) if job.end_ms>0 else int(job.left)
	var status := tr("workshop.waiting")
	if job.blocked:
		status = tr("workshop.full") if station.is_empty() else tr("workshop.output_full")
	elif job.end_ms>0:
		status = tr("workshop.running")
	elif idx==0:
		status = tr("workshop.paused")
		if station.get("fire")!=null and not station.fire.enabled:
			status = tr("workshop.cold")
		elif _fuel() and station.fuel.count(null)==2 and (station.fire==null or station.fire.left==0):
			status = tr("workshop.fuel_missing")
	var name: String = Contract.items[int(job.product.id)].name
	if station.get("fire")!=null:
		name = tr("recipe.roast").format({"item":Contract.items[int(job.recipe)].name})
	bag._text(o+Vector2(0,105),name,14,WHITE,191)
	bag._text(o+Vector2(width-140,105),tr("workshop.remaining").format({"status":status,"seconds":int(ceili(left/1000.0))}),13,DIM,140,HORIZONTAL_ALIGNMENT_RIGHT)
	bag._box(o+Vector2(0,122),Vector2(width,5),LINE,2)
	bag._box(o+Vector2(0,122),Vector2(width*clampf(1-left/float(job.ms),0,1),5),GOLD,2)
	var runs := int(job.count)
	bag._text(o+Vector2(0,149),tr_n("workshop.runs","workshop.runs.other",runs).format({"count":runs,"items":runs*int(job.product.n)}),14,DIM)


func _storage(bag,p: Vector2) -> void:
	for kind in ["input","output","fuel"]:
		if kind=="fuel" and not _fuel():
			continue
		var slots: Array = station[kind]
		if kind!="fuel":
			var y := 109 if kind=="input" else 226
			bag._text(Vector2(673,y),tr("workshop.input") if kind=="input" else tr("workshop.output"),17,WHITE)
			bag._text(Vector2(910,y),"%d / %d"%[slots.size()-slots.count(null),slots.size()],15,DIM,91,HORIZONTAL_ALIGNMENT_RIGHT)
		for i in slots.size():
			var r := _slot(kind,i)
			bag._box(r.position,r.size,WELL if kind=="input" else Color("2a2c40"),4,GOLD if r.has_point(p) else Color("ab805b") if kind=="fuel" else LINE,1)
			if slots[i]!=null:
				icon(bag,slots[i].id,r,slots[i].n)
	bag.draw_line(Vector2(673,312),Vector2(1001,312),LINE)
	if _fuel():
		var now := Time.get_ticks_msec()+clock_delta
		var fire = station.fire
		var left := 0
		if fire!=null:
			left = int(fire.due)-now if fire.due>0 else int(fire.left)
			button(bag,LIGHT,tr("workshop.stop") if fire.enabled else tr("workshop.light"))
		else:
			left = int(station.kiln.left)
			if not station.jobs.is_empty():
				left+=maxi(0,station.jobs[0].end_ms-now)
		for i in 2:
			var o := Vector2(689,363)
			var k := 1.0 if i==0 else 0.53
			bag.draw_colored_polygon(PackedVector2Array([o+Vector2(-13,-6)*k,o+Vector2(-7,-23)*k,o+Vector2(-4,-15)*k,o+Vector2(1,-34)*k,o+Vector2(13,-6)*k,o+Vector2(9,1)*k,o+Vector2(-9,1)*k]),Color("ff8849") if i==0 else Color("ffe596"))
		bag._text(Vector2(713,339),tr("workshop.fuel"),16,WHITE)
		bag._text(Vector2(713,359),tr("workshop.embers").format({"seconds":int(ceili(maxi(0,left)/1000.0))}),14,GOLD)
		bag.draw_line(Vector2(657,396),Vector2(1019,396),LINE)


func _inventory(bag,p: Vector2) -> void:
	var selected := -1
	if station.is_empty():
		bag.draw_line(Vector2(255,344),Vector2(636,344),LINE)
		bag.draw_line(Vector2(660,382),Vector2(1000,382),LINE)
		bag._text(Vector2(660,111),tr("workshop.belt"),17,WHITE)
		bag._text(Vector2(660,194),tr("workshop.backpack"),17,WHITE)
		bag._text(Vector2(902,111),tr("workshop.hands"),13,GOLD if bag.selected==9 else DIM)
		bag._text(Vector2(942,194),"%d / 36"%[36-bag.slots.slice(9).count(null)],14,DIM)
	else:
		bag.draw_line(Vector2(240,328),Vector2(657,328),LINE)
		bag._text(Vector2(255,357),tr("workshop.inventory"),17,WHITE)
		bag._text(Vector2(580,357),"%d / 45"%[45-bag.slots.count(null)],14,DIM)
	for i in bag.slots.size():
		var r := _cell(i)
		var active: bool = station.is_empty() and i<9 and bag.selected==i
		bag._box(r.position,r.size,WELL,3,GOLD if r.has_point(p) or active else LINE,2 if active else 1)
		if bag.slots[i]!=null:
			icon(bag,bag.slots[i].id,r,bag.slots[i].n)
			if r.has_point(p) or (active and selected<0):
				selected = i
	if station.is_empty() and selected>=0:
		var id := int(bag.slots[selected].id)
		icon(bag,id,Rect2(660,396,58,58))
		bag._text(Vector2(726,419),Contract.items[id].name,18,GOLD,270)
		bag._text(Vector2(726,444),Contract.items[id].info.format({"key":Prefs.label("rotate")}),13,DIM,270)


func draw(bag) -> void:
	var p := local(bag)
	var current := _update(bag)
	if not station.is_empty():
		frame(bag)
		icon(bag,station.icon,Rect2(19,12,56,56))
		bag._text(Vector2(84,50),Contract.items[int(station.icon)].name,28,WHITE)
		_storage(bag,p)
	var compact := station.is_empty()
	for x in [240,648 if station.is_empty() else 657]:
		bag.draw_line(Vector2(x,60 if compact else 80),Vector2(x,_panel(bag).y-1),LINE)
	bag._text(Vector2(16,87 if compact else 109),tr("workshop.recipes"),17,WHITE)
	bag._text(Vector2(185,87 if compact else 109),str(rows.size()),15,DIM,44,HORIZONTAL_ALIGNMENT_RIGHT)
	for i in mini(10,rows.size()-scroll):
		var r: Dictionary = rows[i+scroll]
		var pos := Vector2(16,list_rect.position.y+1+i*_pitch())
		var active: bool = recipe==r.code
		var over := Rect2(pos,Vector2(201,39 if compact else 42)).has_point(p)
		bag._box(pos,Vector2(201,39 if compact else 42),ACTIVE if active or over else Color("2f2c46"),5,GOLD if active else LINE,1 if active else 0)
		if active:
			bag._box(pos,Vector2(4,39 if compact else 42),GOLD,2)
		icon(bag,r.code if station.get("fire")!=null else r.out,Rect2(pos+Vector2(5,2),Vector2(38,38)))
		bag._text(pos+Vector2(45,26),_name(r),14 if _name(r).length()<20 else 12,GOLD if active else WHITE,155)
	if rows.size()>10:
		bag._box(Vector2(227,list_rect.position.y),Vector2(5,list_rect.size.y),WELL,2)
		bag._box(_thumb().position+Vector2(3,0),_thumb().size-Vector2(6,0),GOLD,3)
	_details(bag,current)
	_inventory(bag,p)
	_orders(bag,p)
	if dragging=="stack" and not held.is_empty():
		bag.draw_rect(held.rect,Color("141225aa"))
		var dst := _at(bag,p)
		if not dst.is_empty() and dst.rect!=held.rect:
			bag.draw_rect(dst.rect,GREEN if _valid(dst) else RED,false,2)
		icon(bag,held.stack.id,Rect2(p-Vector2(24,24),Vector2(48,48)),held.stack.n)
