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
	var mode := tr("diagnostics.threaded") if terrain.parallel else tr("diagnostics.single")
	var driver := RenderingServer.get_current_rendering_driver_name()
	var method := RenderingServer.get_current_rendering_method()
	var system := Performance.get_monitor(Performance.MEMORY_STATIC)
	var gpu := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)
	var line := tr("diagnostics.versions").format({"game":Contract.version,"server":server,"protocol":int(Contract.wire.protocol)})
	line += "\n%s  ·  %s / %s  ·  %s" % [web,method,driver,mode]
	line += tr("diagnostics.fps").format({"fps":"%.1f" % Engine.get_frames_per_second(),"last":int(samples[-1]),"p95":int(sorted[ceili(sorted.size()*0.95)-1])})
	line += tr("diagnostics.position").format({"x":"%.2f" % pos[0],"y":"%.2f" % pos[1],"z":"%.2f" % pos[2],"radius":int(Prefs.radius())})
	line += tr("diagnostics.meshes").format({"visible":int(terrain._visible.size()),"pending":int(terrain.pending_meshes()),"elapsed":"%.2f" % (terrain.mesh_us*0.001)})
	line += tr("diagnostics.memory").format({"blocks":"%.1f" % (terrain.blocks.size()*16*16*96/1048576.0),"engine":_mem(system),"graphics":_mem(gpu)})
	line += tr("diagnostics.network").format({"tick":int(last_tick),"frame":int(frame_ms),"missed":int(gap),"ping":(tr("diagnostics.ping").format({"ms":game.connection.rtt})) if game.connection.rtt>=0 else "…"})
	line += tr("diagnostics.actions").format({"inputs":int(maxi(0,game.seq-game.acknowledged)),"actions":int(game.pending.size()),"ack":int(maxi(0,now-last_ack))})
	line += tr("diagnostics.correction").format({"amount":"%.3f" % game.prediction.correction,"peak":"%.3f" % correction,"discarded":int(game.prediction.discarded)})
	text.text = line
	gap = 0
	correction = 0


func _mem(n: float) -> String:
	return tr("diagnostics.memory_unit").format({"size":"%.1f" % (n/1048576)}) if n>0 else "–"
