extends Node3D
## A small, world-anchored volume follows the observer. Particle positions are
## analytical, so a tab resuming after a long pause never has to catch up.

const LIMIT := 540
const PERIOD := 14700
var particles := MultiMesh.new()
var seeds := PackedVector3Array()
var streak := StandardMaterial3D.new()
var thunder := AudioStreamPlayer3D.new()
var event := -1
var sound_at := -1
var lightning_at := -1
var delay_ms := 0
var strike := Vector2.ZERO


func _ready() -> void:
	streak.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	streak.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	streak.cull_mode = BaseMaterial3D.CULL_DISABLED
	streak.render_priority = 2
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = streak
	particles.transform_format = MultiMesh.TRANSFORM_3D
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
	thunder.bus = "ambient"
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
		var tint := Color(0.96,0.98,1.0,0.77) if snow else Color(0.74,0.84,0.98,0.42)
		streak.albedo_color = tint.darkened(0.38*(1.0-weather.light))
		var t: float = weather.motion_time
		var wind: Vector2 = weather.wind
		var fall := Vector3(wind.x*3,-1.7 if snow else -14.5,wind.y*3)
		var right := camera.global_basis.x
		var up := camera.global_basis.y if snow else -fall.normalized()
		var base := eye-Vector3(9,5,9)
		for i in count:
			var p := seeds[i]+fall*t
			if snow:
				p += Vector3(sin(1.6*t+i),sin(t+2*i)*0.37,cos(t+i))*0.56
			p = base+(p-base).posmodv(Vector3(18,12,18))
			var d := eye.distance_squared_to(p)
			if d<0.75 or d>83:
				continue
			var floor_y: float = terrain.light.rain_floor(floori(p.x),floori(p.z))
			var size := (0.036 if snow else 0.013)*(1.0+0.12*(i%4))
			var h := size if snow else 0.22+0.04*(i%5)
			if floor_y<0 or p.y-h*0.5<floor_y:
				continue
			var basis := Basis(right*size,up*h,right.cross(up))
			particles.set_instance_transform(visible_count,Transform3D(basis,p))
			visible_count += 1
	particles.visible_instance_count = visible_count
	return _storm(weather,eye,now)


func _storm(weather, eye: Vector3, now: int) -> float:
	if weather.storm and not weather.region.get("paused",false):
		var ms := int(weather.region.now)+now-int(weather.received)
		var cycle := floori(float(ms)/PERIOD)
		var seed_value := hash(cycle)
		var age := ms%PERIOD-(1800+seed_value%9200)
		if age>=0 and age<750 and event!=cycle:
			event = cycle
			var here := Vector2(eye.x,eye.z)
			var origin := here.snapped(Vector2(512,512))+Vector2.from_angle(seed_value*0.133)*219
			thunder.global_position = Vector3(origin.x,80,origin.y)
			strike = here.direction_to(origin)
			delay_ms = roundi(eye.distance_to(thunder.global_position)*1000.0/343.0)
			sound_at = now-age+delay_ms
			lightning_at = now-age
	if sound_at>=0 and now>=sound_at:
		if now-sound_at<1000:
			if not thunder.stream:
				thunder.stream = _rumble()
			thunder.pitch_scale = 0.9+(event%5)*0.04
			thunder.play()
		sound_at = -1
	if not Prefs.values.flashes or lightning_at<0 or now-lightning_at>=365:
		return 0.0
	weather.strike = strike
	return (0.46 if Prefs.values.motion else 0.16)*(1.0-smoothstep(0,365,now-lightning_at))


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
