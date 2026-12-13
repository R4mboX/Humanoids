extends Node3D
## Kleine, deterministische Startszene für die ersten drei Exporte.
## Y zeigt nach oben. Ein Block entspricht einer Godot-Einheit.

const WATER := 0.6
const RADIUS := 38
var _transforms: Array[Transform3D] = []
var _colors: Array[Color] = []
var _rng := RandomNumberGenerator.new()


func river(z: float) -> float:
	return 5.0 + sin(z * 0.19) * 4.8


func level(x: float, z: float) -> float:
	var bank := absf(floorf(x) + 0.5 - river(floorf(z) + 0.5))
	if bank < 3.2:
		return WATER
	var hills := 2.8 + 1.65 * sin(floorf(x) * 0.24) + 1.45 * cos(floorf(z) * 0.2)
	return floorf(1.0 + hills * smoothstep(4.0, 15.0, bank))


func _box(center: Vector3, size: Vector3, color: Color) -> void:
	_transforms.append(Transform3D(Basis.from_scale(size), center))
	_colors.append(color)


func _batch() -> MultiMeshInstance3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	var cube := BoxMesh.new()
	cube.material = material
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.mesh = cube
	mesh.instance_count = _transforms.size()
	for i in mesh.instance_count:
		mesh.set_instance_transform(i, _transforms[i])
		mesh.set_instance_color(i, _colors[i])
	var group := MultiMeshInstance3D.new()
	group.multimesh = mesh
	add_child(group)
	_transforms.clear()
	_colors.clear()
	return group


func _tree(x: float, z: float) -> void:
	var p := Vector3(x, level(x, z), z)
	_box(p + Vector3.UP * 2.4, Vector3(0.78, 4.8, 0.78), Color("825334"))
	for i in 12:
		var angle := TAU * i / 12
		var offset := Vector3(cos(angle) * 1.55, _rng.randf_range(3.9, 5.6), sin(angle) * 1.55)
		_box(p + offset, Vector3(2.2, 2.3, 2.2), Color("387639").lightened(_rng.randf() * 0.13))
	_box(p + Vector3.UP * 6.1, Vector3(3.2, 2.4, 3.2), Color("6ca33f"))


func _ready() -> void:
	_rng.seed = 13
	var env := Environment.new()
	var sky := Sky.new()
	var gradient := ProceduralSkyMaterial.new()
	gradient.sky_top_color = Color("2673c8")
	gradient.sky_horizon_color = Color("b9e5ff")
	gradient.ground_horizon_color = gradient.sky_horizon_color
	gradient.ground_bottom_color = Color("7daa74")
	gradient.sky_curve = 0.24
	sky.sky_material = gradient
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d0e7ff")
	env.ambient_light_energy = 0.40
	env.fog_enabled = true
	env.fog_sky_affect = 0.035
	env.fog_light_color = Color("cce4fb")
	env.fog_density = 0.012
	get_viewport().world_3d.environment = env
	for x in range(-RADIUS, RADIUS):
		for z in range(-RADIUS, RADIUS):
			var h := level(x, z)
			var p := Vector3(x + 0.5, h, z + 0.5)
			var bank := absf(p.x - river(p.z))
			var shade := _rng.randf() * 0.10
			var color := Color("60a63b").darkened(shade)
			if h == WATER:
				color = Color("258ba8").lightened(shade)
			elif bank < 4.2:
				color = Color("f6d88c")
			elif _rng.randf() < 0.33:
				var stem := p + Vector3.UP * 0.14
				_box(stem, Vector3(0.07, 0.28, 0.07), Color("538f39"))
				if _rng.randf() < 0.35:
					var petal := Color("ffd451") if _rng.randf() < 0.5 else Color("fff6df")
					_box(stem + Vector3.UP * 0.16, Vector3(0.19, 0.1, 0.19), petal)
			_box(p - Vector3.UP * h * 0.5, Vector3(1, h, 1), color)
	for tree in [Vector2(-6, -6), Vector2(11, -11), Vector2(-14, -20), Vector2(16, 5), Vector2(2, -28)]:
		_tree(tree.x, tree.y)
	_batch()
	for i in 15:
		var origin := Vector3(_rng.randf_range(-74, 74), _rng.randf_range(12, 31), _rng.randf_range(-93, -38))
		for j in 6:
			var offset := Vector3(_rng.randf_range(-9, 9), 0, _rng.randf_range(-2, 2))
			var height := _rng.randf_range(2, 8)
			_box(origin + offset + Vector3.UP * height * 0.5, Vector3(11, height, 9), Color("edf5ff"))
	_batch().cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
