extends Control

const SYMBOLS := preload("res://ui/art/vitals.svg")
const STEP := 35
var track := StyleBoxFlat.new()
var fill := StyleBoxFlat.new()
var bag
var food := 100
var air := 100
var hp := 100
var font := FontVariation.new()
var background := StyleBoxFlat.new()
var until := 0
var damage_until := 0
var damage := ""
var left := 0
const FADE_MS := 420
const VISIBLE_MS := 3000
var gains: Array[Dictionary] = []
var research_second := -1


func _ready() -> void:
	position = Vector2(24,22)
	size = Vector2(185,62)
	font.base_font = preload("res://ui/art/space-grotesk.ttf")
	font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"):700}
	background.bg_color = Color("151627cf")
	background.set_corner_radius_all(14)
	track.bg_color = Color("ffffff28")
	track.set_corner_radius_all(4)
	fill.set_corner_radius_all(4)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()


func update_values(packet: Dictionary) -> void:
	until = Time.get_ticks_msec()+int(packet.protection)
	food = int(packet.food)
	air = ceili(packet.air)
	hp = int(packet.hp)
	show()
	queue_redraw()


func hurt(cause: String, amount: int) -> void:
	damage_until = Time.get_ticks_msec()+1350
	damage = tr("meters.damage").format({"cause":cause,"amount":int(amount)})
	queue_redraw()


func gained(id: int,count: int) -> void:
	gains.append({"id":id,"count":count,"start":-1})
	queue_redraw()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if not gains.is_empty():
		while not gains.is_empty() and gains[0].start>=0 and now-gains[0].start>=VISIBLE_MS+FADE_MS:
			gains.pop_front()
		queue_redraw()
	var seconds := maxi(0, ceili((until-now)/1000.0))
	if bag and not bag.research.is_empty() and research_second!=floori(now/1000.0):
		research_second = floori(now/1000.0)
		queue_redraw()
	if left!=seconds or (not damage.is_empty() and damage_until<=now):
		left = seconds
		if damage_until<=now:
			damage = ""
		queue_redraw()


func _meter(row: int, value: int, accent: Color) -> void:
	var y := row*STEP
	var critical := value<20
	fill.bg_color = Color("ff776c") if critical else accent
	draw_style_box(background,Rect2(0,y,185,27))
	draw_texture_rect_region(SYMBOLS,Rect2(12,y+6,15,15),Rect2(row*24,0,24,24),accent)
	draw_style_box(track,Rect2(36,y+10,104,7))
	if value>0:
		draw_style_box(fill,Rect2(36,y+10,1.04*mini(value,100),7))
	draw_string(font,Vector2(145,y+18),str(value),HORIZONTAL_ALIGNMENT_RIGHT,28,14,
			Color("ff9889") if critical else Color.WHITE)


func _draw() -> void:
	if bag:
		bag.journal.hud(self,bag)
	_meter(0,hp,Color("ff817a"))
	_meter(1,food,Color("ffd37a"))
	if air<100:
		_meter(2,air,Color("7bdfed"))
	if not damage.is_empty() or left>0:
		var y := STEP*(3 if air<100 else 2)
		draw_style_box(background,Rect2(0,y,185,27))
		var text := damage if damage else tr("meters.protection").format({"seconds":int(left)})
		draw_string(font,Vector2(6,y+18),text,HORIZONTAL_ALIGNMENT_CENTER,173,14,
				Color("ff9889") if damage else Color("98ebc0"))
	var top := STEP*(3 if air<100 else 2)
	if not damage.is_empty() or left>0:
		top += STEP
	var now := Time.get_ticks_msec()
	var offset := float(top)
	for gain in gains:
		if gain.start<0:
			if offset+STEP>get_viewport_rect().size.y-position.y-90:
				break
			gain.start = now
		var opacity := 1.0-smoothstep(VISIBLE_MS,VISIBLE_MS+FADE_MS,now-int(gain.start))
		var label := tr("meters.gained").format({"count":gain.count,"item":Contract.items[gain.id].name})
		draw_set_transform(Vector2(0,offset),0,Vector2(1,opacity))
		draw_rect(Rect2(0,0,185,26),Color("151627")*Color(1,1,1,0.78*opacity))
		draw_string(font,Vector2(12,18),label,HORIZONTAL_ALIGNMENT_LEFT,162,Lang.fit(font,label,15,162),Color(1,0.94,0.78,opacity))
		offset += 31.0*opacity
