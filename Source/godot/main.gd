extends Node3D

@onready var eyes: Camera3D = $Eyes
@onready var meadow := $Meadow
var velocity_y := 0.0
var started := false


func _ready() -> void:
	eyes.position = Vector3(0.0, meadow.level(0, 7) + float(Contract.catalog.shapes.player.eye), 7.0)
	eyes.rotation.x = -0.12
	$Chime.stream = _make_chime()
	print("R4Craft ", Contract.version, " · ",
			RenderingServer.get_current_rendering_method(), " · ", OS.get_name())


func _make_chime() -> AudioStreamWAV:
	var wave := AudioStreamWAV.new()
	wave.mix_rate = 22050
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	var samples := PackedByteArray()
	samples.resize(wave.mix_rate * 2)
	for i in wave.mix_rate:
		var t := float(i) / wave.mix_rate
		var note := sin(TAU * 523.25 * t) + 0.5 * sin(TAU * 784.0 * t)
		var gain := minf(1, t * 80) * exp(-5.0 * t) * (1.0 - t)
		samples.encode_s16(i * 2, roundi(note * gain * 5200))
	wave.data = samples
	return wave


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		for action in ["forward", "back", "left", "right", "jump"]:
			Input.action_release(action)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if not started:
			started = true
			$Hud.hide_hint()
			$Chime.play()
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		eyes.rotation.y -= event.screen_relative.x * 0.002
		eyes.rotation.x = clampf(eyes.rotation.x - event.screen_relative.y * 0.002, -1.5, 1.5)


func _physics_process(delta: float) -> void:
	var direction := Input.get_vector("left", "right", "forward", "back")
	var move := Vector3(direction.x, 0, direction.y).rotated(Vector3.UP, eyes.rotation.y)
	var p := eyes.position + move * delta * float(Contract.catalog.motion.walk)
	p.x = clampf(p.x, -35, 35)
	p.z = clampf(p.z, -35, 35)
	var ground: float = meadow.level(p.x, p.z) + float(Contract.catalog.shapes.player.eye)
	if p.y <= ground and Input.is_action_just_pressed("jump"):
		velocity_y = 6.7
	velocity_y -= 18.0 * delta
	p.y = maxf(ground, p.y + velocity_y * delta)
	if p.y <= ground:
		velocity_y = 0.0
	eyes.position = p
