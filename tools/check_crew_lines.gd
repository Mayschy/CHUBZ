extends SceneTree
## Crew speech: the event book against made-up telemetry, then the real bubble.
var Lines
const DT:=1./30.

class World:
	var icy:=false
	var radius:=60000.
class Portrait:
	var separation:=0.
	var stable:=false
	var faces:=[]
	func speak(i:int): faces.append(i)
class Bus:
	var opened:=false
	var panels:=[1]
	var capacity:=500.
	var charge:=500.
class Rocket:
	var gear_down:=false
	var bus:=Bus.new()
class Warp:
	var factor:=1
class Cabin:
	var up:=false
	func walking() -> bool: return up
class Net:
	var eva_crew:={}
class Social:
	var moves:={}
	var honks:=0
class Flight:
	var world:=World.new()
	var portrait:=Portrait.new()
	var rocket:=Rocket.new()
	var warp:=Warp.new()
	var cabin
	var net
	var social

var failures:=0
var book
var f
var t
var nav
var terrain
var seen:=0             # speeches of the current step
var heard:=[]           # [event, line, clock] of the whole flight
var last_shown:=""

func _initialize(): run.call_deferred()

func check(ok:bool,what:String):
	print("PASS " if ok else "FAIL ",what)
	failures+=int(not ok)

func fresh(launched:=true):
	f=Flight.new()
	book=Lines.new()
	book.flight=f
	book.idle=1e9
	t=load("res://scripts/flight/telemetry.gd").new()
	t.up=nav.solar_dir()
	t.basis=turn(t.up)
	t.air_top=70000.
	t.fuel=100.
	t.capacity=100.
	t.mass=1000.
	t.chute_state="Packed"
	t.on_ground=true
	t.load_g=1.
	heard.clear()
	if launched:
		step(1.)
		t.launched=true
		step(8.)
		t.on_ground=false
		t.thrust=20000.
		place(1500.)
		step(20.)
		heard.clear()

func turn(up:Vector3) -> Basis:
	return Basis(Quaternion(Vector3.UP,up)) if up.dot(Vector3.UP)>-.999 else Basis(Vector3.RIGHT,PI)

func place(alt:float,ground:=0.):
	t.altitude_asl=alt
	t.altitude_agl=alt-ground

func step(time:float):
	for i in int(time/DT):
		t.duration+=DT
		var stamp:Dictionary=book.spoken.duplicate()
		var line:String=book.watch(t,DT)
		for event in book.spoken:
			if stamp.get(event,-1.)!=book.spoken[event]: heard.append([event,book.last[event],book.clock])
		f.portrait.separation=maxf(0.,f.portrait.separation-DT)
		last_shown=line

func times(event:String) -> int:
	return heard.filter(func(h): return h[0]==event).size()

func once(event:String,what:String,time:=8.):
	step(time)
	check(times(event)==1,"%s: %s once %s"%[what,event,str(heard.map(func(h): return h[0]))])
	heard.clear()

func direction(want:int) -> Vector3:
	var rng:=RandomNumberGenerator.new()
	rng.seed=7
	for i in 20000:
		var p:=Vector3(rng.randfn(),rng.randfn(),rng.randfn()).normalized()
		if terrain.biome_v(p)==want and terrain.volcanoes.all(func(v): return v[0].angle_to(p)*f.world.radius>12000.): return p
	return Vector3.ZERO

func run():
	Lines=load("res://scripts/flight/crew_lines.gd")
	nav=root.get_node("Navigation")
	terrain=load("res://scripts/flight/terrain.gd").main()
	nav.sand.fronts.clear()
	seed(5)
	ascent()
	space()
	descent()
	kryos()
	crew()
	rules()
	await bubble()
	print("Failures: ",failures)
	quit(int(failures>0))

func ascent():
	fresh(false)
	t.capacity=0.
	once("no_tank","No tank on the pad",3.)
	fresh(false)
	step(2.)
	check(heard.is_empty(),"Silent on the pad until somebody is bored")
	book.idle=0.
	once("pad","Waiting on the pad",3.)
	t.launched=true
	step(.1)
	check(times("launch")==1,"Liftoff is announced at once")
	step(7.)
	check(times("launch")==1,"Launch once")
	heard.clear()
	t.on_ground=false
	t.thrust=20000.
	place(950.)
	once("climb","Leaving the pad behind")
	place(3000.)
	once("clouds","Through the clouds")
	place(8000.)
	t.speed=360.
	t.velocity=t.up*360.
	once("sonic","Sound barrier")
	t.load_g=3.2
	once("g","Heavy acceleration")
	t.load_g=1.
	f.portrait.separation=1.5
	once("stage","Stage separation")
	f.portrait.separation=1.5
	once("stage","Second separation")
	t.fuel=10.
	once("low_fuel","Nearly empty")
	t.fuel=0.
	t.thrust=0.
	once("dry","Empty tank")
	fresh()
	t.basis=turn(t.up)*Basis(Vector3.RIGHT,1.2)
	step(6.)
	check(times("tilt")==1,"Leaning under thrust")
	fresh()
	t.spin=3.
	once("spin","Spinning",7.)

func space():
	fresh()
	place(71000.)
	once("space","Above the air")
	t.thrust=0.
	once("cutoff","Engine off")
	t.velocity=-t.up*60.
	once("suborbit","Coming down without an orbit")
	t.velocity=Vector3.ZERO
	f.portrait.stable=true
	once("orbit","Stable orbit")
	f.warp.factor=4
	once("warp","Warp on")
	f.warp.factor=1
	once("unwarp","Warp off")
	t.up=-nav.solar_dir()
	t.basis=turn(t.up)
	once("night","Night side")
	t.up=nav.solar_dir()
	t.basis=turn(t.up)
	once("dawn","Sunrise")
	f.rocket.bus.opened=true
	once("panels","Solar wings")
	f.rocket.bus.charge=20.
	once("battery","Low battery")
	book.idle=0.
	once("coast","Boredom in space",6.)

func descent():
	for row in [[1,"snow"],[2,"desert"],[3,"alpine"]]:
		fresh()
		var place_dir:=direction(row[0])
		check(place_dir!=Vector3.ZERO,"Found "+row[1])
		t.up=place_dir
		t.basis=turn(t.up)
		place(9000.)
		step(6.)
		check(times(row[1])==1,"%s below %s"%[row[1],str(heard.map(func(h): return h[0]))])
	fresh()
	t.up=direction(0)
	place(9000.,-100.)
	step(6.)
	check(times("sea")==1,"Sea below")
	fresh()
	t.up=terrain.volcanoes[0][0]
	place(9000.)
	step(6.)
	check(times("volcano")==1,"Volcano below")
	fresh()
	nav.sand.fronts.append(Vector4(t.up.x,t.up.y,t.up.z,3000.))
	place(2000.)
	step(6.)
	check(times("dust")==1,"Inside a sandstorm")
	nav.sand.fronts.clear()
	fresh()
	place(40000.)
	step(20.)
	heard.clear()
	t.flux=45.
	once("heat","Warm hull")
	t.heat_load=.8
	once("hot","Burning hull")
	t.flux=0.
	t.heat_load=0.
	t.thrust=0.
	place(2000.)
	t.velocity=-t.up*80.
	step(6.)
	check(times("fall")==1,"Falling without a chute")
	heard.clear()
	for row in [["Armed","chute_arm"],["Drogue","drogue"],["Deploying","chute"],["Damaged","chute_bad"]]:
		t.chute_state=row[0]
		once(row[1],"Chute "+row[0])
	f.rocket.gear_down=true
	once("legs","Legs down")
	for row in [[2.,false,"soft"],[14.,false,"hard"],[4.,true,"float"]]:
		fresh()
		place(30.)
		t.velocity=-t.up*row[0]
		step(6.)
		heard.clear()
		t.velocity=Vector3.ZERO
		t.on_ground=not row[1]
		t.afloat=row[1]
		once(row[2],"Touchdown at %.0f m/s"%row[0])
		check(times("soft")+times("hard")+times("float")==0,"One verdict only")
	fresh()
	t.on_ground=true
	step(.2)
	t.on_ground=false
	step(.5)
	heard.clear()
	t.on_ground=true
	step(3.)
	check(times("soft")+times("hard")==0,"A bounce is not a second landing")
	fresh()
	t.broken=true
	t.velocity=-t.up*90.
	step(.1)
	check(times("crash")==1,"Crash is said at once")
	step(20.)
	check(times("crash")==1 and heard.size()==1 and last_shown=="","Then silence: "+str(heard.map(func(h): return h[0])))

func kryos():
	fresh()
	place(60000.)
	f.portrait.stable=true
	step(30.)
	heard.clear()
	f.world.icy=true
	once("kryos_near","Arrival at Kryos")
	place(2000.)
	once("kryos_low","Low over Kryos")
	t.on_ground=true
	once("kryos_land","Landing on Kryos")
	t.on_ground=false
	place(60000.)
	step(5.)
	heard.clear()
	f.world.icy=false
	once("homebound","On the way home")

func crew():
	fresh()
	f.cabin=Cabin.new()
	f.net=Net.new()
	f.social=Social.new()
	step(1.)
	f.cabin.up=true
	once("stretch","Unstrapped")
	f.net.eva_crew={2:8}
	once("walkies","Friend outside")
	f.social.moves[2]=[1,3.]
	once("joke","A friend's very first laugh")
	f.social.moves[2]=[14,30.]
	once("dance","A friend dances")
	f.social.honks+=1
	once("honk","The horn")

func rules():
	# Cooldowns, with everything flickering on and off for ten minutes.
	fresh()
	var rng:=RandomNumberGenerator.new()
	rng.seed=11
	for i in 1200:
		t.spin=3. if rng.randf()<.3 else 0.
		t.load_g=3. if rng.randf()<.3 else 1.
		t.flux=50. if rng.randf()<.3 else 0.
		t.heat_load=.8 if rng.randf()<.2 else 0.
		f.warp.factor=4 if rng.randf()<.2 else 1
		f.portrait.separation=1.5 if rng.randf()<.1 else 0.
		f.rocket.gear_down=rng.randf()<.5
		if rng.randf()<.1: book.idle=0.
		place([1500.,3000.,30000.,80000.][rng.randi()%4])
		step(.5)
	var before:={}
	var said:={}
	var early:=[]
	var again:=[]
	var previous:=""
	for h in heard:
		if before.has(h[0]) and h[2]-before[h[0]]<Lines.BOOK[h[0]][1]-.001: early.append(h[0])
		if said.get(h[0],"")==h[1] or previous==h[1]: again.append(h[1])
		before[h[0]]=h[2]
		said[h[0]]=h[1]
		previous=h[1]
	check(heard.size()>60 and early.is_empty(),"Cooldowns hold over %d lines %s"%[heard.size(),str(early)])
	check(again.is_empty(),"No line twice in a row "+str(again))
	# Refills of the bag with the bubble empty in between.
	fresh()
	again.clear()
	for event in Lines.BOOK:
		var old:=""
		for i in 40:
			book.clock+=500.
			book.left=0.
			book.line=""
			book.tell(event)
			if book.line==old: again.append(event)
			old=book.line
	check(again.is_empty(),"No repeats across a refill "+str(again))
	fresh()
	var longest:=0.
	for event in Lines.BOOK:
		book.clock+=500.
		book.left=0.
		book.next=[]
		book.tell(event)
		var time:=0.
		while book.line and time<20.:
			book.watch(t,DT)
			time+=DT
		longest=maxf(longest,time)
	check(longest<7.,"The bubble empties, at most %.1f s"%longest)
	# A waiting important line is not pushed out by a small one.
	fresh()
	book.tell("crash")
	book.tell("orbit")
	book.tell("legs")
	check(book.next[0]=="orbit","The important line waits its turn")

func bubble():
	const LONG:="WWWWWWWWWWWWWWWW"
	root.get_node("Session").nick=LONG
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var scene=current_scene
	var hud=scene.flight_hud
	check(scene.crew.text=="" and not hud.bubble.visible,"No empty bubble on screen")
	hud.set_crew([{"peer":1,"name":LONG,"seat":"pilot"},{"peer":2,"name":LONG,"seat":"passenger"},{"peer":3,"name":LONG,"seat":"watching"}])
	scene.hud.set_panel(-1,true)
	await create_timer(.5).timeout
	hud.lines_book.idle=1e9
	var font:Font=scene.crew.get_theme_font("font")
	var widest:=""
	var width:=0.
	for event in Lines.BOOK:
		for line in Lines.BOOK[event][3]:
			var w:=font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,19).x
			if w>width:
				width=w
				widest=line
	hud.lines_book.line=widest
	hud.lines_book.left=60.
	hud.lines_book.weight=99
	for size in [Vector2i(1280,720),Vector2i(1920,1080)]:
		root.size=size
		await create_timer(.4).timeout
		var rect:Rect2=hud.bubble.get_global_rect()
		var hits:=[]
		var others:={"recovery":scene.hud.recovery,"caption":hud.crew_panel.main_caption,"ball":scene.hud.attitude,"rider":hud.crew_panel.faces[2].caption,"home":hud.home_prompt.get_parent(),"engines":scene.hud.engines,"flight":scene.hud.flight_data}
		for key in others:
			if others[key].is_visible_in_tree() and rect.intersects(others[key].get_global_rect()): hits.append(key)
		check(hud.bubble.visible and scene.crew.text.ends_with(widest) and root.get_visible_rect().encloses(rect) and hits.is_empty(),"Longest line fits %s: \"%s\" %s %s"%[size,widest,rect,hits])
	hud.lines_book.left=0.
	await create_timer(.3).timeout
	check(not hud.bubble.visible,"The bubble goes away")
