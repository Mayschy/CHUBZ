extends Node
## Offline sound design. Synthesize small reusable PCM voices once, then let
## Godot's mixer handle pitched playback, overlaps and seamless loop points.

const RATE := 22050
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
var roar: AudioStreamPlayer          # Atlas, Cyclone
var buzz: AudioStreamPlayer          # Copperbell
var grain: AudioStreamPlayer         # solid booster
var ion_hum: AudioStreamPlayer
var ion_air: AudioStreamPlayer
var ion_beat: AudioStreamPlayer
var scrape: AudioStreamPlayer
var machinery: Array[AudioStreamPlayer]
var next_machine: int = 0
var dispatch: AudioStreamPlayer
var boot: AudioStreamPlayer
var ignition: AudioStreamPlayer
var cutoff: AudioStreamPlayer
var spark: AudioStreamPlayer
var discharge: AudioStreamPlayer
var burned := 0.0            # s the chemical engines have been running
var charged := 0.0           # s the Aurora has been running, and off
var dark := 1.0
var hot := 0.0               # smoothed mean thrust of the engine heard, N
var slosh: AudioStreamPlayer
var muted_driver := AudioServer.get_driver_name() == "Dummy"

## v0.0.26 streamed music. Seamless OGG loops (assets/music) replace the
## procedural score in space, over and inside the polar storm and on snow.
## Elsewhere (hall, lower atmosphere, other biomes) the procedural score plays.
## v0.0.26.1: within 15 km of Polar Cap Station (the blizzard) "blizzard" replaces "winter".
const TRACKS := {
	"forest": "res://assets/music/forest.ogg",
	"embers": "res://assets/music/embers.ogg",
	"vent": "res://assets/music/vent.ogg",
	"liftoff": "res://assets/music/liftoff.ogg",
	"ascent": "res://assets/music/ascent.ogg",
	"deep_major": "res://assets/music/deep_major.ogg",
	"deep_echo": "res://assets/music/deep_echo.ogg",
	"kryos_orbit": "res://assets/music/kryos_orbit.ogg",
	"kryos_ice": "res://assets/music/kryos_ice.ogg",
	"desert": "res://assets/music/desert.ogg",
	"desert_night": "res://assets/music/desert_night.ogg",
	"sandstorm": "res://assets/music/sandstorm.ogg",
	"wreck": "res://assets/music/wreck.ogg",
	"space_calm": "res://assets/music/space_calm.ogg",
	"space_drift": "res://assets/music/space_drift.ogg",
	"storm_orbit": "res://assets/music/storm_orbit.ogg",
	"storm_close": "res://assets/music/storm_close.ogg",
	"winter": "res://assets/music/winter.ogg",
	"blizzard": "res://assets/music/blizzard.ogg",
}
## Space rotation: Calm twice, then Drift once, repeat. v0.0.26.2: no silence
## between them, a long crossfade instead (a number of loops for a track,
## seconds for a silence "" if one is ever wanted again).
const DEEP_PLAN := [["deep_major", 1], ["deep_echo", 1]]
const SPACE_PLAN := [["space_calm", 2], ["space_drift", 1]]
## v0.0.26.2: all music 25 % quieter (owner: "30-20 % тише").
const MUSIC_TRIM := .75
const STREAM_GAIN := 2.6*MUSIC_TRIM   # files sit at -20 LUFS
const FADE_IN := 9.0         # seconds from silence to full: zone changes crossfade
const FADE_OUT := 7.0        # (the old track fades out while the new one fades in)
## Space rotation hands over this many seconds before a track's planned end,
## so the crossfade finishes as the last loop does.
const HANDOVER := 8.0
## A new zone must hold this long before the music follows it, so hovering at
## 70 km or skimming the storm edge does not flip tracks back and forth.
const ZONE_HOLD := 2.5
## Polar storm around +Z (scripts/horizon.gdshader: r = |n.xy|/.39, swirl fades by r = 1).
## |n.xy| < .31 is the visible swirl, a little inside its outer edge.
const STORM_COS := .95
## Below this height (m above the datum) the storm hands over to the ground:
## Polar Cap Station sits in the eye at 1306 m, terrain tops out near 4 km.
const STORM_LOW := 6000.0
## v0.0.26.1 blizzard around Polar Cap Station (scripts/flight/weather_fx.gd): its own track.
const BLIZZARD_RADIUS := 15000.0
var deck: Dictionary = {}       # track id -> AudioStreamPlayer (created on first use)
var deck_gain: Dictionary = {}  # track id -> 0..1 fade
var launch_count:=0
var zone: String = ""           # "", "space", "storm_orbit", "storm_close", "winter"
var track: String = ""          # the track fading in now ("" = silence)
var pending: String = ""        # zone waiting out ZONE_HOLD
var pending_time: float = 0.0
var plan_step: int = 0
var plan_left: float = 0.0



func _ready() -> void:
	random.seed = 8962
	melody = bank("keys",2.5,12)
	chord = bank("pad",4.0,18)
	plucks = bank("pluck",1.3,12)
	brushes = bank("brush",.22,3)
	hum = voice("hum",3.0)
	horn=voice("horn",.46)
	clank=voice("clank",.33)
	roar = engine_voice("burn_heavy")
	buzz = engine_voice("burn_light")
	grain = engine_voice("burn_solid")
	ion_hum = engine_voice("aurora_hum")
	ion_air = engine_voice("aurora_ion")
	ion_beat = engine_voice("aurora_pulse")
	scrape = voice("scrape",1.3)
	machinery = [voice("valve",1.6),voice("press",1.2),voice("hoist",2.7),scrape]
	boot = voice("step",.27)
	ignition = engine_voice("burn_start",false)
	cutoff = engine_voice("burn_stop",false)
	spark = engine_voice("aurora_start",false)
	discharge = engine_voice("aurora_stop",false)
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
	var sample := AudioStreamWAV.new()
	sample.mix_rate = RATE
	sample.format = AudioStreamWAV.FORMAT_16_BITS
	var frames := int(seconds*RATE)
	var overlap := 0
	if kind in ["hum","jet"]:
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
			"pluck":
				var string := phase*261.63
				amplitude = (.43*sin(string+.9*sin(2*string)*exp(-9*t))+.1*sin(3*string))*exp(-5*t)
			"brush":
				amplitude = (.64*(noise-mid)+.21*sin(phase*740))*exp(-27*t)
			"horn":
				amplitude=.52*tanh(1.6*sin(phase*(460-220*t))+.6*sin(phase*(695-327*t)))*smoothstep(0,.04,t)
			"clank":
				amplitude=(.42*sin(phase*1120)+.23*sin(phase*2431)+.14*noise)*exp(-14*t)
			"hum":
				amplitude = .09*sin(phase*60)+.045*sin(phase*121)+1.4*body+.24*air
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
				amplitude = tanh(slap+spray+.35*air*exp(-1.6*t))*smoothstep(0,.006,t)
			"jet":
				# v18 jetpack: hissing gas over a small throaty rumble.
				var rumble := 4.2*(body-sub)*(.9+.1*sin(phase*7.3))
				amplitude = .62*(noise-mid)+.9*(mid-low)+rumble+.2*sin(phase*(88+6*sin(phase*2.1)))
			"sneeze":
				# v18 jetpack: "pff ... pff ... PTCHOO" from an empty pack.
				for puff in [0.0,.16]:
					if t>=puff:
						amplitude += (.9*(mid-low)+.25*sin(TAU*(t-puff)*(260+500*(t-puff))))*exp(-30*(t-puff))*smoothstep(0,.006,t-puff)
				var blow := t-.36
				if blow>=0:
					amplitude += (.95*sin(TAU*blow*(150-90*blow))*exp(-9*blow)+1.6*(mid-low)*exp(-6*blow)
						+.16*sin(TAU*blow*(1250-700*blow))*exp(-5*blow))*smoothstep(0,.004,blow)
			"puff":
				# v18 jetpack: one dry cough of the nozzles.
				amplitude = (1.1*(mid-low)+.3*sin(phase*(210-260*t)))*exp(-24*t)*smoothstep(0,.004,t)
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
		if kind in ["hum","press","jet","sneeze"]:
			amplitude = tanh(amplitude)
		pcm.encode_s16((i-overlap)*2,int(clampf(amplitude,-1,1)*32767))
	sample.data = pcm
	player.stream = sample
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
		var player := voice(kind,{"jet": 2.0,"sneeze": 1.15,"puff": .3}[kind])
		jet_samples[kind] = player.stream
		voices.erase(player)
		gains.erase(player)
		player.queue_free()
	return jet_samples[kind]


func level(player: AudioStreamPlayer, gain: float) -> void:
	gains[player] = gain
	var volume := music*MUSIC_TRIM if voices[player] in ["keys","pad","pluck","brush"] else effects
	player.volume_linear = gain*volume*.01


func volume_changed(key: String, value: float) -> void:
	set(key,value)
	for player in voices:
		level(player,gains[player])
	for id in deck:
		deck[id].volume_linear = deck_gain[id]*music*.01*STREAM_GAIN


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
		charged = 0
		dark = 1
		for player in [boot,ignition,cutoff,spark,discharge,dispatch]+machinery:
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
	music_tracks(area,dt/maxf(Engine.time_scale,1.))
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
	plasma_mix(ion,scene.rocket.altitude() if live else 0.,dt,live)
	# The pause menu only fades the loops: no second start when it closes.
	if not (flight and paused):
		var real := dt/maxf(Engine.time_scale,1.)
		burned = burned+real if power>0 else 0.0
		charged = charged+real if ion>0 else 0.0
		dark = 0.0 if ion>0 else dark+real
	loop_level(hum,.18 if hall else 0.,dt)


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


## E-40: the click, the whine and the snap first (exhaust.gd flashes with it), then the
## loop. Air holds the discharge back: it beats slow and hard on the ground, fast and
## faint in the vacuum, where the shimmer takes over.
func plasma_mix(ion: float, height: float, dt: float, live := true) -> void:
	var free := RocketForces.aurora_limit(height)
	var push := clampf(ion/free,0,1)
	var thick := (1.-free)/.8
	if ion>0:
		if dark>.25 and charged==0: strike(spark,.42)
	elif live and charged>.6: strike(discharge,.2)
	var lit := smoothstep(.3,.85,charged)
	var glide := 1-exp(-5*dt)
	ion_hum.pitch_scale = lerpf(ion_hum.pitch_scale,.86+.2*push+.05*thick,glide)
	ion_air.pitch_scale = lerpf(ion_air.pitch_scale,.78+.3*push-.12*thick,glide)
	ion_beat.pitch_scale = lerpf(ion_beat.pitch_scale,.72+.55*push-.2*thick,glide)
	var volume := sqrt(push)*lit
	var rate := 9.0 if ion>0 else 7.0
	loop_level(ion_hum,(.2+.04*thick)*volume,dt,rate)
	loop_level(ion_air,(.13-.06*thick)*volume*(.45+.55*push),dt,rate)
	loop_level(ion_beat,(.1+.08*thick)*volume,dt,rate)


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


## Which streamed track a listener should hear. dir: unit direction from the planet
## centre (north pole +Z), altitude: metres above the datum.
static func music_zone(dir: Vector3, altitude: float, top: float, snow: bool, blizzard := false) -> String:
	var storm := dir.z>STORM_COS
	if altitude>=top:
		return "storm_orbit" if storm else "space"
	if storm and altitude>STORM_LOW:
		return "storm_close"
	if blizzard and altitude<STORM_LOW:
		return "blizzard"
	if snow and altitude<STORM_LOW:
		return "winter"
	return ""


## The listener is the active 3D camera, so every co-op player hears their own view.
static func desert_zone(dir: Vector3, nav: Node) -> String:
	if nav.sandstorm_distance(dir) <= 3000.0:
		return "sandstorm"
	if Terrain.CRATER_DIR.angle_to(dir)*Terrain.RADIUS <= 3000.0:
		return "wreck"
	if Terrain.main().biome_v(dir) == Terrain.Biome.DESERT:
		return "desert_night" if nav.is_night(dir) else "desert"
	return ""


static func route_music(height: float, icy: bool, top: float, rising: bool) -> String:
	if icy: return "kryos_orbit" if height>top else "kryos_ice"
	if height>=400000: return "deep"
	if height>=6000 and height<70000 and rising: return "ascent"
	return ""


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
	return flight_theme(dir,height,vertical if scene.launched else 0.,world.icy,world.top,get_node("/root/Navigation"))


static func flight_theme(dir:Vector3,height:float,vertical:float,icy:bool,top:float,nav:Node) -> String:
	var route:=route_music(height,icy,top,vertical>1.)
	if icy or route=="deep": return route
	if height>70000: return music_zone(dir,height,top,false)
	if dir.z>STORM_COS and height>=STORM_LOW: return "storm_close"
	if route=="ascent": return route
	if height>=top and vertical>=-1: return "space"
	if Stations.distance(Stations.by_id(&"polar"),dir)<BLIZZARD_RADIUS and height<STORM_LOW: return "blizzard"
	var desert:=desert_zone(dir,nav)
	if desert!="": return desert
	return landscape(dir)


static func landscape(dir:Vector3) -> String:
	var terrain:=Terrain.main()
	for vent in terrain.volcanoes:
		var q:float=dir.angle_to(vent[0])*Terrain.RADIUS/vent[2]
		if q<.08: return "vent"
		if q<1: return "embers"
	match terrain.biome_v(dir):
		Terrain.Biome.SNOW: return "winter"
		Terrain.Biome.ALPINE: return "embers"
	return "forest"


func music_tracks(area: String, dt: float) -> void:
	if area==zone:
		pending = zone
	else:
		if area!=pending:
			pending = area
			pending_time = 0
		pending_time += dt
	if area!=zone and pending_time>=ZONE_HOLD:
		zone = area
		plan_step = 0
		plan_left = 0
		track = ""
		if area not in ["space","deep"]:
			cue(("liftoff" if launch_count%2==0 else "ascent") if area=="ascent" else area)
			if area=="ascent": launch_count+=1
	if zone in ["space","deep"]:
		plan_left -= dt
		if plan_left<=0:
			var plan := DEEP_PLAN if zone=="deep" else SPACE_PLAN
			var step: Array = plan[plan_step%plan.size()]
			plan_step += 1
			if step[0]=="":
				cue("")
				plan_left = step[1]
			else:
				cue(step[0])
				plan_left = deck[step[0]].stream.get_length()*step[1]-HANDOVER
	for id in deck:
		var target := 1.0 if id==track else 0.0
		var rate := 1.0/(FADE_IN if target>0 else FADE_OUT)
		deck_gain[id] = move_toward(deck_gain[id],target,rate*dt)
		var player: AudioStreamPlayer = deck[id]
		player.volume_linear = deck_gain[id]*music*.01*STREAM_GAIN
		if deck_gain[id]<=0 and player.playing:
			player.stop()


## Fade to a track from its start (or to silence with ""). A track already
## sounding keeps its place instead of restarting.
func cue(id: String) -> void:
	track = id
	if id=="":
		return
	if not deck.has(id):
		var player := AudioStreamPlayer.new()
		var stream: AudioStream = load(TRACKS[id])
		if stream is AudioStreamOggVorbis:
			stream.loop = true
		player.stream = stream
		player.name = "music_"+id
		add_child(player)
		deck[id] = player
		deck_gain[id] = 0.0
	if not deck[id].playing and not muted_driver:
		deck[id].play()
