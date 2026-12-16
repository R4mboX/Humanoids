extends RefCounted
## Pure geometry. A job owns references to immutable block arrays for one revision.
## Mesh coordinates are local to the chunk. The caller uploads the arrays.

const DIRS := [Vector3.UP, Vector3.DOWN, Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]
const U := [Vector3.RIGHT, Vector3.RIGHT, Vector3.BACK, Vector3.BACK, Vector3.RIGHT, Vector3.RIGHT]
const V := [Vector3.BACK, Vector3.BACK, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP]
const FLIP := [false, true, false, true, true, false]
const WATER := 5
const GLASS := 29
const WATER_STEP := 256
const LOWERING := 0.12

class Surface:
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var info := PackedVector2Array()
	var flows := PackedVector2Array()

	func quad(origin: Vector3, u: Vector3, v: Vector3, normal: Vector3, color: Color, id: int, job) -> void:
		var i := points.size()
		points.append(origin)
		points.append(origin + u)
		points.append(origin + u + v)
		points.append(origin + v)
		var open: float = job.exposure(origin+(u+v)*0.5,normal,id)
		for vertex in range(i,i+4):
			var p := points[vertex]
			color.a = job.light(p)
			if id==WATER:
				var flow: Vector2 = job.current(p)
				flows.append(flow)
				var surface: Vector3 = job.water_info(p)
				info.append(Vector2(surface.x,surface.y))
				color.g = surface.z
				color.r = maxf(0,open)
			else:
				info.append(Vector2(id,open))
			colors.append(color)
			normals.append(normal)
		indices.append_array(PackedInt32Array([i, i+1, i+2, i, i+2, i+3]))

	func arrays() -> Array:
		var result := []
		result.resize(Mesh.ARRAY_MAX)
		result[Mesh.ARRAY_VERTEX] = points
		result[Mesh.ARRAY_COLOR] = colors
		result[Mesh.ARRAY_TEX_UV] = info
		if not flows.is_empty():
			result[Mesh.ARRAY_TEX_UV2] = flows
		result[Mesh.ARRAY_NORMAL] = normals
		result[Mesh.ARRAY_INDEX] = indices
		return result

var at: Vector2i
var revision: int
var land := Surface.new()
var glass := Surface.new()
var water := Surface.new()
var meadow := PackedVector3Array()
var _blocks: PackedByteArray
var _east: PackedByteArray
var _west: PackedByteArray
var _south: PackedByteArray
var _north: PackedByteArray
var _colors: Dictionary
var _layer := 0
var _end: int
var _roof := PackedByteArray()
var _flow := PackedVector2Array()
var _edge := {}
var _depth := {}
var _faces := PackedInt32Array()


func _init(key: Vector2i, rev: int, chunks: Dictionary, palette: Dictionary, roof := PackedByteArray(), flow := PackedVector2Array()) -> void:
	_flow = flow
	for z in range(-1,2):
		for x in range(-1,2):
			var offset := Vector2i(x,z)
			_edge[offset] = chunks.get(key+offset,PackedByteArray())
	_roof = roof
	at = key
	revision = rev
	_colors = palette
	_blocks = chunks[key]
	_east = chunks.get(key + Vector2i.RIGHT, PackedByteArray())
	_west = chunks.get(key + Vector2i.LEFT, PackedByteArray())
	_south = chunks.get(key + Vector2i.DOWN, PackedByteArray())
	_north = chunks.get(key + Vector2i.UP, PackedByteArray())
	_end = _blocks.size() >> 8
	while _end>0 and _blocks.slice((_end-1)*256,_end*256).count(0)==256:
		_end -= 1
	_faces.resize(6 * 256)


func exposure(p: Vector3, normal: Vector3, id: int) -> float:
	var cell := Vector3i((p+normal*0.01).floor())
	if id!=WATER and cell.y>=0 and cell.y<_end:
		var data: PackedByteArray = _edge[Vector2i(cell.x>>4,cell.z>>4)]
		var i := (cell.x&15)+(cell.z&15)*16+cell.y*256
		var depth := 0
		while i<data.size() and data[i]==WATER and depth<9:
			depth += 1
			i += 256
		if depth>0:
			return -float(depth)
	return 1.0 if _roof.is_empty() or _roof[19+cell.x+18*cell.z]<=ceilf(p.y) else 0.0


func current(p: Vector3) -> Vector2:
	if _flow.size()!=9:
		return Vector2.ZERO
	var i := mini(1,int(p.x)>>3)
	var j := mini(1,int(p.z)>>3)
	var k := i+3*j
	var t := p.x*0.125-i
	return _flow[k].lerp(_flow[k+1],t).lerp(_flow[k+3].lerp(_flow[k+4],t),p.z*0.125-j)


func water_info(p: Vector3) -> Vector3:
	# A corner samples the same four columns in all jobs, including diagonals.
	var key := Vector3i(p.floor())
	if _depth.has(key):
		return _depth[key]
	var sum := 0
	var banks := 0
	var falls := 0
	for z in [key.z-1,key.z]:
		for x in [key.x-1,key.x]:
			var data: PackedByteArray = _edge[Vector2i(x>>4,z>>4)]
			var i: int = (x&15)+(z&15)*16+key.y*256
			if data.is_empty():
				continue
			var depth := 0
			while depth<9 and i>=0 and i<data.size() and data[i]==WATER:
				depth += 1
				i -= 256
			var above: int = (x&15)+(z&15)*16+(key.y+1)*256
			if depth==0:
				banks += 1
			elif above<data.size() and data[above]==WATER:
				falls += 1
			sum += depth
	var sample := Vector3(sum*0.25,minf(1.0,banks*0.54),minf(1.0,falls*0.57))
	_depth[key] = sample
	return sample


func light(point: Vector3) -> float:
	if _roof.is_empty():
		return 1.0
	var x := int(point.x)
	var z := int(point.z)
	var i := x+18*z
	var y := int(point.y)
	# Four shared columns agree on both sides of a chunk seam. A one-block
	# step casts a soft contact shadow, an overhang closes the hemisphere.
	var shade := mini(3,maxi(0,_roof[i]-y))+mini(3,maxi(0,_roof[i+1]-y))
	shade += mini(3,maxi(0,_roof[i+18]-y))+mini(3,maxi(0,_roof[i+19]-y))
	return maxf(0.06,1.0-shade*0.081-_roof[324+x+17*z]/255.0)


func advance(layers: int) -> bool:
	var until := mini(_layer + layers, _end)
	while _layer < until:
		_slice(_layer)
		_layer += 1
	return _layer == _end


func _opaque(data: PackedByteArray, y: int) -> bool:
	if data.is_empty():
		return false
	var slice := data.slice(y * 256, (y + 1) * 256)
	return not slice.has(0) and not slice.has(WATER) and not slice.has(GLASS)


func _slice(y: int) -> void:
	# The native byte operations skip open sky and deep, unbroken rock.
	var layer := _blocks.slice(y * 256, (y + 1) * 256)
	if layer.count(0) == 256:
		return
	if (y < _end - 1 and not layer.has(0) and not layer.has(WATER) and not layer.has(GLASS)
			and (y == 0 or _opaque(_blocks, y - 1)) and _opaque(_blocks, y + 1)
			and _opaque(_east, y) and _opaque(_west, y) and _opaque(_north, y) and _opaque(_south, y)):
		return
	_faces.fill(0)
	var mask := 0
	for local in 256:
		var i := y * 256 + local
		var b := _blocks[i]
		if b == 0:
			continue
		var top := _blocks[i+256] if y + 1 < _end else 0
		# One instance carries the whole patch. The height map keeps it on
		# exposed ground even with overhangs or a second floor in the chunk.
		if b==3 and top==0:
			var x := local&15
			var z := local>>4
			if _roof.is_empty() or _roof[19+x+18*z]==y+1:
				meadow.append(Vector3(x+0.5,y+1,z+0.5))
		# A shallow surface must not merge with a full-height water wall.
		var side := -b if b == WATER and top == 0 else b
		if top == 0 or (top == WATER and b != WATER) or (top == GLASS and b != GLASS):
			_faces[local] = side
			mask |= 1
		if y > 0 and (_blocks[i-256] == 0 or (_blocks[i-256] == WATER and b != WATER) or (_blocks[i-256] == GLASS and b != GLASS)):
			_faces[256 + local] = b
			mask |= 2
		var x := local & 15
		var z := local >> 4
		var other := _blocks[i+1] if x < 15 else (0 if _east.is_empty() else _east[i-15])
		if other == 0 or (other == WATER and b != WATER) or (other == GLASS and b != GLASS):
			_faces[512 + x*16 + z] = side
			mask |= 4
		elif side == WATER and other == WATER and (
				_blocks[i+1+256] if x < 15 else _east[i-15+256]) == 0:
			_faces[512 + x*16 + z] = WATER_STEP
			mask |= 4
		other = _blocks[i-1] if x > 0 else (0 if _west.is_empty() else _west[i+15])
		if other == 0 or (other == WATER and b != WATER) or (other == GLASS and b != GLASS):
			_faces[768 + x*16 + z] = side
			mask |= 8
		elif side == WATER and other == WATER and (
				_blocks[i-1+256] if x > 0 else _west[i+15+256]) == 0:
			_faces[768 + x*16 + z] = WATER_STEP
			mask |= 8
		other = _blocks[i+16] if z < 15 else (0 if _south.is_empty() else _south[i-240])
		if other == 0 or (other == WATER and b != WATER) or (other == GLASS and b != GLASS):
			_faces[1024 + local] = side
			mask |= 16
		elif side == WATER and other == WATER and (
				_blocks[i+16+256] if z < 15 else _south[i-240+256]) == 0:
			_faces[1024 + local] = WATER_STEP
			mask |= 16
		other = _blocks[i-16] if z > 0 else (0 if _north.is_empty() else _north[i+240])
		if other == 0 or (other == WATER and b != WATER) or (other == GLASS and b != GLASS):
			_faces[1280 + local] = side
			mask |= 32
		elif side == WATER and other == WATER and (
				_blocks[i-16+256] if z > 0 else _north[i+240+256]) == 0:
			_faces[1280 + local] = WATER_STEP
			mask |= 32
	for face in 6:
		if mask & (1 << face):
			_strips(y, face)


func _strips(y: int, face: int) -> void:
	var normal: Vector3 = DIRS[face]
	for row in 16:
		var offset := 256 * face + 16 * row
		var start := 0
		while start < 16:
			var id := _faces[offset + start]
			var end := start + 1
			while end < 16 and _faces[offset + end] == id and (id==0 or (absi(id)!=WATER and end-start<4)):
				if id>0 and face==0 and not _roof.is_empty() and (_roof[19+start+18*row]>y+1)!=(_roof[19+end+18*row]>y+1):
					break
				end += 1
			if id != 0:
				var p := Vector3(row, y, start) if face == 2 or face == 3 else Vector3(start, y, row)
				p += normal.max(Vector3.ZERO)
				var u: Vector3 = U[face] * (end-start)
				var v: Vector3 = V[face]
				# Close the lip where a full column meets a lowered water surface.
				if id == WATER_STEP:
					p.y += 1.0 - LOWERING
					v.y = LOWERING
					id = WATER
				elif id < 0:
					if face == 0:
						p.y -= LOWERING
					else:
						v.y = 1.0 - LOWERING
				var surface := water if absi(id) == WATER else glass if id == GLASS else land
				var color: Color = _colors[absi(id)]
				if face == 1:
					color = color.darkened(0.35)
				surface.quad(p, v if FLIP[face] else u, u if FLIP[face] else v, normal, color, absi(id), self)
			start = end
