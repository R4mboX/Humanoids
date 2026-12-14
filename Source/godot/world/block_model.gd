extends RefCounted
## A single occupied cell uses exactly the same six faces as a terrain job.
const Job = preload("res://world/chunk_job.gd")
var meshes := {}
var ground := ShaderMaterial.new()
var water := ShaderMaterial.new()


func _init() -> void:
	ground.shader = preload("res://world/ground.gdshader")
	ground.set_shader_parameter("ore_faces",preload("res://world/coal.png"))
	water.shader = preload("res://world/water.gdshader")
	water.set_shader_parameter("isolated",true)
	water.set_shader_parameter("noise_grid",preload("res://world/daylight.gd").noise_texture())
	water.set_shader_parameter("cloud_map",preload("res://world/clouds.png"))
	water.set_shader_parameter("high",Color("72a6e3"))
	water.set_shader_parameter("rim",Color("e2f5ff"))
	water.set_shader_parameter("to_sun",Vector3(-0.6,0.8,0))


func mesh(item: Dictionary) -> ArrayMesh:
	var id := int(item.id)
	if meshes.has(id):
		return meshes[id]
	var cells := PackedByteArray()
	cells.resize(512)
	cells[256+8*16+8] = id
	var job := Job.new(Vector2i.ZERO,0,{Vector2i.ZERO:cells},{id:Color(item.color)})
	job.advance(2)
	var surface := job.water if id==Job.WATER else job.land
	for i in surface.points.size():
		surface.points[i] -= Vector3(8.5,1.5,8.5)
		if id!=Job.WATER:
			# Exposure above one selects local texture coordinates in the ground shader.
			surface.info[i].y = 2.0
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,surface.arrays())
	result.surface_set_material(0,water if id==Job.WATER else ground)
	meshes[id] = result
	return result
