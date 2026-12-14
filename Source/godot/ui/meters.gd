extends Control

var food := 100
var air := 100
var hp := 100
var font := preload("res://ui/art/space-grotesk.ttf")


func _ready() -> void:
	position = Vector2(24,56)
	size = Vector2(194,126)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()


func update_values(packet: Dictionary) -> void:
	food = int(packet.food)
	air = ceili(packet.air)
	hp = int(packet.hp)
	show()
	queue_redraw()


func _meter(y: int, title: String, value: int, accent: Color) -> void:
	var top := Vector2(18,y+18)
	var color := Color("ff776c") if value<20 else accent
	draw_line(top,top+Vector2(157,0),Color("191d38e8"),36,true)
	for x in [0,157]:
		draw_circle(top+Vector2(x,0),18,Color("191d38e8"),true,-1,true)
	draw_string(font, Vector2(16,y+19),title,HORIZONTAL_ALIGNMENT_LEFT,110,15,Color("fff3dc"))
	draw_string(font, Vector2(120,y+19),str(value),HORIZONTAL_ALIGNMENT_RIGHT,55,15,color)
	draw_rect(Rect2(18,y+24,157,5),Color("454a69"))
	draw_rect(Rect2(18,y+24,value*1.57,5),color)


func _draw() -> void:
	_meter(0,"Leben",hp,Color("ff949c"))
	_meter(41,"Nahrung" if food else "Hungrig",food,Color("ffcf74"))
	if air<100:
		_meter(82,"Atem",air,Color("90dff8"))
