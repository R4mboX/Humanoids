extends RefCounted
## Only addresses belong here. Selecting an entry does not contact the server.
const OFFICIAL := "https://humanoids.r4server.eu"
const FILE := "user://servers.json"
const WEB_KEY := "humanoids.servers"
var entries := PackedStringArray([OFFICIAL])
var selected := OFFICIAL
var web := OS.has_feature("web")


static func address(raw: String) -> String:
	var text := raw.strip_edges().to_lower().trim_prefix("https://").trim_suffix("/")
	var host := text.get_slice(":",0)
	var suffix := text.substr(host.length())
	if text.begins_with("["):
		var end := text.find("]")
		if end<2:
			return ""
		host = text.substr(1,end-1)
		if not host.contains(":") or not host.is_valid_ip_address():
			return ""
		host = "["+host+"]"
		suffix = text.substr(end+1)
	elif text.count(":")>1 and text.is_valid_ip_address():
		host = "["+text+"]"
		suffix = ""
	elif host.is_valid_ip_address():
		for octet in host.split("."):
			if str(int(octet))!=octet:
				return ""
	else:
		var dns := RegEx.new()
		dns.compile("^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z][a-z0-9-]{0,62}$")
		if host.length()>253 or not dns.search(host):
			return ""
	if not suffix.is_empty():
		var port := suffix.substr(1)
		if not suffix.begins_with(":") or port.length()>5 or not port.is_valid_int() or port.begins_with("+") or int(port)<1 or int(port)>65535:
			return ""
		suffix = "" if int(port)==443 else ":%d"%int(port)
	return "https://"+host+suffix


func restore(current: String) -> void:
	var raw := ""
	if web:
		var stored = JavaScriptBridge.get_interface("localStorage").getItem(WEB_KEY)
		if stored is String:
			raw = stored
	elif FileAccess.file_exists(FILE):
		raw = FileAccess.get_file_as_string(FILE)
	if current.begins_with("https://") and current!=OFFICIAL:
		entries.append(current)
		selected = current
	if raw.is_empty():
		return
	var data = JSON.parse_string(raw)
	if data is Dictionary and data.get("list") is Array:
		for url in data.list:
			if url is String and not url.is_empty() and address(url)==url and not entries.has(url):
				entries.append(url)
		if data.get("selected") is String and entries.has(data.selected):
			selected = data.selected


func choose(url: String) -> void:
	if not entries.has(url):
		entries.append(url)
	selected = url
	var raw := JSON.stringify({"list":Array(entries),"selected":selected})
	if web:
		JavaScriptBridge.get_interface("localStorage").setItem(WEB_KEY,raw)
	else:
		var file := FileAccess.open(FILE,FileAccess.WRITE)
		if file:
			file.store_string(raw)
