extends SubViewport
## A small, private world. Neither server chunks nor the game clock are needed.
const Daylight = preload("res://world/daylight.gd")
var terrain := preload("res://world/terrain.gd").new()
var weather := preload("res://world/weather.gd").new()
var daylight: Daylight
var elapsed := 0.0
var next_clock := 0


func _ready() -> void:
	own_world_3d = true
	render_target_update_mode = UPDATE_DISABLED
	var camera := Camera3D.new()
	camera.position = Vector3(0,4.27,10.65)
	camera.rotation.x = -0.07
	camera.fov = 63
	add_child(camera)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	daylight = Daylight.new(sun)
	sun.shadow_enabled = false
	terrain.parallel = false
	terrain.sea = 1
	add_child(terrain)
	_shore()
	weather.wind = Vector2(0.58,0.12)
	weather.cloud = 0.33
	_local_time()
	get_window().size_changed.connect(_resize)
	Prefs.changed.connect(_resize)
	_resize()


func _shore() -> void:
	for chunk in [-1,0]:
		var data := PackedByteArray()
		data.resize(256*5)
		for i in 256:
			var x: int = chunk*16+(i%16)
			var z := i>>4
			var edge := roundi(5.5+1.6*sin(x*0.56)-0.07*x)
			if z>=edge:
				data[i] = 2
				data[i+256] = 2
				data[i+512] = 3
				if abs(x)>5 and z>=edge+2:
					data[i+768] = 3
			elif z>=edge-2:
				data[i] = 4
				data[i+256] = 4
		terrain.put(Vector2i(chunk,0),data)
	# One continuous water surface beyond the two shoreline chunks.
	var sheet := SurfaceTool.new()
	sheet.begin(Mesh.PRIMITIVE_TRIANGLES)
	sheet.set_material(terrain.water)
	for point in [Vector2(-450,-250),Vector2(450,-250),Vector2(450,16),Vector2(-450,16)]:
		sheet.set_normal(Vector3.UP)
		sheet.set_color(Color(1,0,0,1))
		sheet.set_uv(Vector2(8,0))
		sheet.set_uv2(Vector2.ZERO)
		sheet.add_vertex(Vector3(point.x,terrain.sea+0.88,point.y))
	for index in [0,1,2,0,2,3]:
		sheet.add_index(index)
	var sea := MeshInstance3D.new()
	sea.mesh = sheet.commit()
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sea)


func _resize() -> void:
	var window := Vector2(get_window().size)
	if window.x<=0 or window.y<=0:
		return
	size = Vector2i((window*Prefs.values.resolution*0.01).round()).max(Vector2i.ONE)
	terrain.apply_settings()
	terrain.build(100000)
	_draw_coast()


func _local_time() -> void:
	var clock := Time.get_time_dict_from_system(false)
	_set_hour(clock.hour + clock.minute/60.0 + clock.second/3600.0)
	next_clock = Time.get_ticks_msec()+10000


func _set_hour(hour: float) -> void:
	weather.hour = hour
	# Twilight is centered on 06:00 and 18:00 in the client's time zone.
	weather.sun = clampf(cos((hour-12.0)*PI/12)*2.1,-1.0,1.0)
	weather.light = smoothstep(-0.2,0.4,weather.sun)


func _draw_coast() -> void:
	# Keep the disc above open water and clear of the menu at all times.
	var height := 0.14+0.14*absf(weather.sun)
	daylight.paint(terrain,weather,0.0,Vector3(0.51,height,-1).normalized())
	render_target_update_mode = UPDATE_ONCE


func _process(delta: float) -> void:
	elapsed += delta
	var clock_due := Time.get_ticks_msec()>=next_clock
	if clock_due:
		_local_time()
	if not clock_due and not terrain.busy() and (not Prefs.values.motion or elapsed<1.0/30):
		return
	if terrain.busy():
		terrain.build()
	if Prefs.values.motion:
		weather.motion_time += elapsed
		weather.drift += weather.wind*elapsed
	elapsed = 0.0
	_draw_coast()
