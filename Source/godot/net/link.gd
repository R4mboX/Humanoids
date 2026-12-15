extends RefCounted
## One transport per attempt. New attempts never reuse a previous packet queue.

signal received(message: Dictionary)
signal disconnected(reason: String)

var socket := WebSocketPeer.new()
var joined := false
var loading_web := false
var stopped := false
var started := 0
var last := 0
var ping := 0
var rtt := -1
var bytes := 0


func open(url: String, session := "", trust: X509Certificate = null) -> void:
	started = Time.get_ticks_msec()
	last = started
	if not url.begins_with("wss://"):
		close("Verschlüsselte Verbindung erforderlich.")
		return
	if not session.is_empty() and not OS.has_feature("web"):
		socket.handshake_headers = PackedStringArray(["Authorization: Bearer " + session])
	socket.inbound_buffer_size = 4 * int(Contract.wire.limits.server_bytes)
	socket.outbound_buffer_size = 8 * int(Contract.wire.limits.client_bytes)
	socket.max_queued_packets = 128
	var tls := TLSOptions.client(trust) if trust else null
	if socket.connect_to_url(url, tls) != OK:
		close("Verbindung konnte nicht gestartet werden.")


func close(reason := "Verbindung getrennt.") -> void:
	if stopped:
		return
	stopped = true
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		socket.close(1000)
	disconnected.emit(reason)


func send(message: Dictionary) -> void:
	if stopped:
		return
	var text := Contract.encode(message)
	if text.is_empty() or socket.send_text(text) != OK:
		close("Der Server ist nicht erreichbar.")
	elif loading_web and message.t=="ready":
		loading_web = false
		last = Time.get_ticks_msec()


func poll() -> void:
	socket.poll()
	if stopped:
		return
	var now := Time.get_ticks_msec()
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		if not joined:
			joined = true
			loading_web = OS.has_feature("web")
			ping = now
			send(Contract.join_message())
		if now - ping >= 4000:
			ping = now
			send({"t":"ping", "seq":now})
	var until := Time.get_ticks_usec() + 7000
	while not stopped and socket.get_available_packet_count() > 0 and Time.get_ticks_usec() < until:
		var packet := socket.get_packet()
		bytes += packet.size()
		var message := Contract.decode(packet)
		if message.is_empty() or not socket.was_string_packet():
			close("Unbekannte Servernachricht.")
			return
		last = now
		if message.t=="pong":
			rtt = now-int(message.seq)
		received.emit(message)
	if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		var code := socket.get_close_code()
		if not joined:
			close("Verbindung vor dem Beitritt geschlossen (%d)."%code)
		else:
			close("Die Verbindung zum Server wurde beendet (%d)."%code)
	elif now - last > (60000 if loading_web else 20000):
		close("Der Server antwortet nicht.")
