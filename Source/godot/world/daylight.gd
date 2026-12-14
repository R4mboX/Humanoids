extends RefCounted

const GRASS := [Color("84bc52"),Color("79ab3e"),Color("b1a449"),Color("80826c")]
var env := Environment.new()
var sky := ShaderMaterial.new()
var sun: DirectionalLight3D
var last := []


func _init(source: DirectionalLight3D) -> void:
	sun = source
	sun.shadow_enabled = true
	sun.shadow_bias = 0.055
	sun.shadow_normal_bias = 1.15
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 31.0
	sun.directional_shadow_fade_start = 0.76
	sky.shader = preload("res://world/sky.gdshader")
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.radiance_size = Sky.RADIANCE_SIZE_32
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_curve = 1.65
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.0
	sun.get_world_3d().environment = env


func paint(terrain, weather, flash := 0.0) -> void:
	var brightness: float = Prefs.values.brightness
	var r := Prefs.radius()
	var signature := [terrain,weather.hour,weather.light,weather.sun,weather.season,weather.blend,
			weather.wet,weather.cover,weather.cloud,weather.mist,brightness,r,flash]
	if signature==last:
		return
	last = signature
	var noon: float = smoothstep(-0.15,0.54,weather.sun)
	var dusk := 1.0-smoothstep(0.0,0.35,absf(weather.sun))
	var clouds := clampf(weather.cloud,0,1)
	var morning: bool = weather.hour<12
	var gold := Color("ffd2c6") if morning else Color("ffab6e")
	var rim := Color("373f70").lerp(Color("c1e8fe"),noon).lerp(gold,dusk*0.88)
	var high := Color("111034").lerp(Color("2866d7"),noon).lerp(Color("6550ac"),0.54*dusk)
	high = high.lerp(rim,clouds*0.34)
	sky.set_shader_parameter("high",high)
	sky.set_shader_parameter("rim",rim)
	sky.set_shader_parameter("gain",brightness)
	env.fog_light_color = rim
	env.fog_depth_begin = 2.0
	env.fog_depth_end = maxf(24,16.0*r-5)/(1.0+maxf(0,weather.mist)*0.68)
	env.fog_density = 1.0
	env.ambient_light_color = Color("7486da").lerp(Color("d4e5ff"),noon).lerp(Color("debbc6"),dusk*0.35)
	env.ambient_light_energy = (0.27+0.13*noon+flash)*brightness
	sun.rotation_degrees = Vector3(-23-noon*28,lerpf(62,-65,clampf((weather.hour-6.0)/13,0,1)),0)
	sun.light_color = Color("788edf").lerp(Color("fff1cb"),noon).lerp(gold,dusk)
	sun.light_energy = (0.26+0.35*noon+0.21*dusk+flash)*brightness*(1-clouds*0.38)
	sun.shadow_opacity = 0.85-clouds*0.35
	if terrain:
		var color: Color = GRASS[(weather.season+3)%4].lerp(GRASS[weather.season],weather.blend)
		terrain.ground.set_shader_parameter("meadow",color)
		terrain.ground.set_shader_parameter("wetness",clampf(weather.wet,0,1))
		terrain.ground.set_shader_parameter("snow",clampf(weather.cover,0,1))
