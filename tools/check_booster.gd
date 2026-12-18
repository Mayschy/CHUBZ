extends SceneTree
## Solid propellant isolation, socket compatibility and HUD motion.

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	if not ok: failures += 1


func run() -> void:
	var w = root.get_node("Workshop")
	var booster: Dictionary = w.item("booster",Vector3.ZERO)
	var cone: Dictionary = w.item("fairing",Vector3.UP*2.75)
	check(w.groups([booster,cone]).size()==1,"Separate nose cone snaps to booster")
	w.layout = [booster,w.item("capsule",Vector3.UP*(2.15+w.CATALOG.capsule.height*.5))]
	check(w.valid(),"Booster launches without a tank")
	var liquid: Dictionary = w.item("engine",Vector3.DOWN*4)
	var body := RocketBody.new()
	body.freeze = true
	body.configure(RocketStack.from_rows([booster,cone,liquid],w.CATALOG))
	root.add_child(body)
	check(body.aero.frontal<1.0,"Capped drag")
	liquid.active = true
	body.throttle = 1
	body._burn(1)
	check(liquid.power==0 and body.fuel==420,"Liquid engine cannot drain solid grain")
	body.throttle = 0
	booster.active = true
	body._burn(1)
	check(booster.power==1 and body.fuel<420,"Fixed thrust at zero throttle")
	var remaining := body.fuel
	body.free()
	body = RocketBody.new()
	body.freeze = true
	body.configure(RocketStack.from_rows([booster],w.CATALOG))
	root.add_child(body)
	check(body.fuel==remaining and body.aero.frontal>.9,"Separation preserves remaining grain")
	body._burn(30)
	body._burn(1)
	check(body.fuel==0 and booster.power==0 and body.active_count()==0,"Burnout")
	body.free()
	var hud := preload("res://scripts/flight/instruments.gd").new()
	root.add_child(hud)
	var gap := 1000.0
	for k in [1,2,3,1,2,3,-1,-1]:
		hud.toggle_panel(k)
		for frame in 21:
			for m in hud.modules: m._process(1.0/60)
			gap = min(gap,hud.recovery.position.y-hud.engines.get_rect().end.y,
				hud.controls.position.y-hud.flight_data.get_rect().end.y)
	check(gap>11,"Consistent gap throughout panel travel")
	hud.free()
	print("Failures: ",failures)
	quit(int(failures>0))
