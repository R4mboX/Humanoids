extends RefCounted

const GRASS := [Color("7abb5d"),Color("70a749"),Color("b39b46"),Color("727d70")]
const LEAVES := [Color("81be44"),Color("448e3d"),Color("c34824"),Color("975527")]
const TIPS := [Color("a4cf56"),Color("84a637"),Color("efab29"),Color("c67f36")]
static var noise_grid: ImageTexture
var env := Environment.new()
var sky := ShaderMaterial.new()
var sun: DirectionalLight3D
var last := []
var dome := {}
var mist := {}


static func noise_texture() -> ImageTexture:
	if not noise_grid:
		# The lookup table is shared between the sky and all reflections.
		var samples := PackedByteArray()
		samples.resize(128*128)
		for y in range(-64,64):
			for x in range(-64,64):
				var v := Vector3(x,y,x)*Vector3(0.1031,0.1030,0.0973)
				v -= v.floor()
				v += Vector3.ONE*v.dot(Vector3(v.y,v.z,v.x)+Vector3.ONE*33.33)
				var val := (v.x+v.y)*v.z
				samples[(y&127)*128+(x&127)] = roundi((val-floorf(val))*255.0)
		noise_grid = ImageTexture.create_from_image(Image.create_from_data(128,128,false,Image.FORMAT_R8,samples))
	return noise_grid


func _init(source: DirectionalLight3D) -> void:
	sun = source
	sun.shadow_enabled = true
	sun.shadow_bias = 0.105
	sun.shadow_normal_bias = 1.55
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 24.0
	sun.directional_shadow_fade_start = 0.76
	sky.shader = preload("res://world/sky.gdshader")
	sky.set_shader_parameter("noise_grid",noise_texture())
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.radiance_size = Sky.RADIANCE_SIZE_32
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_curve = 1.95
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.0
	sun.get_world_3d().environment = env


func paint(terrain, weather, flash := 0.0, title_direction := Vector3.ZERO) -> void:
	var brightness: float = Prefs.values.brightness
	var r := Prefs.radius()
	# Moving the clouds changes only their sampling point.
	sky.set_shader_parameter("drift",weather.drift)
	sky.set_shader_parameter("cloud_time",weather.motion_time)
	if terrain:
		for material in [terrain.grass,terrain.foliage,terrain.woodland.material]:
			material.set_shader_parameter("wind",weather.wind)
			material.set_shader_parameter("drift",weather.drift)
			material.set_shader_parameter("time_s",weather.motion_time)
		var camera := sun.get_viewport().get_camera_3d()
		if camera:
			terrain.meadow.autumn(terrain,weather,camera.global_position)
		terrain.water.set_shader_parameter("drift",weather.drift)
		terrain.water.set_shader_parameter("cloud_time",weather.motion_time)
		terrain.water.set_shader_parameter("time_s",weather.motion_time)
		terrain.water.set_shader_parameter("wind",weather.wind)
		terrain.water.set_shader_parameter("rainfall",0.0 if weather.snow else weather.rain)
		terrain.water.set_shader_parameter("immersed",weather.depth)
	var a := Vector4.ZERO
	var b := Vector4.ZERO
	if weather.horizon.size()==8:
		for i in 4:
			a[i] = weather.horizon[i]
			b[i] = weather.horizon[i+4]
	var signature := [title_direction,terrain,Prefs.values.resolution,snappedf(weather.hour,0.001),weather.light,weather.sun,weather.season,weather.blend,weather.autumn,
			weather.wet,weather.cover,weather.cloud,weather.mist,brightness,r,flash,weather.phase,weather.bolt,weather.pulses,weather.strike,
			weather.depth,weather.rain,weather.snow,a,b]
	if signature==last:
		return
	last = signature
	var noon := smoothstep(-0.15,0.54,weather.sun)
	var night := 1.0-smoothstep(-0.36,0.02,weather.sun)
	var dusk := 1.0-smoothstep(0.0,0.35,absf(weather.sun))
	var clouds := clampf(weather.cloud,0,1)
	var morning: bool = weather.hour<12
	var gold := Color("ffd2cf") if morning else Color("ff965f")
	var rim := Color("36416f").lerp(Color("b7dffc"),noon).lerp(gold,dusk*0.86)
	var high := Color("0d1233").lerp(Color("1d63cf"),noon).lerp(Color("6749a4"),0.85*dusk)
	high = high.lerp(rim,clouds*0.28)
	var shade := Color("242544").lerp(Color("879bb9"),noon)
	rim = rim.lerp(shade,weather.rain*0.63)
	high = high.lerp(shade,weather.rain*0.73)
	var phase: float = (weather.hour-12)*PI/12
	var solar := Vector3(-sin(phase),weather.sun,0.55).normalized()
	var lunar := Vector3(0.53-0.56*sin(phase),0.17+0.198*night,-0.83).normalized()
	if title_direction!=Vector3.ZERO:
		solar = title_direction
		lunar = title_direction
	var rainbow: float = weather.wet*weather.light*(1.0-smoothstep(0.03,0.16,weather.rain))
	rainbow *= (1.0-smoothstep(0.28,0.65,solar.y))*smoothstep(0.0,0.09,solar.y)
	dome = {"after_rain":0.0 if weather.snow else rainbow,"cloud_map":preload("res://world/clouds.png"),"fine_clouds":Prefs.values.resolution>=80,
			"high":high,"rim":rim,"gain":brightness*(1.0+flash*0.4),"night":night,
			"dusk":dusk,"cloud_cover":clouds,"to_sun":solar,"to_moon":lunar,
			"moon_face":preload("res://world/moon.png"),
			"horizon_a":a,"horizon_b":b,"shower":0.0 if weather.snow else weather.rain,
			"lightning_map":preload("res://world/lightning.png"),"bolt":weather.bolt,
			"phase":weather.phase,"pulses":weather.pulses,"strike_dir":weather.strike,"lightning":flash}
	for name in dome:
		sky.set_shader_parameter(name,dome[name])
		if terrain:
			terrain.water.set_shader_parameter(name,dome[name])
	var underwater := Color("0d283e").lerp(Color("09647c"),noon)
	env.fog_light_color = rim.lerp(underwater,weather.depth)
	env.fog_depth_begin = 6.0*(1.0-weather.depth)
	env.fog_sky_affect = weather.depth*0.56
	var distance: float = maxf(24,16.0*r-5)/(1.0+maxf(0,weather.mist)*0.84+weather.rain*(0.96 if weather.snow else 0.62))
	env.fog_depth_end = lerpf(distance,12.0,smoothstep(0.0,0.6,weather.depth))
	env.fog_density = 1.0
	env.ambient_light_color = Color("768de3").lerp(Color("d4e5ff"),noon).lerp(Color("debbc6"),dusk*0.35)
	env.ambient_light_energy = (0.265+0.096*noon+flash)*brightness
	# Rotate just one shadow map through the change of light.
	var direction := solar.lerp(lunar,night)
	direction.y = maxf(0.22,direction.y)
	sun.global_basis = Basis.looking_at(-direction.normalized(),Vector3.UP)
	sun.light_color = Color("91adfa").lerp(Color("fff0d6"),noon).lerp(gold,dusk)
	sun.light_energy = (0.305+0.25*noon+0.246*dusk+flash)*brightness*(1-clouds*0.38-weather.rain*0.29)
	sun.shadow_opacity = (0.87-clouds*0.35)*(1.0-0.69*sin(PI*night))
	if terrain:
		var color: Color = GRASS[(weather.season+3)%4].lerp(GRASS[weather.season],weather.blend)
		var previous: int = (weather.season+3)%4
		var density := [1.0,1.0,0.24,0.0]
		var fruit := [0.85,1.0,0.86,0.0]
		var leaves := lerpf(density[previous],density[weather.season],weather.blend)
		if weather.season==2:
			leaves = lerpf(1.0,density[2],weather.autumn)
		terrain.woodland.shadow.set_shader_parameter("leaves",leaves)
		for material in [terrain.woodland.material,terrain.foliage]:
			material.set_shader_parameter("crown_a",LEAVES[previous].lerp(LEAVES[weather.season],weather.blend))
			material.set_shader_parameter("crown_b",TIPS[previous].lerp(TIPS[weather.season],weather.blend))
			material.set_shader_parameter("leaves",leaves)
		terrain.foliage.set_shader_parameter("orchard",lerpf(fruit[previous],fruit[weather.season],weather.blend))
		for material in [terrain.grass,terrain.foliage,terrain.woodland.material]:
			material.set_shader_parameter("cover",weather.cover)
			material.set_shader_parameter("damp",weather.wet)
		terrain.grass.set_shader_parameter("meadow",color)
		terrain.ground.set_shader_parameter("meadow",color)
		terrain.ground.set_shader_parameter("wetness",clampf(weather.wet,0,1))
		terrain.ground.set_shader_parameter("snow",clampf(weather.cover,0,1))
		var dawn := (1.0-smoothstep(0.03,0.5,absf(weather.sun))) if morning else 0.0
		var veil := rim.lerp(Color("ffcada"),dawn*0.62).lerp(Color("547bda"),night)
		mist = {"mist_color":veil, "mist_amount":0.48*night+0.21*dusk+0.26*dawn+0.38*weather.mist,
				"shore":terrain.sea+0.88}
		for material in [terrain.ground,terrain.foliage,terrain.water,terrain.grass,terrain.woodland.material]:
			for name in mist:
				material.set_shader_parameter(name,mist[name])
