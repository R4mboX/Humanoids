extends RefCounted
## Use the hidden hand viewport while the first chunks arrive. Only shared
## textures and streams persist across worlds, never the temporary nodes.

func run(hands, progress: Callable) -> void:
	progress.call("Lade Gegenstände und Klänge …")
	for id in Contract.items:
		Contract.icon(id)
	for id in Contract.blocks:
		if id:
			Contract.models.mesh(Contract.blocks[id])
	for file in ResourceLoader.list_directory("res://audio"):
		if file.ends_with(".wav"):
			Sound.effect(file.get_basename())
	var view: SubViewport = hands.view
	view.size = Vector2i(64,64)
	hands.wrist.position = Vector3(0,-0.16,-1.0)
	var sample := preload("res://world/drops.gd").new()
	view.add_child(sample)
	var ids: Dictionary = Contract.catalog.ids
	sample.receive([{"id":"sample","stack":{"id":ids.wood},"ready":false,"p":[0.28,0,-1.0]},
			{"id":"block","stack":{"id":ids.grass},"ready":false,"p":[-0.28,0,-1.0]}])
	var icons := Node2D.new()
	view.add_child(icons)
	var i := 0
	for texture: Texture2D in Contract.icons.values():
		var icon := Sprite2D.new()
		icon.texture = texture
		icon.scale = Vector2.ONE*8.0/texture.get_width()
		icon.position = Vector2(4+8*(i%8),4+8*(i>>3))
		icons.add_child(icon)
		i += 1
	var examples := [ids.grass,ids.blackberry,ids.wood,ids.axe]
	for index in examples.size():
		progress.call("Bereite Darstellung vor   ·   %d / %d" % [index+1,examples.size()])
		hands.wrist.equip(examples[index])
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		if not is_instance_valid(view) or not view.is_inside_tree():
			return
	sample.free()
	icons.free()
	hands.wrist.equip(0)
