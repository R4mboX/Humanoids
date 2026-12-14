extends RefCounted
## Compact batches per root chunk. A log crossing a boundary stays in its original batch.

const WOOD := Color("75432a")
const PALE := Color("d69253")
const BARK := Color("755341")
const IMPACT := 1.45
const SETTLED := 1.55
const END := 2.65
var falls := []
var models := []
var transforms := []
var colors := []
# Per-instance attributes keep bark rigid and let each type share the shader.
enum Style { STATIC, SHRUB = 2, ORCHARD, GATHER, BERRY }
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
	if age<times[0]:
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
		_model("Crown%d"%(int(t.get("form",0))%6),12.0,18.0,anchor-crown.y*6.78,crown)
	if elapsed>1.25 and Prefs.values.motion and t.get("age",INF)>=Contract.catalog.timing.tree_ms[1]:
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


func _berries(t: Dictionary) -> void:
	var shrub: bool = t.kind==4
	var ripe := int(t.get("ripeAt",0))
	if now<ripe:
		var change := ripe
		if t.has("planted"):
			var step := int(Contract.catalog.timing.regrow_ms)/4.0
			var stage := clampi(floori((now-t.planted)/step),0,3)
			scale = 0.35+0.16*stage
			change = mini(ripe,int(t.planted+step*(stage+1)))
		if next_stage==0 or change<next_stage:
			next_stage = change
	var h := 1.06 if shrub else 0.45
	var r := 0.45 if shrub else 0.35
	var leaves := Color("33653d") if shrub else Color("4a872e")
	_box(Vector3(0,h*0.32,0),Vector3(0.09,h*0.64,0.09),WOOD)
	style = Style.SHRUB
	_box(Vector3(0,h*0.68,0),Vector3(r*1.22,h*0.6,r*1.14),leaves.lightened(0.08))
	for i in 5:
		var a := i*TAU/5.0
		var axis := Vector3(cos(a),0,sin(a))
		var y := (0.36+0.11*(i%3))*h
		style = Style.SHRUB
		_box(axis*r*0.61+Vector3.UP*y,Vector3(r*0.78,h*0.47,r*0.9),leaves.lightened((i%3)*0.07),Basis(Vector3.UP,-a))
		if now>=ripe and (shrub or i%2==0):
			var fruit := axis*r*0.88+Vector3.UP*(y+h*0.24)
			style = Style.BERRY
			var color := Color("5f3f99") if shrub else Color("ec3740")
			_box(fruit,Vector3(0.135,0.15,0.135),color)
			_box(fruit+Vector3.UP*0.067,Vector3(0.096,0.045,0.096),Color("c789c7") if shrub else Color("97be46"))


func _floor_item(t: Dictionary) -> void:
	var form := int(t.get("form",0))
	match int(t.kind):
		1,2,3:
			_model("Wood%d"%int(t.kind),1.2,10.0)
		4,5:
			_berries(t)
		7:
			frame = Basis(Vector3.UP,t.turn*PI/2)
			_box(Vector3(0,0.895,0),Vector3(1,0.21,0.99),Color("bb7541"))
			for z in [-0.38,0.38]:
				_box(Vector3(0,0.83,z),Vector3(1,0.12,0.15),WOOD)
				_box(Vector3(-0.33 if t.side==0 else 0.33,0.39,z),Vector3(0.18,0.78,0.17),WOOD)
			_box(Vector3(0,0.23,0),Vector3(1,0.09,0.68),BARK)
			for z in [-0.26,0,0.26]:
				_box(Vector3(0,0.994,z),Vector3(1,0.025,0.015),WOOD)
			if t.side==0:
				_box(Vector3(-0.12,1.055,0.08),Vector3(0.41,0.1,0.32),PALE)
			else:
				_box(Vector3(0.21,1.055,0.19),Vector3(0.28,0.09,0.32),Color("655762"))
		6:
			var dim: Array = Contract.catalog.shapes.objects["6"]
			var h: float = dim[1+form%3]
			_box(Vector3(0,h*0.34,0),Vector3(0.32,h*0.68,0.29),Color("77727c"))
			_box(Vector3(0.02,h*0.84,-0.02),Vector3(0.21,h*0.32,0.19),Color("bfb4ab"))
			_box(Vector3(-0.15,h*0.32,0.074),Vector3(0.13,0.44*h,0.184),Color("938d91"),Basis(Vector3.UP,0.52),23.0)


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
