extends Node3D
## A small, world-anchored volume follows the observer. Particle positions are
## analytical, so a tab resuming after a long pause never has to catch up.

const LIMIT := 540
const PERIOD := 14700
var particles := MultiMesh.new()
var seeds := PackedVector3Array()
var streak := ShaderMaterial.new()
var thunder := AudioStreamPlayer3D.new()
var event := -1
var sound_at := -1
var echo_at := -1
var last_ms := -1
var lightning_at := -1
var delay_ms := 0
var strike := Vector2.ZERO


func _ready() -> void:
	streak.shader = preload("res://world/rain.gdshader")
	streak.render_priority = 2
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = streak
	particles.transform_format = MultiMesh.TRANSFORM_3D
	particles.use_custom_data = true
	particles.mesh = quad
	particles.instance_count = LIMIT
	particles.visible_instance_count = 0
	var batch := MultiMeshInstance3D.new()
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	batch.multimesh = particles
	add_child(batch)
	var rng := RandomNumberGenerator.new()
	rng.seed = 73812
	for i in LIMIT:
		seeds.append(Vector3(rng.randf()*18,rng.randf()*12,rng.randf()*18))
	thunder.stream = _rumble()
	thunder.bus = "ambient"
	thunder.max_polyphony = 2
	thunder.unit_size = 100
	thunder.max_db = -3
	thunder.max_distance = 760
	add_child(thunder)


func update(terrain, weather, camera: Camera3D, now: int) -> float:
	var eye := camera.global_position
	weather.depth = terrain.immersion(eye)
	var snow: bool = weather.snow
	var reduced: bool = not Prefs.values.motion or Prefs.values.resolution<80
	var budget := 304 if snow else LIMIT
	if reduced:
		budget >>= 1
	var count := roundi(budget*sqrt(clampf(weather.rain,0,1)))
	var visible_count := 0
	if count>0 and weather.depth<0.7:
		var tint := Color.WHITE.darkened(0.4*(1.0-weather.light))
		if not snow and weather.sun>0:
			var gold: float = weather.light*(1.0-smoothstep(0.14,0.4,weather.rain))*(1.0-weather.cloud)
			tint = tint.lerp(Color("ffd475"),gold)
		streak.set_shader_parameter("light_tint",tint)
		var t: float = weather.motion_time
		var wind: Vector2 = weather.wind
		var field := Vector2(eye.x,eye.z)-Vector2(weather.drift)
		var front := field.dot(Vector2(0.27,0.19))
		var gust := 0.83+0.36*sin(front)+0.19*sin(front*2.35+1.47)
		var right := camera.global_basis.x
		var base := eye-Vector3(9,5,9)
		var force := smoothstep(0.05,0.88,weather.rain)
		for i in count:
			var seed_value := seeds[i]
			var variant := seed_value.x/18.0
			var speed := 0.78+0.43*variant
			# Integrate the wind once per frame in Weather. Multiplying the
			# current wind by a long session time teleports every drop.
			var drift: Vector2 = weather.drift*(1.18 if snow else 1.0)*speed
			var fall := (1.64 if snow else 14.5)*speed
			var p := seed_value+Vector3(drift.x,-t*fall,drift.y)
			if snow:
				p += Vector3(sin(1.6*t+i),sin(t+2*i)*0.37,cos(t+i))*0.56
			p = base+(p-base).posmodv(Vector3(18,12,18))
			var d := eye.distance_squared_to(p)
			if d<0.3 or d>81:
				continue
			var floor_y: float = terrain.light.rain_floor(floori(p.x),floori(p.z))
			var size := (0.078 if snow else 0.022+0.01*force)*speed
			var h := size if snow else (0.11+0.28*force)*speed
			if floor_y<0 or p.y-h*0.5<floor_y:
				continue
			var slant := -wind*(0.16+0.13*variant)*gust
			var up := camera.global_basis.y if snow else Vector3(slant.x,1,slant.y).normalized()
			var basis := Basis(right*size,up*h,right.cross(up))
			var alpha := smoothstep(0.3,2.4,d)*(1.0-smoothstep(38,81,d))*(0.48+0.52*variant)
			particles.set_instance_transform(visible_count,Transform3D(basis,p))
			particles.set_instance_custom_data(visible_count,Color(float(snow),alpha,0,1))
			visible_count += 1
	particles.visible_instance_count = visible_count
	return _storm(weather,eye,now)


func _power(age: float, rise: float, tail: float) -> float:
	if age<=0:
		return 0.0
	if age<rise:
		return 0.4+0.6*sin(age/rise*PI*0.5)
	return exp(-maxf(0,age-rise-0.033)/tail)


func _storm(weather, eye: Vector3, now: int) -> float:
	var ms := int(weather.region.get("now",0))+now-int(weather.received)
	var previous := last_ms
	last_ms = -1 if weather.region.get("paused",false) else ms
	if weather.region.get("paused",false) or previous<0 or ms<previous or ms-previous>1500:
		# Never play a strike from before joining or from a suspended tab.
		lightning_at = -1
		sound_at = -1
		echo_at = -1
		return 0.0
	var cycle := floori(float(ms)/PERIOD)
	var seed_value := hash(cycle)
	var start := cycle*PERIOD+1800+seed_value%9200
	if previous<start and ms>=start and event!=cycle:
		event = cycle
		var sector: int = weather.horizon.find(maximum_front(weather.horizon))
		var distant: bool = not weather.storm and sector>=0 and weather.horizon[sector]>1.30
		if weather.storm or distant:
			var roll := hash(cycle+871)%10
			weather.bolt = 3 if distant else 0 if roll<6 else 1 if roll<9 else 2
			lightning_at = now-(ms-start)
			if distant:
				strike = Vector2.from_angle(sector*PI*0.25)
			else:
				var here := Vector2(eye.x,eye.z)
				var origin := here.snapped(Vector2(512,512))+Vector2.from_angle(seed_value*0.133)*219
				thunder.global_position = Vector3(origin.x,139 if weather.bolt==1 else 80,origin.y)
				strike = here.direction_to(origin)
				delay_ms = roundi(eye.distance_to(thunder.global_position)*1000.0/343.0)
				sound_at = lightning_at+delay_ms
				echo_at = sound_at+116 if weather.bolt==2 else -1
	if sound_at>=0 and now>=sound_at:
		if now-sound_at<1000:
			thunder.pitch_scale = 0.9+(event%5)*0.04
			thunder.play()
		sound_at = -1
	if echo_at>=0 and now>=echo_at:
		if now-echo_at<1000:
			thunder.play()
		echo_at = -1
	if not Prefs.values.flashes or lightning_at<0 or now-lightning_at>=1400:
		return 0.0
	weather.strike = strike
	var t := (now-lightning_at)*0.001
	weather.phase = t
	var a := _power(t,0.101,0.142)+0.36*_power(t-0.265,0.022,0.094)
	var b := 0.0
	match weather.bolt:
		1,3:
			a = _power(t,0.218,0.268)
		2:
			a = _power(t,0.107,0.24)
			b = _power(t-0.116,0.104,0.163)
	weather.pulses = Vector2(a,b)*(1.0 if Prefs.values.motion else 0.28)
	return weather.pulses[0]*0.035 if weather.bolt==3 else maxf(weather.pulses.x,weather.pulses.y)*0.46


func maximum_front(values: PackedFloat64Array) -> float:
	var peak := 0.0
	for value in values:
		peak = maxf(peak,value)
	return peak


func _rumble() -> AudioStreamWAV:
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = 12000
	var samples := PackedByteArray()
	samples.resize(72000)
	var rng := RandomNumberGenerator.new()
	rng.seed = 458
	var low := 0.0
	var deeper := 0.0
	for i in 36000:
		var t := i/12000.0
		low = lerpf(low,rng.randf_range(-1,1),0.17)
		deeper = lerpf(deeper,low,0.037)
		var v := low*exp(-4*t)+deeper*(2.1+sin(t*16))+0.084*sin(TAU*t*(71.0-6.0*t))
		var envelope := minf(1.0,t*24.0)*exp(-1.28*t)*(1.0-smoothstep(2.4,3.0,t))
		samples.encode_s16(i*2,clampi(roundi(v*envelope*24000),-32767,32767))
	wave.data = samples
	return wave
