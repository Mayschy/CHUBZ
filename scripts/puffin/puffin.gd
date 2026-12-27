class_name Puffin
extends RigidBody3D
## H-3 Puffin: an arcade hovercraft for three Chubz and one crate. Whoever drives it simulates it
## on his own machine (scripts/puffin/puffins.gd), so the bars answer at once for guests too;
## everywhere else it is a frozen copy. Forward is -Z, the origin lies on the ground.
##
## Handling: the nose turns at once, the motion follows later. Space or a hard turn at speed lets
## it slide; sliding charges the two boosters (Shift). S brakes and then backs up.
## The cushion works the same on every world; in the air the gravity is the planet's own.

const MODEL := "res://assets/models/puffin.glb"
const MASS := 260.0
const LAYER := 4
const HOVER := .16                    # m under the skirt
const HUG := .85                      # m: below this the cushion still holds it down
const POINTS := [Vector3(-.48,0,-.95),Vector3(.48,0,-.95),Vector3(-.48,0,.95),Vector3(.48,0,.95)]
const TOP := {&"snow": 20.0, &"water": 14.5, &"sand": 8.0, &"grass": 4.2, &"ice": 22.0}
const BACK := 10.0                    # m/s in reverse
const PUSH := 15.0                    # m/s2
const BRAKE := 20.0
const BOOST := 1.45                   # of the top speed
const BOOST_PUSH := 20.0
const TURN := 2.1                     # rad/s
const GRIP := 2.2                     # 1/s: how fast the motion follows the nose
const SLIDE := 1.2                    # the same in a hard turn
const DRIFT := .38                    # and with Space held: hardly any, it is a cushion of air
const SPIN := 7.0                     # rad/s2 of the nose in a drift; with the rudder over
const CALM := 2.7                     # 1/s that hold it back; without the rudder twice as much
const COAST := .35                    # 1/s: speed above the top (boosters just out, a slope) fades slowly on snow
const KEPT := .94                     # of the speed that survives a second of sliding under power
const SIDEWAYS := .72                 # rad: past this angle the nose waits for the motion
const SLIP := 5.0                     # m/s sideways that count as a drift
const FILL := .42                     # booster charge per second of a full drift
const TRICKLE := .06
const BURN := .72
const START := .15                    # least charge that lights them
const SEATS := 3

var flight: Node3D
var id := 0
var crew := [0,0,0]                   # peers: driver, left, right
var tow := 0                          # peer on skis at the end of the rope (tow.gd)
var kind := ""                        # the crate in the cradle
var cond := 1.0
var docked := -1                      # uid of the bay it stands in, -1 outside
var rental := false

# what the driver wants
var gas := 0.0
var steer := 0.0
var wide := false                     # let it slide
var boost := false
# what it does (copies get these from the driver's machine)
var burning := false
var spent := false                     # ran dry: they light again only after Shift is let go
var charge := .5
var slip := 0.0
var air := 0.0                        # s since the cushion lost the ground
var flew := 0.0                       # s of the jump going on, kept until it is counted
var last_air := 0.0                   # s of the last jump
var surface := &"snow"
var speed := 0.0
var thud := 0.0                       # m/s of the last landing, taken by puffins.gd
var _yaw := 0.0
var _grip := GRIP
var _falling := 0.0
var _climb := 0.0                     # s on the way up a ramp or a bank
var _passes := {}                     # kickers whose heap the hull goes through just now
var still := 0.0

var mine := false                     # simulated here
var history: Array = []
var offset := INF
var model: Node3D
var nodes := {}
var fx: Node3D
var shape: CollisionShape3D
var _spin := 0.0
var _puff := 0.0


func _ready() -> void:
	name = "Puffin%d" % id
	mass = MASS
	gravity_scale = 0.0
	custom_integrator = true
	can_sleep = false
	continuous_cd = true
	collision_layer = LAYER
	collision_mask = 1 | LAYER | 16 | Cargo.CRATE_LAYER
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = .1
	for heap in get_tree().get_nodes_in_group("chubz_kicker"): add_collision_exception_with(heap)
	physics_material_override.bounce = .25
	shape = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.12,.42,2.2)
	shape.shape = box
	shape.position.y = .42
	add_child(shape)
	model = (load(MODEL) as PackedScene).instantiate() if ResourceLoader.exists(MODEL) else Node3D.new()
	add_child(model)
	for node in model.find_children("*","Node3D",true,false): nodes[String(node.name)] = node
	if ResourceLoader.exists("res://scripts/flight/puffin_fx.gd"):
		fx = load("res://scripts/flight/puffin_fx.gd").new()
		add_child(fx)
	freeze = true


func part(which: String) -> Node3D:
	return nodes.get(which)


## Pose of a named empty of the model in the vehicle's frame.
func spot(which: String) -> Transform3D:
	var node := part(which)
	if not node: return Transform3D(Basis(),Vector3(0,.5,0))
	var out := Transform3D()
	while node and node!=model:
		out = node.transform*out
		node = node.get_parent() as Node3D
	return out


func seat_of(peer: int) -> int:
	return crew.find(peer) if peer else -1


func riders() -> int:
	return SEATS-crew.count(0)


func empty() -> bool:
	return crew==[0,0,0]


## Starts or stops the simulation on this machine.
func drive(on: bool, velocity := Vector3.ZERO) -> void:
	if mine==on: return
	mine = on
	freeze = not on
	if on:
		linear_velocity = velocity
		angular_velocity = Vector3.ZERO
		_grip = GRIP
		still = 0.0
	history.clear()
	offset = INF


func ground_kind(p: Vector3) -> StringName:
	var world = flight.world
	if world.icy: return &"ice" if KryosRegions.slippery(world.up(p)) else &"snow"
	var q: PackedFloat64Array = world.planet(p)
	var t := Terrain.main()
	if t.elevation(q[0],q[1],q[2])<Terrain.SEA: return &"water"
	var w := t.biome_weights(q[0],q[1],q[2])
	return &"snow" if w.x>.35 else &"sand" if w.y>.5 else &"grass"


## Height of the skirt at `p` above whatever is under it: ground, lake, pad or deck.
func _below(space: PhysicsDirectSpaceState3D, p: Vector3, up: Vector3) -> float:
	var h: float = flight.ground.clearance(p)
	var ray := PhysicsRayQueryParameters3D.create(p+up*.55,p-up*1.2,1 | 16,[get_rid()])
	var hit := space.intersect_ray(ray)
	if hit: h = minf(h,(p-hit.position).dot(up))
	return h


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not mine or not flight: return
	var dt := state.step
	var at := state.transform
	var up: Vector3 = flight.world.up(at.origin)
	var space := state.get_space_state()
	_kickers(at.origin,state.linear_velocity)
	var feet := []
	var low := INF
	var mean := 0.0
	for p in POINTS:
		var q: Vector3 = at*p
		var h := _below(space,q,up)
		feet.append(q-up*h)
		low = minf(low,h)
		mean += h*.25
	var n: Vector3 = (feet[1]-feet[2]).cross(feet[0]-feet[3]).normalized()
	if n.dot(up)<0: n = -n
	# Nothing to hover on. The heights tell, the four feelers can all stand on one ledge.
	var cliff: bool = n.dot(up)<.45 or flight.world.icy and flight.ground.away(at.origin).length()>1.7
	if n.dot(up)<.5: n = up
	var v := state.linear_velocity
	surface = ground_kind(at.origin)
	var on: bool = low<HUG and mean<HUG*1.3 and not cliff
	var rise := v.dot(n)
	# Leaving a crest fast enough is a jump: the cushion lets go.
	if on and low>HOVER*1.8 and rise>3.0: on = false
	var g: float = 11.0 if not flight.world.icy else 2.1
	if on:
		if air>.18:
			thud = maxf(thud,_falling)
			last_air = air
		air = 0.0
		_falling = 0.0
		var pace := v.length()
		v = _slide(v,n,dt)
		# A ramp turns the motion upwards, it takes nothing of it. Long hills do.
		_climb = _climb+dt if v.dot(up)>.08*pace else maxf(0.0,_climb-dt*4.0)
		if _climb>0.0 and _climb<1.6 and gas>0.0 and v.length()<pace: v = v.normalized()*pace
		var lift := (HOVER-low)*(90.0 if low<HOVER else 34.0)-v.dot(n)*(13.0 if low<HOVER else 7.0)
		v += n*clampf(lift,-26.0,120.0)*dt
	else:
		air += dt
		v += -up*g*dt
		_falling = maxf(0.0,-v.dot(up))
		var f := -at.basis.z
		_boost(dt)
		if burning and v.dot(f)<TOP[&"snow"]*BOOST: v += f*BOOST_PUSH*.55*dt
		slip = 0.0
		if not burning: charge = minf(1.0,charge+TRICKLE*dt)
		_yaw = lerpf(_yaw,-steer*TURN*(1.6 if wide else .7),1.0-exp(-2.5*dt))
	if on and low<.05: at.origin += n*(.05-low)*.6
	var fall: Vector3 = flight.ground.away(at.origin) if cliff or low< -2.0 else Vector3.ZERO
	if low< -.1 and fall.length()>1.2:
		# Into a cliff: sideways out of it, by as much as its slope says, and on down.
		var wall := fall.normalized()
		at.origin += wall*minf(-low/fall.length()+.05,2.0)
		v -= wall*minf(0.0,v.dot(wall))*1.35
	elif low< -1.0: at.origin += up*(-low+HOVER)     # through a seam of the ground
	# The body follows the ground, in the air it slowly levels itself.
	var goal := n if on else up
	var axis := at.basis.y.cross(goal)
	state.angular_velocity = axis*(11.0 if on else 1.6)+goal*_yaw
	state.linear_velocity = v.limit_length(90.0)
	state.transform = at
	speed = v.dot(-at.basis.z)
	still = still+dt if v.length()<.08 and empty() and on else 0.0


## Up a kicker the cushion alone carries it: at 30 m/s the hull would touch the heap inside.
## From behind and from the side the heap is as solid as it looks.
func _kickers(p: Vector3, v: Vector3) -> void:
	for body: Node3D in get_tree().get_nodes_in_group("chubz_kicker"):
		var free := false
		if p.distance_squared_to(body.global_position)<400.0:
			var q := body.to_local(p)
			free = -v.dot(body.global_basis.z.normalized())>v.length()*.45 and absf(q.x)<PuffinField.WIDTH*.5+.6 and q.z>-PuffinField.LENGTH*.5-1.5
		if free==_passes.has(body): continue
		if free: _passes[body] = true
		else: _passes.erase(body)
		for heap in body.find_children("*","StaticBody3D",true,false):
			if free: add_collision_exception_with(heap)
			else: remove_collision_exception_with(heap)


func _boost(dt: float) -> void:
	if not boost: spent = false
	burning = boost and not spent and charge>(0.0 if burning else START)
	if not burning: return
	charge = maxf(0.0,charge-BURN*dt)
	if charge<=0.0:
		burning = false
		spent = true


func _slide(v: Vector3, n: Vector3, dt: float) -> Vector3:
	var b := global_basis
	var f := (-b.z).slide(n).normalized()
	var r := f.cross(n)
	var along := v.dot(f)
	var aside := v.dot(r)
	var rest := v-f*along-r*aside
	_boost(dt)
	var top: float = TOP[surface]*(BOOST if burning else 1.0)
	if crew[0]==0 or gas==0.0 and not burning:
		along -= along*(.04 if wide else .38 if absf(along)>2.5 else 2.6)*dt
	elif gas>0.0 or burning:
		var push := BOOST_PUSH if burning else PUSH*gas
		if along<0.0: push += BRAKE
		if along<top: along = minf(top,along+push*clampf(1.35-along/top,.12,1.0)*dt)
	elif along>.6: along = maxf(0.0,along-BRAKE*dt)
	else: along = maxf(-minf(BACK,top),along-PUSH*.7*dt)
	if absf(along)>top: along = lerpf(along,signf(along)*top,1.0-exp(-(COAST if surface in [&"snow",&"ice"] else 2.6)*dt))
	# Sideways: grip comes back slowly after a slide, that is the fun of it.
	var loose := wide or absf(steer)>.8 and along>TOP[&"snow"]*.62
	_grip = move_toward(_grip,DRIFT if wide else SLIDE if loose else GRIP,(14.0 if wide else 6.0 if loose else 2.6)*dt)
	var whole := Vector2(along,aside).length()
	aside *= exp(-_grip*(.3 if surface==&"ice" else 1.0)*dt)
	if along>0.0 and (gas>0.0 or burning): along = maxf(along,sqrt(maxf(0.0,whole*whole-aside*aside))*pow(KEPT,dt))
	if wide:
		# The fan pushes where the nose points, but a drift gives no speed for nothing.
		var now := Vector2(along,aside)
		now = now.limit_length(maxf(whole,top)*pow(KEPT-.10,dt))
		along = now.x
		aside = now.y
	slip = absf(aside)
	if not burning: charge = clampf(charge+(TRICKLE+(FILL*clampf(slip/16.0,0.0,1.0) if slip>SLIP else 0.0))*dt,0.0,1.0)
	var quick := clampf(absf(along)/TOP[&"snow"],0.0,1.0)
	var way := -1.0 if along<-1.0 else 1.0
	var want := -steer*way*TURN*lerpf(1.0,.78,quick)*(1.4 if loose else 1.0)
	# The slide is held at a nice angle: turning further in waits, turning out is free.
	var angle := atan2(aside,absf(along)+.01)
	if whole>6.0 and along>-1.0 and want*angle>0.0:
		want *= clampf((SIDEWAYS-absf(angle))/.3,0.0,1.0)
	if wide:
		_yaw += -steer*SPIN*dt
		_yaw *= exp(-(CALM if steer!=0.0 else CALM*2.0)*dt)
	else: _yaw = lerpf(_yaw,want,1.0-exp(-4.8*dt))
	# Downhill it creeps only when somebody lets it; a parked one stays.
	var slope := (-n).slide(flight.world.up(global_position))
	var pull: float = (Vector3.ZERO-flight.world.up(global_position)).slide(n).length()
	if empty() and absf(along)<2.5: aside *= exp(-6.0*dt)      # nobody aboard: it waits where it was left
	elif pull>.12 and (gas!=0.0 or pull>.3 or absf(along)>2.5):
		var down: Vector3 = (-flight.world.up(global_position)).slide(n)
		along += down.dot(f)*5.0*dt
		aside += down.dot(r)*5.0*dt
	return f*along+r*aside+rest


# ---------------------------------------------------------------- the copy on other machines


## What the driver's machine tells: [stamp, planet, quaternion, speed, slip, flags, charge, air]
func pack(stamp: float) -> Array:
	return [stamp,flight.world.planet(global_position),global_basis.get_rotation_quaternion(),speed,slip,
		int(burning) | int(air>.12)<<1 | int(gas>0.0)<<2 | int(gas<0.0)<<3 | (roundi(steer*7.0)+8)<<4,charge]


const Snapshots := preload("res://scripts/net/snapshots.gd")
const PuffinField := preload("res://scripts/puffin/puffin_field.gd")
const DELAY := .1


func hear(sample: Array) -> void:
	var t: float = Snapshots.now()
	offset = minf(offset,t-sample[0]) if offset!=INF else t-sample[0]
	Snapshots.push(history,sample,24)


func follow(dt: float) -> void:
	if mine or docked>=0 or history.is_empty(): return
	offset += dt*.01
	var pair := Snapshots.around(history,Snapshots.now()-offset-DELAY)
	var a: Array = pair[0]
	var b: Array = pair[1]
	var w: float = pair[2]
	global_transform = Transform3D(Basis((a[2] as Quaternion).slerp(b[2],w)),flight.world.local(Snapshots.mix(a[1],b[1],w)))
	speed = lerpf(a[3],b[3],w)
	slip = lerpf(a[4],b[4],w)
	burning = bool(b[5] & 1)
	air = air+dt if b[5] & 2 else 0.0
	gas = float(bool(b[5] & 4))-float(bool(b[5] & 8))
	steer = ((b[5]>>4 & 15)-8)/7.0
	charge = b[6]


## Velocity as shown, for whoever takes over the bars.
func shown_velocity() -> Vector3:
	if history.size()<2: return Vector3.ZERO
	var a: Array = history[-2]
	var b: Array = history[-1]
	var dt: float = b[0]-a[0]
	if dt<=0.0 or dt>.5: return Vector3.ZERO
	return Vector3(b[1][0]-a[1][0],b[1][1]-a[1][1],b[1][2]-a[1][2])/dt


# ---------------------------------------------------------------- look


func _process(dt: float) -> void:
	var on: bool = crew[0]!=0 and docked<0
	_puff = move_toward(_puff,1.0 if on else 0.0,dt*1.7)
	_spin = lerpf(_spin,(9.0+26.0*absf(gas)+(16.0 if burning else 0.0))*float(on),1.0-exp(-2.2*dt))
	if part("Fan"): part("Fan").rotate_object_local(Vector3.BACK,_spin*dt)
	if part("Skirt"): part("Skirt").scale.y = lerpf(.62,1.0,smoothstep(0.0,1.0,_puff))+.02*sin(Time.get_ticks_msec()*.031)*_puff
	for tag in ["RudderL","RudderR"]:
		if part(tag): part(tag).rotation.y = lerpf(part(tag).rotation.y,-steer*.6,1.0-exp(-10.0*dt))
	if part("Bars"): part("Bars").rotation.y = lerpf(part("Bars").rotation.y,-steer*.45,1.0-exp(-10.0*dt))
	# It leans into the turn and squats under power.
	# Sideways the leading edge of the skirt rides up.
	var aside := (linear_velocity if mine else shown_velocity()).dot(global_basis.x)
	var tilt := Vector3(-.035*gas-.05*float(burning),0,clampf(steer*absf(speed)*.006,-.13,.13)+clampf(aside*.011,-.24,.24))
	model.rotation = model.rotation.lerp(tilt*_puff,1.0-exp(-6.0*dt))
	model.position.y = lerpf(-HOVER,.0,_puff)+.012*sin(Time.get_ticks_msec()*.006)*_puff
	if fx and docked<0: fx.drive(speed,_spin/35.0,burning,surface if air<.12 else &"air",slip)
