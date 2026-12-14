extends RefCounted
## Only the explicit valley build contains this route. Measurements exclude
## capture and serialization, but include movement and streaming stalls.

var view
var viewport: RID
var start: int
var count := 0
var released := 0
var peak := 0.0
var mesh := 0.0
var first := -1
var sample_count := 20


func run(scene) -> void:
	view = scene
	viewport = view.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport,true)
	start = Time.get_ticks_msec()
	await RenderingServer.frame_post_draw
	print("HUMANOIDS_DEVICE ",RenderingServer.get_video_adapter_name()," ",DisplayServer.window_get_size())
	var route := [0,1,2,3,4]
	if view.set_name=="compact":
		sample_count = 8
	elif view.set_name=="probe":
		route = [0,3]
		sample_count = 8
	elif view.set_name=="travel":
		route = [0,1,2,3,4,0,1,2,3,4,0,1,2,3,4,0]
		sample_count = 3
	for n in route:
		await _visit(n)
		if view.set_name=="probe":
			view.sun.shadow_enabled = false
			await _sample(n,"no_shadow",0)
			view.sun.shadow_enabled = true
			view.get_viewport().scaling_3d_scale = 0.5
			await _sample(n,"half",0)
			view.get_viewport().scaling_3d_scale = 1.0
	print("HUMANOIDS_DONE")
	if not Prefs.web:
		view.get_tree().quit()


func _visit(n: int) -> void:
	view.busy = true
	var info: Array = view.views[n]
	var eye: Vector3 = view._point(info[1])
	var aim: Vector3 = view._point(info[2])
	var camera: Camera3D = view.camera
	camera.position = eye
	camera.look_at(aim)
	view.index = n
	view.moment = 0
	view._light()
	var landscape = view.terrain
	var center := Vector2i(floori(eye.x/16),floori(eye.z/16))
	var limit := pow(view.radius+0.5,2)
	var added := []
	for key: Vector2i in view.patches:
		if key.distance_squared_to(center)<=limit and not landscape.blocks.has(key):
			added.append(key)
	added.sort_custom(func(a,b): return a.distance_squared_to(center)>b.distance_squared_to(center))
	var begin := Time.get_ticks_usec()
	var prev := begin
	peak = 0
	mesh = 0
	for key: Vector2i in landscape.blocks.keys():
		if key.distance_squared_to(center)>limit:
			landscape.forget(key)
			released += 1
	while not added.is_empty() or landscape.busy():
		var until := Time.get_ticks_usec()+6800
		while not added.is_empty() and Time.get_ticks_usec()<until:
			view._load_chunk(added.pop_back())
			count += 1
		landscape.build()
		mesh = maxf(mesh,landscape.mesh_us*0.001)
		await view.get_tree().process_frame
		var now := Time.get_ticks_usec()
		peak = maxf(peak,(now-prev)*0.001)
		prev = now
		if first<0:
			var ready := true
			for dx in range(-1,2):
				for dz in range(-1,2):
					ready = ready and landscape.loaded(center+Vector2i(dx,dz))
			if ready:
				first = Time.get_ticks_msec()-start
				camera.position.x += 0.035
				print("HUMANOIDS_READY ",first)
	camera.position = eye
	var load_ms := (Time.get_ticks_usec()-begin)*0.001
	await _sample(n,view.set_name,load_ms)
	if not view.output.is_empty():
		view.get_viewport().get_texture().get_image().save_png(view.output.path_join("%d.png"%n))
	elif Prefs.web and view.set_name in ["profile","compact"]:
		print("HUMANOIDS_CAPTURE ",n)
		var location = JavaScriptBridge.get_interface("location")
		while str(location.hash)!="#view"+str(n):
			await view.get_tree().process_frame


func _sample(n: int, mode: String, load_ms: float) -> void:
	var times := []
	var cpu := []
	var gpu := []
	var prev := Time.get_ticks_usec()
	var eye: Vector3 = view._point(view.views[n][1])
	for i in sample_count+4:
		view.camera.position.x = eye.x+sin(0.38*i)*0.06
		if i==sample_count+3:
			view.camera.position = eye
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if i>=4:
			times.append((now-prev)*0.001)
			cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(viewport))
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
		prev = now
	times.sort()
	cpu.sort()
	gpu.sort()
	var mid := sample_count>>1
	var rs = RenderingServer
	print("HUMANOIDS_SHOT ",JSON.stringify({
		"name":view.views[n][0],"mode":mode,"radius":view.radius,"ready":first,"load":load_ms,
		"median":times[mid],"p95":times[ceili(0.95*sample_count)-1],"peak_load":peak,"peak_mesh":mesh,
		"cpu":cpu[mid],"gpu":gpu[mid],"loaded":count,"released":released,"live":view.terrain.blocks.size(),
		"meshes":view.terrain._visible.size(),"nodes":view.get_tree().get_node_count(),
		"calls":rs.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"primitives":rs.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		"buffers":rs.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED),
		"textures":rs.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)
	}))
