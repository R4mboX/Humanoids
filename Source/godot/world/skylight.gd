extends RefCounted
## A column stores the first open cell above its highest opaque block. Each
## meshing job gets a private border and the trees casting shade into that area.
var heights := {}
var stops := {}
var foliage := {}


func put(at: Vector2i, data: PackedByteArray) -> void:
	var end := data.size()>>8
	while end>0 and data.slice((end-1)*256,end*256).count(0)==256:
		end -= 1
	var roof := PackedByteArray()
	roof.resize(256)
	var floor_y := PackedFloat32Array()
	floor_y.resize(256)
	for i in 256:
		roof[i] = _surface(data,i,floor_y,end)
	heights[at] = roof
	stops[at] = floor_y


func _surface(data: PackedByteArray, i: int, floor_y: PackedFloat32Array, end: int) -> int:
	floor_y[i] = 0
	for y in range(end-1,-1,-1):
		var id := data[i+256*y]
		if id!=0 and floor_y[i]==0:
			floor_y[i] = y+(0.88 if id==5 else 1.0)
		if id!=0 and id!=5 and id!=29:
			return y+1
	return 0


func edit(at: Vector2i, data: PackedByteArray, index: int) -> void:
	var i := index&255
	heights[at][i] = _surface(data,i,stops[at],data.size()>>8)


func trees(at: Vector2i, objects: Array) -> void:
	var list := []
	for t in objects:
		if t.kind==0 and not t.get("fallen",0) and t.get("age",INF)>=Contract.catalog.timing.tree_ms[0]:
			var r: float = 3.6*t.get("size",1.0) if t.get("age",INF)>=Contract.catalog.timing.tree_ms[1] else 1.0
			list.append(Vector4(t.x,t.y+2*r,t.z,r))
	foliage[at] = list


func forget(at: Vector2i) -> void:
	heights.erase(at)
	stops.erase(at)
	foliage.erase(at)


func rain_floor(x: int, z: int) -> float:
	var key := Vector2i(x>>4,z>>4)
	return stops[key][(x&15)+16*(z&15)] if stops.has(key) else -1.0


func roof_at(x: int, z: int) -> int:
	var key := Vector2i(x>>4,z>>4)
	return heights[key][(x&15)+16*(z&15)] if heights.has(key) else -1


func sample(at: Vector2i) -> PackedByteArray:
	var surface := PackedByteArray()
	surface.resize(18*18+17*17)
	for z in range(-1,17):
		for x in range(-1,17):
			surface[19+x+18*z] = maxi(0,roof_at(at.x*16+x,at.y*16+z))
	for dz in range(-1,2):
		for dx in range(-1,2):
			for t: Vector4 in foliage.get(at+Vector2i(dx,dz),[]):
				var u := t.x-at.x*16
				var v := t.z-at.y*16
				for z in range(maxi(0,ceili(v-t.w)),mini(17,ceili(v+t.w))):
					for x in range(maxi(0,ceili(u-t.w)),mini(17,ceili(u+t.w))):
						var shade := 1.0-smoothstep(t.w*0.25,t.w,Vector2(x-u,z-v).length())
						var i := 324+x+17*z
						surface[i] = maxi(surface[i],roundi(shade*87))
	return surface
