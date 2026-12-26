extends SceneTree
## Tracks in the snow and the Puffin's powder, without a picture:
## godot --headless --path . --fixed-fps 60 --script tools/check_snow_tracks.gd

const Tracks = preload("res://scripts/flight/snow_tracks.gd")
const Fx = preload("res://scripts/flight/puffin_fx.gd")
var failures := 0
var f
var t
var base: PackedFloat64Array
var axes: Basis


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)


func ticks(n: int) -> void:
	for i in n: await physics_frame


## Stands the rocket on a planet direction and takes level axes there.
func park(d: Vector3) -> void:
	var b: RocketBody = f.rocket
	var r: float = f.world.radius+Terrain.main().elevation_v(d*f.world.radius)
	b.freeze = true
	b.global_transform = Transform3D(Basis(Quaternion(Vector3.UP,d)),f.world.local(PackedFloat64Array([d.x*(r+8),d.y*(r+8),d.z*(r+8)])))
	b.reset_physics_interpolation()
	base = PackedFloat64Array([d.x*r,d.y*r,d.z*r])
	axes = f.world.tangent(base)
	for i in 4: await physics_frame
	f._follow_camera(1.0)
	f.relief.settle(f.camera.global_position)
	await process_frame
	await process_frame


## Planet point x east and z south of the parking place, on the ground.
func ground(x: float, z: float) -> PackedFloat64Array:
	var v := axes.x*x+axes.z*z
	var p := Vector3(base[0]+v.x,base[1]+v.y,base[2]+v.z)
	var k: float = (f.world.radius+Terrain.main().elevation(p.x,p.y,p.z))/sqrt((base[0]+v.x)**2+(base[1]+v.y)**2+(base[2]+v.z)**2)
	return PackedFloat64Array([(base[0]+v.x)*k,(base[1]+v.y)*k,(base[2]+v.z)*k])


func pose(x: float, z: float, way: Vector2, size := 1.0) -> Transform3D:
	var at: Vector3 = f.world.local(ground(x,z))
	return Transform3D(Basis.looking_at(axes.x*way.x+axes.z*way.y,f.world.up(at)).scaled(Vector3.ONE*size),at)


## Where the ground shader looks for a planet point: map coordinates 0..1.
func seen(level: int, p: PackedFloat64Array) -> Vector2:
	var m: ShaderMaterial = f.relief.ground
	var a: PackedFloat64Array = f.relief.anchor
	var local := Vector3(p[0]-a[0],p[1]-a[1],p[2]-a[2])-(m.get_shader_parameter("press_at") as Vector3)
	var view: Vector4 = m.get_shader_parameter("press_view")[level]
	return (Vector2(local.dot(m.get_shader_parameter("press_east")),local.dot(m.get_shader_parameter("press_south")))-Vector2(view.x,view.y))/view.z+Vector2.ONE*.5


## Where the painter puts the middle of mark i of a chunk, in the same coordinates.
func drawn(level: int, c: Dictionary, spot: Vector2) -> Vector2:
	return t.maps[level].canvas_transform*(c.node.transform*spot)/float(Tracks.PIXELS)


func middle(c: Dictionary, p: PackedFloat64Array) -> Vector2:
	var d := Tracks._between(c.center,p)
	return Vector2(d.dot(c.basis.x),d.dot(c.basis.z))


func walk(id: int, from: float, to: float, z: float) -> void:
	var x := from
	while x<to:
		x += .05
		t.feet(id,pose(x,z,Vector2.RIGHT,.5),true)


func run() -> void:
	var workshop = root.get_node("Workshop")
	workshop.decode(FileAccess.get_file_as_string("res://data/hopper.json"))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	f = current_scene
	await ticks(5)
	t = f.tracks
	check(t!=null and t.is_inside_tree(),"The flight has tracks")
	await park(Vector3(.0002,1,.0003).normalized())
	walk(5,0,12,0)
	check(t.count()==0,"No marks on the grass at home")
	await park(Terrain._frame(62.0,24.0)[0])
	walk(5,0,12,0)
	var steps: int = t.count()
	check(steps>=22 and steps<=30,"A walk of 12 m leaves a print per step (%d)" % steps)
	await process_frame
	await process_frame
	var c: Dictionary = t.chunks[0]
	var p := ground(6,0)
	var worst := 0.0
	for level in 4: worst = maxf(worst,seen(level,p).distance_to(drawn(level,c,middle(c,p)))*Tracks.WIDTHS[level])
	check(worst<.01,"Painter and ground shader agree on the place (%.4f m)" % worst)
	check(f.relief.ground.get_shader_parameter("press_levels")==4 and t.painted>0,"The maps are painted")
	# The floating origin moves; the marks must not.
	var origin: Vector3i = f.world.origin
	f.rocket.position += axes.x*600.0
	f.world.shift(f.rocket.position)
	f.rocket.position = Vector3.ZERO
	await ticks(2)
	await process_frame
	await process_frame
	check(f.world.origin!=origin,"The origin has moved by %d m" % int(Vector3(f.world.origin-origin).length()))
	worst = 0.0
	for level in 4: worst = maxf(worst,seen(level,p).distance_to(drawn(level,c,middle(c,p)))*Tracks.WIDTHS[level])
	check(worst<.01,"The prints stay where they are (%.4f m)" % worst)
	await park(Terrain._frame(62.0,24.0)[0])
	# A trail: pieces meet edge to edge and follow the way driven.
	t.clear()
	var ends := []
	for i in 700:
		var s := i*.12
		var way := Vector2(1,cos(s*.1)*.8)
		t.trail(9,pose(s,8*sin(s*.1),way),1.2,true)
	c = t.chunks[0]
	var pieces: int = t.count()
	check(pieces>30 and pieces<110,"84 m of trail take %d pieces" % pieces)
	var gap := 0.0
	for i in range(1,c.count):
		var a: Vector4 = c.ends[i-1]
		var b: Vector4 = c.ends[i]
		gap = maxf(gap,Vector2(a.z,a.w).distance_to(Vector2(b.x,b.y)))
		if fposmod(c.codes[i-1].y,8.0)!=fposmod(c.codes[i].x,8.0): gap = 9.0
	check(gap<.002,"Pieces share their edges (%.4f m)" % gap)
	var before: int = t.count()
	var up_: Vector3 = f.world.up(f.world.local(base))
	for i in 30: t.trail(9,pose(90+i*.3,8,Vector2.RIGHT).translated(up_*1.4),1.2,true)
	check(t.count()==before and not t.pens.has(9),"No trail in the air")
	# Landing.
	t.clear()
	for i in 30: t.feet(6,pose(0,3,Vector2.RIGHT,.5).translated(up_*(1.2-i*.04)),false)
	t.feet(6,pose(0,3,Vector2.RIGHT,.5),true)
	check(t.count()==2,"A landing leaves both boots at once")
	check(floorf(t.chunks[0].codes[0].x/8.0)>16*9,"and deeper than a step")
	# Age.
	t._process(.016)
	t.clock += Tracks.LIFE*.9
	t._process(.016)
	check(t.count()==2,"Still there after five minutes")
	t.clock += Tracks.LIFE*.11
	t._process(.016)
	check(t.count()==0,"Gone after six")
	var from: float = t.clock
	await ticks(60)
	var calm: float = t.clock-from
	# Hard cap.
	for i in 9500: t._print(7,t._walker(7),i%2,Transform3D(pose(0,0,Vector2.RIGHT,.5).basis,f.world.local(base)+axes.x*(i*.4)),.5,1.,1.)
	check(t.chunks.size()<=Tracks.CHUNKS and t.count()<=Tracks.CHUNKS*Tracks.MARKS and t.count()>5000,"Never more than %d marks (%d in %d)" % [Tracks.CHUNKS*Tracks.MARKS,t.count(),t.chunks.size()])
	# Cost with the maps full.
	var began := Time.get_ticks_usec()
	for i in 200:
		for k in 3: t.feet(20+k,pose(i*.05,k,Vector2.RIGHT,.5),true)
		t.trail(9,pose(i*.3,6,Vector2.RIGHT),1.2,true)
	var tick := (Time.get_ticks_usec()-began)/200000.0
	began = Time.get_ticks_usec()
	for i in 200: t._process(.016)
	var frame := (Time.get_ticks_usec()-began)/200000.0
	check(tick<.6 and frame<.6,"Three walkers and a hovercraft: %.3f ms a tick with the test's own terrain samples, %.3f ms a frame" % [tick,frame])
	await park(Stations.direction(Stations.by_id(&"polar")).rotated(Vector3.UP,.0006))
	from = t.clock
	await ticks(60)
	check((t.clock-from)>calm*2.0,"A blizzard buries them faster (x%.1f)" % ((t.clock-from)/calm))
	walk(5,0,12,0)
	check(t.count()>0,"Prints near Polar Cap Station")
	# Kryos.
	f.switch_frame(true)
	await ticks(2)
	check(t.count()==0,"Nothing comes along to Kryos")
	await park(Stations.flag_point(30.0).normalized())
	walk(5,0,12,0)
	for i in 60: t.trail(9,pose(i*.2,4,Vector2.RIGHT),1.2,true)
	await process_frame
	await process_frame
	check(t.count()>25,"Prints and a trail on Kryos (%d)" % t.count())
	p = ground(6,0)
	c = t.chunks[0]
	check(seen(0,p).distance_to(drawn(0,c,middle(c,p)))*Tracks.WIDTHS[0]<.01,"and in the right place")
	# The Puffin's powder.
	var hull := Node3D.new()
	f.add_child(hull)
	var fx = Fx.new()
	hull.add_child(fx)
	hull.global_transform = pose(0,6,Vector2.RIGHT)
	for i in 120:
		hull.global_transform = pose(i*.2,6,Vector2.RIGHT)
		fx.drive(12.0,1.0,i>60,&"snow",0.0)
		await process_frame
	check(fx.rpm>.9 and fx.burn==1.0 and fx.glow.visible,"Fan up to speed, boosters lit")
	check(absf(fx.velocity.length()-12.0)<1.5,"Powder knows the speed (%.1f)" % fx.velocity.length())
	for i in 90:
		fx.drive(0.0,0.0,false,&"",0.0)
		await process_frame
	check(fx.burn==0.0 and not fx.glow.visible,"and out again")
	print("Failures ",failures)
	quit(failures)
