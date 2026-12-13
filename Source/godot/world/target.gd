extends Node3D
## Same grid traversal and player bounds as the simulation. The outline is local,
## the crack timer starts only once the server accepts the mining request.

var game
var hit := {}
var mining := ""
var start := 0
var duration := 0
var hurt_until := 0
var lines := ImmediateMesh.new()
var outline := MeshInstance3D.new()
var paint := StandardMaterial3D.new()
var ghost := MeshInstance3D.new()
var tint := StandardMaterial3D.new()
var drawn := []
const STROKES := [
	[0.51,0.44,0.41,0.46,0.37,0.34],
	[0.51,0.44,0.53,0.59,0.64,0.64,0.59,0.74],
	[0.51,0.44,0.65,0.37,0.72,0.41,0.89,0.26],
	[0.37,0.34,0.25,0.31,0.31,0.15,0.18,0.04],
	[0.53,0.59,0.36,0.66,0.26,0.57,0.08,0.67],
	[0.59,0.74,0.76,0.79,0.81,0.96],
	[0.65,0.37,0.57,0.24,0.67,0.07],
	[0.36,0.66,0.39,0.79,0.22,0.96],
	[0.64,0.64,0.82,0.57,0.96,0.62],
]


func _ready() -> void:
	game = get_parent()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.vertex_color_use_as_albedo = true
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	outline.mesh = lines
	outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(outline)
	tint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost.mesh = BoxMesh.new()
	ghost.mesh.size = Vector3.ONE * 0.991
	ghost.material_override = tint
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.hide()
	add_child(ghost)


func trace(origin: Vector3, direction: Vector3) -> Dictionary:
	var cell := Vector3i(origin.floor())
	var before := cell
	var distance := 0.0
	while distance < Contract.catalog.shapes.player.reach:
		var id := 0 if cell.y >= Contract.catalog.world.height else int(game.block(cell))
		if id < 0:
			break
		if id and id != Contract.catalog.ids.water:
			return {"cell":cell,"before":before,"block":id,"distance":distance}
		var axis := 0
		var nearest := INF
		for i in 3:
			if absf(direction[i]) < 0.0000000001:
				continue
			var d := (cell[i] + int(direction[i]>0) - origin[i]) / direction[i]
			if d < nearest:
				axis = i
				nearest = d
		before = cell
		cell[axis] += 1 if direction[axis] > 0 else -1
		distance = nearest
	return {}


func _clear(c: Vector3i) -> bool:
	if c.y <= 0 or c.y >= Contract.catalog.world.height-1 or game.block(c) not in [0,Contract.catalog.ids.water]:
		return false
	var shape: Dictionary = Contract.catalog.shapes.player
	var x := c.x + 0.5
	var z := c.z + 0.5
	for id in game.players:
		var p: Array = game.body.p if id == game.player_id else game.players[id].body.p
		if absf(p[0]-x)<shape.radius+0.5 and absf(p[2]-z)<shape.radius+0.5 and p[1]<c.y+1 and p[1]+shape.height>c.y:
			return false
	for i in range(-1,2):
		for j in range(-1,2):
			var at := Vector2i((c.x>>4)+i,(c.z>>4)+j)
			for cylinder in game.terrain.cylinders.get(at,[]):
				var gap := Vector2(maxf(0,absf(cylinder[0]-x)-0.5),maxf(0,absf(cylinder[2]-z)-0.5))
				if cylinder[1]<c.y+1 and cylinder[1]+cylinder[4]>c.y and gap.length()<cylinder[3]:
					return false
			for obj in game.terrain._objects.get(at,[]):
				if obj.kind != 0 and Vector3i(Vector3(obj.x,obj.y,obj.z).floor()) == c:
					return false
	return true


func update(show_aim: bool) -> void:
	var o: Vector3 = game._eye(game.body.p)
	var next := trace(o,-game.eyes.global_basis.z) if show_aim else {}
	if not mining.is_empty() and (next.is_empty() or next.cell!=hit.cell or next.block!=hit.block):
		cancel()
	hit = next
	visible = not hit.is_empty()
	if not visible:
		return
	var before: Vector3i = hit.before
	var id: int = game.bag.hand()
	var valid := false
	ghost.visible = Contract.items[id].place and before != hit.cell
	if ghost.visible:
		valid = _clear(before)
		tint.albedo_color = Color("7affe94f") if valid else Color("ff513a70")
		ghost.position = Vector3(before) + Vector3.ONE * 0.5
	var stage := 0
	if duration > 0:
		stage = clampi(1 + floori((Time.get_ticks_msec()-start)*9.0/duration),1,9)
	var state := [before,hit.cell,valid,ghost.visible,stage]
	if drawn == state:
		return
	drawn = state
	lines.clear_surfaces()
	lines.surface_begin(Mesh.PRIMITIVE_LINES,paint)
	_cube(Vector3(hit.cell), Color("362335"))
	if ghost.visible:
		_cube(Vector3(before), Color("8affe4") if valid else Color("ff4031"))
	lines.surface_end()
	if stage > 0:
		_cracks(stage,Vector3(hit.cell),Vector3(before-hit.cell))


func _cube(origin: Vector3, color: Color) -> void:
	lines.surface_set_color(color)
	for axis in 3:
		for i in 4:
			var a := origin - 0.003 * Vector3.ONE
			a[(axis+1)%3] += (i&1)*1.006
			a[(axis+2)%3] += (i>>1)*1.006
			lines.surface_add_vertex(a)
			a[axis] += 1.006
			lines.surface_add_vertex(a)


func _cracks(count: int, cell: Vector3, normal: Vector3) -> void:
	var center := cell + Vector3.ONE*0.5 + normal*0.505
	var u := Vector3.RIGHT if absf(normal.y)>0.5 else Vector3.UP
	var v := normal.cross(u)
	lines.surface_begin(Mesh.PRIMITIVE_TRIANGLES,paint)
	lines.surface_set_color(Color("231e2b"))
	for i in count:
		var path: Array = STROKES[i]
		var a: Vector3 = center + u*(path[0]-0.5) + v*(path[1]-0.5)
		for j in range(2,path.size(),2):
			var b: Vector3 = center + u*(path[j]-0.5) + v*(path[j+1]-0.5)
			var w := (b-a).normalized().cross(normal) * (0.008+count*0.0008)
			for point in [a-w,b-w,a+w,a+w,b-w,b+w]:
				lines.surface_add_vertex(point)
			a = b
	lines.surface_end()


func interact(build: bool) -> void:
	update(true)
	if hit.is_empty() or not mining.is_empty() or game.bag.waiting:
		return
	var c: Vector3i = hit.cell
	var turn := posmod(floori(game.eyes.rotation.y/(PI/2)+0.5),4)
	var args := {"cell":[c.x,c.y,c.z],"block":hit.block,"rev":game.bag.rev,"turn":turn}
	if build:
		game.bag.request("build",args)
	else:
		mining = game._action("mine",args)


func cancel() -> void:
	if not mining.is_empty():
		game._action("cancel",{"target":mining})
		mining = ""
		duration = 0


func receive(m: Dictionary) -> void:
	if m.t == "hurt":
		hurt_until = Time.get_ticks_msec()+int(m.remaining)
	elif m.uid == mining:
		if m.t == "progress":
			start = Time.get_ticks_msec()
			duration = int(m.duration)
		else:
			mining = ""
			duration = 0
