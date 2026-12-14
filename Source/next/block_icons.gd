extends SceneTree
## Render catalog art with Godot's compatibility renderer, outside the game.

func _init() -> void:
	call_deferred("_render")


func _render() -> void:
	var contract := root.get_node("Contract")
	var view := SubViewport.new()
	view.size = Vector2i(512,512)
	view.transparent_bg = true
	view.world_3d = World3D.new()
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(view)
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.51
	view.world_3d.environment = env
	var camera := Camera3D.new()
	view.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 1.82
	camera.look_at_from_position(Vector3(3,2.4,3),Vector3.ZERO)
	var sun := DirectionalLight3D.new()
	view.add_child(sun)
	sun.look_at_from_position(Vector3(-0.15,1.0,0.92),Vector3.ZERO)
	sun.light_energy = 0.76
	var block := MeshInstance3D.new()
	view.add_child(block)
	for id in contract.blocks:
		if id == 0:
			continue # Air has only a wire outline.
		var item: Dictionary = contract.blocks[id]
		block.mesh = contract.models.mesh(item)
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var icon := view.get_texture().get_image()
		icon.resize(128,128,Image.INTERPOLATE_TRILINEAR)
		icon.fix_alpha_edges()
		var path: String = "res://ui/items/"+item.icon
		if not path.ends_with(".png") or icon.is_invisible() or icon.save_png(path)!=OK:
			push_error("Blockbild fehlt für "+path)
			quit(1)
			return
		print("Blockbild ",path)
	view.free()
	quit()
