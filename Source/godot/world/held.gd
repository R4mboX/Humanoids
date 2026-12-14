extends Node3D
## Attachment point at the center of the right palm.
var current := -1


func equip(id: int) -> void:
	if current==id:
		return
	current = id
	for previous in get_children():
		remove_child(previous)
		previous.queue_free()
	if not id or not Contract.items.has(id):
		return
	var item: Dictionary = Contract.items[id]
	if item.block:
		var box := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3.ONE*0.32
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(item.color)
		mesh.material = material
		box.mesh = mesh
		box.position = Vector3(0,0.05,-0.17)
		add_child(box)
	else:
		var sprite := Sprite3D.new()
		sprite.texture = Contract.icon(id)
		sprite.double_sided = true
		sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		var large := id in [83,84,86,87,81]
		sprite.pixel_size = (0.72 if large else 0.39)/sprite.texture.get_width()
		sprite.position = Vector3(0,0.15,-0.22) if large else Vector3(0,0.06,-0.13)
		sprite.rotation = Vector3(-0.49,0.64,-0.28)
		add_child(sprite)
