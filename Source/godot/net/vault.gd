extends Node
## Only the revocable session goes to the system vault. Never write a fallback file.

var program := ""
var scope := "live"
var available := false
var stored := false


func setup(origin: String, local: bool) -> void:
	stored = false
	program = ""
	scope = origin.sha256_text()
	if origin=="https://humanoids.r4server.eu" and not local:
		scope = "live"
	elif local and origin=="https://127.0.0.1:18444":
		scope = "local"
	if OS.get_name() == "Windows":
		program = OS.get_executable_path().get_base_dir().path_join("HumanoidsVault.exe")
	elif OS.get_name() == "Linux" and OS.has_environment("DBUS_SESSION_BUS_ADDRESS"):
		program = "/usr/bin/secret-tool"
	available = not program.is_empty() and FileAccess.file_exists(program)


func _run(op: String, key := "") -> String:
	if not available:
		return ""
	var args := PackedStringArray([op])
	if OS.get_name() == "Linux":
		if op == "store":
			args.append("--label=Humanoids")
		args.append_array(["application", "humanoids", "server", scope])
	else:
		args.append(scope)
	var child := OS.execute_with_pipe(program, args)
	if child.is_empty():
		available = false
		return ""
	var pipe: FileAccess = child.stdio
	if op == "store":
		pipe.store_buffer(key.to_ascii_buffer())
		pipe.close()
	var deadline := Time.get_ticks_msec() + 12000
	while OS.is_process_running(child.pid):
		if Time.get_ticks_msec() >= deadline:
			OS.kill(child.pid)
			available = false
			return ""
		await get_tree().process_frame
	if op == "lookup":
		# A missing entry is normal on first launch.
		var data := pipe.get_buffer(64).get_string_from_ascii()
		if data.length() == 64 and data.is_valid_hex_number(false):
			return data
	return ""


func restore() -> String:
	var key := await _run("lookup")
	stored = not key.is_empty()
	return key


func save(key: String) -> void:
	if not available or key.is_empty():
		return
	await _run("store", key)
	stored = (await restore()) == key
	if not stored:
		available = false


func forget() -> void:
	if stored:
		await _run("clear")
		stored = false
