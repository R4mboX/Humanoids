extends Node
## A single conductor survives the change from title to game. The score is a
## compact list of scale degrees. Only the next bar and its echoes are queued.

const BRIGHT := [0,2,4,5,7,9,11]
const DARK := [0,2,3,5,7,8,10]
const PAD := preload("res://audio/pad.wav")
const FELT := preload("res://audio/felt.wav")
const BELL := preload("res://audio/bell.wav")
const TITLE := preload("res://audio/alien_cave.ogg")
const POLYPHONY := 32
var title := AudioStreamPlayer.new()
var fade := 0.0
var scores: Dictionary
var scene := "menu"
var current := ""
var previous := ""
var score := []
var notes := []
var voices := []
var bar := 0
var next_bar := 0.0
var clock := 0.0
var due := 0.0
var started := 0.0
var ended := -1.0
var focused := true
var unlocked := not OS.has_feature("web")
var audible := false
var effects: Dictionary[String, AudioStream] = {}
var rng := RandomNumberGenerator.new()


func effect(key: String) -> AudioStream:
	if not effects.has(key):
		effects[key] = load("res://audio/"+key+".wav")
	return effects[key]


func _ready() -> void:
	title.bus = "music"
	title.stream = TITLE
	title.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(title)
	scores = JSON.parse_string(FileAccess.get_file_as_string("res://audio/scores.json"))
	Prefs.changed.connect(_mix)
	_mix()


func _input(e: InputEvent) -> void:
	if not unlocked and (e is InputEventMouseButton or e is InputEventKey or e is InputEventScreenTouch) and e.is_pressed():
		unlocked = true
		_mix()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		focused = false
	elif what in [NOTIFICATION_APPLICATION_FOCUS_IN,NOTIFICATION_WM_WINDOW_FOCUS_IN]:
		focused = true
	else:
		return
	if is_node_ready():
		_mix()


func _mix() -> void:
	audible = focused and unlocked and Prefs.values.volume>0.0
	AudioServer.set_bus_mute(0,not audible)
	title.stream_paused = not audible or Prefs.values.music==0.0
	for voice in voices:
		voice.player.stream_paused = not audible or Prefs.values.music==0.0


func mood(weather, cave: bool) -> void:
	if cave:
		scene = "cave"
	elif weather.storm:
		scene = "storm"
	elif weather.rain>0.16 and not weather.snow:
		scene = "rain"
	elif weather.season==3 or weather.snow:
		scene = "winter"
	elif absf(weather.sun)<0.19:
		scene = "dawn" if weather.hour<12 else "dusk"
	else:
		scene = "night" if weather.sun<0 else "day"


func _start() -> void:
	current = scene
	var choices: Array = scores[current].filter(func(s: Array): return s[0]!=previous)
	score = choices[rng.randi_range(0,choices.size()-1)]
	previous = score[0]
	started = clock
	next_bar = clock+0.1
	bar = 0
	ended = -1.0


func _finish(change: bool) -> void:
	ended = clock
	due = clock+(6.0 if change else rng.randf_range(310,900))
	score = []
	notes.clear()


func _note(degree: int, offset: float, length: float, level: float, pad := false) -> void:
	var scale := DARK if current in ["night","rain","dusk","storm","cave"] else BRIGHT
	var key := int(score[1])+int(scale[posmod(degree,7)])+12*floori(degree/7.0)
	var pitch := pow(2.0,(key-(48 if pad else 69))/12.0)
	var sample := PAD if pad else BELL if current=="winter" else FELT
	var at := next_bar+offset
	var pan := 0.42*sin(bar+degree)
	notes.append([at,sample,pitch,length,level,pan,pad])
	if not pad:
		var cave := current=="cave"
		notes.append([at+(0.84 if cave else 0.432),sample,pitch,length,level*(0.53 if cave else 0.23),-pan,false])


func _measure() -> void:
	var beat := 60.0/float(score[2])
	var part := bar>>3
	var dark := current in ["storm","cave","night","dusk","rain"]
	var chord := int(score[3][bar%8])
	_note(chord-7,0,beat*7,0.037,true)
	_note(chord+4,0.22*beat,beat*6,0.018,true)
	if part!=0 or current=="dawn":
		_note(chord+2,0.5*beat,beat*5,0.017,true)
	if current in ["dawn","rain"] or (part==3 and not dark):
		for k in 6:
			_note(chord+[0,2,4,7,4,2][k],k*0.5*beat,2.8,0.019)
	if (part!=4 or bar%2==0) and bar!=47:
		var melody: String = score[4]
		for n in 4:
			var digit := melody[((bar%4)*4+n+(8 if bar%8>=4 else 0))%melody.length()]
			if digit==" " or (part==0 and n%2==1):
				continue
			var degree: int = int(digit)+[0,0,2,4,-3,0][part]+(2 if bar%8>=4 else 0)
			degree += 0 if current in ["cave","storm"] else 7
			_note(degree,(n+0.04*sin(bar+n)+0.05)*beat,beat*(5 if dark else 3.3),0.043,current=="storm")
	next_bar += 4*beat
	bar += 1


func _play(n: Array) -> void:
	var voice: Dictionary
	for slot in voices:
		if not slot.active:
			voice = slot
			break
	if voice.is_empty():
		if voices.size()>=POLYPHONY:
			return
		var p := AudioStreamPlayer2D.new()
		p.bus = "music"
		p.max_distance = 4800
		add_child(p)
		voice = {"player":p}
		voices.append(voice)
	var player: AudioStreamPlayer2D = voice.player
	var center := get_viewport().get_visible_rect().size*0.5
	player.position = center+Vector2.RIGHT*center.x*n[5]
	player.stream = n[1]
	player.pitch_scale = n[2]
	player.volume_db = -74
	voice.active = true
	voice.note = n
	player.play()


func _title(delta: float) -> void:
	if scene=="menu":
		if not score.is_empty():
			_finish(true)
		# Let the recording finish naturally before starting a fresh fade.
		if not title.playing:
			fade = 0.0
			title.volume_db = -80
			title.play()
		fade = move_toward(fade,1.0,delta/2.0)
	elif title.playing:
		fade = move_toward(fade,0.0,delta/1.5)
		if fade==0:
			title.stop()
	if title.playing:
		title.volume_db = linear_to_db(maxf(0.0001,0.2*smoothstep(0,1,fade)))


func _process(delta: float) -> void:
	if not audible or Prefs.values.music==0:
		if scene!="menu" and title.playing:
			title.stop()
			fade = 0.0
		return
	clock += minf(0.35,delta)
	_title(minf(0.35,delta))
	if scene not in ["menu","joining"] and not title.playing and score.is_empty() and clock>=due:
		_start()
	if not score.is_empty():
		if bar>=48 and clock>=next_bar:
			_finish(false)
		elif bar<48 and clock+0.42>=next_bar:
			_measure()
	for i in range(notes.size()-1,-1,-1):
		if notes[i][0]<=clock:
			_play(notes[i])
			notes.remove_at(i)
	var gain := minf(1.0,(clock-started)/5.0)
	if ended>=0:
		gain *= exp(-(clock-ended)/1.15)
	for slot in voices:
		if not slot.active:
			continue
		var n: Array = slot.note
		var age: float = clock-n[0]
		var phase: float = age/n[3]
		var player: AudioStreamPlayer2D = slot.player
		if phase>=1 or not player.playing or (ended>=0 and clock-ended>5.9):
			player.stop()
			slot.active = false
			continue
		var env := 1.0-smoothstep(0.65,1,phase)
		if n[6]:
			env = minf(1.0,phase/0.36)*exp(-maxf(0,phase-0.36)*12.6)
		player.volume_db = linear_to_db(maxf(0.0001,env*gain*n[4]*1.68))
