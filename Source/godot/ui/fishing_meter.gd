extends Control
## Heights are normalized by the server, including the 7% fish silhouette.
var state := {}
var fish := 0.0
var bar := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()


func show_round(value) -> void:
	if value==null:
		hide()
		return
	state = value
	if not visible:
		fish = state.fish
		bar = state.bar
		show()


func _process(delta: float) -> void:
	if visible:
		var t := minf(1,delta*24)
		fish = lerpf(fish,state.fish,t)
		bar = lerpf(bar,state.bar,t)
		queue_redraw()


func _box(x: float, y: float, w: float, h: float, tint: String) -> void:
	draw_rect(Rect2(x,y,w,h),Color(tint))


func _draw() -> void:
	var zoom := minf(1.18,(size.y-162)/392)
	draw_set_transform(Vector2(size.x*0.63,size.y*0.44),0,Vector2.ONE*zoom)
	_box(-51,-191,107,388,"14212391")
	_box(-54,-195,106,390,"211e20")
	_box(-51,-192,100,384,"86482a")
	_box(-48,-189,94,378,"c37a3f")
	_box(-45,-186,88,372,"583125")
	_box(-42,-183,62,366,"ffce7e")
	_box(-39,-180,56,360,"1a495e")
	for i in 30:
		var tint := Color("63ccda").lerp(Color("173456"),i/29.0)
		draw_rect(Rect2(-37,-180+i*12,52,12),tint)
		if i%2==0:
			draw_circle(Vector2(-28+(i*137)%36,-174+i*12),1+i%3,Color("d4f7ff6a"),false,1)
	for y in [-190,-103,0,103,190]:
		for x in [-50,44]:
			_box(x-3,y-3,7,8,"6a3a20")
			_box(x-3,y-4,7,6,"f3bb59")
			_box(x-2,y-3,4,2,"fff1ac")
	_box(24,-181,16,362,"172527")
	var filled := 360.0*float(state.progress)
	_box(26,180-filled,12,filled,"b7e451")
	_box(26,180-filled,3,filled,"f4fb93")
	var h := 360.0*float(state.height)
	var top := 180.0-360.0*bar-h*0.5
	var inside: bool = absf(fish-bar)<=state.height*0.5+0.035
	_box(-37,top,52,h,"305532")
	_box(-35,top+2,48,h-4,"9adc46" if inside else "63ab59")
	_box(-35,top+2,48,3,"ebff88")
	_box(-35,top+h-5,48,3,"408c40")
	draw_set_transform(Vector2(size.x*0.63-11*zoom,size.y*0.44+(180-360*fish)*zoom),-0.18,Vector2.ONE*zoom)
	# Chunky silver fish, outlined against both the blue water and green band.
	_box(-19,-6,32,12,"102638")
	_box(-14,-10,21,20,"102638")
	_box(10,-5,7,10,"102638")
	_box(15,-9,6,18,"102638")
	_box(-17,-4,30,8,"6499b4")
	_box(-12,-8,17,13,"81bfd7")
	_box(-12,3,17,5,"fff0ce")
	_box(16,-6,3,12,"eba45a")
	_box(-12,-5,6,6,"172636")
	_box(-12,-5,2,2,"fff4d6")
	_box(0,-5,4,3,"325371")
	_box(6,-2,3,3,"325371")
