class_name FlightSession
extends Node3D
## Coordinates launch, flight and touchdown while keeping the public scene API stable.

const SAFE_TOUCHDOWN_SPEED := 9.0
const MIN_LANDING_ALIGNMENT := .78
const LIFTOFF_CLEARANCE := 1.0
const Telemetry = preload("res://scripts/flight/telemetry.gd")
var telemetry := Telemetry.new()
var world := preload("res://scripts/flight/world.gd").new()
var site: WorldEnvironment
var rocket: RocketBody:
	set(value):
		rocket = value
		boarding.rocket = value
var camera := Camera3D.new()
var hud := preload("res://scripts/flight/instruments.gd").new()
var crew: Label
var ignition: Button
var exhaust: Node3D:
	get:
		return rocket.engines.values()[0] if not rocket.engines.is_empty() else null
var stage: int = 0
var detached: Array = []
var ceiling: float = 0.0
var peak: float = 0.0
var duration: float = 0.0
var finished: bool = false
var success: bool = false
var distance: float = 0.0
var stage_info: Label
var conditions: Label
@export var separation_impulse := 520.0
var portrait := preload("res://scenes/pip_cam.tscn").instantiate()
var debris: Array = []
var framing: Vector3 = Vector3.ZERO
var camera_target: Vector3 = Vector3.ZERO
var throttle_command: float = 0.0
var launched := false:
	set(value):
		launched = value
		if value: Career.flown()
		boarding.launched = value
var layers: Array[CanvasLayer] = []
var boarding := preload("res://scripts/flight/boarding.gd").new()
var ground := preload("res://scripts/flight/ground.gd").new()
var relief := preload("res://scripts/flight/terrain_view.gd").new()
var mission := preload("res://scripts/flight/mission_menu.gd").new()
var badge := preload("res://scripts/flight/hatch_badge.gd").new()
var airborne: bool = false
var hands_off: bool = false            # flight keys wait for a release after a walk
var landings: int = 0
var splashes: Array = []
var recent_splashes: Array = []

var camera_rig := preload("res://scripts/flight/flight_camera.gd").new()
var staging := preload("res://scripts/flight/flight_staging.gd").new()
var crash_fx := preload("res://scripts/flight/crash_debris.gd").new()
var splash_fx := preload("res://scripts/flight/splash_fx.gd").new()
var flight_hud := preload("res://scripts/flight/flight_hud.gd").new()
## First-person view from the local seat (I): scripts/flight/cockpit_view.gd.
var cockpit := preload("res://scripts/flight/cockpit_view.gd").new()
## Node3D -> transform at the end of the last physics tick (see _rebase()).
var tick_poses := {}

var chart := preload("res://scripts/flight/map.gd").new()
var guided_design: bool = false
var express: StringName = &""
var polar := false
var hopper: bool = false          # v0.0.20: hop autopilot instead of the orbiter's
var pilot = preload("res://scripts/flight/guidance.gd").new()  # v0.0.20: or hop_pilot.gd
var orbit_camera: bool = false
## Online flight (scripts/net/flight_net.gd); null in Solo.
var net: Node = null
## v18 cargo: crates on the pad and the planet, G-01 doors and beams.
var cargo: Node = null
## v20 station: ground stations, fuel pump, contract progress (scripts/flight/station.gd).
var station: Node = null
## Judge of the running contract, passengers and crates at the stations (scripts/flight/jobs.gd).
var jobs: Node = null
## The five people on the stations and talking to them (scripts/people/people.gd).
var people: Node = null
## v28 warp: up to x100 time warp with a crew vote online (scripts/flight/warp.gd).
var warp: Node = null
## The seconds before lift-off and people left behind (v0.0.40).
var ignite_wait := preload("res://scripts/flight/ignition.gd").new()
var watch := preload("res://scripts/flight/crew_watch.gd").new()
var chairs := preload("res://scripts/flight/crew_chairs.gd").new()
## Halfway Station: its orbit, the pull and docking (v0.0.41).
var orbital := preload("res://scripts/flight/orbital.gd").new()
## The hovercraft and the bays that carry it (v0.0.43).
var puffins := preload("res://scripts/puffin/puffins.gd").new()
var lands := preload("res://scripts/flight/kryos_field.gd").new()
var probes := preload("res://scripts/flight/probes.gd").new()
var ice := preload("res://scripts/flight/ice_works.gd").new()
var storm := preload("res://scripts/flight/base_storm.gd").new()
var home := preload("res://scripts/flight/kryos_home.gd").new()
var yard := preload("res://scripts/flight/base_yard.gd").new()
var marks := preload("res://scripts/flight/crew_marks.gd").new()
## Footprints and trails in the snow (v0.0.43).
var tracks := preload("res://scripts/flight/snow_tracks.gd").new()
## Career breakdowns and repairs (scripts/flight/faults.gd).
var faults: Node = null
var angles: Vector2 = Vector2(.51,.21)
var aim: Vector2 = Vector2(.51,.21)
var zoom: float = 1.0


func _ready() -> void:
	SetDressing.sky(self, false)
	site = get_child(0) as WorldEnvironment
	# The painted backdrop hills of the range model are replaced by real relief.
	for node in site.structure.find_children("*","MeshInstance3D",true,false):
		if String(node.name).get_slice("_",0) in ["Hills","Forest","Ridge","Summit"]:
			node.hide()
	for component in [camera_rig, staging, crash_fx, splash_fx, flight_hud]:
		component.flight = self
		add_child(component)
	crash_fx.vehicle_lost.connect(_vehicle_lost)
	crash_fx.splash_requested.connect(splash)
	ground.world = world
	add_child(ground)
	relief.site = site
	relief.world = world
	add_child(relief)
	rocket = RocketBody.new()
	rocket.position.y = 0.02
	rocket.freeze = true
	rocket.world = world
	rocket.configure(Workshop.flight_stack(true))
	var reference: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/orbiter.json"))
	var frame := rocket.stack.entries.filter(func(row): return row.id!="rcs")
	guided_design = rocket.priority and reference.parts.size()==frame.size()
	if guided_design:
		for i in frame.size():
			var row: Dictionary = frame[i]
			var source: Array = reference.parts[i]
			if row.id!=source[0] or row.limit!=source[6] or (row.id!="chute" and row.stage!=source[7]) or row.stop!=source[8]:
				guided_design = false
				break
	# v0.0.20: the Hopper test rocket (data/hopper.json) gets the hop autopilot on G.
	for route in [&"polar",&"dune",&"volcano"]:
		if Workshop.matches_file("res://data/%s.json"%route,true):
			express = route
			break
	polar = express == &"polar"
	if not guided_design and (express != &"" or Workshop.matches_file("res://data/hopper.json",true) or Workshop.matches_file("res://data/hopper_xl.json",true) or Workshop.matches_file("res://data/freighter.json",true) or Workshop.matches_file("res://data/sherpa.json",true)):
		pilot = preload("res://scripts/flight/hop_pilot.gd").new()
		guided_design = true
		hopper = true
	if not guided_design and Workshop.matches_file("res://data/courier.json",true):
		pilot = preload("res://scripts/flight/dock_pilot.gd").new()
		guided_design = true
		hopper = true
	if Workshop.matches_file("res://data/kryos_express.json",true) or Workshop.matches_file("res://data/husky.json",true) or Workshop.matches_file("res://data/colossus.json",true) or KryosBase.waking and Contracts.base().ship.get("kryos",false):
		pilot = preload("res://scripts/flight/kryos_pilot.gd").new()
		guided_design = true
		hopper = true
		express = &"kryos"
	add_child(rocket)
	rocket.reset_physics_interpolation()
	ground.track([rocket])
	rocket.shattered.connect(_crash.bind(rocket))
	camera.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	camera.far = 220000
	flight_hud.stage_requested.connect(_manual_stage)
	flight_hud.setup()
	boarding.camera = camera
	boarding.chart = chart
	chart.errand = func() -> Vector3: return Vector3.ZERO if storm.carried() or not KryosBase.chosen() else storm.errand()
	chart.crew = func() -> Array: return marks.crew().map(func(row): return [_planet(row[0].global_position),row[1],row[2],row[3]])
	chart.visibility_changed.connect(_map_shown)
	boarding.mission = mission
	boarding.ground = ground
	boarding.axis = _axis
	boarding.disembarking.connect(_leave_seat)
	boarding.boarded.connect(_take_seat)
	add_child(boarding)
	cockpit.flight = self
	add_child(cockpit)
	var tick_end := TickEnd.new()
	tick_end.name = "TickEnd"
	tick_end.flight = self
	add_child(tick_end)
	mission.telemetry = telemetry
	mission.relaunch_requested.connect(relaunch)
	add_child(mission)
	_sample_mission()
	badge.telemetry = telemetry
	add_child(badge)
	cargo = preload("res://scripts/cargo/cargo_yard.gd").new()
	cargo.flight = self
	add_child(cargo)
	station = preload("res://scripts/flight/station.gd").new()   # v20 station
	station.flight = self
	jobs = preload("res://scripts/flight/jobs.gd").new()
	jobs.flight = self
	add_child(station)
	add_child(jobs)
	var wreck := preload("res://scripts/flight/wreck.gd").new()
	wreck.flight = self
	add_child(wreck)
	_follow_camera(1.0)
	relief.settle(camera.global_position)
	if Session.online():
		net = preload("res://scripts/net/flight_net.gd").new()
		net.flight = self
		add_child(net)
	for part in [ignite_wait,watch,orbital,tracks,puffins,lands,probes,marks,ice,storm,home,yard]:
		part.flight = self
		add_child(part)
	warp = preload("res://scripts/flight/warp.gd").new()   # v22 warp, after net (outside check)
	warp.flight = self
	add_child(warp)
	social = preload("res://scripts/social/actions.gd").new()
	add_child(social)
	cabin=preload("res://scripts/flight/horizon.gd").new()
	add_child(cabin)
	chairs.flight = self
	add_child(chairs)
	faults = preload("res://scripts/flight/faults.gd").new()
	faults.flight = self
	add_child(faults)
	people = preload("res://scripts/people/people.gd").new()
	people.flight = self
	add_child(people)


func _leave_seat() -> void:
	if not net or net.local_pilot():
		ignite_wait.cancel()
		pilot.mode = ""
	for node in get_children():
		if node is CanvasLayer and node.visible and not node.has_meta("keep_outside"):
			node.hide()
			layers.append(node)


func _take_seat() -> void:
	for layer in layers: layer.show()
	layers.clear()
	camera.current = true


func _planet(p: Vector3) -> Vector3:
	var q: PackedFloat64Array = world.planet(p)
	return Vector3(q[0],q[1],q[2])


## Outside, with the map in the hands: the Chubz stands still and the mouse belongs to the map.
func _map_shown() -> void:
	if not boarding.outside: return
	if is_instance_valid(boarding.player): boarding.player.active = not chart.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if chart.visible else Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	camera_rig.handle_input(event)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if event.physical_keycode==KEY_M and not (boarding.outside and (mission.open or people.talking())):
		chart.visible = not chart.visible
		return
	if chart.visible and event.physical_keycode==KEY_F:
		chart.focus = not chart.focus
		chart.queue_redraw()
		return
	if boarding.outside: return
	if event.physical_keycode==KEY_I:
		# Every seated Chubz may look around inside its own capsule or pod.
		if boarding.seat=="chair": chairs.toggle()
		else: cockpit.toggle()
		return
	if net and net.eva_crew.size() and event.physical_keycode==KEY_R:
		if boarding.seat!="": net.recall_eva()
		return
	if net and not net.key(event.physical_keycode):
		return
	match event.physical_keycode:
		KEY_O: rocket.bus.toggle()
		KEY_N: jobs.key(Session.me(),"legs")
		KEY_P: jobs.key(Session.me(),"chute")
		KEY_G:
			guide()
		KEY_X:
			ignite_wait.cancel()
			if pilot.mode=="Kryos orbit": pilot.status = "Land on Kryos"
			pilot.mode = ""
			throttle_command = 0
		KEY_C: orbit_camera = not orbit_camera
		KEY_F:
			aim = Vector2(.51,.21)
			zoom = 1
		KEY_H: hud.agl = not hud.agl
		KEY_V: hud.surface = not hud.surface
		KEY_SPACE: _manual_stage()
		KEY_T:
			rocket.stabilization = not rocket.stabilization
		KEY_L:
			Workshop.toggle_lights()


func _physics_process(delta: float) -> void:
	home_rest = home_rest+delta if launched and not world.icy and _resting_home() else 0.
	if not Session.is_client() and launched and not rocket.broken:
		_check_soi()
	var step := world.shift(rocket.position)
	if not step.is_zero_approx():
		for node in get_children():
			if node is Node3D:
				_rebase(node,step)
		for node in site.get_children():
			if node is Node3D:
				_rebase(node,step)
		camera_target -= step
	var bodies := [rocket]+detached
	crash_fx.track(bodies)
	ground.track(bodies+cargo.loose()+puffins.loose(),boarding.player if boarding.outside else null)
	for body in [rocket]+detached:
		if is_instance_valid(body) and body.splash>0:
			splash(body.global_position,body.splash,body.stack.height)
			if net: net.splashed(body.global_position,body.splash,body.stack.height)
			body.splash = 0
	if net and not net.authority():
		return
	if home_rest>=.8: rocket.rcs.refill(delta*6)
	if not launched or rocket.broken:
		return
	rocket.push = Vector3.ZERO
	rocket.rcs.auto = pilot.mode!="" or eva_busy()   # autopilots keep the handling they were tuned for
	duration += delta
	ceiling = maxf(ceiling,rocket.altitude())
	peak = maxf(peak,rocket.linear_velocity.length())
	var clearance := ground.agl(rocket.position)
	if not rocket.on_ground and clearance>LIFTOFF_CLEARANCE:
		if not airborne:
			airborne = true
			rocket.touchdown = 0
			portrait.landed = false
			finished = false
	if airborne and rocket.on_ground:
		airborne = false
		_finish(rocket.touchdown<=SAFE_TOUCHDOWN_SPEED and rocket.basis.y.dot(rocket.up())>MIN_LANDING_ALIGNMENT and not rocket.recovery.damaged)
	if eva_busy():
		rocket.stabilization = true      # perhaps nobody is left inside to correct a drift
		throttle_command = 0
		rocket.throttle = 0
		rocket.steering = Vector3.ZERO
		pilot.mode = ""
		return
	if net and not net.local_pilot():
		# Online: the cockpit is someone else's (or empty, or its owner is outside).
		var command: Dictionary = net.pilot_input()
		if command.is_empty():
			rocket.throttle = 0
			rocket.steering = Vector3.ZERO
			return
		if warp.factor == 100 and command.throttle > 0:
			warp.ask("stop")
			return
		throttle_command = clampf(throttle_command + delta * command.throttle, 0.0, 1.0)
		rocket.throttle = throttle_command
		_command(command.steering,command.get("slide",false))
		if rocket.steering or rocket.push or command.throttle: pilot.mode = ""
		if pilot.mode: pilot.step(self)
		return
	if boarding.outside:
		rocket.throttle = 0
		rocket.steering = Vector3.ZERO
		return
	# A key held while floating must not grab the ship when the crew is strapped
	# in at 70 km: the autopilot went off there and the Express fell and burned.
	# From a passenger seat the autopilot is only switched off with G or X.
	if cabin and cabin.walking(): hands_off = true
	elif hands_off: hands_off = [KEY_W,KEY_A,KEY_S,KEY_D,KEY_Q,KEY_E,KEY_SHIFT,KEY_CTRL].any(func(code): return Input.is_physical_key_pressed(code))
	if hands_off or (pilot.mode and boarding.seat!="pilot"):
		rocket.steering=Vector3.ZERO
		if pilot.mode: pilot.step(self)
		return
	if warp.factor == 100 and _axis(KEY_SHIFT, KEY_CTRL) > 0:
		warp.ask("stop")
		return
	throttle_command = clampf(throttle_command + delta * _axis(KEY_SHIFT, KEY_CTRL), 0.0, 1.0)
	rocket.throttle = throttle_command
	_command(Vector3(_axis(KEY_W, KEY_S), _axis(KEY_Q, KEY_E), _axis(KEY_A, KEY_D)),sliding())
	if pilot.mode and (rocket.steering or rocket.push or _axis(KEY_SHIFT,KEY_CTRL)):
		pilot.mode = ""
		social.note("Autopilot off   •   G  Resume")
	if pilot.mode: pilot.step(self)


## v0.0.30.6 (owner: "the view from the window shakes in space"). Moves a node
## by -step without breaking its physics interpolation. A plain reset made a
## moving body draw its new pose for the whole tick and then go on: one tick of
## motion lost, 24 m at orbital speed, 3-4 times a second at every 512 m shift.
## The cabin view (cockpit_view.gd) glides in planet coordinates, so the hull,
## ladders and plume outside the window jumped against it. Resetting at last
## tick's pose moved by the same step and only then setting the current pose
## keeps the drawn motion continuous (tools/check_space_window.gd).
func _rebase(node: Node3D, step: Vector3) -> void:
	var now := node.transform.translated(-step)
	var before: Variant = tick_poses.get(node)
	if before is Transform3D and not (before as Transform3D).is_equal_approx(node.transform):
		node.transform = (before as Transform3D).translated(-step)
		node.reset_physics_interpolation()
		node.transform = now
	else:
		node.transform = now
		node.reset_physics_interpolation()


## Called by TickEnd after every other physics callback of the tick: the poses
## the engine interpolates from during the next tick.
func record_tick_poses() -> void:
	tick_poses.clear()
	for node in get_children():
		if node is Node3D:
			tick_poses[node] = node.transform
	if site:
		for node in site.get_children():
			if node is Node3D:
				tick_poses[node] = node.transform


class TickEnd extends Node:
	var flight: Node
	func _ready() -> void:
		process_physics_priority = 1 << 20
	func _physics_process(_delta: float) -> void:
		flight.record_tick_poses()


func _process(delta: float) -> void:
	_follow_camera(1.0 - exp(-10.0 * delta))
	rocket.write_telemetry(telemetry,launched)
	if net: net.telemetry(telemetry)
	telemetry.altitude_agl = telemetry.altitude_asl-ground.elevation_at(rocket.position)
	telemetry.throttle = throttle_command
	telemetry.orbit = preload("res://scripts/flight/orbit.gd").solve(telemetry.radial,telemetry.velocity)
	_sample_mission()
	hud.update_panel(delta)
	camera_rig.update_sky()
	flight_hud.refresh(telemetry,delta)
	if net: net.refreshed()


func _sample_mission() -> void:
	telemetry.finished = finished
	telemetry.broken = rocket.broken
	telemetry.success = success
	telemetry.landings = landings
	telemetry.duration = duration
	telemetry.ceiling = ceiling
	telemetry.peak = peak
	telemetry.outside = boarding.outside
	telemetry.exit_state = boarding.exit_state()
	telemetry.holding = boarding.holding
	telemetry.hold_fraction = clampf(boarding.hold/boarding.HOLD,0,1)
	telemetry.flash = boarding.flash
	telemetry.near_hatch = boarding.outside and not boarding.eva.active and boarding.near_hatch()
	telemetry.map_visible = chart.visible
	telemetry.menu_open = mission.open


func _axis(positive: Key, negative: Key) -> float:
	if people and people.talking(): return 0.0
	return float(Input.is_physical_key_pressed(positive)) - float(Input.is_physical_key_pressed(negative))


## Alt turns the steering keys into sideways pushes while the R-4 blocks have gas.
func sliding() -> bool:
	return rocket.rcs.fitted() and Input.is_physical_key_pressed(KEY_ALT)


func _command(keys: Vector3, slide: bool) -> void:
	slide = slide and rocket.rcs.ready()
	rocket.steering = Vector3.ZERO if slide else keys
	rocket.push = rocket.rcs.slide(keys) if slide else Vector3.ZERO


func remaining() -> String:
	return staging.remaining()


func eva_busy() -> bool:
	return boarding.eva.active or chairs.pilot_out() or (net!=null and not net.eva_crew.is_empty())


func _manual_stage() -> void:
	if net and not net.stage_pressed():
		return
	pilot.mode = ""
	launch_or_stage()


## A press on the stage button: the first one only starts the engines, see ignition.gd.
func launch_or_stage() -> void:
	if launched: _ignite()
	elif staging.ready(): ignite_wait.begin(_ignite)


## The autopilot key. It presses the button itself, with the same wait.
func guide() -> void:
	if eva_busy() or not guided_design or (finished and not hopper): return
	if ignite_wait.running():
		ignite_wait.cancel()
		pilot.mode = ""
		return
	ignite_wait.deferring = not launched and staging.ready()
	pilot.toggle(self)
	ignite_wait.deferring = false


func _ignite() -> void:
	if ignite_wait.deferring:
		ignite_wait.begin(_ignite)
		return
	if warp and warp.factor == 100:
		warp.ask("stop")
	staging.ignite()


func separate(cuts: Array) -> void:
	staging.separate(cuts)


## Touchdown no longer ends the flight. It records the result, cuts the throttle
## once and offers the optional mission menu. Chubz can step out, walk around,
## climb back in and take off again; every new touchdown updates the record.
func _finish(ok: bool) -> void:
	chart.hide()
	landings += 1
	success = ok
	finished = true
	portrait.landed = ok
	pilot.mode = ""
	throttle_command = 0
	rocket.throttle = 0
	rocket.steering = Vector3.ZERO
	if ok and rocket.wet<=0:
		dust()
	_sample_mission()
	var outcome := "SPLASHDOWN" if ok and rocket.wet>0 else "SAFE LANDING" if ok else "HARD LANDING"
	mission.report(outcome)
	if net: net.finished(ok,outcome)


## Touchdown puff under the rocket.
func dust() -> void:
	var puff := preload("res://scripts/flight/exhaust.gd").new()
	add_child(puff)
	puff.steam.global_position = rocket.global_position
	puff.steam.one_shot = true
	puff.steam.explosiveness = .85
	puff.steam.emitting = true
	get_tree().create_timer(2,false).timeout.connect(puff.queue_free)


func relaunch() -> void:
	Navigation.go(Navigation.PAD)   # v18: behind the loading screen (was reload_current_scene)


const HOME_RANGE := 1400.0
var social
var cabin
var home_rest := 0.0


func _resting_home() -> bool:
	return rocket.on_ground and not rocket.broken and rocket.wet<=0 and rocket.delivered_thrust<=0 and rocket.linear_velocity.length()<.35 and rocket.angular_velocity.length()<.12 and rocket.global_basis.y.dot(rocket.up())>.94 and ground.agl(rocket.position)<rocket.stack.height+2.



func can_return_home() -> bool:
	if world.icy or Session.is_client() or not is_instance_valid(rocket):
		return false
	# Include altitude and undo floating-origin shifts, even when the host is on foot.
	var pad := world.local(PackedFloat64Array([0.0,world.radius,0.0]))
	if rocket.global_position.distance_squared_to(pad)>HOME_RANGE*HOME_RANGE: return false
	if not launched: return rocket.freeze and not rocket.broken and rocket.global_position.distance_to(pad)<.25
	return home_rest>=.8 and _resting_home()


## Career: how many parts of each kind stand unbroken on the ground, wherever they are.
func standing() -> Dictionary:
	var out := {}
	for body in [rocket]+detached:
		if not is_instance_valid(body) or body.broken or not body.is_inside_tree(): continue
		if not (body.on_ground or body.wet>0) or body.linear_velocity.length()>1.5: continue
		for row in body.stack.entries: out[String(row.id)] = int(out.get(String(row.id),0))+1
	return out


func _return_to_hangar() -> void:
	if can_return_home():
		Navigation.go(Navigation.HALL)


func _follow_camera(weight: float) -> void:
	camera_rig.follow(weight)


func _vehicle_lost() -> void:
	finished = true
	success = false
	portrait.landed = false
	chart.hide()
	ignition.disabled = true
	throttle_command = 0
	_sample_mission()
	mission.report("VEHICLE LOST")


func _crash(body: RocketBody) -> void:
	# Online clients break bodies only when the host says so (flight_net).
	if net and not net.authority():
		return
	crash_fx.shatter(body)


func splash(point: Vector3, strength: float, size := 4.0) -> void:
	splash_fx.splash(point,strength,size)

const System = preload("res://scripts/flight/celestial_system.gd")

func _check_soi() -> void:
	var r := world.radial(rocket.position)
	var k := System.position(System.KRYOS,Navigation.world_seconds)
	if not world.icy and r.distance_to(k)<System.SOI:
		switch_frame(true)
	elif world.icy and r.length()>System.SOI+500:
		switch_frame(false)


## A translated, non-rotating frame. Keep the scene near the spacecraft
## and transform both position and velocity at the same epoch.
func switch_frame(icy: bool) -> void:
	if icy==world.icy: return
	var sign_k := -1.0 if icy else 1.0
	var offset := sign_k*System.position(System.KRYOS,Navigation.world_seconds)
	var boost := sign_k*System.velocity(Navigation.world_seconds)
	var old := world.origin
	var center := Vector3(old)+Vector3.UP*world.radius+offset
	ground.reset_frame()
	world.select_body(icy)
	Terrain.icy = icy
	chart.flat = false
	world.origin = Vector3i((center-Vector3.UP*world.radius).round())
	var correction := center-Vector3.UP*world.radius-Vector3(world.origin)
	rocket.position += correction
	# A frozen replica has no local velocity. Boosting it leaves a permanent
	# orbital speed in the guest's seat-exit check after landing.
	if not Session.is_client():
		rocket.linear_velocity += boost
		rocket.incoming = rocket.linear_velocity
	rocket.reset_physics_interpolation()
	cockpit.poses.clear()
	for node in site.get_children():
		if node is Node3D:
			node.position += Vector3(old-world.origin)
			node.reset_physics_interpolation()
	for b in detached:
		if is_instance_valid(b):
			b.position += Vector3(old-world.origin)
			b.freeze = true
			b.visible = not icy
	if warp and warp.factor>4 and not Session.is_client(): warp.ask("stop")


func _exit_tree() -> void:
	world.select_body(false)
	Terrain.icy = false
