extends RefCounted

const INK := Color("192e2a")
const GOLD := Color("f4cf84")
const WHITE := Color("fff3dc")
const MUTED := Color("b4c6b6")
const GREEN := Color("9ae6bd")
const RED := Color("ffa98d")
var station := {}
var jobs := []
var recipe := 1
var clock_delta := 0
var valid := false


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
	for i in Contract.catalog.recipes.size():
		if Contract.catalog.recipes[i].level <= bag.level():
			indices.append(i)
	if not indices.has(recipe):
		recipe = -1 if indices.is_empty() else indices[0]
		valid = false
	return indices


func handle(bag, event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		bag.queue_redraw()
	if not (event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT):
		return
	var mouse: Vector2 = bag.mouse()-_origin(bag)
	bag.message = ""
	var rows := visible_recipes(bag)
	for i in rows.size():
		if Rect2(_row(i),Vector2(333,41)).has_point(mouse):
			recipe = rows[i]
			valid = false
			bag.queue_redraw()
			return
	var args := _arguments()
	if valid and Rect2(400,218,573,50).has_point(mouse):
		args.recipe = int(Contract.catalog.recipes[recipe].code)
		bag.request("craft",args)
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
	bag._text(o+Vector2(26,46),"Rezepte",21,GOLD)
	bag._text(o+Vector2(400,46),"Rucksack" if station.is_empty() else "Werkbank",21,GOLD)
	bag.draw_line(o+Vector2(377,28),o+Vector2(377,549),bag.EDGE,1)
	var recipes: Array = Contract.catalog.recipes
	var rows := visible_recipes(bag)
	for line in rows.size():
		var i := rows[line]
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
		bag._text(o+Vector2(400,449),"Ausgabe     ·     Zum Entnehmen anklicken",17)
		for i in station.output.size():
			var p := _slot(i)
			var over := Rect2(p,bag.CELL).has_point(mouse)
			bag._box(o+p,bag.CELL,Color("40634e") if over else Color("10211f"),9)
			if station.output[i]:
				bag._stack(o+p,int(station.output[i].id),int(station.output[i].n))
	else:
		bag._text(o+Vector2(400,492),"Fertige Gegenstände landen im Rucksack.",18)
		bag._text(o+Vector2(400,522),"Ist kein Platz frei, wartet die Herstellung.",16,MUTED)
	bag._text(o+Vector2(400,557),bag.message if bag.message else "%s    Inventar       ·       %s    Schließen" % [Prefs.label("inv"),Prefs.label("craft")],16,RED if bag.message else MUTED,570)


func _details(bag,o: Vector2,mouse: Vector2,list: Array,chosen: Dictionary) -> void:
	var item: Dictionary = Contract.items[int(chosen.out)]
	var duration := int(chosen.hand_ms if station.is_empty() else chosen.bench_ms)
	bag.draw_texture_rect(Contract.icon(int(chosen.out)),Rect2(o+Vector2(399,83),Vector2(72,72)),false)
	bag._text(o+Vector2(487,112),"%d × %s" % [chosen.n,item.name],25)
	var info := []
	if chosen.hand_ms>0:
		info.append("Rucksack   %d s" % (chosen.hand_ms/1000))
	if chosen.bench_ms>0:
		info.append("Werkbank   %d s" % (chosen.bench_ms/1000))
	bag._text(o+Vector2(487,144),"     ·     ".join(info),17,MUTED)
	var available := true
	var cost := []
	for ingredient in chosen.cost:
		var id := int(ingredient[0])
		var count: int = _count(bag.slots,id)
		available = available and count>=ingredient[1]
		cost.append("%s    %d / %d" % [Contract.items[id].name,count,ingredient[1]])
	bag._text(o+Vector2(400,191),"Zutaten     " + "     ·     ".join(cost),18,GREEN if available else RED)
	var label := "Herstellen     ·     %d s" % (duration/1000)
	valid = false
	if duration<=0:
		label = "An der Werkbank herstellen" if station.is_empty() else "Im Rucksack herstellen"
	elif list.size()>=Contract.catalog.inventory.jobs:
		label = "Alle Auftragsplätze sind belegt"
	elif not available:
		label = "Zutaten fehlen"
	elif bag.waiting:
		label = "Warte auf Bestätigung …"
	else:
		valid = true
	var glow := Rect2(400,218,573,50).has_point(mouse)
	bag._box(o+Vector2(400,218),Vector2(573,50),(Color("ffecaf") if glow else GOLD) if valid else Color("30493b"),12)
	bag._text(o+Vector2(400,250),label,19,INK if valid else MUTED,573,HORIZONTAL_ALIGNMENT_CENTER)
