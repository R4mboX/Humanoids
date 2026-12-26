extends RefCounted
## Prepare the client before opening the game socket.

func _web(hands, bag, progress: Callable) -> void:
	# WebGL and input share the browser thread. Draw only the initial
	# hand and character here. Other items use the normal equip cache.
	var view: SubViewport = hands.view
	view.size = Vector2i(64,64)
	hands.wrist.position = Vector3(0,-0.16,-1.0)
	var steps := ["warmup.sky","warmup.pictures","warmup.sounds","warmup.hands","warmup.avatar"]
	for step in steps:
		progress.call(tr("warmup.loading").format({"stage":tr(step)}))
		match step:
			"warmup.pictures":
				for id in Contract.items:
					Contract.icon(id)
			"warmup.sounds":
				_sounds()
			"warmup.hands":
				hands.wrist.equip(0)
				view.render_target_update_mode = SubViewport.UPDATE_ONCE
			"warmup.avatar":
				bag.wardrobe.refresh(bag)
		await RenderingServer.frame_post_draw
		if not is_instance_valid(bag) or not bag.is_inside_tree():
			return


func _sounds() -> void:
	for file in ResourceLoader.list_directory("res://audio"):
		if file.ends_with(".wav"):
			Sound.effect(file.get_basename())


func run(hands, bag, rain, progress: Callable) -> void:
	if OS.has_feature("web"):
		await _web(hands,bag,progress)
		return
	progress.call(tr("warmup.preparing"))
	for id in Contract.items:
		Contract.icon(id)
	_sounds()

	var view: SubViewport = hands.view
	view.size = Vector2i(128,128)
	hands.wrist.position = Vector3(0,-0.16,-1.0)
	bag.wardrobe.refresh(bag)
	hands.wrist.prepare_all()
	bag.wardrobe.figure.carried.prepare_all()
	var samples := Node3D.new()
	view.add_child(samples)
	_world_samples(samples,rain)
	hands.droplets[0].position = Vector3(0,0,-0.5)
	hands.droplets[0].show()
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	if not is_instance_valid(bag) or not bag.is_inside_tree():
		return
	hands.droplets[0].hide()
	samples.free()
	hands.wrist.finish_preparation()
	bag.wardrobe.figure.carried.finish_preparation()

	# Render the menus into an unattached texture. Never toggle the player's
	# inventory or replace its slots while the first server updates arrive.
	var stage := SubViewport.new()
	stage.size = Vector2i(1080,660)
	stage.disable_3d = true
	stage.gui_disable_input = true
	bag.add_child(stage)
	var sample := preload("res://ui/inventory.gd").new()
	stage.add_child(sample)
	sample.process_mode = Node.PROCESS_MODE_DISABLED
	sample.opened = true
	sample.wardrobe = bag.wardrobe
	sample.slots.resize(int(Contract.catalog.inventory.slots))
	for i in 4:
		sample.gear.append({"id":Contract.catalog.armor[i].id,"n":1})
	var slot := 0
	for id in Contract.items:
		if id and slot < sample.slots.size():
			sample.slots[slot] = {"id":id,"n":1}
			slot += 1
	var ids: Dictionary = Contract.catalog.ids
	var labels := [tr("warmup.bag"),tr("warmup.equipment"),tr("warmup.craft"),tr("warmup.map")]
	var examples := [ids.wood,ids.axe,ids.grass,0]
	for step in labels.size():
		progress.call(tr("warmup.step").format({"stage":labels[step],"index":int(step+2)}))
		hands.wrist.equip(examples[step])
		sample.slots[0] = {"id":examples[step],"n":1} if examples[step] else null
		sample.skills = step==1
		sample.crafting = step==2
		sample.wardrobe.refresh(sample)
		sample.queue_redraw()
		if step==3:
			sample.hide()
			var atlas := preload("res://ui/atlas.gd").new()
			atlas.game = {"markers":{},"player_id":"","profile":{}}
			atlas.process_mode = Node.PROCESS_MODE_DISABLED
			stage.add_child(atlas)
			atlas.show()
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
		stage.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		if not is_instance_valid(bag) or not bag.is_inside_tree():
			return
	bag.wardrobe.refresh(bag)
	stage.free()


func _world_samples(root: Node3D, rain) -> void:
	var drizzle := MultiMeshInstance3D.new()
	drizzle.multimesh = MultiMesh.new()
	drizzle.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	drizzle.multimesh.use_custom_data = true
	drizzle.multimesh.mesh = rain.particles.mesh
	drizzle.multimesh.instance_count = 1
	drizzle.multimesh.set_instance_transform(0,Transform3D(Basis.IDENTITY,Vector3(0,0,-1)))
	root.add_child(drizzle)
	var drops := preload("res://world/drops.gd").new()
	root.add_child(drops)
	var list := []
	for id in Contract.items:
		if id:
			list.append({"id":str(id),"stack":{"id":id},"ready":false,"p":[0.25,0,-1.3]})
	drops.receive(list)
	var aim := preload("res://world/target.gd").new()
	root.add_child(aim)
	aim.chips.set_instance_transform(0,Transform3D(Basis.IDENTITY*0.05,Vector3(0,0,-0.65)))
	aim.chips.visible_instance_count = 1
	aim.ghost.position = Vector3(0,0,-1.8)
	aim.ghost.show()
	aim.lines.surface_begin(Mesh.PRIMITIVE_LINES,aim.paint)
	aim._cube(Vector3(-0.5,-0.5,-2),Color.WHITE)
	aim.lines.surface_end()
