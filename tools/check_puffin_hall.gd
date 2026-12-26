extends SceneTree
## The Puffin in the assembly hall: price, purchase, loading, taking out, Creative.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_puffin_hall.gd

var failures := 0


func _initialize(): run.call_deferred()


func check(ok: bool, what: String):
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)


func ticks(n: int):
	for i in n: await process_frame


func hall(design: String):
	var w = root.get_node("Workshop")
	w.decode(FileAccess.get_file_as_string("res://data/%s.json" % design))
	for r in w.layout: r.erase("cargo")
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	await ticks(20)
	return current_scene


func run():
	var w = root.get_node("Workshop")
	var session = root.get_node("Session")
	var home: Array = w.snapshot()
	session.career = true
	session._own_career = true
	Contracts.reset()
	Contracts._own().money = 9000
	var h = await hall("sherpa")
	var s = h.puffin
	check(s.bays().size()==1 and s.model.visible,"One bay in the rocket, the Puffin on its stand")
	check(s.offer()[1]=="" ,"Quiet from afar")
	h.player.global_position = s.global_position+Vector3(0,.3,4.6)
	await ticks(5)
	check(s.offer()[0]=="buy" and s.prompt.text.contains(Career.cash(2500)),"Price: %s" % s.prompt.text.replace("\n"," | "))
	s.swap()
	check(s.full()==null,"Not without paying")
	check(s.press() and Career.money()==6500 and Career.has_puffin(),"Bought")
	await ticks(3)
	check(s.offer()[0]=="swap","Next: %s" % s.offer()[1])
	var weight: float = h.assembly.weigh()
	s.press()
	await ticks(20)
	check(s.flying>0. and s.bay.t>0.,"On its way, the door opens")
	await ticks(120)
	check(s.full()!=null and not s.model.visible and s.full().load_model.visible and s.full().t==0.,"Aboard, door shut, stand empty")
	check(absf(h.assembly.weigh()-weight-260.)<1.,"260 kg more")
	check(w.encode().contains("puffin"),"Saved with the design")
	check(Career.cost(w.layout)<30000,"The rocket costs %s, the Puffin is not in it" % Career.cash(Career.cost(w.layout)))
	s.press()
	await ticks(140)
	check(s.full()==null and s.model.visible,"Back on the stand")
	h = await hall("hopper")
	s = h.puffin
	h.player.global_position = s.global_position+Vector3(0,.3,4.6)
	await ticks(5)
	check(s.offer()[0]=="" and s.offer()[1].contains("launch pad"),"No bay: %s" % s.offer()[1].replace("\n"," | "))
	Contracts.reset()
	session.career = false
	h = await hall("sherpa")
	h.puffin.swap()
	await ticks(140)
	check(h.puffin.full()!=null and h.puffin.model.visible,"Creative: free, and another one on the stand")
	w.restore(home)
	print("Failures: ",failures)
	quit(failures)
