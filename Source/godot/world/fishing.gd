extends Node3D
## The server sends the clipped trajectory. Both views use the same flight clock.
var meter := preload("res://ui/fishing_meter.gd").new()
var game
var held_since := -1
var slot := -1
var rigs := {}
var line: Dictionary = {}
var pending := 0
var bite := 0
var signal_at := 0
var struck := false


func _ready() -> void:
	game = get_parent()
	game.get_node("Hud").add_child(meter)


func _exit_tree() -> void:
	if is_instance_valid(meter):
		meter.queue_free()


func locked() -> bool:
	return meter.visible


func steer(up: bool) -> void:
	game.connection.send({"t":"fish","op":"raise" if up else "lower","ms":0,"bite":int(line.thrown)})


func finish() -> void:
	meter.hide()
	slot = -1
	line.clear()
	bite = 0


func _send(op: String, ms := 0) -> void:
	game.connection.send({"t":"fish","op":op,"ms":ms})


func cancel() -> void:
	if held_since>=0 or not line.is_empty() or pending:
		_send("reel")
	held_since = -1
	pending = 0
	finish()


func enabled() -> bool:
	return game.bag.hand()==Contract.catalog.ids.rod and not game.bag.injured and game.focused and not game.bag.opened and not game.dialog.visible and not game.chat.writing and not game.atlas.visible


func press() -> void:
	if not enabled():
		return
	if bite>0:
		var elapsed := Time.get_ticks_msec()-signal_at
		if not struck and elapsed<=1000:
			struck = true
			game.connection.send({"t":"fish","op":"hook","ms":elapsed,"bite":bite})
		return
	if not line.is_empty() or pending:
		cancel()
		return
	if held_since<0:
		slot = game.bag.selected
		held_since = Time.get_ticks_msec()
		_send("hold")


func release() -> void:
	if held_since<0:
		return
	if not enabled() or game.bag.selected!=slot:
		cancel()
		return
	var ms := clampi(Time.get_ticks_msec()-held_since,0,3000)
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


func _draw_line(id: String, wrist, cast: Dictionary, now: int) -> void:
	var start := Vector3(cast.start[0],cast.start[1],cast.start[2])
	var end := Vector3(cast.end[0],cast.end[1],cast.end[2])
	var tip: Vector3 = wrist.prop.global_transform*wrist.ROD_TIP
	if id==game.player_id:
		# Match the separate field of view of the hand camera.
		var camera: Camera3D = game.hands.camera
		var point := camera.unproject_position(tip)/Vector2(game.hands.view.size)
		tip = game.eyes.project_position(point*get_viewport().get_visible_rect().size,1.1)
	var k := clampf(float(now-cast.thrown)/maxf(1,cast.landed-cast.thrown),0,1)
	var pos := start.lerp(end,k)+Vector3.UP*float(cast.arc)*k*(1.0-k)
	if k==1 and cast.water:
		pos.y += 0.025*sin(now*0.004)
		var dip: bool = bite>0 and Time.get_ticks_msec()-signal_at<=1000 if id==game.player_id else cast.get("bite",0)>0
		if dip:
			pos.y -= 0.28
	var wire := _rig(id)
	var bob := wire.get_child(0) as MeshInstance3D
	bob.position = pos-bob.basis*bob.get_aabb().get_center()
	var mesh := wire.mesh as ImmediateMesh
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for i in 13:
		var u := i/12.0
		mesh.surface_add_vertex(tip.lerp(pos,u)+Vector3.DOWN*0.52*u*(1-u))
	mesh.surface_end()


func update() -> void:
	var now := Time.get_ticks_msec()
	if (held_since>=0 or pending or not line.is_empty()) and (not enabled() or slot!=game.bag.selected):
		cancel()
	if pending and now>pending:
		pending = 0
	if held_since>=0 and now-held_since>=500:
		game.notice("Wurfweite   %d %%"%clampi(roundi(20+(now-held_since-500)*0.032),20,100))
		game.hint_until = now+100
	var active := {}
	for id in game.players:
		var player: Dictionary = game.players[id]
		var own: bool = id==game.player_id
		if not own and not game.figures.has(id):
			continue
		var wrist = game.hands.wrist if own else game.figures[id].carried
		if wrist.current!=Contract.catalog.ids.rod:
			continue
		var cast = player.get("line")
		if own:
			line = cast.duplicate() if cast!=null and enabled() and slot==game.bag.selected else {}
			var was_playing := locked()
			meter.show_round(line.get("fight"))
			if locked() and not was_playing:
				game.notice("Halten ↑   ·   Loslassen ↓   ·   Rechtsklick zum Abbrechen")
				steer(Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
			var event := int(line.get("bite",0))
			if event!=bite:
				bite = event
				if bite:
					signal_at = now
					struck = false
					game.sound.emit_at("splash",game.eyes.position-game.eyes.global_basis.z,0.42)
			if bite and not struck and now-signal_at<=1000:
				game.notice("Biss!   ·   Jetzt klicken")
				game.hint_until = signal_at+1000
			if not line.is_empty():
				pending = 0
				if not line.water and game.terrain.visual_time()>=line.landed:
					game.notice("Der Köder hat kein Wasser getroffen.")
			cast = line if not line.is_empty() else null
		if wrist.extend_line(cast!=null) and own:
			game.hands.last_pose.clear()
		if cast!=null:
			active[id] = true
			_draw_line(id,wrist,cast,game.terrain.visual_time())
	for id in rigs.keys():
		if not active.has(id):
			rigs[id].queue_free()
			rigs.erase(id)
