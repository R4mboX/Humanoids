extends SceneTree
# Gather notices from the exact engine used for the export.

func _initialize() -> void:
	var file := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	if not file:
		quit(1)
		return
	file.store_line("Godot Engine · https://godotengine.org/\n")
	file.store_line(Engine.get_license_text())
	for component in Engine.get_copyright_info():
		file.store_line("\n" + component.name)
		for part in component.parts:
			file.store_line("Files: " + ", ".join(part.files))
			for line in part.copyright:
				file.store_line("Copyright " + line)
			file.store_line("License: " + part.license)
	var licenses := Engine.get_license_info()
	for key in licenses:
		file.store_line("\n" + key + "\n" + licenses[key])
	file.close()
	quit()
