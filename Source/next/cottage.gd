extends Node3D
## An offline landmark. The shared block generator never places buildings.
const OAK := Color("80442f")
const TRIM := Color("4a2732")
const PAINT := Color("ffe6ae")
const SLATE := Color("92373a")
var wood := BoxMesh.new()
var lit := StandardMaterial3D.new()
var blocks := []
var palette := []
var lamps := []
var rng := RandomNumberGenerator.new()


func _box(p: Vector3, size: Vector3, tint: Color, turn := 0.0) -> void:
	blocks.append(Transform3D(Basis(Vector3.UP,turn)*Basis.from_scale(size),p))
	palette.append(tint)


func _pane(x: float, y: float, width: float, h: float, z: float) -> void:
	_box(Vector3(x,y,z),Vector3(width+0.28,h+0.28,0.22),TRIM)
	var window := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = Vector3(width,h,0.09)
	shape.material = lit
	window.mesh = shape
	window.position = Vector3(x,y,z+0.12)
	add_child(window)
	_box(Vector3(x,y,z+0.18),Vector3(0.087,h,0.08),OAK)
	_box(Vector3(x,y,z+0.18),Vector3(width,0.085,0.08),OAK)
	_box(Vector3(x,y-h*0.5-0.18,z+0.12),Vector3(width+0.55,0.16,0.4),OAK)


func _ready() -> void:
	rng.seed = 130427
	position = Vector3(48,32,-43)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	wood.material = mat
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lit.albedo_color = Color("ffcb69")
	_box(Vector3(0,0.14,0),Vector3(9.4,0.35,6.45),Color("746274"))
	for i in 12:
		var tint := PAINT.darkened(rng.randf()*0.055)
		_box(Vector3(0,0.45+i*0.31,0),Vector3(9,0.298,6),tint)
	for x in [-4.47,-1.34,1.34,4.47]:
		for z in [-2.98,2.98]:
			_box(Vector3(x,2.12,z),Vector3(0.26,4.15,0.28),OAK)
	for z in [-1.48,1.48]:
		_box(Vector3(-4.52,2.17,z),Vector3(0.21,2.05,1.8),TRIM)
		var pane := MeshInstance3D.new()
		var shape := BoxMesh.new()
		shape.size = Vector3(0.1,1.81,1.56)
		shape.material = lit
		pane.mesh = shape
		pane.position = Vector3(-4.65,2.17,z)
		add_child(pane)
		_box(Vector3(-4.72,2.17,z),Vector3(0.09,1.83,0.09),OAK)
		_box(Vector3(-4.72,2.17,z),Vector3(0.09,0.09,1.58),OAK)
	_box(Vector3(0,2.05,3.04),Vector3(2.2,3.62,0.28),TRIM)
	_box(Vector3(0,1.83,3.2),Vector3(1.81,3.08,0.15),OAK)
	_pane(0,2.5,1.12,1.06,3.28)
	_box(Vector3(0.6,1.3,3.38),Vector3(0.16,0.16,0.21),Color("f7be52"))
	for x in [-2.92,2.92]:
		_pane(x,2.17,1.83,1.83,3.06)
		for side in [-1,1]:
			_box(Vector3(x+1.23*side,2.15,3.14),Vector3(0.4,2.09,0.17),Color("467371"))
	for i in 9:
		var width := 10.74-i*1.1
		var height := 4.12+i*0.47
		_box(Vector3(0,height-0.14,0),Vector3(width-1.54,0.47,6.0),PAINT.darkened(0.08))
		for sign_x in [-1,1]:
			var x: float = sign_x*(width/2-0.52)
			_box(Vector3(x,height,0),Vector3(1.1,0.54,7.36),SLATE.lightened(i*0.017))
			_box(Vector3(x,height,3.7),Vector3(1.16,0.56,0.25),TRIM)
	_box(Vector3(0,8.35,0),Vector3(1,0.47,7.76),TRIM)
	_box(Vector3(0,4.14,3.13),Vector3(9.4,0.41,0.28),TRIM)
	_pane(0,5.63,1.24,1.23,3.09)
	_box(Vector3(2.71,6.18,-0.87),Vector3(1.04,3.49,1.06),Color("774450"))
	_box(Vector3(2.71,8.0,-0.87),Vector3(1.3,0.32,1.34),TRIM)
	for k in 3:
		_box(Vector3(0,0.15-0.2*k,3.83+k*0.47),Vector3(3.35,0.3,1.45),OAK)
	for i in range(-10,13):
		if abs(i+2)<2:
			continue
		_box(Vector3(i,-0.61,6.5),Vector3(0.31,3.8,0.31),OAK)
	for i in 2:
		_box(Vector3(-7,0.55+0.45*i,6.5),Vector3(6,0.16,0.17),OAK)
		_box(Vector3(6,0.55+0.45*i,6.5),Vector3(12,0.16,0.17),OAK)
	for i in 105:
		var x := rng.randf_range(-4.5,4.5)
		if absf(x)<1.9:
			continue
		var z := rng.randf_range(3.3,4.8)
		var h := rng.randf_range(0.4,0.92)
		_box(Vector3(x,0,z),Vector3(0.47,2*h,0.47),Color("507b36"))
		_box(Vector3(x,h+0.07,z),Vector3(0.14,0.15,0.14),[Color("fff0d6"),Color("e0565b"),Color("ffb64a")][i%3])
	var model := MultiMesh.new()
	model.transform_format = MultiMesh.TRANSFORM_3D
	model.use_colors = true
	model.mesh = wood
	model.instance_count = blocks.size()
	for i in blocks.size():
		model.set_instance_transform(i,blocks[i])
		model.set_instance_color(i,palette[i])
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = model
	add_child(batch)
	for p in [Vector3(-2.85,2.1,4.0),Vector3(2.85,2.1,4.0),Vector3(-5.4,2.2,-0.05)]:
		var lamp := OmniLight3D.new()
		lamp.position = p
		lamp.omni_range = 6.7
		lamp.omni_attenuation = 0.94
		lamp.light_color = Color("ffa34b")
		lamp.shadow_enabled = false
		add_child(lamp)
		lamps.append(lamp)


func light(day: float) -> void:
	var warmth := 1.0-smoothstep(0.0,0.85,day)
	lit.albedo_color = Color("ffebbf").lerp(Color("ffbd51"),warmth)
	for lamp in lamps:
		lamp.light_energy = 1.24*warmth
		lamp.visible = warmth>0.01
