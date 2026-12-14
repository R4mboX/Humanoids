extends Node3D
## Only the explicit --valley export includes the cottage and the five views.

const Terrain = preload("res://world/terrain.gd")
const Daylight = preload("res://world/daylight.gd")
const Weather = preload("res://world/weather.gd")
const Cottage = preload("cottage.gd")
const HOURS := [13.5,18.05,23.5]
var terrain := Terrain.new()
var camera := Camera3D.new()
var cottage := Cottage.new()
var sun := DirectionalLight3D.new()
var lighting: Daylight
var weather := Weather.new()
var set_name := "day"
var output := ""
var root := "res://"
var views := []
var patches := {}
var radius := 4
var index := 0
var moment := 0
var busy := false
var figure
var aim
var hud


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
		if arg.begins_with("--set="):
			set_name = arg.trim_prefix("--set=")
		if arg.begins_with("--radius="):
			radius = clampi(int(arg.trim_prefix("--radius=")),2,6)
	if OS.has_feature("web"):
		set_name = JavaScriptBridge.get_interface("location").search.trim_prefix("?set=")
	if set_name=="compact":
		Prefs.graphics(true)
		radius = Prefs.radius()
	Prefs.values.radius = radius
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(root.path_join("valley.json")))
	views = data.views
	for c in data.chunks:
		patches[Vector2i(c.at[0],c.at[1])] = c
	camera.near = 0.04
	camera.far = 380
	camera.fov = Prefs.values.fov
	add_child(camera)
	add_child(sun)
	add_child(terrain)
	add_child(cottage)
	lighting = Daylight.new(sun)
	if not output.is_empty():
		DirAccess.make_dir_recursive_absolute(output)
	if set_name in ["probe","profile","compact","travel"]:
		await preload("traverse.gd").new().run(self)
		return
	if set_name=="seasons":
		figure = preload("res://world/figure.gd").new()
		add_child(figure)
		figure.setup("Mira")
		aim = preload("res://world/target.gd").new()
		add_child(aim)
		hud = preload("res://ui/overlay.gd").new()
		add_child(hud)
	if set_name in ["route","album","title","seasons"]:
		for n in (1 if set_name=="title" else views.size()):
			for m in (1 if set_name=="route" else HOURS.size()):
				for season in (4 if set_name=="seasons" else 1):
					weather.season = season
					await visit(n,m)
		print("HUMANOIDS_DONE")
		if not Prefs.web:
			get_tree().quit()
	else:
		await visit(0,0)


func _point(p: Array) -> Vector3:
	return Vector3(p[0],p[1],p[2])


func _load_chunk(key: Vector2i) -> void:
	var c: Dictionary = patches[key]
	var list := []
	for obj in c.objects:
		var t := {"id":obj.id,"x":obj.p[0],"y":obj.p[1],"z":obj.p[2],"kind":obj.kind}
		t.merge(obj.state)
		list.append(t)
	var data := Contract.decode_chunk(c.data)
	if hud and key==Vector2i(3,-3):
		data[32*256+9*16+1] = 1
	terrain.put(key,data,list,c.get("current",[]))


func _light() -> void:
	weather.region = {"mode":1}
	var length: float = [12.0,15.0,12.0,9.0][weather.season]
	weather.hour = 12.0+length*0.5+0.05 if moment==1 else HOURS[moment]
	weather.sun = sin(PI*(weather.hour-12+length*0.5)/length)
	weather.light = clampf(0.17+1.6*weather.sun,0,1)
	weather.cloud = 0.24
	weather.wind = Vector2(0.23,-0.13)
	weather.cover = 0.72 if weather.season==3 else 0.0
	weather.temperature = [14.0,24.0,11.0,-3.0][weather.season]
	lighting.paint(terrain,weather)
	cottage.light(weather.light)


func visit(n: int, m: int) -> void:
	busy = true
	index = n
	moment = m
	var start := Time.get_ticks_msec()
	var view: Array = views[n]
	camera.position = _point(view[1])
	camera.look_at(_point(view[2]))
	if hud and index==1:
		camera.rotate_object_local(Vector3.RIGHT,-0.23)
	_light()
	var center := Vector2i(floori(camera.position.x/16),floori(camera.position.z/16))
	var reach := pow(radius+0.5,2)
	for key: Vector2i in terrain.blocks.keys():
		if key.distance_squared_to(center)>reach:
			terrain.forget(key)
	for key: Vector2i in patches:
		if key.distance_squared_to(center)<=reach and not terrain.blocks.has(key):
			_load_chunk(key)
	while terrain.busy():
		terrain.build(22000)
		await get_tree().process_frame
	lighting.paint(terrain,weather)
	if hud:
		_contrast()
	for i in 3:
		await RenderingServer.frame_post_draw
	print("HUMANOIDS_SCENE ",view[0]," ",m," ",terrain.blocks.size()," ",Time.get_ticks_msec()-start," ms")
	if not output.is_empty():
		var image := get_viewport().get_texture().get_image()
		var tag := str(weather.season)+"-" if hud else ""
		image.save_png(output.path_join(tag+"%d-%d.png" % [n,m]))
		if set_name=="title":
			image.convert(Image.FORMAT_RGB8)
			image.save_webp(output.path_join(["day.webp","dusk.webp","night.webp"][m]),true,0.91)
	busy = false


func _floor_at(p: Vector2i,y: int) -> int:
	var blocks: PackedByteArray = terrain.blocks[Vector2i(p.x>>4,p.y>>4)]
	while y>0 and blocks[(p.x&15)+(p.y&15)*16+256*(y-1)]==0:
		y-=1
	return y


func _contrast() -> void:
	var positions := [Vector2i(35,-25),Vector2i(46,-39),Vector2i(32,-37),Vector2i(89,-60),Vector2i(18,-66)]
	var p: Vector2i = positions[index]
	var y: int = terrain.light.roof_at(p.x,p.y) if index!=4 else 36
	if index==4:
		y = _floor_at(p,y)
	figure.position = Vector3(p.x+0.5,y,p.y+0.5)
	figure.look_at(Vector3(camera.position.x,y,camera.position.z))
	var cells := [Vector2i(37,-25),Vector2i(49,-39),Vector2i(31,-38),Vector2i(91,-59),Vector2i(18,-66)]
	p = cells[index]
	y = terrain.light.roof_at(p.x,p.y) if index!=4 else 36
	if index==4:
		y = _floor_at(p,y)
	var cell := Vector3i(p.x,y-1,p.y)
	aim.lines.clear_surfaces()
	aim.lines.surface_begin(Mesh.PRIMITIVE_LINES,aim.paint)
	aim._cube(Vector3(cell),aim.edge_color(cell))
	aim.lines.surface_end()
	hud.clock.show_sky(weather)
	hud.clock.show()
	hud.hint.text = views[index][0]+"     ·     Zielblock und Figur"
	hud.hint.reset_size()
	hud.hint.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	hud.hint.position = Vector2(18,55)


func _unhandled_input(event: InputEvent) -> void:
	if not busy and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode>=KEY_1 and event.keycode<=KEY_5:
			visit(event.keycode-KEY_1,moment)
		elif event.keycode==KEY_SPACE:
			visit(index,(moment+1)%HOURS.size())
