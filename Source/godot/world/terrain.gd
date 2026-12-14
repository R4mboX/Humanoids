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
var parts := {}
var benches := {}
var _objects := {}
var server_ms := 0
var sea := 28
var _ripening := {}
var _visible := {}
var _revisions := {}
var _dirty := {}
var _generation := 0
var _job: Job
var _workers := {}
var parallel := OS.has_feature("threads")
var _palette := {}
var foliage := ShaderMaterial.new()
var water := ShaderMaterial.new()
var _currents := {}
var _cube := BoxMesh.new()
var blade := BoxMesh.new()
var grass := ShaderMaterial.new()
var last_uploads := 0
var mesh_us := 0


func _ready() -> void:
	for id in Contract.blocks:
		var color := Color(Contract.blocks[id].color)
		_palette[id] = color
	water.shader = preload("res://world/water.gdshader")
	water.render_priority = -8
	ground.shader = preload("res://world/ground.gdshader")
	foliage.shader = preload("res://world/foliage.gdshader")
	_cube.material = foliage
	blade.material = grass
	grass.shader = preload("res://world/grass.gdshader")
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
		light.trees(at,items)
		for n in NEIGHBORS:
			_mark(at+n)
		parts[at] = []
		cylinders[at] = Movement.obstacles(items, parts[at])
		_mark(at)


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


func build(budget_us := 0) -> void:
	var started := Time.get_ticks_usec()
	_build(budget_us)
	if last_uploads or busy():
		mesh_us = Time.get_ticks_usec()-started


func _build(budget_us: int) -> void:
	for key in _ripening.keys():
		if server_ms >= _ripening[key]:
			_ripening.erase(key)
			_mark(key)
	# Roughly one quarter of a frame, bounded even when the browser is suspended.
	if budget_us <= 0:
		budget_us = clampi(int(get_process_delta_time() * 250000), 3500, 25000)
	var until := Time.get_ticks_usec() + budget_us
	last_uploads = 0
	if parallel:
		_parallel_build(until)
		return
	while busy() and Time.get_ticks_usec() < until and last_uploads < 4:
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


func _parallel_build(until: int) -> void:
	# Two batches at most. Only immutable chunk snapshots are shared with workers.
	for task: int in _workers.keys():
		if Time.get_ticks_usec() >= until:
			return
		if not WorkerThreadPool.is_task_completed(task):
			continue
		WorkerThreadPool.wait_for_task_completion(task)
		var job: Job = _workers[task]
		_workers.erase(task)
		if _revisions.get(job.at) == job.revision:
			_upload(job)
			last_uploads += 1
	while _workers.size() < 2 and not _dirty.is_empty() and Time.get_ticks_usec() < until:
		var at: Vector2i = _dirty.keys()[0]
		_dirty.erase(at)
		var job := Job.new(at, _revisions[at], blocks, _palette, light.sample(at), _currents[at])
		var task := WorkerThreadPool.add_task(job.advance.bind(int(Contract.catalog.world.height)), false, "R4Craft terrain")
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
	for part in [job.land, job.water]:
		if part.indices.is_empty():
			continue
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, part.arrays())
		mesh.surface_set_material(mesh.get_surface_count()-1, ground if part == job.land else water)
	node.mesh = mesh
	node.position = Vector3(key.x * 16, 0, key.y * 16)
	_visible[key] = node
	add_child(node)
	var grove := Grove.new()
	grove.now = server_ms
	grove.batch(node,_objects[key],_cube)
	_meadow(node,job.meadow)
	_ripening.erase(key)
	if grove.next_stage > 0:
		_ripening[key] = grove.next_stage

func change_object(at: Vector2i, id: String, replacement: Dictionary) -> void:
	var list: Array = _objects[at].filter(func(t: Dictionary) -> bool: return t.id != id)
	if not replacement.is_empty():
		list.append(replacement)
	objects(at,list)

func _furniture(at: Vector2i, list: Array) -> void:
	for t in _objects.get(at,[]):
		if t.kind == 7:
			benches.erase(Vector3i(Vector3(t.x,t.y,t.z).floor()))
	for t in list:
		if t.kind == 7:
			benches[Vector3i(Vector3(t.x,t.y,t.z).floor())] = t.bench


func pending_meshes() -> int:
	return _workers.size()+_dirty.size()+int(_job!=null)


func apply_settings() -> void:
	var reach: float = Prefs.values.grass if Prefs.values.grass else Prefs.radius()*4.0
	grass.set_shader_parameter("reach",reach)
	grass.set_shader_parameter("motion",Prefs.values.motion)


func _meadow(root: Node3D, points: PackedVector3Array) -> void:
	if points.is_empty():
		return
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.mesh = blade
	instances.instance_count = points.size()
	for i in points.size():
		var h := 0.13+0.026*(i%6)
		var shape := Basis(Vector3.UP,i*2.4).scaled_local(Vector3(0.13,h,0.038))
		instances.set_instance_transform(i,Transform3D(shape,points[i]+Vector3.UP*h*0.5))
	var tufts := MultiMeshInstance3D.new()
	tufts.multimesh = instances
	tufts.visibility_range_end = 52
	tufts.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(tufts)
