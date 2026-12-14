extends RefCounted

var tuft := ArrayMesh.new()
var falling := MultiMesh.new()
const LIMIT := 54


func setup(root: Node3D, grass: ShaderMaterial, cube: Mesh) -> void:
	# Three tapered blades sharing a root. Only six triangles per tuft.
	var geometry := SurfaceTool.new()
	geometry.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 3:
		var rot := Basis(Vector3.UP,i*TAU/3)
		var lean := 0.045 if i==0 else 0.155
		var h := 1.0 if i==0 else 0.69
		for v in [0,1,2,2,3,0]:
			var top: bool = v>=2
			var x := (-1.0 if v==0 or v==3 else 1.0)*(0.024 if top else 0.058)
			geometry.set_uv(Vector2(float(i>0),float(top)))
			geometry.set_normal(Vector3.UP)
			geometry.add_vertex(rot*Vector3(x,h if top else 0.0,lean if top else 0.0))
	geometry.set_material(grass)
	geometry.commit(tuft)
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


func batch(root: Node3D, points: PackedVector3Array, objects: Array, reach: float) -> void:
	if points.is_empty():
		return
	var covered := {}
	for t in objects:
		covered[Vector2i(floori(t.x-root.position.x),floori(t.z-root.position.z))] = true
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.use_custom_data = true
	instances.mesh = tuft
	instances.instance_count = points.size()
	var n := 0
	for p in points:
		if covered.has(Vector2i(floori(p.x),floori(p.z))):
			continue
		var id := hash(p+root.position)
		var h := 0.17+0.037*(id%7)
		var shape := Basis(Vector3.UP,id*0.00006).scaled_local(Vector3(1,h,1))
		instances.set_instance_transform(n,Transform3D(shape,p))
		instances.set_instance_custom_data(n,Color((id&255)/255.0,float(id%19==0),0,1))
		n += 1
	instances.visible_instance_count = n
	var tufts := MultiMeshInstance3D.new()
	tufts.multimesh = instances
	tufts.name = "Wildgras"
	tufts.visibility_range_end = reach+13.0
	tufts.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(tufts)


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
