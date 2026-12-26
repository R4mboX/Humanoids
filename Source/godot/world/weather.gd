extends RefCounted
## The server owns civil dates and both weather frames. The client only needs
## monotonic elapsed time, independent of the workstation's clock and timezone.

const NAMES := ["weather.auto", "weather.clear", "weather.partly_cloudy", "weather.overcast", "weather.drizzle", "weather.rain",
	"weather.thunder", "weather.snow", "weather.fog", "weather.storm", "weather.blizzard"]
const SEASONS := ["weather.spring", "weather.summer", "weather.autumn", "weather.winter"]
var region := {}
var received := 0
var current := PackedFloat64Array()
var horizon := PackedFloat64Array()
var hour := 0.0
var day := 1
var season := 0
var autumn := 0.0
var sun := 0.0
var light := 0.0
var blend := 1.0
var wind := Vector2.ZERO
var motion_time := 0.0
var depth := 0.0
var strike := Vector2.ZERO
var bolt := 0
var phase := 0.0
var pulses := Vector2.ZERO
var drift := Vector2.ZERO
var cloud := 0.0
var rain := 0.0
var mist := 0.0
var snow := false
var temperature := 0.0
var storm := false
var wet := 0.0
var cover := 0.0
var id := 1
var trend := 0


func accept(packet: Dictionary, now: int) -> void:
	var r: Dictionary = packet.region
	if not packet.reset and not region.is_empty() and r.now < region.now:
		return
	# On live control changes and day boundaries the server also resets
	# its frames. Preserve the local sample so the front can fade in.
	if region.is_empty() or r.now<region.now:
		current.clear()
		horizon = PackedFloat64Array(r.horizon)
	region = r
	received = now
	day = int(r.clock.server_day)
	season = int(r.clock.season)
	# Remaining civil day, independent of the adjustable sun clock.
	autumn = 1.0-smoothstep(0.0,57600000.0,float(r.clock.next)) if season==2 else 0.0
	sun = r.clock.sun
	light = r.clock.day
	blend = r.clock.blend


func _sample(frame: Array, k: int, index: int, u: float, v: float) -> float:
	return lerpf(lerpf(frame[k][index], frame[k+1][index], u),
			lerpf(frame[k+3][index], frame[k+4][index], u), v)


func update(p: Array, now: int, delta: float) -> void:
	if region.is_empty():
		return
	var elapsed := maxf(0, now - received)
	hour = fposmod(region.clock.hour + elapsed / 3600000.0, 24.0)
	var a := clampf((p[0] - region.left) / 64.0, 0, 2)
	var b := clampf((p[2] - region.top) / 64.0, 0, 2)
	var i := mini(1, floori(a))
	var j := mini(1, floori(b))
	var k := j * 3 + i
	var t := minf(elapsed / 6000.0, 1)
	var weight := 1.0 if current.is_empty() else 1.0 - exp(-delta * 1.65)
	current.resize(11)
	for n in current.size():
		var from := _sample(region.frames[0], k, n, a-i, b-j)
		var to := _sample(region.frames[1], k, n, a-i, b-j)
		if n == 6:
			trend = int(signf(to - from))
		current[n] = lerpf(current[n], lerpf(from, to, t), weight)
	for n in horizon.size():
		horizon[n] = lerpf(horizon[n], region.horizon[n], weight)
	temperature = current[1]
	wind = Vector2(current[3], current[4])
	if Prefs.values.motion and not region.get("paused",false):
		motion_time += minf(0.2,delta)
		drift += wind*minf(0.2,delta)*2.65
	cloud = current[5]
	rain = current[6]
	mist = current[8]
	wet = current[9]
	cover = current[10]
	snow = temperature < 0.7
	storm = not snow and current[7] > 0.32 and rain > 0.13
	if storm:
		id = 6
	elif wind.length() > 0.78 and (not snow or season != 1 or region.mode != 0):
		id = 10 if snow and rain > 0.19 else 9
	elif rain > 0.04:
		id = 7 if snow else 4 if rain < 0.3 else 5
	else:
		id = 8 if mist > 0.43 else 3 if cloud > 0.623 else 2 if cloud > 0.31 else 1


func description() -> String:
	return tr("weather.sunny") if id == 1 and light > 0.5 else tr(NAMES[id])
