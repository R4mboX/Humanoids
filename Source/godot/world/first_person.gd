extends TextureRect
## A small separate depth buffer keeps the wrist clear of nearby terrain.
## The transparent result is below all HUD text, menus and the hotbar.

signal stroke_phase(kind: String, impact_now: bool)

const SLEEVE = preload("res://world/models/sleeve.glb")
var game
var view := SubViewport.new()
var camera := Camera3D.new()
var wrist := preload("res://world/held.gd").new()
var sleeve: Node3D
var support := Node3D.new()
var left: Node3D
var cuff: Node3D
var phase := 0.0
var rod_lift := 0.0
var sun := DirectionalLight3D.new()
var warning := AudioStreamPlayer.new()
var droplets := []
var impact := Vector3.ZERO
var splashed := -1
var started := -1
var action := ""
var contact := false
var delayed_pain := false
var last_point := Vector3.ZERO
var amplitude := 0.0
var stride := 0.0
var swimming := 0.0
var last_size := Vector2.ZERO
var last_pose := []
var motion := true
var swapped := -1
var next_id := -1
var old_pose: Transform3D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.world_3d = World3D.new()
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(view)
	texture = view.get_texture()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.TRANSPARENT
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_energy = 0.72
	env.ambient_light_color = Color("ffe6dd")
	view.world_3d.environment = env
	camera.near = 0.025
	camera.far = 3.0
	view.add_child(camera)
	sun.rotation_degrees = Vector3(-32,-42,0)
	sun.light_energy = 0.8
	view.add_child(sun)
	view.add_child(wrist)
	sleeve = SLEEVE.instantiate()
	view.add_child(sleeve)
	view.add_child(support)
	support.hide()
	left = wrist.FINGERS.instantiate()
	cuff = SLEEVE.instantiate()
	support.add_child(left)
	support.add_child(cuff)
	var cube := BoxMesh.new()
	var red := StandardMaterial3D.new()
	red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	red.albedo_color = Color("cd3d44")
	cube.material = red
	for i in 12:
		var dot := MeshInstance3D.new()
		dot.mesh = cube
		dot.hide()
		view.add_child(dot)
		droplets.append(dot)
	warning.bus = "effects"
	warning.stream = _sound()
	add_child(warning)
	hide()


func _sound() -> AudioStreamWAV:
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = 22050
	var samples := PackedByteArray()
	samples.resize(9702)
	var rng := RandomNumberGenerator.new()
	rng.seed = 225
	var prev := 0.0
	for i in 4851:
		var t := i/22050.0
		var value := rng.randf_range(-1,1)
		var chirp := sin(TAU*(995.0-1840.0*t)*t)
		var envelope := minf(1,t*150)*exp(-17*t)
		samples.encode_s16(i*2,roundi(((value-prev)*0.43+chirp*0.52)*envelope*12400))
		prev = value
	wave.data = samples
	return wave


func reset() -> void:
	hide()
	next_id = -1
	last_size = Vector2.ZERO
	amplitude = 0.0
	swimming = 0.0
	started = -1
	swapped = -1
	splashed = -1
	delayed_pain = false
	last_pose.clear()
	for dot in droplets:
		dot.hide()


func stroke(kind: String) -> void:
	if started>=0 and kind!="cast":
		return
	action = kind
	stroke_phase.emit(action,false)
	contact = false
	started = Time.get_ticks_msec()


func injury() -> void:
	if started>=0 and not contact:
		delayed_pain = true
	else:
		_splash()


func _splash() -> void:
	delayed_pain = false
	warning.play()
	splashed = Time.get_ticks_msec()
	impact = wrist.transform * Vector3(0,0.06,-0.1)


func _particles(now: float) -> void:
	if splashed<0:
		return
	var t := (now-splashed)/340.0
	for i in droplets.size():
		var dot: MeshInstance3D = droplets[i]
		dot.visible = t<1 and (motion or i<4)
		var force := 1.0 if motion else 0.3
		dot.position = impact+Vector3(sin(i*4)*0.18,0.14+(i%5)*0.054-0.36*t,cos(i*3)*0.1)*t*force
		dot.scale = Vector3.ONE*(0.012+(i%3)*0.004)*maxf(0.001,1-t)
	if t>=1:
		splashed = -1


func stop_cast() -> void:
	if action=="cast":
		started = -1
	rod_lift = 0.0


func _grip(id: int, now: float) -> void:
	if id!=next_id:
		stop_cast()
		next_id = id
		swapped = -1
		if motion and not last_pose.is_empty():
			swapped = int(now)
			old_pose = wrist.transform
		wrist.equip(id)
	if swapped>=0 and now-swapped>=110:
		swapped = -1


func _stroke_weights(tool: Dictionary, now: float) -> Vector3:
	phase = 0.0
	if started<0:
		return Vector3.ZERO
	var casting := action=="cast"
	var duration: float = Contract.catalog.timing.rod_cast_ms if casting else tool.get("duration",330)
	var t := clampf((now-started)/duration,0,1)
	var windup: float = 0.30 if casting else tool.get("windup",0.30)
	var strike: float = 0.50 if casting else tool.get("contact",0.56)
	var follow: float = 0.67 if casting else tool.get("follow",0.68)
	if not contact and t>=strike:
		contact = true
		stroke_phase.emit(action,true)
		t = strike
	elif t>=1:
		started = -1
	phase = t
	var down := smoothstep(windup,strike,t)
	var through := smoothstep(strike,follow,t)
	var force := 1.0 if motion else 0.13
	if action in ["collect","harvest","pickup"]:
		# Reach out and fold the wrist back in as the item is picked up.
		var reach := down-smoothstep(strike,1,t)
		return Vector3(-0.14*reach,0.64*reach,0.18*through*(1.0-t))*force
	if action not in ["mine","cast"]:
		force *= 0.45 if action=="build" else 0.36
	if tool.is_empty():
		return Vector3(smoothstep(0,windup,t)-down+0.17*(through-smoothstep(follow,0.94,t)),down-smoothstep(strike,1,t),0)*force
	return Vector3(smoothstep(0,windup,t)-down,down-through,through-smoothstep(follow,1,t))*force


# Monotone tangents carry the arm through contact without stopping there.
func _curve(keys: Array, times: Array, k: int, t: float, axis: int) -> float:
	var value := lerpf(keys[k][axis],keys[k+1][axis],smoothstep(0,1,t))
	if k==1 or k==2:
		var a: float = (keys[2][axis]-keys[1][axis])/(times[2]-times[1])
		var b: float = (keys[3][axis]-keys[2][axis])/(times[3]-times[2])
		if a*b>0:
			var tangent := t*t*(t-1) if k==1 else t*(1-t)*(1-t)
			value += 2*a*b/(a+b)*(times[k+1]-times[k])*tangent
	return value


const GRIP := Vector3(-0.825,0.06,0.035)


func _tool_pose(hold: Dictionary, weights: Vector3, aspect: float) -> void:
	var times := [0.0,hold.windup,hold.contact,hold.follow,1.0]
	var k := 0
	while k<3 and phase>times[k+1]:
		k += 1
	var t := inverse_lerp(times[k],times[k+1],phase)
	var arc := pow(sin(PI*t),2)
	var force := (1.0 if motion else 0.13) if action=="mine" else 0.0
	if Contract.tool_base(wrist.current)==Contract.catalog.ids.sword:
		var start := Vector3(0.245,0.563,0.494+deg_to_rad(40))
		var angles := [start,Vector3(0.105,0.47,0.805+0.69*deg_to_rad(40)),Vector3(0.198,0.321,0.161),Vector3(0.188,0.209,-0.064),start]
		var arm := start
		for i in 3:
			arm[i] = lerpf(start[i],_curve(angles,times,k,t-0.066*arc if i==2 else t,i),force)
		if k==3:
			arm.x += 0.123*arc*force
		var elbow := Vector3(0.55,-0.34,-0.215)+Basis.from_euler(Vector3(-arm.y,-arm.x,0))*Vector3.FORWARD*0.655
		var fore := Basis.from_euler(Vector3(arm.z,0.57,0.022))
		wrist.position = elbow+fore*Vector3.FORWARD*0.73
		wrist.basis = fore*Basis.from_euler(GRIP)
		return
	var poses: Dictionary = hold.view
	var keys := [poses.rest,poses.lift,poses.contact,poses.follow,poses.rest]
	var pose := PackedFloat32Array(poses.rest)
	for i in 6:
		if action=="mine":
			pose[i] = lerpf(pose[i],_curve(keys,times,k,t,i),force)
		else:
			pose[i] += (poses.lift[i]-poses.rest[i])*weights.x+(poses.contact[i]-poses.rest[i])*weights.y+(poses.follow[i]-poses.rest[i])*weights.z
	var reach := weights.y+weights.z
	var width := clampf(aspect,1.4,2.18)
	pose[0] += (width-16.0/9)*(0.25-0.28*reach)-maxf(0,16.0/9-width)*0.15*weights.x
	wrist.position = Vector3(pose[0],pose[1],pose[2])
	wrist.rotation = Vector3(pose[3],pose[4],pose[5])
	if wrist.current==Contract.catalog.ids.rod and rod_lift>0:
		wrist.position += Vector3(0.055,0.12,0.105)*rod_lift
		wrist.rotation.x += 0.32*rod_lift
	elif hold.get("crossbar",false):
		if k==2:
			wrist.position.y += 0.035*arc*force
	elif k==1:
		wrist.position += Vector3(0,0.026,-0.04)*arc*force
	elif k==3:
		wrist.position += Vector3(0.058,-0.04,0.037)*arc*force


func _support_hand(reach: float) -> void:
	var axis := wrist.basis
	var across := Vector3(0.28,0.68,-0.62)
	var roll := atan2(across.dot(axis.x),-across.dot(axis.y))
	var grip := axis*Basis(Vector3.BACK,roll)*Basis(Vector3.RIGHT,-PI/2)
	left.position = wrist.transform*Vector3(0,0,-0.355)
	left.basis = grip*Basis.from_scale(Vector3(-0.92,0.94,0.92))
	cuff.position = left.position+grip*Vector3(-0.025,0,0.033)
	var aim := Vector3(-0.225+0.25*reach,-0.81,-0.525)-cuff.position
	var pitch := atan2(-aim.y,Vector2(aim.x,aim.z).length())
	cuff.basis = Basis.from_euler(Vector3(pitch,atan2(aim.x,aim.z),-0.18))*Basis.from_scale(Vector3(-1,1,1.48))


func _free_pose(weights: Vector3, aspect: float, bite: float) -> void:
	var lift := weights.x
	var reach := weights.y
	var edge := minf(0.76,aspect*0.337)
	wrist.position = Vector3(edge*(1+0.05*lift-0.54*reach)+(0.07 if wrist.current else 0.0)*reach,
			-0.29+0.48*lift+0.05*reach,-1.02+0.04*lift-0.035*reach)
	var angles := Vector3(0.49+0.65*lift-0.32*reach,0.31-0.19*lift+0.36*reach,-0.21+0.48*lift-0.52*reach)
	if bite>0:
		wrist.position.x = lerpf(wrist.position.x,0.075,bite)
		wrist.position += Vector3(0,0.045,0.385)*bite
		angles += Vector3(-0.4,0.53,0.48)*bite
	wrist.basis = Basis.from_euler(angles,EULER_ORDER_XYZ)


func update_hand(delta: float, now: float) -> void:
	motion = Prefs.values.motion
	visible = not game.bag.opened and not game.dialog.visible and not game.atlas.visible
	if not visible:
		started = -1
		if delayed_pain:
			_splash()
		last_pose.clear()
		return
	var point: Vector3 = game.eyes.position
	var pace := Vector2(point.x-last_point.x,point.z-last_point.z).length()/maxf(0.001,delta)
	last_point = point
	var pos: Array = game.body.p
	var water: bool = game.block(Vector3i(floori(pos[0]),floori(pos[1])+1,floori(pos[2])))==Contract.catalog.ids.water
	if pace>12 or (not water and not game.body.ground):
		pace = 0
	swimming = lerpf(swimming,1.0 if water and motion else 0.0,1.0-exp(-8*delta))
	if swimming<0.001 or not motion:
		swimming = 0.0
	amplitude = lerpf(amplitude,minf(1,pace/4),1.0-exp(-10*delta))
	if not motion or amplitude<0.0001:
		amplitude = 0
	stride = fmod(stride+minf(10,pace*1.8)*delta,TAU)
	var bob := -cos(stride*2.0)*0.009*amplitude
	_grip(game.bag.hand(),now)
	var hold: Dictionary = Contract.grips.get(str(wrist.current),{})
	var aspect := size.x/maxf(1,size.y)
	if last_size!=size:
		view.size = Vector2i((size*minf(1,1600.0/size.x)).ceil())
		last_size = size
		last_pose.clear()
	camera.fov = rad_to_deg(2*atan(tan(deg_to_rad(27))/minf(1,aspect/1.4)))
	var aim = game.aim
	if not aim.mining.is_empty() and aim.sent==aim.hits and aim.hits<aim.required and started<0:
		stroke("mine")
	var weights := _stroke_weights(hold,now)
	var bite := 0.0
	if not aim.eating.is_empty() and aim.duration>0:
		var phase := clampf((now-aim.start)/aim.duration,0,1)
		bite = smoothstep(0,0.38,phase)*(1-smoothstep(0.68,1,phase))
		bite *= 1-0.085*pow(sin(TAU*smoothstep(0.38,0.68,phase)),2) if motion else 0.25
	if wrist.current==101:
		wrist.position = Vector3(minf(0.65,aspect*0.23),-0.225,-1.0)+Vector3(-0.15,0,-0.16)*weights.y
		wrist.rotation = Vector3(-0.17+0.29*weights.x-0.42*weights.y,0.54,0.145)
	elif hold.is_empty():
		_free_pose(weights,aspect,bite)
	else:
		_tool_pose(hold,weights,aspect)
	var free := 1.0-maxf(bite,clampf(weights.length(),0,1))
	var stroke_x := sin(stride)*amplitude*free
	wrist.position.y += bob*free
	wrist.position.x += stroke_x*0.016
	if swimming>0.0:
		wrist.position += swimming*free*Vector3(0.055*stroke_x,-0.043+0.035*amplitude*cos(stride),-0.084*stroke_x)
	if action in ["collect","pickup","harvest"] and started>=0:
		wrist.position += Vector3(0,-0.13,-0.097)*weights.y
	if swapped>=0:
		var mid := Transform3D(Basis.from_euler(Vector3(-0.17,0.4,-0.12)),Vector3(0.47,-0.255,-1.145))
		var elapsed := now-swapped
		wrist.transform = old_pose.interpolate_with(mid,smoothstep(0,45,elapsed)) if elapsed<45 else mid.interpolate_with(wrist.transform,smoothstep(45,110,elapsed))
	sleeve.position = wrist.transform*Vector3(0.025,0,0.033)
	sleeve.rotation = Vector3(0.56+0.13*weights.x-0.152*(weights.y+weights.z),0.57+0.324*(weights.y+weights.z),0.37*wrist.rotation.z)
	if Contract.tool_base(wrist.current)==Contract.catalog.ids.sword:
		sleeve.basis = wrist.basis*Basis.from_euler(GRIP).transposed()
	support.visible = hold.get("crossbar",false)
	if support.visible:
		_support_hand(weights.y+weights.z)
	if contact and delayed_pain:
		_splash()
	_particles(now)
	var pose := [wrist.transform,sleeve.transform,cuff.transform,wrist.current,splashed]
	if pose!=last_pose or splashed>=0 or wrist.current==101:
		last_pose = pose
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
