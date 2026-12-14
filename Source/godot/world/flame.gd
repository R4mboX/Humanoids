extends Node3D
## A small, shared low-poly flame with a hot core, tapered tongues and rising sparks.
var lamp := OmniLight3D.new()
var tongues: Array[MeshInstance3D] = []
var sparks: Array[MeshInstance3D] = []
var elapsed := 0.0
var energy := 2.4
var radius := 6.0
var show_light := true


func _piece(mesh: Mesh, tint: Color) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = tint
	piece.mesh = mesh
	piece.material_override = material
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(piece)
	return piece


func _ready() -> void:
	lamp.light_color = Color("ffac56")
	lamp.position.y = 0.46
	lamp.omni_range = radius
	lamp.visible = show_light
	add_child(lamp)
	var cone := CylinderMesh.new()
	cone.radial_segments = 5
	cone.rings = 0
	cone.top_radius = 0.035
	cone.bottom_radius = 0.5
	cone.height = 1.0
	for i in 12:
		var tint := Color("ff6323") if i<4 else Color("ffae28") if i<8 else Color("fff397")
		tongues.append(_piece(cone,tint))
	var cube := BoxMesh.new()
	for i in 8:
		sparks.append(_piece(cube,Color("ffcc63")))
	for i in 15:
		var ember := _piece(cube,Color("ff5f14") if i%2 else Color("dc3812"))
		ember.position = Vector3(sin(i*2.4),0,cos(i*2.4))*(0.075+0.011*i)
		ember.scale = Vector3(0.095,0.038,0.075)
		ember.rotation.y = i
	_process(0.0)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	elapsed += delta
	var t := elapsed if Prefs.values.motion else 0.0
	var pulse := sin(13*t)+0.4*sin(27*t)
	lamp.light_energy = energy*(1.0+0.056*pulse)
	for i in tongues.size():
		var a := i*2.4
		var distance := 0.16 if i%4 else 0.045
		var h := (0.32+0.15*sin(i*1.52)+0.22*(1.0-distance*5.0))*(1.0+0.18*sin(9*t+i)+0.08*pulse)
		if i>=8:
			h *= 0.59
		var width := 0.21 if i<8 else 0.16
		var part := tongues[i]
		part.position = Vector3(sin(a)*distance,h*0.5,cos(a)*distance)
		part.rotation = Vector3(0.17*cos(a+t*7),a,0.24*sin(5*t+i))
		part.scale = Vector3(width,h,width)
	for i in sparks.size():
		var u := fmod(t*(0.8+i*0.06)+0.27*i,1.0)
		var piece := sparks[i]
		piece.visible = Prefs.values.motion
		piece.position = Vector3(0.19*sin(i+u*4)+u*u*0.15,0.24+u*0.88,0.19*cos(i*4+u*3))
		piece.scale = Vector3(0.018,0.042,0.018)*(1.0-u)
