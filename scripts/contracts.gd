class_name Contracts
extends RefCounted
## v0.0.20: contracts picked at the hangar's contracts terminal (hall_contracts.gd).
## State lives in static variables, so it survives scene changes like the
## Workshop autoload does, and is saved to user://contracts.json.
##
## Online: the host's state is the truth. The host sends it to every guest
## (Session.contract_state) whenever it changes and when a guest joins; guests
## show the mirror and keep their own saved state untouched.

const SAVE := "user://contracts.json"
const CAREER := "user://career.json"      # career mode keeps its own book, with repairs
const SLOTS := 3
## Crate kinds a delivery needs on the ground in the station zone.
const LIST := [
	{"id": &"supply_kettle", "title": "Supply run", "station": &"kettle",
		"need": {"L": 1, "S": 1},
		"goal": "Deliver 1 L + 1 S crate to Kettle Flats Station (150 km)",
		"brief": "The Kettle Flats crew ran out of tea bags and spare bolts at the same time. Nobody is sure which crisis is worse. Fly one large and one small crate over, set them down on the pad and try not to land on the kettle.",
		"client": "Kettle Flats Station"},
	{"id": &"polar_heat", "title": "Cold feet", "station": &"polar",
		"need": {"hens": 1, "balloon": 1},
		"goal": "Deliver the hens and the balloon to Polar Cap (470 km)",
		"brief": "Nobody has worked at Polar Cap since the big storm, but somebody there still orders company. One crate of hens, which walks by day, and one weather balloon, which does not stay where you put it. Please do not ask who signs for them.",
		"client": "Polar Cap Station"},
	{"id": &"dune_water", "title": "Dry spell", "station": &"dune",
		"need": {"glass": 1, "eggs": 1},
		"goal": "Deliver the glass and the eggs to Dune Sea in one piece (400 km)",
		"brief": "A vase and two hundred eggs for a dinner at Dune Sea. The vase stands 4.5 g, the eggs stand 4, the guests stand nothing. Fly gently, land softly and do not throw anything.",
		"client": "Dune Sea Station"},
	{"id": &"ridge_radio", "title": "Radio silence", "station": &"ridge",
		"need": {"dynamite": 1, "anvil": 1},
		"goal": "Deliver the dynamite and the anvil to Ash Ridge (350 km)",
		"brief": "Ash Ridge wants a hole for the new antenna mast. The anvil is for the careful method. The dynamite is for the afternoon. It does not like to be shaken, dropped or thrown, and it takes the rocket along when it goes.",
		"client": "Ash Ridge Station"},
	{"id": &"kryos_flag", "title": "Ice breaker", "station": &"kryos",
		"need": {"L": 1, "S": 1},
		"goal": "Deliver 1 L + 1 S to the flag on Kryos",
		"brief": "There is a flag on Kryos. Nobody remembers planting it. The office wants a proper camp next to it one day, so somebody has to bring the first two crates. Kryos Express knows the way and lands beside the flag by itself.",
		"client": "Kryos Flag"},
	{"id": &"kryos_probes", "title": "Eyes on Kryos", "station": &"kryos", "map": true,
		"need": {"probes": 1},
		"goal": "Map Kryos with probes from orbit",
		"brief": "One rack, six probes. Wait in orbit of Kryos, go outside, open the bay, take one and push it where you want to see something. It flies there by itself. Push the next one another way. The computer does not need all of it to guess the rest.",
		"client": "Halfway Station"},
	{"id": &"kryos_ice", "title": "Something to drink", "station": &"kryos", "base": true, "design": "colossus",
		"need": {"scanner": 1, "drill": 3},
		"goal": "Find ice on Kryos, drill and load 3 blocks",
		"brief": "Pick one of the six places. The autopilot lands there. Walk about with the scanner until it cannot stop beeping, put a drill on every place it finds, run a cable from the rocket and wait for ice. A drill that stops wants a kick.",
		"client": "Halfway Station"},
	{"id": &"kryos_storm", "title": "After the storm", "station": &"kryos", "base": true, "storm": true, "design": "colossus",
		"need": {},
		"goal": "Get the drills running and keep them",
		"brief": "Three drills stand on Kryos and wait for their cables. Something white is coming over the horizon. Hold on to a cable, a rock or each other until it is over, put everything back up and fetch what flew away. A Puffin rides along in the vehicle bay.",
		"client": "Halfway Station"},
	{"id": &"kryos_home", "title": "Home, cold home", "station": &"kryos", "base": true, "home": true, "design": "colossus",
		"need": {},
		"goal": "Build the mast and the dome, then go inside",
		"brief": "Two boxes for Kryos: a mast that makes power and a house that makes itself. Put each on its marked place, pull the lever and run. Then a turn of the wrench, one cable, and somebody can put the kettle on.",
		"client": "Halfway Station"},
	{"id": &"kryos_town", "title": "All the comforts", "station": &"kryos", "base": true, "town": true, "design": "colossus",
		"need": {},
		"goal": "Build the lights, the melter and the shed, then fill the rocket",
		"brief": "The mast and the dome stand. Three boxes make it a place to come back to: lights round the landing place, a shed that keeps two Puffins, and a melter that eats ice and fills the rocket through a hose. Do not put anything else into the funnel. Do not put yourself into the funnel.",
		"client": "Halfway Station"},
]
## Crates count when they rest within this many metres of the station centre.
const ZONE := 800.0             # the hop autopilot may come down half a kilometre away
const IDLE := ""
const ACTIVE := "active"
const COMPLETE := "complete"

## The map of Kryos (scripts/flight/probes.gd): what one probe sees, how much is enough.
const POINTS := 720
const CAP := .309                 # cosine of 72 degrees
const ENOUGH := .8
static var _cover := {}           # {rev, share, done}

## What the last completed career contract brought: Career.reward() plus {id, title}.
static var last_reward: Dictionary = {}
## Counts accepted contracts, so a flight knows a new job from the running one.
static var takes := 0

## {"id": StringName as String, "status": "" | "active" | "complete", "done": {id: count}, "log": [...]}
static var _state: Dictionary = {}
static var _loaded := ""          # the file _state came from
## The career this machine plays when it is alone or the host, 1..SLOTS (Session keeps the choice).
static var slot := 1
static var switched := false     # another career was picked: its rocket is not on the crane yet
## Guest: the host's state as received, {} before the first update.
static var mirror: Dictionary = {}
## Bumped on every change (local or mirrored) so UIs can refresh cheaply.
static var revision: int = 0


## Creative's deliveries and the career's jobs (career_jobs.gd) in one place.
static func by_id(id: StringName) -> Dictionary:
	for c in LIST:
		if c.id == id:
			return c
	return CareerJobs.today(CareerJobs.find(id))


# ---------------------------------------------------------------- career


## What `client` has to offer in Career, easiest first, locked jobs included (see gate).
## The office hands out its flights in order, at most two at a time, then the old ones again.
static func offers(client: StringName) -> Array:
	if not Career.on():
		return []
	var fresh := []
	var again := []
	var duo := []
	for row in CareerJobs.of(client):
		if row.once and times_done(row.id) > 0:
			continue
		if client == &"office" and row.crew > 1:
			# These wait beside the exams of the office, not between them.
			if Career.level(client) >= row.level: duo.append(CareerJobs.today(row))
			continue
		if client != &"office" or times_done(row.id) > 0:
			again.append(CareerJobs.today(row))
		elif fresh.is_empty() or fresh.size() < 2 and Career.level(client) >= row.level:
			fresh.append(row)
	return fresh + duo + again


## "" when the contract can be taken now, else a short reason.
static func gate(contract: Dictionary) -> String:
	if contract.is_empty():
		return "Unknown contract"
	if active():
		return "In progress" if current().id == contract.id else "Drop the current contract first"
	return lock(contract)


## Why the career does not offer it yet, whatever runs at the moment.
static func lock(contract: Dictionary) -> String:
	if not Career.on():
		return ""
	if not contract.has("client_id"):
		return "Creative only"
	var client: StringName = contract.client_id
	var who: Dictionary = Career.CLIENTS[client]
	if contract.once and times_done(contract.id) > 0:
		return "Done"
	if client == &"office":
		var before := []
		for row in CareerJobs.of(client):
			if row.id == contract.id: break
			if row.crew < 2 and times_done(row.id) == 0: before.append(row.title)
		if contract.crew < 2 and before.size() > 1 and times_done(contract.id) == 0:
			return "First: %s" % before[0]
	elif not met(client):
		# Nobody has been there: only the first delivery is on the list at home.
		if client == &"kettle" and Career.level(&"office") < 3:
			return "Level 3 with %s" % Career.CLIENTS[&"office"].name
		if client == &"halfway" and CareerJobs.shut("courier"):
			return "Needs the parts of the Courier"
		if not client in [&"kettle", &"halfway"] and CareerJobs.shut(CareerJobs.FAR):
			return "Needs the parts of Hopper XL"
		if contract.level > 0 or contract.kind != "delivery":
			return "Meet %s first" % who.name
	if Career.level(client) < contract.level:
		return "Level %d with %s" % [contract.level, who.name]
	if contract.station == &"kryos" and CareerJobs.shut(contract.design):
		return "Needs the parts of %s" % String(contract.design).capitalize()
	var before: StringName = contract.get("after", &"")
	if before != &"" and times_done(before) == 0:
		return "First: %s" % by_id(before).title
	if contract.get("base", false) and not mapped():
		return "Map Kryos first"
	if contract.kind == "passenger" and not _vista():
		return "Needs a C-04 Vista"
	for id in contract.parts:
		if not Career.is_open(id):
			return "Needs a %s" % (load("res://data/parts/%s.tres" % id) as RocketPart).title
	if contract.crew > crew_here():
		return "Takes %s" % ["", "one", "two", "three"][contract.crew]
	return ""


## Players in this session.
static func crew_here() -> int:
	var session := _session()
	return maxi(1, session.players.size()) if session and session.online() else 1


## The Vista is open, and in flight the rocket out there has one.
static func _vista() -> bool:
	if not Career.is_open("lounge"):
		return false
	var scene := (Engine.get_main_loop() as SceneTree).current_scene
	var rocket: Variant = scene.get("rocket") if scene and scene.get("launched") != null else null
	return rocket == null or rocket.stack.entries.any(func(row): return row.id == "lounge")


# ---------------------------------------------------------------- the map of Kryos


## Directions in which a probe has looked, for the whole crew.
static func scan() -> Array:
	var list: Variant = state().get("scan", [])
	return list if list is Array else []


static func point(i: int) -> Vector3:
	var z := 1.0 - 2.0 * (i + .5) / POINTS
	var a := i * 2.399963229728653
	var r := sqrt(1.0 - z * z)
	return Vector3(cos(a) * r, sin(a) * r, z)


static func _covering() -> Dictionary:
	if _cover.get("rev", -1) != revision:
		var done := PackedByteArray()
		done.resize(POINTS)
		var n := 0
		for i in POINTS:
			var p := point(i)
			for d in scan():
				if p.dot(Vector3(d[0], d[1], d[2])) > CAP:
					done[i] = 1
					n += 1
					break
		_cover = {"rev": revision, "share": float(n) / POINTS, "done": done}
	return _cover


## Share of Kryos that is mapped, with one more look at `more` if given.
static func coverage(more := Vector3.ZERO) -> float:
	var c := _covering()
	if more == Vector3.ZERO: return c.share
	var n := 0
	for i in POINTS: n += int(c.done[i] == 0 and point(i).dot(more) > CAP)
	return c.share + float(n) / POINTS


static func covered(i: int) -> bool:
	return _covering().done[i] == 1


static func mapped() -> bool:
	return coverage() >= ENOUGH


static func add_scan(d: Vector3) -> void:
	if _client(): return
	var list: Array = _own().get("scan", [])
	list.append([snappedf(d.x, .0001), snappedf(d.y, .0001), snappedf(d.z, .0001)])
	if list.size() > 40: list = list.slice(-40)
	_own().scan = list
	_changed()


# ---------------------------------------------------------------- the base on Kryos (kryos_base.gd)


static func base() -> Dictionary:
	var b: Variant = state().get("base")
	return b if b is Dictionary and b.has("decor") else KryosBase.read(b)


## Host or Solo, in the hangar: where the base will stand. Fixed once ice was found there.
static func choose_site(id: StringName) -> String:
	if _client(): return "The host picks the place."
	if KryosRegions.site(id).is_empty(): return "Unknown place."
	var b := base()
	if b.site == String(id): return ""
	if 1 in b.found or 1 in b.drills: return "Ice was found at %s. The base stays there." % KryosBase.site().title
	_own().base = KryosBase.blank().merged({"site": String(id), "seed": randi() % 100000 + 1}, true)
	_changed()
	return ""


## Host or Solo: a change of the works on the ice.
static func set_base(b: Dictionary) -> void:
	if _client(): return
	_own().base = b
	_changed()


## Somebody of the crew has been at this client's station.
static func met(client: StringName) -> bool:
	return client == &"office" or String(client) in state().get("met", [])


static func visit(client: StringName) -> void:
	if _client() or not Career.on() or met(client):
		return
	_own().met.append(String(client))
	_changed()


static func blank() -> Dictionary:
	return {"id": "", "status": IDLE, "done": {}, "log": [], "repairs": 0,
		"money": Career.START, "rep": {}, "bill": {}, "earned": 0, "receipt": {}, "met": [], "rocket": "", "puffin": 0, "scan": [], "base": KryosBase.blank()}


## The save of the mode this machine plays (a guest writes into the host's mode).
static func book() -> String:
	var session := _session()
	return slot_file(slot) if session and session.career else SAVE


static func slot_file(n: int) -> String:
	return CAREER if n <= 1 else "user://career_%d.json" % n


static func pick_slot(n: int) -> void:
	if _client():
		return
	switched = switched or n != slot
	slot = clampi(n, 1, SLOTS)
	_loaded = ""
	last_reward = {}
	_changed()


## What the menu shows: {money, jobs, id}, {} for a career that has not begun.
static func peek(n: int) -> Dictionary:
	var data := _read(slot_file(n))
	if data.is_empty() or data.get("rep", {}).is_empty() and data.get("bill", {}).is_empty() and data.get("rocket", "") == "" and int(data.get("repairs", 0)) == 0:
		return {}
	var jobs := 0
	if data.get("done") is Dictionary:
		for id in data.done: jobs += int(data.done[id])
	return {"money": int(data.get("money", Career.START)), "jobs": jobs}


static func erase_slot(n: int) -> void:
	if _client():
		return
	for path in [slot_file(n), slot_file(n) + ".bak"]:
		if FileAccess.file_exists(path): DirAccess.remove_absolute(path)
	if n == slot:
		switched = true
		_loaded = ""
		last_reward = {}
		_changed()


## The save, or the copy made when it was last read well.
static func _read(path: String) -> Dictionary:
	for file in [path, path + ".bak"]:
		if FileAccess.file_exists(file):
			var parser := JSON.new()
			if parser.parse(FileAccess.get_file_as_string(file)) == OK and parser.data is Dictionary:
				return parser.data
	return {}


## Career: the crew finished a repair.
static func repaired() -> void:
	var s := _own()
	s.repairs = int(s.get("repairs", 0)) + 1
	save()


static func _own() -> Dictionary:
	if _loaded != book():
		_loaded = book()
		_state = blank()
		var data := _read(_loaded)
		if not data.is_empty():
			var copy := FileAccess.open(_loaded + ".bak", FileAccess.WRITE)
			if copy: copy.store_string(JSON.stringify(data, "\t"))
			for key in ["id", "status"]:
				if data.get(key) is String:
					_state[key] = data[key]
			if data.get("done") is Dictionary:
				_state.done = data.done
			if data.get("log") is Array:
				_state.log = data.log
			_state.repairs = int(data.get("repairs", 0))
			_state.money = int(data.get("money", Career.START))
			_state.earned = int(data.get("earned", 0))
			for key in ["rep", "bill", "receipt"]:
				if data.get(key) is Dictionary: _state[key] = data[key]
			if data.get("met") is Array:
				_state.met = data.met
			_state.puffin = Career.puffin_count(data.get("puffin"))
			if data.get("scan") is Array:
				_state.scan = data.scan.filter(func(d): return d is Array and d.size() == 3 and d.all(func(v): return v is float or v is int))
			_state.base = KryosBase.read(data.get("base"))
			if data.get("rocket") is String:
				_state.rocket = data.rocket
			# Careers before v0.0.39 flew Creative's contracts.
			if _loaded != SAVE and LIST.any(func(c): return String(c.id) == _state.id):
				_state.id = ""
			if _state.status not in [ACTIVE, COMPLETE] or by_id(StringName(_state.id)).is_empty():
				_state.id = ""
				_state.status = IDLE
	return _state


## The state everybody on this machine sees: the host's mirror on a guest.
static func state() -> Dictionary:
	if _client():
		if mirror.is_empty():
			return {"id": "", "status": IDLE, "done": {}, "log": []}
		return mirror
	return _own()


static func _client() -> bool:
	var session := _session()
	return session != null and session.is_client()


static func _session() -> Node:
	var loop := Engine.get_main_loop() as SceneTree
	return loop.root.get_node_or_null("Session") if loop else null


## The contract being flown (accepted or just completed), or {}.
static func current() -> Dictionary:
	var s := state()
	return by_id(StringName(s.id)) if s.status != IDLE else {}


static func status() -> String:
	return state().status


static func active() -> bool:
	return status() == ACTIVE


static func hopper_design() -> String:
	if active() and current().get("design", "") != "":
		return "res://data/%s.json" % current().design
	if active() and current().station == &"kryos":
		return "res://data/kryos_express.json"
	if active() and current().station != &"kettle":
		return "res://data/hopper_xl.json"
	return "res://data/hopper.json"


static func times_done(id: StringName) -> int:
	return int(state().done.get(String(id), 0))


## Solo or host only. Returns "" or the reason it was refused.
static func accept(id: StringName) -> String:
	if _client():
		return "The host picks the contract."
	if active() and current().id != id:
		return "Drop the current contract first."
	if by_id(id).is_empty() or not Career.on() and by_id(id).has("client_id"):
		return "Unknown contract."
	if not active():
		var why := gate(by_id(id))
		if why != "":
			return why
		takes += 1
		# Creative starts the map over, a career has one.
		if by_id(id).get("map", false) and not Career.on(): _own().scan = []
		if by_id(id).get("base", false):
			var b: Dictionary = base().duplicate(true)
			if by_id(id).get("home", false):
				b.merge({"found": [1,1,1], "drills": [1,1,1]}, true)
				if not Career.on(): b.merge({"mast": 0, "dome": 0, "wires": [-2,-2,-2], "ship": {}, "melt": 0, "shed": 0, "lights": 0, "tank": 0.0, "sleds": 0, "gift": 0}, true)
			elif by_id(id).get("town", false):
				b.merge({"found": [1,1,1], "drills": [1,1,1], "filled": 0}, true)
				if not Career.on():
					if b.mast != 2 or b.dome != 2: b.merge({"mast": 2, "dome": 2, "wires": [3,3,3], "ship": {}}, true)
					b.merge({"melt": 0, "shed": 0, "lights": 0, "tank": 0.0, "sleds": 0, "gift": 0}, true)
			elif by_id(id).get("storm", false):       # it starts with three drills, whatever was there
				b.merge({"found": [1,1,1], "drills": [1,1,1]}, true)
			elif not Career.on(): b.merge({"found": [0,0,0], "drills": [0,0,0], "out": 0, "seed": randi() % 100000 + 1, "mast": 0, "dome": 0, "wires": [-2,-2,-2], "ship": {}, "melt": 0, "shed": 0, "lights": 0, "tank": 0.0, "sleds": 0, "gift": 0}, true)
			b.merge({"hurt": [0,0,0], "lost": [], "storm": 0}, true)
			_own().base = b
	var s := _own()
	s.id = String(id)
	s.status = ACTIVE
	_changed()
	return ""


static func decline() -> String:
	if _client():
		return "The host picks the contract."
	var s := _own()
	s.id = ""
	s.status = IDLE
	_changed()
	return ""


## Solo or host: the delivery happened. Records it and tells the guests.
static func complete(crew: Array, quality := 1.0, friends := 0) -> void:
	if _client() or not active():
		return
	var s := _own()
	if Career.on():
		var c := current()
		last_reward = Career.reward(c, quality, friends)
		last_reward.merge({"id": c.id, "title": c.title})
	s.status = COMPLETE
	s.done[s.id] = int(s.done.get(s.id, 0)) + 1
	_record(s, s.id, crew)
	_changed()


## Profile log line (host, Solo and every guest keeps its own history).
static func _record(s: Dictionary, id: String, crew: Array) -> void:
	s.log.append({"id": id, "time": Time.get_datetime_string_from_system(), "crew": crew})
	while s.log.size() > 50:
		s.log.pop_front()
	print("CHUBZ CONTRACT COMPLETE %s crew %s" % [id, ", ".join(crew)])


## Guest: the host announced a completed delivery; keep it in our own history.
static func remember(id: String, crew: Array) -> void:
	var s := _own()
	_record(s, id, crew)
	save()


static func _changed() -> void:
	revision += 1
	save()
	var session := _session()
	if session and session.is_host():
		session.share_contract()


## Guest: the host's state arrived.
static func mirrored(data: Dictionary) -> void:
	mirror = {"id": String(data.get("id", "")), "status": String(data.get("status", IDLE)),
		"done": data.get("done", {}) if data.get("done") is Dictionary else {}, "log": [],
		"met": data.get("met", []) if data.get("met") is Array else [],
		"money": int(data.get("money", Career.START)), "rep": data.get("rep", {}) if data.get("rep") is Dictionary else {},
		"puffin": Career.puffin_count(data.get("puffin")), "scan": data.get("scan", []) if data.get("scan") is Array else [], "base": KryosBase.read(data.get("base"))}
	revision += 1


## What goes over the network (no history).
static func packed() -> Dictionary:
	var s := _own()
	return {"id": s.id, "status": s.status, "done": s.done, "money": s.money, "rep": s.rep, "met": s.met, "puffin": s.get("puffin", 0), "scan": s.get("scan", []), "base": s.get("base", KryosBase.blank())}


static func save() -> void:
	var text := JSON.stringify(_own(), "\t")
	# Written beside the old one first, so a crash halfway cannot spoil a career.
	var file := FileAccess.open(book() + ".new", FileAccess.WRITE)
	if file:
		file.store_string(text)
		file.close()
		DirAccess.rename_absolute(book() + ".new", book())


## Test hook: forget everything (memory and file).
static func reset() -> void:
	_state = blank()
	_loaded = book()
	mirror = {}
	last_reward = {}
	revision += 1
	save()


## One HUD line, "" without a contract.
static func objective() -> String:
	var c := current()
	if c.is_empty():
		return ""
	if status() == COMPLETE:
		return "%s  ·  %s" % [c.title.to_upper(), "DELIVERED" if c.get("kind", "delivery") == "delivery" else "DONE"]
	return "%s  ·  %s" % [c.title.to_upper(), c.goal]
