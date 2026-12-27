extends Node3D
## Skis on the planet and the tow rope behind a Puffin. A child of puffins.gd.
##
## A Chubz on skis glides on his own machine: `ride` replaces his walk (hall_player.gd). He feels
## the ground as a Puffin does, by its height and by rays, because no collision mesh keeps up
## with 50 m/s. The rope pulls only him, the Puffin never notices, so nothing swings back and
## forth over the network. The host decides who holds which rope (Puffin.tow).
##
## Everybody sees Puffins a little late, and a skier who watched a late Puffin later still. So he
## tells where he is as seen from his Puffin, and is shown behind it at that distance.

const Skis := preload("res://scripts/social/skis.gd")
const Rope := preload("res://scripts/flight/eva_rope.gd")
const Kit := preload("res://scripts/social/kit.gd")
const World := preload("res://scripts/flight/world.gd")
const ID := 7                         # of the skis in the kit
const LENGTH := 6.5                   # m of rope
const LOST := 15.0                    # m: it slipped out of the hands
const HOOK := Vector3(0,.46,1.12)     # on the Puffin
const HANDS := .40                    # m above the snow
const PULL := 38.0                    # m/s2 for every metre it is stretched
const HOLD := 9.0                     # and for every m/s the Puffin runs away
const MOST := 160.0
const SWING := 17.0                   # m/s2 to the side on the rope
const TURN := 1.9                     # rad/s without it
const JUMP := 4.4
const HARD := 11.0                    # m/s into a wall: he tumbles
const FALL := 19.0                    # m/s into the ground
const TUMBLE := 1.3                   # s
const TOP := 75.0
const STICKY := 26.0                  # m/s2 that keep the skis on a crest
const MASK := 1 | 2 | 4 | 16 | 32
# Per surface: share of the speed lost in a second, m/s2 lost anyway, top speed of pushing off.
const DRAG := {&"ice": [.012,.12,9.0], &"snow": [.05,.35,9.0], &"water": [.30,1.0,0.0], &"sand": [.7,3.0,4.0], &"grass": [.45,2.2,4.5]}

var puffins
var flight: Node3D
var towing := -1                      # id of the Puffin that pulls this Chubz
var on := true
var air := 0.0
var steer := 0.0
var surface := &"snow"
var heard := {}                       # peer -> [offset from the Puffin, on the ground]
var shown := {}                       # peer -> the same offset, smoothed
var lines := {}                       # Puffin id -> {rope, bar, paint, clock}
var asked := 0.0
var sent := 0.0
var look_again := 0.0
var hint := 0.0
var tilts := {}                       # body -> normal it stands on, smoothed
var chasing := false


func _ready() -> void:
	name = "Tow"
	process_priority = 6                  # after the avatars have been placed
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF


func worn(p) -> bool:
	return p!=null and is_instance_valid(p) and p.equipped==ID


## The list of the host says which rope this Chubz holds.
func take(id: int) -> void:
	if id==towing: return
	towing = id
	hint = 8.0
	var p = puffins.player()
	if id>=0 and p:
		var v: Puffin = puffins.list[id]
		puffins.heading = (v.global_position-p.global_position).slide(flight.world.up(p.global_position)).normalized()
		puffins.orbit = Vector2.ZERO
		puffins.camera.global_transform = p.camera.global_transform
		_face(p,puffins.heading)


func _physics_process(dt: float) -> void:
	var p = puffins.player()
	if p: p.glide = self
	asked -= dt
	if towing>=0 and asked<=0.0 and (not worn(p) or flight.cargo.carried_by(puffins.me)): _drop()
	sent += dt
	if towing>=0 and p and sent>.05 and puffins.list.has(towing):
		sent = 0.0
		var line := [p.global_position-puffins.list[towing].global_position,on]
		if not Session.online(): return
		if puffins.host(): Session.to_peers(puffins,puffins.ready_peers,"puffin_line",[puffins.me,line],40)
		else: Session.to_host(puffins,"puffin_hold",[line],40,false)


func _drop() -> void:
	asked = .4
	puffins.request("untow")


# ---------------------------------------------------------------- gliding


## Ground, lake, pad or ramp under `p`.
func _below(p: Vector3, up: Vector3, skip: Array) -> float:
	var h: float = flight.ground.clearance(p)
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p+up*.6,p-up*1.2,MASK,skip))
	return minf(h,(p-hit.position).dot(up)) if hit else h


func _kind(at: Vector3) -> StringName:
	if flight.world.icy: return &"ice" if KryosRegions.slippery(flight.world.up(at)) else &"snow"
	var q: PackedFloat64Array = flight.world.planet(at)
	var t := Terrain.main()
	if t.elevation(q[0],q[1],q[2])<Terrain.SEA: return &"water"
	var w := t.biome_weights(q[0],q[1],q[2])
	return &"snow" if w.x>.35 else &"sand" if w.y>.5 else &"grass"


## One tick of `p` on skis. False: he walks, swims or climbs as always.
func ride(p: CharacterBody3D, dt: float) -> bool:
	var world = flight.world
	var at := p.global_position
	var up: Vector3 = world.up(at)
	var v := p.velocity
	var d: Vector2 = p.direction()
	look_again -= dt
	if look_again<=0.0:
		look_again = .15
		surface = _kind(at)
	var pull := _pull(at,v,up)
	if p.climbing or towing<0 and v.length()<4.0 and d.y!=0.0 and p.reachable_ladder(): return false
	# Water carries whoever is fast enough.
	if surface==&"water" and flight.ground.clearance(at)<.15 and v.slide(up).length()<(6.0 if p.swimming else 4.0):
		p.velocity += pull*dt
		return false
	p.swimming = false
	if p.jetpack: p.jetpack.burning = false
	var skip := [p.get_rid()]
	var level: Basis = p.level_basis()
	var face: Vector3 = (-p.global_basis.z).slide(up).normalized()
	var side := face.cross(up)
	var h := _below(at,up,skip)
	var marks := []
	for q in [face*.45,face*-.45,side*.3,side*-.3]: marks.append(at+q-up*_below(at+q,up,skip))
	var n: Vector3 = (marks[0]-marks[1]).cross(marks[2]-marks[3]).normalized()
	if n.dot(up)<0.0: n = -n
	var cliff: bool = n.dot(up)<.45 or world.icy and flight.ground.away(at).length()>1.7
	if n.dot(up)<.5: n = up
	if p.shove!=Vector3.ZERO:
		v += level*p.shove
		p.shove = Vector3.ZERO
	if p.toss>0.0:
		v += up*p.toss
		p.toss = 0.0
		on = false
		h = maxf(h,.07)
	var rise := v.dot(n)
	var free: bool = p.tumble<=0.0
	var was := on
	on = not cliff and (h<.06 or was and h<.4 and not (h>.08 and rise>2.5))
	var g := 11.0 if not world.icy else 2.1
	if on:
		if not was and rise< -FALL: _crash(p)
		air = 0.0
		if h<0.0: at -= up*h
		v += n*maxf((0.0 if h<=.02 else -h*14.0)-rise,-STICKY*dt)
		v += (-up).slide(n)*g*dt
		v = _glide(p,v,n,up,d if free else Vector2.ZERO,dt)
		if free and p.active and (Input.is_physical_key_pressed(KEY_SPACE) or p.forced_jump):
			v += up*JUMP
			on = false
			at += up*.09
	else:
		air += dt
		v -= up*g*dt
		if free: v += side*d.x*5.0*dt
		if towing<0 and free: p.rotation.y -= d.x*TURN*dt
	v = (v+pull*dt).limit_length(TOP)
	steer = lerpf(steer,d.x,1.0-exp(-6.0*dt))
	var before := p.global_position
	at = _walls(p,at,v,up,dt,skip)
	v = _speed_left
	var sunk: float = flight.ground.clearance(at)
	var fall: Vector3 = flight.ground.away(at) if sunk< -.4 else Vector3.ZERO
	if fall.length()>1.2:                      # a cliff, see puffin.gd
		var wall := fall.normalized()
		at += wall*minf(-sunk/fall.length()+.05,2.0)
		var into := -v.dot(wall)
		v += wall*maxf(0.0,into)*1.3
		if into>HARD: _crash(p)
	elif sunk<0.0: at -= up*sunk
	p.global_position = at
	p.velocity = v
	p.last_step = at-before
	if towing>=0 and puffins.list.has(towing) and not puffins.eyes: _face(p,_ahead(p,v,up))
	_frame(p)
	return true


## Direction of the skis on the rope: along it, and a little where they already go.
func _ahead(p: Node3D, v: Vector3, up: Vector3) -> Vector3:
	var rope: Vector3 = (puffins.list[towing].global_position-p.global_position).slide(up)
	var f := rope.limit_length(1.0)
	if v.length()>3.0: f += v.slide(up).normalized()*.7
	return f.normalized() if f.length()>.1 else -p.global_basis.z


func _glide(p: Node3D, v: Vector3, n: Vector3, up: Vector3, d: Vector2, dt: float) -> Vector3:
	var row: Array = DRAG[surface]
	var held: bool = towing>=0 and puffins.list.has(towing)
	var f: Vector3 = (_ahead(p,v,up) if held else -p.global_basis.z).slide(n).normalized()
	var r := f.cross(n)
	var along := v.dot(f)
	var aside := v.dot(r)
	var rest := v-f*along-r*aside
	var slow: float = row[1]*dt
	if held:
		aside = aside*exp(-.9*dt)+d.x*SWING*dt*clampf(v.length()/8.0,0.0,1.0)
	else:
		p.rotation.y -= d.x*TURN*dt
		# The edges turn the speed into the new direction and cost a little of it.
		var kept := aside*exp(-(.8 if surface==&"ice" else 3.0)*dt)
		if absf(along)>1.0: along = signf(along)*sqrt(along*along+(aside*aside-kept*kept)*.8)
		aside = kept
		if d.y<0.0 and along<row[2]: along = minf(row[2],along+8.0*dt)
		elif d.y>0.0: along = move_toward(along,-1.5,(11.0 if along>0.0 else 4.0)*dt)
		elif absf(along)<1.2 and (-up).slide(n).length()<.2: slow += 4.0*dt      # they do not creep away
	if p.tumble>0.0: slow += 9.0*dt
	along *= exp(-row[0]*dt)
	aside = move_toward(aside,0.0,slow*.5)
	along = move_toward(along,0.0,slow)
	return f*along+r*aside+rest


## m/s2 of the rope.
func _pull(at: Vector3, v: Vector3, up: Vector3) -> Vector3:
	var sled: Puffin = puffins.list.get(towing)
	if not sled: return Vector3.ZERO
	var way := sled.global_transform*HOOK-at-up*HANDS
	var far := way.length()
	if far>LOST:
		if asked<=0.0:
			puffins.notice = "The rope slipped away"
			puffins.notice_time = 1.6
			_drop()
		return Vector3.ZERO
	if far<=LENGTH: return Vector3.ZERO
	way /= far
	var speed := sled.linear_velocity if sled.mine else sled.shown_velocity()
	return way*clampf((far-LENGTH)*PULL+maxf(0.0,(speed-v).dot(way))*HOLD,0.0,MOST)


var _speed_left := Vector3.ZERO


## Three feelers at the belt, along the motion.
func _walls(p: Node3D, at: Vector3, v: Vector3, up: Vector3, dt: float, skip: Array) -> Vector3:
	_speed_left = v
	var way := v*dt
	if v.length()<.05: return at+way
	var dir := v.normalized()
	var side := dir.cross(up).normalized()*.17
	for k in [0,-1,1]:
		var from: Vector3 = at+up*.36+side*k
		var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from,from+way+dir*.22,MASK,skip))
		if not hit or hit.normal.dot(up)>.6 or hit.normal.dot(v)>=0.0: continue
		if hit.collider.is_in_group("chubz_kicker") and v.dot(up)>-8.0 and hit.normal.dot(up)>.2: continue
		var into: float = -hit.normal.dot(v)
		_speed_left = v+hit.normal*into*1.25
		if into>HARD and hit.collider!=puffins.list.get(towing): _crash(p,up)
		return at+way.limit_length(maxf(0.0,(hit.position-from).length()-.22))
	return at+way


func _crash(p: Node3D, up := Vector3.ZERO) -> void:
	if p.tumble>0.0: return
	p.tumble = TUMBLE
	if up!=Vector3.ZERO:
		_speed_left = _speed_left*.45+up*3.6
		on = false
	puffins.notice = "Wipeout"
	puffins.notice_time = 1.4
	if towing>=0: _drop()


func _face(p: CharacterBody3D, dir: Vector3) -> void:
	var way: Vector3 = p.level_basis().transposed()*dir
	p.rotation.y = atan2(-way.x,-way.z)


## Far from where he left the rocket "level" has to be found anew.
func _frame(p: CharacterBody3D) -> void:
	var b = flight.boarding
	if not b.remote:
		if p.global_position.distance_to(flight.rocket.global_position)>300.0: b._left_behind()
		return
	if not is_instance_valid(b.frame) or p.position.length()<300.0: return
	var at := p.global_position
	var face := -p.global_basis.z
	b.frame.global_transform = Transform3D(World.tangent(flight.world.planet(at)),at)
	p.position = Vector3.ZERO
	_face(p,face)
	p.reset_physics_interpolation()


# ---------------------------------------------------------------- look


func _process(dt: float) -> void:
	var p = puffins.player()
	for v: Puffin in puffins.list.values():
		if v.tow: _line(v,dt)
		elif lines.has(v.id): _away(v.id)
	for id in lines.keys():
		if not puffins.list.has(id): _away(id)
	var here := {}
	for pair in flight.cargo.everyone():
		var body: Node3D = pair[1]
		if worn(body):
			here[body] = true
			_lean(body,pair[0],dt)
	for body in tilts.keys():
		if not here.has(body): tilts.erase(body)
	var want: bool = p!=null and puffins.riding<0 and (towing>=0 or p.tumble>0.0 and chasing) and not puffins.eyes
	if want!=chasing and p and puffins.riding<0:
		if want: puffins.camera.make_current()
		else: p.camera.make_current()
	chasing = want
	if want:
		var up: Vector3 = flight.world.up(p.global_position)
		var nose: Vector3 = -p.global_basis.z.normalized()
		puffins.chase(p.get_global_transform_interpolated().origin,nose,p.velocity,p.velocity.length(),false,3.5,dt)
	hint = maxf(0.0,hint-dt)


func _lean(body: Node3D, peer: int, dt: float) -> void:
	var at := body.global_position
	var up: Vector3 = flight.world.up(at)
	var n := up
	var gap: float = flight.ground.clearance(at)
	if gap<.3:
		var f := (-body.global_basis.z).slide(up).normalized()*.5
		var r := f.cross(up)
		var a: float = flight.ground.clearance(at+f)-flight.ground.clearance(at-f)
		var b: float = flight.ground.clearance(at+r)-flight.ground.clearance(at-r)
		n = (up+f*a*2.0+r*b*2.0).normalized()        # the ground falls away where clearance grows
	n = (tilts.get(body,n) as Vector3).slerp(n,1.0-exp(-9.0*dt)).normalized()
	tilts[body] = n
	var local := body.global_basis.orthonormalized().inverse()*n
	var basis_now := Basis(Quaternion(Vector3.UP,local)) if local.dot(Vector3.UP)>-.9 else Basis()
	var pace: float = body.velocity.length()
	if peer==puffins.me: basis_now = basis_now*Basis(Vector3.BACK,-steer*clampf(pace*.02,0.0,.32))
	body.suit.crouch = lerpf(body.suit.crouch,clampf((pace-5.0)/14.0,0.0,1.0),1.0-exp(-5.0*dt))
	var middle := Vector3.ZERO
	if body.tumble>0.0:
		var t: float = 1.0-body.tumble/TUMBLE
		var spin := Basis(Vector3.RIGHT,-TAU*2.0*(1.0-pow(1.0-t,2.0)))
		middle = Vector3.UP*.7-spin*Vector3.UP*.7
		basis_now = basis_now*spin
	body.suit.transform = Transform3D(basis_now*Basis(Vector3.UP,PI),middle+Vector3.UP*Skis.LIFT)


func _line(v: Puffin, dt: float) -> void:
	var body: Node3D = puffins.body_of(v.tow)
	if not lines.has(v.id): lines[v.id] = _rope()
	var line: Dictionary = lines[v.id]
	line.rope.visible = body!=null and body.is_visible_in_tree()
	line.bar.visible = line.rope.visible
	if not line.rope.visible: return
	var hull := v.get_global_transform_interpolated()
	if v.tow!=puffins.me: _place(body,v.tow,hull,dt)
	var pose := body.get_global_transform_interpolated() if v.tow==puffins.me else body.global_transform
	var at := pose.origin
	var up: Vector3 = flight.world.up(at)
	var hook := hull*HOOK
	var way := (hook-at).slide(up)
	way = way.normalized() if way.length()>.2 else -body.global_basis.z.normalized()
	var side := way.cross(up)
	var grip := at+up*(HANDS+Skis.LIFT*.5)+way*.44
	puffins.hold(body,grip+side*.11,grip-side*.11,pose)
	line.bar.global_transform = Transform3D(Basis(up,side,up.cross(side)),grip)
	line.clock += dt
	var span := grip-hook
	var slack := clampf(LENGTH-span.length(),0.0,LENGTH)
	var sag := minf(slack*.6,.36)+.03
	var hum: float = clampf(absf(v.speed)*.0012,0.0,.035)*float(slack<.2)
	var knots := PackedVector3Array()
	knots.resize(Rope.KNOTS)
	for i in Rope.KNOTS:
		var t := float(i)/(Rope.KNOTS-1)
		knots[i] = span*t+up*(-4.0*sag*t*(1.0-t)+hum*sin(line.clock*41.0)*sin(PI*t))+side*slack*.10*sin(t*PI*3.0)*sin(PI*t)
	line.rope.global_transform = Transform3D(Basis(),hook)
	line.paint.set_shader_parameter("knots",knots)
	line.paint.set_shader_parameter("metres",LENGTH)


## Somebody else on a rope: behind the Puffin as this machine shows it.
func _place(body: Node3D, peer: int, hull: Transform3D, dt: float) -> void:
	if not heard.has(peer): return
	var to: Vector3 = heard[peer][0]
	var off: Vector3 = shown.get(peer,to)
	off = to if off.distance_to(to)>8.0 else off.lerp(to,1.0-exp(-9.0*dt))
	shown[peer] = off
	var at := hull.origin+off
	var up: Vector3 = flight.world.up(at)
	var gap: float = flight.ground.clearance(at)
	if gap<0.0 or heard[peer][1] and gap<1.2: at -= up*gap
	var frame := body.get_parent_node_3d()
	if frame: frame.global_position = at


func _rope() -> Dictionary:
	if not Rope._tube: Rope._tube = Rope._build()
	var rope := MeshInstance3D.new()
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://scripts/fx/tether.gdshader")
	paint.set_shader_parameter("width",.014)
	rope.mesh = Rope._tube
	rope.material_override = paint
	rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rope.custom_aabb = AABB(Vector3.ONE*-20,Vector3.ONE*40)
	rope.top_level = true
	add_child(rope)
	var bar := Node3D.new()
	bar.top_level = true
	add_child(bar)
	Kit.bit(bar,Vector3(.035,.34,.035),Vector3.ZERO,Skis.BASE,2)
	for y in [-1,1]: Kit.bit(bar,Vector3(.045,.03,.045),Vector3(0,y*.17,0),Kit.GOLD,2)
	Kit.bit(bar,Vector3(.05,.05,.05),Vector3.ZERO,Kit.STEEL,1)
	return {"rope":rope,"bar":bar,"paint":paint,"clock":0.0}


func _away(id: int) -> void:
	lines[id].rope.queue_free()
	lines[id].bar.queue_free()
	lines.erase(id)
