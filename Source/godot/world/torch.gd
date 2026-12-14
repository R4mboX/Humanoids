extends Node3D
## Shared local origin at the hand grip. The foot is 0.171 below the grip.
const MODEL := preload("res://world/models/101.glb")
const Flame := preload("res://world/flame.gd")


func _init() -> void:
	add_child(MODEL.instantiate())
	var flame := Flame.new()
	flame.position.y = 0.352
	flame.scale = Vector3.ONE*0.49
	flame.radius = 6.0
	flame.energy = 2.85
	add_child(flame)


static func mount(base: Vector3, normal: Vector3) -> Transform3D:
	var wall := normal.y==0
	var tilt := Basis(Vector3.UP.cross(normal),0.53) if wall else Basis.IDENTITY
	var foot := base-normal*0.145 if wall else base
	return Transform3D(tilt,foot+tilt.y*0.171)
