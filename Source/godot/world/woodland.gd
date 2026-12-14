extends RefCounted
## One reusable batch per model and detail level across the visible chunks.
## The source chunk owns even the log sections lying outside its bounds.

var chunks := {}
var shadow := ShaderMaterial.new()
var material := ShaderMaterial.new()
var batches := {}
var last_eye := Vector3.INF
var last_forward := Vector3.ZERO
var fruit := {}


func setup(parent: Node3D) -> void:
	shadow.shader = preload("res://world/canopy_shadow.gdshader")
	material.shader = preload("res://world/woodland.gdshader")
	material.set_shader_parameter("bark",preload("res://world/woods/bark.png"))
	material.set_shader_parameter("worn",preload("res://world/woods/worn.png"))
	material.set_shader_parameter("rings",preload("res://world/woods/rings.png"))
	material.set_shader_parameter("sprig",preload("res://world/woods/sprig.png"))
	material.set_shader_parameter("vein",preload("res://world/woods/vein.png"))
	var models := preload("res://world/woods/grove.glb").instantiate()
	for model: MeshInstance3D in models.get_children():
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.use_custom_data = true
		batch.mesh = model.mesh
		var node := MultiMeshInstance3D.new()
		node.name = model.name
		node.multimesh = batch
		node.material_override = material
		node.extra_cull_margin = 0.26
		if model.name.ends_with("Shadow"):
			node.material_override = shadow
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		elif model.name.ends_with("Far") or model.name.begins_with("Beech"):
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(node)
		batches[String(model.name)] = batch
	models.free()


# In the orchard, pick low points among the actual leaf sprays.
func fruit_positions(model: String) -> Array:
	if not fruit.has(model):
		var data: Array = batches[model].mesh.surface_get_arrays(0)
		var points := {}
		for i in data[Mesh.ARRAY_VERTEX].size():
			if data[Mesh.ARRAY_TEX_UV][i].x<8:
				continue
			var p: Vector3 = data[Mesh.ARRAY_VERTEX][i]
			if p.x*p.x+p.z*p.z<3.0:
				continue
			var sector := floori(atan2(p.x,p.z)*8.0/PI)
			if not points.has(sector) or p.y<points[sector].y:
				points[sector] = p
		fruit[model] = points.values()
	return fruit[model]


func replace(key: Vector2i, items: Array) -> void:
	if items.is_empty():
		if not chunks.erase(key):
			return
	else:
		chunks[key] = items
	last_eye = Vector3.INF


func update(camera: Camera3D) -> void:
	var eye := camera.global_position
	var forward := -camera.global_basis.z
	if eye.distance_squared_to(last_eye)<1.0 and forward.dot(last_forward)>0.997:
		return
	last_eye = eye
	last_forward = forward
	var planes := camera.get_frustum()
	var groups := {}
	var reach := 16.0*Prefs.radius()
	var light: bool = Prefs.values.resolution<80
	for items: Array in chunks.values():
		for obj in items:
			var p: Vector3 = obj.transform.origin
			var distance := p.distance_to(eye)
			var name: String = obj.model
			var radius: float = obj.radius
			if name.begins_with("Beech"):
				# A shadow can reach the player from outside the field of view.
				if distance<25.0:
					var caster := name+"Shadow"
					if not groups.has(caster):
						groups[caster] = []
					groups[caster].append(obj)
				p.y += 6.0*obj.transform.basis.y.length()
			if distance>reach+radius:
				continue
			# Leave room for near shadows and movement between culling passes.
			var margin := radius+1.5+distance*0.09
			var visible := true
			for plane in planes:
				if plane.distance_to(p)>margin:
					visible = false
					break
			if not visible:
				continue
			if distance>obj.detail*(0.68 if light else 1.0):
				name += "Far"
			if not groups.has(name):
				groups[name] = []
			groups[name].append(obj)
	for name in batches:
		var instances: MultiMesh = batches[name]
		var list: Array = groups.get(name,[])
		if list.size()>instances.instance_count:
			instances.instance_count = nearest_po2(list.size())
		for i in list.size():
			instances.set_instance_transform(i,list[i].transform)
			instances.set_instance_color(i,Color.WHITE)
			instances.set_instance_custom_data(i,list[i].tint)
		instances.visible_instance_count = list.size()
