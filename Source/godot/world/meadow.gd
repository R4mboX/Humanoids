extends RefCounted

var patches := {}
var clearings := {}
var layers: Array[MultiMesh] = []
var last_eye := Vector3.INF
var reach := 0.0
var rows := 0
# Leave the top face legible once mining has actually started.
var clearing := Vector3i.ZERO:
	set(value):
		if value!=clearing:
			clearing = value
			last_eye = Vector3.INF
var grass: ShaderMaterial
var falling := MultiMesh.new()
const LIMIT := 54


# One small mesh shared by every grass block. No per-blade CPU work
# during streaming. UV encodes the edge and detail order, the normal the lean.
func _patch(limit: int) -> ArrayMesh:
	var geometry := SurfaceTool.new()
	geometry.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 473
	for z in rows:
		for x in rows:
			var p := (Vector2(x,z)+Vector2(rng.randf_range(0.23,0.77),rng.randf_range(0.23,0.77)))/rows-Vector2(0.5,0.5)
			var angle := rng.randf()*TAU
			for i in (4 if rows==3 else 5):
				var dir := Vector2.from_angle(angle+2.4*i)
				var root := p+dir*rng.randf_range(0.018,0.07)
				var variety := rng.randf_range(0.02,0.98)
				# Generate the same sequence at every level, skipping only
				# blades that the shader has already faded to zero.
				var tier := i+int(i<2 and (x+z)%2==1)
				if tier>=limit:
					continue
				for edge in [-1,1,0]:
					geometry.set_uv(Vector2(edge,tier+variety))
					geometry.set_normal(Vector3(dir.x,0,dir.y))
					geometry.add_vertex(Vector3(root.x,1 if edge==0 else 0,root.y))
	geometry.set_material(grass)
	return geometry.commit()


func setup(root: Node3D, material: ShaderMaterial, cube: Mesh) -> void:
	grass = material
	for i in 3:
		var instances := MultiMesh.new()
		instances.transform_format = MultiMesh.TRANSFORM_3D
		instances.use_custom_data = true
		layers.append(instances)
		var field := MultiMeshInstance3D.new()
		field.multimesh = instances
		field.name = "Wildgras%d"%i
		field.extra_cull_margin = 0.9
		field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(field)
	falling.transform_format = MultiMesh.TRANSFORM_3D
	falling.use_colors = true
	falling.use_custom_data = true
	falling.mesh = cube
	falling.instance_count = LIMIT
	falling.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = falling
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(node)


func configure(distance: float) -> void:
	var size := 3 if Prefs.values.resolution<80 else 5
	if size!=rows or reach!=distance:
		last_eye = Vector3.INF
	if size!=rows:
		rows = size
		for i in layers.size():
			layers[i].mesh = _patch([5,3,1][i])
	reach = distance
	grass.set_shader_parameter("reach",reach)
	grass.set_shader_parameter("motion",Prefs.values.motion)


func _near(key: Vector2i, eye: Vector3) -> bool:
	var offset := Vector2(key.x*16+8-eye.x,key.y*16+8-eye.z)
	return offset.length_squared()<=(reach+13.0)*(reach+13.0)


func forget(key: Vector2i) -> void:
	clearings.erase(key)
	if patches.erase(key) and _near(key,last_eye):
		last_eye = Vector3.INF


func batch(key: Vector2i, points: PackedVector3Array, objects: Array) -> void:
	var covered := {}
	var low := PackedVector3Array()
	for t in objects:
		if t.kind not in [4,5,6,7]:
			covered[Vector2i(floori(t.x),floori(t.z))] = true
		if t.kind in [1,2,3,4,5,6,7,9,10] or (t.kind==0 and t.get("age",INF)<Contract.catalog.timing.tree_ms[0]):
			low.append(Vector3(t.x,t.y,t.z))
	clearings[key] = low
	var origin := Vector3(key.x*16,0,key.y*16)
	var roots := PackedVector3Array()
	for local in points:
		var p := origin+local
		if not covered.has(Vector2i(floori(p.x),floori(p.z))):
			roots.append(p)
	patches[key] = roots
	if _near(key,last_eye):
		last_eye = Vector3.INF


# Keep just three reusable batches. A one-block margin lets the camera
# travel between updates without revealing a missing patch at a boundary.
func update(eye: Vector3) -> void:
	if last_eye.distance_squared_to(eye)<0.64:
		return
	last_eye = eye
	var groups := [PackedVector3Array(),PackedVector3Array(),PackedVector3Array()]
	var radius2 := (reach+1.0)*(reach+1.0)
	# Keep short grass around deadwood, berries and seedlings even if the adjacent
	# grass belongs to another chunk. Only the exact footprint stays bare.
	var shorter := {}
	if clearing.y>0:
		for dx in range(-1,2):
			for dz in range(-1,2):
				shorter[clearing+Vector3i(dx,0,dz)] = 1.0 if dx==0 and dz==0 else 0.79
	for key: Vector2i in patches:
		if not _near(key,eye):
			continue
		for p: Vector3 in clearings[key]:
			if p.distance_squared_to(eye)<radius2:
				for dx in range(-1,2):
					for dz in range(-1,2):
						var cell := Vector3i(p.floor())+Vector3i(dx,0,dz)
						shorter[cell] = maxf(shorter.get(cell,0.0),0.945 if dx==0 and dz==0 else 0.32 if dx*dz else 0.67)
		for point: Vector3 in patches[key]:
			var d2 := eye.distance_squared_to(point)
			if d2<radius2:
				groups[0 if d2<49 else (1 if d2<196 else 2)].append(point)
	for i in layers.size():
		var instances := layers[i]
		var points: PackedVector3Array = groups[i]
		if points.size()>instances.instance_count:
			instances.instance_count = nearest_po2(points.size())
		for j in points.size():
			var p := points[j]
			var id := hash(p)
			var orientation := Basis(Vector3.UP,(id&3)*PI*0.5)
			instances.set_instance_transform(j,Transform3D(orientation,p))
			var low: float = shorter.get(Vector3i(p.floor()),0.0)
			instances.set_instance_custom_data(j,Color(((id>>2)&255)/255.0,((id>>10)&255)/255.0,low,1))
		instances.visible_instance_count = points.size()


func autumn(terrain, weather, eye: Vector3) -> void:
	var density: float = weather.blend if weather.season==2 else (1.0-weather.blend if weather.season==3 else 0.0)
	if density<=0.01 or not Prefs.values.motion:
		falling.visible_instance_count = 0
		return
	var n := 0
	var center := Vector2i(floori(eye.x/16),floori(eye.z/16))
	for d in [Vector2i.ZERO]+terrain.NEIGHBORS:
		for crown: Vector4 in terrain.light.foliage.get(center+d,[]):
			if crown.w<2.0 or Vector2(eye.x-crown.x,eye.z-crown.z).length_squared()>441:
				continue
			var seed_value := hash(crown)&1023
			for i in ceili(7*density):
				if n>=LIMIT:
					break
				var angle := seed_value*0.27+i*2.39
				var t := fposmod(weather.motion_time*(0.14+0.007*i)+angle,1.0)
				var u := angle+t*TAU
				var path: Vector2 = Vector2.from_angle(angle)*crown.w*0.76+weather.wind*3.4*t
				path += Vector2(sin(u*2.0),cos(u*2.5))*0.37
				var p := Vector3(crown.x+path.x,crown.y+crown.w*(0.1-2.28*t),crown.z+path.y)
				var y: float = terrain.light.rain_floor(floori(p.x),floori(p.z))
				if y<0 or p.y<=y:
					continue
				var scale := smoothstep(0,0.12,t)*smoothstep(0,0.36,p.y-y)*(1.0-smoothstep(15,21,eye.distance_to(p)))
				var basis := Basis.from_euler(Vector3(sin(u*3.0),u,cos(u*2.0)))
				basis = basis.scaled_local(Vector3(0.16,0.027,0.13)*scale)
				falling.set_instance_transform(n,Transform3D(basis,p))
				falling.set_instance_color(n,Color("d76523").lerp(Color("f3bb35"),(i%4)*0.3))
				falling.set_instance_custom_data(n,Color(0.4,0,0,1))
				n += 1
	falling.visible_instance_count = n
