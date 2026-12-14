extends RefCounted

const PANEL := Vector2(1020,624)
const INK := Color("1d2039")
const GOLD := Color("ffda8b")
const WHITE := Color("fff5df")
const MUTED := Color("b1bbd4")
const GREEN := Color("9ae6bd")
const RED := Color("ffa98d")
var station := {}
var jobs := []
var recipe := 1
var clock_delta := 0
var valid := false


func _origin(bag: Control) -> Vector2:
	return ((bag.size-PANEL)*0.5).floor()


func _queue() -> Array:
	return jobs if station.is_empty() else station.jobs


func _count(slots: Array, id: int) -> int:
	var n := 0
	for s in slots:
		if s and s.id == id:
			n += int(s.n)
	return n


func _slot(i: int) -> Vector2:
	return Vector2(400+(i%9)*64,508)


func _row(i: int) -> Vector2:
	return Vector2(26,86+i*50)


func _task(i: int) -> Vector2:
	return Vector2(400+i*117,320)


func _arguments() -> Dictionary:
	return {"station":station.get("id",""),"bench_rev":int(station.get("rev",0))}


func handle(bag, event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		bag.queue_redraw()
	if event is InputEventKey and event.pressed and not event.echo:
		if event.is_action_pressed("ui_cancel") or event.is_action_pressed("craft"):
			bag.toggle()
		elif event.is_action_pressed("inv"):
			bag.close_station()
			bag.crafting = false
			bag.queue_redraw()
	if not (event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT):
		return
	var mouse: Vector2 = bag.mouse()-_origin(bag)
	if Rect2(938,12,72,56).has_point(mouse):
		bag.toggle()
		return
	bag.message = ""
	for i in Contract.catalog.recipes.size():
		if Rect2(_row(i),Vector2(333,46)).has_point(mouse):
			recipe = i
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
	bag.draw_rect(Rect2(Vector2.ZERO,bag.size),Color("10162d99"))
	bag._box(o,PANEL,INK,25,Color("626486"),2)
	bag._text(o+Vector2(30,53),"Herstellen",32)
	bag._text(o+Vector2(399,51),"Rucksack" if station.is_empty() else "Werkbank",25,GOLD)
	bag._text(o+Vector2(952,52),"×",29,GOLD)
	var recipes: Array = Contract.catalog.recipes
	for i in recipes.size():
		var p := _row(i)
		var r: Dictionary = recipes[i]
		var item: Dictionary = Contract.items[int(r.out)]
		var hover := Rect2(p,Vector2(333,46)).has_point(mouse)
		bag._box(o+p,Vector2(333,46),Color("565273") if i==recipe else Color("444665") if hover else Color("2c304e"),9,GOLD if recipe==i else INK,2 if i==recipe else 0)
		bag.draw_texture_rect(Contract.icon(int(r.out)),Rect2(o+p+Vector2(8,4),Vector2(38,38)),false)
		bag._text(o+p+Vector2(54,29),item.name,16,WHITE,203)
		var where := "Tisch" if r.hand_ms==0 else "Hand" if r.bench_ms==0 else "Beide"
		if r.level>bag.level():
			where = "Stufe %d" % r.level
		bag._text(o+p+Vector2(254,28),where,14,MUTED,66,HORIZONTAL_ALIGNMENT_RIGHT)
	var chosen: Dictionary = recipes[recipe]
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
	var list := _queue()
	var label := "Herstellen     ·     %d s" % (duration/1000)
	valid = false
	if chosen.level>bag.level():
		label = "Benötigt Holzfällen auf Stufe %d" % chosen.level
	elif duration<=0:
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
	bag._box(o+Vector2(400,218),Vector2(573,50),(Color("ffecaf") if glow else GOLD) if valid else Color("363755"),12)
	bag._text(o+Vector2(400,250),label,19,INK if valid else MUTED,573,HORIZONTAL_ALIGNMENT_CENTER)
	bag._text(o+Vector2(400,302),"Aufträge    %d / %d" % [list.size(),Contract.catalog.inventory.jobs],17)
	bag._text(o+Vector2(576,302),"Eigene Aufträge zum Abbrechen anklicken",15,MUTED,397,HORIZONTAL_ALIGNMENT_RIGHT)
	for i in int(Contract.catalog.inventory.jobs):
		var p := _task(i)
		var over := Rect2(p,Vector2(106,111)).has_point(mouse)
		bag._box(o+p,Vector2(106,111),Color("313651"),10)
		if i>=list.size():
			bag._text(o+p+Vector2(0,63),str(i+1),19,Color("6b7396"),106,HORIZONTAL_ALIGNMENT_CENTER)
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
		bag._text(o+Vector2(400,491),"Ausgabe     ·     Zum Entnehmen anklicken",17)
		for i in station.output.size():
			var p := _slot(i)
			var over := Rect2(p,bag.CELL).has_point(mouse)
			bag._box(o+p,bag.CELL,Color("484d70") if over else Color("313651"),9)
			if station.output[i]:
				bag._stack(o+p,int(station.output[i].id),int(station.output[i].n))
	else:
		bag._text(o+Vector2(400,492),"Fertige Gegenstände landen im Rucksack.",18)
		bag._text(o+Vector2(400,522),"Ist kein Platz frei, wartet die Herstellung.",16,MUTED)
	bag._text(o+Vector2(400,602),bag.message if bag.message else "%s    Inventar       ·       %s    Schließen" % [Prefs.label("inv"),Prefs.label("craft")],16,RED if bag.message else MUTED,570)
