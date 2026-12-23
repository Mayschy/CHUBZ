extends SceneTree
## R-4: turning authority and pushes come from where the blocks sit, cost nitrogen,
## and leave a rocket without blocks exactly as it was.
const Gear := preload("res://tools/gear_design.gd")
const AXES := [Vector3.RIGHT,Vector3.UP,Vector3.BACK]
var failures := 0
var w: Node
var Rcs: GDScript        # these need the autoloads, so no preloads
var Packet: GDScript
var f

func _initialize():
	run.call_deferred()

func check(ok: bool, what: String):
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)

func ticks(n: int):
	for i in n: await physics_frame

func key(code: Key, down: bool):
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)

func solve(rcs, steer: Vector3, push := Vector3.ZERO, spin := Vector3.ZERO, density := 0., hold := false):
	rcs.step(steer,push,spin,f.rocket.center_of_mass,6000.,density,hold,1./60)

## The rocket at rest 150 km up, engines off.
func space(thrusters: bool, engine := "quad"):
	Gear.lander(w,engine,true,thrusters)
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	await ticks(4)
	f = current_scene
	f._ignite()
	f.throttle_command = 0
	var b = f.rocket
	b.throttle = 0
	b.position.y = 150000.
	b.linear_velocity = Vector3.ZERO
	b.angular_velocity = Vector3.ZERO
	b.incoming = Vector3.ZERO
	await ticks(3)

## Turn rate after `n` ticks of holding W, and again `n` ticks after letting go.
func turn(n: int) -> Array:
	var b = f.rocket
	key(KEY_W,true)
	await ticks(n)
	var fast: float = (b.basis.inverse()*b.angular_velocity).x
	key(KEY_W,false)
	await ticks(n)
	return [fast,(b.basis.inverse()*b.angular_velocity).x]

func run():
	w = root.get_node("Workshop")
	Rcs = load("res://scripts/flight/rcs.gd")
	Packet = load("res://scripts/net/flight_packet.gd")
	await space(true)
	var b = f.rocket
	var rcs = b.rcs
	check(w.valid() and rcs.rows.size()==4 and rcs.kicks.size()==16,"Four blocks, sixteen nozzles")
	check(rcs.supply()==1.,"Full nitrogen at launch")
	# Mouths point away from the push and off the hull.
	check(range(16).all(func(n): return rcs.mouth(n).basis.y.dot(rcs.kicks[n])<-.97 and is_equal_approx(rcs.mouth(n).basis.determinant(),1.)),"Every puff leaves against its push")
	# Six turns.
	for axis in 3:
		for s in [1,-1]:
			solve(rcs,AXES[axis]*s)
			var t: Vector3 = rcs.torque
			var real := Vector3.ZERO
			for n in 16:
				if rcs._level[n]>0: real += (rcs.spots[n>>2]-b.center_of_mass).cross(rcs.kicks[n])*Rcs.THRUST
			check(t[axis]*s>4000. and is_equal_approx(t.length(),absf(t[axis])) and rcs.force==Vector3.ZERO,"%s%s: %.1f kNm" % ["+" if s>0 else "-","XYZ"[axis],t[axis]/1000])
			check((real-t).length()<t.length()*.02,"  and it equals lever x thrust of the firing nozzles")
	# Six pushes.
	var rates := []
	for axis in 3:
		for s in [1,-1]:
			solve(rcs,Vector3.ZERO,AXES[axis]*s)
			var a: Vector3 = rcs.force/6000.
			rates.append(a.length())
			check(a[axis]*s>.39 and a[axis]*s<.81 and is_equal_approx(a.length(),absf(a[axis])) and rcs.torque==Vector3.ZERO,"Push %s%s: %.2f m/s2 for a 6 t stage" % ["+" if s>0 else "-","XYZ"[axis],a[axis]])
	solve(rcs,Vector3.RIGHT)
	var vacuum: float = rcs.torque.x
	solve(rcs,Vector3.RIGHT,Vector3.ZERO,Vector3.ZERO,1.225)
	check(is_equal_approx(rcs.torque.x/vacuum,Rcs.THICK_AIR),"Weak in thick air (%.0f%%)" % (100*rcs.torque.x/vacuum))
	# Stabilizer: against the spin, silent at rest, silent for the autopilot.
	solve(rcs,Vector3.ZERO,Vector3.ZERO,Vector3(.5,0,0),0.,true)
	check(rcs.torque.x<0 and rcs.torque.y==0,"Stabilizer brakes a spin")
	solve(rcs,Vector3.ZERO,Vector3.ZERO,Vector3(.01,0,0),0.,true)
	check(rcs.torque==Vector3.ZERO,"Silent when almost still")
	rcs.auto = true
	solve(rcs,Vector3.RIGHT,Vector3.RIGHT)
	check(rcs.torque==Vector3.ZERO and rcs.force==Vector3.ZERO,"Silent under the autopilot")
	rcs.auto = false
	# Supply.
	rcs.refill(100.)
	var burned := 0
	while rcs.ready() and burned<10000:
		solve(rcs,Vector3.UP)
		burned += 1
	check(absf(burned/60.-60.)<.1,"One minute of firing (%.1f s)" % (burned/60.))
	solve(rcs,Vector3.ONE,Vector3.ONE)
	check(rcs.torque==Vector3.ZERO and rcs.force==Vector3.ZERO and rcs.supply()==0.,"Empty blocks do nothing")
	rcs.refill(30.)
	check(is_equal_approx(rcs.supply(),.5),"Pump refills them")
	b.rcs.rows[0].nitrogen = 0.
	solve(rcs,Vector3.UP)
	check(rcs._level.slice(0,4)==PackedFloat32Array([0,0,0,0]) and rcs.torque.y>0,"An empty block stays silent, the others go on")
	rcs.refill(100.)
	# Snapshot.
	rcs.rows[2].nitrogen = 15.
	solve(rcs,Vector3.RIGHT)
	b.set_meta("net_id",1)
	var packet: Array = Packet.encode(f,1.,[b,b])
	var got: Dictionary = Packet.samples(packet[0],packet[1],packet[2])[1][4]
	var twin = Rcs.new()
	twin.configure(w.flight_stack())
	twin.unpack(got.rcs)
	check(range(16).all(func(n): return absf(twin.glow[n]-rcs.glow[n])<.07 and (twin.glow[n]>0)==(rcs.glow[n]>0)),"Guests see the same nozzles")
	check(absf(twin.rows[2].nitrogen-15.)<.2 and absf(twin.supply()-rcs.supply())<.01 and got.powers.size()==1,"And the same nitrogen")
	# Real flight in vacuum, with keys.
	rcs.refill(100.)
	var with: Array = await turn(60)
	key(KEY_ALT,true)
	await ticks(60)
	b.linear_velocity = Vector3.ZERO
	b.angular_velocity = Vector3.ZERO
	key(KEY_D,true)
	var before: Vector3 = b.linear_velocity
	await ticks(60)
	var side: Vector3 = b.basis.inverse()*(b.linear_velocity-before)
	check(side.x>.3 and side.x<.9 and absf(b.angular_velocity.length())<.02,"Alt + D slides right (%.2f m/s in a second at %.1f t), no turning" % [side.x,b.mass/1000])
	check(b.steering==Vector3.ZERO,"No steering while sliding")
	key(KEY_D,false)
	key(KEY_ALT,false)
	await ticks(3)
	check(b.push==Vector3.ZERO,"Keys up, push off")
	check(f.flight_hud.rcs_gauge!=null,"Nitrogen bar on the HUD")
	# A rocket without blocks.
	await space(false)
	b = f.rocket
	check(not b.rcs.fitted() and b.rcs.supply()==-1. and f.flight_hud.rcs_gauge==null,"No blocks: no bar")
	var without: Array = await turn(60)
	print("  turn rate after 1 s: %.3f with, %.3f without; 1 s after release %.3f and %.3f" % [with[0],without[0],with[1],without[1]])
	check(with[0]>without[0]*1.5,"Blocks turn the big rocket %.1f times quicker" % (with[0]/without[0]))
	check(with[1]/with[0]<without[1]/without[0]*.75,"And stop it sooner")
	key(KEY_ALT,true)
	key(KEY_W,true)
	await ticks(3)
	check(b.steering.x==1. and b.push==Vector3.ZERO,"No blocks: Alt changes nothing")
	key(KEY_W,false)
	key(KEY_ALT,false)
	# Exactly the old law: torque = steering*mass*2.5 - spin*mass*1.8.
	b.stabilization = true
	b.angular_velocity = Vector3.ZERO
	await ticks(2)
	b.angular_velocity = Vector3(.2,0,0)
	var inertia: Basis = b.get_inverse_inertia_tensor()
	var expect: Vector3 = b.angular_velocity-inertia*(b.angular_velocity*b.mass*1.8)/60.
	await physics_frame
	await physics_frame
	print("  damping ",b.angular_velocity," expected about ",expect)
	check(b.angular_velocity.distance_to(expect)<.004,"No blocks: the old damping")
	print("Failures: ",failures)
	quit(int(failures>0))
