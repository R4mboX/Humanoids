extends Node3D
## Only the explicit --reference build includes this script and the local fixture.

const Terrain = preload("res://world/terrain.gd")
var terrain: Terrain
var route: Dictionary


func _ready() -> void:
	var start := Time.get_ticks_msec()
	route = JSON.parse_string(FileAccess.get_file_as_string("res://route.json"))
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("9cd4ff")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d2e7ff")
	env.ambient_light_energy = 0.45
	env.fog_enabled = true
	env.fog_light_color = env.background_color
	get_viewport().world_3d.environment = env
	var radii := [2, 4, 6]
	if OS.has_feature("web"):
		var query: String = JavaScriptBridge.get_interface("location").search
		if query in ["?radius=2", "?radius=4", "?radius=6"]:
			radii = [int(query.right(1))]
	print("HUMANOIDS_THREADS ", OS.has_feature("threads"))
	for radius in radii:
		for shot in route.shots:
			await _sample(shot, radius, start)
			start = Time.get_ticks_msec()
	print("HUMANOIDS_DONE")
	if not OS.has_feature("web"):
		get_tree().quit()


func _distance(key: Vector2i, center: Vector2i) -> float:
	return Vector2(key-center).length_squared()


func _sample(shot: Dictionary, radius: int, start: int) -> void:
	if terrain:
		terrain.queue_free()
		await get_tree().process_frame
	terrain = Terrain.new()
	add_child(terrain)
	# This historical route has a fixed environment without a weather station.
	terrain.grass.set_shader_parameter("meadow",Color("84bc52"))
	terrain.foliage.set_shader_parameter("crown_a",Color("538f3c"))
	terrain.foliage.set_shader_parameter("crown_b",Color("80a329"))
	terrain.water.set_shader_parameter("rim",Color("9cd4ff"))
	terrain.water.set_shader_parameter("high",Color("648edc"))
	get_viewport().scaling_3d_scale = 0.85 if radius == 2 else 1.0
	var p: Dictionary = shot.p
	var eye := Vector3(p.x, p.y + Contract.catalog.shapes.player.eye, p.z)
	$Eyes.position = eye
	$Eyes.rotation = Vector3(p.pitch, p.yaw, 0)
	get_viewport().world_3d.environment.fog_density = 0.12 / radius
	var center := Vector2i(floori(p.x / 16), floori(p.z / 16))
	var queue: Array[Vector2i] = []
	for x in range(-radius, radius+1):
		for z in range(-radius, radius+1):
			if Vector2(x, z).length() <= radius + 0.65:
				queue.append(center + Vector2i(x, z))
	queue.sort_custom(func(a,b): return _distance(a,center) > _distance(b,center))
	var first := -1
	var peak := 0
	var last := Time.get_ticks_usec()
	var samples := PackedFloat64Array()
	var near_count := 0
	while not queue.is_empty() or terrain.busy():
		var until := Time.get_ticks_usec() + clampi(int(get_process_delta_time() * 80000), 1500, 8000)
		while not queue.is_empty() and Time.get_ticks_usec() < until:
			var key: Vector2i = queue.pop_back()
			var chunk: Dictionary = route.chunks["%s,%s" % [key.x, key.y]]
			var data := Contract.decode_chunk(chunk.data)
			if data.is_empty():
				push_error("Ungültige Referenzdaten")
				return
			terrain.put(key, data, chunk.trees)
		terrain.build()
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		peak = maxi(peak, now - last)
		last = now
		if first < 0:
			near_count = 0
			for dx in range(-1, 2):
				for dz in range(-1, 2):
					if terrain.loaded(center + Vector2i(dx, dz)):
						near_count += 1
			if near_count == 9:
				first = Time.get_ticks_msec() - start
				if shot.name == "Einstieg":
					print("HUMANOIDS_READY")
				$Eyes.position.x += 0.05
	$Eyes.position = eye
	var loaded := Time.get_ticks_msec() - start
	for i in 35:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		if i >= 10:
			samples.append((now - last) / 1000.0)
		last = now
	samples.sort()
	print("HUMANOIDS_SHOT ", JSON.stringify({
		"name": shot.name, "radius": radius, "first": first, "load": loaded,
		"peak_load_ms": peak / 1000.0, "median": samples[12], "p95": samples[23],
		"calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"geometry": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED),
		"block_bytes": terrain.blocks.size() * 24576,
		"chunks": terrain.blocks.size()
	}))
