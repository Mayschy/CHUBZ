extends SceneTree
## Verifies offline music, effects and separate volume controls in the running scenes.

var failures := 0

func _init():
	run.call_deferred()

func check(ok: bool, test: String):
	print("PASS " if ok else "FAIL ",test)
	if not ok:
		failures += 1

func run():
	var nav = root.get_node("Navigation")
	var sound = nav.sound
	sound.volume_changed("music",22)
	sound.volume_changed("effects",70)
	var seen := {}
	for player in sound.voices:
		var kind: String = sound.voices[player]
		if seen.has(kind): continue
		seen[kind] = true
		if player.stream is AudioStreamOggVorbis:
			# Peak, spectrum and seam: tools/make_engine_sounds.py prints them.
			var once: bool = kind.ends_with("start") or kind.ends_with("stop")
			check(player.stream.loop!=once and player.stream.get_length()>1.4,kind+(" one shot" if once else " loop")+" %.2f s" % player.stream.get_length())
			continue
		var pcm: PackedByteArray = player.stream.data
		var peak := 0
		for i in range(0,pcm.size(),2):
			peak = maxi(peak,absi(pcm.decode_s16(i)))
		check(peak>1000 and peak<32767,kind+" PCM peak "+str(peak))
		if kind=="step":
			var onset := 0
			for i in range(0,132,2):
				onset = maxi(onset,absi(pcm.decode_s16(i)))
			check(onset<peak*.25 and peak<21500,"Soft heel attack without a sharp transient")
		if kind in ["hum"]:
			var seam := absi(pcm.decode_s16(0)-pcm.decode_s16(pcm.size()-2))
			var energy := 0.
			var changes := 0.
			for i in range(2,pcm.size(),2):
				var sample := pcm.decode_s16(i)
				energy += sample*sample
				changes += pow(sample-pcm.decode_s16(i-2),2)
			var rms_delta := sqrt(changes/(pcm.size()/2.-1))
			check(seam<4*rms_delta and energy>0 and changes<.05*energy,
				kind+" seam %d, RMS delta %.1f, relative change %.3f" % [seam,rms_delta,sqrt(changes/energy)])
	var pitch: float = sound.roar.pitch_scale
	sound.engine_mix(1.,1./60)
	check(sound.roar.pitch_scale>pitch and sound.roar.pitch_scale<1.06 and sound.gains[sound.roar]<.05,"Smooth throttle attack")
	var attack: float = sound.gains[sound.roar]
	sound.engine_mix(0.,1./60)
	check(sound.gains[sound.roar]>0 and sound.gains[sound.roar]<attack,"Smooth cutoff")
	for i in 90: sound.engine_mix(0.,1./60)
	check(sound.gains[sound.roar]==0,"Engine settles to silence")
	sound.plasma_mix(.2,0.,1./60)
	check(sound.gains[sound.ion_hum]>0 and sound.gains[sound.ion_hum]<.05,"Aurora hum swells without a click")
	var full := []
	for height in [0.,150000.]:
		for i in 240: sound.plasma_mix(RocketForces.aurora_limit(height),height,1./60)
		full.append([sound.gains[sound.ion_hum],sound.ion_hum.pitch_scale])
	check(absf(full[0][0]-full[1][0])<.01 and absf(full[0][1]-full[1][1])<.01,"Aurora: the same hum in air and vacuum")
	for i in 240: sound.plasma_mix(.3,150000.,1./60)
	check(sound.gains[sound.ion_hum]<full[1][0]*.7 and full[1][1]-sound.ion_hum.pitch_scale<.06,"Aurora follows the throttle and stays monotone")
	for i in 200: sound.plasma_mix(0.,150000.,1./60)
	check(sound.gains[sound.ion_hum]==0,"Aurora settles to silence")
	sound.engine_mix(1.,.5,1.,0.,26000.)
	check(sound.gains[sound.buzz]>.2 and sound.gains[sound.roar]==0 and sound.girth(26000.)>1.2 and sound.girth(360000.)<.86,"Engine size sets voice and pitch")
	for i in 200: sound.engine_mix(0.,1./60)
	change_scene_to_file(nav.HALL)
	await scene_changed
	var scene := current_scene
	scene.player.forced_move = Vector2(0,-1)
	for i in 90: await physics_frame
	check(sound.mode=="hall" and sound.boot.volume_linear>0,"Hall and footsteps")
	check(absf(sound.gains[sound.hum]-.18)<.005 and sound.gains[sound.melody.back()]<.06,"Hangar mix")
	for i in sound.machinery.size():
		sound.next_machine = i
		sound.grate_delay = 0
		sound.workshop(scene,0.)
		check(sound.gains[sound.machinery[i]]>.08 and sound.gains[sound.machinery[i]]<=.14 and sound.next_machine!=i,"Workshop sound "+str(i))
	sound.volume_changed("effects",0)
	check(sound.boot.volume_linear<.0001,"Mute effects")
	sound.volume_changed("effects",70)
	nav.settings()
	check(nav.overlay.find_children("*","HSlider",true,false).size()==2,"Volume controls")
	nav.resume()
	change_scene_to_file(nav.PAD)
	await scene_changed
	current_scene._ignite()
	for i in 12: await physics_frame
	check(sound.mode=="flight" and sound.stage==1 and maxf(sound.roar.volume_linear,sound.buzz.volume_linear)>0,"Ignition and flight")
	var b: RocketBody = current_scene.rocket
	b.position.y = maxf(b.world.top,70000.)+1500
	for i in 6: await process_frame
	check(sound.mode=="space","Space score")
	await music_checks(sound,b)
	sound.volume_changed("music",0)
	for player in sound.melody+sound.chord:
		if player.volume_linear>.0001: failures += 1
	for id in sound.jukebox.deck:
		if sound.jukebox.deck[id].volume_linear>.0001: failures += 1
	print("Audio failures ",failures)
	quit(int(failures>0))


## v0.0.26 streamed music: zones, the space rotation and loopable OGG files.
class DesertWeather extends Node:
	var edge := 3000.0
	var night := false
	func sandstorm_distance(_dir: Vector3) -> float:
		return edge
	func is_night(_dir: Vector3) -> bool:
		return night


func music_checks(sound, b: RocketBody) -> void:
	for i in 60:
		if sound.jukebox.zone=="space": break
		await create_timer(.1).timeout
	check(sound.jukebox.zone=="space" and sound.jukebox.track=="space_calm","Space opens with Calm (zone %s, track %s)" % [sound.jukebox.zone,sound.jukebox.track])
	var top: float = b.world.top
	var landscape:Callable=sound.Zones.landscape
	var vent=Terrain.main().volcanoes[0]
	check(landscape.call(Vector3.UP)=="forest","Spaceport forest")
	check(landscape.call(vent[0])=="vent","Volcanic crater")
	check(landscape.call(vent[0].rotated(vent[3],.3*vent[2]/Terrain.RADIUS))=="embers","Volcanic slope")
	var route: Callable = sound.Zones.route_music
	check(route.call(6000,false,top,true)=="ascent" and route.call(69999,false,top,true)=="ascent","Ascent band")
	check(route.call(5999,false,top,true)=="" and route.call(70000,false,top,true)=="" and route.call(20000,false,top,false)=="","Ascent limits and descent")
	check(route.call(399999,false,top,true)=="" and route.call(400000,false,top,true)=="deep","Deep space threshold")
	check(route.call(17000,true,8500,false)=="kryos_orbit" and route.call(800,true,8500,false)=="kryos_ice","Kryos approach and ice")
	var zone: Callable = sound.Zones.music_zone
	check(zone.call(Vector3(0,0,1),top+10000,top,false)=="storm_orbit","Storm seen from orbit")
	check(zone.call(Vector3(.2,0,.98).normalized(),top+1,top,false)=="storm_orbit","Storm edge from orbit")
	check(zone.call(Vector3(0,1,0),top+1,top,false)=="space","Space away from the storm")
	check(zone.call(Vector3(0,0,1),30000,top,true)=="storm_close","Inside the storm")
	check(zone.call(Vector3(0,.6,.8),2000,top,true)=="winter","Snow biome on foot")
	check(zone.call(Vector3(0,1,0),2000,top,false)=="","Procedural score elsewhere")
	var polar: Dictionary = Stations.by_id(&"polar")
	var dir: Vector3 = Stations.direction(polar)
	var p := dir*(Terrain.RADIUS+float(polar.level)+2)
	var snow: bool = Terrain.main().biome(p.x,p.y,p.z)==Terrain.Biome.SNOW
	check(dir.z>.99 and zone.call(dir,float(polar.level)+2,top,snow,true)=="blizzard","Polar Cap Station plays the blizzard")
	var far := dir.rotated(Vector3.RIGHT,20000.0/Terrain.RADIUS)
	check(Stations.distance(polar,far)>sound.Zones.BLIZZARD_RADIUS and zone.call(far,1500,top,true,false)=="winter","Calm snow 20 km from the station")
	check(zone.call(dir,top*.5,top,snow,true)=="storm_close","Storm above the blizzard")
	check(zone.call(dir,top*.5,top,snow)=="storm_close","Descent to Polar Cap goes through the storm")
	var weather := DesertWeather.new()
	var desert: Callable = sound.Zones.desert_zone
	check(desert.call(Terrain.CRATER_DIR,weather)=="sandstorm","Storm overrides wreck at 3 km")
	weather.edge += 1
	check(desert.call(Terrain.CRATER_DIR,weather)=="wreck","Wreck outside storm")
	var dune := Stations.direction(Stations.by_id(&"dune"))
	check(desert.call(dune,weather)=="desert","Dune day")
	weather.night = true
	check(desert.call(dune,weather)=="desert_night","Dune night")
	check(desert.call(Vector3.UP,weather)=="","No dunes at launch")
	var theme:Callable=sound.Zones.flight_theme
	check(theme.call(Vector3.UP,70001,-200,false,top,weather)=="space","Above descent band")
	check(theme.call(Vector3.UP,70000,-200,false,top,weather)=="forest","Biome at 70 km descending")
	check(theme.call(vent[0],65000,-200,false,top,weather)=="vent","Crater on descent")
	check(theme.call(dune,65000,-200,false,top,weather)=="desert_night","Descent into desert night")
	check(theme.call(dir,65000,-200,false,top,weather)=="storm_close","Storm wins on descent")
	check(theme.call(dir,65000,-200,true,8500,weather)=="kryos_orbit","Kryos wins on descent")
	check(theme.call(dune,65000,200,false,top,weather)=="ascent","Upward flight uses launch track")
	weather.free()
	for id in sound.jukebox.TRACKS:
		var stream: AudioStream = load(sound.jukebox.TRACKS[id])
		check(stream is AudioStreamOggVorbis and stream.get_length()>90,id+" loads, %.0f s" % stream.get_length())
	check(sound.jukebox.deck["space_calm"].stream.loop,"Calm loops")
	var calm: float = sound.jukebox.plan_left
	check(calm>2*114-sound.jukebox.HANDOVER-1,"Calm plays twice (%.0f s)" % calm)
	sound.jukebox.play("space",calm-.5)
	sound.jukebox.play("space",.51)
	check(sound.jukebox.track=="space_drift" and sound.jukebox.plan_left>400,"Drift follows Calm without a pause")
	check(sound.jukebox.deck_gain["space_calm"]>.9 and sound.jukebox.deck["space_drift"].volume_linear<.05,"Calm and Drift overlap at the handover")
	sound.jukebox.play("space",4)
	check(sound.jukebox.deck_gain["space_calm"]>.3 and sound.jukebox.deck_gain["space_drift"]>.3,"Long crossfade Calm -> Drift")
	sound.jukebox.play("space",5.1)
	check(sound.jukebox.deck_gain["space_calm"]==0 and sound.jukebox.deck_gain["space_drift"]>.99,"Crossfade Calm -> Drift done")
	sound.jukebox.play("storm_orbit",1)
	sound.jukebox.play("space",1)
	sound.jukebox.play("storm_orbit",1)
	check(sound.jukebox.zone=="space" and sound.jukebox.track=="space_drift","Storm edge flicker does not switch tracks")
	sound.jukebox.play("storm_orbit",2)
	sound.jukebox.play("storm_orbit",.6)
	check(sound.jukebox.track=="storm_orbit" and sound.jukebox.plan_step==0 and sound.jukebox.deck_gain["space_drift"]>.5 and sound.jukebox.deck_gain["storm_orbit"]>.2 and sound.jukebox.deck_gain["storm_orbit"]<.5,"Space -> storm crossfades after %.1f s" % sound.jukebox.ZONE_HOLD)
	sound.jukebox.play("",3)
	sound.jukebox.play("",20)
	check(sound.jukebox.track=="" and sound.jukebox.deck_gain.values().max()==0,"Fade out back to the procedural score")
	sound.jukebox.play("space",3)
	check(sound.jukebox.track=="space_calm","Back in space starts with Calm")
	sound.jukebox.play("deep",3)
	check(sound.jukebox.track=="deep_major","Deep space starts with Major")
	sound.jukebox.play("deep",sound.jukebox.plan_left+.1)
	check(sound.jukebox.track=="deep_echo","Deep space rotates into Echo")
	sound.jukebox.launch_count = 0
	sound.jukebox.play("ascent",3)
	check(sound.jukebox.track=="liftoff","Liftoff Pulse")
	sound.jukebox.play("forest",3)
	for area in ["ascent","kryos_orbit","kryos_ice","forest","embers","vent"]:
		sound.jukebox.play(area,3)
		check(sound.jukebox.track==area and sound.jukebox.deck[area].stream.loop,area+" loops")
