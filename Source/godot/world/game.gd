extends Node3D
## A session owns all rendering state and prediction counters for its current world.

const Link = preload("res://net/link.gd")
const Terrain = preload("res://world/terrain.gd")
const Figure = preload("res://world/figure.gd")

@onready var eyes: Camera3D = $Eyes
signal ended(code: String, reason: String)
signal entered
signal progress(text: String)

var profile := {}
var failure_code := "network"
var connection: Link
var terrain: Terrain
var world := ""
var player_id := ""
var players := {}
var figures := {}
var revisions := {}
var pending := {}
var seq := 0
var action_id := 0
var tick := -1
var ready_sent := false
var playing := false
var initial := 0
var elapsed := 0.0
var acknowledged := 0
var status: Label


func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("a6dbff")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d2e7ff")
	env.ambient_light_energy = 0.47
	env.fog_enabled = true
	env.fog_density = 0.044
	env.fog_light_color = env.background_color
	get_viewport().world_3d.environment = env
	status = $Hud.hint
	notice("Verbinde …")


func notice(text: String) -> void:
	progress.emit(text)
	status.text = text
	status.reset_size()
	status.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	status.position.y -= 32


func begin(url: String, session := "", trust: X509Certificate = null) -> void:
	if connection:
		connection.close()
	if terrain:
		terrain.queue_free()
	for figure in figures.values():
		figure.queue_free()
	figures.clear()
	players.clear()
	revisions.clear()
	pending.clear()
	failure_code = "network"
	world = ""
	player_id = ""
	seq = 0
	action_id = 0
	acknowledged = 0
	tick = -1
	elapsed = 0
	ready_sent = false
	playing = false
	terrain = Terrain.new()
	add_child(terrain)
	eyes.rotation = Vector3(-0.60, 0, 0)
	connection = Link.new()
	connection.received.connect(_message)
	connection.disconnected.connect(_disconnected)
	notice("Verbinde …")
	connection.open(url, session, trust)


func _disconnected(reason: String) -> void:
	playing = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	notice(reason + "   ·   Eingabetaste zum Verbinden")
	print("R4_DISCONNECT ", reason)
	ended.emit(failure_code, reason)


func _process(delta: float) -> void:
	if not connection:
		return
	connection.poll()
	if connection.stopped:
		return
	terrain.build()
	if world.is_empty():
		return
	if not ready_sent and revisions.size() >= initial and not terrain.busy():
		ready_sent = true
		connection.send({"t":"ready", "world":world})
		notice("Warte auf deine Figur …")
	if playing:
		elapsed += delta
		if elapsed >= 0.05:
			var move := Input.get_vector("left", "right", "forward", "back")
			_motion(roundi(move.x), roundi(move.y), mini(200, roundi(elapsed * 1000)))
			elapsed = 0.0


func _motion(x: int, z: int, ms: int) -> void:
	seq += 1
	connection.send({"t":"input", "seq":seq, "span_ms":ms, "x":x, "z":z, "yaw":eyes.rotation.y,
			"pitch":eyes.rotation.x, "jump":false, "run":false, "slow":false, "active":true, "slot":0})


func _message(m: Dictionary) -> void:
	if m.t == "reject":
		failure_code = m.code
		connection.close(m.reason)
		return
	if m.t == "welcome":
		if not world.is_empty() or not Contract.compatible(m):
			failure_code = "version"
			connection.close("Die Spielversion passt nicht.")
			return
		if not profile.is_empty() and (profile.id != m.self or profile.world != m.world):
			connection.close("Das Konto oder die Welt hat sich geändert. Bitte erneut verbinden.")
			return
		world = m.world
		player_id = m.self
		initial = int(m.get("initial_chunks", 1))
		eyes.position = _eye(m.p)
		notice("Lade Landschaft …")
		return
	if world.is_empty():
		return
	match m.t:
		"chunk", "objects", "block", "forget":
			_landscape(m)
		"frame":
			_frame(m)
		"result":
			pending.erase(m.uid)
			if not m.ok:
				notice(m.reason)


func _landscape(m: Dictionary) -> void:
	var at := Vector2i(int(m.at[0]), int(m.at[1]))
	if m.t == "forget":
		terrain.forget(at)
		revisions.erase(at)
		return
	var current := int(revisions.get(at, -1))
	var rev := int(m.rev)
	if rev < current:
		return
	match m.t:
		"chunk":
			var data := Contract.decode_chunk(m.data)
			if data.is_empty():
				connection.close("Unvollständige Landschaft.")
				return
			revisions[at] = rev
			terrain.put(at, data)
			if not ready_sent:
				notice("Lade Landschaft   ·   %d / %d" % [revisions.size(), initial])
		"objects":
			if current != rev:
				return
			var trees := []
			for obj in m.objects:
				var tree := {"x":obj.p[0], "y":obj.p[1], "z":obj.p[2], "kind":obj.kind}
				tree.merge(obj.state)
				trees.append(tree)
			terrain.objects(at, trees)
		"block":
			if rev == current:
				return
			if current < 0 or current + 1 != rev:
				connection.send({"t":"sync", "at":m.at})
				return
			for c in m.changes:
				terrain.edit(at, int(c.index), int(c.block))
			revisions[at] = rev
			print("R4_BLOCK ", at, " ", rev)


func _eye(pos: Array) -> Vector3:
	return Vector3(pos[0], pos[1] + Contract.catalog.shapes.player.eye, pos[2])


func _frame(m: Dictionary) -> void:
	if m.tick <= tick:
		return
	tick = int(m.tick)
	acknowledged = int(m.seq)
	players.clear()
	for p in m.players:
		players[p.id] = p
		var point := _eye(p.body.p)
		if p.id == player_id:
			eyes.position = point
			if not playing:
				playing = true
				entered.emit()
				notice("WASD zum Gehen   ·   Rechts bauen   ·   Links abbauen   ·   Esc für den Mauszeiger")
				print("R4_PLAY ", player_id, " ", Time.get_ticks_msec() - connection.started, " ms ", connection.bytes, " Byte")
		else:
			if not figures.has(p.id):
				var figure := Figure.new()
				add_child(figure)
				figure.setup(p.name)
				figures[p.id] = figure
			figures[p.id].position = point - Vector3.UP * float(Contract.catalog.shapes.player.eye)
			figures[p.id].rotation.y = p.body.yaw
	for id in figures.keys():
		if not players.has(id):
			figures[id].queue_free()
			figures.erase(id)


func block(cell: Vector3i) -> int:
	if cell.y < 0 or cell.y >= Contract.catalog.world.height:
		return -1
	var at := Vector2i(cell.x >> 4, cell.z >> 4)
	if not terrain.blocks.has(at):
		return -1
	return terrain.blocks[at][(cell.x & 15) + 16 * (cell.z & 15) + 256 * cell.y]


func interact(build: bool) -> void:
	if not playing:
		return
	var previous := Vector3i(eyes.position.floor())
	for step in range(1, 101):
		var pos := eyes.position - eyes.global_basis.z * (step * 0.05)
		var cell := Vector3i(pos.floor())
		if block(cell) < 0:
			return
		if block(cell) != 0:
			var target := previous if build else cell
			action_id += 1
			var uid := str(action_id)
			pending[uid] = target
			connection.send({"t":"action", "uid":uid, "kind":"build" if build else "mine",
					"args":{"cell":[target.x,target.y,target.z], "turn":0}})
			return
		previous = cell


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		for action in ["forward", "back", "left", "right", "jump"]:
			Input.action_release(action)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and playing:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif event.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_LEFT]:
			interact(event.button_index == MOUSE_BUTTON_RIGHT)
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		eyes.rotation.y -= event.screen_relative.x * 0.002
		eyes.rotation.x = clampf(eyes.rotation.x - event.screen_relative.y * 0.002, -1.5, 1.5)
