extends Node3D
## Shared palm origin and local grip axes for both cameras and the wardrobe.
const FINGERS = preload("res://world/models/fingers.glb")
const ROD_ARM := 1.12
const ROD_TIP := Vector3(0.83586,1.62983,0.00963)
const RIG := ["Schnur","Schwimmer","Haken"]
const Grove = preload("res://world/grove.gd")
const MODELS := {
	130:preload("res://world/models/130.glb"),
	129:preload("res://world/models/129.glb"),
	128:preload("res://world/models/128.glb"),
	123:preload("res://world/models/123.glb"),
	122:preload("res://world/models/122.glb"),
	121:preload("res://world/models/121.glb"),
	120:preload("res://world/models/120.glb"),
	117:preload("res://world/models/117.glb"),
	116:preload("res://world/models/116.glb"),
	113:preload("res://world/models/113.glb"),
	112:preload("res://world/models/112.glb"),
	111:preload("res://world/models/111.glb"),
	110:preload("res://world/models/110.glb"),
	109:preload("res://world/models/109.glb"),
	106:preload("res://world/models/106.glb"),
	107:preload("res://world/models/107.glb"),
	105:preload("res://world/models/105.glb"),
	99:preload("res://world/models/99.glb"),
	100:preload("res://world/models/99.glb"),
	83:preload("res://world/models/83.glb"),
	84:preload("res://world/models/84.glb"),
	85:preload("res://world/models/85.glb"),
	86:preload("res://world/models/86.glb"),
	87:preload("res://world/models/87.glb"),
	92:preload("res://world/models/92.glb"),
	93:preload("res://world/models/93.glb")
}
var current := -1
var keep_all := false
var fingers: Node3D
var prop: Node3D
var props: Dictionary[int, Node3D] = {}


func equip(id: int) -> void:
	if current==id:
		return
	current = id
	if not fingers:
		fingers = FINGERS.instantiate()
		add_child(fingers)
	var hold: Dictionary = Contract.grips.get(str(id),{})
	fingers.rotation = Vector3.ZERO
	fingers.scale = Vector3.ONE
	if Contract.tool_base(id)==Contract.catalog.ids.pick:
		fingers.scale = Vector3.ONE*0.94
	elif hold.get("crossbar",false):
		fingers.scale = Vector3(0.9,0.78,0.9)
	elif hold.is_empty() and id!=101:
		fingers.rotation = Vector3(0.1,-0.06,0.08) if id else Vector3(-0.15,0.12,0.18)
	if prop:
		prop.hide()
	prop = null
	if not id:
		return
	# Only remote players need a bounded cache. Both local views keep every
	# prepared model for as long as their session exists.
	if props.has(id):
		prop = props[id]
		props.erase(id)
		prop.show()
	else:
		if not keep_all and props.size() >= Contract.catalog.inventory.hotbar:
			var oldest: int = props.keys()[0]
			props[oldest].queue_free()
			props.erase(oldest)
		_make_prop(id,hold)
	props[id] = prop


func prepare_all() -> void:
	keep_all = true
	for id in Contract.items:
		if id:
			equip(id)
	# Exercise every material in a single hidden draw.
	for model in props.values():
		model.show()
	fingers.show()


func finish_preparation() -> void:
	for model in props.values():
		model.hide()
	equip(0)


func _make_prop(id: int, hold: Dictionary) -> void:
	if id==101:
		prop = preload("res://world/torch.gd").new()
		add_child(prop)
		return
	if MODELS.has(id):
		prop = MODELS[id].instantiate()
		add_child(prop)
		if not hold.is_empty():
			var ratio: float = hold.view.scale
			prop.rotation = Vector3(0,hold.turn,PI/2 if hold.get("crossbar",false) else 0)
			prop.position = prop.basis*Vector3(0,-hold.grip*ratio,0)
			prop.scale = Vector3.ONE*ratio
			if id==Contract.catalog.ids.rod:
				# Undo the display tilt of the shaft. The line hangs from the tip.
				prop.rotation.z = 0.279
				var rest: Array = hold.view.rest
				var wrist := Basis.from_euler(Vector3(rest[3],rest[4],rest[5]))
				if get_parent() is Node3D:
					wrist = Basis(Vector3.RIGHT,ROD_ARM-PI/2)
				var hanging := (wrist*prop.basis.orthonormalized()).inverse()*Basis(Vector3.UP,-0.45)
				for part in RIG:
					prop.find_child(part,true,false).transform = Transform3D(hanging,ROD_TIP-hanging*ROD_TIP)
		elif Contract.items[id].get("raw_fish",false):
			prop.position = Vector3(-0.09,0.12,0)
			prop.rotation = Vector3(-0.36,-0.36,0.31)
			prop.scale = Vector3.ONE*(0.68 if id==106 else 1.0)
		elif id in [99,100,113,116,117,130]:
			prop.scale = Vector3.ONE*0.34
			prop.position.y = 0.09
			prop.rotation.y = -0.46
		elif Grove.TABLES.has(id):
			prop.scale = Vector3.ONE*0.17
			prop.position.y = 0.085
			prop.rotation.y = -0.72
		else:
			prop.position = Vector3(-0.018,0.14,-0.024)
		return
	prop = Node3D.new()
	add_child(prop)
	prop.rotation.y = -0.65
	if Contract.blocks.has(id):
		var block := MeshInstance3D.new()
		block.mesh = Contract.models.mesh(Contract.blocks[id])
		block.position.y = 0.194
		block.scale = Vector3.ONE*0.245
		prop.add_child(block)
		return
	var color := Color(Contract.items[id].color)
	match id:
		80,81:
			var log_size := 0.22 if id==81 else 0.085
			for i in (1 if id==81 else 3):
				var mid := Vector3((i-1)*0.089 if id==80 else 0,0.08+log_size*0.5,0)
				_box(mid,Vector3(log_size,log_size,0.36),color)
				_box(mid+Vector3.BACK*0.18,Vector3(log_size*0.81,log_size*0.81,0.006),Color("efb16b"))
		82,94,95,97,103,132:
			for i in range(-1,2):
				_box(Vector3(0.058*i,0.095,0.018*i),Vector3(0.053,0.046,0.073),Color("bc7c3f"))
			_box(Vector3(0,0.155,0),Vector3(0.023,0.097,0.023),Color("769948"))
			for i in [-1,1]:
				_box(Vector3(0.042*i,0.184,0),Vector3(0.084,0.031,0.07),Color("94b54e")).rotation.z = i*0.47
		88,89,90,91,98,102,104,108,131,133:
			var sprite := Sprite3D.new()
			sprite.texture = Contract.icon(id)
			sprite.pixel_size = 0.29/sprite.texture.get_width()
			sprite.position.y = 0.212
			sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
			prop.add_child(sprite)
		_:
			_box(Vector3(0,0.194,0),Vector3.ONE*0.245,color)


func _box(center: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var box := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material = material
	box.mesh = mesh
	box.position = center
	prop.add_child(box)
	return box


static func pull_lift(t: float) -> float:
	return smoothstep(0,0.28,t)*(1.0-smoothstep(0.58,1.0,t))


func extend_line(extended: bool) -> bool:
	if current!=Contract.catalog.ids.rod:
		return false
	var loose := prop.find_child("Schnur",true,false) as Node3D
	if loose.visible!=extended:
		return false
	for part in RIG:
		prop.find_child(part,true,false).visible = not extended
	return true
