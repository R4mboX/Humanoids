extends HTTPRequest

const Vault = preload("res://net/vault.gd")
var vault := Vault.new()
var web := OS.has_feature("web")
var origin := "https://humanoids.r4server.eu"
var trust: X509Certificate
var profile := {}
var session := ""
var permit := ""
var remember := false
var notice := ""


func _ready() -> void:
	add_child(vault)
	max_redirects = 0
	body_size_limit = 65536
	timeout = 15
	if web:
		origin = JavaScriptBridge.get_interface("location").origin
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--local-ca="):
			origin = "https://127.0.0.1:18444"
			trust = X509Certificate.new()
			if trust.load(arg.trim_prefix("--local-ca=")) == OK:
				set_tls_options(TLSOptions.client(trust))
			break
	vault.setup(trust != null)


func start() -> void:
	if not web:
		session = await vault.restore()
		remember = vault.stored


func clear() -> void:
	profile.clear()
	session = ""
	permit = ""
	await vault.forget()


func call_api(op: String, data := {}) -> Dictionary:
	if not origin.begins_with("https://"):
		return {"error":"Für die Anmeldung ist HTTPS erforderlich."}
	var headers := PackedStringArray(["Content-Type: application/json"])
	if not web:
		headers.append("X-R4-Client: desktop")
		var key := permit if session.is_empty() else session
		if not key.is_empty():
			headers.append("Authorization: Bearer " + key)
	data.protocol = int(Contract.wire.protocol)
	data.version = Contract.version
	var offline := {"offline":true, "error":"Spielserver nicht erreichbar. Prüfe deine Verbindung oder versuche es später erneut."}
	if request(origin + "/api/" + op, headers, HTTPClient.METHOD_POST, JSON.stringify(data)) != OK:
		return offline
	var response: Array = await request_completed
	if response[0] != RESULT_SUCCESS:
		return offline
	var parsed := JSON.new()
	if parsed.parse(response[3].get_string_from_utf8()) != OK or not parsed.data is Dictionary:
		return offline
	var answer: Dictionary = parsed.data
	if response[1] != 200:
		answer.http = response[1]
		if not answer.has("error"):
			return offline
		if answer.http == 401:
			await clear()
		return answer
	if answer.get("protocol") != Contract.wire.protocol:
		return {"error":"Bitte aktualisiere das Spiel.", "http":409}
	notice = answer.get("notice", notice)
	if op == "logout":
		await clear()
	elif answer.has("id"):
		profile = answer.duplicate()
		profile.erase("session")
		profile.erase("permit")
		permit = ""
		if not web and answer.has("session"):
			session = answer.session
			if remember:
				await vault.save(session)
	elif op == "entry":
		permit = answer.get("permit", "")
	elif op == "status" and not answer.access:
		await clear()
	return answer
