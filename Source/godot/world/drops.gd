extends Node3D
## Render only the latest local set. A client never decides ownership or expiry.
var records := {}
var sprites := {}
var ground: ShaderMaterial


func _model(id: int) -> Node3D:
	if id != 0 and Contract.blocks.has(id):
		var block := MeshInstance3D.new()
		block.mesh = Contract.models.mesh(Contract.blocks[id])
		if id != Contract.catalog.ids.water:
			block.material_override = ground
		block.scale = Vector3.ONE*0.5
		return block
	var sprite := Sprite3D.new()
	sprite.texture = Contract.icon(id)
	sprite.pixel_size = 0.43 / sprite.texture.get_width()
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	return sprite


func receive(list: Array) -> void:
	records.clear()
	for d in list:
		var point := Vector3(d.p[0],d.p[1],d.p[2])
		if not sprites.has(d.id):
			var sprite := _model(int(d.stack.id))
			sprite.position = point
			add_child(sprite)
			sprites[d.id] = sprite
		records[d.id] = {"p":point, "stack":d.stack, "ready":d.ready}
	for id in sprites.keys():
		if not records.has(id):
			sprites[id].queue_free()
			sprites.erase(id)


func _process(delta: float) -> void:
	for id in records:
		var sprite: Node3D = sprites[id]
		sprite.position = sprite.position.lerp(records[id].p, 1.0-exp(-delta*23.0))


func target(eye: Vector3, direction: Vector3, block: Callable) -> String:
	var best := float(Contract.catalog.shapes.player.reach)
	var result := ""
	for id in records:
		var item: Dictionary = records[id]
		var offset: Vector3 = item.p-eye
		var depth := offset.dot(direction)
		if not item.ready or depth <= 0 or depth >= best or offset.length_squared()-depth*depth > 0.0484:
			continue
		var steps := ceili(offset.length()*20)
		var occluded := false
		for i in range(1,steps+1):
			var cell := Vector3i((eye+offset*(float(i)/steps)).floor())
			if block.call(cell) not in [0,Contract.catalog.ids.water]:
				occluded = true
				break
		if not occluded:
			result = id
			best = depth
	return result
