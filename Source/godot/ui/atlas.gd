extends Control
## One texture per discovered tile. Unknown pixels stay transparent.

const SIDE := 32
const PAPER := Color("f7efd9")
const INK := Color("191d34")
const DIM := Color("b1bdd2")
const GOLD := Color("ffda87")
const MINT := Color("94e6ce")
const STEPS := [3,4,6,8,10,14,20,28]
const CACHE := 384

var game
var epoch := 0
var tiles := {}
var window := Rect2i()
var captured := false
var focus_id := ""
var shown := {}
var dragging := false
var middle := Vector2.ZERO
var zoom := 3
var scroll := 0
var cursor := Vector2.ZERO
var next_send := 0
var font := FontVariation.new()
var controls := []
var boxes := {}


func _ready() -> void:
	hide()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	font.base_font = preload("res://ui/art/space-grotesk.ttf")
	font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"):650}


func clear(serial: int) -> void:
	if visible:
		close()
	epoch = serial
	window = Rect2i()
	tiles.clear()
	shown.clear()
	focus_id = ""
	scroll = 0


func open() -> void:
	game.aim.cancel()
	captured = Input.mouse_mode==Input.MOUSE_MODE_CAPTURED
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	cursor = get_local_mouse_position()
	dragging = false
	focus_id = game.player_id
	next_send = 0
	show()
	_follow()
	_request()


func close() -> void:
	hide()
	window = Rect2i()
	dragging = false
	if game.connection and not game.connection.stopped and game.world:
		_send([])
	if captured:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _area() -> Rect2:
	return Rect2(24,78,size.x-320,size.y-144)


func _pos(id: String) -> Vector2:
	var p: Array = game.players[id].body.p
	return Vector2(p[0],p[2])


func _follow() -> void:
	if game.players.has(focus_id):
		middle = _pos(focus_id)


func _scale_px() -> float:
	var area := _area()
	return maxf(STEPS[zoom],ceilf(maxf(area.size.x,area.size.y)/(15.0*SIDE)))


func _screen(p: Vector2) -> Vector2:
	return _area().get_center() + (p-middle)*_scale_px()


func _world(p: Vector2) -> Vector2:
	return middle + (p-_area().get_center())/_scale_px()


func _process(_delta: float) -> void:
	if visible:
		_follow()
		if Time.get_ticks_msec()>=next_send:
			_request()
		queue_redraw()


func _request() -> void:
	next_send = Time.get_ticks_msec()+110
	var area := _area()
	var first := Vector2i((_world(area.position)/SIDE).floor())
	var last := Vector2i((_world(area.end)/SIDE).ceil())
	var next := Rect2i(first,(last-first).min(Vector2i(16,16)))
	if next==window:
		return
	window = next
	var known := []
	for at in tiles:
		if window.has_point(at):
			known.append([at.x,at.y])
	_send(known)


func _send(known: Array) -> void:
	var a := window.position
	game.connection.send({"t":"map","world":game.world,"epoch":epoch,"at":[a.x,a.y],
			"size":[window.size.x,window.size.y],"known":known})


func receive(m: Dictionary) -> void:
	if m.world!=game.world or epoch!=m.epoch:
		return
	for tile in m.tiles:
		var at := Vector2i(tile.at[0],tile.at[1])
		var bits := Marshalls.base64_to_raw(tile.mask)
		var data := Marshalls.base64_to_raw(tile.terrain)
		if bits.size()!=SIDE*SIDE/8:
			continue
		var image := Image.create_empty(SIDE,SIDE,false,Image.FORMAT_RGBA8)
		var details := PackedByteArray()
		details.resize(SIDE*SIDE*2)
		details.fill(255)
		var k := 0
		for i in SIDE*SIDE:
			if not (bits[i>>3] & (1<<(i%8))):
				continue
			if k+5>data.size():
				return
			image.set_pixel(i%SIDE,i/SIDE,Color8(data[k],data[k+1],data[k+2]))
			details[i*2] = data[k+3]
			details[i*2+1] = data[k+4]
			k+=5
		if k!=data.size():
			continue
		tiles[at] = {"texture":ImageTexture.create_from_image(image),"details":details}
	if tiles.size()>CACHE:
		for key in tiles.keys():
			if not window.has_point(key):
				tiles.erase(key)
				if tiles.size()<=CACHE:
					break
	queue_redraw()


func _zoom(by: int, anchor: Vector2) -> void:
	var before := _world(anchor)
	zoom = clampi(zoom+by,0,STEPS.size()-1)
	if anchor!=_area().get_center():
		middle += before-_world(anchor)
		focus_id = ""
	_limit()


func _limit() -> void:
	var border := Vector2.ONE*float(Contract.wire.limits.max_world_axis)
	middle = middle.clamp(-border,border)


func _activate(id: String) -> void:
	match id:
		"close": close()
		"+": _zoom(1,_area().get_center())
		"-": _zoom(-1,_area().get_center())
		"home": focus_id = game.player_id
		_:
			if id.begins_with("pin/"):
				var owner := id.substr(4)
				shown[owner] = not shown.get(owner,false)
				if not shown[owner] and focus_id==owner:
					focus_id = ""
			else:
				focus_id = id
				shown[id] = true
	_follow()


func handle(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ESCAPE,KEY_M: close()
			KEY_HOME,KEY_SPACE: _activate("home")
			KEY_PLUS,KEY_EQUAL,KEY_KP_ADD: _activate("+")
			KEY_MINUS,KEY_KP_SUBTRACT: _activate("-")
	if event is InputEventMouseMotion:
		cursor = (cursor+event.relative).clamp(Vector2.ZERO,size) if Input.mouse_mode==Input.MOUSE_MODE_CAPTURED else event.position
		if dragging:
			middle -= event.relative/_scale_px()
			focus_id = ""
			_limit()
	if event is InputEventMouseButton:
		if Input.mouse_mode!=Input.MOUSE_MODE_CAPTURED:
			cursor = event.position
		if event.button_index==MOUSE_BUTTON_LEFT:
			dragging = event.pressed and _area().has_point(cursor)
			if event.pressed:
				for button in controls:
					if button.rect.has_point(cursor):
						_activate(button.id)
						break
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			var step := 1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -1
			if _area().has_point(cursor):
				_zoom(step,cursor)
			else:
				scroll = clampi(scroll-step,0,maxi(0,game.players.size()-2))
	queue_redraw()


func _text(p: Vector2, value: String, px := 17, color := PAPER, length := -1, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(font,p,value,align,length,px,color)


func _button(rect: Rect2, id: String, label: String, selected := false) -> void:
	controls.append({"rect":rect,"id":id})
	var tint := Color("565777") if rect.has_point(cursor) else Color("374961") if selected else Color("2a304b")
	if not boxes.has(tint):
		var style := StyleBoxFlat.new()
		style.set_corner_radius_all(10)
		style.bg_color = tint
		boxes[tint] = style
	draw_style_box(boxes[tint],rect)
	_text(rect.position+Vector2(0,rect.size.y/2+6),label,17,MINT if selected else PAPER,int(rect.size.x),HORIZONTAL_ALIGNMENT_CENTER)


func _info(at: Vector2i) -> String:
	var key := Vector2i(at.x>>5,at.y>>5)
	var location := "X %d    Z %d" % [at.x,at.y]
	if tiles.has(key):
		var i := 2*((at.x&31)+SIDE*(at.y&31))
		var details: PackedByteArray = tiles[key].details
		if details[i+1]<Contract.catalog.world.biomes.size():
			return "%s    ·    Höhe %d    ·    %s" % [location,details[i],Contract.catalog.world.biomes[details[i+1]]]
	return location+"    ·    Unerkundet"


func _marker(id: String) -> void:
	var actor: Dictionary = game.players[id]
	var self_id: bool = id==game.player_id
	if actor.dead or (not self_id and not shown.get(id,false)):
		return
	var p := _screen(_pos(id))
	if not _area().grow(-19).has_point(p):
		return
	var angle: float = actor.body.yaw
	var d := Vector2(-sin(angle),-cos(angle))
	var n := d.orthogonal()
	var tint := GOLD if self_id else MINT
	draw_circle(p,15,INK,true,-1,true)
	draw_colored_polygon(PackedVector2Array([p+d*13,p-d*9+n*9,p-d*5,p-d*9-n*9]),tint)
	if not self_id and _area().grow(-65).has_point(p):
		draw_rect(Rect2(p+Vector2(-58,17),Vector2(116,24)),INK)
		_text(p+Vector2(-58,35),actor.name,15,MINT,116,HORIZONTAL_ALIGNMENT_CENTER)


func _draw() -> void:
	controls.clear()
	var area := _area()
	var sidebar := area.end.x+20
	var scale_px := _scale_px()
	draw_rect(Rect2(Vector2.ZERO,size),INK)
	_text(Vector2(28,52),game.profile.get("world_name","Weltkarte"),30,GOLD,int(sidebar-452))
	_text(Vector2(sidebar-434,49),"Persönliche Karte     ·     Raster 8 × 8",17,DIM)
	_button(Rect2(size.x-198,18,174,42),"close","M    Schließen")
	draw_rect(area,Color("232a44"))
	for at in tiles:
		var origin := _screen(Vector2(at*SIDE)).round()
		var rect := Rect2(origin,Vector2.ONE*SIDE*scale_px)
		if rect.intersects(area):
			var part := rect.intersection(area)
			draw_texture_rect_region(tiles[at].texture,part,Rect2((part.position-origin)/scale_px,part.size/scale_px))
	var start := _world(area.position).floor()
	for axis in 2:
		var offset := posmod(-int(start[axis]),8)
		while true:
			var p := area.position
			p[axis] = roundf(_screen(start+Vector2.ONE*offset)[axis])
			if p[axis]>=area.end[axis]:
				break
			if p[axis]>=area.position[axis]:
				var q := p
				q[1-axis] = area.end[1-axis]
				draw_line(p,q,Color("e1e6ff1c"),1)
			offset+=8
	for id in game.players:
		if id!=game.player_id:
			_marker(id)
	if game.players.has(game.player_id):
		_marker(game.player_id)
	var north := area.position+Vector2(44,48)
	draw_circle(north,30,INK,true,-1,true)
	_text(north+Vector2(-6,-5),"N",17,GOLD)
	draw_colored_polygon(PackedVector2Array([north,north+Vector2(-7,17),north+Vector2(7,17)]),GOLD)
	var at := _world(cursor) if area.has_point(cursor) else middle
	_text(Vector2(28,size.y-28),_info(Vector2i(at.floor())),18,PAPER,int(area.size.x-232))
	var bar := Vector2(area.end.x-172,size.y-35)
	var blocks := 4 if scale_px>16 else 8
	draw_line(bar,bar+Vector2(blocks*scale_px,0),GOLD,3)
	_text(bar+Vector2(0,-10),"%d Blöcke" % blocks,14,GOLD)
	_text(Vector2(sidebar,105),"Ausschnitt",20)
	_button(Rect2(sidebar,122,47,44),"-","−")
	_button(Rect2(sidebar+55,122,47,44),"+","+")
	_button(Rect2(sidebar+110,122,142,44),"home","Zentrieren",focus_id==game.player_id)
	_text(Vector2(sidebar,199),"Ziehen zum Verschieben",16,DIM)
	_text(Vector2(sidebar,222),"Mausrad für Zoom",16,DIM)
	_text(Vector2(sidebar,273),"Spieler",20)
	_text(Vector2(sidebar,300),"Markieren oder Namen wählen",16,DIM)
	var ids: Array = game.players.keys().filter(func(id):return not game.players[id].dead)
	ids.sort()
	ids.erase(game.player_id)
	ids.push_front(game.player_id)
	scroll = mini(scroll, maxi(0,ids.size()-1))
	var row := 0
	for i in range(scroll,ids.size()):
		var y := 319+row*48
		if y+42>size.y-24:
			break
		var id: String = ids[i]
		var mine: bool = id==game.player_id
		var checked: bool = mine or shown.get(id,false)
		var pin := Vector2(sidebar+21,y+20)
		if not mine:
			_button(Rect2(sidebar,y,42,40),"pin/"+id,"",checked)
		draw_circle(pin,8,GOLD if mine else MINT if checked else DIM,checked,-1 if checked else 2,true)
		_button(Rect2(sidebar+50,y,202,40),id,"Ich" if mine else game.players[id].name,focus_id==id)
		row+=1
