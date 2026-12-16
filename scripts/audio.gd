extends Node
## Offline sound design. Synthesize small reusable PCM voices once, then let
## Godot's mixer handle pitched playback, overlaps and seamless loop points.

const RATE := 22050
const SCORES := {
	"hall": [0.39, [50,57,62,66,69,66,62,57, 47,54,59,62,66,62,59,54,
		43,50,59,62,64,62,59,50, 45,52,61,64,69,64,61,52]],
	"flight": [0.28, [50,57,62,69,66,57,64,69, 52,59,64,71,67,59,66,71,
		55,62,67,74,71,62,69,74, 57,64,69,76,73,64,71,76]],
	"space": [0.92, [38,57,66,76,69,62,57,69, 35,54,62,73,66,59,54,66,
		31,50,59,69,62,55,50,62, 33,52,61,71,64,57,52,64]]
}

var music := 22.0
var effects := 70.0
var mode := ""
var beat := 0
var next_note := 0.0
var stride := 0.0
var last_hook := 0.0
var grate_delay := 5.0
var stage := 0
var scene_id := 0
var random := RandomNumberGenerator.new()
var voices := {}
var gains := {}
var melody: Array[AudioStreamPlayer]
var chord: Array[AudioStreamPlayer]
var hum: AudioStreamPlayer
var roar: AudioStreamPlayer
var scrape: AudioStreamPlayer
var boot: AudioStreamPlayer
var ignition: AudioStreamPlayer
var muted_driver := AudioServer.get_driver_name() == "Dummy"


func _ready():
	random.seed = 8962
	melody = bank("keys",2.5,12)
	chord = bank("pad",4.0,12)
	hum = voice("hum",2.0)
	roar = voice("roar",2.0)
	scrape = voice("scrape",1.3)
	boot = voice("step",.27)
	ignition = voice("ignition",1.4)


func bank(kind: String, seconds: float, count: int) -> Array[AudioStreamPlayer]:
	var pool: Array[AudioStreamPlayer] = [voice(kind,seconds)]
	for i in count-1:
		var player := AudioStreamPlayer.new()
		player.stream = pool[0].stream
		add_child(player)
		voices[player] = kind
		level(player,0)
		pool.append(player)
	return pool


func voice(kind: String, seconds: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	var sample := AudioStreamWAV.new()
	sample.mix_rate = RATE
	sample.format = AudioStreamWAV.FORMAT_16_BITS
	var frames := int(seconds*RATE)
	if kind in ["hum","roar"]:
		sample.loop_mode = AudioStreamWAV.LOOP_FORWARD
		sample.loop_end = frames
	var pcm := PackedByteArray()
	pcm.resize(frames*2)
	var low := 0.0
	var mid := 0.0
	for i in frames:
		var t := float(i)/RATE
		var phase := TAU*t
		var noise := random.randf_range(-1,1)
		low += (noise-low)*.042
		mid += (noise-mid)*.23
		var amplitude := 0.0
		match kind:
			"keys":
				amplitude = (.5*sin(phase*261.63)+.18*sin(phase*524.2)*exp(-4*t)+.06*sin(phase*788))*exp(-2.6*t)
			"pad":
				amplitude = (.27*sin(phase*261.3)+.27*sin(phase*262.0)+.07*sin(phase*523))*pow(sin(PI*t/seconds),2)
			"hum":
				amplitude = .08*sin(phase*60)+.035*sin(phase*121)+low+.24*mid
			"roar":
				amplitude = tanh(3.9*low+.65*mid+.09*noise+.15*sin(phase*49))
			"scrape":
				var friction := phase*433+sin(phase*4)*2+sin(phase*21)
				amplitude = (.1*sin(friction)+.06*sin(friction*2.7)+mid)*sin(PI*t/seconds)
			"step":
				amplitude = (.74*sin(phase*93+4*sin(phase*4))+mid)*exp(-26*t)
				amplitude += (.32*noise+.17*sin(phase*443))*exp(-45*absf(t-.054))
			"ignition":
				amplitude = tanh(5*low+.7*mid+.65*sin(phase*(96-28*t)))*exp(-2*t)
		var fade := minf(1,minf(t/.004,(seconds-t)/.012))
		pcm.encode_s16(i*2,int(clampf(amplitude*fade,-1,1)*32767))
	sample.data = pcm
	player.stream = sample
	player.name = kind
	add_child(player)
	voices[player] = kind
	level(player,0)
	return player


func level(player: AudioStreamPlayer, gain: float):
	gains[player] = gain
	var volume := music if voices[player] in ["keys","pad"] else effects
	player.volume_linear = gain*volume*.01


func volume_changed(key: String, value: float):
	set(key,value)
	for player in voices:
		level(player,gains[player])


func loop_level(player: AudioStreamPlayer, target: float, dt: float):
	var gain := lerpf(gains[player],target,1-exp(-8*dt))
	if target==0 and gain<.0005:
		player.stop()
		gain = 0
	elif not player.playing and not muted_driver:
		player.play()
	level(player,gain)


func note(pool: Array[AudioStreamPlayer], midi: int, gain: float):
	var player: AudioStreamPlayer = pool.pop_front()
	pool.append(player)
	player.pitch_scale = pow(2.,(midi-60)/12.)
	level(player,gain)
	if not muted_driver:
		player.play()


func score(dt: float):
	next_note -= dt
	if next_note>0:
		return
	var phrase: Array = SCORES[mode]
	var tones: Array = phrase[1]
	next_note = phrase[0]
	if beat%8==0:
		note(chord,tones[beat],.17)
		note(chord,tones[beat]+7,.17)
	if mode=="space":
		note(chord,tones[beat],.17)
		if beat%4==3:
			note(melody,tones[beat],.075)
	elif beat%8!=7:
		note(melody,tones[beat],.135)
	beat = (beat+1)%tones.size()


func _process(dt: float):
	var scene := get_tree().current_scene
	if not scene:
		return
	var hall: bool = scene.scene_file_path==get_parent().HALL
	var flight: bool = scene.scene_file_path==get_parent().PAD
	var current := ""
	var power := 0.0
	if scene.get_instance_id()!=scene_id:
		scene_id = scene.get_instance_id()
		stage = 0
		stride = 0
		last_hook = scene.hook_y if hall else 0
		for player in [boot,ignition,scrape]:
			player.stop()
	if hall:
		current = "hall"
	elif flight:
		current = "space" if scene.rocket.altitude()>=scene.world.top else "flight"
	if current!=mode:
		mode = current
		next_note = 0
		beat = 0
	if current:
		score(dt)
	var paused := get_tree().paused
	if hall and not paused:
		workshop(scene,dt)
	if flight and not paused and not scene.finished:
		if scene.rocket.delivered_thrust>0:
			power = clampf(scene.rocket.delivered_thrust/122000.,0,1)
			if stage!=scene.stage:
				stage = scene.stage
				level(ignition,.46)
				if not muted_driver:
					ignition.play()
	roar.pitch_scale = .81+.39*power
	loop_level(roar,.39*sqrt(power),dt)
	loop_level(hum,.13 if hall else 0.,dt)


func workshop(scene: Node, dt: float):
	var player: CharacterBody3D = scene.player
	if player.is_on_floor():
		var velocity := player.get_real_velocity()
		stride += Vector2(velocity.x,velocity.z).length()*dt
		if stride>=1.88:
			stride = 0
			boot.pitch_scale = random.randf_range(.9,1.12)
			level(boot,.40)
			if not muted_driver:
				boot.play()
	grate_delay -= dt
	var moving := absf(scene.hook_y-last_hook)>.001
	last_hook = scene.hook_y
	if (moving or grate_delay<=0) and not scrape.playing:
		scrape.pitch_scale = random.randf_range(.52,.92)
		level(scrape,.13 if moving else .047)
		if not muted_driver:
			scrape.play()
		grate_delay = random.randf_range(12,26)
