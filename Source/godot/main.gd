extends Node

const Account = preload("res://net/account.gd")
const Title = preload("res://ui/title.gd")
const Game = preload("res://world/game.gd")
const Scene = preload("res://online.tscn")
@onready var account: Account = $Account
@onready var menu: Title = $Title
var game: Game
var options := preload("res://ui/options.gd").new()
var page := ""
var username := ""
const LOGIN_AUDIO := "user://login-audio.cfg"
const LOCAL := "user://menu.json"
var servers := Account.Servers.new()
var local_settings := {}
var visiting := false
var account_busy := false
var last_volume := 0.6
var progress: Label


func _ready() -> void:
	Prefs.restore_window()
	$Chime.stream = _make_chime()
	Lang.changed.connect(_language_changed)
	options.account = account
	options.saved.connect(_saved)
	add_child(options)
	Prefs.changed.connect(_sound)
	menu.sound_changed.connect(_toggle_sound)
	# Only the first rendered title frame confirms a local installation.
	# Waiting for HTTPS here would turn a service outage into a rollback.
	if not OS.has_feature("web") and not OS.has_feature("editor"):
		await RenderingServer.frame_post_draw
		_confirm_start()
	servers.restore(account.origin)
	_restore_audio()
	if FileAccess.file_exists(LOCAL):
		var data = JSON.parse_string(FileAccess.get_file_as_string(LOCAL))
		if data is Dictionary:
			Prefs.install(data)
	local_settings = Prefs.values.duplicate(true)
	_home()
	if account.web and JavaScriptBridge.get_interface("window").humanoidsJoin==true:
		visiting = true
		servers.choose(account.origin)
		_start()


func _language_changed() -> void:
	if page=="home" and not menu.busy:
		menu.server(tr("main.choose"))
		menu.begin_form(tr("main.server"))
		_server_buttons()


func _confirm_start() -> void:
	var folder := OS.get_executable_path().get_base_dir()
	var versions := folder.get_base_dir()
	if versions.get_file()!="versions" or folder.get_file()!=Contract.version:
		return
	var state := versions.get_base_dir().path_join("state")
	if not FileAccess.file_exists(state.path_join("launcher.txt")):
		return
	var file := FileAccess.open(state.path_join("ready-" + Contract.version),FileAccess.WRITE)
	if file:
		file.store_string(Contract.version)
		file.close()


func _notification(what: int) -> void:
	if what==NOTIFICATION_WM_CLOSE_REQUEST:
		Prefs.save_window()


func _sound() -> void:
	menu.set_sound(Prefs.values.volume>0)


# Before authentication only the last local mix is available. The first
# byte remains compatible with the previous on/off preference.
func _remember_audio() -> void:
	if Prefs.values.volume > 0:
		last_volume = Prefs.values.volume
	var file := FileAccess.open(LOGIN_AUDIO, FileAccess.WRITE)
	if file:
		file.store_8(int(Prefs.values.volume > 0))
		file.store_double(last_volume)
		file.store_double(Prefs.values.music)


func _restore_audio() -> void:
	var file := FileAccess.open(LOGIN_AUDIO, FileAccess.READ)
	var enabled := not file or file.get_length() == 0 or file.get_8() != 0
	var settings := {}
	if file and file.get_length() >= 17:
		last_volume = file.get_double()
		settings.music = file.get_double()
	settings.volume = last_volume if enabled else 0.0
	Prefs.install(settings)


func _saved() -> void:
	if page=="play":
		return
	local_settings = Prefs.values.duplicate(true)
	var file := FileAccess.open(LOCAL,FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(local_settings))
	_remember_audio()


func _toggle_sound(on: bool) -> void:
	if menu.busy or Prefs.modal:
		_sound()
		return
	if Prefs.values.volume > 0:
		last_volume = Prefs.values.volume
	Prefs.values.volume = last_volume if on else 0.0
	Prefs.apply()
	_saved()
	if on:
		$Chime.bus = "effects"
		$Chime.play()


func _home(message := "") -> void:
	page = "home"
	username = ""
	Prefs.install(local_settings)
	menu.show()
	menu.server(tr("main.choose"))
	menu.begin_form(tr("main.server"))
	_server_buttons(message)


func _server_buttons(message := "") -> void:
	menu.server_list(servers)
	menu.action(tr("main.play"),_start,true)
	menu.action(tr("main.add"),_add_server)
	menu.action(tr("main.settings"),options.open.bind(0))
	menu.action(tr("main.quit"),_quit_game)
	menu.finish(message)


func _add_server() -> void:
	page = "add"
	menu.begin_form(tr("main.add"))
	menu.field("host",tr("main.host"),false)
	menu.fields.host.max_length = 260
	menu.note(tr("main.https"))
	menu.back = _home
	menu.action(tr("main.create"),_add_address,true)
	menu.action(tr("main.back"),menu.back)
	menu.finish()


func _add_address() -> void:
	var url := Account.Servers.address(menu.fields.host.text)
	if url.is_empty():
		menu.failure(tr("main.invalid"))
		return
	var exists := servers.entries.has(url)
	servers.choose(url)
	_home(tr("main.duplicate") if exists else "")


func _start() -> void:
	if menu.busy:
		return
	var url := servers.selected
	if account.web and url!=account.origin:
		# Each web server handles its own origin, cookies and WebSocket.
		JavaScriptBridge.get_interface("location").assign(url+"/?spielen#beitreten")
		return
	menu.lock(true)
	menu.server(tr("main.connect"))
	await account.select_server(url)
	menu.lock(false)
	_request("status")


func _form(where: String, message := "") -> void:
	if menu.fields.has("name"):
		username = menu.fields.name.text
	page = where
	menu.begin_form({"login":tr("main.login"), "register":tr("main.register"),"reset":tr("main.reset")}[where])
	menu.note(account.origin.trim_prefix("https://"),menu.SUN)
	if where == "reset":
		menu.note(tr("main.pin_help"))
	menu.field("name", tr("main.name"), false, username)
	if where == "reset":
		menu.field("code", tr("main.pin"))
	menu.field("password", tr("main.password") if where == "login" else tr("main.new_password"))
	if where != "login":
		menu.field("confirm", tr("main.repeat"))
	if not account.web:
		_remember()
	menu.action({"login":tr("main.login"), "register":tr("main.register"), "reset":tr("main.set_password")}[where], _submit, true)
	if where == "login":
		var row := menu.pair()
		menu.action(tr("main.new_account"), _form.bind("register"), false, row)
		menu.action(tr("main.forgot"), _form.bind("reset"), false, row)
		menu.back = _return_to_list
	else:
		menu.back = _form.bind("login")
	menu.action(tr("main.back"), menu.back)
	menu.finish(message)


func _remember() -> void:
	if not account.vault.available:
		menu.note(tr("main.session"))
		return
	var check := CheckBox.new()
	check.text = tr("main.remember")
	check.button_pressed = account.remember
	check.add_theme_font_override("font", menu.bold)
	check.toggled.connect(func(on: bool): account.remember = on)
	menu.form.add_child(check)
	menu.buttons.append(check)


func _submit() -> void:
	var data := {}
	for key in menu.fields:
		var field: LineEdit = menu.fields[key]
		if field.text.is_empty():
			menu.failure(tr("main.missing"))
			field.grab_focus()
			return
		data[key] = field.text
	if data.has("confirm"):
		if data.confirm != data.password:
			menu.fields.confirm.clear()
			menu.failure(tr("main.mismatch"))
			return
		data.erase("confirm")
	_request(page, data)


func _request(op: String, data := {}) -> void:
	if menu.busy:
		return
	menu.lock(true)
	var answer := await account.call_api(op, data)
	menu.lock(false)
	if answer.has("error"):
		var message: String = answer.error
		if answer.get("wait", 0) > 0:
			message = tr("main.wait").format({"message":message,"minutes":ceili(answer.wait / 60000.0)})
		if answer.get("http") == 409:
			_problem("version", message)
		elif answer.get("maintenance", false):
			_problem("maintenance", message)
		elif answer.get("http") == 401:
			_form("login", message)
		elif op=="status" or answer.has("offline"):
			_problem("offline", message)
		else:
			menu.failure(message)
		return
	menu.server(tr("main.online"), Color("91efa1"))
	if account.profile.is_empty():
		_form("login")
	elif not account.profile.world:
		_problem("no_world",tr("main.no_world"))
	else:
		Prefs.install(account.profile.get("settings"))
		_join()


func _return_to_list() -> void:
	if visiting:
		visiting = false
		var history = JavaScriptBridge.get_interface("history")
		if history.length>1:
			history.back()
	_home()


func _quit_game() -> void:
	_disconnect_game()
	if account.web:
		JavaScriptBridge.get_interface("location").assign("/")
		return
	Prefs.save_window()
	# Let the audio mixer release the title stream before the desktop process exits.
	Sound.set_process(false)
	Sound.title.stop()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit()


func _problem(code: String, text: String) -> void:
	page = "problem"
	Prefs.install(local_settings)
	menu.show()
	menu.server({"maintenance":tr("main.maintenance"), "offline":tr("main.offline")}.get(code, tr("main.disconnected")), Color("ffac8c"))
	menu.begin_form({"maintenance":tr("main.maintenance_title"), "offline":tr("main.unreachable"),
			"version":tr("main.update"), "replaced":tr("main.replaced"), "login":tr("main.sign_in")}.get(code, tr("main.lost")))
	menu.note(text)
	if code == "version":
		if account.web:
			menu.action(tr("main.reload"), func(): JavaScriptBridge.get_interface("location").reload(), true)
		else:
			menu.note(tr("main.update_hint"))
			menu.action(tr("main.launcher"), _launcher, true)
	else:
		menu.action(tr("main.retry"),_start,true)
	menu.back = _return_to_list
	menu.action(tr("main.list"),menu.back)
	menu.finish()


func _launcher() -> void:
	var folder := OS.get_executable_path().get_base_dir()
	var root := folder.get_base_dir().get_base_dir()
	var marker := root.path_join("state/launcher.txt")
	if folder.get_base_dir().get_file()=="versions" and FileAccess.file_exists(marker):
		var exe := "Humanoids-Launcher.exe" if OS.has_feature("windows") else "Humanoids-Launcher"
		var path := root.get_base_dir().path_join(exe)
		if root.get_file()=="Game" and FileAccess.file_exists(path) and OS.create_process(path,[])>0:
			get_tree().quit()
			return
	OS.shell_open("https://github.com/R4mboX/Humanoids/releases/latest")


func _join() -> void:
	page = "joining"
	menu.begin_form(account.profile.world_name)
	if account.profile.get("motd","") is String and not account.profile.get("motd","").is_empty():
		var motd := menu.note(account.profile.motd)
		motd.max_lines_visible = 4
	progress = menu.note(tr("main.prepare"))
	menu.back = _leave
	menu.action(tr("main.cancel"), _leave)
	menu.finish()
	if menu.sound:
		$Chime.bus = "effects"
		$Chime.play()
	if account.web:
		# Present the cancel button before the first WebGL draw. The player
		# may have left or started a different join while we yielded.
		var attempt := progress
		await RenderingServer.frame_post_draw
		await get_tree().process_frame
		if page!="joining" or not is_instance_valid(attempt) or attempt!=progress:
			return
	game = Scene.instantiate()
	game.profile = account.profile
	add_child(game)
	game.options_requested.connect(options.open)
	game.dialog.server = account.origin.trim_prefix("https://")
	game.dialog.manage.connect(_manage)
	game.dialog.quit_requested.connect(_quit_game, CONNECT_DEFERRED)
	game.leave.connect(_leave, CONNECT_DEFERRED)
	game.progress.connect(func(text: String):
		if page == "joining":
			progress.text = text)
	game.entered.connect(func():
		page = "play"
		menu.hide())
	game.ended.connect(_ended, CONNECT_DEFERRED)
	game.begin(account.origin.replace("https://", "wss://") + "/play", account.session, account.trust)


func _manage(op: String, data: Dictionary) -> void:
	if account_busy or not game:
		return
	account_busy = true
	var current := game
	var answer := await account.call_api(op,data)
	account_busy = false
	if not is_instance_valid(current) or game!=current:
		return
	if answer.has("error"):
		if answer.get("http")==401 or game.connection.stopped:
			_leave()
		else:
			game.dialog.account_result(answer.error)
	elif op=="password":
		game.dialog.account_result("")
	else:
		_leave()


func _disconnect_game() -> void:
	if game:
		game.ended.disconnect(_ended)
		game.pointer.release()
		game.connection.close()
		game.queue_free()
		game = null


func _leave() -> void:
	_disconnect_game()
	_return_to_list()


func _ended(code: String, reason: String) -> void:
	# Revoking the current session can close the socket before HTTP completes.
	if not game or account_busy:
		return
	options.discard(true)
	game.queue_free()
	game = null
	if code in ["replaced", "login"]:
		await account.clear()
	_problem(code, reason)


func _make_chime() -> AudioStreamWAV:
	var wave := AudioStreamWAV.new()
	wave.mix_rate = 22050
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	var samples := PackedByteArray()
	samples.resize(wave.mix_rate * 2)
	for i in wave.mix_rate:
		var t := float(i) / wave.mix_rate
		var note := sin(TAU * 523.25 * t) + 0.5 * sin(TAU * 784.0 * t)
		var gain := minf(1, t * 80) * exp(-5.0 * t) * (1.0 - t)
		samples.encode_s16(i * 2, roundi(note * gain * 5200))
	wave.data = samples
	return wave
