extends RefCounted

const INK := Color("192e2a")
const GOLD := Color("f4cf84")
const WHITE := Color("fff3dc")
const MUTED := Color("b4c6b6")
const GREEN := Color("9ae6bd")
const RED := Color("ffa98d")
var station := {}
var jobs := []
const PAGE_SIZE := 11
var page := 0
var _visible: Array[int] = []
var recipe := 1
var clock_delta := 0
var valid := false
var storage := false
const MAKE := Rect2(400,218,573,50)
const ONE := Rect2(400,218,264,50)
const ALL := Rect2(676,218,297,50)
const SWITCH := Rect2(768,15,205,44)


func _table() -> bool:
	return station.get("input",[]).size()==8


func _stackable(entry: Dictionary) -> bool:
	return _table() and Contract.items[int(entry.out)].stack>1


func _table_name() -> String:
	return "Steinmetztisch" if station.get("mason",false) else "Werkbank"


func _origin(bag: Control) -> Vector2:
	return bag.panel_origin()+Vector2(0,63)


func _queue() -> Array:
	return jobs if station.is_empty() else station.jobs


func _count(slots: Array, id: int) -> int:
	var n := 0
	for s in slots:
		if s and s.id == id:
			n += int(s.n)
	return n


func _slot(i: int) -> Vector2:
	return Vector2(400+(i%9)*64,466)


func _row(i: int) -> Vector2:
	return Vector2(26,62+i*42)


func _task(i: int) -> Vector2:
	return Vector2(400+i*117,320)


func _arguments() -> Dictionary:
	return {"station":station.get("id",""),"bench_rev":int(station.get("rev",0))}


# Keep the catalog index stable when other rows appear or disappear.
func visible_recipes(bag) -> Array[int]:
	var indices: Array[int] = []
	if station.get("fire")!=null or station.get("kiln")!=null:
		return indices
	var logging: int = bag.level()
	var mining: int = bag.mining_level()
	for i in Contract.catalog.recipes.size():
		var entry: Dictionary = Contract.catalog.recipes[i]
		var duration: int = entry.hand_ms if station.is_empty() else entry.bench_ms
		if entry.get("mason",false)!=station.get("mason",false):
			continue
		if duration>0 and entry.level<=logging and entry.get("mining",0)<=mining:
			indices.append(i)
	if indices!=_visible or recipe not in indices:
		_visible = indices
		valid = false
		if recipe not in indices:
			recipe = -1 if indices.is_empty() else indices[0]
		page = maxi(0,indices.find(recipe))/PAGE_SIZE
	return indices


func _page_button(i: int) -> Rect2:
	return Rect2(267+i*47,17,41,38)


func handle(bag, event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		bag.queue_redraw()
	if not (event is InputEventMouseButton and event.pressed):
		return
	var mouse: Vector2 = bag.mouse()-_origin(bag)
	if _table() and SWITCH.has_point(mouse) and event.button_index==MOUSE_BUTTON_LEFT:
		storage = not storage
		bag.message = ""
		bag.queue_redraw()
		return
	if station.get("kiln")!=null or (_table() and storage):
		if station.get("kiln")!=null and event.button_index==MOUSE_BUTTON_LEFT:
			var smelts := _smelts(bag)
			for i in smelts.size():
				if _smelt_row(i).has_point(mouse):
					var selection := _arguments()
					selection.recipe = int(smelts[i].out)
					bag.request("kiln_recipe",selection)
					return
		if event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
			_transfer(bag,mouse,event.button_index==MOUSE_BUTTON_RIGHT)
		return
	if station.get("fire")!=null:
		if event.button_index==MOUSE_BUTTON_LEFT:
			bag.message = ""
			_fire_click(bag,mouse)
		return
	var all_rows := visible_recipes(bag)
	if all_rows.size()>PAGE_SIZE and Rect2(20,12,341,519).has_point(mouse):
		var step := 0
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP: step = -1
			MOUSE_BUTTON_WHEEL_DOWN: step = 1
			MOUSE_BUTTON_LEFT:
				for i in 2:
					if _page_button(i).has_point(mouse):
						step = 2*i-1
		if step!=0:
			var next := clampi(page+step,0,(all_rows.size()-1)/PAGE_SIZE)
			if page!=next:
				page = next
				recipe = all_rows[page*PAGE_SIZE]
				valid = false
			bag.queue_redraw()
			return
	if event.button_index!=MOUSE_BUTTON_LEFT:
		return
	bag.message = ""
	var rows := all_rows.slice(page*PAGE_SIZE,(page+1)*PAGE_SIZE)
	for i in rows.size():
		if Rect2(_row(i),Vector2(333,41)).has_point(mouse):
			recipe = rows[i]
			valid = false
			bag.queue_redraw()
			return
	var args := _arguments()
	if valid and recipe in all_rows and MAKE.has_point(mouse):
		var chosen: Dictionary = Contract.catalog.recipes[recipe]
		if _stackable(chosen):
			if ALL.has_point(mouse):
				args.all = true
			elif not ONE.has_point(mouse):
				return
		args.recipe = int(chosen.code)
		bag.request("craft",args)
		return
	for i in _queue().size():
		var job: Dictionary = _queue()[i]
		if job.owner==bag.owner_id and Rect2(_task(i),Vector2(106,111)).has_point(mouse):
			args.target = job.id
			bag.request("cancel_job",args)
	if not station.is_empty():
		for i in station.output.size():
			if station.output[i] and Rect2(_slot(i),bag.CELL).has_point(mouse):
				args.slot = i
				bag.request("withdraw",args)


func draw(bag) -> void:
	var o := _origin(bag)
	var mouse: Vector2 = bag.mouse()-o
	if station.get("fire")!=null:
		_fire(bag,o,mouse)
		return
	if _table():
		bag._box(o+SWITCH.position,SWITCH.size,Color("365040") if SWITCH.has_point(mouse) else INK,3,GOLD,1)
		var used: int = station.input.size()-station.input.count(null)
		bag._text(o+SWITCH.position+Vector2(0,28),"Zur Herstellung" if storage else "Eingabe    %d / 8"%used,17,GOLD,205,HORIZONTAL_ALIGNMENT_CENTER)
	if station.get("kiln")!=null or (_table() and storage):
		_storage(bag,o,mouse)
		return
	bag._text(o+Vector2(26,46),"Rezepte",21,GOLD)
	bag._text(o+Vector2(400,46),"Rucksack" if station.is_empty() else _table_name(),21,GOLD)
	bag.draw_line(o+Vector2(377,28),o+Vector2(377,549),bag.EDGE,1)
	var recipes: Array = Contract.catalog.recipes
	var all_rows := visible_recipes(bag)
	if all_rows.size()>PAGE_SIZE:
		var last := (all_rows.size()-1)/PAGE_SIZE
		bag._text(o+Vector2(184,43),"%d / %d"%[page+1,last+1],17,MUTED)
		for index in 2:
			var button := _page_button(index)
			var enabled := page>0 if index==0 else page<last
			bag._box(o+button.position,button.size,Color("365040") if enabled and button.has_point(mouse) else INK,2)
			bag._text(o+button.position+Vector2(0,26),"‹" if index==0 else "›",24,GOLD if enabled else MUTED,41,HORIZONTAL_ALIGNMENT_CENTER)
	var rows := all_rows.slice(page*PAGE_SIZE,(page+1)*PAGE_SIZE)
	for line in rows.size():
		var i: int = rows[line]
		var p := _row(line)
		var r: Dictionary = recipes[i]
		var item: Dictionary = Contract.items[int(r.out)]
		var hover := Rect2(p,Vector2(333,41)).has_point(mouse)
		bag._box(o+p,Vector2(333,41),Color("365040") if i==recipe else Color("2b463b") if hover else Color("10211f"),9,GOLD if recipe==i else INK,2 if i==recipe else 0)
		bag.draw_texture_rect(Contract.icon(int(r.out)),Rect2(o+p+Vector2(8,1),Vector2(38,38)),false)
		bag._text(o+p+Vector2(54,27),item.name,16,WHITE,203)
		var where := "Tisch" if r.hand_ms==0 else "Hand" if r.bench_ms==0 else "Beide"
		bag._text(o+p+Vector2(254,28),where,14,MUTED,66,HORIZONTAL_ALIGNMENT_RIGHT)
	var list := _queue()
	if recipe >= 0:
		_details(bag,o,mouse,list,recipes[recipe])
	else:
		valid = false
		bag._text(o+Vector2(400,130),"Keine Rezepte freigeschaltet.",18,MUTED)
	bag._text(o+Vector2(400,302),"Aufträge    %d / %d" % [list.size(),Contract.catalog.inventory.jobs],17)
	bag._text(o+Vector2(576,302),"Eigene Aufträge zum Abbrechen anklicken",15,MUTED,397,HORIZONTAL_ALIGNMENT_RIGHT)
	for i in int(Contract.catalog.inventory.jobs):
		var p := _task(i)
		var over := Rect2(p,Vector2(106,111)).has_point(mouse)
		bag._box(o+p,Vector2(106,111),Color("10211f"),10)
		if i>=list.size():
			bag._text(o+p+Vector2(0,63),str(i+1),19,Color("96a997"),106,HORIZONTAL_ALIGNMENT_CENTER)
			continue
		var job: Dictionary = list[i]
		var title := "Wartet"
		if job.owner == bag.owner_id:
			bag._text(o+p+Vector2(83,21),"×",17,RED if over else MUTED)
		var runs := int(job.get("count",1))
		if runs>1:
			bag.draw_texture_rect(Contract.icon(int(job.product.id)),Rect2(o+p+Vector2(32,3),Vector2(42,42)),false)
			bag._text(o+p+Vector2(0,60),"%d → %d" % [runs,runs*job.product.n],15,GOLD,106,HORIZONTAL_ALIGNMENT_CENTER)
		else:
			bag._stack(o+p+Vector2(23,5),int(job.product.id),int(job.product.n))
		if i==0:
			var left := int(job.end_ms)-Time.get_ticks_msec()-clock_delta
			title = "%d s" % ceili(left/1000.0) if left>0 else "Platz fehlt"
			var width := 86*clampf(1-left/float(job.ms),0,1)
			bag._box(o+p+Vector2(10,95),Vector2(86,5),INK,2)
			if width>0:
				bag._box(o+p+Vector2(10,95),Vector2(width,5),GREEN,2)
		bag._text(o+p+Vector2(0,82),title,15,WHITE if job.owner==bag.owner_id else MUTED,106,HORIZONTAL_ALIGNMENT_CENTER)
	if not station.is_empty():
		bag._text(o+Vector2(400,449),"Ausgabe   ·   Zutaten zuerst aus Eingabe, dann Ausgabe und Inventar",17)
		for i in station.output.size():
			var p := _slot(i)
			var over := Rect2(p,bag.CELL).has_point(mouse)
			bag._box(o+p,bag.CELL,Color("40634e") if over else Color("10211f"),9)
			if station.output[i]:
				bag._stack(o+p,int(station.output[i].id),int(station.output[i].n))
	else:
		bag._text(o+Vector2(400,492),"Fertige Gegenstände landen im Rucksack.",18)
		bag._text(o+Vector2(400,522),"Ist kein Platz frei, wartet die Herstellung.",16,MUTED)
	bag._text(o+Vector2(400,557),bag.message if bag.message else "%s oder %s    Schließen" % [Prefs.label("inv"),Prefs.label("craft")],16,RED if bag.message else MUTED,570)


func _details(bag,o: Vector2,mouse: Vector2,list: Array,chosen: Dictionary) -> void:
	var item: Dictionary = Contract.items[int(chosen.out)]
	var duration := int(chosen.hand_ms if station.is_empty() else chosen.bench_ms)
	bag.draw_texture_rect(Contract.icon(int(chosen.out)),Rect2(o+Vector2(399,83),Vector2(72,72)),false)
	bag._text(o+Vector2(487,112),"%d × %s" % [chosen.n,item.name],25)
	var info := []
	if chosen.hand_ms>0:
		info.append("Rucksack   %d s" % (chosen.hand_ms/1000))
	if chosen.bench_ms>0:
		info.append(_table_name()+"   %d s" % (chosen.bench_ms/1000))
	bag._text(o+Vector2(487,144),"     ·     ".join(info),17,MUTED)
	var runs := 65535
	var cost := []
	for ingredient in chosen.cost:
		var id := int(ingredient[0])
		var count: int = _count(bag.slots,id) + _count(station.get("output",[]),id) + _count(station.get("input",[]),id)
		runs = mini(runs,count/int(ingredient[1]))
		cost.append("%s    %d / %d" % [Contract.items[id].name,count,ingredient[1]])
	var available := runs>0
	var stackable := _stackable(chosen)
	var merge := stackable and list.any(func(job): return job.owner==bag.owner_id and job.recipe==chosen.code)
	bag._text(o+Vector2(400,191),"Zutaten     " + "     ·     ".join(cost),18,GREEN if available else RED)
	var label := "Herstellen     ·     %d s" % (duration/1000)
	valid = false
	if not merge and list.size()>=Contract.catalog.inventory.jobs:
		label = "Alle Plätze belegt"
	elif not available:
		label = "Zutaten fehlen"
	elif bag.waiting:
		label = "Warte auf Bestätigung …"
	else:
		valid = true
	_button(bag,o,mouse,ONE if stackable else MAKE,label)
	if stackable:
		_button(bag,o,mouse,ALL,"Alle herstellen   ·   %d Stück" % (runs*chosen.n))


func _button(bag, o: Vector2, mouse: Vector2, rect: Rect2, label: String) -> void:
	var fill := Color("ffecaf") if rect.has_point(mouse) else GOLD
	bag._box(o+rect.position,rect.size,fill if valid else Color("30493b"),12)
	bag._text(o+rect.position+Vector2(0,32),label,17,INK if valid else MUTED,rect.size.x,HORIZONTAL_ALIGNMENT_CENTER)


const FUEL := Rect2(400,136,573,78)
const IGNITE := Rect2(400,336,276,51)
const STOP := Rect2(697,336,276,51)


func _fish_rows() -> Array:
	return Contract.catalog.items.filter(func(i): return i.get("raw_fish",false))


func _fish_button(row: int) -> Rect2:
	return Rect2(40,140+row*64,305,56)


func _fire_click(bag, mouse: Vector2) -> void:
	var args := _arguments()
	var rows := _fish_rows()
	for row in rows.size():
		if _fish_button(row).has_point(mouse):
			args.item = int(rows[row].id)
			bag.request("cook",args)
			return
	if FUEL.has_point(mouse):
		bag.request("fuel",args)
	elif IGNITE.has_point(mouse) and not station.fire.due:
		bag.request("ignite",args)
	elif STOP.has_point(mouse) and station.fire.due:
		bag.request("extinguish",args)
	else:
		for i in station.output.size():
			if station.output[i] and Rect2(_slot(i),bag.CELL).has_point(mouse):
				args.slot = i
				bag.request("withdraw",args)


func _fire(bag, o: Vector2, mouse: Vector2) -> void:
	var fire: Dictionary = station.fire
	var on: bool = fire.due>0
	var wood := int(fire.wood)
	var remain := maxi(0,int(fire.due)-Time.get_ticks_msec()-clock_delta) if on else int(fire.left)
	var total := ceili((remain+(wood-1)*180000)/1000.0) if wood else 0
	bag._text(o+Vector2(26,46),"Kochen",21,GOLD)
	bag._box(o+Vector2(26,65),Vector2(333,465),Color("10211f"),5)
	bag._text(o+Vector2(42,98),"Fisch braten",21,WHITE)
	bag._text(o+Vector2(42,124),"Pro Klick eine Portion einreihen",16,MUTED)
	var rows := _fish_rows()
	var meal = fire.get("meal")
	var queue: Array = ([meal] + fire.waiting) if meal!=null else []
	for row in rows.size():
		var button := _fish_button(row)
		var id := int(rows[row].id)
		var count := _count(bag.slots,id)
		var active: bool = count>0 and (queue.size()<3 or queue.any(func(m): return m.raw==id and m.count<rows[row].stack))
		bag._box(o+button.position,button.size,Color("3d654f") if button.has_point(mouse) else INK,3)
		bag.draw_texture_rect(Contract.icon(id),Rect2(o+button.position+Vector2(8,5),Vector2(46,46)),false)
		bag._text(o+button.position+Vector2(67,35),rows[row].name,18,WHITE if active else MUTED)
		bag._text(o+button.position+Vector2(200,35),"× %d"%count,17,GOLD if active else MUTED,85,HORIZONTAL_ALIGNMENT_RIGHT)
	var ms := int(Contract.catalog.timing.roast_ms)
	var status := "Wähle einen Fisch." if on else "Feuer entfachen"
	var left := ms
	if meal!=null:
		left = maxi(0,int(meal.due)-Time.get_ticks_msec()-clock_delta) if meal.due else int(meal.left)
		status = "%s   ·   %d s"%[Contract.items[int(meal.raw)].name,ceili(left/1000.0)] if meal.due else "Pausiert   ·   "+("Ausgabe voll" if on else "Feuer aus")
	bag._text(o+Vector2(42,318),status,17,GOLD,300,HORIZONTAL_ALIGNMENT_CENTER)
	bag._box(o+Vector2(42,337),Vector2(300,8),INK,2)
	if left<ms:
		bag._box(o+Vector2(42,337),Vector2(300*(1.0-left/float(ms)),8),GREEN,2)
	bag._text(o+Vector2(42,381),"Kochaufträge",17,WHITE)
	for i in 3:
		var pos := o+Vector2(58+i*103,397)
		bag._box(pos,bag.CELL,Color("3d654f") if i==0 and meal else INK,5)
		if i<queue.size():
			bag._stack(pos,int(queue[i].raw),1)
			bag._text(pos+Vector2(0,79),"× %d"%int(queue[i].count),15,GOLD,60,HORIZONTAL_ALIGNMENT_CENTER)
	bag._text(o+Vector2(42,509),"%d s pro Fisch   ·   +20 Nahrung"%int(ms/1000),16,MUTED,300,HORIZONTAL_ALIGNMENT_CENTER)
	bag.draw_line(o+Vector2(377,28),o+Vector2(377,549),bag.EDGE,1)
	bag._text(o+Vector2(400,46),"Lagerfeuer",21,GOLD)
	bag._text(o+Vector2(400,46),"Brennt" if on else "Erloschen",18,GREEN if on else MUTED,573,HORIZONTAL_ALIGNMENT_RIGHT)
	bag._text(o+Vector2(400,112),"Brennstoff",18,WHITE)
	bag._text(o+Vector2(400,112),"%d Holz im Inventar"%_count(bag.slots,80),16,MUTED,573,HORIZONTAL_ALIGNMENT_RIGHT)
	bag._box(o+FUEL.position,FUEL.size,Color("355542") if FUEL.has_point(mouse) else Color("10211f"),5)
	bag._box(o+FUEL.position+Vector2(9,9),bag.CELL,INK,4)
	if wood:
		bag._stack(o+FUEL.position+Vector2(9,9),80,wood)
	bag._text(o+Vector2(490,184),"%d / 20 Holz"%wood,20)
	bag._text(o+Vector2(490,183),"Holz nachlegen   +",18,GOLD,460,HORIZONTAL_ALIGNMENT_RIGHT)
	bag._text(o+Vector2(400,256),"Restbrenndauer",18)
	bag._text(o+Vector2(400,256),"%02d:%02d" % [floori(total/60.0),total%60],20,GOLD,573,HORIZONTAL_ALIGNMENT_RIGHT)
	bag._box(o+Vector2(400,274),Vector2(573,6),INK,2)
	if wood and remain>0:
		bag._box(o+Vector2(400,274),Vector2(573*minf(1,remain/180000.0),6),GOLD,2)
	bag._text(o+Vector2(400,310),"1 Holz brennt 3 Minuten und ergibt 1 Kohle.",16,MUTED)
	for button in [IGNITE,STOP]:
		var active: bool = not bag.waiting and on==(button==STOP)
		var fill := Color("ffe6a9") if button.has_point(mouse) else GOLD
		bag._box(o+button.position,button.size,fill if active else Color("30493b"),5)
		bag._text(o+button.position+Vector2(0,33),"Entfachen" if button==IGNITE else "Löschen",19,INK if active else MUTED,276,HORIZONTAL_ALIGNMENT_CENTER)
	bag._text(o+Vector2(400,449),"Ausgabe     ·     Zum Entnehmen anklicken",17)
	for i in station.output.size():
		var p := _slot(i)
		bag._box(o+p,bag.CELL,Color("40634e") if Rect2(p,bag.CELL).has_point(mouse) else Color("10211f"),5)
		if station.output[i]:
			bag._stack(o+p,int(station.output[i].id),int(station.output[i].n))
	bag._text(o+Vector2(400,557),bag.message,16,RED,570)


func _cells(bag) -> Array:
	var result := []
	var bag_y := 106 if _table() else 66
	var input_y := 102 if _table() else 318
	for i in bag.slots.size():
		result.append(["bag",i,Vector2(24+i%9*63,bag_y+i/9*65),bag.slots[i]])
	for i in station.input.size():
		result.append(["input",i,Vector2(648+i%4*72,input_y+i/4*70),station.input[i]])
	if not _table():
		result.append(["fuel",0,Vector2(648,398),station.kiln.fuel])
	for i in station.output.size():
		var y := 296 if _table() else 496
		result.append(["output",i,Vector2(648+i%4*72,y+i/4*65),station.output[i]])
	return result


func _transfer(bag,mouse: Vector2,single: bool) -> void:
	for cell in _cells(bag):
		if cell[3] and Rect2(cell[2],bag.CELL).has_point(mouse):
			bag.message = ""
			var a := _arguments()
			a.slot = cell[1]
			if cell[0]=="output":
				bag.request("withdraw",a)
			else:
				a.put = cell[0]=="bag"
				a.single = single
				a.fuel = not _table() and (cell[0]=="fuel" or (a.put and int(cell[3].id) in [80,98]))
				bag.request("transfer",a)
			return


func _storage(bag,o: Vector2,mouse: Vector2) -> void:
	bag._text(o+Vector2(24,46),"Dein Inventar",22,GOLD)
	bag.draw_line(o+Vector2(610,26),o+Vector2(610,522),bag.EDGE,1)
	var hint_y := 465 if _table() else 497
	bag._text(o+Vector2(24,hint_y),"Linksklick verschiebt den Stapel. Rechtsklick verschiebt ein Stück.",16,MUTED)
	if _table():
		bag._text(o+Vector2(24,81),"Schnellleiste und Rucksack",16,MUTED)
		bag._text(o+Vector2(648,86),"Eingabe",17,GOLD)
		bag._text(o+Vector2(648,277),"Ausgabe",17,GOLD)
	else:
		_kiln_status(bag,o,mouse)
	if bag.message:
		bag._text(o+Vector2(24,545),bag.message,16,RED,950 if _table() else 570)
	for cell in _cells(bag):
		var pos: Vector2 = cell[2]
		var hover := Rect2(pos,bag.CELL).has_point(mouse)
		bag._box(o+pos,bag.CELL,Color("365040") if hover else INK,8,GOLD if hover else bag.EDGE,0 if _table() else 1)
		if cell[3]:
			bag._stack(o+pos,int(cell[3].id),int(cell[3].n))
			if hover and not bag.message:
				bag._text(o+Vector2(24,hint_y+40),Contract.items[int(cell[3].id)].name,18,GOLD)


func _smelts(bag) -> Array:
	var rows := []
	for r in Contract.catalog.smelts:
		if r.get("level",0)<=bag.level() and r.get("mining",0)<=bag.mining_level():
			rows.append(r)
	return rows


func _smelt_row(i: int) -> Rect2:
	return Rect2(634,56+i*57,360,54)


func _kiln_status(bag,o: Vector2,mouse: Vector2) -> void:
	var k: Dictionary = station.kiln
	var rows := _smelts(bag)
	var selected := int(k.get("recipe",0))
	var status := "Wähle ein Rezept für den Brennofen."
	bag._text(o+Vector2(634,42),"Brennofen",22,GOLD)
	bag._text(o+Vector2(805,41),"Rezept wählen",16,MUTED,189,HORIZONTAL_ALIGNMENT_RIGHT)
	for i in rows.size():
		var r: Dictionary = rows[i]
		var id := int(r.out)
		var chosen := selected==id
		var rect := _smelt_row(i)
		var p := o+rect.position
		var fill := Color("365040") if chosen else Color("2b463b") if rect.has_point(mouse) else Color("10211f")
		bag._box(p,rect.size,fill,1,GOLD if chosen else INK,2 if chosen else 0)
		bag.draw_texture_rect(Contract.icon(id),Rect2(p+Vector2(7,6),Vector2(42,42)),false)
		bag._text(p+Vector2(57,22),"1 × "+Contract.items[id].name,16,GOLD if chosen else WHITE)
		bag._text(p+Vector2(308,22),"30 s",15,MUTED)
		var missing := false
		var costs := PackedStringArray()
		for cost in r.cost:
			var have := _count(station.input,int(cost[0]))
			missing = missing or have<cost[1]
			costs.append("%s  %d / %d"%[Contract.items[int(cost[0])].name,have,cost[1]])
		bag._text(p+Vector2(57,43),"   ·   ".join(costs),15,RED if missing else GREEN)
		if chosen:
			if missing:
				status = "Zutaten fehlen in der Eingabe."
			elif not k.fuel and not k.left:
				status = "Lege Holz oder Kohle nach."
			else:
				status = "Ausgabe voll. Nimm einen Stapel heraus."
	bag._text(o+Vector2(648,306),"Eingabe",17,GOLD)
	bag._text(o+Vector2(648,485),"Ausgabe",17,GOLD)
	var left := clampi(int(k.due)-Time.get_ticks_msec()-clock_delta,0,30000)
	var fuel := Contract.items[int(k.fuel.id)].name as String if k.fuel else "Holz oder Kohle"
	bag._text(o+Vector2(725,420),"Brennstoff   ·   "+fuel,17,GOLD)
	bag._text(o+Vector2(725,446),"%d s Restglut"%ceili((k.left+left)/1000.0),16,WHITE)
	if k.product:
		status = "%s   ·   noch %d s"%[Contract.items[int(k.product)].name,ceili(left/1000.0)]
		if selected!=int(k.product):
			status += "   →   "+(Contract.items[selected].name if selected else "Rezept wählen")
	bag._text(o+Vector2(24,430),status,18,WHITE if k.product else GOLD,565)
	bag._box(o+Vector2(24,448),Vector2(562,8),INK,1)
	if k.product and left<30000:
		bag._box(o+Vector2(24,448),Vector2(562*(1-left/30000.0),8),GOLD,1)
