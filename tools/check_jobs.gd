extends SceneTree
## Judging of the career's jobs in the real launch scene: every kind and every limit done right
## and done wrong, another try after a failure, goals of map and autopilot, save and load, and
## Creative as it was. Rockets and crates are moved by hand; the last metres are real.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_jobs.gd [-- part ...]
## parts: book flights delivery limits return parcel passenger people kryos creative

var failures := 0
var f
var w: Node
var nav: Node
var session: Node


func _initialize(): run.call_deferred()


func check(ok: bool, what: String):
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)


func ticks(n: int):
	for i in n: await physics_frame


func book(levels := {}, flights := 8):
	Contracts.reset()
	var s: Dictionary = Contracts._own()
	for client in Career.CLIENTS:
		s.rep[String(client)] = levels.get(client,150)
		if client!=&"office": s.met.append(String(client))
	for i in flights: s.done[String(CareerJobs.OFFICE[i].id)] = 1


## The pad with a rocket and a contract. Nothing breaks by itself here.
func pad(design: String, id: StringName):
	if design!="": check(w.decode(FileAccess.get_file_as_string("res://data/%s.json" % design)),"%s for %s" % [design,id])
	if current_scene: unload_current_scene()      # as in the hall: the last rocket is history
	await process_frame
	var why: String = Contracts.accept(id)
	if why!="": check(false,"%s refused: %s" % [id,why])
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	f.faults.wait = 1e12
	await ticks(4)


func take_off():
	f.launched = true
	f.stage = maxi(f.stage,1)
	f.rocket.freeze = false
	f.throttle_command = 0.
	f.rocket.throttle = 0.


func direction(place: StringName) -> Vector3:
	return Vector3.UP if place==&"home" else Stations.place(place).get("land",Stations.direction(Stations.place(place)))


## The rocket hangs `up` metres over a point `east` metres beside a place, upright.
func hover(place: StringName, up: float, east := 0.):
	var d := direction(place)
	var side := Vector3(0,0,1).cross(d).normalized()
	d = (d+side*east/Terrain.RADIUS).normalized()
	var level: float = 0. if place==&"home" else float(Stations.place(place).level)
	var r := Terrain.RADIUS+level+up
	var p := PackedFloat64Array([d.x*r,d.y*r,d.z*r])
	f.world.origin = Vector3i((d*r-Vector3.UP*Terrain.RADIUS).round())
	var b: RocketBody = f.rocket
	b.global_transform = Transform3D(f.world.tangent(p),f.world.local(p))
	b.linear_velocity = Vector3.ZERO
	b.angular_velocity = Vector3.ZERO
	b.incoming = Vector3.ZERO
	b.incoming_spin = Vector3.ZERO
	b.residual = Vector3.ZERO
	b.reset_physics_interpolation()
	await ticks(3)


## Sets the rocket down at `speed` and lets it settle.
func land(place: StringName, speed := 1.5, east := 0.):
	await hover(place,3.,east)
	var b: RocketBody = f.rocket
	var before: int = f.landings
	for i in 600:
		if not b.on_ground and f.landings==before:
			b.linear_velocity = -b.up()*speed
			b.angular_velocity = Vector3.ZERO
		await physics_frame
		if f.landings>before: break
	for i in 420:
		b.angular_velocity *= .5
		await physics_frame
		if f.jobs.rested>1.8: break
	await ticks(35)


## The crates of the contract, one name each.
func goods() -> Array:
	var out := []
	var need: Dictionary = Contracts.current().get("need",{})
	for k in need:
		for i in need[k]: out.append(k)
	return out if not out.is_empty() else ["L","S"]


func load_up(on := true):
	for row in f.rocket.stack.entries:
		if row.id=="cargo":
			row.cargo = goods() if on else ["",""]
			row.erase("cargo_state")
	f.rocket.stack.refresh_cargo()
	f.rocket._update_mass()
	if on:
		for id in f.cargo.crates.keys(): f.cargo.remove(f.cargo.crates[id])
	await ticks(35)


## Both crates out of the bay and onto the ground, `far` metres from the middle of a place.
func unload(place: StringName, far := 12.):
	var state := [1.,1.]
	for row in f.rocket.stack.entries:
		if row.id=="cargo": state = Cargo.conditions(row)
	load_up(false)
	var d := direction(place)
	var side := Vector3(0,0,1).cross(d).normalized()
	for i in goods().size():
		var q := (d+side*(far+1.4*i)/Terrain.RADIUS).normalized()*Terrain.RADIUS
		var spot: Vector3 = f.world.local(PackedFloat64Array([q.x,q.y,q.z]))
		spot -= f.world.up(spot)*(f.ground.agl(spot)-.5)
		f.cargo.spawn(goods()[i],Transform3D(f.world.tangent(f.world.planet(spot)),spot)).cond = state[i]
	await ticks(110)


func done() -> bool: return Contracts.status()==Contracts.COMPLETE


func words() -> String: return f.station.goal_line.text


func frames(n := 3):
	for i in n: await process_frame


func run():
	w = root.get_node("Workshop")
	nav = root.get_node("Navigation")
	session = root.get_node("Session")
	session.career = true
	session._own_career = true
	nav.set_time(1)
	var want := OS.get_cmdline_user_args()
	for part in ["book","flights","delivery","limits","return","parcel","passenger","places","people","kryos","creative"]:
		if want.is_empty() or part in want: await call("_"+part)
	session.career = true
	Contracts.reset()
	session.career = false
	Contracts.reset()
	print("Failures: ",failures)
	quit(failures)


# ---------------------------------------------------------------- the book


func _book():
	book({&"kettle":46})
	check(Contracts.accept(&"kettle_eggs")=="","A contract of the career is taken")
	check(Contracts.gate(Contracts.by_id(&"kettle_tea"))=="Drop the current contract first","One at a time")
	Contracts._loaded = ""
	check(Contracts.active() and Contracts.current().id==&"kettle_eggs" and Contracts.met(&"kettle") and Career.rep(&"kettle")==46,"Contract, reputation and clients survive a restart")
	var file := FileAccess.open(Contracts.CAREER,FileAccess.WRITE)
	file.store_string('{"id":"supply_kettle","status":"active","done":{"supply_kettle":3},"log":[],"repairs":4}')
	file.close()
	Contracts._loaded = ""
	check(Contracts.status()==Contracts.IDLE and Contracts._own().repairs==4 and Contracts.times_done(&"supply_kettle")==3 and Career.money()==Career.START and not Contracts.met(&"kettle"),"A book of v0.0.38 loads, its old delivery is closed")
	check(Contracts.gate(Contracts.by_id(&"supply_kettle"))!="","Creative's contracts stay out of the career")


# ---------------------------------------------------------------- the office


func _flights():
	book({&"office":0},0)
	await pad("hopper",&"office_ground")
	check(f.cargo.crates.is_empty() and f.jobs.goal()==&"","Nothing to load, nowhere to go")
	take_off()
	await hover(&"home",700.)
	await land(&"home",1.5,300.)
	check(not done(),"700 m is not one kilometre")
	await hover(&"home",1200.)
	await frames()
	check(f.station.gauges.visible and f.station.gauges.cells[0].label.text.contains("now land"),"The plate says: "+f.station.gauges.cells[0].label.text)
	check(not done(),"Not done before the landing")
	var purse := Career.money()
	await land(&"home",1.5,300.)
	check(done() and Career.money()==purse+500 and Career.level(&"office")==1,"1 km and back: paid 500, office level 1")
	check(Contracts.last_reward.id==&"office_ground" and Contracts.last_reward.opened.has("passenger"),"last_reward names what opened: %s" % [Contracts.last_reward.opened])
	check(f.station.banner.visible and f.station.banner_pay.visible and f.station.banner_new.visible,"Banner: %s / %s" % [f.station.banner_pay.text,f.station.banner_new.text])
	Contracts.accept(&"office_ground")
	await ticks(40)
	check(not done() and Contracts.current().pay==170,"The same flight again counts from the ground, for a third")
	Contracts.decline()

	Contracts.accept(&"office_ten")
	await hover(&"home",10100.)
	await land(&"home",1.5,300.)
	check(done(),"Ten kilometres")

	Contracts.accept(&"office_soft")
	await hover(&"home",3100.)
	await land(&"home",7.,300.)
	check(not done() and not f.rocket.broken,"7 m/s are not soft hands (%.1f)" % f.rocket.touchdown)
	await land(&"home",2.,300.)
	check(not done(),"A soft hop does not make up for it")
	await hover(&"home",3100.)
	await land(&"home",2.,300.)
	check(done(),"Soft hands (%.1f m/s)" % f.rocket.touchdown)

	Contracts.accept(&"office_engine")
	await hover(&"home",5100.)
	await land(&"home",1.5,300.)
	check(done(),"The engine came home")

	check(Contracts.accept(&"office_wave").begins_with("First: "),"Two at a time: "+Contracts.gate(Contracts.by_id(&"office_wave")))
	Contracts.decline()
	var rows := []
	var y := 0.
	for id in ["engine","tank","ring","engine","tank","capsule","chute"]:
		var h: float = w.CATALOG[id].height
		rows.append(w.item(id,Vector3.UP*(y+h/2)))
		y += h
	rows[2].stage = 1
	rows[3].stage = 1
	w.layout = rows
	w.stages = 2
	await pad("",&"office_stage")
	take_off()
	await land(&"home",1.5,300.)
	check(not done(),"One piece is not two")
	await hover(&"home",2000.)
	f._ignite()
	await ticks(5)
	check(f.detached.size()==1 and f.jobs.run.staged,"A stage is gone")
	f.throttle_command = 0.
	await land(&"home",1.5,-300.)
	check(done(),"Two is better")

	await pad("hopper",&"office_space")
	take_off()
	await hover(&"home",70500.)
	await ticks(5)
	await land(&"home",1.5,300.)
	check(done() and Career.level(&"office")==3,"Technically space, office level 3")
	check(Contracts.offers(&"kettle").size()>0 and Contracts.lock(Contracts.by_id(&"kettle_tea"))=="","Kettle Flats may be flown now")

	# The wave: only from the cable, only up there.
	await pad("orbiter",&"office_wave")          # no crew pod: the pilot does it
	take_off()
	f.social.request("move",5)
	await ticks(40)
	check(not done(),"Waving from the seat is not enough")
	await hover(&"home",120000.)
	f.airborne = true
	f.rocket.linear_velocity = Vector3(900,300,0)
	await ticks(10)
	f.boarding.eva.start(f.boarding,f.boarding.seat_uid)
	await ticks(40)
	check(f.boarding.eva.active and not done(),"Outside, not waving yet")
	f.social.request("move",5)
	await ticks(45)
	check(done(),"Wave")
	check(f.boarding.eva.active and f.boarding.player.action==5,"The figure on the cable waves too")

	# Once around, at the height of a low orbit.
	await pad("hopper",&"office_orbit")
	take_off()
	f.set_physics_process(false)
	f.rocket.freeze = true
	f.airborne = true
	var r := Terrain.RADIUS+90000.
	for i in 74:
		var a := deg_to_rad(5.*i)
		var p := Vector3(sin(a),cos(a),0)*r
		f.world.origin = Vector3i((p-Vector3.UP*Terrain.RADIUS).round())
		f.rocket.position = f.world.local(PackedFloat64Array([p.x,p.y,p.z]))
		f.jobs._judge()
		if i==70: check(not done() and f.jobs.run.turn>5.9,"Not round yet (%.0f°)" % rad_to_deg(f.jobs.run.turn))
	check(done(),"Full circle")


# ---------------------------------------------------------------- deliveries and limits


func _delivery():
	book({&"kettle":0})
	Contracts._own().met.clear()
	await pad("hopper",&"kettle_tea")
	await ticks(70)
	check(f.cargo.crates.size()==2,"Both crates wait on the pad")
	await frames()
	check(words().contains("0/2 aboard"),"Plate on the pad: "+words())
	await load_up()
	take_off()
	check(f.jobs.collected() and f.jobs.goal()==&"kettle" and f.chart.goal==&"kettle","Loaded: map and plate point at Kettle Flats")
	f.pilot.pick(f)
	check(f.pilot.target_name=="Kettle Flats Station","So does the autopilot")
	var purse := Career.money()
	await land(&"kettle",1.5,30.)
	check(Contracts.met(&"kettle"),"Now we know Crumb")
	check(not done(),"Crates in the bay are not delivered")
	await unload(&"kettle",950.)
	check(not done(),"Nor 950 m away")
	for id in f.cargo.crates.keys(): f.cargo.remove(f.cargo.crates[id])
	await unload(&"kettle")
	check(done() and Career.money()==purse+3000 and Career.rep(&"kettle")==10 and Career.level(&"kettle")==1,"Delivered: 3 000 and level 1")
	check(Contracts.last_reward.opened==["taper"],"The taper opens")
	# The next job is taken from Crumb on the spot.
	check(Contracts.accept(&"kettle_tea")=="","Another delivery, taken at the station")
	await ticks(35)
	check(f.cargo.crates.is_empty() and f.jobs.goal()==&"home","The old crates are gone, the new ones wait at the spaceport")
	await land(&"home",1.5,200.)
	await ticks(40)
	check(f.cargo.crates.size()==2,"They come out when the rocket is home")
	await load_up()
	check(f.jobs.goal()==&"kettle","And off again")
	Contracts.decline()


func burn(seconds: float):
	f.rocket.fuel = 420.
	f.rocket._update_mass()
	for row in f.rocket.stack.entries: row.active = row.id in ["heavy","quad"]
	for i in int(seconds*60):
		f.throttle_command = 1.
		f.boarding.outside = false
		Input.action_release("ui_accept")
		await physics_frame
	f.throttle_command = 0.
	await ticks(35)


func _limits():
	# g
	book()
	await pad("hopper_xl",&"kettle_eggs")
	await load_up()
	take_off()
	f.pilot.pick(f)
	check(f.pilot.soft_accel<4.*9.81,"The autopilot knows about the eggs (%.1f m/s²)" % f.pilot.soft_accel)
	await hover(&"kettle",9000.)
	await burn(1.6)
	check(f.jobs.note.contains("omelette") and f.station.banner_title.text=="NOT THIS TIME","Too much g: %s" % f.jobs.note)
	await frames()
	check(words().contains("Failed") and Contracts.active(),"The plate says so and the contract stays: "+words())
	await land(&"kettle",1.5,30.)
	await unload(&"kettle")
	check(not done(),"Scrambled eggs are not accepted")
	await load_up()
	await land(&"home",1.5,200.)
	await ticks(40)
	check(f.jobs.note=="" and f.jobs.run.g<1.5,"Back home: fresh eggs, another try")
	await hover(&"kettle",9000.)
	await land(&"kettle",1.5,30.)
	await unload(&"kettle")
	check(done(),"Gently this time (peak %.1f g)" % f.jobs.run.g)

	# minutes
	Contracts.accept(&"kettle_soup")
	await land(&"home",1.5,200.)
	await ticks(40)
	await load_up()
	check(f.jobs.run.clock==0.,"The clock waits for the lift-off")
	await hover(&"kettle",4000.)
	await ticks(30)
	check(f.jobs.run.clock>.3,"Then it runs")
	f.jobs.run.clock = 18.*60.-.2
	await ticks(30)
	check(f.jobs.note.contains("Too late"),"Cold soup: "+f.jobs.note)
	Contracts.decline()
	Contracts.accept(&"kettle_soup")
	await land(&"home",1.5,200.)
	await ticks(40)
	await load_up()
	await land(&"kettle",1.5,30.)
	await unload(&"kettle")
	check(done() and not Contracts.offers(&"kettle").any(func(c): return c.id==&"kettle_soup"),"Hot soup, once")

	# soft
	await pad("hopper_xl",&"volcano_drill")
	await load_up()
	take_off()
	await land(&"volcano",6.,30.)
	check(f.jobs.note.contains("Touched down at") and not f.rocket.broken,"Too hard: "+f.jobs.note)
	await land(&"home",1.5,200.)
	await ticks(40)
	await land(&"volcano",1.5,30.)
	await unload(&"volcano")
	check(done(),"Softly")

	# night
	await pad("hopper_xl",&"dune_night")
	await load_up()
	take_off()
	nav.set_time(1)
	check(not nav.is_night(direction(&"dune")),"Day in the Dune Sea")
	await land(&"dune",1.5,30.)
	check(f.jobs.note.contains("daylight"),"Too bright: "+f.jobs.note)
	nav.set_time(3)
	await land(&"home",1.5,200.)
	await ticks(40)
	await land(&"dune",1.5,30.)
	await unload(&"dune")
	check(done(),"After dark")
	nav.set_time(1)


# ---------------------------------------------------------------- collecting


func _return():
	book()
	await pad("hopper",&"kettle_dishes")
	await ticks(130)
	check(f.cargo.crates.is_empty(),"No crates on the launch pad")
	check(f.jobs.goal()==&"kettle","First to Kettle Flats")
	f.pilot.pick(f)
	check(f.pilot.target_name=="Kettle Flats Station","Autopilot too")
	take_off()
	await land(&"kettle",1.5,30.)
	await ticks(40)
	check(f.cargo.crates.size()==2,"Two crates wait beside the pad")
	var low := INF
	var high := -INF
	for crate in f.cargo.loose():
		var gap: float = f.ground.agl(crate.global_position)-crate.half()
		low = minf(low,gap)
		high = maxf(high,gap)
	await ticks(60)
	check(low>-.1 and high<.4,"They stand on the asphalt (%.2f, %.2f)" % [low,high])
	await frames()
	check(words().contains("Load Hens + Crate S at Kettle Flats"),"Plate: "+words())
	await load_up()
	check(f.jobs.collected() and f.jobs.goal()==&"home","Loaded: now home")
	f.pilot.pick(f)
	check(f.pilot.target_name=="Launch pad" and f.pilot.target==Vector3.UP,"Autopilot: home")
	await ticks(60)
	check(f.cargo.crates.is_empty(),"No second set of plates")
	await land(&"home",1.5,200.)
	await frames()
	check(f.station.nav_line.text.contains("SPACEPORT"),"Plate: "+f.station.nav_line.text)
	await unload(&"home",950.)
	check(not done(),"950 m from the pad is not home")
	for id in f.cargo.crates.keys(): f.cargo.remove(f.cargo.crates[id])
	await unload(&"home",25.)
	check(done() and Contracts.last_reward.pay>3300,"The plates are home (%d)" % Contracts.last_reward.pay)

	# A flight that ends early starts over.
	await pad("hopper",&"kettle_dishes")
	take_off()
	await land(&"kettle",1.5,30.)
	await load_up()
	check(f.jobs.collected(),"Loaded again")
	await pad("hopper",&"kettle_dishes")
	check(Contracts.active() and not f.jobs.collected() and f.jobs.goal()==&"kettle","A new flight starts at the pick-up")


func _parcel():
	book()
	await pad("hopper_xl",&"polar_batteries")
	check(f.jobs.goal()==&"polar","First the Polar Cap")
	take_off()
	await land(&"polar",1.5,30.)
	await ticks(40)
	check(f.cargo.crates.size()==2,"Batteries wait at the Polar Cap")
	await load_up()
	check(f.jobs.goal()==&"volcano","Then the Caldera")
	f.pilot.pick(f)
	check(f.pilot.target_name=="Caldera Station","Autopilot: the Caldera")
	await hover(&"volcano",3000.)
	f.jobs.run.clock = 28.*60.-.1
	await ticks(20)
	check(f.jobs.note.contains("Too late"),"Frozen")
	await land(&"polar",1.5,30.)
	await ticks(40)
	check(f.jobs.note=="" and f.jobs.run.clock==0. and f.cargo.crates.size()==2,"Fresh ones again at the Polar Cap")
	await load_up()
	await land(&"volcano",1.5,30.)
	await unload(&"volcano")
	check(done() and Contracts.last_reward.client==&"polar","Delivered, Nobody pays")


# ---------------------------------------------------------------- passengers


func _passenger():
	book()
	await pad("polar",&"kettle_holiday")
	check(f.jobs.goal()==&"kettle" and f.jobs.riding==&"" and f.jobs.seat_uid==-1,"Crumb waits at Kettle Flats")
	f.pilot.pick(f)
	check(f.pilot.target_name=="Kettle Flats Station","An Express flies where the job is")
	take_off()
	await land(&"kettle",1.5,900.)
	await ticks(260)
	check(f.jobs.riding==&"","900 m are too far to walk")
	await hover(&"kettle",3.,30.)
	check(not f.jobs.passenger_ready(),"Not while it moves")
	await land(&"kettle",1.5,30.)
	check(f.jobs.passenger_ready() or f.jobs.riding!=&"","Ready to board")
	await ticks(200)
	var uid: int = f.jobs.seat_uid
	check(f.jobs.riding==&"kettle" and uid>=0,"Crumb gets in by themselves")
	check(f.jobs.free_seat()>=0 and f.jobs.free_seat()!=uid,"The other seat stays free")
	check(f.boarding.taken.has(uid),"The seat is taken for everybody")
	check(f.jobs.goal()==&"home","Now home")
	f.pilot.pick(f)
	check(f.pilot.target_name=="Launch pad","Autopilot: home, not the Polar Cap")
	await land(&"dune",1.5,30.)
	check(f.jobs.riding==&"kettle" and not done(),"Nobody gets off at the wrong station")
	await hover(&"dune",800.)
	f.rocket._break_up(f.rocket.position)
	await ticks(60)
	check(f.jobs.riding==&"" and f.jobs.seat_uid==-1 and Contracts.active(),"Rocket lost: Crumb is back, the contract stays")
	check(f.station.banner_sub.text.contains("Crumb"),"The news: "+f.station.banner_sub.text)
	check(not f.boarding.taken.has(uid),"The seat is nobody's again")

	await pad("polar",&"kettle_holiday")
	take_off()
	await land(&"kettle",1.5,30.)
	await ticks(200)
	check(f.jobs.riding==&"kettle","Second try")
	await land(&"home",1.5,250.)
	await ticks(60)
	check(done() and f.jobs.riding==&"" and f.jobs.seat_uid==-1,"Crumb gets off at the spaceport")
	await pad("hopper_xl",&"kettle_tea")
	Contracts.decline()
	check(Contracts.gate(Contracts.by_id(&"kettle_holiday"))=="Needs a C-04 Vista","A rocket without a Vista cannot take passengers")


## The same with the people of scripts/people: asked for a job face to face, seen in the cabin.
## The crater has the core of the wreck, the beacon wants a visit on foot.
func _places():
	book()
	await pad("hopper_xl",&"dune_core")
	check(f.jobs.goal()==&"crater" and f.chart.goal==&"crater","To the crater first: "+f.jobs.task())
	take_off()
	await land(&"crater")
	await until_crate("W")
	var core: Array = f.cargo.crates.values().filter(func(c): return c.kind=="W")
	check(core.size()==1 and f.cargo.crates.size()==1,"One core in the hole, nothing else")
	await frames()
	check(f.station.nav_line.visible and f.station.nav_line.text.contains("WRECK CRATER"),"The way: "+f.station.nav_line.text)
	if core: check(core[0].global_position.distance_to(f.rocket.global_position)<450.,"%d m to walk" % core[0].global_position.distance_to(f.rocket.global_position))
	await load_up()
	check(f.jobs.collected() and f.jobs.goal()==&"dune","Now to the Dune Sea: "+f.jobs.task())
	await land(&"dune")
	await unload(&"dune")
	check(done(),"Haggle has it")
	# The next contract finds a core again.
	Contracts.decline()
	check(Contracts.accept(&"volcano_core")=="","Rivet wants one too")
	await ticks(40)
	check(f.cargo.crates.is_empty() and f.jobs.goal()==&"crater","Not the same one twice")
	f.launched = true
	await land(&"crater")
	await until_crate("W")
	check(f.cargo.crates.size()==1,"The hole has another")

	await pad_free("hopper_xl",&"ridge_beacon")
	check(f.jobs.goal()==&"beacon" and Stations.place(&"beacon").title!="","Find the beacon")
	take_off()
	await land(&"beacon")
	await frames()
	check(f.station.nav_line.visible and f.station.nav_line.text.contains("DISTRESS BEACON") and not done(),"The way: "+f.station.nav_line.text)
	for i in 900:                       # it may slide a little on the slope
		if f.boarding.can_exit(): break
		await physics_frame
	f.boarding.disembark()
	await ticks(90)
	check(f.boarding.outside and not done(),"On foot beside the rocket")
	var lights: Node = get_first_node_in_group("chubz_highlands")
	check(lights!=null and lights.beacon.visible,"It blinks over there, %d m" % lights.beacon.global_position.distance_to(f.boarding.player.global_position))
	for i in 60:
		f.boarding.player.global_position = lights.beacon.global_position+f.world.up(lights.beacon.global_position)*1.5+Vector3(2,0,0)
		f.boarding.player.velocity = Vector3.ZERO
		await physics_frame
		await process_frame
	check(done() and lights.quiet and not lights.flash.visible,"Off")
	Contracts.decline()


func pad_free(design: String, id: StringName):
	Contracts.decline()
	await pad(design,id)


func until_crate(kind: String):
	for i in 200:
		if f.cargo.crates.values().any(func(c): return c.kind==kind): return
		await physics_frame


func _people():
	book()
	await pad("polar",&"dune_filters")
	take_off()
	await land(&"dune",1.5,20.)
	Contracts.decline()
	f.boarding.disembark()
	await ticks(60)
	var who = f.people
	check(who.crew.has(&"dune") and who.whereabouts(&"dune")==&"dune","Haggle stands at the Dune Sea")
	var spot: Vector3 = who.crew[&"dune"].figure.global_position-who.crew[&"dune"].figure.get_parent().global_basis.z*1.3
	f.boarding.player.global_position = spot+f.world.up(spot)*.1
	await ticks(20)
	who.talk.open(&"dune")
	await frames()
	var ids: Array = who.talk.offers.map(func(c): return c.id)
	check(ids.size()==5 and &"dune_night" in ids and &"dune_visit" in ids,"The talk window offers the career's jobs: %s" % [ids])
	who.talk.choose(ids.find(&"dune_visit"))
	who.talk.accept()
	check(Contracts.active() and Contracts.current().id==&"dune_visit","Taken from Haggle in person")
	await ticks(260)
	check(f.jobs.riding==&"dune" and who.riding()==&"dune" and who.whereabouts(&"dune")==&"dune" and not who.crew.has(&"dune"),"Haggle has left the pad for the Vista")
	check(who.talk.client==&"","And the talk is over")
	f.boarding.enter_seat(f.boarding.hatches()[0].uid,"pilot")
	# From the seat across, Haggle is there.
	f.boarding.seat = "passenger"
	f.boarding.seat_uid = f.jobs.seat_uid ^ RocketStack.OPPOSITE
	f.cockpit.enable()
	for i in 12: await process_frame
	check(is_instance_valid(who.passenger) and who.passenger.client==&"dune","Haggle sits in the other seat of the Vista")
	f.cockpit.toggle()
	await land(&"kettle",1.5,30.)
	await ticks(60)
	check(done() and Contracts.last_reward.id==&"dune_visit","Business lunch")
	await ticks(60)
	check(who.whereabouts(&"dune")==&"kettle" and who.crew.has(&"dune") and who.crew.has(&"kettle"),"Haggle and Crumb both stand at Kettle Flats now")


func _kryos():
	book()
	await pad("kryos_express",&"ridge_kryos")
	await ticks(70)
	check(f.cargo.crates.size()==2,"Lens's crates wait on the pad")
	await load_up()
	f.launched = true
	f.rocket.freeze = true
	f.switch_frame(true)
	var p: Vector3 = Stations.flag_point(Stations.FLAG_SPOT)
	f.world.origin = Vector3i((p-Vector3.UP*f.world.radius).round())
	f.rocket.position = f.world.local(PackedFloat64Array([p.x,p.y,p.z]))
	f.rocket.basis = f.world.tangent(PackedFloat64Array([p.x,p.y,p.z]))
	f.ground.reset_frame()
	await ticks(20)
	load_up(false)
	var flag: Node3D = f.station.flag
	var up: Vector3 = f.world.up(flag.global_position)
	for i in 2:
		var spot: Vector3 = flag.global_position+flag.global_basis.x*(3.+2.*i)
		spot -= up*(f.ground.agl(spot)-1.)
		f.cargo.spawn(goods()[i],Transform3D(flag.global_basis,spot))
	await ticks(420)
	check(done() and Contracts.last_reward.pay==15000,"Ice breaker pays 15 000")


func _creative():
	session.career = false
	Contracts.reset()
	check(Contracts.offers(&"kettle").is_empty() and Contracts.accept(&"kettle_tea")!="","No career jobs in Creative")
	await pad("hopper",&"supply_kettle")
	await ticks(70)
	check(f.cargo.crates.size()==2 and f.jobs.job().is_empty(),"Supply run: crates on the pad")
	take_off()
	await frames()
	check(words()==Contracts.objective() and not f.station.gauges.visible,"The old plate: "+words())
	f.pilot.pick(f)
	check(f.pilot.target_name=="Kettle Flats Station" and f.pilot.soft_accel==INF,"The old autopilot")
	await land(&"kettle",1.5,30.)
	for id in f.cargo.crates.keys(): f.cargo.remove(f.cargo.crates[id])
	await unload(&"kettle")
	check(done() and Contracts.last_reward.is_empty() and Contracts._own().money==Career.START and Contracts._own().rep.is_empty() and Contracts._own().met.is_empty(),"Delivered: no money, no reputation")
	check(not f.station.banner_pay.visible and f.station.banner_title.text=="CONTRACT COMPLETE","The old banner")
