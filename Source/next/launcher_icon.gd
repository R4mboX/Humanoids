extends SceneTree
## Run from the repository root with Godot --headless --script Source/next/launcher_icon.gd.
func _init() -> void:
	var svg := FileAccess.get_file_as_string("Source/launcher/launcher.svg")
	var sizes := [16,24,32,48,64,128,256]
	var data := PackedByteArray()
	var file := FileAccess.open("Source/launcher/launcher.ico",FileAccess.WRITE)
	file.store_16(0)
	file.store_16(1)
	file.store_16(sizes.size())
	for side: int in sizes:
		var image := Image.new()
		if image.load_svg_from_string(svg,side/64.0)!=OK:
			quit(1)
			return
		image.resize(side,side,Image.INTERPOLATE_LANCZOS)
		var png := image.save_png_to_buffer()
		file.store_8(side%256)
		file.store_8(side%256)
		file.store_16(0)
		file.store_16(1)
		file.store_16(32)
		file.store_32(png.size())
		file.store_32(6+16*sizes.size()+data.size())
		data.append_array(png)
	file.store_buffer(data)
	file.close()
	quit()
