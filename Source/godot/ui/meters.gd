extends Control

var food := 100
var air := 100
var hp := 100
var font := FontVariation.new()
var background := StyleBoxFlat.new()
var until := 0
var damage_until := 0
var damage := ""
var left := 0


func _ready() -> void:
	position = Vector2(24,56)
	size = Vector2(194,172)
	font.base_font = preload("res://ui/art/space-grotesk.ttf")
	font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"):700}
	background.bg_color = Color("191d38ed")
	background.set_corner_radius_all(18)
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
	damage = "%s   −%d" % [cause,amount]
	queue_redraw()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	var seconds := maxi(0, ceili((until-now)/1000.0))
	if left!=seconds or (not damage.is_empty() and damage_until<=now):
		left = seconds
		if damage_until<=now:
			damage = ""
		queue_redraw()


func _meter(y: int, title: String, value: int, accent: Color) -> void:
	var color := Color("ff776c") if value<20 else accent
	draw_style_box(background,Rect2(0,y,194,36))
	draw_string(font, Vector2(16,y+19),title,HORIZONTAL_ALIGNMENT_LEFT,110,15,Color("fff3dc"))
	draw_string(font, Vector2(120,y+19),str(value),HORIZONTAL_ALIGNMENT_RIGHT,55,15,color)
	draw_rect(Rect2(18,y+24,157,5),Color("454a69"))
	draw_rect(Rect2(18,y+24,value*1.57,5),color)


func _draw() -> void:
	_meter(0,"Leben",hp,Color("ff949c"))
	_meter(41,"Nahrung" if food else "Hungrig",food,Color("ffcf74"))
	if air<100:
		_meter(82,"Atem",air,Color("90dff8"))
	if not damage.is_empty() or left>0:
		var y := 123 if air<100 else 82
		draw_style_box(background,Rect2(0,y,194,32))
		var text := damage if damage else "Geschützt   ·   %d s" % left
		draw_string(font, Vector2(6,y+22),text,HORIZONTAL_ALIGNMENT_CENTER,182,16,Color("ff9889") if damage else Color("98ebc0"))
