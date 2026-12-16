extends Node3D
## Render only the latest local set. A client never decides ownership or expiry.
var records := {}
var sprites := {}
var flights := {}
var ground: ShaderMaterial


func _model(id: int) -> Node3D:
	if id != 0 and Contract.blocks.has(id):
		var block := MeshInstance3D.new()
		block.mesh = Contract.models.mesh(Contract.blocks[id])
		if id not in [Contract.catalog.ids.water,Contract.catalog.ids.glass]:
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
		if flights.has(d.id):
			continue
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


func pick(id: String, collector: Node3D, local: bool) -> void:
	if not sprites.has(id):
		return
	var model: Node3D = sprites[id]
	sprites.erase(id)
	records.erase(id)
	if not Prefs.values.motion or not is_instance_valid(collector):
		model.queue_free()
		return
	model.show()
	flights[id] = {"model":model,"start":model.position,"scale":model.scale,
		"collector":collector,"local":local,"time":0.0}


func _process(delta: float) -> void:
	for id in flights.keys():
		var f: Dictionary = flights[id]
		f.time += delta
		var t := clampf(f.time/0.28,0,1)
		if t>=1 or not is_instance_valid(f.collector) or not Prefs.values.motion:
			f.model.queue_free()
			flights.erase(id)
			continue
		var target_pos: Vector3 = f.collector.global_position
		target_pos.y += -0.78 if f.local else 0.92
		var to := to_local(target_pos)
		f.model.position = f.start.lerp(to,t*t)+Vector3.UP*(0.25*sin(t*PI))
		f.model.scale = f.scale*(1.0-smoothstep(0.52,1.0,t))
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
		if not sprites[id].visible or not item.ready or depth <= 0 or depth >= best or offset.length_squared()-depth*depth > 0.0484:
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
