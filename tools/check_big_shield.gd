extends SceneTree
## H-3: fits the 3.1 m family, shelters everything stacked on it, brakes harder than a bare base.
const Reentry := preload("res://scripts/flight/reentry.gd")
var failures := 0

func _initialize():
	run.call_deferred()

func check(ok: bool, what: String):
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)

func run():
	var w = root.get_node("Workshop")
	var build := func(ids: Array):
		w.layout = []
		w.stages = 1
		var y := 0.
		for id in ids:
			var h: float = w.CATALOG[id].height
			w.layout.append(w.item(id,Vector3.UP*(y+h/2)))
			y += h
		return w.flight_stack()
	check(w.CATALOG.titan_shield.radius==w.CATALOG.titan.radius,"Same diameter as the Titan tank")
	check("titan_shield" in w.SHOP_ORDER and w.SHOP_ORDER.size()==w.CATALOG.size(),"On sale at the parts counter")
	var stack = build.call(["titan_shield","horizon","shoulder","capsule","chute"])
	check(w.groups(w.layout).size()==1,"Snaps under a Horizon, tops a full stack")
	var hot := func(s,up: Vector3,spent := false):
		var model := Reentry.new()
		model.wake = up
		for i in 120:
			if spent and i>0: s.entries[0].thermal.ablator = 0.
			model._heat_step(s,1900.,1.,1./60)
		var t := []
		for e in s.entries: t.append(e.thermal.temperature)
		var out := [t,model.has_shield,model.shield_left]
		model.free()
		return out
	var cold: Array = hot.call(stack,Vector3.UP)
	print(cold)
	check(cold[1] and cold[2]<1. and cold[2]>.7,"It ablates slowly (%.3f)" % cold[2])
	var bare: Array = hot.call(build.call(["horizon","shoulder","capsule","chute"]),Vector3.UP)
	print(bare)
	check(range(3).all(func(i): return cold[0][i+1]-20<.12*(bare[0][i]-20)),"Everything behind it stays cool")
	var wrong: Array = hot.call(build.call(["titan_shield","horizon","shoulder","capsule","chute"]),Vector3.DOWN)
	check(wrong[0][1]>.95*bare[0][0],"Nose first it protects nothing")
	var worn: Array = hot.call(build.call(["titan_shield","horizon","shoulder","capsule","chute"]),Vector3.UP,true)
	check(worn[0][1]>.9*bare[0][0],"A spent shield protects nothing")
	# Drag area, base first.
	var Aero = load("res://scripts/flight/aerodynamics.gd")
	var with: Vector3 = Aero.new(stack).solve(Vector3.DOWN*300,Vector3.ZERO,Vector3.ZERO,1.,9000.)
	var without: Vector3 = Aero.new(build.call(["horizon","shoulder","capsule","chute"])).solve(Vector3.DOWN*300,Vector3.ZERO,Vector3.ZERO,1.,9000.)
	check(with.y>without.y*2.,"Air brake: %.0f against %.0f kN" % [with.y/1000.,without.y/1000.])
	print("Failures: ",failures)
	quit(failures)
