extends Node
## Player profile and the optional online session (Godot Multiplayer + ENet).
## Solo never creates a multiplayer peer: scenes add their network components
## only when `online()` is true, so the solo code paths stay as they were.

signal roster_changed
signal status_changed(text: String)

enum Mode {SOLO, HOST, CLIENT}

const NetCode := preload("res://scripts/net/net_code.gd")
const GAME_VERSION := "0.0.47.5"
const PROTOCOL := 18                  # 18: melter, shed, lights and decor of the base (v0.0.47.5); 17: the house on Kryos (v0.0.47); 16: the storm at the base (v0.0.46); 15: the search for ice on Kryos (v0.0.45); 14: scan probes and the countries of Kryos (v0.0.44.5); 13: the lands of Kryos (v0.0.44); 12: skis and the tow rope (v0.0.43.5); 11: two Puffins, rented ones marked (v0.0.43.1); 10: Puffin, vehicle bay (v0.0.43); 9: six cells in a bay, Duo, contracts for two (v0.0.42); 8: lying parts, tools in hand, Halfway (v0.0.41); 7: jump seats and new breakdowns (v0.0.40); 6: goods with a condition (v0.0.39.5); 5: career jobs and people (v0.0.39); 4: scissor lift in the hangar (v0.0.38); 3: career and creative (v0.0.37)
const PORT := 7777
const MAX_PLAYERS := 3
const PROFILE := "user://profile.cfg"
const DEFAULT_NAME := "Chubz"
const COLORS := [Color("#ffb347"), Color("#6ad1ff"), Color("#b8f27c")]
const CONNECT_SECONDS := 8.0
const HELLO_SECONDS := 5.0
const FLIGHT_WAIT := "flight"          # v0.0.13 waiting screen, now only a fallback
const HALL := "hall"
const PAD := "pad"                     # everyone flies together (scripts/net/flight_net.gd)

var expedition := {}
## Career breaks things and keeps its own book; creative is the sandbox. A guest plays the host's mode.
var career := false
var _own_career := false
var nick: String = DEFAULT_NAME
var mode: Mode = Mode.SOLO
## peer_id -> {"name": String, "color": Color}
var players: Dictionary = {}
## Scene the host is in: "" (lobby), "hall" or "pad". Clients follow it.
var host_scene: String = ""
## Client: the host's design for the launch pad arrived (flight_layout).
var flight_ready: bool = false
## Text the main menu shows after a session ended (host left, refused, ...).
var last_message: String = ""
var status: String = ""
var lag_ms: int = 0
var version: String = GAME_VERSION     # --net-version lets a test pretend to be another build
var port: int = PORT
var bytes_out: int = 0                 # payload bytes this process sent through send()
var refused: int = 0                   # host: players turned away (version, full)
var _outbox: Array = []                # [due_ms, Callable] for --net-lag
var _hello_deadline: Dictionary = {}   # host: peer -> msec
var _connect_deadline: float = -1.0
var _left_scene: bool = false          # host: clients got host_leaving and wait for enter()
var _name_check := RegEx.create_from_string("^[\\p{L}\\p{N} _-]+$")


func _ready() -> void:
	roster_changed.connect(func(): Contracts.revision += 1)     # some contracts take two
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_profile()
	multiplayer.peer_connected.connect(_peer_connected)
	multiplayer.peer_disconnected.connect(_peer_disconnected)
	multiplayer.connected_to_server.connect(_connected)
	multiplayer.connection_failed.connect(_failed.bind("Could not reach the host. Check the code and that you are on the same network (LAN, Radmin VPN or Tailscale)."))
	multiplayer.server_disconnected.connect(_failed.bind("The host left the game."))
	get_tree().scene_changed.connect(_scene_changed)
	var args := OS.get_cmdline_user_args()
	var value := func(flag: String) -> String:
		var i := args.find(flag)
		return args[i+1] if i >= 0 and i+1 < args.size() else ""
	if value.call("--name") != "" and valid_name(value.call("--name")):
		nick = value.call("--name").strip_edges()
	if value.call("--net-lag").is_valid_int():
		lag_ms = clampi(int(value.call("--net-lag")),0,2000)
	if value.call("--net-version") != "":
		version = value.call("--net-version")
	if value.call("--port").is_valid_int():
		port = int(value.call("--port"))
	# Boot opens the menu first. Starting earlier makes _scene_changed leave
	# the new session as soon as the menu arrives.
	if "--host" in args or value.call("--join") != "":
		while not get_tree().current_scene or get_tree().current_scene.scene_file_path != Navigation.MENU:
			await get_tree().scene_changed
	if "--host" in args:
		_auto_host.call_deferred()
	elif value.call("--join") != "":
		join.call_deferred(value.call("--join"))


func _auto_host() -> void:
	if host(port) == OK:
		start()


# ---------------------------------------------------------------- profile


func valid_name(text: String) -> bool:
	var name := text.strip_edges()
	return name.length() >= 2 and name.length() <= 16 and _name_check.search(name) != null


func set_nick(text: String) -> bool:
	if not valid_name(text):
		return false
	nick = text.strip_edges()
	_store("name",nick)
	if mode == Mode.HOST:
		players[1].name = nick
		roster.rpc(players)
		roster_changed.emit()
	return true


func _store(key: String, value: Variant) -> void:
	var file := ConfigFile.new()
	file.load(PROFILE)
	file.set_value("profile",key,value)
	file.save(PROFILE)


## Solo or host, in the menu: career or creative.
func set_career(on: bool) -> void:
	if is_client(): return
	career = on
	_own_career = on
	_store("career",on)
	Contracts.revision += 1
	if is_host():
		rules.rpc(on)
		share_contract()
	roster_changed.emit()


## Solo or host, in the menu: which of the saved careers.
func set_slot(n: int) -> void:
	if is_client(): return
	Contracts.pick_slot(n)
	_store("slot",Contracts.slot)


## Guest: the mode the host plays.
@rpc("authority", "reliable")
func rules(on: bool) -> void:
	career = on
	Contracts.revision += 1
	roster_changed.emit()


func _load_profile() -> void:
	var file := ConfigFile.new()
	if file.load(PROFILE) == OK:
		var saved = file.get_value("profile","name",DEFAULT_NAME)
		if saved is String and valid_name(saved):
			nick = saved.strip_edges()
		_own_career = bool(file.get_value("profile","career",false))
		career = _own_career
		Contracts.slot = clampi(int(file.get_value("profile","slot",1)),1,Contracts.SLOTS)


## "Name · line" for crew captions.
func say(line: String) -> String:
	return "%s · %s" % [nick, line]


# ---------------------------------------------------------------- state


func online() -> bool:
	return mode != Mode.SOLO


func is_host() -> bool:
	return mode == Mode.HOST


func is_client() -> bool:
	return mode == Mode.CLIENT


func me() -> int:
	return multiplayer.get_unique_id() if online() else 1


func player_name(peer: int) -> String:
	return players[peer].name if players.has(peer) else "?"


func player_color(peer: int) -> Color:
	return players[peer].color if players.has(peer) else Color.WHITE


# Input packets can still be in flight when the host unloads HallNet.
# Receive them on the persistent session and discard them outside the hall.
@rpc("any_peer", "unreliable_ordered")
func hall_input(dir: Vector2, run: bool, jump: bool, yaw: float, look: float, lift: float) -> void:
	if not is_host(): return
	var scene := get_tree().current_scene
	var hall := scene.get_node_or_null("HallNet") if scene else null
	if hall:
		hall.receive_input(multiplayer.get_remote_sender_id(),dir,run,jump,yaw,look,lift)


func _flight_receiver() -> Node:
	var scene := get_tree().current_scene
	return scene.get_node_or_null("FlightNet") if scene and is_host() else null


@rpc("any_peer", "unreliable_ordered")
func pilot_input(throttle: float, steering: Vector3, slide: bool) -> void:
	var receiver := _flight_receiver()
	if receiver:
		receiver.receive_steering(multiplayer.get_remote_sender_id(), throttle, steering, slide)


@rpc("any_peer", "unreliable_ordered")
func crew_pose(stamp: float, planet: PackedFloat64Array, yaw: float, look: float,
		emotion: int, out: bool, elapsed: float, target_id: int) -> void:
	var receiver := _flight_receiver()
	if receiver and planet.size()==3:
		receiver.receive_pose(multiplayer.get_remote_sender_id(), stamp, planet, yaw, look, emotion, out, elapsed, target_id)


## Sends through the --net-lag queue. `call` is an rpc Callable with bound arguments.
## `from`: the scene node the call belongs to (to_host); it is dropped if that
## node left the tree before a delayed send.
func send(call: Callable, size := 0, from: Node = null) -> void:
	bytes_out += size
	if lag_ms <= 0:
		if _addressed(call):
			call.call()
	else:
		_outbox.append([Time.get_ticks_msec() + lag_ms, call, from])


## v19 coop fix: an rpc_id for a peer that is no longer connected (a guest
## left while --net-lag held the call, or right before a state went out) is
## skipped instead of printing "Attempt to call RPC with unknown peer ID".
func _addressed(call: Callable) -> bool:
	if call.get_method() != &"rpc_id":
		return true
	var bound := call.get_bound_arguments()
	if bound.is_empty() or not (bound[0] is int):
		return true
	var peer: int = bound[0]
	return peer == 0 or peer in multiplayer.get_peers()


## `node.method(args...)` on every peer in `peers` (ids, or a dictionary by id).
func to_peers(node: Node, peers: Variant, method: String, args: Array, size: int, skip := 0) -> void:
	for peer in peers:
		if peer != skip:
			send(Callable(node, "rpc_id").bindv([peer, method] + args), size)


## Host: the peer whose RPC `node` is handling, 0 when it cannot answer (not the
## host, or its scene is being closed and it already left the tree).
func caller(node: Node) -> int:
	if not node.is_inside_tree() or not is_host():
		return 0
	return node.multiplayer.get_remote_sender_id()


# ---------------------------------------------------------------- scene calls

## v19 coop fix: client -> host calls of the scene network nodes (HallNet,
## FlightNet, CargoNet) ride on this persistent node and name the scene they
## were made in. The host may already have left that scene when one arrives
## (a guest's hello as the host launches, a seat request during a relaunch,
## --net-lag): straight node RPCs then printed "Node not found" on the host.
## Now the host runs the call only on the matching node of the same scene.
const SCENE_CALLS := {
	"HallNet": ["hall_ready", "act"],
	"FlightNet": ["hello_flight", "ask_eva", "ask_seat", "leave_seat", "act", "need_sync", "lift_drive"],
	"CargoNet": ["cargo_hello", "cargo_ask"],
	"Puffins": ["puffin_hello", "puffin_ask", "puffin_drive", "puffin_hold"],     # v0.0.43
	"Station": ["station_hold"],          # v20 station: a guest holds E at the fuel pump
	"Warp": ["warp_ask"],                 # v22 warp: a guest proposes, votes or stops
	"Faults": ["fault_hold"],             # career: a guest holds the repair key
	"Orbital": ["ask_hook"],              # v0.0.41: a guest hooks the ship to Halfway Station
	"Chairs": ["chair_pose"],             # v0.0.40: a guest drives his jump seat
}
var scene_calls_dropped: int = 0      # host: calls for a scene it is no longer in (tests)


## Client: `node.method(args...)` on the host's copy of `node`.
func to_host(node: Node, method: String, args := [], size := 0, reliable := true) -> void:
	if not is_client() or not node.is_inside_tree():
		return
	# The scene the node belongs to (the root child above it), not current_scene.
	var top := node
	while top.get_parent() and top.get_parent() != node.get_tree().root:
		top = top.get_parent()
	var path := top.scene_file_path
	send(Callable(self, "rpc_id").bindv([1, "scene_call" if reliable else "scene_call_fast",
		path, String(node.name), method, args]), size, node)


@rpc("any_peer", "reliable")
func scene_call(path: String, node_name: String, method: String, args: Array) -> void:
	_scene_call(path, node_name, method, args)


@rpc("any_peer", "unreliable_ordered")
func scene_call_fast(path: String, node_name: String, method: String, args: Array) -> void:
	_scene_call(path, node_name, method, args)


func _scene_call(path: String, node_name: String, method: String, args: Array) -> void:
	if not is_host() or not method in SCENE_CALLS.get(node_name, []):
		return
	var scene := get_tree().current_scene
	var node := scene.get_node_or_null(NodePath(node_name)) if scene and scene.scene_file_path == path else null
	if node == null or not node.is_inside_tree() or not node.has_method(method) \
			or node.get_method_argument_count(method) != args.size():
		scene_calls_dropped += 1
		return
	node.callv(method, args)


func _process(delta: float) -> void:
	var now := Time.get_ticks_msec()
	while not _outbox.is_empty() and _outbox[0][0] <= now:
		var item: Array = _outbox.pop_front()
		if online() and item[1].is_valid():
			var target: Object = item[1].get_object()
			if target is Node and not target.is_inside_tree(): continue
			var from = item[2]
			if from != null and (not is_instance_valid(from) or not from.is_inside_tree()): continue
			if not _addressed(item[1]): continue
			item[1].call()
	if _connect_deadline >= 0:
		_connect_deadline -= delta
		if _connect_deadline < 0:
			_failed("Could not reach the host. Check the code and that you are on the same network (LAN, Radmin VPN or Tailscale).")
	for peer in _hello_deadline.keys():
		if now > _hello_deadline[peer]:
			_hello_deadline.erase(peer)
			_kick(peer)


func _say_status(text: String) -> void:
	status = text
	status_changed.emit(text)


# ---------------------------------------------------------------- host


func host(listen := PORT) -> Error:
	leave("", false)
	var peer := ENetMultiplayerPeer.new()
	# One spare slot so a fourth player connects long enough to hear why not.
	var error := peer.create_server(listen, MAX_PLAYERS)
	if error != OK:
		_say_status("Could not open UDP port %d (is another game hosting?)" % listen)
		return error
	port = listen
	multiplayer.multiplayer_peer = peer
	mode = Mode.HOST
	players = {1: {"name": nick, "color": COLORS[0]}}
	host_scene = ""
	_say_status("Hosting on UDP %d" % listen)
	roster_changed.emit()
	return OK


## Join codes for every usable local address, best first: [[label, ip, code], ...]
func codes() -> Array:
	var result := []
	for ip in NetCode.addresses():
		result.append([NetCode.label(ip), ip, NetCode.encode(ip, port)])
	if result.is_empty():
		result.append(["This PC only","127.0.0.1",NetCode.encode("127.0.0.1", port)])
	return result


## Host: everyone goes to the hangar.
func start() -> void:
	if not is_host():
		return
	host_scene = HALL
	enter.rpc(HALL)
	if get_tree().current_scene == null or get_tree().current_scene.scene_file_path != Navigation.HALL:
		Navigation.go(Navigation.HALL)


func _peer_connected(peer: int) -> void:
	_short_timeout(peer)
	if is_host():
		_hello_deadline[peer] = Time.get_ticks_msec() + int(HELLO_SECONDS * 1000)


## Three simultaneous scene loads can block polling for >6 s on Windows.
## Keep a bounded timeout below ENet's default 30 s, with room for a cold load.
func _short_timeout(peer: int) -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	# A client only has a direct ENet link to the host (peer 1).
	if enet and (is_host() or peer == 1) and enet.get_peer(peer):
		enet.get_peer(peer).set_timeout(32, 10000, 20000)


func _peer_disconnected(peer: int) -> void:
	_hello_deadline.erase(peer)
	if players.has(peer):
		print("CHUBZ NET: %s left" % players[peer].name)
	if players.erase(peer):
		if is_host():
			roster.rpc(players)
		roster_changed.emit()


func _kick(peer: int) -> void:
	if is_host() and peer in multiplayer.get_peers():
		(multiplayer.multiplayer_peer as ENetMultiplayerPeer).disconnect_peer(peer)


func unique_name(text: String, peer: int) -> String:
	var base := text.strip_edges() if valid_name(text) else "Player"
	var name := base
	var n := 2
	while players.values().any(func(p): return p.name == name):
		name = "%s %d" % [base.left(13), n]
		n += 1
	return name


@rpc("any_peer", "reliable")
func hello(client_version: String, protocol: int, client_name: String) -> void:
	if not is_host():
		return
	var peer := multiplayer.get_remote_sender_id()
	_hello_deadline.erase(peer)
	var reason := ""
	if client_version != GAME_VERSION or protocol != PROTOCOL:
		reason = "Version mismatch: the host runs CHUBZ %s, you run %s. Both players need the same build." % [GAME_VERSION, client_version]
	elif players.size() >= MAX_PLAYERS:
		reason = "The game is full (%d players max)." % MAX_PLAYERS
	if reason != "":
		refused += 1
		print("CHUBZ NET: refused %s: %s" % [client_name, reason])
		rejected.rpc_id(peer, reason)
		get_tree().create_timer(.6, true, false, true).timeout.connect(_kick.bind(peer))
		return
	var used := players.values().map(func(p): return p.color)
	var color: Color = COLORS.filter(func(c): return not c in used).front()
	players[peer] = {"name": unique_name(client_name, peer), "color": color}
	print("CHUBZ NET: %s joined (%d/%d)" % [players[peer].name, players.size(), MAX_PLAYERS])
	roster.rpc(players)
	roster_changed.emit()
	world_state.rpc_id(peer, Navigation.world_seconds, Navigation.day_offset, Navigation.weather_seed)
	rules.rpc_id(peer, career)
	contract_state.rpc_id(peer, Contracts.packed())   # v20 station
	if host_scene == PAD:
		flight_layout.rpc_id(peer, Workshop.encode(), KryosBase.waking)
	if host_scene != "":
		enter.rpc_id(peer, host_scene)


# ---------------------------------------------------------------- client


@rpc("authority", "call_remote", "unreliable_ordered", 3)
func world_state(seconds: float, offset: float, weather_seed: int) -> void:
	if is_client():
		Navigation.world_seconds = seconds
		Navigation.day_offset = offset
		Navigation.weather_seed = weather_seed
		Navigation.sand.sample(weather_seed,seconds)


func join(code: String) -> Error:
	var target := NetCode.decode(code)
	if target.is_empty():
		_say_status("That code does not look right. It should look like ABCDE-12345.")
		return ERR_INVALID_PARAMETER
	leave("", false)
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(target[0], target[1])
	if error != OK:
		_say_status("Could not start the connection.")
		return error
	multiplayer.multiplayer_peer = peer
	mode = Mode.CLIENT
	players = {}
	_connect_deadline = CONNECT_SECONDS
	_say_status("Connecting to %s:%d ..." % target)
	return OK


func _connected() -> void:
	_connect_deadline = -1
	_short_timeout(1)
	_say_status("Connected, saying hello ...")
	hello.rpc_id(1, version, PROTOCOL, nick)


@rpc("authority", "reliable")
func rejected(reason: String) -> void:
	_failed(reason)


@rpc("authority", "reliable")
func roster(list: Dictionary) -> void:
	if is_client() and players.is_empty():
		print("CHUBZ NET: joined %s's game as %s" % [list.get(1, {}).get("name", "?"), list.get(me(), {}).get("name", nick)])
	players = list
	if is_client():
		_say_status("In the lobby. Waiting for the host to start.")
	roster_changed.emit()


## The host's design, sent right before enter(PAD), so the pad builds the same rocket.
@rpc("authority", "reliable")
func flight_layout(text: String, waking := false) -> void:
	KryosBase.waking = waking          # in the beds of the dome on Kryos (kryos_home.gd)
	flight_ready = Workshop.decode(text) and Workshop.valid()
	if not flight_ready:
		print("CHUBZ NET: the host's rocket did not load here")


@rpc("authority", "reliable")
func enter(scene: String) -> void:
	host_scene = scene
	var current := get_tree().current_scene
	var path := current.scene_file_path if current else ""
	var wait := current.get_node_or_null("FlightWait") if current else null
	if scene == HALL:
		var net := current.get_node_or_null("HallNet") if current else null
		if path != Navigation.HALL:
			Navigation.go(Navigation.HALL)
		elif net and net.process_mode == Node.PROCESS_MODE_DISABLED:
			# The host reloaded its hangar: ours is stopped (host_leaving) and its
			# net ids belong to the old one. Load a fresh hangar like the host did.
			Navigation.go(Navigation.HALL)
		elif wait:
			wait.queue_free()
	elif scene == PAD:
		# Launch, relaunch (the host reloaded the pad) or a late join mid-flight.
		if flight_ready:
			Navigation.go(Navigation.PAD)
		elif current and not wait:
			current.add_child(preload("res://scripts/net/flight_wait.gd").new())
	elif scene == FLIGHT_WAIT:
		if not wait and current:
			current.add_child(preload("res://scripts/net/flight_wait.gd").new())


## Host: its scene is closing. Loading the next one takes a moment; clients
## stop sending to the closing scene's network node meanwhile.
func _host_leaving() -> void:
	if is_host():
		_left_scene = true
		host_leaving.rpc()
		# Send it now: the next scene loads before the network is polled again.
		if multiplayer.multiplayer_peer:
			multiplayer.multiplayer_peer.poll()


@rpc("authority", "reliable")
func host_leaving() -> void:
	host_scene = ""
	var current := get_tree().current_scene
	for name in ["HallNet", "FlightNet"]:
		var node := current.get_node_or_null(name) if current else null
		if node:
			node.process_mode = Node.PROCESS_MODE_DISABLED


func _failed(reason: String) -> void:
	_connect_deadline = -1
	if online():
		leave(reason)


# ---------------------------------------------------------------- leaving


## Ends any session. With `to_menu` the game returns to the main menu and shows `reason`.
func leave(reason := "", to_menu := true) -> void:
	var was_online := online()
	if multiplayer.multiplayer_peer and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	mode = Mode.SOLO
	career = _own_career
	players = {}
	host_scene = ""
	flight_ready = false
	_outbox.clear()
	Contracts.mirror = {}
	Contracts.revision += 1
	_hello_deadline.clear()
	_connect_deadline = -1
	if reason != "":
		last_message = reason
	if was_online:
		print("CHUBZ NET: session ended. %s" % reason)
	_say_status(reason)
	roster_changed.emit()
	if was_online and to_menu:
		var current := get_tree().current_scene
		if current and current.scene_file_path != Navigation.MENU:
			Navigation.go(Navigation.MENU)


## The host's scene decides where clients are; a client leaving to the menu disconnects.
func _scene_changed() -> void:
	var current := get_tree().current_scene
	if current and current.scene_file_path==Navigation.MENU: expedition.clear()
	if not online() or not current:
		return
	var path := current.scene_file_path
	var left := _left_scene
	_left_scene = false
	if is_host() and path != Navigation.MENU:
		current.tree_exiting.connect(_host_leaving, CONNECT_ONE_SHOT)
	if path == Navigation.MENU:
		leave("" if is_host() else "You left the online game.", false)
	elif is_host() and path == Navigation.PAD:
		# Every pad load (first launch or relaunch) takes the clients along.
		host_scene = PAD
		flight_layout.rpc(Workshop.encode(), KryosBase.waking)
		enter.rpc(PAD)
	elif is_host() and path == Navigation.HALL and (host_scene != HALL or left):
		# Also hall -> hall (bench.gd reloads the hangar): clients got host_leaving.
		host_scene = HALL
		enter.rpc(HALL)
	elif is_client():
		# A client stays where the host is: the pad while the host flies, else the hangar.
		var want := Navigation.PAD if host_scene == PAD and flight_ready else Navigation.HALL
		if path != want:
			Navigation.go.call_deferred(want)

# ---------------------------------------------------------------- v20 station


## Host: the contract changed (Contracts._changed) -> every guest.
func share_contract() -> void:
	if is_host():
		send(Callable(self, "rpc").bind("contract_state", Contracts.packed()), 64)


@rpc("authority", "reliable")
func contract_state(data: Dictionary) -> void:
	Contracts.mirrored(data)


## Host -> guests: fuel pump and contract progress of the pad scene's Station node.
## Rides on this persistent node so a guest still loading the pad drops it quietly.
@rpc("authority", "unreliable_ordered")
func station_state(data: Array) -> void:
	var node := _station()
	if node:
		node.receive_state(data)


@rpc("authority", "reliable")
func station_event(kind: String, args: Array) -> void:
	if kind == "complete" and args.size() >= 3 and args[2] is Dictionary:
		Contracts.last_reward = args[2]
	if kind == "complete" and args.size() >= 2:
		Contracts.remember(String(args[0]), args[1])
	var node := _station()
	if node:
		node.receive_event(kind, args)


## v22 warp: host -> guests, the pad scene's Warp node (factor, vote, note).
@rpc("authority", "reliable")
func warp_state(data: Array) -> void:
	var scene := get_tree().current_scene
	var node := scene.get_node_or_null("Warp") if scene else null
	if node:
		node.receive_state(data)


## Career: host -> guests, what is broken and how far the repairs are.
@rpc("authority", "reliable")
func fault_state(data: Array) -> void:
	var scene := get_tree().current_scene
	var node := scene.get_node_or_null("Faults") if scene else null
	if node:
		node.receive_state(data)


## Host -> guests: progress of the running contract (scripts/flight/jobs.gd) and its news.
@rpc("authority", "unreliable_ordered")
func job_state(data: Array) -> void:
	var node := _jobs()
	if node:
		node.receive_state(data)


@rpc("authority", "reliable")
func job_event(what: String, args: Array) -> void:
	var node := _jobs()
	if node:
		node.receive_event(what, args)


func _jobs() -> Node:
	var scene := get_tree().current_scene
	return scene.get_node_or_null("Jobs") if scene else null


func _station() -> Node:
	var scene := get_tree().current_scene
	return scene.get_node_or_null("Station") if scene else null
