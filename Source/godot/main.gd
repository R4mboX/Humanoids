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
var login_audio := false
var last_volume := 0.6
var progress: Label


func _ready() -> void:
	Prefs.restore_window()
	$Chime.stream = _make_chime()
	options.account = account
	options.saved.connect(_remember_audio)
	add_child(options)
	Prefs.changed.connect(_sound)
	menu.sound_changed.connect(_toggle_sound)
	# Only the first rendered title frame confirms a local installation.
	# Waiting for HTTPS here would turn a service outage into a rollback.
	if not OS.has_feature("web") and not OS.has_feature("editor"):
		await RenderingServer.frame_post_draw
		_confirm_start()
	await account.start()
	_request("status")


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
	menu.sound = Prefs.values.volume>0
	menu.volume.text = "Ton aus" if menu.sound else "Ton an"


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


func _toggle_sound(on: bool) -> void:
	if menu.busy:
		_sound()
		return
	if Prefs.values.volume > 0:
		last_volume = Prefs.values.volume
	Prefs.values.volume = last_volume if on else 0.0
	Prefs.apply()
	if login_audio:
		_remember_audio()
	if on:
		$Chime.bus = "effects"
		$Chime.play()
	if page=="home":
		menu.lock(true)
		var answer := await account.call_api("settings",{"settings":Prefs.values.duplicate(true)})
		menu.lock(false)
		if answer.has("error"):
			menu.failure(answer.error)
		else:
			account.profile.settings = Prefs.values.duplicate(true)
			_remember_audio()


func _form(where: String, message := "") -> void:
	if menu.fields.has("name"):
		username = menu.fields.name.text
	if where=="login" and not login_audio:
		login_audio = true
		_restore_audio()
	page = where
	menu.begin_form({"login":"Anmelden", "register":"Konto erstellen",
			"reset":"Passwort zurücksetzen", "password":"Passwort ändern"}[where])
	if where == "password":
		menu.field("old", "Bisheriges Passwort")
	else:
		if where == "reset":
			menu.note("Den Einmalcode erhältst du vom Serverteam. Er gilt zehn Minuten.")
		menu.field("name", "Spielername", false, username)
		if where == "reset":
			menu.field("code", "Einmalcode")
	menu.field("password", "Passwort" if where == "login" else "Neues Passwort · mindestens 4 Zeichen")
	if where != "login":
		menu.field("confirm", "Passwort wiederholen")
	if not account.web and where != "password":
		_remember()
	menu.action({"login":"Anmelden", "register":"Konto erstellen", "reset":"Passwort setzen",
			"password":"Änderung speichern"}[where], _submit, true)
	if where == "login":
		var row := menu.pair()
		menu.action("Neues Konto", _form.bind("register"), false, row)
		menu.action("Passwort vergessen", _form.bind("reset"), false, row)
	elif where == "password":
		menu.back = _home
	else:
		menu.back = _form.bind("login")
	if menu.back.is_valid():
		menu.action("Zurück", menu.back)
	menu.finish(message)


func _remember() -> void:
	if not account.vault.available:
		menu.note("Kein Systemschlüsselspeicher verfügbar. Du bleibst nur bis zum Beenden angemeldet.")
		return
	var check := CheckBox.new()
	check.text = "Angemeldet bleiben"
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
			menu.failure("Bitte fülle alle Felder aus.")
			field.grab_focus()
			return
		data[key] = field.text
	if data.has("confirm"):
		if data.confirm != data.password:
			menu.fields.confirm.clear()
			menu.failure("Die Passwörter stimmen nicht überein.")
			return
		data.erase("confirm")
	_request(page, data)


func _request(op: String, data := {}, join := false) -> void:
	if menu.busy:
		return
	menu.lock(true)
	var answer := await account.call_api(op, data)
	menu.lock(false)
	if answer.has("error"):
		var message: String = answer.error
		if answer.get("wait", 0) > 0:
			message += " Bitte %d Min. warten." % ceili(answer.wait / 60000.0)
		if answer.get("http") == 409:
			_problem("version", message)
		elif answer.get("maintenance", false):
			_problem("maintenance", message)
		elif answer.get("http") == 401:
			_form("login", message)
		elif op in ["status", "logout"] or answer.has("offline"):
			_problem("offline", message)
		else:
			menu.failure(message)
		return
	menu.server("Server online", Color("91efa1"))
	if not account.profile.is_empty():
		login_audio = false
		username = account.profile.name
		Prefs.install(account.profile.get("settings"))
		_remember_audio()
		if join and account.profile.world:
			_join()
		else:
			_home("Passwort geändert." if op == "password" else "")
	else:
		_form("login")


func _home(message := "") -> void:
	page = "home"
	var profile := account.profile
	menu.begin_form("Hallo, " + profile.name)
	if not profile.motd.is_empty():
		var motd := menu.note(profile.motd, Color("fff7e2"), 18)
		motd.max_lines_visible = 5
		motd.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		motd.tooltip_text = profile.motd
	if not account.web and account.remember and not account.vault.stored:
		menu.note("Die Anmeldung konnte nicht gespeichert werden. Sie gilt nur bis zum Beenden.")
	if profile.world:
		menu.action(profile.world_name + " betreten", _request.bind("status", {}, true), true)
	else:
		menu.note("Momentan ist keine Spielwelt aktiv.")
		menu.action("Aktualisieren", _request.bind("status"), true)
	var row := menu.pair()
	menu.action("Einstellungen",options.open.bind(0))
	menu.action("Passwort ändern", _form.bind("password"), false, row)
	menu.action("Abmelden", _request.bind("logout"), false, row)
	if not account.web:
		menu.action("Spiel beenden", _quit_game)
	menu.finish(message)


func _quit_game() -> void:
	Prefs.save_window()
	get_tree().quit()


func _problem(code: String, text: String) -> void:
	page = "problem"
	menu.show()
	menu.server({"maintenance":"Wartung", "offline":"Server offline"}.get(code, "Getrennt"), Color("ffac8c"))
	menu.begin_form({"maintenance":"Wartungsarbeiten", "offline":"Server nicht erreichbar",
			"version":"Update erforderlich", "replaced":"Sitzung beendet", "login":"Bitte anmelden"}.get(code, "Verbindung getrennt"))
	menu.note(text)
	if code == "version":
		if account.web:
			menu.action("Spiel neu laden", func(): JavaScriptBridge.get_interface("location").reload(), true)
		else:
			menu.note("Aktualisiere Humanoids vor dem nächsten Start.")
			menu.action("Zum Launcher", _launcher, true)
	elif code in ["login", "replaced"]:
		menu.action("Erneut anmelden", _request.bind("status"), true)
	elif code in ["maintenance", "offline", "no_world"]:
		menu.action("Status prüfen", _request.bind("status"), true)
	else:
		menu.action("Erneut verbinden", _request.bind("status", {}, true), true)
		menu.back = _request.bind("status")
		menu.action("Zum Titel", menu.back)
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
	progress = menu.note("Bereite Spiel vor …")
	menu.back = _leave
	menu.action("Abbrechen", _leave)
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
	game.leave.connect(_leave, CONNECT_DEFERRED)
	game.progress.connect(func(text: String):
		if page == "joining":
			progress.text = text)
	game.entered.connect(func():
		page = "play"
		menu.hide())
	game.ended.connect(_ended, CONNECT_DEFERRED)
	game.begin(account.origin.replace("https://", "wss://") + "/play", account.session, account.trust)


func _leave() -> void:
	if game:
		game.ended.disconnect(_ended)
		game.pointer.release()
		game.connection.close()
		game.queue_free()
		game = null
	menu.show()
	_home()


func _ended(code: String, reason: String) -> void:
	if not game:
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
