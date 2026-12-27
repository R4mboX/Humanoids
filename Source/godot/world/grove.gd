extends RefCounted
## Compact batches per root chunk. A log crossing a boundary stays in its original batch.

const TABLES := {85:"Bench", 128:"Mason", 129:"Carpenter", 130:"Mill"}
const WOOD := Color("75432a")
const IMPACT := 1.45
const SETTLED := 1.55
const END := 2.65
var falls := []
var models := []
var transforms := []
var colors := []
# Per-instance attributes keep bark rigid and let each type share the shader.
enum Style { STATIC, ORCHARD = 3, GATHER }
var styles := []
var detail := []
var variation := 0.0
var style := Style.STATIC
var point := Vector3.ZERO
var now := 0
var next_stage := 0
var scale := 1.0
var frame := Basis.IDENTITY


func _box(center: Vector3, extent: Vector3, color: Color, rotation := Basis.IDENTITY, reach := 0.0) -> void:
	transforms.append(Transform3D(frame*rotation*Basis.from_scale(extent*scale), point+frame*center*scale))
	colors.append(color)
	styles.append(Color(style*0.1,variation,reach*0.01,1.0))
	if reach>0.0:
		detail.append(transforms.size()-1)


func _model(name: String, radius: float, reach: float, offset := Vector3.ZERO, basis := Basis.IDENTITY) -> void:
	var pose := Transform3D(frame*basis*scale,point+frame*offset*scale)
	models.append({"model":name,"transform":pose,"radius":radius*scale,
			"detail":reach,"tint":Color(variation,0,0,1)})


func _tree(t: Dictionary, woodland) -> void:
	var age: float = t.get("age", INF)
	var times: Array = Contract.catalog.timing.tree_ms
	if t.get("spruce",false):
		var stage := 0 if age<times[0] else 1 if age<times[1] else 2
		var form := int(t.form)
		var height: float = [13.6,16.5,10.8][form]
		var factor: float = [0.76/height,3.8/height,1.0][stage]
		_model("Spruce%d"%form,10.0*factor,6.0+12.0*factor,Vector3.ZERO,Basis.from_scale(Vector3.ONE*factor))
	elif age<times[0]:
		_model("Seed",1.0,9.0)
	elif age<times[1]:
		_model("Young",4.5,15.0)
	else:
		var name := "Beech%d"%(int(t.get("form",0))%6)
		_model(name,8.5,18.0)
		if t.get("fruit",false):
			style = Style.ORCHARD
			for p: Vector3 in woodland.fruit_positions(name):
				var color := Color("d8423e") if p.x>0 else Color("f49e3c")
				_box(p,Vector3.ONE*0.28,color,Basis.IDENTITY,39.0)
				_box(p+Vector3.UP*0.18,Vector3(0.06,0.13,0.06),WOOD,Basis.IDENTITY,31.0)


# The server replaces the original yaw with the fall direction. Keep the
# roots fixed and turn the crown in its original orientation around the cut.
func _fallen(t: Dictionary) -> void:
	var standing := Basis(Vector3.UP,-float(t.get("standingAngle",t.angle)))
	if t.get("stump",false):
		_model("Stump",2.0,INF,Vector3.ZERO,frame.inverse()*standing)
	if now>0 and now-int(t.fallen)<END*1000:
		falls.append(t)
	else:
		_trunk(t,END)


func animate(t: Dictionary, elapsed: float) -> void:
	frame = Basis(Vector3.UP,-float(t.angle))
	point = Vector3(t.x,t.y,t.z)
	scale = float(t.get("size",1.0))
	variation = (hash(Vector2(t.x,t.z))&255)/255.0
	_trunk(t,elapsed)


func _trunk(t: Dictionary, elapsed: float) -> void:
	var spec: Dictionary = Contract.catalog.shapes.log
	var slope := float(t.get("slope",0))
	var u := clampf(elapsed/IMPACT,0.0,1.0)
	var fall := u*(0.12+u*(0.46+0.42*u))
	var bounce := 0.012*sin(PI*clampf((elapsed-IMPACT)/(SETTLED-IMPACT),0,1))
	var tilt := (atan(slope)-PI*0.5)*fall+bounce
	var rotation := Basis(Vector3.BACK,tilt)
	var blend := smoothstep(0.08,1.0,fall)
	var cut := Vector3(spec.offset,0.52+slope*spec.offset,0)
	var pivot := Vector3(0,0.56,0).lerp(cut,blend)
	var length := lerpf(1.52,spec.length*sqrt(1+slope*slope),blend)
	for i in int(spec.segments):
		if int(t.get("cuts",0)) & (1<<i):
			continue
		var mid := pivot+rotation.y*((i+0.5)*length)
		var width := lerpf(0.96-i*0.105,1.0,blend)
		# Close the gaps while upright and expose the ends on impact.
		var extent := length+lerpf(0.025,-0.045,smoothstep(1.35,IMPACT,elapsed))
		_model("Log",1.6,INF,mid,rotation.scaled_local(Vector3(width,extent*0.5,width)))
	if elapsed>=END:
		return
	var remain := 1.0-smoothstep(1.30,1.90,elapsed)
	if remain>0.001:
		var azimuth := Basis(Vector3.UP,t.angle-float(t.get("standingAngle",t.angle)))
		var spring := 0.10*sin(PI*clampf((elapsed-IMPACT)/0.22,0,1))
		var squeeze := 1.0-0.74*smoothstep(1.24,1.48,elapsed)+spring
		var stretch := length/1.52
		var crown := rotation*Basis.from_scale(Vector3(squeeze,stretch,1))*azimuth
		var anchor := pivot+rotation.y*(6.35*stretch)+Vector3.UP*(1.0-squeeze)*0.45
		crown *= remain
		if t.get("spruce",false):
			_model("Spruce%d"%int(t.form),13.0,18.0,pivot-crown.y*0.56,crown)
		else:
			_model("Crown%d"%(int(t.get("form",0))%6),12.0,18.0,anchor-crown.y*6.78,crown)
	if not t.get("spruce",false) and elapsed>1.25 and Prefs.values.motion and t.get("age",INF)>=Contract.catalog.timing.tree_ms[1]:
		_scatter(elapsed,slope)


func _scatter(elapsed: float, slope: float) -> void:
	# Absolute time and stable indices keep late arrivals in the same phase.
	for i in (12 if Prefs.values.resolution<80 else 30):
		var phase := i*2.39996+variation*TAU
		var age := elapsed-1.25-0.012*(i%20)
		if age<0 or age>1.15:
			continue
		var x := 8.3+2.7*cos(phase)+age*1.35
		var height := maxf(0.12,1.1+0.3*(i%7)+age*(1.55-5.3*age))
		var offset := Vector3(x,slope*x+height,sin(phase)*(1.6+age)+0.4*sin(5*age+phase))
		var spin := Basis(Vector3.UP,phase+age*6)*Basis(Vector3.RIGHT,phase+age*8)
		var size := smoothstep(0,0.1,age)*(1.0-smoothstep(0.78,1.15,age))
		if size>0.001:
			_model("Leaf",0.3,INF,offset,spin*size)


func _crop(t: Dictionary) -> void:
	var name := "Bramble" if t.kind==4 else "Strawberry"
	var ripe := int(t.get("ripeAt",0))
	if now<ripe:
		var change := ripe
		if t.has("planted"):
			# Only newly planted shrubs grow. Picking leaves the mature plant.
			var duration := int(Contract.catalog.timing.regrow_ms)
			var progress := clampf(float(now-t.planted)/duration,0.0,1.0)
			scale = lerpf(0.23,1.0,progress)
			change = mini(ripe,now+duration/24)
		if next_stage==0 or change<next_stage:
			next_stage = change
	if t.kind in [9,10]:
		_model("Flax" if t.kind==9 else "Einkorn",1.3,INF)
		return
	_model(name,1.4,8.0)
	if now>=ripe:
		_model(name+"Fruit",1.4,8.0)


# Objects saved before 0.7.46 carry only the mason flag and fuel timers.
static func station_id(t: Dictionary) -> int:
	if t.has("icon"):
		return int(t.icon)
	if t.get("fire_until")!=null:
		return 99
	if t.get("kiln_until")!=null:
		return 113
	return 128 if t.get("mason",false) else 85


func _floor_item(t: Dictionary) -> void:
	match int(t.kind):
		1,2,3:
			_model("Wood%d"%int(t.kind),1.2,10.0)
		4,5,9,10:
			_crop(t)
		7:
			if t.get("fire_until")!=null or t.get("kiln_until")!=null or station_id(t)==130:
				return
			# Both server halves point to the same centre. Either chunk
			# can be the first to stream in when the table straddles a seam.
			frame = Basis(Vector3.UP,t.turn*PI/2)
			_model(TABLES[station_id(t)],1.7,11.0,Vector3(0.5-t.side,0,0))
			models.back().bench = t.bench


func batch(root: Node3D, trees: Array, cube: Mesh, woodland) -> void:
	for t in trees:
		variation = (hash(Vector2(t.x,t.z))&255)/255.0
		style = Style.GATHER if t.kind in [1,2,3,6] else Style.STATIC
		point = Vector3(t.x,t.y,t.z) - root.position
		frame = Basis(Vector3.UP,-float(t.get("angle",0)))
		scale = float(t.get("size",1.0)) if t.kind==0 else 1.0
		if t.kind != 0:
			_floor_item(t)
		elif t.get("fallen",0):
			_fallen(t)
		else:
			_tree(t,woodland)
	for entry in models:
		entry.transform.origin += root.position
	if transforms.is_empty():
		return
	var main := []
	for i in styles.size():
		if styles[i].b==0.0:
			main.append(i)
	_group(root,cube,main,false)
	_group(root,cube,detail,true)


func _group(root: Node3D, cube: Mesh, indices: Array, fine: bool) -> void:
	if indices.is_empty():
		return
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.use_colors = true
	instances.use_custom_data = true
	instances.mesh = cube
	instances.instance_count = indices.size()
	for i in indices.size():
		var j: int = indices[i]
		instances.set_instance_transform(i,transforms[j])
		instances.set_instance_color(i,colors[j])
		instances.set_instance_custom_data(i,styles[j])
	var node := MultiMeshInstance3D.new()
	node.multimesh = instances
	node.extra_cull_margin = 0.25
	if fine:
		node.visibility_range_end = 73
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(node)
