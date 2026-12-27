extends RefCounted
## One reusable batch per model and detail level across the visible chunks.
## The source chunk owns even the log sections lying outside its bounds.

const Grove = preload("res://world/grove.gd")
var chunks := {}
var falling := {}
var shadow := ShaderMaterial.new()
var material := ShaderMaterial.new()
var canopy_shadows := Node3D.new()
var props := Node3D.new()
var batches := {}
var last_eye := Vector3.INF
var last_forward := Vector3.ZERO
var fruit := {}


func setup(parent: Node3D) -> void:
	parent.add_child(canopy_shadows)
	parent.add_child(props)
	shadow.shader = preload("res://world/canopy_shadow.gdshader")
	material.shader = preload("res://world/woodland.gdshader")
	material.set_shader_parameter("bark",preload("res://world/woods/bark.png"))
	material.set_shader_parameter("worn",preload("res://world/woods/worn.png"))
	material.set_shader_parameter("rings",preload("res://world/woods/rings.png"))
	material.set_shader_parameter("sprig",preload("res://world/woods/sprig.png"))
	material.set_shader_parameter("vein",preload("res://world/woods/vein.png"))
	material.set_shader_parameter("fir_bark",preload("res://world/woods/spruce.png"))
	material.set_shader_parameter("needles",preload("res://world/woods/needles.png"))
	var spruces := preload("res://world/woods/spruce.glb").instantiate()
	var models := preload("res://world/woods/grove.glb").instantiate()
	var grain := preload("res://world/woods/einkorn.glb").instantiate()
	var einkorn: MeshInstance3D = grain.find_children("*","MeshInstance3D",true,false)[0]
	einkorn.name = "Einkorn"
	var flax := preload("res://world/woods/flax.glb").instantiate()
	var plant := MeshInstance3D.new()
	plant.name = "Flax"
	var mesh := ArrayMesh.new()
	for part: MeshInstance3D in flax.find_children("*","MeshInstance3D",true,false):
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,part.mesh.surface_get_arrays(0))
		mesh.surface_set_material(mesh.get_surface_count()-1,part.mesh.surface_get_material(0))
	plant.mesh = mesh
	flax.free()
	var furniture := preload("res://world/models/85.glb").instantiate()
	var bench: MeshInstance3D = furniture.get_child(0)
	bench.name = "Bench"
	var mason := _table(128,preload("res://world/models/128.glb").instantiate())
	var carpenter := _table(129,preload("res://world/models/129.glb").instantiate())
	for model: MeshInstance3D in models.get_children()+spruces.get_children()+[bench,plant,einkorn,mason,carpenter]:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.use_custom_data = true
		batch.mesh = model.mesh
		var node := MultiMeshInstance3D.new()
		node.name = model.name
		node.multimesh = batch
		if model not in [bench,plant,einkorn,mason,carpenter]:
			node.material_override = material
		node.extra_cull_margin = 0.26
		if model.name.ends_with("Shadow"):
			node.material_override = shadow
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		elif model.name.ends_with("Far") or model.name.begins_with("Beech") or model.name.begins_with("Crown") or model.name.begins_with("Spruce"):
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if node.material_override==shadow:
			canopy_shadows.add_child(node)
		elif node.material_override==material:
			parent.add_child(node)
		else:
			props.add_child(node)
		batches[String(model.name)] = batch
	models.free()
	spruces.free()
	furniture.free()
	plant.free()
	grain.free()
	mason.free()
	carpenter.free()


func _table(id: int, source: Node3D) -> MeshInstance3D:
	var table := MeshInstance3D.new()
	table.name = Grove.TABLES[id]
	var mesh := ArrayMesh.new()
	for part: MeshInstance3D in source.find_children("*","MeshInstance3D",true,false):
		# Bake each part in table coordinates, including raised tools.
		var pose := part.transform
		var ancestor := part.get_parent_node_3d()
		while ancestor and ancestor!=source:
			pose = ancestor.transform*pose
			ancestor = ancestor.get_parent_node_3d()
		for surface in part.mesh.get_surface_count():
			var builder := SurfaceTool.new()
			builder.append_from(part.mesh,surface,pose)
			builder.set_material(part.mesh.surface_get_material(surface))
			builder.commit(mesh)
	table.mesh = mesh
	source.free()
	return table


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


func replace(key: Vector2i, items: Array, moving: Array = []) -> void:
	if moving.is_empty():
		falling.erase(key)
	else:
		falling[key] = moving
	if items.is_empty() and moving.is_empty():
		chunks.erase(key)
	else:
		chunks[key] = items
	last_eye = Vector3.INF


# Animated entries are not part of the static batch until the last leaf
# settles. A chunk update replaces the whole list, including any new cuts.
func _animate(now: int) -> Array:
	var moving := Grove.new()
	for key in falling.keys():
		var trees: Array = falling[key]
		for index in range(trees.size()-1,-1,-1):
			var t: Dictionary = trees[index]
			var elapsed := maxf(0.0,(now-int(t.fallen))*0.001)
			if elapsed<Grove.END:
				moving.animate(t,elapsed)
			else:
				var settled := Grove.new()
				settled.animate(t,Grove.END)
				chunks[key].append_array(settled.models)
				trees.remove_at(index)
		if trees.is_empty():
			falling.erase(key)
	return moving.models


func update(camera: Camera3D, now: int) -> void:
	var eye := camera.global_position
	var forward := -camera.global_basis.z
	if falling.is_empty() and eye.distance_squared_to(last_eye)<1.0 and forward.dot(last_forward)>0.997:
		return
	last_eye = eye
	last_forward = forward
	var planes := camera.get_frustum()
	var groups := {}
	var benches := {}
	var reach := 16.0*Prefs.radius()
	var light: bool = Prefs.values.resolution<80
	var visible_chunks := chunks.values()
	if not falling.is_empty():
		visible_chunks.append(_animate(now))
	for items: Array in visible_chunks:
		for obj in items:
			var p: Vector3 = obj.transform.origin
			var distance := p.distance_to(eye)
			var name: String = obj.model
			var radius: float = obj.radius
			if obj.has("bench"):
				if benches.has(obj.bench):
					continue
				benches[obj.bench] = true
			if name.begins_with("Spruce") or name.begins_with("Beech") or name.begins_with("Crown"):
				# A shadow can reach the player from outside the field of view.
				if distance<25.0:
					var caster := name+"Shadow"
					if not groups.has(caster):
						groups[caster] = []
					groups[caster].append(obj)
				p += 6.0*obj.transform.basis.y
			if distance>reach+radius:
				continue
			if name in ["Flax","Einkorn"] and distance>(20.0 if light else 32.0):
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
			# Keep the current mesh when the player paces along its boundary.
			var limit: float = obj.detail*(0.68 if light else 1.0)
			obj.far = distance>limit+(0.0 if not obj.has("far") else -1.2 if obj.far else 1.2)
			# Tables stay visible without a dedicated distant mesh. Other props may fade out.
			if obj.far and (not obj.has("bench") or batches.has(name+"Far")):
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
