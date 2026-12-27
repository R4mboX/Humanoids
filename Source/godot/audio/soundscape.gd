extends Node3D
## A session owns all positional audio. No sound source survives a world change.
const LIMIT := 18
const GRANITE := ["granit1","granit2","granit3","granit4"]
const CHOPS := ["kernholz1","kernholz2","kernholz3","kernholz4"]
const NEIGHBORS := [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]
var game
var pool := []
var loops := {}
var gains := {}
var tracks := {}
var forest := 0.0
var cave := false
var sheltered := false
var stream_distance := INF
var wind_angle := 0.0
var bank := Vector3.ZERO
var probe := 0.0
var call_in := 9.0
var eaten := ""
var stone := 0
var chop := 0
var axe_swing := false
var missed := false
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	game = get_parent()
	Sound.scene = "joining"
	for i in LIMIT:
		var voice := AudioStreamPlayer3D.new()
		add_child(voice)
		pool.append(voice)
	for key in ["wind","rustle","rain","brook"]:
		var p := AudioStreamPlayer3D.new()
		p.bus = "ambient"
		p.unit_size = 5.0
		p.volume_db = -80
		p.stream = Sound.effect(key)
		add_child(p)
		loops[key] = p
		gains[key] = 0.0


func _exit_tree() -> void:
	Sound.scene = "menu"


func tree_fall(point: Vector3, elapsed: float) -> void:
	if game.eyes.position.distance_squared_to(point)<24.0*24.0:
		emit_at("tree_fall",point,0.86,false,elapsed)


func emit_at(key: String, where: Vector3, level: float, ambient := false, elapsed := 0.0) -> void:
	if not Sound.audible or (Prefs.values.ambient if ambient else Prefs.values.effects)==0:
		return
	var player: AudioStreamPlayer3D
	for voice in pool:
		if not voice.playing:
			player = voice
			break
	if not player:
		return
	player.stream = Sound.effect(key)
	player.bus = "ambient" if ambient else "effects"
	player.unit_size = 5.0 if ambient else 2.3
	if key=="bobber":
		player.unit_size = 12.0
	player.max_distance = 56.0 if ambient else 24.0
	if key=="bobber":
		player.max_distance = 48.0
	var pitch := 1.0 if key in CHOPS or key in GRANITE else rng.randf_range(0.935,1.065)
	player.pitch_scale = 1.0 if key=="tree_fall" else pitch*(0.72 if game.weather.depth>0.6 else 1.0)
	player.max_db = linear_to_db(level)
	player.volume_db = linear_to_db(level)
	player.global_position = where
	player.play(elapsed)


func _material(id: int) -> String:
	match id:
		1,8,18,130: return "stone"
		3: return "grass"
		4,6: return "sand"
		5: return "splash"
		17: return "snow"
		30,31,85,129: return "wood"
		_: return "earth"


func stroke(action: String, contact: bool) -> void:
	if action not in ["mine","build"]:
		return
	var aim: Dictionary = game.aim.hit
	var eye: Vector3 = game.eyes.position
	if not contact:
		axe_swing = action=="mine" and Contract.tool_base(game.bag.hand())==Contract.catalog.ids.axe
		missed = aim.is_empty()
		if action=="build":
			emit_at("swish",eye-game.eyes.global_basis.z,0.12)
		elif Contract.items[game.bag.hand()].get("swing_sound",false):
			emit_at("swish",eye-game.eyes.global_basis.z,0.06)
	elif not missed and not aim.is_empty():
		if axe_swing and aim.has("target") and aim.tree.kind==0:
			# A fallen log can be several blocks away from the original root cell.
			var point: Vector3 = eye-game.eyes.global_basis.z*aim.distance
			emit_at(CHOPS[chop],point,0.61)
			chop = (chop+1)%CHOPS.size()
			return
		var key := _material(int(aim.block))
		if action=="mine" and aim.block in [Contract.catalog.ids.rock,Contract.catalog.ids.coal_ore] and Contract.tool_base(game.bag.hand())==Contract.catalog.ids.pick:
			key = GRANITE[stone]
			stone = (stone+1)%GRANITE.size()
		elif aim.has("target"):
			key = "wood"
		emit_at(key,Vector3(aim.cell)+Vector3.ONE*0.5,0.39)


func _walk(id: String, p: Vector3, ground: bool, slow: bool, work: String, started: int, hand := 0) -> void:
	var record: Dictionary = tracks.get(id,{"p":p,"stride":0.0,"start":started})
	var step := Vector2(p.x-record.p.x,p.z-record.p.z).length()
	var foot := Vector3i((p+Vector3.UP*0.15).floor())
	var wet: bool = game.block(foot)==5
	if step>3.5 or not (wet or ground):
		record.stride = 0.0
	else:
		record.stride += step
	if record.stride>=(1.9 if wet else 1.27):
		var key := "splash" if wet else _material(game.block(Vector3i((p-Vector3.UP*0.08).floor())))
		emit_at(key,p+Vector3.UP*0.12,0.072 if slow else 0.16)
		record.stride = 0.0
	if record.start!=started and work in ["mine","swing","eat"]:
		if work=="eat":
			emit_at("bite",p+Vector3.UP,0.15)
		elif Contract.items[hand].get("swing_sound",false):
			emit_at("swish",p+Vector3.UP,0.075)
	record.start = started
	record.p = p
	tracks[id] = record


func _events() -> void:
	var p: Array = game.body.p
	_walk(game.player_id,Vector3(p[0],p[1],p[2]),game.body.ground,Input.is_action_pressed("sneak"),"",0)
	for id in game.figures:
		var figure = game.figures[id]
		var actor: Dictionary = figure.actor
		if figure.visible and not actor.is_empty() and game.eyes.position.distance_squared_to(figure.position)<576:
			_walk(id,figure.position,actor.body.ground,actor.slow,actor.work,int(actor.started),int(actor.hand))
	for id in tracks.keys():
		if not game.players.has(id):
			tracks.erase(id)
	var aim = game.aim
	if not aim.eating.is_empty() and aim.eating!=eaten and aim.duration>0 and Time.get_ticks_msec()-aim.start>aim.duration*0.42:
		eaten = aim.eating
		emit_at("bite",game.eyes.position-game.eyes.global_basis.z*0.4,0.26)


func _survey(eye: Vector3) -> void:
	var light = game.terrain.light
	var x := floori(eye.x)
	var z := floori(eye.z)
	sheltered = light.roof_at(x,z)>eye.y
	var deep := 0
	for d in NEIGHBORS:
		if light.roof_at(x+d.x,z+d.y)>eye.y+4.0:
			deep += 1
	cave = sheltered and deep>=4
	var center := Vector2i(x>>4,z>>4)
	var count := 0
	for d in [Vector2i.ZERO]+game.terrain.NEIGHBORS:
		for crown: Vector4 in light.foliage.get(center+d,[]):
			if Vector2(eye.x-crown.x,eye.z-crown.z).length_squared()<196:
				count += 1
	forest = clampf(count/9.0,0.0,1.0)
	stream_distance = INF
	for j in range(z-10,z+11,2):
		for i in range(x-10,x+11,2):
			var top: float = light.rain_floor(i,j)
			if top<=0 or top<=light.roof_at(i,j):
				continue
			var p := Vector3(i+0.5,top,j+0.5)
			var distance := p.distance_to(eye)
			if distance<stream_distance:
				stream_distance = distance
				bank = p


func _loop(key: String, where: Vector3, target: float, delta: float) -> void:
	var p: AudioStreamPlayer3D = loops[key]
	var weight := 1.0-exp(-delta*2.4)
	var gain := lerpf(gains[key],target,weight)
	gains[key] = gain
	if gain<0.0004:
		if p.playing:
			p.stop()
		return
	p.volume_db = linear_to_db(gain)
	p.pitch_scale = lerpf(1.0,0.56,game.weather.depth)
	if not p.playing or key!="brook":
		p.global_position = where
	else:
		p.global_position = p.global_position.lerp(where,weight)
	if not p.playing:
		p.play()


func _wind(eye: Vector3, velocity: Vector2, outside: float, delta: float) -> void:
	# Smooth changes in weather, never the displacement of the listener.
	# Keep the last bearing in calm air rather than moving into the camera.
	var strength := velocity.length()
	if strength>0.001:
		var weight := 1.0-exp(-delta*2.4) if loops.wind.playing else 1.0
		wind_angle = lerp_angle(wind_angle,velocity.angle(),weight)
	var offset := Vector3(cos(wind_angle),0,sin(wind_angle))*3.0
	_loop("wind",eye-offset,(0.046+0.21*strength)*outside,delta)


func update(delta: float) -> void:
	var eye: Vector3 = game.eyes.position
	var w = game.weather
	probe -= delta
	if probe<=0.0:
		_survey(eye)
		probe = 0.44
		Sound.mood(w,cave)
	if not Sound.audible:
		tracks.clear()
		return
	_events()
	var outside: float = (0.03 if cave else 0.25 if sheltered else 1.0)*(1.0-0.8*w.depth)
	var wind: float = w.wind.length()
	_wind(eye,w.wind,outside,delta)
	_loop("rustle",eye+Vector3.UP*4,forest*(0.059+wind*0.13)*outside,delta)
	_loop("rain",eye+Vector3.UP*2,w.rain*outside*(0.04 if w.snow else 0.39),delta)
	_loop("brook",bank,0.22*outside*(1.0-smoothstep(3,12,stream_distance)),delta)
	call_in -= delta
	if call_in<=0:
		var night: bool = w.sun<0
		call_in = rng.randf_range(19,54) if cave or night else rng.randf_range(7,22)
		if w.depth>0.3 or w.storm or (sheltered and not cave):
			return
		var point := eye+Vector3(rng.randf_range(9,18),rng.randf_range(2,5),0).rotated(Vector3.UP,rng.randf()*TAU)
		if cave or night:
			emit_at("echo" if cave or rng.randf()<0.45 else "owl",point,0.083,true)
		elif w.season!=3 and w.rain<0.47:
			emit_at("blackbird",point,0.074+forest*0.082,true)
