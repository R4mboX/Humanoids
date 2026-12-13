extends Node3D
## Temporary proportions for the shared sessions before the character editor.

func _box(center: Vector3, size: Vector3, color: Color) -> void:
	var part := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	shape.material = mat
	part.mesh = shape
	part.position = center
	add_child(part)


func setup(nickname: String) -> void:
	var coat := Color.from_hsv(float(nickname.hash() % 360) / 360.0, 0.62, 0.88)
	_box(Vector3(0, 1.53, 0), Vector3(0.47, 0.46, 0.43), Color("efbd87"))
	_box(Vector3(0, 1.72, 0), Vector3(0.49, 0.16, 0.46), Color("674539"))
	_box(Vector3(0, 0.98, 0), Vector3(0.46, 0.64, 0.31), coat)
	for side in [-1, 1]:
		_box(Vector3(0.125 * side, 0.33, 0), Vector3(0.21, 0.66, 0.23), Color("3b5163"))
		_box(Vector3(0.32 * side, 0.99, 0), Vector3(0.16, 0.59, 0.21), coat.darkened(0.12))
		_box(Vector3(0.105 * side, 1.51, -0.22), Vector3(0.05, 0.05, 0.02), Color("253241"))
	var label := Label3D.new()
	label.text = nickname
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = 2.08
	label.pixel_size = 0.005
	add_child(label)
