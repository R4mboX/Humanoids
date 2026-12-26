extends HTTPRequest

const Vault = preload("res://net/vault.gd")
var vault := Vault.new()
var web := OS.has_feature("web")
const Servers = preload("res://net/servers.gd")
var origin := Servers.OFFICIAL
var sessions := {}
var trust: X509Certificate
var profile := {}
var session := ""
var remember := false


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


func select_server(url: String) -> void:
	# The menu is locked for the whole restore/request cycle.
	if not session.is_empty():
		sessions[origin] = session
	profile = {}
	session = ""
	origin = url
	if web:
		return
	vault.setup(url,trust!=null)
	session = await vault.restore()
	remember = vault.stored
	if session.is_empty():
		session = sessions.get(origin,"")


func clear() -> void:
	profile = {}
	sessions.erase(origin)
	session = ""
	await vault.forget()


func call_api(op: String, data := {}) -> Dictionary:
	if not origin.begins_with("https://"):
		return {"error":tr("account.https")}
	var headers := PackedStringArray(["Content-Type: application/json"])
	if not web:
		headers.append("X-R4-Client: desktop")
		if not session.is_empty():
			headers.append("Authorization: Bearer " + session)
	data.protocol = int(Contract.wire.protocol)
	data.version = Contract.version
	var offline := {"offline":true, "error":tr("account.offline")}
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
		if answer.has("message_id"):
			answer.error = Lang.server(answer,"error")
			if answer.get("params") is Dictionary:
				answer.wait = answer.params.get("wait_ms",answer.get("wait",0))
		if not answer.get("error") is String or typeof(answer.get("wait",0)) not in [TYPE_INT, TYPE_FLOAT]:
			return offline
		if answer.http == 401:
			await clear()
		return answer
	if answer.has("error"):
		return offline
	if answer.get("protocol") != Contract.wire.protocol:
		return {"error":tr("account.update"), "http":409}
	if op in ["logout","delete"]:
		await clear()
	elif answer.has("id"):
		if not answer.id is String or not answer.get("name") is String or not answer.has("world"):
			return {"error":tr("account.invalid"),"offline":true}
		if answer.world!=null and (not answer.world is String or not answer.get("world_name") is String):
			return {"error":tr("account.invalid"),"offline":true}
		if not web:
			var token = answer.get("session",session)
			if not token is String or token.length()!=64 or not token.is_valid_hex_number(false):
				return {"error":tr("account.invalid"),"offline":true}
		profile = answer.duplicate()
		profile.erase("session")
		if not web and answer.has("session"):
			session = answer.session
			if remember:
				await vault.save(session)
	elif op == "status" and (not profile.is_empty() or not session.is_empty()):
		await clear()
	return answer
