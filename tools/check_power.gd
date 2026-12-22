extends SceneTree
var failures:=0

func _initialize():
	run.call_deferred()

func check(ok:bool,label:String):
	print("PASS " if ok else "FAIL ",label)
	failures+=int(not ok)

func run():
	var w=root.get_node("Workshop")
	w.decode(FileAccess.get_file_as_string("res://data/kryos_32.json"))
	check(w.valid() and w.matches_file("res://data/kryos_express.json"),"Horizon design upgraded")
	var b:=RocketBody.new()
	b.configure(w.flight_stack())
	root.add_child(b)
	b.freeze=true
	var engine:Dictionary
	for row in b.stack.entries:
		if row.id=="aurora":
			engine=row
			engine.active=true
	var sun:Vector3=root.get_node("Navigation").solar_dir()
	b.position=sun*400000.-Vector3.UP*300000.
	b.throttle=1
	b._burn(1)
	check(engine.power==1 and b.bus.charge==409 and b.bus.draw==3600,"Full vacuum thrust")
	b.bus.charge=.25
	b._burn(1)
	check(is_equal_approx(engine.power,.25) and b.bus.charge==0,"Partial power at cutoff")
	var fuel:=b.fuel
	b._burn(1)
	check(engine.power==0 and b.fuel==fuel,"Empty battery cuts fuel and thrust")
	b.bus.toggle()
	b.bus.advance(b,1.)
	check(b.bus.extension>0 and b.bus.extension<1 and b.bus.generation==0,"Deploying")
	b.bus.advance(b,3.)
	check(b.bus.generation==1080 and b.bus.charge>0,"Sunlight")
	var stored:float=b.bus.charge
	b.position=-sun*400000.-Vector3.UP*300000.
	b.bus.advance(b,10.)
	check(b.bus.generation==0 and b.bus.charge==stored,"Eclipse")
	b.bus.toggle()
	b.bus.advance(b,3.)
	check(b.bus.extension==0,"Fold")
	b.bus.store_energy()
	var bus=preload("res://scripts/flight/power_bus.gd").new()
	bus.configure(b.stack.entries)
	check(bus.charge==stored,"Staging keeps charge")
	b.queue_free()
	await process_frame
	print("Failures: ",failures)
	quit(int(failures>0))
