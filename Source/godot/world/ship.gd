extends Node3D
## Shared mesh, with separate movable glass and damage effects per ship.
const HULL = preload("res://world/models/sturmfalke.glb")
const LAB = preload("res://world/models/bordlabor.glb")
var door := Node3D.new()
var smoke := Node3D.new()
var age := 0.0
var closed := false
var door_tween: Tween
var plaque := Label3D.new()
var bounds: Array = []
var terminal: AABB
var boxes: Array[AABB] = []


func _init() -> void:
	add_child(HULL.instantiate())
	# The last two port-side tiles, flush with the raised floor panels.
	var lab := LAB.instantiate() as Node3D
	lab.position = Vector3(-2, 1.004, 0)
	lab.rotation.y = PI / 2.0
	add_child(lab)
	var signboard := MeshInstance3D.new()
	signboard.position = Vector3(2.65,2.1,2.91)
	signboard.mesh = BoxMesh.new()
	signboard.mesh.size = Vector3(0.085,0.35,0.94)
	var backing := StandardMaterial3D.new()
	backing.albedo_color = Color("14233a")
	signboard.material_override = backing
	add_child(signboard)
	signboard.add_child(plaque)
	plaque.position.x = 0.049
	plaque.rotation.y = PI/2.0
	plaque.font = preload("res://ui/art/manrope.ttf")
	plaque.font_size = 56
	plaque.outline_size = 4
	plaque.modulate = Color("fff4d9")
	add_child(door)
	var frame: Array = Contract.catalog.shapes.pod_door
	var height: float = frame[4]-frame[1]
	var width: float = frame[5]-frame[2]
	door.position = Vector3((frame[0]+frame[3])*0.5,frame[4],(frame[2]+frame[5])*0.5)
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.35,0.93,1.0,0.22)
	glass.roughness = 0.15
	_piece(Vector3(0,-height*0.5,0),Vector3(0.04,height-0.24,width),glass)
	var strip := StandardMaterial3D.new()
	strip.albedo_color = Color("3c6675")
	for y in [-0.06,-height+0.06]:
		_piece(Vector3(0,y,0),Vector3(frame[3]-frame[0],0.12,width),strip)
	add_child(smoke)
	smoke.position = Vector3(3.1,3.35,-1.41)
	var puff := BoxMesh.new()
	var soot := StandardMaterial3D.new()
	soot.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	soot.albedo_color = Color(0.22,0.2,0.23,0.49)
	puff.material = soot
	for i in 8:
		var particle := MeshInstance3D.new()
		particle.mesh = puff
		particle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		smoke.add_child(particle)


func _process(delta: float) -> void:
	if not smoke.visible:
		return
	age += delta if Prefs.values.motion else 0.0
	for i in smoke.get_child_count():
		var particle := smoke.get_child(i) as MeshInstance3D
		var t := fmod(age*0.4+i/8.0,1.0)
		particle.position = Vector3(sin(14*t)*0.084-t*0.44,t*2.35,-t*0.85)
		particle.rotation.y = t*2.6
		particle.scale = Vector3.ONE*(0.17+t*0.59)*minf(1.0,(1.0-t)*5.0)


func _piece(at: Vector3, size: Vector3, material: Material) -> void:
	var part := MeshInstance3D.new()
	door.add_child(part)
	part.position = at
	part.mesh = BoxMesh.new()
	part.mesh.size = size
	part.material_override = material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func setup(data: Dictionary) -> void:
	position = Vector3(data.at[0],data.at[1],data.at[2])
	set_closed(data.closed,false)
	update_status(data)


func set_closed(value: bool, animate := true) -> void:
	closed = value
	bounds = Contract.catalog.shapes.ship.duplicate()
	if closed:
		bounds.append(Contract.catalog.shapes.pod_door)
	bounds.append(Contract.catalog.shapes.terminal)
	boxes.clear()
	for b in bounds:
		boxes.append(AABB(position+Vector3(b[0],b[1],b[2]),Vector3(b[3]-b[0],b[4]-b[1],b[5]-b[2])))
	terminal = boxes.back()
	if door_tween:
		door_tween.kill()
	door.visible = true
	var height := 1.0 if closed else 0.001
	if animate and Prefs.values.motion:
		door_tween = create_tween()
		door_tween.tween_property(door,"scale:y",height,0.35)
		if not closed:
			door_tween.tween_callback(door.hide)
	else:
		door.scale.y = height
		door.visible = closed


func update_status(data: Dictionary) -> void:
	smoke.visible = data.damaged
	if closed!=data.closed:
		set_closed(data.closed)
	if plaque.text!=data.name:
		plaque.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		plaque.text = data.name
		var width := plaque.font.get_string_size(plaque.text,HORIZONTAL_ALIGNMENT_LEFT,-1,plaque.font_size).x
		plaque.pixel_size = minf(0.0038,0.86/maxf(1.0,width))
