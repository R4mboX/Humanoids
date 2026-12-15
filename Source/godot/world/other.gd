extends "res://world/figure.gd"
## Play between two confirmed poses. Never bridge teleports or predict remote input.

var previous := Vector3.ZERO
var destination := Vector3.ZERO
var start_yaw := 0.0
var actor := {}
var server_time := 0
var elapsed := 0.0
var span := 0.1
var phase := 0.0
var speed := 0.0
var amount := 0.0
var name_extent := Vector2.ZERO
var name_pixel_size := 0.0
var float_height := 0.0


func setup(nickname: String, named := true) -> void:
	super(nickname,named)
	var font := FontVariation.new()
	font.base_font = preload("res://ui/art/manrope.ttf")
	font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"):750}
	label.font = font
	label.font_size = 44
	label.outline_size = 12
	label.outline_modulate = Color("1b1935")
	label.hide()
	name_pixel_size = label.pixel_size
	name_extent = (font.get_string_size(nickname,HORIZONTAL_ALIGNMENT_LEFT,-1,label.font_size) + Vector2.ONE*label.outline_size*2)*name_pixel_size


func retire() -> void:
	actor = {}
	label.hide()
	hide()


func snapshot(p: Dictionary, now: int) -> void:
	var a: Array = p.body.p
	var target := Vector3(a[0],a[1],a[2])
	var gap := (now-server_time)*0.001
	if actor.is_empty() or p.incarnation!=actor.incarnation or gap>0.48 or destination.distance_to(target)>3.0:
		float_height = 0.0
		position = target
		rotation.y = p.body.yaw
		phase = 0
		speed = 0
	else:
		speed = Vector2(target.x-destination.x,target.z-destination.z).length()/maxf(0.05,gap)
	previous = position-Vector3.UP*float_height
	destination = target
	start_yaw = rotation.y
	span = clampf(gap,0.05,0.2)
	actor = p
	server_time = now
	elapsed = 0
	dress(p.gear)
	carried.equip(int(p.hand))


func _process(delta: float) -> void:
	if actor.is_empty():
		return
	elapsed += delta
	var t := minf(1,elapsed/span)
	position = previous.lerp(destination,t)
	rotation.y = lerp_angle(start_yaw,actor.body.yaw,t)
	_pose(delta)
	# Players can pass through each other. Do not draw the inside of a
	# head or chest when the local camera crosses another player.
	var offset: Vector3 = get_parent().eyes.global_position-global_position
	visible = offset.y < -0.15 or offset.y > 2.15 or offset.x*offset.x+offset.z*offset.z > 0.58*0.58


func name_rect(camera: Camera3D) -> Rect2:
	var point := label.global_position
	var center := camera.unproject_position(point)
	var pixels := center.distance_to(camera.unproject_position(point+camera.global_basis.x))
	var extent := name_extent*pixels
	# All players arrive on the same meadow. A close name must still fit
	# between the status bars and the clock, even at the maximum name length.
	var screen := camera.get_viewport().get_visible_rect().size
	var factor := minf(1.0, minf(screen.x*0.36/maxf(extent.x,1.0),screen.y*0.072/maxf(extent.y,1.0)))
	label.pixel_size = name_pixel_size*factor
	extent *= factor
	return Rect2(center-extent*0.5,extent).grow(2)


func _pose(delta: float) -> void:
	var smooth := 1.0-exp(-14.0*delta)
	var motion := 1.0 if Prefs.values.motion else 0.15
	var pace := speed if elapsed<span+0.12 else 0.0
	amount = lerpf(amount,minf(1,pace/3.5),smooth)
	var sneak: bool = actor.slow and not actor.swim
	var running: bool = actor.run and not sneak
	var clock := server_time/1000.0+elapsed
	phase = fmod(phase+delta*minf(13.0,pace*2.25),TAU)
	var stride := sin(phase)*amount*motion*(0.91 if running else 0.62)
	var bob := absf(cos(phase))*0.022*amount*motion
	var left := -stride
	var right := stride
	var front := stride
	var back := -stride
	var lift := 0.0
	var lean := -0.23 if sneak else -0.09 if running and pace>1 else 0.0
	if actor.swim:
		lean = -0.88
		lift = 0.48
		left = 1.76+motion*sin(clock*5.4)
		right = 1.76-motion*sin(clock*5.4)
		front = -0.43+0.39*motion*cos(clock*8.4)
		back = -0.43-0.39*motion*cos(clock*8.4)
	elif not actor.body.ground and absf(actor.body.vy)>0.6:
		front = 0.48
		back = -0.45
		left = -0.41
		right = 0.42
	if actor.hand and not actor.swim:
		right = (1.42 if actor.hand==101 else 0.67)+right*0.35
	var work := maxf(0,clock-actor.started*0.001)
	if actor.hand==Contract.catalog.ids.rod and not actor.swim and actor.work!="swing":
		right = carried.ROD_ARM+stride*0.08
		var line = actor.get("line")
		var haul = actor.get("haul")
		if line!=null:
			var t: float = 0.5+(clock*1000-line.thrown)/Contract.catalog.timing.rod_cast_ms
			var forward := smoothstep(0.30,0.50,t)
			right += motion*(0.68*(smoothstep(0,0.30,t)-forward)-0.76*(forward-smoothstep(0.67,1,t)))
		elif haul!=null:
			right += motion*0.56*carried.pull_lift((clock*1000-haul.at)/Contract.catalog.timing.rod_pull_ms)
	elif actor.work=="eat":
		right = 2.03+0.13*motion*sin(work*20)
	elif actor.work=="mine":
		var grip: Dictionary = Contract.grips.get(str(actor.hand),{})
		var period: float = grip.get("duration",330)*0.001
		var point: float = grip.get("contact",0.56)
		right = 1.43-0.69*motion*cos(TAU*(work/period-point))
	elif actor.work in ["collect","pickup","harvest"]:
		var reach := sin(PI*clampf(work/0.33,0,1))*motion
		lean -= 0.21*reach
		right = 0.48+0.57*reach
	elif actor.work:
		right = 0.63+0.97*motion*sin(PI*clampf(work/0.34,0,1))
	rotation.x = lerpf(rotation.x,lean,smooth)
	scale.y = lerpf(scale.y,(0.85 if sneak else 1.0)+bob,smooth)
	float_height = lerpf(float_height,lift,smooth)
	position.y += float_height
	head.rotation.x = lerpf(head.rotation.x,clampf(actor.body.pitch-lean,-0.86,0.9),smooth)
	arms[0].rotation.z = lerpf(arms[0].rotation.z,-0.08-(0.27 if actor.swim else 0.0),smooth)
	arms[0].rotation.x = lerpf(arms[0].rotation.x,left,smooth)
	arms[1].rotation.x = lerpf(arms[1].rotation.x,right,smooth)
	arms[1].rotation.z = lerpf(arms[1].rotation.z,-0.4 if actor.work=="eat" else 0.35 if actor.swim else 0.08,smooth)
	legs[0].rotation.x = lerpf(legs[0].rotation.x,front,smooth)
	legs[1].rotation.x = lerpf(legs[1].rotation.x,back,smooth)
