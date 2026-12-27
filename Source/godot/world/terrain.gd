extends Node3D
## Versioned rebuilds. Only this node and the main thread touch rendering resources.

const Grove = preload("res://world/grove.gd")
const Job = preload("res://world/chunk_job.gd")
const Movement = preload("res://world/movement.gd")
const NEIGHBORS := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN,
		Vector2i(-1,-1),Vector2i(-1,1),Vector2i(1,-1),Vector2i(1,1)]
var light := preload("res://world/skylight.gd").new()
var ground := ShaderMaterial.new()
var blocks := {}
var cylinders := {}
var ships := {}
var parts := {}
var benches := {}
var station_items := {}
var fires := {}
var kilns := {}
var mills := {}
const MILL := preload("res://world/models/130.glb")
var _mill_mesh: Mesh
const KILN := preload("res://world/models/113.glb")
const HOT := preload("res://world/models/kiln-hot.glb")
var _kiln_mesh: Mesh
var torches := {}
const Torch := preload("res://world/torch.gd")
const CAMP := preload("res://world/models/99.glb")
const Flame := preload("res://world/flame.gd")
var _objects := {}
var _received_at := 0
var _last_visual_time := 0
var server_ms := 0:
	set(value):
		server_ms = value
		_received_at = Time.get_ticks_msec()
var sea := 28
var _ripening := {}
var _visible := {}
var _grass_points := {}
var _revisions := {}
var _dirty := {}
var _generation := 0
var _job: Job
var _workers := {}
var parallel := OS.has_feature("threads")
var _capacity := clampi(OS.get_processor_count()-2,2,4)
var _palette := {}
var foliage := ShaderMaterial.new()
var water := ShaderMaterial.new()
var _currents := {}
var _cube := BoxMesh.new()
var woodland := preload("res://world/woodland.gd").new()
var meadow := preload("res://world/meadow.gd").new()
var grass := ShaderMaterial.new()
var last_uploads := 0
var mesh_us := 0
var _entry_pass := 0


func visual_time() -> int:
	if server_ms > 0:
		_last_visual_time = maxi(_last_visual_time, server_ms+Time.get_ticks_msec()-_received_at)
	return _last_visual_time


func _ready() -> void:
	for id in Contract.blocks:
		var color := Color(Contract.blocks[id].color)
		_palette[id] = color
	water.shader = preload("res://world/water.gdshader")
	water.render_priority = -8
	water.set_shader_parameter("noise_grid",preload("res://world/daylight.gd").noise_texture())
	ground.shader = preload("res://world/ground.gdshader")
	ground.set_shader_parameter("ore_faces",Contract.models.atlas)
	foliage.shader = preload("res://world/foliage.gdshader")
	_cube.material = foliage
	grass.shader = preload("res://world/grass.gdshader")
	woodland.setup(self)
	meadow.setup(self,grass,_cube)
	apply_settings()


func _mark(at: Vector2i) -> void:
	if blocks.has(at):
		_generation += 1
		_revisions[at] = _generation
		_dirty[at] = true


func put(at: Vector2i, data: PackedByteArray, objects: Array = [], flow: Array = []) -> void:
	var vectors := PackedVector2Array()
	if flow.size()==9:
		for v in flow:
			if not v is Array or v.size()!=2:
				vectors.clear()
				break
			vectors.append(Vector2(v[0],v[1])*0.01)
	_currents[at] = vectors
	blocks[at] = data
	light.put(at,data)
	light.trees(at,objects)
	_furniture(at,objects)
	_objects[at] = objects
	parts[at] = []
	cylinders[at] = Movement.obstacles(objects, parts[at])
	_mark(at)
	for n in NEIGHBORS:
		_mark(at + n)


func objects(at: Vector2i, items: Array) -> void:
	if blocks.has(at):
		_furniture(at,items)
		_objects[at] = items
		var previous: Array = light.foliage.get(at,[])
		light.trees(at,items)
		parts[at] = []
		cylinders[at] = Movement.obstacles(items, parts[at])
		if _visible.has(at):
			_draw_objects(at)
		# Only a changed canopy affects the ground mesh. The shadow is
		# sampled on a 17 x 17 grid including the shared border.
		var current: Array = light.foliage[at]
		for tree: Vector4 in previous + current:
			if previous.has(tree) and current.has(tree):
				continue
			for z in range(floori((tree.z-tree.w)/16),floori((tree.z+tree.w)/16)+1):
				for x in range(floori((tree.x-tree.w)/16),floori((tree.x+tree.w)/16)+1):
					_mark(Vector2i(x,z))


func edit(at: Vector2i, index: int, id: int) -> void:
	if not blocks.has(at) or index < 0 or index >= blocks[at].size() or id > 255 or not Contract.blocks.has(id):
		return
	# Packed arrays are shared. Never change a neighbor being read by a job.
	var data: PackedByteArray = blocks[at].duplicate()
	data[index] = id
	blocks[at] = data
	light.edit(at,data,index)
	_mark(at)
	for n: Vector2i in NEIGHBORS:
		if ((index & 15) + n.x) >> 4 or (((index >> 4) & 15) + n.y) >> 4:
			_mark(at + n)


func forget(at: Vector2i) -> void:
	blocks.erase(at)
	_currents.erase(at)
	light.forget(at)
	meadow.forget(at)
	_grass_points.erase(at)
	woodland.replace(at,[])
	_furniture(at,[])
	_objects.erase(at)
	_ripening.erase(at)
	cylinders.erase(at)
	parts.erase(at)
	_revisions.erase(at)
	_dirty.erase(at)
	if _visible.has(at):
		_visible[at].queue_free()
		_visible.erase(at)
	for n in NEIGHBORS:
		_mark(at + n)


func immersion(eye: Vector3) -> float:
	var p := Vector3i(eye.floor())
	var data: PackedByteArray = blocks.get(Vector2i(p.x>>4,p.z>>4),PackedByteArray())
	var i := (p.x&15)+(p.z&15)*16+p.y*256
	if i<0 or i>=data.size() or data[i]!=5:
		return 0.0
	if i+256<data.size() and data[i+256]!=0:
		return 1.0
	return 1.0-smoothstep(0.82,0.94,eye.y-p.y)


func loaded(at: Vector2i) -> bool:
	return _visible.has(at)


func busy() -> bool:
	return _job != null or not _dirty.is_empty() or not _workers.is_empty()


func build_entry(expected: int) -> bool:
	# Wait for the neighbours before meshing the initial ring. Otherwise
	# every incoming border can invalidate an already uploaded mesh.
	if blocks.size()<expected:
		return false
	if last_uploads:
		# A cold mesh upload can take several browser frames. Let queued
		# mouse and keyboard events run before starting the next one.
		last_uploads = 0
		return false
	_build(6000,1)
	if busy() or last_uploads:
		_entry_pass = 0
		return false
	# First use of each vegetation shader can stall WebGL. Give the
	# browser an input turn between terrain, grass, trees and ready.
	var camera := get_viewport().get_camera_3d()
	match _entry_pass:
		0: meadow.update(camera.global_position)
		1:
			woodland.canopy_shadows.hide()
			woodland.props.hide()
			woodland.update(camera,visual_time())
		2: woodland.canopy_shadows.show()
		3: woodland.props.show()
		_: return true
	_entry_pass += 1
	return false


func build(budget_us := 0) -> void:
	var started := Time.get_ticks_usec()
	_build(budget_us)
	var camera := get_viewport().get_camera_3d()
	if camera:
		meadow.update(camera.global_position)
		woodland.update(camera,visual_time())
	if last_uploads or busy():
		mesh_us = Time.get_ticks_usec()-started


func _build(budget_us: int, limit := 4) -> void:
	for key in _ripening.keys():
		if server_ms >= _ripening[key]:
			_ripening.erase(key)
			_mark(key)
	# Under slow software rendering a frame can exceed 200 ms. Use a little
	# more of it to load the first ring, still capped at four uploads.
	if budget_us <= 0:
		var frame := get_process_delta_time()
		budget_us = clampi(int(frame*250000),3500,40000 if frame>0.15 else 25000)
	var until := Time.get_ticks_usec() + budget_us
	last_uploads = 0
	if parallel:
		_parallel_build(until,limit)
		return
	while busy() and Time.get_ticks_usec() < until and last_uploads < limit:
		if _job == null:
			var at: Vector2i = _dirty.keys()[0]
			_dirty.erase(at)
			_job = Job.new(at, _revisions[at], blocks, _palette, light.sample(at), _currents[at])
		if _revisions.get(_job.at) != _job.revision:
			_job = null
		elif _job.advance(4):
			_upload(_job)
			_job = null
			last_uploads += 1


func _parallel_build(until: int, limit: int) -> void:
	# Two to four independent jobs. Only immutable snapshots cross threads.
	for task: int in _workers.keys():
		if Time.get_ticks_usec() >= until or last_uploads >= limit:
			return
		if not WorkerThreadPool.is_task_completed(task):
			continue
		WorkerThreadPool.wait_for_task_completion(task)
		var job: Job = _workers[task]
		_workers.erase(task)
		if _revisions.get(job.at) == job.revision:
			_upload(job)
			last_uploads += 1
	while _workers.size() < _capacity and not _dirty.is_empty() and Time.get_ticks_usec() < until:
		var at: Vector2i = _dirty.keys()[0]
		_dirty.erase(at)
		var job := Job.new(at, _revisions[at], blocks, _palette, light.sample(at), _currents[at])
		var task := WorkerThreadPool.add_task(job.advance.bind(int(Contract.catalog.world.height)), false, "Humanoids terrain")
		_workers[task] = job


func _exit_tree() -> void:
	for task: int in _workers:
		WorkerThreadPool.wait_for_task_completion(task)
	_workers.clear()


func _upload(job: Job) -> void:
	var key := job.at
	if _visible.has(key):
		_visible[key].queue_free()
	var node := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	for part in [job.land, job.water, job.glass]:
		if part.indices.is_empty():
			continue
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, part.arrays())
		mesh.surface_set_material(mesh.get_surface_count()-1, ground if part == job.land else water if part == job.water else Contract.models.glass)
	node.mesh = mesh
	node.position = Vector3(key.x * 16, 0, key.y * 16)
	_visible[key] = node
	add_child(node)
	_grass_points[key] = job.meadow
	_draw_objects(key)


func _draw_objects(key: Vector2i) -> void:
	var node: MeshInstance3D = _visible[key]
	for child in node.get_children():
		child.queue_free()
	var grove := Grove.new()
	grove.now = visual_time()
	grove.batch(node,_objects[key],_cube,woodland)
	woodland.replace(key,grove.models,grove.falls)
	meadow.batch(key,_grass_points[key],_objects[key])
	_ripening.erase(key)
	if grove.next_stage > 0:
		_ripening[key] = grove.next_stage

signal tree_falling(point: Vector3, elapsed: float)


func change_object(at: Vector2i, id: String, replacement: Dictionary) -> void:
	# Only a live delta from standing to fallen may start audio, never a chunk snapshot.
	if replacement.get("fallen",0) and replacement.kind==0:
		for old in _objects[at]:
			if old.id==id and not old.get("fallen",0):
				var elapsed := maxf(0.0,(visual_time()-int(replacement.fallen))*0.001)
				if elapsed<Grove.IMPACT:
					tree_falling.emit(Vector3(old.x,old.y,old.z),elapsed)
				break
	var list: Array = _objects[at].filter(func(t: Dictionary) -> bool: return t.id != id)
	if not replacement.is_empty():
		list.append(replacement)
	objects(at,list)

func _furniture(at: Vector2i, list: Array) -> void:
	for t in _objects.get(at,[]):
		if t.kind==8 and torches.has(t.id):
			torches[t.id].queue_free()
			torches.erase(t.id)
		if t.kind == 7:
			var cell := Vector3i(Vector3(t.x,t.y,t.z).floor())
			benches.erase(cell)
			station_items.erase(cell)
			if mills.has(cell):
				mills[cell].model.queue_free()
				mills.erase(cell)
			if kilns.has(cell):
				kilns[cell].model.queue_free()
				kilns.erase(cell)
			if fires.has(cell):
				fires[cell].model.queue_free()
				fires.erase(cell)
	for t in list:
		if t.kind==8:
			var torch := Torch.new()
			add_child(torch)
			var n: Array = t.normal
			torch.transform = Torch.mount(Vector3(t.x,t.y,t.z),Vector3(n[0],n[1],n[2]))
			torches[t.id] = torch
		if t.kind == 7:
			var pos := Vector3(t.x,t.y,t.z)
			var cell := Vector3i(pos.floor())
			benches[cell] = t.bench
			station_items[cell] = Grove.station_id(t)
			if Grove.station_id(t)==130:
				var model := MILL.instantiate()
				add_child(model)
				model.position = pos
				model.rotation.y = t.turn*PI/2
				mills[cell] = {"model":model,"stone":model.find_child("Laeufer",true,false),"until":int(t.mill_until)}
			elif t.get("kiln_until")!=null:
				var model := Node3D.new()
				add_child(model)
				model.position = pos
				model.rotation.y = t.turn*PI/2
				model.add_child(KILN.instantiate())
				model.add_child(HOT.instantiate())
				kilns[cell] = {"model":model,"until":int(t.kiln_until)}
			elif t.get("fire_until")!=null:
				var model := CAMP.instantiate()
				add_child(model)
				model.position = pos
				fires[cell] = {"model":model,"until":int(t.fire_until),"flame":null}


func _process(_delta: float) -> void:
	if fires.is_empty() and kilns.is_empty() and mills.is_empty():
		return
	var now := visual_time()
	if Prefs.values.motion:
		for mill in mills.values():
			if mill.until>now:
				mill.stone.rotate_y(_delta*1.6)
	for k in kilns.values():
		k.model.get_child(0).visible = k.until<=now
		k.model.get_child(1).visible = k.until>now
	for f in fires.values():
		if f.until>now and not f.flame:
			f.flame = Flame.new()
			f.flame.position.y = 0.11
			f.model.add_child(f.flame)
		elif f.until<=now and f.flame:
			f.flame.queue_free()
			f.flame = null


func pending_meshes() -> int:
	return _workers.size()+_dirty.size()+int(_job!=null)


func apply_settings() -> void:
	var reach: float = Prefs.values.grass if Prefs.values.grass else Prefs.radius()*4.0
	meadow.configure(reach)
	grass.set_shader_parameter("motion",Prefs.values.motion)
	woodland.material.set_shader_parameter("motion",Prefs.values.motion)
	woodland.last_eye = Vector3.INF
	foliage.set_shader_parameter("motion",Prefs.values.motion)


var _camp_mesh: Mesh

func mill_mesh() -> Mesh:
	if not _mill_mesh:
		var table := woodland._table(130,MILL.instantiate())
		_mill_mesh = table.mesh
		table.free()
	return _mill_mesh


func kiln_mesh() -> Mesh:
	if not _kiln_mesh:
		var instance := KILN.instantiate()
		_kiln_mesh = instance.find_children("*","MeshInstance3D",true,false)[0].mesh
		instance.free()
	return _kiln_mesh


func camp_mesh() -> Mesh:
	if not _camp_mesh:
		var instance := CAMP.instantiate()
		_camp_mesh = instance.get_child(0).mesh
		instance.free()
	return _camp_mesh


func update_ships(snapshot: Dictionary) -> void:
	for owner in ships.keys():
		if not snapshot.has(owner):
			ships[owner].queue_free()
			ships.erase(owner)
	for owner in snapshot:
		if not ships.has(owner):
			var ship := preload("res://world/ship.gd").new()
			ships[owner] = ship
			add_child(ship)
			ship.setup(snapshot[owner])
		else:
			ships[owner].update_status(snapshot[owner])
