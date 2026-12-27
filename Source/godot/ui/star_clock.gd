extends Control
## Painted back to front so both hands stay legible in every kind of weather.

const Weather = preload("res://world/weather.gd")
const GOLD := Color("ffdb91")
const INK := Color("20213d")
const CREAM := Color("fff3cf")
const ORIGIN := Vector2(108, 72)
var sky: Weather
var home := Vector2.INF
var north := Vector2.UP
var ship := Vector2.ZERO
var font := FontVariation.new()
var last := ""


func _ready() -> void:
	font.base_font = preload("res://ui/art/space-grotesk.ttf")
	font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"):700}
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	size = Vector2(216, 220)
	position += Vector2(-226, 11)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_home(p) -> void:
	home = Vector2(p[0],p[2]) if p!=null else Vector2.INF


func show_sky(value: Weather,yaw:=0.0,eye:=Vector3.ZERO) -> void:
	var direction := home-Vector2(eye.x,eye.z)
	var bearing := Vector2.ZERO
	if direction.is_finite() and direction.length_squared()>0.0625:
		bearing = direction.normalized().rotated(yaw)
	var pole := Vector2.UP.rotated(yaw)
	if north!=pole or ship!=bearing:
		north = pole
		ship = bearing
		queue_redraw()
	sky = value
	var key := "%d,%d,%d,%d,%d,%d" % [floori(value.hour * 3600), value.day, value.season, value.id,
		roundi(value.temperature), roundi(value.cloud * 20)]
	if last != key:
		last = key
		queue_redraw()


func _star(at: Vector2, radius: float, color: Color) -> void:
	var path := PackedVector2Array()
	for i in 8:
		path.append(at + Vector2.UP.rotated(i * PI / 4) * radius * (1 if i % 2 == 0 else 0.24))
	draw_colored_polygon(path, color)


func _bar(y: float, width: float, text: String, color: Color, outline: bool) -> void:
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("1b1d3bef")
	panel.set_corner_radius_all(15)
	if outline:
		panel.set_border_width_all(2)
		panel.border_color = GOLD
	draw_style_box(panel, Rect2(-width * 0.5, y, width, 31))
	draw_string(font, Vector2(-width * 0.5, y+21), text, HORIZONTAL_ALIGNMENT_CENTER, width, Lang.fit(font,text,15,width-12), color)


func _weather() -> void:
	if sky.id == 1:
		if sky.light > 0.5:
			draw_circle(Vector2(-19, -20), 8, GOLD)
			for i in 8:
				var beam := Vector2.UP.rotated(i * PI/4)
				draw_line(Vector2(-19, -20) + beam * 10, Vector2(-19, -20) + beam * 13, CREAM, 1.5, true)
		else:
			draw_circle(Vector2(-19, -20), 10, CREAM)
			draw_circle(Vector2(-15, -24), 9, Color("343763"))
	elif sky.id == 8:
		for i in 5:
			draw_line(Vector2(-35, i*10-21), Vector2(35, i*10-21), Color("e1edff70"), 5, true)
	else:
		var col := Color("6b658c") if sky.storm else Color("c9cee9de")
		for i in (1 if sky.id == 2 else 3):
			var p := Vector2(-16 + i * 18, -16 + sin(i * 5.2) * 7)
			draw_circle(p + Vector2(-8, 1), 7, col)
			draw_circle(p + Vector2(7, 0), 8, col)
			draw_circle(p + Vector2(0, -4), 10, col)
		if sky.storm:
			draw_colored_polygon(PackedVector2Array([Vector2(18,-12),Vector2(8,3),Vector2(15,3),
				Vector2(10,16),Vector2(26,-2),Vector2(17,-2),Vector2(24,-12)]), GOLD)
		if sky.rain > 0.04 or sky.id == 9:
			for i in roundi(9 + 25 * sky.rain):
				var p := Vector2((i * 43) % 62 - 31, (i * 13) % 28 - 8)
				if sky.snow:
					draw_circle(p, 1.55, Color.WHITE)
				else:
					draw_line(p, p + Vector2(-2 if sky.id != 9 else -7, 5), Color("cbe4fe"), 1.25, true)


func _draw() -> void:
	if not sky or sky.region.is_empty():
		return
	draw_set_transform(ORIGIN)
	draw_circle(Vector2.ZERO, 64, Color("191b32da"), true, -1, true)
	draw_circle(Vector2.ZERO, 61, GOLD, false, 2.2, true)
	for y in range(-58, 59):
		var x := sqrt(58 * 58 - y * y)
		var tint := Color("1a2252").lerp(Color("ac7095"), (y + 58.0) / 116)
		draw_line(Vector2(-x, y), Vector2(x, y), tint, 1.3)
	for i in 27:
		var pos := Vector2(sin(i * 9.7) * 34, cos(i * 13.53) * 22 - 9)
		_star(pos, 3.5 if i % 4 == 0 else 1.1, CREAM)
	for i in 3:
		var ridge := PackedVector2Array()
		var base := PackedVector2Array()
		for x in range(-57, 58):
			var bound := sqrt(58 * 58 - x*x)
			var y := 13 + 9 * i + 6 * sin(x * 0.065 + i*2.7)
			if y < bound:
				ridge.append(Vector2(x, y))
				base.append(Vector2(x, bound))
		base.reverse()
		ridge.append_array(base)
		draw_colored_polygon(ridge, [Color("82689b"), Color("4a447c"), INK][i])
	_weather()
	for i in 60:
		var v := Vector2.UP.rotated(i * TAU / 60)
		if i % 5 == 0:
			draw_line(v*48, v*54, CREAM, 2.1, true)
		else:
			draw_circle(v*53, 0.9, CREAM)
	var h := Vector2.UP.rotated(sky.hour * TAU / 12)
	var m := Vector2.UP.rotated(sky.hour * TAU)
	draw_line(-h*4, h*30, INK, 8, true)
	draw_line(-h*4, h*30, GOLD, 4.5, true)
	draw_line(-m*5, m*42, INK, 5.5, true)
	draw_line(-m*5, m*42, Color.WHITE, 2.5, true)
	_star(m*38, 5, CREAM)
	draw_circle(Vector2.ZERO, 5.5, INK)
	draw_circle(Vector2.ZERO, 3.7, GOLD)
	_compass()
	_bar(76, 166, tr("star_clock.day").format({"day":int(sky.day),"season":tr(Weather.SEASONS[sky.season])}), CREAM, true)
	_bar(110, 205, tr("star_clock.weather").format({"weather":sky.description(),"degrees":int(roundi(sky.temperature))}), Color.WHITE, false)


func _compass() -> void:
	var n := north*61.0
	draw_circle(n,10,INK,true,-1,true)
	draw_string(font,n+Vector2(-10,5),tr("atlas.north"),HORIZONTAL_ALIGNMENT_CENTER,20,14,GOLD)
	if ship==Vector2.ZERO:
		return
	var p := ship*(40.0 if ship.distance_to(north)<0.35 else 61.0)
	draw_circle(p,9,INK,true,-1,true)
	var hull := PackedVector2Array([Vector2(0,-7),Vector2(2,-4),Vector2(3,0),
		Vector2(7,4),Vector2(7,6),Vector2(2,4),Vector2(0,6),Vector2(-2,4),
		Vector2(-7,6),Vector2(-7,4),Vector2(-3,0),Vector2(-2,-4)])
	for i in hull.size():
		hull[i] += p
	draw_colored_polygon(hull,CREAM)
	draw_circle(p+Vector2.UP,1.8,Color("4793ac"))
