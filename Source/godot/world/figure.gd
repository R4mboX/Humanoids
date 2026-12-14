extends Node3D
## The 0.3.29 costume is baked once in next/models.mjs. Parts are in the
## same rest pose and share meshes in the inventory and the multiplayer world.

const OUTFIT = preload("res://world/models/outfit.glb")
var layers := [[],[],[],[]]
var carried := preload("res://world/held.gd").new()
var arms := []
var legs := []
var head: Node3D
var label: Label3D
var worn := -1


func _joint(at: Vector3) -> Node3D:
	var joint := Node3D.new()
	joint.position = at
	add_child(joint)
	return joint


func _fit(model: Node3D, piece: String, joint: Node3D, layer := -1) -> MeshInstance3D:
	var part: MeshInstance3D = model.get_node("Model/"+piece)
	part.owner = null
	part.get_parent().remove_child(part)
	joint.add_child(part)
	if joint!=self:
		part.position -= joint.position
	if layer>=0:
		layers[layer].append(part)
	return part


func setup(nickname: String, named := true) -> void:
	var model := OUTFIT.instantiate()
	var coat := StandardMaterial3D.new()
	coat.albedo_color = Color.from_hsv(absf(float(nickname.hash()%360))/360.0,0.54,0.69)
	coat.roughness = 0.9
	_fit(model,"Cloth",self).material_override = coat
	_fit(model,"Scarf",self)
	_fit(model,"Chest",self,1)
	head = _joint(Vector3(0,1.3,0))
	_fit(model,"Head",head)
	_fit(model,"Helmet",head,0)
	for side: String in ["Left","Right"]:
		var sign_x := -1.0 if side=="Left" else 1.0
		var arm := _joint(Vector3(0.37*sign_x,1.18,0))
		arms.append(arm)
		_fit(model,"Cloth"+side,arm).material_override = coat
		_fit(model,"Cuff"+side,arm)
		_fit(model,"Shoulder"+side,arm,1)
		var leg := _joint(Vector3(0.146*sign_x,0.61,0))
		legs.append(leg)
		_fit(model,"Leg"+side,leg)
		_fit(model,"Shin"+side,leg,2)
		_fit(model,"Boot"+side,leg,3)
	model.free()
	arms[1].add_child(carried)
	carried.position = Vector3(0,-0.56,-0.056)
	carried.rotation.x = -PI/2
	carried.scale = Vector3.ONE*1.1
	carried.equip(0)
	var left := preload("res://world/held.gd").new()
	arms[0].add_child(left)
	left.transform = carried.transform
	left.scale.x *= -1
	left.equip(0)
	dress([])
	if named:
		label = Label3D.new()
		label.text = nickname
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position.y = 2.16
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
