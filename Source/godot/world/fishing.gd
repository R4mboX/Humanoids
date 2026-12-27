extends Node3D
## The server sends the clipped trajectory. Both views use the same flight clock.
var meter := preload("res://ui/fishing_meter.gd").new()
var power := ProgressBar.new()
var game
var held_since := -1
var slot := -1
var rigs := {}
var line: Dictionary = {}
var pending := 0
var float_position := Vector3.INF
var bite := 0
var signal_at := 0
var struck := false
var pulling := false
var own_haul := {}
var pull_end := 0
var hidden_drops := []


func _ready() -> void:
	game = get_parent()
	game.get_node("Hud").add_child(meter)
	game.get_node("Hud").add_child(power)
	power.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	power.offset_left = -137
	power.offset_right = 137
	power.offset_top = -119
	power.offset_bottom = -103
	power.mouse_filter = Control.MOUSE_FILTER_IGNORE
	power.show_percentage = false
	power.max_value = 2500
	for key in ["background","fill"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("201e35ed") if key=="background" else Color("ffcd82")
		style.set_corner_radius_all(7)
		power.add_theme_stylebox_override(key,style)
	power.hide()


func _exit_tree() -> void:
	if is_instance_valid(meter):
		meter.queue_free()
	if is_instance_valid(power):
		power.queue_free()


func locked() -> bool:
	return meter.visible


func steer(up: bool) -> void:
	game.connection.send({"t":"fish","op":"raise" if up else "lower","ms":0,"bite":int(line.thrown)})


# The ordered catch can arrive before the first snapshot or outlive the last.
# Keep the visual separate from the fight meter, which also locks movement.
func hauling() -> bool:
	if not pulling:
		return false
	if own_haul.is_empty():
		var snapshot = game.players.get(game.player_id,{}).get("haul")
		if snapshot!=null:
			own_haul = snapshot
			pull_end = int(snapshot.at)+int(Contract.catalog.timing.rod_pull_ms)
	if game.terrain.visual_time()>=pull_end:
		finish()
		return false
	return true


func consumes(event: InputEvent) -> bool:
	if not hauling():
		return false
	if event is InputEventMouseButton:
		return event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT,MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]
	return event is InputEventKey and event.physical_keycode>=KEY_0 and event.physical_keycode<=KEY_9


func finish(caught := false, haul = null) -> void:
	meter.hide()
	power.hide()
	pulling = caught and slot>=0
	own_haul = {}
	if pulling:
		held_since = -1
		pending = 0
		if haul!=null:
			own_haul = haul
			_splash(haul.start)
		pull_end = int(own_haul.get("at",game.terrain.visual_time()))+int(Contract.catalog.timing.rod_pull_ms)
	else:
		slot = -1
	float_position = Vector3.INF
	line.clear()
	bite = 0


func _send(op: String, ms := 0) -> void:
	game.connection.send({"t":"fish","op":op,"ms":ms})


func cancel() -> void:
	if held_since>=0 or not line.is_empty() or pending or pulling:
		_send("reel")
	game.hands.stop_cast()
	held_since = -1
	pending = 0
	finish()


func reel() -> void:
	if hauling():
		return
	if line.is_empty() or bite>0 or locked() or not float_position.is_finite():
		cancel()
		return
	_send("reel")
	game.hands.stop_cast()
	pulling = true
	var now: int = game.terrain.visual_time()
	own_haul = {"empty":true,"at":now,"from":float_position}
	pull_end = now+int(Contract.catalog.timing.rod_pull_ms)
	line.clear()
	float_position = Vector3.INF
	pending = 0


func enabled() -> bool:
	return game.bag.hand()==Contract.catalog.ids.rod and not game.bag.injured and game.focused and not game.bag.opened and not game.dialog.visible and not game.chat.writing and not game.atlas.visible


func press() -> void:
	if hauling() or not enabled():
		return
	if bite>0:
		var elapsed := Time.get_ticks_msec()-signal_at
		if not struck and elapsed<=1000:
			struck = true
			game.connection.send({"t":"fish","op":"hook","ms":elapsed,"bite":bite})
		return
	if not line.is_empty() or pending:
		reel()
		return
	if held_since<0:
		slot = game.bag.selected
		held_since = Time.get_ticks_msec()
		_send("hold")


# The server receives the equivalent charge in its 500..3000 ms range.
static func charge_ms(elapsed: int) -> int:
	if elapsed<500:
		return elapsed
	return 3000-absi((elapsed-500)%5000-2500)


func release() -> void:
	if held_since<0:
		return
	if not enabled() or game.bag.selected!=slot:
		cancel()
		return
	var ms := charge_ms(Time.get_ticks_msec()-held_since)
	power.hide()
	held_since = -1
	game._sync_look()
	game.hands.stroke("cast" if ms>=500 else "swing")
	_send("release",ms)
	if ms>=500:
		pending = Time.get_ticks_msec()+1200


func _rig(id: String) -> MeshInstance3D:
	if rigs.has(id):
		return rigs[id]
	var wire := MeshInstance3D.new()
	wire.mesh = ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color("ead9ae")
	wire.material_override = material
	wire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wire)
	var source := preload("res://world/models/105.glb").instantiate()
	var bob := source.find_child("Schwimmer",true,false) as MeshInstance3D
	bob.get_parent().remove_child(bob)
	source.free()
	wire.add_child(bob)
	bob.scale = Vector3.ONE*1.35
	rigs[id] = wire
	return wire


func _tip(id: String, wrist) -> Vector3:
	var tip: Vector3 = wrist.prop.global_transform*wrist.ROD_TIP
	if id==game.player_id:
		# Match the separate field of view of the hand camera.
		var camera: Camera3D = game.hands.camera
		var point := camera.unproject_position(tip)/Vector2(game.hands.view.size)
		tip = game.eyes.project_position(point*get_viewport().get_visible_rect().size,1.1)
	return tip


func _draw_line(id: String, tip: Vector3, cast: Dictionary, now: int) -> void:
	var start := Vector3(cast.start[0],cast.start[1],cast.start[2])
	var end := Vector3(cast.end[0],cast.end[1],cast.end[2])
	var k := clampf(float(now-cast.thrown)/maxf(1,cast.landed-cast.thrown),0,1)
	var pos := start.lerp(end,k)+Vector3.UP*float(cast.arc)*k*(1.0-k)
	pos = tip.lerp(pos,smoothstep(0,0.2,k))
	if k==1 and cast.water:
		pos.y += 0.025*sin(now*0.004)
		var dip: bool = bite>0 and Time.get_ticks_msec()-signal_at<=1000 if id==game.player_id else cast.get("bite",0)>0
		if dip:
			pos.y -= 0.28
	if id==game.player_id:
		float_position = pos
	_wire(_rig(id),tip,pos,0.52)


func _wire(wire: MeshInstance3D, tip: Vector3, pos: Vector3, slack: float) -> void:
	var bob := wire.get_child(0) as MeshInstance3D
	bob.position = pos-bob.basis*bob.get_aabb().get_center()
	var mesh := wire.mesh as ImmediateMesh
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for i in 13:
		var u := i/12.0
		mesh.surface_add_vertex(tip.lerp(pos,u)+Vector3.DOWN*slack*u*(1-u))
	mesh.surface_end()


func _draw_haul(id: String, wrist, haul: Dictionary, t: float) -> void:
	var wire := _rig(id)
	if haul.get("empty",false):
		var tip := _tip(id,wrist)
		var start: Vector3 = haul.from
		var progress := smoothstep(0.0,1.0,t)
		var height := clampf(start.distance_to(tip)*0.1,0.22,1.35)
		var bob := start.lerp(tip,progress)+Vector3.UP*height*sin(PI*progress)
		_wire(wire,tip,bob,0.52*(1.0-progress))
		return
	if wire.get_child_count()==1:
		wire.add_child(wrist.MODELS[int(haul.item)].instantiate())
	var fish := wire.get_child(1) as Node3D
	var start := Vector3(haul.start[0],haul.start[1],haul.start[2])
	var target: Vector3 = wrist.global_position
	if id==game.player_id:
		target = game.eyes.global_transform*Vector3(0.18,-0.23,-1.05)
	if haul.drop_id!=null:
		var drop: Node3D = game.drops.sprites[haul.drop_id]
		target = drop.position
		drop.hide()
		hidden_drops.append(drop)
	var k := smoothstep(0.04,0.97,t)
	var height := clampf(start.distance_to(target)*0.13,0.78,1.8)
	var pos := start.lerp(target,k)+Vector3.UP*height*sin(PI*k)
	var direction := target-start
	fish.position = pos
	fish.rotation = Vector3(0.22*sin(t*24),atan2(direction.x,direction.z),0.38-0.65*k+0.16*sin(t*33))
	if haul.drop_id==null:
		fish.scale = Vector3.ONE*(1.0-smoothstep(0.87,1.0,t))
	_wire(wire,_tip(id,wrist),pos+Vector3.UP*0.105,0.52*(1.0-smoothstep(0,0.18,t)))


func update() -> void:
	var now := Time.get_ticks_msec()
	if slot>=0 and (not enabled() or slot!=game.bag.selected):
		cancel()
	if pending and now>pending:
		pending = 0
	power.visible = held_since>=0 and now-held_since>=500
	if power.visible:
		power.value = charge_ms(now-held_since)-500
	var player: Dictionary = game.players[game.player_id]
	var cast = player.get("line")
	game.hands.rod_lift = 0.0
	if hauling() and not own_haul.is_empty() and Prefs.values.motion:
		var t: float = float(game.terrain.visual_time()-own_haul.at)/Contract.catalog.timing.rod_pull_ms
		game.hands.rod_lift = game.hands.wrist.pull_lift(clampf(t,0,1))
	line = cast.duplicate() if cast!=null and not pulling and slot>=0 else {}
	var was_playing := locked()
	meter.show_round(line.get("fight"))
	if locked() and not was_playing:
		game.notice(tr("fishing.reel"))
		steer(Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
	var event := int(line.get("bite",0))
	if event!=bite:
		bite = event
		if bite:
			signal_at = now
			struck = false
			_splash(line.end)
	if bite and not struck and now-signal_at<=1000:
		game.notice(tr("fishing.bite"))
		game.hint_until = signal_at+1000
	if not line.is_empty():
		if pending and game.hands.action=="cast":
			# Align the predicted wind-up with the server's release point once.
			var elapsed: int = game.terrain.visual_time()-int(line.thrown)+int(Contract.catalog.timing.rod_cast_ms*0.5)
			game.hands.started = now-maxi(0,elapsed)
		pending = 0
		if not line.water and game.terrain.visual_time()>=line.landed:
			game.notice(tr("fishing.dry"))
	# Wait for both the first-person hand and the other players' arms to move.
	_draw_rigs.call_deferred()


func _draw_rigs() -> void:
	var now: int = game.terrain.visual_time()
	var active := {}
	for drop in hidden_drops:
		if is_instance_valid(drop):
			drop.show()
	hidden_drops.clear()
	for id in game.players:
		var player: Dictionary = game.players[id]
		var own: bool = id==game.player_id
		if not own and not game.figures.has(id):
			continue
		var wrist = game.hands.wrist if own else game.figures[id].carried
		if wrist.current!=Contract.catalog.ids.rod:
			continue
		var cast = line if own else player.get("line")
		var haul = (own_haul if not own_haul.is_empty() else null) if own else player.get("haul")
		if cast and now>=cast.thrown:
			active[id] = true
			_draw_line(id,_tip(id,wrist),cast,now)
		elif haul!=null and (not own or pulling) and Prefs.values.motion:
			var t: float = float(now-haul.at)/Contract.catalog.timing.rod_pull_ms
			if t<1 and (haul.get("empty",false) or haul.drop_id==null or game.drops.sprites.has(haul.drop_id)):
				active[id] = true
				_draw_haul(id,wrist,haul,maxf(0,t))
		if wrist.extend_line(active.has(id)) and own:
			game.hands.view.render_target_update_mode = SubViewport.UPDATE_ONCE
	for id in rigs.keys():
		if not active.has(id):
			rigs[id].hide()
			rigs[id].queue_free()
			rigs.erase(id)


func _splash(point: Array) -> void:
	var surface := Vector3(point[0],point[1],point[2])
	game.sound.emit_at("bobber",surface,0.68)
	if not Prefs.values.motion:
		return
	var spray := CPUParticles3D.new()
	var drop := BoxMesh.new()
	drop.size = Vector3(0.048,0.082,0.048)
	var tint := StandardMaterial3D.new()
	tint.albedo_color = Color("a3eaff")
	tint.emission_enabled = true
	tint.emission = Color("386373")
	drop.material = tint
	spray.mesh = drop
	spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spray.emitting = false
	spray.one_shot = true
	spray.amount = 22
	spray.explosiveness = 0.91
	spray.lifetime = 0.62
	spray.direction = Vector3.UP
	spray.spread = 42
	spray.initial_velocity_min = 1.7
	spray.initial_velocity_max = 3.25
	spray.gravity = Vector3.DOWN*11.5
	spray.scale_amount_min = 0.45
	spray.scale_amount_max = 1.18
	spray.finished.connect(spray.queue_free)
	add_child(spray)
	spray.global_position = surface+Vector3.UP*0.035
	spray.emitting = true
