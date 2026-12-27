extends Node3D
## Same grid traversal and player bounds as the simulation. The outline is local,
## only contacts confirmed by the simulation advance the cracks.

const Grove = preload("res://world/grove.gd")
var game
var terminal := false
var hit := {}
var mining := ""
var held := false
var tool := -1
var hits := 0
var required := 0
var sent := 0
var paused_at := []
var eating := ""
var food_slot := -1
var start := 0
var duration := 0
var hurt_until := 0
var lines := ImmediateMesh.new()
var outline := MeshInstance3D.new()
var paint := StandardMaterial3D.new()
var offset_turn := 0
var torch_mesh: Mesh
var ghost := MeshInstance3D.new()
var tint := StandardMaterial3D.new()
var chips := MultiMesh.new()
var chip_start := -1
var chip_origin := Vector3.ZERO
var chip_normal := Vector3.UP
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
	var fragments := MultiMeshInstance3D.new()
	chips.transform_format = MultiMesh.TRANSFORM_3D
	chips.use_colors = true
	var cube := BoxMesh.new()
	var pigment := StandardMaterial3D.new()
	pigment.vertex_color_use_as_albedo = true
	cube.material = pigment
	chips.mesh = cube
	chips.instance_count = 8
	chips.visible_instance_count = 0
	fragments.multimesh = chips
	fragments.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(fragments)


func impact(kind: String, contact: bool) -> void:
	if kind!="mine" or not contact or mining.is_empty() or hit.is_empty() or sent>hits:
		return
	sent = hits+1
	game.connection.send({"t":"contact","uid":mining,"strike":sent})
	if not Prefs.values.motion:
		return
	var code: int = hit.block
	var color := Color("a96d40") if not Contract.blocks.has(code) or not code else Color(Contract.blocks[code].color)
	var ray: Vector3 = -game.eyes.global_basis.z
	chip_origin = game._eye(game.body.p)+ray*maxf(0,hit.distance-0.045)
	chip_normal = -ray if hit.has("target") else Vector3(hit.before-hit.cell)
	chip_start = Time.get_ticks_msec()
	for i in chips.instance_count:
		chips.set_instance_color(i,color.lightened((i%3)*0.082))
	_animate_chips()


func _animate_chips() -> void:
	if chip_start<0:
		return
	var t := (Time.get_ticks_msec()-chip_start)*0.001
	if t>=0.32 or not Prefs.values.motion:
		chips.visible_instance_count = 0
		chip_start = -1
		return
	for i in chips.instance_count:
		var forward := chip_normal*(0.62+0.12*(i%4))
		var velocity := forward+Vector3(sin(i*2.4)*0.52,0.82+i*0.095,cos(i*2.4)*0.52)
		var pos := chip_origin+velocity*t-Vector3.UP*(4.9*t*t)
		var size := (0.023+0.009*(i%3))*(1.0-smoothstep(0.18,0.32,t))
		chips.set_instance_transform(i,Transform3D(Basis(Vector3(0.6,0.8,0),i+9*t)*size,pos))
	chips.visible_instance_count = chips.instance_count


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


func _nearest(o: Vector3, v: Vector3) -> Dictionary:
	terminal = false
	var result := trace(o,v)
	var best: float = result.get("distance",Contract.catalog.shapes.player.reach)
	for ship in game.terrain.ships.values():
		if ship.position.distance_squared_to(o)>196:
			continue
		for bounds: AABB in ship.boxes:
			var contact = bounds.intersects_ray(o,v)
			if contact!=null and o.distance_to(contact)<best:
				terminal = bounds==ship.terminal and v.x<0 and is_equal_approx(contact.x,bounds.end.x)
				best = o.distance_to(contact)
				result = {}
	var a := v.x*v.x+v.z*v.z+1e-12
	var dy := v.y if v.y!=0 else 1e-12
	var middle := Vector2i(floori(o.x/16),floori(o.z/16))
	for i in range(-2,3):
		for j in range(-2,3):
			for bounds in game.terrain.parts.get(middle+Vector2i(i,j),[]):
				var x: float = bounds[0]-o.x
				var z: float = bounds[2]-o.z
				if absf(x)>7 or absf(z)>7:
					continue
				var b := x*v.x+z*v.z
				var disc: float = b*b-a*(x*x+z*z-bounds[3]*bounds[3])
				if disc<0:
					continue
				var q := sqrt(disc)
				var lo: float = (bounds[1]-o.y)/dy
				var hi: float = (bounds[1]+bounds[4]-o.y)/dy
				var d := maxf(0,maxf((b-q)/a,minf(lo,hi)))
				if d>=best or d>minf((b+q)/a,maxf(lo,hi)):
					continue
				terminal = false
				best = d
				var tree: Dictionary = bounds[5]
				var cell := Vector3i(Vector3(tree.x,tree.y,tree.z).floor())
				result = {"cell":cell,"before":cell,"block":0,"target":tree.id,"part":bounds[6],
						"bounds":bounds,"tree":tree,"distance":d}
	return result


func edge_color(cell: Vector3i) -> Color:
	var roof: int = game.terrain.light.roof_at(cell.x,cell.z)
	var dark: bool = game.weather.light<0.44 or roof>cell.y+2
	return Color("ffe6a9") if dark else Color("362335")


func _mark_object(stage: int) -> void:
	ghost.hide()
	var bounds: Array = hit.bounds
	var state := [hit.target,hit.part,bounds[0],bounds[1],bounds[2],bounds[4],stage,edge_color(hit.cell)]
	if drawn == state:
		return
	drawn = state
	var center := Vector3(bounds[0],bounds[1]+bounds[4]/2,bounds[2])
	var extent := Vector3(bounds[3]*2,bounds[4],bounds[3]*2)
	var rotation := Basis.IDENTITY
	if hit.part>=0:
		var tree: Dictionary = hit.tree
		var slope: float = tree.get("slope",0)
		var spec: Dictionary = Contract.catalog.shapes.log
		var distance: float = (spec.offset+(hit.part+0.5)*spec.length)*tree.size
		center = Vector3(tree.x+cos(tree.angle)*distance,tree.y+0.52*tree.size+slope*distance,tree.z+sin(tree.angle)*distance)
		extent = Vector3(spec.length*sqrt(1+slope*slope),0.9,0.9)*tree.size
		rotation = Basis(Vector3.UP,-tree.angle)*Basis(Vector3.BACK,atan(slope))
	lines.clear_surfaces()
	lines.surface_begin(Mesh.PRIMITIVE_LINES,paint)
	lines.surface_set_color(edge_color(hit.cell) if not stage else Color("ffc569"))
	for axis in 3:
		for i in 4:
			var a := -extent*0.5
			a[(axis+1)%3] *= -1 if i&1 else 1
			a[(axis+2)%3] *= -1 if i&2 else 1
			lines.surface_add_vertex(center+rotation*a)
			a[axis] += extent[axis]
			lines.surface_add_vertex(center+rotation*a)
	lines.surface_end()


func _clear(c: Vector3i) -> bool:
	for ship in game.terrain.ships.values():
		if AABB(ship.position-Vector3(5,0,5),Vector3(10,5,10)).has_point(Vector3(c)+Vector3.ONE*0.5):
			return false
	if game.block(c+Vector3i.DOWN)==Contract.catalog.ids.workbench or c.y <= 0 or c.y >= Contract.catalog.world.height-1 or game.block(c) not in [0,Contract.catalog.ids.water]:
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
	_animate_chips()
	if not eating.is_empty() and (not show_aim or game.bag.selected!=food_slot):
		cancel()
	var o: Vector3 = game._eye(game.body.p)
	var next := _nearest(o,-game.eyes.global_basis.z) if show_aim else {}
	if held and (not show_aim or game.bag.hand()!=tool):
		cancel()
	if _identity(next)!=_identity(hit):
		if not mining.is_empty():
			_stop_task()
		paused_at.clear()
	hit = next
	if held and mining.is_empty() and game.hands.started<0 and not game.bag.waiting and not game.bag.injured and _eligible():
		game._sync_look()
		_start_block(false)
	var cutting: bool = duration>0 and not mining.is_empty() and hit.get("block")==Contract.catalog.ids.grass
	game.terrain.meadow.clearing = hit.cell+Vector3i.UP if cutting else Vector3i.ZERO
	visible = not hit.is_empty()
	if not visible:
		return
	var stage := 0
	if hits>0 and required>0:
		stage = clampi(ceili(hits*9.0/required),1,9)
	if hit.has("target"):
		_mark_object(stage)
		return
	var before: Vector3i = hit.before
	var id: int = game.bag.hand()
	var valid := false
	var bench := Grove.TABLES.has(id)
	var camp := id in [99,100,113]
	var torch := id==101
	var other := before
	ghost.visible = (Contract.items[id].place or bench or camp or torch) and before != hit.cell and hit.block!=Contract.catalog.ids.workbench
	if ghost.visible:
		valid = _clear(before)
		if id==130:
			valid = valid and before.y==hit.cell.y+1 and _support(before)
		elif bench:
			var offset: Array = Contract.catalog.shapes.workbench[_turn()]
			other += Vector3i(offset[0],0,offset[1])
			valid = valid and before.y==hit.cell.y+1 and _support(before) and _support(other) and _clear(other)
		if camp:
			valid = valid and before.y==hit.cell.y+1 and _support(before)
		tint.albedo_color = Color("7affe94f") if valid else Color("ff513a70")
		ghost.position = (Vector3(before)+Vector3(other))*0.5 + Vector3.ONE*0.5
		# A wall torch tilts the shared preview. Replace the whole basis.
		ghost.basis = Basis(Vector3.UP,_turn()*PI*0.5) if bench or id==113 else Basis.IDENTITY
		if torch:
			var n := Vector3(before-hit.cell)
			valid = valid and n.y>=0 and game.block(before)==0
			tint.albedo_color = Color("7affe94f") if valid else Color("ff513a70")
			if not torch_mesh:
				var model := preload("res://world/models/101.glb").instantiate()
				torch_mesh = model.get_child(0).mesh
				model.free()
			ghost.mesh = torch_mesh
			var foot := Vector3(before)+Vector3(0.5,0,0.5)
			if n.y==0:
				foot += Vector3.UP*0.14-n*0.34
			ghost.transform = preload("res://world/torch.gd").mount(foot,n)
		elif camp:
			ghost.mesh = game.terrain.kiln_mesh() if id==113 else game.terrain.camp_mesh()
			ghost.position.y -= 0.5
		elif bench:
			ghost.mesh = game.terrain.mill_mesh() if id==130 else game.terrain.woodland.batches[Grove.TABLES[id]].mesh
			ghost.position.y -= 0.5
		else:
			ghost.mesh = Contract.models.mesh(Contract.blocks[id])
	var view_side := Vector3i.ZERO
	if stage>0:
		var delta := o-Vector3(hit.cell)-Vector3.ONE*0.5
		for i in 3:
			if absf(delta[i])>0.5:
				view_side[i] = int(signf(delta[i]))
	var state := [before,other,hit.cell,valid,ghost.visible,stage,view_side,edge_color(hit.cell)]
	if drawn == state:
		return
	drawn = state
	lines.clear_surfaces()
	lines.surface_begin(Mesh.PRIMITIVE_LINES,paint)
	_cube(Vector3(hit.cell),edge_color(hit.cell))
	if ghost.visible:
		_cube(Vector3(before), Color("8affe4") if valid else Color("ff4031"))
		if other != before:
			_cube(Vector3(other), Color("8affe4") if valid else Color("ff4031"))
	lines.surface_end()
	if stage > 0:
		for axis in 3:
			if not view_side[axis]:
				continue
			var normal := Vector3i.ZERO
			normal[axis] = view_side[axis]
			if game.block(hit.cell+normal) in [0,Contract.catalog.ids.water]:
				_cracks(stage,Vector3(hit.cell),Vector3(normal))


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
	lines.surface_set_color(edge_color(Vector3i(cell)))
	for i in count:
		var path: Array = STROKES[i]
		var a: Vector3 = center + u*(path[0]-0.5) + v*(path[1]-0.5)
		for j in range(2,path.size(),2):
			var b: Vector3 = center + u*(path[j]-0.5) + v*(path[j+1]-0.5)
			var w := (b-a).normalized().cross(normal) * (0.006+count*0.0009)
			for point in [a-w,b-w,a+w,a+w,b-w,b+w]:
				lines.surface_add_vertex(point)
			if count>=4 and j==2:
				var tip := b+(b-a)*0.44+w*(6 if i%2 else -6)
				for point in [b-w*0.68,b+w*0.68,tip]:
					lines.surface_add_vertex(point)
			a = b
	lines.surface_end()


func _support(c: Vector3i) -> bool:
	var ground: int = game.block(c+Vector3i.DOWN)
	if ground in [-1,0,Contract.catalog.ids.water,Contract.catalog.ids.workbench]:
		return false
	if game.block(c)!=0 or game.block(c+Vector3i.UP)!=0:
		return false
	var eye: Vector3 = game.eyes.position
	var d := ((eye-Vector3(c)-Vector3.ONE*0.5).abs()-Vector3.ONE*0.5).max(Vector3.ZERO)
	if d.length()>Contract.catalog.shapes.player.reach:
		return false
	for i in range(-1,2):
		for j in range(-1,2):
			for t in game.terrain._objects.get(Vector2i((c.x>>4)+i,(c.z>>4)+j),[]):
				if t.kind!=7 and absf(t.x-c.x-0.5)<1.4 and absf(t.z-c.z-0.5)<1.4 and absf(t.y-c.y)<1.0:
					return false
	return true


static func rotatable(id: int) -> bool:
	return Grove.TABLES.has(id) or id==113


func _turn() -> int:
	var steps := offset_turn if rotatable(game.bag.hand()) else 0
	return posmod(floori(game.eyes.rotation.y/(PI/2)+0.5)+steps,4)


func open_bench() -> void:
	if game.terrain.benches.has(hit.cell):
		game.bag.request("use",{"target":game.terrain.benches[hit.cell]})


func interact(build: bool) -> void:
	update(true)
	if not mining.is_empty() or not eating.is_empty() or game.bag.waiting or game.bag.injured:
		return
	if build and hit.get("block")==Contract.catalog.ids.workbench:
		open_bench()
		return
	if Contract.items[game.bag.hand()].get("food",0):
		if game.food>=100:
			game.notice(tr("target.full"))
			return
		food_slot = game.bag.selected
		eating = game._action("eat",{"rev":game.bag.rev,"slot":food_slot,"item":game.bag.hand()})
		return
	if not build:
		held = true
		tool = game.bag.hand()
		paused_at.clear()
		if hit.get("part") in [-2,-6] or game.hands.started>=0:
			return
		if tool!=0 and not hit.is_empty() and not hit.has("target") and not _eligible():
			var allowed: Dictionary = Contract.items[hit.block].hits
			if allowed.is_empty():
				game.notice(tr("target.unbreakable"))
			elif allowed.has(str(Contract.catalog.ids.shovel)):
				game.notice(tr("target.dig"))
			elif allowed.has("0"):
				game.notice(tr("target.mine"))
			else:
				game.notice(tr("target.pick"))
			return
		# A deliberate first click can still trigger the empty-hand injury.
		if hit.is_empty():
			game.hands.stroke("mine")
			game.connection.send({"t":"swing"})
	if not hit.is_empty():
		_start_block(build)


func _identity(target: Dictionary) -> Array:
	if target.is_empty():
		return []
	return [target.cell,target.block,target.get("target"),target.get("part")]


func _eligible() -> bool:
	if hit.is_empty() or _identity(hit)==paused_at:
		return false
	if hit.has("target"):
		match int(hit.part):
			-2,-6: return false
			-4: return Contract.tool_base(tool)==Contract.catalog.ids.sword
			-3: return Contract.tool_base(tool)==Contract.catalog.ids.axe
			-1: return Contract.tool_base(tool)==Contract.catalog.ids.axe and hit.tree.get("age",INF)>=Contract.catalog.timing.tree_ms[1]
			_: return Contract.tool_base(tool)==Contract.catalog.ids.axe and game.terrain.server_ms-hit.tree.get("fallen",0)>=1550
	var counts: Dictionary = Contract.items[hit.block].hits
	return hit.cell.y>=1 and counts.has(str(tool))


func _start_block(build: bool) -> void:
	var c: Vector3i = hit.cell
	var turn := _turn()
	var args := {"cell":[c.x,c.y,c.z],"block":hit.block,"rev":game.bag.rev,"turn":turn}
	if hit.has("target"):
		if build:
			return
		args.target = hit.target
		args.part = hit.part
	if build:
		game.bag.request("build",args)
	else:
		args.slot = game.bag.selected
		args.item = game.bag.hand()
		mining = game._action("mine",args)
		game.hands.stroke("mine")


func cancel() -> void:
	held = false
	paused_at.clear()
	_stop_task()


func _stop_task() -> void:
	if not mining.is_empty() and game.hands.action=="mine" and not game.hands.contact:
		game.hands.started = -1
	for uid in [mining,eating]:
		if not uid.is_empty():
			game._action("cancel",{"target":uid})
	_reset_task()


func _reset_task() -> void:
	mining = ""
	eating = ""
	duration = 0
	hits = 0
	required = 0
	sent = 0


func receive(m: Dictionary) -> void:
	if m.t == "hurt":
		hurt_until = Time.get_ticks_msec()+int(m.remaining) if m.remaining else 0
	elif m.uid == mining or m.uid == eating:
		if m.t == "progress":
			start = Time.get_ticks_msec()
			duration = int(m.duration)
			hits = int(m.hits)
			required = int(m.required)
			return
		if m.uid==mining and (m.ok or not m.reason.is_empty()):
			paused_at = _identity(hit)
		_reset_task()


func clear_sight(origin: Vector3, end: Vector3) -> bool:
	var ray := end-origin
	var length := ray.length()
	if length<0.01:
		return true
	var direction := ray/length
	var cell := Vector3i(origin.floor())
	var distance := 0.0
	var checked := {}
	while distance<length:
		if game.block(cell) not in [0,Contract.catalog.ids.water]:
			return false
		var at := Vector2i(cell.x>>4,cell.z>>4)
		if not checked.has(at):
			checked[at] = true
			for c in game.terrain.cylinders.get(at,[]):
				var to := Vector2(c[0]-origin.x,c[2]-origin.z)
				var axis := Vector2(direction.x,direction.z)
				var d := clampf(to.dot(axis)/maxf(1e-10,axis.length_squared()),0,length)
				var y := origin.y+direction.y*d
				if y>=c[1] and y<=c[1]+c[4] and (to-axis*d).length_squared()<c[3]*c[3]:
					return false
		var face := 0
		var next := INF
		for i in 3:
			if absf(direction[i])<0.000001:
				continue
			var t := (cell[i]+int(direction[i]>0)-origin[i])/direction[i]
			if t<next:
				next = t
				face = i
		distance = next
		cell[face] += 1 if direction[face]>0 else -1
	return true
