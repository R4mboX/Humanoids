extends Node3D
## Shared block figure in world units. Joints and their fitted equipment move together.

const SKIN := Color("efb789")
const HAIR := Color("553734")
const LEATHER := Color("553d41")
const WOOD := Color("995329")
const RIM := Color("e4a654")
const SCARF := Color("ed6044")
var layers := [[],[],[],[]]
var carried := preload("res://world/held.gd").new()
var arms := []
var legs := []
var head: Node3D
var label: Label3D
var worn := -1
var paints := {}


func _joint(parent: Node3D, at: Vector3) -> Node3D:
	var joint := Node3D.new()
	joint.position = at
	parent.add_child(joint)
	return joint


func _box(parent: Node3D, center: Vector3, size: Vector3, color: Color, layer := -1) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	if not paints.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = 0.86
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 0.105
		paints[color] = mat
	shape.material = paints[color]
	part.mesh = shape
	part.position = center
	parent.add_child(part)
	if layer >= 0:
		layers[layer].append(part)
	return part


func setup(nickname: String, named := true) -> void:
	var coat := Color.from_hsv(absf(float(nickname.hash()%360))/360.0,0.54,0.69)
	_box(self,Vector3(0,0.946,0),Vector3(0.5,0.638,0.31),coat)
	_box(self,Vector3(0,0.71,0),Vector3(0.508,0.105,0.323),LEATHER)
	_box(self,Vector3(0,0.71,-0.17),Vector3(0.119,0.079,0.022),RIM)
	_box(self,Vector3(0,1.255,0),Vector3(0.52,0.11,0.39),SCARF)
	_box(self,Vector3(-0.15,1.126,-0.17),Vector3(0.14,0.24,0.049),SCARF)
	head = _joint(self,Vector3(0,1.305,0))
	_box(head,Vector3(0,0.206,0),Vector3(0.49,0.41,0.45),SKIN)
	_box(head,Vector3(0,0.409,0),Vector3(0.526,0.173,0.49),HAIR)
	_box(head,Vector3(0,0.254,0.19),Vector3(0.52,0.31,0.123),HAIR)
	_box(head,Vector3(-0.142,0.322,-0.229),Vector3(0.135,0.092,0.028),HAIR)
	_box(head,Vector3(0,0.086,-0.229),Vector3(0.082,0.016,0.016),Color("8b4436"))
	_box(head,Vector3(0,0.426,0),Vector3(0.57,0.22,0.55),WOOD,0)
	_box(head,Vector3(0,0.327,-0.008),Vector3(0.597,0.062,0.586),RIM,0)
	_box(head,Vector3(0,0.456,-0.014),Vector3(0.095,0.2,0.547),Color("b97739"),0)
	_box(self,Vector3(0,0.954,0),Vector3(0.55,0.58,0.391),WOOD,1)
	for i in 3:
		_box(self,Vector3(0,0.8+i*0.16,-0.209),Vector3(0.51,0.139,0.042),Color("bc7937").lightened(0.06*i),1)
	_box(self,Vector3(0,0.694,0),Vector3(0.569,0.086,0.42),LEATHER,1)
	_box(self,Vector3(0,0.694,-0.223),Vector3(0.12,0.081,0.026),RIM,1)
	for side in [-1,1]:
		_box(head,Vector3(0.11*side,0.198,-0.226),Vector3(0.083,0.076,0.018),Color("fff3dc"))
		_box(head,Vector3(0.1*side,0.199,-0.236),Vector3(0.042,0.079,0.014),Color("223242"))
		_box(head,Vector3(0.11*side,0.258,-0.23),Vector3(0.088,0.02,0.012),HAIR)
		_box(head,Vector3(0.212*side,0.171,-0.238),Vector3(0.081,0.25,0.017),HAIR)
		_box(head,Vector3(0.259*side,0.235,0.062),Vector3(0.046,0.115,0.174),SKIN)
		_box(head,Vector3(0.264*side,0.24,0),Vector3(0.05,0.22,0.4),WOOD,0)
		_box(self,Vector3(0.2*side,0.959,-0.234),Vector3(0.046,0.465,0.022),LEATHER,1)
		var arm := _joint(self,Vector3(0.365*side,1.19,0))
		arms.append(arm)
		_box(arm,Vector3(0,-0.166,0),Vector3(0.202,0.524,0.27),coat.darkened(0.09))
		_box(arm,Vector3(0,-0.407,0),Vector3(0.214,0.09,0.288),Color("f9d491"))
		if side>0:
			arm.add_child(carried)
			carried.position.y = -0.523
			carried.rotation.x = -PI/2
			carried.scale = Vector3.ONE*1.1
			carried.equip(0)
		else:
			_box(arm,Vector3(0,-0.545,0),Vector3(0.198,0.188,0.217),SKIN)
		_box(arm,Vector3(0,0.007,0),Vector3(0.249,0.224,0.316),WOOD,1)
		_box(arm,Vector3(0,-0.094,0),Vector3(0.263,0.059,0.326),RIM,1)
		var leg := _joint(self,Vector3(0.134*side,0.636,0))
		legs.append(leg)
		_box(leg,Vector3(0,-0.274,0),Vector3(0.24,0.56,0.287),Color("374c64"))
		_box(leg,Vector3(0,-0.556,-0.039),Vector3(0.247,0.16,0.365),LEATHER)
		_box(leg,Vector3(0,-0.179,0),Vector3(0.258,0.365,0.326),WOOD,2)
		_box(leg,Vector3(0,-0.284,-0.171),Vector3(0.21,0.115,0.045),RIM,2)
		_box(leg,Vector3(0,-0.486,-0.041),Vector3(0.26,0.286,0.405),WOOD,3)
		_box(leg,Vector3(0,-0.395,0),Vector3(0.266,0.062,0.358),RIM,3)
		_box(leg,Vector3(0,-0.612,-0.046),Vector3(0.26,0.051,0.418),LEATHER,3)
	dress([])
	if named:
		label = Label3D.new()
		label.text = nickname
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position.y = 2.08
		label.pixel_size = 0.005
		label.outline_modulate = Color("101127")
		label.outline_size = 10
		add_child(label)


func dress(gear: Array) -> void:
	var mask := 0
	for i in mini(gear.size(),layers.size()):
		if gear[i] != null:
			mask |= 1<<i
	if worn == mask:
		return
	worn = mask
	for i in layers.size():
		for part in layers[i]:
			part.visible = (mask & (1<<i)) != 0
