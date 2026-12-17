extends Node
## Offline sound design. Synthesize small reusable PCM voices once, then let
## Godot's mixer handle pitched playback, overlaps and seamless loop points.

const RATE := 22050
const SCORES := {
	"hall": [.29, [62,0,66,69, 71,69,0,64, 66,0,64,62, 0,57,59,61,
		62,66,0,71, 74,0,73,71, 69,64,66,0, 0,0,57,61,
		62,0,66,69, 76,74,0,71, 69,0,66,64, 66,0,64,61,
		59,62,0,66, 69,0,66,62, 64,61,57,0, 62,0,0,0]],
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
var machinery: Array[AudioStreamPlayer]
var next_machine := 0
var dispatch: AudioStreamPlayer
var boot: AudioStreamPlayer
var ignition: AudioStreamPlayer
var slosh: AudioStreamPlayer
var muted_driver := AudioServer.get_driver_name() == "Dummy"


func _ready():
	random.seed = 8962
	melody = bank("keys",2.5,12)
	chord = bank("pad",4.0,12)
	hum = voice("hum",3.0)
	roar = voice("roar",4.0)
	scrape = voice("scrape",1.3)
	machinery = [voice("valve",1.6),voice("press",1.2),voice("hoist",2.7),scrape]
	boot = voice("step",.27)
	ignition = voice("ignition",1.4)
	slosh = voice("splash",1.5)
	dispatch = AudioStreamPlayer.new()
	dispatch.stream = machinery[0].stream
	dispatch.pitch_scale = 1.33
	add_child(dispatch)
	voices[dispatch] = "valve"
	level(dispatch,.21)


func splash(power: float):
	level(slosh,clampf(.18+.18*power,0,.5))
	slosh.pitch_scale = clampf(1.25-.25*power,.8,1.3)*random.randf_range(.94,1.06)
	if not muted_driver: slosh.play()


func release_air():
	if not muted_driver: dispatch.play()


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
	var overlap := 0
	if kind in ["hum","roar"]:
		sample.loop_mode = AudioStreamWAV.LOOP_FORWARD
		sample.loop_end = frames
		overlap = int(RATE*.22)
	var preroll := PackedFloat32Array()
	preroll.resize(overlap)
	var pcm := PackedByteArray()
	pcm.resize(frames*2)
	var low := 0.0
	var mid := 0.0
	var body := 0.0
	var sub := 0.0
	var air := 0.0
	for i in frames+overlap:
		var t := float(i)/RATE
		var phase := TAU*t
		var noise := random.randf_range(-1,1)
		low += (noise-low)*.042
		mid += (noise-mid)*.23
		body += (low-body)*.055
		sub += (body-sub)*.009
		air += (mid-air)*.34
		var amplitude := 0.0
		match kind:
			"keys":
				amplitude = (.5*sin(phase*261.63)+.18*sin(phase*524.2)*exp(-4*t)+.06*sin(phase*788))*exp(-2.6*t)
			"pad":
				amplitude = (.27*sin(phase*261.3)+.27*sin(phase*262.0)+.07*sin(phase*523))*pow(sin(PI*t/seconds),2)
			"hum":
				amplitude = .09*sin(phase*60)+.045*sin(phase*121)+1.4*body+.24*air
			"roar","ignition":
				# Broad pressure fluctuations, turbulent air and a soft startup thump.
				var surge := .94+.09*sin(phase*1.17)+.055*sin(phase*3.71)
				amplitude = (5.8*(body-sub)+.56*air)*surge
				if kind=="ignition":
					amplitude = (amplitude+.51*sin(phase*(96-28*t)))*smoothstep(0,.085,t)*exp(-2.6*t)
			"valve":
				amplitude = (.8*(mid-low)+.14*(noise-mid))*smoothstep(0,.09,t)*exp(-2*t)
			"press":
				for hit in [t,t-.29]:
					if hit>=0:
						amplitude += (.39*sin(TAU*hit*94)+1.1*air)*exp(-32*hit)*smoothstep(0,.004,hit)
						amplitude += (.14*sin(TAU*hit*418)+.055*sin(TAU*hit*714))*exp(-6*hit)
			"hoist":
				var motor := phase*98-36*sin(PI*t/seconds)
				amplitude = (.18*sin(motor)+.09*sin(motor*3)+.038*sin(motor*6)+body)*sin(PI*t/seconds)
			"scrape":
				var friction := phase*433+sin(phase*4)*2+sin(phase*21)
				amplitude = (.1*sin(friction)+.06*sin(friction*2.7)+mid)*sin(PI*t/seconds)
			"splash":
				# A hollow slap, then falling spray that thins out.
				var slap := .62*sin(phase*(82-38*t))*exp(-11*t)
				var spray := (1.3*(mid-low)+.5*(noise-mid))*exp(-3.2*t)*(.6+.4*sin(phase*7.3))
				amplitude = (slap+spray+.35*air*exp(-1.6*t))*smoothstep(0,.006,t)
			"step":
				# Padded sole: cushioned heel, then a soft roll onto the toe.
				var heel := (.49*sin(phase*(96-85*t))+.63*body)*exp(-22*t)
				var toe := (.24*air+.13*sin(phase*138))*exp(-34*absf(t-.071))
				amplitude = (heel+toe)*smoothstep(0,.014,t)
		if i<overlap:
			preroll[i] = amplitude
			continue
		if overlap==0:
			amplitude *= minf(1,minf(t/.004,(seconds-t)/.012))
		elif i>=frames:
			# Equal-power blend into the material immediately before loop start.
			var angle := PI*.5*(i-frames)/overlap
			amplitude = amplitude*cos(angle)+preroll[i-frames]*sin(angle)
		if kind in ["roar","ignition","hum","press"]:
			amplitude = tanh(amplitude)
		pcm.encode_s16((i-overlap)*2,int(clampf(amplitude,-1,1)*32767))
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
	level(player,gain*(.4 if mode=="hall" else 1.))
	if not muted_driver:
		player.play()


func score(dt: float):
	next_note -= dt
	if next_note>0:
		return
	var phrase: Array = SCORES[mode]
	var tones: Array = phrase[1]
	next_note = phrase[0]
	if mode=="hall":
		# Two answering phrases over a lightly swung bass and offbeat chords.
		var root: int = [50,47,43,45,50,42,43,45][beat>>3]
		next_note *= 1.12 if beat%2==0 else .88
		if beat%8==0:
			note(chord,root,.118)
			note(chord,root+7,.088)
		if beat%4==0: note(melody,root-12 if beat%8==0 else root-5,.118)
		if beat%8 in [3,6]:
			note(melody,root+7,.051)
			note(melody,root+12,.038)
		if tones[beat]>0: note(melody,tones[beat],.117 if beat%2==0 else .094)
		beat = (beat+1)%tones.size()
		return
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
		for player in [boot,ignition,dispatch]+machinery:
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
	if flight and not paused and not scene.rocket.broken:
		if scene.rocket.delivered_thrust>0:
			power = clampf(scene.rocket.delivered_thrust/122000.,0,1)
			if stage!=scene.stage:
				stage = scene.stage
				level(ignition,.32)
				if not muted_driver:
					ignition.play()
	engine_mix(power,dt)
	loop_level(hum,.18 if hall else 0.,dt)


func engine_mix(power: float, dt: float):
	roar.pitch_scale = lerpf(roar.pitch_scale,.87+.19*power,1-exp(-4*dt))
	loop_level(roar,.31*sqrt(power),dt)


func workshop(scene: Node, dt: float):
	var player: CharacterBody3D = scene.player
	if player.is_on_floor():
		var velocity := player.get_real_velocity()
		stride += Vector2(velocity.x,velocity.z).length()*dt
		if stride>=1.88:
			stride = 0
			boot.pitch_scale = random.randf_range(.92,1.06)
			level(boot,.35)
			if not muted_driver:
				boot.play()
	grate_delay -= dt
	var moving := absf(scene.hook_y-last_hook)>.001
	last_hook = scene.hook_y
	if moving and not scrape.playing:
		scrape.pitch_scale = random.randf_range(.52,.92)
		level(scrape,.125)
		if not muted_driver:
			scrape.play()
	elif grate_delay<=0:
		var machine := machinery[next_machine]
		if machine.playing:
			return
		machine.pitch_scale = random.randf_range(.71,1.05)
		level(machine,[.14,.105,.128,.083][next_machine])
		if not muted_driver:
			machine.play()
		next_machine = (next_machine+random.randi_range(1,machinery.size()-1))%machinery.size()
		grate_delay = random.randf_range(4,9)
