extends RefCounted
## Physics uses arrays of 64-bit floats like Rust. Only render positions become Vector3.

var world
var m: Dictionary = Contract.catalog.motion
var shape: Dictionary = Contract.catalog.shapes.player
var water := int(Contract.catalog.ids.water)


func _init(terrain) -> void:
	world = terrain


static func obstacles(objects: Array, parts: Array = []) -> Array:
	var result := []
	var shapes: Dictionary = Contract.catalog.shapes
	for tree in objects:
		if tree.kind != 0:
			var kind := int(tree.kind)
			if shapes.objects.has(str(kind)):
				var dim: Array = shapes.objects[str(kind)]
				var part := -6 if kind==8 else -4 if kind>=4 else -2
				parts.append([tree.x,tree.y,tree.z,dim[0],dim[1],tree,part])
			continue
		var size := float(tree.get("size", 1.0))
		if not tree.get("fallen", 0):
			var thresholds: Array = Contract.catalog.timing.tree_ms
			var age: float = tree.get("age", INF)
			var stage := int(age >= thresholds[0]) + int(age >= thresholds[1])
			var dim: Array = shapes.tree[stage]
			result.append([tree.x, tree.y, tree.z, dim[0] * size, dim[1] * size,tree,-1])
			continue
		if tree.get("stump", false):
			result.append([tree.x, tree.y, tree.z, shapes.stump[0] * size, shapes.stump[1] * size,tree,-3])
		var log_shape: Dictionary = shapes.log
		for i in int(log_shape.segments):
			if int(tree.get("cuts", 0)) & (1 << i):
				continue
			var d: float = (log_shape.offset + (i + 0.5) * log_shape.length) * size
			for mark in log_shape.centers:
				var reach: float = d + mark * size
				result.append([tree.x + cos(tree.angle) * reach, tree.y + 0.09 * size + tree.get("slope", 0) * d,
						tree.z + sin(tree.angle) * reach, log_shape.part[0] * size, log_shape.part[1] * size,tree,i])
	parts.append_array(result)
	return result


func _foot(p: Array, feet: float, head: float) -> float:
	var top := -INF
	var r: float = shape.radius
	var low := feet + 0.0001
	var high := head - 0.0001
	for ship in world.ships.values():
		var at: Vector3 = ship.position
		var x: float = p[0]-at.x
		var z: float = p[2]-at.z
		if absf(x)>5+r or absf(z)>5+r or high<=at.y or low>=at.y+5:
			continue
		for b in Contract.catalog.shapes.ship:
			if x+r>b[0] and x-r<b[3] and z+r>b[2] and z-r<b[5] and low<at.y+b[4] and high>at.y+b[1]:
				top = maxf(top,at.y+b[4])
	for x in range(floori(p[0] - r), floori(p[0] + r) + 1):
		for z in range(floori(p[2] - r), floori(p[2] + r) + 1):
			var key := Vector2i(x >> 4, z >> 4)
			if not world.blocks.has(key):
				return INF
			var blocks: PackedByteArray = world.blocks[key]
			var index := (x & 15) + 16 * (z & 15)
			for y in range(floori(low), mini(ceili(high), int(Contract.catalog.world.height))):
				var id := -1 if y < 0 else int(blocks[index + 256 * y])
				if (id != 0 and id != water) or world.benches.has(Vector3i(x,y,z)):
					top = maxf(top, y + 1)
	var cx := floori(p[0]) >> 4
	var cz := floori(p[2]) >> 4
	for x in range(cx - 1, cx + 2):
		for z in range(cz - 1, cz + 2):
			for t in world.cylinders.get(Vector2i(x, z), []):
				if t[1] < high and t[1] + t[4] > low and (p[0]-t[0])**2 + (p[2]-t[2])**2 < (r+t[3])**2:
					top = maxf(top, t[1] + t[4])
	return top


func free_at(p: Array) -> bool:
	return _foot(p, p[1], p[1] + shape.height) == -INF


func _contact(p: Array, axis: int, old: float) -> void:
	var delta: float = p[axis] - old
	if delta == 0:
		return
	var unit: float = signf(delta) * m.precision
	var safe := 0
	var blocked := ceili(delta / unit)
	while blocked - safe > 1:
		var probe := (safe + blocked) >> 1 if safe else 1
		p[axis] = old + probe * unit
		if free_at(p):
			safe = probe
		else:
			blocked = probe
	p[axis] = old + safe * unit


func _bank(p: Array, axis: int, old: float, line: float) -> float:
	var top := _foot(p, p[1], line + 1)
	if top < line or top > line + 1 or _foot(p, top, top + shape.height) != -INF:
		return -INF
	var approach := p.duplicate()
	approach[axis] = old
	if _foot(approach, p[1], top + shape.height) != -INF:
		return -INF
	approach[axis] += signf(p[axis] - old) * m.bank_distance
	approach[1] = top
	if not free_at(approach) or _foot(approach, top - 0.12, top + 0.001) != top:
		return -INF
	return top


func advance(body: Dictionary, keys: Dictionary, ms: float) -> void:
	while ms > 0.000001:
		var slice := minf(Contract.catalog.timing.step_ms, ms)
		_step(body, keys, slice * 0.001)
		ms -= slice


func _step(b: Dictionary, i: Dictionary, dt: float) -> void:
	var p: Array = b.p
	var x := floori(p[0])
	var y := floori(p[1])
	var z := floori(p[2])
	var key := Vector2i(x >> 4, z >> 4)
	if not world.blocks.has(key):
		return
	var blocks: PackedByteArray = world.blocks[key]
	var index := (x & 15) + 16 * (z & 15) + 256 * y
	var dive := index >= 0 and index + 256 < blocks.size() and blocks[index + 256] == water
	if not i.jump or dive:
		b.landed = false
	var line := -INF
	if i.jump:
		if b.shore != null:
			line = b.shore
		elif not dive and index >= 0 and index < blocks.size() and blocks[index] == water:
			line = y + 1.0
	b.shore = null
	if i.jump and not b.landed and (b.ground or dive):
		b.vy = m.swim_jump if dive or line != -INF else m.jump
	b.vy = maxf(-m.sink, b.vy - dt * m.water_gravity) if dive else maxf(-m.fall, b.vy - dt * m.gravity)
	var speed: float = m.swim if dive else m.slow if i.slow else m.run if i.run else m.walk
	speed *= dt * (m.hunger if b.starving else 1.0) / maxf(1, sqrt(i.x * i.x + i.z * i.z))
	var c := cos(i.yaw)
	var s := sin(i.yaw)
	for axis in [0, 2]:
		var old: float = p[axis]
		p[axis] += speed * (i.x * c + i.z * s if axis == 0 else i.z * c - i.x * s)
		var feet: float = p[1]
		var step := _foot(p, feet, feet + shape.height)
		if step == -INF:
			if i.slow and b.ground and not dive and _foot(p, feet - m.ledge, feet + 0.1) == -INF:
				p[axis] = old
			continue
		var bank := -INF
		if line != -INF and p[axis] != old and feet >= line - 1 and feet < line + 1:
			bank = _bank(p, axis, old, line)
		if bank != -INF:
			if bank - feet <= dt * m.bank_speed + 0.001:
				p[1] = bank
				b.vy = 0.0
				b.landed = true
				b.shore = null
			else:
				_contact(p, axis, old)
				b.shore = line
				b.vy = m.bank_speed
		elif (b.ground or dive) and step <= feet + m.step and _foot(p, step, step + shape.height) == -INF:
			p[1] = step
		else:
			_contact(p, axis, old)
	b.ground = false
	var count := maxi(1, ceili(absf(b.vy * dt / m.vertical_slice)))
	for n in count:
		var next: float = p[1] + b.vy * dt / count
		var top := _foot(p, next, next + shape.height)
		if top != -INF:
			if b.vy < 0 and is_finite(top):
				p[1] = top
				b.ground = true
			b.vy = 0.0
			break
		if next <= Contract.catalog.world.height + 5:
			p[1] = next
