extends RefCounted

const Movement = preload("res://world/movement.gd")
var physics: Movement
var state := {}
var confirmed := -1
var discarded := 0
var horizon := INF
var last := -1.0
var waiting := []
var keys := {}
var offset_x := 0.0
var offset_z := 0.0
var correction := 0.0


func _init(world, body: Dictionary) -> void:
	physics = Movement.new(world)
	state = body.duplicate(true)


func _clear_camera() -> void:
	offset_x = 0.0
	offset_z = 0.0


func reset(body: Dictionary) -> void:
	waiting.clear()
	state = body.duplicate(true)
	keys.clear()
	last = -1.0
	horizon = INF
	_clear_camera()


func sample(seq: int, input: Dictionary, now: float) -> float:
	var ms := clampf(now - last, 0.0, Contract.wire.limits.input_ms) if last >= 0 else 0.0
	if last < 0:
		horizon = now + Contract.catalog.timing.forecast_ms
	if ms > 0:
		var item := {"seq":seq, "keys":keys, "span":ms, "end":now}
		waiting.append(item)
		if waiting.size() > 100:
			waiting.pop_front()
		if now <= horizon:
			physics.advance(state, keys, ms)
	keys = input
	last = now
	if not keys.x and not keys.z:
		_clear_camera()
	return ms


func acknowledge(body: Dictionary, seq: int, dropped: int) -> void:
	if seq < confirmed:
		return
	if seq > confirmed and last >= 0:
		horizon = last + Contract.catalog.timing.forecast_ms
	confirmed = seq
	while not waiting.is_empty() and waiting.front().seq <= seq:
		waiting.pop_front()
	var old: Array = state.p
	state = body.duplicate(true)
	for item in waiting:
		if item.end <= horizon:
			physics.advance(state, item.keys, item.span)
	var x: float = old[0] - state.p[0]
	var y: float = old[1] - state.p[1]
	var z: float = old[2] - state.p[2]
	correction = sqrt(x*x + y*y + z*z)
	offset_x += x
	offset_z += z
	var limit: float = Contract.catalog.motion.correction
	if (dropped != discarded or correction > limit or offset_x**2 + offset_z**2 > limit**2
			or keys.is_empty() or (not keys.x and not keys.z) or not state.ground or absf(y) > 0.001):
		_clear_camera()
	discarded = dropped


func draw(now: float) -> Dictionary:
	var next := state.duplicate(true)
	if last >= 0:
		physics.advance(next, keys, clampf(minf(now, horizon) - last, 0.0, Contract.wire.limits.input_ms))
	return next


func camera(body: Dictionary, dt: float) -> Array:
	var p: Array = body.p
	if absf(offset_x) + absf(offset_z) < 0.0001:
		return p
	var view := [p[0] + offset_x, p[1], p[2] + offset_z]
	if (not body.ground or not physics.free_at(view)
			or not physics.free_at([p[0] + offset_x * 0.5, p[1], p[2] + offset_z * 0.5])):
		_clear_camera()
		return p
	var decay := exp(-dt / Contract.catalog.motion.decay)
	offset_x *= decay
	offset_z *= decay
	return view
