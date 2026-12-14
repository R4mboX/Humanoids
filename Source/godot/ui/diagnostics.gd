extends "res://ui/widgets.gd"

var game
var text: Label
var server := ""
var last_frame := 0
var frame_ms := 0
var gap := 0
var last_ack := 0
var last_tick := -1
var next := 0
var last := 0
var samples := PackedInt32Array()
var correction := 0.0


func _ready() -> void:
	super()
	game = get_parent()
	layer = 8
	var panel := PanelContainer.new()
	panel.position = Vector2(24,178)
	var style := _style(Color("181833ef"),Color("767292"),1)
	style.set_content_margin_all(15)
	panel.add_theme_stylebox_override("panel",style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	text = _text("",15,PALE,bold)
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(text)
	hide()


func toggle() -> void:
	visible = not visible
	next = 0


func frame(tick: int, ack: int, stamp: int) -> void:
	var now := Time.get_ticks_msec()
	if last_frame:
		var stride := roundi(Contract.catalog.timing.snapshot_ms/Contract.catalog.timing.step_ms)
		frame_ms = maxi(0,stamp-last_frame)
		gap = maxi(gap,roundi(float(tick-last_tick)/stride)-1)
	if ack>game.acknowledged or not last_ack:
		last_ack = now
	last_tick = tick
	last_frame = stamp


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if not game.playing:
		hide()
		last = 0
		last_frame = 0
		last_ack = 0
		samples.clear()
		return
	if last>0:
		samples.append(now-last)
		if samples.size()>120:
			samples.remove_at(0)
	last = now
	if not visible or now<next or samples.is_empty():
		return
	next = now+250
	var sorted := samples.duplicate()
	sorted.sort()
	var terrain = game.terrain
	var pos: Array = game.body.p
	var web := "WebGL 2" if Prefs.web else OS.get_name()
	var mode := "mit Threads" if terrain.parallel else "ohne Threads"
	var driver := RenderingServer.get_current_rendering_driver_name()
	var method := RenderingServer.get_current_rendering_method()
	var system := Performance.get_monitor(Performance.MEMORY_STATIC)
	var gpu := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)
	var line := "Humanoids  %s    ·    Server  %s    ·    Protokoll  %d" % [Contract.version,server,Contract.wire.protocol]
	line += "\n%s  ·  %s / %s  ·  %s" % [web,method,driver,mode]
	line += "\n%.1f FPS    ·    Bildzeit  %d ms    ·    P95  %d ms" % [Engine.get_frames_per_second(),samples[-1],sorted[ceili(sorted.size()*0.95)-1]]
	line += "\nX  %.2f     Y  %.2f     Z  %.2f     ·     Sicht  %d Chunks" % [pos[0],pos[1],pos[2],Prefs.radius()]
	line += "\nMeshes  %d    ·    offen  %d    ·    Aufbau  %.2f ms" % [terrain._visible.size(),terrain.pending_meshes(),terrain.mesh_us*0.001]
	line += "\nSpeicher    Blöcke  %.1f MiB    ·    Engine  %s    ·    Grafik  %s" % [terrain.blocks.size()*16*16*96/1048576.0,_mem(system),_mem(gpu)]
	line += "\nTick  %d    ·    Bilder  %d ms    ·    Fehlend  %d    ·    Ping  %s" % [last_tick,frame_ms,gap,("%d ms" % game.connection.rtt) if game.connection.rtt>=0 else "…"]
	line += "\nEingaben  %d offen    ·    Aktionen  %d    ·    Bestätigung  %d ms" % [maxi(0,game.seq-game.acknowledged),game.pending.size(),maxi(0,now-last_ack)]
	line += "\nKorrektur  %.3f    ·    Spitze  %.3f    ·    Verworfen  %d" % [game.prediction.correction,correction,game.prediction.discarded]
	text.text = line
	gap = 0
	correction = 0


func _mem(n: float) -> String:
	return "%.1f MiB" % (n/1048576) if n>0 else "–"
