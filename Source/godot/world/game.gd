extends Node3D
## A session owns all rendering state and prediction counters for its current world.

const Target = preload("res://world/target.gd")
const Inventory = preload("res://ui/inventory.gd")
const Drops = preload("res://world/drops.gd")
const Weather = preload("res://world/weather.gd")
const Prediction = preload("res://world/prediction.gd")
const Link = preload("res://net/link.gd")
const Terrain = preload("res://world/terrain.gd")
const Figure = preload("res://world/other.gd")

@onready var eyes: Camera3D = $Eyes
signal ended(code: String, reason: String)
signal options_requested(page: int)
signal leave
signal entered
signal progress(text: String)

var profile := {}
var failure_code := "network"
var connection: Link
var terrain: Terrain
var world := ""
var player_id := ""
var players := {}
var markers := {}
const Fishing = preload("res://world/fishing.gd")
var fishing: Fishing
var sound := preload("res://audio/soundscape.gd").new()
var hands := preload("res://world/first_person.gd").new()
var pointer := preload("res://ui/pointer.gd").new()
var stats := preload("res://ui/diagnostics.gd").new()
var radius := -1
const Daylight = preload("res://world/daylight.gd")
var daylight: Daylight
const Precipitation = preload("res://world/precipitation.gd")
var precipitation: Precipitation
var flash := 0.0
var chat := preload("res://ui/chat.gd").new()
var figures := {}
var label_delay := 0.0
var revisions := {}
var fragments := {}
var requested := {}
var pending := {}
var seq := 0
var aim: Target
var bag: Inventory
var drops: Drops
var action_id := 0
var action_prefix := ""
var aimed_drop := ""
var hint_until := 0
var tick := -1
var ready_sent := false
var prepared := false
var loading_web := false
var playing := false
var in_pod := false
var pod_ready := false
var pod_error_until := 0
var exit_from := Vector3.ZERO
var exit_elapsed := 1.0
var pod_cover := ColorRect.new()
var initial := 0
var prediction: Prediction
var body := {}
var focused := true
var hand_light := OmniLight3D.new()
var air := 100.0
var food := 100
var atlas := preload("res://ui/atlas.gd").new()
var dialog := preload("res://ui/pause.gd").new()
var weather := Weather.new()
var acknowledged := 0
var status: Label


func _ready() -> void:
	add_child(sound)
	hands.stroke_phase.connect(sound.stroke)
	daylight = Daylight.new($Sun)
	var map_layer := CanvasLayer.new()
	map_layer.layer = 11
	add_child(map_layer)
	atlas.game = self
	map_layer.add_child(atlas)
	add_child(dialog)
	add_child(chat)
	add_child(stats)
	add_child(pointer)
	Prefs.changed.connect(apply_settings)
	apply_settings()
	# The hand viewport has its own world. Illuminate terrain from a point
	# close to the camera so the light cannot disappear inside a nearby wall.
	eyes.add_child(hand_light)
	hand_light.light_color = Color("ffac56")
	hand_light.omni_range = 6
	hand_light.light_energy = 2.85
	hand_light.position = Vector3(0.21,0.02,-0.19)
	hand_light.hide()
	hands.game = self
	$Hud.add_child(hands)
	$Hud.move_child(hands,0)
	pod_cover.color = Color("101e30")
	pod_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pod_cover.hide()
	$Hud.add_child(pod_cover)
	pod_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	status = $Hud.hint
	$Hud.move_child(status,-1)
	notice(tr("game.connecting"))


func apply_settings() -> void:
	eyes.fov = Prefs.values.fov
	if not Prefs.values.flashes:
		flash = 0.0
	daylight.paint(terrain,weather,flash)
	if terrain:
		terrain.apply_settings()
	if playing and radius!=Prefs.radius():
		radius = Prefs.radius()
		connection.send({"t":"view","radius":radius})
	if bag:
		bag.queue_redraw()


func notice(text: String) -> void:
	progress.emit(text)
	status.text = text
	status.reset_size()
	status.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	status.position.y -= 132 if playing else 32
	hint_until = Time.get_ticks_msec()+4000


func begin(url: String, session := "", trust: X509Certificate = null) -> void:
	loading_web = OS.has_feature("web")
	if loading_web:
		# The opaque title covers the 3D world. Keep its UI at full size.
		get_window().scaling_3d_scale = 0.25
	hands.reset()
	chat.clear()
	markers.clear()
	atlas.clear(0)
	if connection:
		connection.close()
	if terrain:
		terrain.queue_free()
	for figure in figures.values():
		figure.queue_free()
	figures.clear()
	players.clear()
	revisions.clear()
	fragments.clear()
	requested.clear()
	pending.clear()
	failure_code = "network"
	world = ""
	player_id = ""
	seq = 0
	action_id = 0
	action_prefix = Crypto.new().generate_random_bytes(12).hex_encode()
	if bag:
		aim.queue_free()
		bag.queue_free()
		drops.queue_free()
	if fishing:
		fishing.queue_free()
	fishing = Fishing.new()
	add_child(fishing)
	aim = Target.new()
	add_child(aim)
	hands.stroke_phase.connect(aim.impact)
	bag = Inventory.new()
	bag.pointer = pointer
	bag.nickname = profile.get("name","")
	bag.station_closed.connect(func(): _action("use",{"target":""}))
	bag.action.connect(func(kind: String,args: Dictionary): _action(kind,args,true))
	$Hud.add_child(bag)
	drops = Drops.new()
	add_child(drops)
	aimed_drop = ""
	acknowledged = 0
	tick = -1
	radius = -1
	prediction = null
	weather = Weather.new()
	$Hud.clock.hide()
	dialog.hide()
	$Hud.meters.hide()
	$Hud.meters.gains.clear()
	body.clear()
	ready_sent = false
	playing = false
	terrain = Terrain.new()
	terrain.tree_falling.connect(sound.tree_fall)
	add_child(terrain)
	drops.ground = terrain.ground
	flash = 0.0
	precipitation = Precipitation.new()
	terrain.add_child(precipitation)
	eyes.rotation = Vector3(-0.18, 0, 0)
	connection = Link.new()
	connection.received.connect(_message)
	connection.disconnected.connect(_disconnected)
	# On single-threaded Web exports a cold shader compilation can hold
	# the main loop for seconds. Do not start the join deadline until ready.
	prepared = false
	var joining := connection
	await preload("res://world/warmup.gd").new().run(hands,bag,precipitation,notice)
	if not is_inside_tree() or is_queued_for_deletion() or joining!=connection or joining.stopped:
		return
	prepared = true
	notice(tr("game.connecting"))
	connection.open(url, session, trust)


func _restore_resolution() -> void:
	if loading_web:
		get_window().scaling_3d_scale = Prefs.values.resolution*0.01
		loading_web = false


func _exit_tree() -> void:
	_restore_resolution()


func _disconnected(reason: String) -> void:
	chat.clear()
	playing = false
	pointer.release()
	notice(tr("game.retry").format({"reason":reason}))
	print("HUMANOIDS_DISCONNECT ", reason)
	ended.emit(failure_code, reason)


func _spawn_state(m: Dictionary) -> void:
	$Hud.clock.set_home(m.get("home"))
	_pod_state(m.get("pod",false))


func _pod_state(closed: bool) -> void:
	exit_elapsed = 1.0
	in_pod = closed
	pod_ready = false
	pod_error_until = 0
	pod_cover.visible = closed
	hands.visible = not closed
	hint_until = 0


func _pod_prompt() -> void:
	if not pod_ready:
		pod_ready = terrain.ships.has(player_id) and _ground_ready()
		pod_cover.visible = not pod_ready
	if Time.get_ticks_msec()<pod_error_until:
		return
	var prompt := tr("game.ship")
	if pod_ready:
		prompt = tr("game.opening") if pending.values().has("open_pod") else tr("game.open").format({"key":Prefs.label("use")})
	if status.text!=prompt:
		notice(prompt)
	hint_until = Time.get_ticks_msec()+120


func _process(delta: float) -> void:
	if not connection or not prepared:
		return
	connection.poll()
	if connection.stopped:
		return
	if world.is_empty():
		return
	if loading_web and not ready_sent:
		if not terrain.build_entry(initial):
			if terrain.last_uploads:
				notice(tr("game.mesh").format({"count":int(initial-terrain.pending_meshes()),"total":int(initial)}))
			return
		# Allocate the final framebuffer before telling the server we're
		# ready. This draw still belongs to the loading timeout.
		notice(tr("game.prepare"))
		_restore_resolution()
		return
	else:
		terrain.build()
	if prepared and not ready_sent and _ground_ready():
		pod_ready = in_pod and terrain.ships.has(player_id)
		pod_cover.visible = in_pod and not pod_ready
		ready_sent = true
		connection.send({"t":"ready", "world":world})
		notice(tr("game.waiting"))
	if playing:
		var now := Time.get_ticks_usec() / 1000.0
		if not in_pod:
			_controls(now)
		body = players[player_id].body.duplicate(true) if in_pod or fishing.locked() else prediction.draw(now)
		eyes.position = _eye(prediction.camera(body, delta))
		if exit_elapsed<0.5:
			exit_elapsed += delta
			eyes.position = exit_from.lerp(eyes.position,smoothstep(0.18,0.5,exit_elapsed))
		label_delay -= delta
		if label_delay<=0 and not figures.is_empty():
			label_delay = 0.08
			_show_names()
		aim.update(not in_pod and exit_elapsed>=0.5 and not fishing.locked() and focused and not bag.opened and not chat.writing and not atlas.visible and not dialog.visible)
		aimed_drop = drops.target(eyes.position,-eyes.global_basis.z,block)
		if in_pod:
			aimed_drop = ""
			_pod_prompt()
		elif fishing.locked():
			aimed_drop = ""
		elif aim.required>0:
			notice(tr("game.hits").format({"hits":int(aim.hits),"required":int(aim.required)}))
			hint_until = Time.get_ticks_msec()+120
		elif not Prefs.values.hints or not aim.eating.is_empty():
			pass
		elif not aimed_drop.is_empty():
			var stack: Dictionary = drops.records[aimed_drop].stack
			notice(tr("action.pickup").format({"key":Prefs.label("use"),"item":Contract.items[int(stack.id)].name,"count":int(stack.n)}))
			hint_until = Time.get_ticks_msec() + 120
		elif aim.terminal:
			notice(tr("research.open").format({"key":Prefs.label("use")}))
			hint_until = Time.get_ticks_msec()+120
		elif aim.hit.get("block") == Contract.catalog.ids.workbench:
			var station_id: int = terrain.station_items.get(aim.hit.cell,85)
			notice(tr("action.open").format({"key":Prefs.label("use"),"item":Contract.items[station_id].name}))
			hint_until = Time.get_ticks_msec()+120
		elif aim.hit.get("part")==-4:
			var tree: Dictionary = aim.hit.tree
			var fruit: Dictionary = Contract.crops[int(tree.kind)]
			var left: int = int(tree.get("ripeAt",0))-terrain.server_ms
			if left<=0:
				notice(tr("action.harvest").format({"key":Prefs.label("use"),"item":fruit.name,"count":int(fruit["yield"])}))
			else:
				notice(tr("action.ripe").format({"item":fruit.name,"minutes":ceili(left/60000.0)}))
			hint_until = Time.get_ticks_msec()+120
		elif aim.hit.get("part") in [-2,-6]:
			var label: String = Contract.items[int(Contract.catalog.ids.torch)].name
			if aim.hit.part == -2:
				label = [tr("object.brush"),tr("object.moss"),tr("object.branch")][int(aim.hit.tree.kind)-1]
			notice(tr("action.collect").format({"key":Prefs.label("use"),"item":label}))
			hint_until = Time.get_ticks_msec()+120
		elif Target.rotatable(bag.hand()):
			notice(tr("action.rotate").format({"key":Prefs.label("rotate"),"item":Contract.items[bag.hand()].name}))
			hint_until = Time.get_ticks_msec()+120
		var pain := aim.hurt_until-Time.get_ticks_msec()
		hand_light.visible = not in_pod and bag.hand()==Contract.catalog.ids.torch
		fishing.update()
		if not in_pod:
			hands.update_hand(delta,now)
		if pain > 0:
			notice(tr("game.injured").format({"seconds":int(ceili(pain/1000.0))}))
			hint_until = aim.hurt_until
		status.visible = not bag.opened and not chat.writing and not atlas.visible and not dialog.visible and Time.get_ticks_msec() < hint_until
		if not weather.region.is_empty():
			weather.update(body.p, Time.get_ticks_msec(), delta)
			$Hud.clock.show_sky(weather,eyes.rotation.y,eyes.position)
			$Hud.clock.show()
			flash = precipitation.update(terrain,weather,eyes,Time.get_ticks_msec())
			daylight.paint(terrain,weather,flash)
			sound.update(delta)


func _controls(now: float) -> void:
	var active := focused and not bag.opened and not chat.writing and not atlas.visible and not dialog.visible
	var movable := active and not fishing.locked()
	var move := Input.get_vector("left", "right", "forward", "back") if movable else Vector2.ZERO
	var input := {"x":roundi(move.x), "z":roundi(move.y), "yaw":float(eyes.rotation.y),
			"pitch":float(eyes.rotation.x), "jump":movable and Input.is_action_pressed("jump"),
			"run":movable and Input.is_action_pressed("run"),
			"slow":movable and Input.is_action_pressed("sneak"), "active":active, "slot":bag.confirmed}
	var gap := now - prediction.last
	var reset: bool = prediction.last >= 0 and gap > Contract.catalog.timing.max_backlog_ms
	if not reset and not prediction.keys.is_empty() and gap < Contract.catalog.timing.step_ms - 0.001:
		var changed := false
		for field in ["x", "z", "jump", "run", "slow", "active", "slot"]:
			if prediction.keys[field] != input[field]:
				changed = true
				break
		if not changed:
			return
	_motion(input, now, reset)


func _motion(input: Dictionary, now: float, reset := false) -> void:
	if reset:
		prediction.reset(players[player_id].body)
	seq += 1
	var span := prediction.sample(seq, input, now)
	var packet := {"t":"input", "seq":seq, "span_ms":span, "reset":reset}
	packet.merge(input)
	connection.send(packet)


func _message(m: Dictionary) -> void:
	if m.t == "reject":
		failure_code = m.code
		connection.close(Lang.server(m,"reason"))
		return
	if m.t == "welcome":
		if not world.is_empty() or not Contract.compatible(m):
			failure_code = "version"
			connection.close(tr("game.version"))
			return
		if not profile.is_empty() and (profile.id != m.self or profile.world != m.world):
			connection.close(tr("game.changed"))
			return
		notice(tr("game.loading"))
		stats.server = m.version
		terrain.sea = int(m.get("sea",28))
		world = m.world
		terrain.server_ms = int(m.now)
		player_id = m.self
		_spawn_state(m)
		bag.owner_id = player_id
		bag.nickname = profile.get("name",player_id)
		initial = int(m.get("initial_chunks", 1))
		eyes.position = _eye(m.p)
		if prepared:
			notice(tr("game.loading"))
		return
	if world.is_empty():
		return
	match m.t:
		"ships":
			if m.world==world:
				terrain.update_ships(m.ships)
		"chunk", "objects", "object", "block", "forget":
			_landscape(m)
		"chat":
			chat.receive(m)
		"map":
			atlas.receive(m)
		"station":
			bag.station(m)
		"inventory":
			var unlocked: bool = bag.rev>=0 and bag.level()==0 and m.xp>=Contract.catalog.logging_level_one
			var previous: int = bag.mining_level() if bag.rev>=0 else 3
			bag.receive(m)
			$Hud.meters.bag = bag
			$Hud.meters.queue_redraw()
			if bag.mining_level()>previous:
				notice(tr("game.mining").format({"level":int(bag.mining_level())}))
			if unlocked:
				notice(tr("game.logging"))
		"vitals":
			food = int(m.food)
			$Hud.meters.update_values(m)
			if not m.death.is_empty():
				fishing.cancel()
				if chat.writing:
					chat.end(false,false)
				if atlas.visible:
					atlas.close()
				dialog.death(Lang.server(m,"death"))
		"picked":
			var own: bool = m.get("player",player_id)==player_id
			if own:
				sound.emit_at("plopp",Vector3(m.p[0],m.p[1],m.p[2]),0.48)
			if m.has("id"):
				drops.pick(m.id,eyes if own else figures.get(m.player),own)
		"gained":
			$Hud.meters.gained(int(m.item),int(m.count))
		"catch":
			fishing.finish(m.caught,m.get("haul"))
			if m.caught:
				notice(tr("action.dropped" if m.dropped else "action.catch").format({"item":Contract.items[int(m.item)].name}))
			else:
				notice(tr("game.escaped"))
		"damage":
			var key := "riss" if (m.get("message_id")=="server.fall" or (not m.has("message_id") and m.cause=="Sturz")) and m.amount>0 else "tss"
			sound.emit_at(key,eyes.position-eyes.global_basis.z,0.42)
			$Hud.meters.hurt(Lang.server(m,"cause"),int(m.amount))
		"weather":
			if m.world == world:
				weather.accept(m, Time.get_ticks_msec())
		"teleport":
			if playing and m.world == world:
				var leaving: bool = in_pod and not m.get("pod",false)
				_spawn_state(m)
				if leaving and Prefs.values.motion and eyes.position.distance_to(_eye(m.body.p))<1.3:
					exit_from = eyes.position
					exit_elapsed = 0.0
				if m.reset:
					atlas.clear(int(m.epoch))
				dialog.close(false)
				aim.cancel()
				fishing.cancel()
				aim.hurt_until = 0
				bag.injured = false
				bag.queue_redraw()
				hands.reset()
				tick = maxi(tick,int(m.tick)-1)
				prediction.reset(m.body)
				weather.region.clear()
				$Hud.clock.hide()
				prediction.confirmed = int(m.seq)
				players[player_id].body = m.body
				body = m.body.duplicate(true)
				eyes.position = _eye(body.p)
				eyes.rotation = Vector3(body.pitch, body.yaw, 0)
		"frame":
			terrain.server_ms = int(m.now)
			_frame(m)
		"progress", "hurt":
			aim.receive(m)
			if m.t=="hurt":
				bag.injured = m.remaining>0
				bag.queue_redraw()
				if m.fresh:
					hands.injury()
				elif not bag.injured:
					notice(tr("game.healed"))
		"result":
			var request: String = pending.get(m.uid,"")
			pending.erase(m.uid)
			if request=="mine" and m.uid!=aim.mining:
				return
			m.reason = Lang.server(m,"reason")
			dialog.result(m)
			aim.receive(m)
			if request=="inventory":
				bag.complete(m.reason)
			if not m.ok and not m.reason.is_empty():
				if request=="open_pod":
					pod_error_until = Time.get_ticks_msec()+2000
				notice(m.reason)


func _request_chunk(at: Vector2i) -> void:
	fragments.erase(at)
	if not requested.has(at):
		requested[at] = true
		connection.send({"t":"sync", "world":world, "at":[at.x,at.y]})


func _object(obj: Dictionary) -> Dictionary:
	var tree := {"id":obj.id, "x":obj.p[0], "y":obj.p[1], "z":obj.p[2], "kind":obj.kind}
	tree.merge(obj.state)
	return tree


func _landscape(m: Dictionary) -> void:
	if m.get("world") != world:
		return
	var at := Vector2i(int(m.at[0]), int(m.at[1]))
	if m.t == "forget":
		terrain.forget(at)
		fragments.erase(at)
		requested.erase(at)
		revisions.erase(at)
		return
	var current := int(revisions.get(at, -1))
	var rev := int(m.rev)
	if rev < current:
		return
	if m.t in ["block","object"]:
		if rev == current:
			return
		if current < 0 or current + 1 != rev or fragments.has(at):
			_request_chunk(at)
			return
		if m.t == "object":
			terrain.change_object(at,m.id,_object(m.value) if m.value != null else {})
		else:
			for c in m.changes:
				terrain.edit(at, int(c.index), int(c.block))
		revisions[at] = rev
		return

	# Expose the new revision atomically, once both streams have been assembled.
	var part := int(m.part)
	var count := int(m.parts)
	if count < 1 or count > 256 or part < 0 or part >= count:
		connection.close(tr("game.terrain"))
		return
	if m.t == "chunk" and part == 0:
		requested.erase(at)
		fragments[at] = {"rev":rev, "part":0, "parts":count, "type":"chunk", "runs":[], "objects":[], "current":m.get("current",[])}
	var batch: Dictionary = fragments.get(at, {})
	if batch.is_empty() or batch.rev != rev or batch.type != m.t or batch.part != part:
		_request_chunk(at)
		return
	if batch.part == 0:
		batch.parts = count
	if batch.parts != count:
		_request_chunk(at)
		return
	batch.part += 1
	if m.t == "chunk":
		batch.runs.append_array(m.data)
		if batch.runs.size() > 2 * 16 * 16 * 96:
			connection.close(tr("game.data"))
			return
		if batch.part == count:
			batch.type = "objects"
			batch.part = 0
		return
	for obj in m.objects:
		batch.objects.append(_object(obj))
	if batch.part != count:
		return
	fragments.erase(at)
	var data := Contract.decode_chunk(batch.runs)
	if data.is_empty():
		_request_chunk(at)
		return
	terrain.put(at, data, batch.objects, batch.current)
	revisions[at] = rev
	if prepared and not ready_sent:
		notice(tr("game.chunks").format({"count":int(revisions.size()),"total":int(initial)}))


func _ground_ready() -> bool:
	if revisions.size() < initial or terrain.busy():
		return false
	var center := Vector2i(floori(eyes.position.x / 16.0), floori(eyes.position.z / 16.0))
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			if not terrain.loaded(center + Vector2i(dx, dz)):
				return false
	return true


func _eye(pos: Array) -> Vector3:
	return Vector3(pos[0], pos[1] + Contract.catalog.shapes.player.eye, pos[2])


func _frame(m: Dictionary) -> void:
	if m.tick <= tick:
		return
	stats.frame(int(m.tick),int(m.seq),int(m.now))
	tick = int(m.tick)
	acknowledged = int(m.seq)
	players.clear()
	markers.clear()
	for pin in m.markers:
		markers[pin.id] = pin
	drops.receive(m.drops)
	for p in m.players:
		players[p.id] = p
		if not p.dead:
			markers[p.id] = {"id":p.id,"name":p.name,"p":p.body.p,"yaw":p.body.yaw}
		var point := _eye(p.body.p)
		if p.id == player_id:
			air = p.air
			if playing:
				prediction.acknowledge(p.body, acknowledged, int(m.discarded))
				stats.correction = maxf(stats.correction,prediction.correction)
			else:
				eyes.position = point
				eyes.rotation = Vector3(p.body.pitch, p.body.yaw, 0)
				body = p.body.duplicate(true)
				prediction = Prediction.new(terrain, p.body)
				playing = true
				apply_settings()
				entered.emit()
				if Prefs.values.hints:
					notice(tr("game.hints").format({"bag":Prefs.label("inv"),"drop":Prefs.label("drop"),"menu":tr("game.tab") if Prefs.web else tr("game.menu")}))
				else:
					hint_until = 0
				print("HUMANOIDS_PLAY ", player_id, " ", Time.get_ticks_msec() - connection.started, " ms ", connection.bytes, " Byte")
		else:
			if p.dead:
				if figures.has(p.id):
					figures[p.id].retire()
				continue
			if not figures.has(p.id):
				var figure := Figure.new()
				add_child(figure)
				figure.setup(p.name)
				figures[p.id] = figure
			figures[p.id].snapshot(p,int(m.now))
	for id in figures.keys():
		if not players.has(id):
			figures[id].queue_free()
			figures.erase(id)


func _show_names() -> void:
	var eye := eyes.global_position
	var nearby := figures.values()
	nearby.sort_custom(func(a: Figure,b: Figure):
		return eye.distance_squared_to(a.global_position)<eye.distance_squared_to(b.global_position))
	var occupied: Array[Rect2] = []
	for figure: Figure in nearby:
		figure.label.hide()
		var head := figure.global_position + Vector3.UP*1.6
		var point := figure.label.global_position
		if not figure.visible or eye.distance_squared_to(head)>32*32 or eyes.is_position_behind(point):
			continue
		var area := figure.name_rect(eyes)
		if occupied.any(func(other: Rect2): return other.intersects(area)):
			continue
		if aim.clear_sight(eye,head) and aim.clear_sight(eye,point):
			occupied.append(area)
			figure.label.show()


func block(cell: Vector3i) -> int:
	if cell.y < 0 or cell.y >= Contract.catalog.world.height:
		return -1
	var at := Vector2i(cell.x >> 4, cell.z >> 4)
	if terrain.benches.has(cell):
		return int(Contract.catalog.ids.workbench)
	if not terrain.blocks.has(at):
		return -1
	return terrain.blocks[at][(cell.x & 15) + 16 * (cell.z & 15) + 256 * cell.y]


func _action(kind: String, args: Dictionary, inventory := false) -> String:
	action_id += 1
	var uid := action_prefix + "-" + str(action_id)
	pending[uid] = "inventory" if inventory else kind
	if kind in ["build","drop","pickup","collect","harvest"] and not bag.injured:
		hands.stroke(kind)
	connection.send({"t":"action", "uid":uid, "kind":kind, "args":args})
	return uid


func interact(build: bool) -> void:
	if not playing or in_pod or exit_elapsed<0.5 or bag.opened:
		return
	_sync_look()
	if bag.hand()==Contract.catalog.ids.rod:
		if build:
			fishing.cancel()
		else:
			fishing.press()
		return
	aim.interact(build)


func _sync_look() -> void:
	# Keep orientation and the action in the same ordered input stream.
	var sample := prediction.keys.duplicate()
	if sample.is_empty():
		_controls(Time.get_ticks_usec()/1000.0)
		sample = prediction.keys.duplicate()
	if sample.is_empty():
		return
	sample.yaw = eyes.rotation.y
	sample.pitch = eyes.rotation.x
	_motion(sample,Time.get_ticks_usec()/1000.0)


func interrupt() -> void:
	if not playing:
		return
	fishing.cancel()
	aim.cancel()
	bag._cancel()
	bag.wardrobe.dragging = false
	bag.queue_redraw()
	atlas.dragging = false
	if chat.writing:
		chat.end(false,false)
	for action in Prefs.values["keys"]:
		Input.action_release(action)
	if not in_pod and players.has(player_id) and not connection.stopped:
		_motion({"x":0,"z":0,"jump":false,"slow":false,"run":false,"yaw":eyes.rotation.y,
				"pitch":eyes.rotation.x,"active":false,"slot":bag.confirmed},Time.get_ticks_usec()/1000.0,true)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_IN,NOTIFICATION_WM_WINDOW_FOCUS_IN]:
		focused = true
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_WM_WINDOW_FOCUS_OUT] and focused:
		focused = false
		interrupt()
		pointer.release()


func _unhandled_input(event: InputEvent) -> void:
	if not playing or not focused or Prefs.modal:
		return
	if fishing.consumes(event):
		get_viewport().set_input_as_handled()
		return
	if fishing.locked():
		if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
			fishing.steer(event.pressed)
		elif event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_RIGHT):
			fishing.cancel()
		elif (event is InputEventKey and event.pressed and event.physical_keycode>=KEY_0 and event.physical_keycode<=KEY_9) or (event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]):
			fishing.cancel()
			bag.handle(event)
		get_viewport().set_input_as_handled()
		return
	if playing and chat.writing:
		return
	if playing and dialog.visible:
		if event.is_action_pressed("ui_cancel"):
			dialog.back()
		get_viewport().set_input_as_handled()
		return
	if (in_pod or exit_elapsed<0.5) and not event.is_action_pressed("ui_cancel"):
		if event.is_action_pressed("use") and pod_ready and not pending.values().has("open_pod"):
			_action("open_pod",{})
		elif event is InputEventMouseButton and event.pressed and not pointer.locked:
			pointer.capture()
		get_viewport().set_input_as_handled()
		return
	if playing and atlas.visible:
		atlas.handle(event)
		get_viewport().set_input_as_handled()
		return
	if playing and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		fishing.release()
		if aim.held:
			aim.cancel()
	if playing and not bag.opened and event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode in [KEY_ENTER,KEY_KP_ENTER]:
			chat.start()
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("map"):
			atlas.open()
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("rotate") and Target.rotatable(bag.hand()):
			aim.offset_turn = (aim.offset_turn+1)%4
			return
		if event.is_action_pressed("use") and aim.terminal and aimed_drop.is_empty():
			_sync_look()
			aim.cancel()
			fishing.cancel()
			bag.toggle()
			bag.lab_open = true
			return
		if (event.is_action_pressed("use") or event.is_action_pressed("craft")) and aim.hit.get("block")==Contract.catalog.ids.workbench:
			_sync_look()
			aim.open_bench()
			return
	var old_slot := bag.selected
	if playing and bag.handle(event):
		if bag.opened or old_slot != bag.selected:
			fishing.cancel()
			aim.cancel()
		get_viewport().set_input_as_handled()
		return
	if playing and event is InputEventKey and not event.echo:
		if event.is_action_pressed("use") and not aimed_drop.is_empty():
			_sync_look()
			bag.request("pickup", {"target":aimed_drop})
			return
		if event.is_action_pressed("use") and aim.hit.get("part") in [-6,-4,-2]:
			_sync_look()
			bag.request("harvest" if aim.hit.part==-4 else "collect",{"target":aim.hit.target})
			return
		_controls(Time.get_ticks_usec() / 1000.0)
	if event.is_action_pressed("ui_cancel") and (Prefs.web or not event is InputEventKey):
		fishing.cancel()
		if pointer.locked or pointer.manual:
			pointer.release()
			notice(tr("game.click"))
		else:
			dialog.pause_game()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_RIGHT,MOUSE_BUTTON_LEFT]:
		if pointer.locked or pointer.manual:
			interact(event.button_index==MOUSE_BUTTON_RIGHT)
		else:
			pointer.capture()
	elif event is InputEventMouseMotion and (pointer.locked or pointer.middle):
		var factor: float = Prefs.values.sensitivity*0.002
		eyes.rotation.y -= event.screen_relative.x*factor
		eyes.rotation.x = clampf(eyes.rotation.x-event.screen_relative.y*factor,-1.5,1.5)
