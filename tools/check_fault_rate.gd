extends SceneTree
## Breakdowns on whole flights of the autopilots, alone. Takes minutes for every flight.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_fault_rate.gd -- <design> <contract or -> [kind ...]
## Without kinds: forty pairs of dice ride along, how often would something break?
## With kinds: each of them breaks at the first chance, nobody repairs it for a minute, and the
## rocket has to come down whole.
const DICE := 40
const IDLE := 60.5
var failures := 0
var w: Node


func _initialize(): run.call_deferred()


func check(ok: bool, what: String):
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)


func pad(design: String, job: String):
	if current_scene: unload_current_scene()
	await process_frame
	Contracts.decline()
	if job!="-": check(Contracts.accept(StringName(job))=="","%s accepted"%job)
	w.decode(FileAccess.get_file_as_string("res://data/%s.json"%design))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	for i in 20: await physics_frame
	if job!="-":
		var goods := []
		var need: Dictionary = f.jobs.job().need
		for k in need: for i in int(need[k]): goods.append(k)
		for row in f.rocket.stack.entries:
			if row.id=="cargo": for i in goods.size(): Cargo.set_slot(row,i,goods[i])
		f.rocket.stack.refresh_cargo()
		f.rocket._update_mass()
	f.faults.wait = 1e12
	return f


func fly(design: String, job: String, kind := ""):
	var f = await pad(design,job)
	var x = f.faults
	var dice := []
	if kind=="":
		for i in DICE:
			var d = load("res://tools/fault_dice.gd").new()
			d.flight = f
			d._deal()
			dice.append(d)
	f.guide()
	var struck := -1.
	var broke := "" 
	var hit_at := ""
	var ticks := 0
	var turned := false
	var warm := 0.
	while ticks<60*3600:
		await physics_frame
		ticks += 1
		warm = maxf(warm,f.rocket.recovery.heat_load)
		if f.rocket.broken or f.landings>0: break
		if f.orbital.docked(): break
		if not f.launched: continue
		if ticks%6==0 and f.airborne: for d in dice: d._roll(.1)
		# The orbiter only comes home when asked to.
		if design=="orbiter" and f.pilot.mode=="Orbit" and not turned and ticks>60*900:
			turned = true
			f.guide()
		if f.rocket.recovery.chute_state=="Packed" and design=="orbiter" and turned and f.pilot.mode=="" and not x.has("chute_jam",0): f.rocket.recovery.arm()
		if kind!="" and f.airborne:
			x.hop = maxf(x.hop,ticks/60.-3.)
			if struck<0.:
				var now: String = x.phase()
				if now!="":
					var spots: Array = x._candidates(now).filter(func(c): return c[0]==kind)
					if spots:
						x.strike(kind,spots[randi()%spots.size()][1])
						struck = 0.
						hit_at = "%s, %.0f km, %.0f s"%[now,f.rocket.altitude()*.001,f.duration]
			else:
				struck += 1./60.
				if struck>IDLE and x.list:
					broke = str(x.list.map(func(q): return q.kind))
					x.list.clear()
					x._changed()
	print("  end: mode ",f.pilot.mode," status ",f.pilot.get("status")," alt ",f.rocket.altitude()," v ",f.rocket.linear_velocity.length()," fuel ",f.rocket.liquid_fuel()," chute ",f.rocket.recovery.chute_state," impact ",f.rocket.impact_speed ," heat ",f.rocket.recovery.heat_load," most ",warm," t ",f.duration)
	var b = f.rocket
	for i in 120: await physics_frame
	var end := "docked" if f.orbital.docked() else "down at %.1f m/s, %.0f m from the goal"%[b.touchdown,off(f)]
	var ok: bool = not b.broken and (f.orbital.docked() or f.landings>0 and b.touchdown<9.5)
	if kind!="":
		check(struck>=0. and ok,"%s %s: %s breaks (%s), after a minute %s: %s"%[design,job,kind,hit_at,broke,end if not b.broken else "LOST"])
		return
	check(ok,"%s %s: %s after %.0f s"%[design,job,end,f.duration])
	var counts := {}
	var kinds := {}
	var sum := 0
	var early := INF
	for d in dice:
		counts[d.told.size()] = counts.get(d.told.size(),0)+1
		sum += d.told.size()
		for t in d.told:
			kinds[t[0]] = kinds.get(t[0],0)+1
			early = minf(early,t[2])
		d.free()
	print("  faults a flight -> flights: ",counts,"   kinds: ",kinds)
	check(sum>=DICE*.95 and sum<=DICE*2. and counts.get(0,0)<=DICE*.12 and counts.keys().max()<=3,"%.2f breakdowns a flight alone, first after %.0f s"%[float(sum)/DICE,early])
	check(early>=45.,"Never in the first 45 s")


func off(f) -> float:
	var there: Vector3 = f.pilot.target if "target" in f.pilot else Vector3.UP
	return f.world.radial(f.rocket.position).normalized().angle_to(there)*Terrain.RADIUS


func run():
	w = root.get_node("Workshop")
	var session := root.get_node("Session")
	session.career = true
	session._own_career = true
	Contracts.reset()
	for row in Career.CLIENTS: Contracts._own().rep[String(row)] = 200
	Contracts._own().met = Array(Career.CLIENTS.keys()).map(func(c): return String(c))
	for i in 8: Contracts._own().done[String(CareerJobs.OFFICE[i].id)] = 1
	Contracts._own().money = 1000000
	var args := OS.get_cmdline_user_args()
	if args.size()<3: await fly(args[0],args[1])
	else:
		for kind in args.slice(2): await fly(args[0],args[1],kind)
	print("Failures: ",failures)
	quit(failures)
