extends Node
## Offline sound design. Synthesize small reusable PCM voices once, then let
## Godot's mixer handle pitched playback, overlaps and seamless loop points.

const Synth = preload("res://scripts/sound/synth.gd")
const Zones = preload("res://scripts/sound/music_zones.gd")
const Jukebox = preload("res://scripts/sound/jukebox.gd")
const SCORES := {
	"hall": [.29, [62,0,66,69, 71,69,0,64, 66,0,64,62, 0,57,59,61,
		62,66,0,71, 74,0,73,71, 69,64,66,0, 0,0,57,61,
		62,0,66,69, 76,74,0,71, 69,0,66,64, 66,0,64,61,
		59,62,0,66, 69,0,66,62, 64,61,57,0, 62,0,0,0]]
}

# Scale degrees in D major. Each row is an eight-bar section, moving
# between the major tonic, relative minor and the suspended dominant.
const SCALE := [0,2,4,5,7,9,11]
const CHANGES := [
	[0,0,3,4,5,2,3,4], [0,4,5,3,1,5,3,4],
	[5,3,0,4,5,1,2,2], [5,4,3,2,1,3,4,4],
	[3,3,0,0,1,1,5,4], [3,0,4,5,3,1,4,4],
	[0,2,3,1,5,4,3,4], [0,3,5,4,1,4,0,0],
	[1,5,0,3,1,2,5,5], [5,2,3,0,1,5,4,4],
	[3,4,5,2,3,4,0,5], [1,3,4,0,3,4,0,0]
]
# Two-bar melodic gestures relative to the chord. A dash (-1) is a rest.
const THEMES := [
	[2,-1,-1,4, 7,-1,8,-1, 7,-1,4,-1, 2,-1,-1,-1],
	[-1,4,7,8, 9,-1,7,-1, 4,-1,5,4, 2,-1,0,-1],
	[7,-1,-1,-1, 4,-1,2,1, 0,-1,-1,2, 4,-1,-1,5],
	[4,2,-1,0, -1,2,4,-1, 7,8,9,-1, 8,7,-1,-1],
	[-1,-1,9,-1, 8,-1,-1,7, -1,-1,4,-1, -1,-1,-1,-1],
	[0,-1,2,4, -1,5,-1,4, 2,1,0,-1, -1,4,2,-1]
]
const FIGURES := [
	[0,-1,4,7,-1,2,4,-1], [0,4,7,9,8,7,4,2],
	[-1,7,-1,4,2,-1,4,-1], [7,4,2,4,0,2,4,7]
]
# 0 = sustained, 1 = pulse, 2 = full, 3 = breakdown.
const ARRANGEMENT := [1,2,0,1,3,2,1,2,3,0,2,1]
var flight_tick: int = 0
var plucks: Array[AudioStreamPlayer]
var brushes: Array[AudioStreamPlayer]

var music: float = 22.0
var effects: float = 70.0
var mode: String = ""
var beat: int = 0
var next_note: float = 0.0
var stride: float = 0.0
var last_hook: float = 0.0
var grate_delay: float = 5.0
var stage: int = 0
var scene_id: int = 0
var random := RandomNumberGenerator.new()
var voices: Dictionary = {}
var gains: Dictionary = {}
var melody: Array[AudioStreamPlayer]
var chord: Array[AudioStreamPlayer]
var hum: AudioStreamPlayer
var horn: AudioStreamPlayer
var clank: AudioStreamPlayer
var siren: AudioStreamPlayer
var bang: AudioStreamPlayer
var roar: AudioStreamPlayer          # Atlas, Cyclone
var buzz: AudioStreamPlayer          # Copperbell
var grain: AudioStreamPlayer         # solid booster
var ion_hum: AudioStreamPlayer
var scrape: AudioStreamPlayer
var machinery: Array[AudioStreamPlayer]
var next_machine: int = 0
var dispatch: AudioStreamPlayer
var boot: AudioStreamPlayer
var ignition: AudioStreamPlayer
var cutoff: AudioStreamPlayer
var burned := 0.0            # s the chemical engines have been running
var hot := 0.0               # smoothed mean thrust of the engine heard, N
var slosh: AudioStreamPlayer
var jukebox := Jukebox.new()
var liftoff := false            # engine lit near the ground: the launch track plays from ignition
var lit := false
var muted_driver := AudioServer.get_driver_name() == "Dummy"

func _ready() -> void:
	random.seed = 8962
	jukebox.name = "Jukebox"
	jukebox.volume = music
	add_child(jukebox)
	melody = bank("keys",2.5,12)
	chord = bank("pad",4.0,18)
	plucks = bank("pluck",1.3,12)
	brushes = bank("brush",.22,3)
	hum = voice("hum",3.0)
	horn=voice("horn",.46)
	clank=voice("clank",.33)
	siren=voice("siren",.95)
	bang=voice("boom",2.6)
	roar = engine_voice("burn_heavy")
	buzz = engine_voice("burn_light")
	grain = engine_voice("burn_solid")
	ion_hum = engine_voice("aurora_hum")
	scrape = voice("scrape",1.3)
	machinery = [voice("valve",1.6),voice("press",1.2),voice("hoist",2.7),scrape]
	boot = voice("step",.27)
	ignition = engine_voice("burn_start",false)
	cutoff = engine_voice("burn_stop",false)
	slosh = voice("splash",1.5)
	dispatch = AudioStreamPlayer.new()
	dispatch.stream = machinery[0].stream
	dispatch.pitch_scale = 1.33
	add_child(dispatch)
	voices[dispatch] = "valve"
	level(dispatch,.21)


## Engines come from tools/make_engine_sounds.py, too rich to synthesise at start.
func engine_voice(kind: String, looped := true) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	var stream: AudioStreamOggVorbis = load("res://assets/sound/"+kind+".ogg")
	stream.loop = looped
	player.stream = stream
	player.name = kind
	add_child(player)
	voices[player] = kind
	level(player,0)
	return player


func splash(power: float) -> void:
	level(slosh,clampf(.18+.18*power,0,.5))
	slosh.pitch_scale = clampf(1.25-.25*power,.8,1.3)*random.randf_range(.94,1.06)
	if not muted_driver: slosh.play()


func release_air() -> void:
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
	player.stream = Synth.sample(kind,seconds,random)
	player.name = kind
	add_child(player)
	voices[player] = kind
	level(player,0)
	return player


## v18 jetpack: thrust loop ("jet"), "sneeze" and "puff" samples for the
## positional players of scripts/flight/jetpack.gd. Synthesized on first use.
var jet_samples: Dictionary = {}


func jet_sample(kind: String) -> AudioStream:
	if not jet_samples.has(kind):
		var player := voice(kind,{"jet": 2.0,"sneeze": 1.15,"puff": .3,"hiss": 1.6}[kind])
		jet_samples[kind] = player.stream
		voices.erase(player)
		gains.erase(player)
		player.queue_free()
	return jet_samples[kind]


func level(player: AudioStreamPlayer, gain: float) -> void:
	gains[player] = gain
	var volume := music*Jukebox.MUSIC_TRIM if voices[player] in ["keys","pad","pluck","brush"] else effects
	player.volume_linear = gain*volume*.01


func volume_changed(key: String, value: float) -> void:
	set(key,value)
	for player in voices:
		level(player,gains[player])
	jukebox.set_volume(music)


func loop_level(player: AudioStreamPlayer, target: float, dt: float, rate := 8.0) -> void:
	var gain := lerpf(gains[player],target,1-exp(-rate*dt))
	if target==0 and gain<.0005:
		player.stop()
		gain = 0
	elif not player.playing and not muted_driver:
		player.play()
	level(player,gain)


func note(pool: Array[AudioStreamPlayer], midi: int, gain: float) -> void:
	var player: AudioStreamPlayer = pool.pop_front()
	pool.append(player)
	player.pitch_scale = pow(2.,(midi-60)/12.)
	level(player,gain*(.4 if mode=="hall" else 1.))
	if not muted_driver:
		player.play()


func pitch(degree: int) -> int:
	return 50 + 12*floori(degree/7.0) + SCALE[degree%7]


func flight_score() -> void:
	# Continue the same harmony through the atmosphere boundary. Space
	# stretches the pulse and replaces the rhythm section with slow swells.
	var space := mode=="space"
	var step := flight_tick%8
	var bar := (flight_tick>>3)%8
	var section := (flight_tick>>6)%CHANGES.size()
	var cycle := floori(flight_tick/(64.0*CHANGES.size()))
	var root: int = CHANGES[section][bar]
	var texture: int = ARRANGEMENT[(section+cycle)%ARRANGEMENT.size()]
	var answer: int = [0,1,0,3][bar>>1]
	var theme := (section+cycle+answer)%THEMES.size()
	var tune: int = THEMES[theme][flight_tick%16]
	var figure: int = FIGURES[(section+cycle+(bar>>2))%FIGURES.size()][step]
	flight_tick += 1
	next_note += .54 if space else .28

	# Fold the pad into a close voicing, keeping common notes between bars.
	if step==0:
		for interval in [0,2,4]:
			note(chord,pitch((root+interval)%7),.12 if space else .087)
		if texture!=3:
			note(melody,pitch(root)-12,.105)
	if space:
		if step==4:
			note(chord,pitch(root+4),.13)
			note(chord,pitch(root+8),.085)
		if figure>=0 and step in [2,6]:
			note(plucks,pitch(root+figure),.069)
	elif texture in [1,2]:
		if figure>=0:
			note(plucks,pitch(root+figure),.094 if step%2==0 else .069)
		if step==4 or (texture==2 and step==7 and bar%2==0):
			note(plucks,pitch(root+4)-12,.105)
		if texture==2 and (step%2==1 or (bar==7 and step>=4)):
			note(brushes,55 if step in [3,7] else 62,.05 if step==3 else .028)
	if tune>=0 and (texture!=3 or bar%4<2):
		var degree := root+tune+(7 if root<3 else 0)
		var lead := pitch(degree)
		note(melody,lead,.134 if step%2==0 else .102)
		if texture==2 and bar>=4 and step%4==0:
			note(melody,pitch(degree-2),.061)


func score(dt: float) -> void:
	next_note -= dt
	if next_note>0:
		return
	if mode!="hall":
		next_note = maxf(next_note,-.08)
		flight_score()
		return
	var phrase: Array = SCORES[mode]
	var tones: Array = phrase[1]
	next_note = phrase[0]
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


func _process(dt: float) -> void:
	var scene := get_tree().current_scene
	if not scene:
		return
	var hall: bool = scene.scene_file_path==get_parent().HALL
	var flight: bool = scene.scene_file_path==get_parent().PAD
	var current := ""
	var power := 0.0
	var light := 0.0
	var solid := 0.0
	var size := 0.0
	var ion := 0.0
	if scene.get_instance_id()!=scene_id:
		scene_id = scene.get_instance_id()
		stage = 0
		stride = 0
		last_hook = scene.hook_y if hall else 0
		burned = 0
		for player in [boot,ignition,cutoff,dispatch]+machinery:
			player.stop()
	if hall:
		current = "hall"
	elif flight:
		current = "space" if scene.rocket.altitude()>=scene.world.top else "flight"
	if current!=mode:
		if mode in ["","hall"] or current in ["","hall"]:
			next_note = 0
		mode = current
		beat = 0
	var area := music_zone_of(scene) if flight else ""
	if flight and lifting(scene):
		area = "ascent"
	jukebox.hurry = liftoff
	jukebox.play(area,dt/maxf(Engine.time_scale,1.))
	if current and area=="":
		score(dt)
	var paused := get_tree().paused
	if hall and not paused:
		workshop(scene,dt)
	if flight and not paused and not scene.rocket.broken:
		if scene.rocket.delivered_thrust>0:
			for i in scene.rocket.engines:
				var row: Dictionary = scene.rocket.stack.entries[i]
				var drive := float(row.get("power",0.))
				if row.id=="aurora":
					ion = maxf(ion,drive)
				else:
					var part: RocketPart = scene.rocket.stack.parts[i]
					var push := part.thrust*drive/122000.
					power += push
					size += push*part.thrust
					if part.solid: solid += push
					elif row.id=="engine": light += push
			if power>0:
				size /= power
				light /= power
				solid /= power
			power = clampf(power,0,1)
			if power>0 and (stage!=scene.stage or burned==0):
				stage = scene.stage
				strike(ignition,.13+.15*sqrt(power),girth(size))
	# A hall, a crash or the pause menu cut the engines without a flourish.
	var live: bool = flight and not paused and not scene.rocket.broken
	if live and power==0 and burned>.6: strike(cutoff,.2,girth(hot))
	engine_mix(power,dt,light,solid,size)
	plasma_mix(ion,scene.rocket.altitude() if live else 0.,dt)
	# The pause menu only fades the loops: no second start when it closes.
	if not (flight and paused):
		var real := dt/maxf(Engine.time_scale,1.)
		burned = burned+real if power>0 else 0.0
	loop_level(hum,.18 if hall else 0.,dt)


## Career: something broke (true) or was repaired.
func alarm(bad: bool) -> void:
	siren.pitch_scale = 1.0 if bad else 1.5
	level(siren,.42 if bad else .3)
	if not muted_driver: siren.play()


## Dynamite, `far` metres away.
func boom(far: float) -> void:
	bang.pitch_scale = randf_range(.9,1.05)
	level(bang,.95/(1.+far/60.))
	if not muted_driver: bang.play()


func toy(id:int):
	var player:=horn if id==5 else clank
	level(player,.37)
	if not muted_driver: player.play()


func strike(player: AudioStreamPlayer, gain: float, tune := 1.0) -> void:
	player.pitch_scale = tune
	level(player,gain)
	if not muted_driver: player.play()


## Pitch of an engine by its thrust: Atlas 1, Cyclone .84, a booster 1.13, Copperbell 1.23.
static func girth(thrust: float) -> float:
	return pow(122000./maxf(thrust,10000.),.16)


## light, solid: their shares of the thrust. Gains keep every engine at the level of v0.0.33.
func engine_mix(power: float, dt: float, light := 0.0, solid := 0.0, thrust := 122000.0) -> void:
	if power>0: hot = thrust if burned==0 else lerpf(hot,thrust,1-exp(-5*dt))
	var glide := 1-exp(-4*dt)
	var tune := .87+.17*power
	var volume := sqrt(power)
	roar.pitch_scale = lerpf(roar.pitch_scale,tune*girth(maxf(hot,122000.)),glide)
	buzz.pitch_scale = lerpf(buzz.pitch_scale,tune+.03,glide)
	grain.pitch_scale = lerpf(grain.pitch_scale,tune,glide)
	var rate := 5.0 if power>0 else 3.5
	loop_level(roar,.43*volume*sqrt(maxf(0.,1.-light-solid)),dt,rate)
	loop_level(buzz,.32*volume*sqrt(light),dt,rate)
	loop_level(grain,.34*volume*sqrt(solid),dt,rate)


## E-40: one steady ionic hum that only swells and fades with the throttle.
func plasma_mix(ion: float, height: float, dt: float) -> void:
	var push := clampf(ion/RocketForces.aurora_limit(height),0,1)
	ion_hum.pitch_scale = lerpf(ion_hum.pitch_scale,.94+.06*push,1-exp(-3*dt))
	loop_level(ion_hum,.25*sqrt(push),dt,2.5)


func workshop(scene: Node, dt: float) -> void:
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


## The launch track starts with the engine instead of at 6 km. It holds until the
## height rules take over, or until the rocket stands or falls with a dead engine.
func lifting(scene: Node) -> bool:
	var rocket = scene.rocket
	var firing: bool = rocket.delivered_thrust>0
	if scene.world.icy or not scene.launched or rocket.broken or rocket.altitude()>=Zones.STORM_LOW:
		liftoff = false
	else:
		# Lit while standing or climbing. A landing burn is lit on the way down.
		var climb: float = scene.telemetry.velocity.dot(scene.telemetry.up)
		if firing and not lit and climb>-2.: liftoff = true
		elif not firing and climb<1.: liftoff = false
	lit = firing
	return liftoff


func music_zone_of(scene: Node) -> String:
	var world = scene.get("world")
	if world==null or scene.get("rocket")==null:
		return ""
	var camera := scene.get_viewport().get_camera_3d()
	var spot: Vector3 = camera.global_position if camera else scene.rocket.global_position
	var c: PackedFloat64Array = world.planet(spot)
	var dir := Vector3(c[0],c[1],c[2]).normalized()
	var height: float = world.altitude(spot)
	var vertical:float=scene.telemetry.velocity.dot(dir)
	return Zones.flight_theme(dir,height,vertical if scene.launched else 0.,world.icy,world.top,get_node("/root/Navigation"))
