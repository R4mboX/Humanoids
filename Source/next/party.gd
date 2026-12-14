extends "res://world/game.gd"
## Included exclusively by export.py --party. No accounts or certificates in the PCK.

const ENDPOINT := "wss://127.0.0.1:18444/play"
var folder := ""
var exercise := false
var phase := 0
var deadline := 0
var seen_departure := false
var movement_seq := 0


func _ready() -> void:
	super()
	if OS.has_feature("web"):
		exercise = JavaScriptBridge.get_interface("location").search == "?exercise"
	else:
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--folder="):
				folder = arg.trim_prefix("--folder=")
			elif arg == "--exercise":
				exercise = true
	_connect_local()


func _connect_local() -> void:
	if OS.has_feature("web"):
		begin(ENDPOINT)
		return
	var certificate := X509Certificate.new()
	var path := folder.path_join(OS.get_name().to_lower() + ".key")
	if folder.is_empty() or not FileAccess.file_exists(path) or certificate.load(folder.path_join("root.crt")) != OK:
		notice("Bitte den lokalen Testordner mit Zertifikat und Testkonto angeben.")
		push_error("Testordner fehlt")
		return
	begin(ENDPOINT, FileAccess.get_file_as_string(path).strip_edges(), certificate)


func _unhandled_input(event: InputEvent) -> void:
	super(event)
	if event.is_action_pressed("ui_accept") and connection and connection.stopped:
		_connect_local()


func _process(delta: float) -> void:
	super(delta)
	if not exercise:
		return
	if phase == 3 and Time.get_ticks_msec() >= deadline:
		phase = 4
		_connect_local()
	if not playing:
		return
	if phase >= 2 and players.size() == 2:
		seen_departure = true
	if phase == 0 and players.size() == 3:
		print("HUMANOIDS_TOGETHER ", player_id, " ", players.size(), " ", eyes.position)
		var sample := {"x":0, "z":-1, "yaw":0.0, "pitch":0.0, "jump":false, "run":false,
				"slow":false, "active":true, "slot":0}
		var now := Time.get_ticks_usec() / 1000.0
		_motion(sample, now - 100)
		_motion(sample.merged({"z":0}, true), now)
		movement_seq = seq
		phase = 1
	elif phase == 1 and acknowledged >= movement_seq and eyes.position.z < 46.4:
		print("HUMANOIDS_MOVED ", player_id, " ", eyes.position)
		eyes.look_at(Vector3(eyes.position.x, 46, 43.5))
		interact(true)
		phase = 2
	elif phase == 2 and _wall():
		print("HUMANOIDS_WALL ", player_id, " ", revisions[Vector2i(2, 2)])
		if player_id == "linux":
			phase = 3
			deadline = Time.get_ticks_msec() + 3500
			connection.close()
		else:
			phase = 4
	elif phase == 4:
		if (seen_departure or player_id == "linux") and players.size() == 3 and _wall():
			phase = 5
			print("HUMANOIDS_REJOIN ", player_id, " ", players.size(), " ", revisions[Vector2i(2, 2)], " ", eyes.position)
			if not OS.has_feature("web") and DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(folder.path_join(player_id + ".png"))


func _wall() -> bool:
	if terrain.busy() or not pending.is_empty():
		return false
	for x in range(34, 37):
		if block(Vector3i(x, 46, 43)) != Contract.catalog.ids.clay or block(Vector3i(x, 45, 43)) != Contract.catalog.ids.soil:
			return false
	return true


func _controls(now: float) -> void:
	if not exercise:
		super(now)
