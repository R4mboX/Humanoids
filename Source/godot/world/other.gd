extends "res://world/figure.gd"
## Play between two confirmed poses. Never bridge teleports or predict remote input.

var carried := preload("res://world/held.gd").new()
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
var visible_check := 0.0
var float_height := 0.0


func setup(nickname: String, named := true) -> void:
	super(nickname,named)
	arms[1].add_child(carried)
	carried.position.y = -0.55
	var font := FontVariation.new()
	font.base_font = preload("res://ui/art/manrope.ttf")
	font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"):750}
	label.font = font
	label.font_size = 44
	label.outline_size = 12
	label.outline_modulate = Color("1b1935")
	label.hide()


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
		visible_check = 0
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
	visible_check -= delta
	if visible_check<=0:
		visible_check = 0.08
		var game := get_parent()
		var eye: Vector3 = game.eyes.position
		var top := global_position+Vector3.UP*1.6
		label.visible = visible and eye.distance_squared_to(top)<32*32 and not game.eyes.is_position_behind(top) \
				and game.aim.clear_sight(eye,top) and game.aim.clear_sight(eye,label.global_position)


func _pose(delta: float) -> void:
	var smooth := 1.0-exp(-14.0*delta)
	var pace := speed if elapsed<span+0.12 else 0.0
	amount = lerpf(amount,minf(1,pace/3.5),smooth)
	var sneak: bool = actor.slow and not actor.swim
	var running: bool = actor.run and not sneak
	var clock := server_time/1000.0+elapsed
	phase += delta*(13.0 if running else 6.4 if sneak else 9.0)
	var stride := sin(phase)*amount*(0.91 if running else 0.62)
	var bob := absf(cos(phase))*0.022*amount
	var left := -stride
	var right := stride
	var front := stride
	var back := -stride
	var lift := 0.0
	var lean := -0.23 if sneak else -0.09 if running and pace>1 else 0.0
	if actor.swim:
		lean = -0.88
		lift = 0.48
		left = 1.92+sin(clock*6.2)
		right = 1.92-sin(clock*6.2)
		front = -0.43+0.39*cos(clock*8.4)
		back = -0.43-0.39*cos(clock*8.4)
	elif not actor.body.ground and absf(actor.body.vy)>0.6:
		front = 0.48
		back = -0.45
		left = -0.41
		right = 0.42
	if actor.hand:
		right = 0.67+right*0.35
	var work := maxf(0,clock-actor.started*0.001)
	if actor.work=="eat":
		right = 2.03+0.18*sin(work*20)
	elif actor.work=="mine":
		right = 1.43+0.69*cos(work*14)
	elif actor.work:
		right = 0.63+0.97*sin(PI*clampf(work/0.34,0,1))
	rotation.x = lerpf(rotation.x,lean,smooth)
	scale.y = lerpf(scale.y,(0.85 if sneak else 1.0)+bob,smooth)
	float_height = lerpf(float_height,lift,smooth)
	position.y += float_height
	head.rotation.x = lerpf(head.rotation.x,clampf(actor.body.pitch-lean,-0.86,0.9),smooth)
	arms[0].rotation.x = lerpf(arms[0].rotation.x,left,smooth)
	arms[1].rotation.x = lerpf(arms[1].rotation.x,right,smooth)
	arms[1].rotation.z = lerpf(arms[1].rotation.z,-0.4 if actor.work=="eat" else 0.06,smooth)
	legs[0].rotation.x = lerpf(legs[0].rotation.x,front,smooth)
	legs[1].rotation.x = lerpf(legs[1].rotation.x,back,smooth)
