extends RefCounted
## A single occupied cell uses exactly the same six faces as a terrain job.
const Job = preload("res://world/chunk_job.gd")
# First row is coal. The rest follow catalog block IDs starting at 19.
const FACES := [
	preload("res://world/coal.png"),
	preload("res://world/block-19.png"),
	preload("res://world/block-20.png"),
	preload("res://world/block-21.png"),
	preload("res://world/block-22.png"),
	preload("res://world/block-23.png"),
	preload("res://world/block-24.png"),
	preload("res://world/block-25.png"),
	preload("res://world/block-26.png"),
	preload("res://world/block-27.png"),
	preload("res://world/block-28.png"),
	preload("res://world/block-29.png"), # Keep IDs aligned even though glass uses its own shader.
	preload("res://world/block-30.png"),
	preload("res://world/block-31.png"),
]
var meshes := {}
var atlas: ImageTexture
var ground := ShaderMaterial.new()
var water := ShaderMaterial.new()
var glass := ShaderMaterial.new()


func _init() -> void:
	glass.shader = preload("res://world/glass.gdshader")
	glass.set_shader_parameter("faces",preload("res://world/block-29.png"))
	ground.shader = preload("res://world/ground.gdshader")
	var rows := Image.create(192,32*FACES.size(),false,Image.FORMAT_RGBA8)
	for i in FACES.size():
		var image: Image = FACES[i].get_image()
		image.convert(Image.FORMAT_RGBA8)
		rows.blit_rect(image,Rect2i(0,0,192,32),Vector2i(0,32*i))
	atlas = ImageTexture.create_from_image(rows)
	ground.set_shader_parameter("ore_faces",atlas)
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
	var surface := job.water if id==Job.WATER else job.glass if id==Job.GLASS else job.land
	for i in surface.points.size():
		surface.points[i] -= Vector3(8.5,1.5,8.5)
		if id!=Job.WATER:
			# Exposure above one selects local texture coordinates in the ground shader.
			surface.info[i].y = 2.0
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,surface.arrays())
	result.surface_set_material(0,water if id==Job.WATER else glass if id==Job.GLASS else ground)
	meshes[id] = result
	return result
