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
## Crate kinds a delivery needs on the ground in the station zone.
const LIST := [
	{"id": &"supply_kettle", "title": "Supply run", "station": &"kettle",
		"need": {"L": 1, "S": 1},
		"goal": "Deliver 1 L + 1 S crate to Kettle Flats Station (150 km)",
		"brief": "The Kettle Flats crew ran out of tea bags and spare bolts at the same time. Nobody is sure which crisis is worse. Fly one large and one small crate over, set them down on the pad and try not to land on the kettle.",
		"client": "Kettle Flats Station"},
	{"id": &"polar_heat", "title": "Cold feet", "station": &"polar",
		"need": {"L": 1, "S": 1},
		"goal": "Deliver 1 L + 1 S to Polar Cap (470 km)",
		"brief": "Nobody has worked at Polar Cap since the big storm, but the station still orders heated boots every month. Boots in the large crate, batteries in the small one. Please do not ask who signs for them.",
		"client": "Polar Cap Station"},
	{"id": &"dune_water", "title": "Dry spell", "station": &"dune",
		"need": {"L": 1, "S": 1},
		"goal": "Deliver 1 L + 1 S to Dune Sea (400 km)",
		"brief": "The water recycler at Dune Sea keeps dispensing sand. Bring the replacement filters and a crate of emergency lemonade.",
		"client": "Dune Sea Station"},
	{"id": &"ridge_radio", "title": "Radio silence", "station": &"ridge",
		"need": {"L": 1, "S": 1},
		"goal": "Deliver 1 L + 1 S to Ash Ridge (350 km)",
		"brief": "Ash Ridge lost its antenna in a storm. Take a new mast and the mounting kit up to the mountain station. The crew is tired of shouting.",
		"client": "Ash Ridge Station"},
	{"id": &"kryos_flag", "title": "Ice breaker", "station": &"kryos",
		"need": {"L": 1, "S": 1},
		"goal": "Deliver 1 L + 1 S to the flag on Kryos",
		"brief": "There is a flag on Kryos. Nobody remembers planting it. The office wants a proper camp next to it one day, so somebody has to bring the first two crates. Kryos Express knows the way and lands beside the flag by itself.",
		"client": "Kryos Flag"},
]
## Crates count when they rest within this many metres of the station centre.
const ZONE := 120.0
const IDLE := ""
const ACTIVE := "active"
const COMPLETE := "complete"

## {"id": StringName as String, "status": "" | "active" | "complete", "done": {id: count}, "log": [...]}
static var _state: Dictionary = {}
static var _loaded := ""          # the file _state came from
## Guest: the host's state as received, {} before the first update.
static var mirror: Dictionary = {}
## Bumped on every change (local or mirrored) so UIs can refresh cheaply.
static var revision: int = 0


static func by_id(id: StringName) -> Dictionary:
	for c in LIST:
		if c.id == id:
			return c
	return {}


static func blank() -> Dictionary:
	return {"id": "", "status": IDLE, "done": {}, "log": [], "repairs": 0}


## The save of the mode this machine plays (a guest writes into the host's mode).
static func book() -> String:
	var session := _session()
	return CAREER if session and session.career else SAVE


## Career: the crew finished a repair.
static func repaired() -> void:
	var s := _own()
	s.repairs = int(s.get("repairs", 0)) + 1
	save()


static func _own() -> Dictionary:
	if _loaded != book():
		_loaded = book()
		_state = blank()
		if FileAccess.file_exists(_loaded):
			var data = JSON.parse_string(FileAccess.get_file_as_string(_loaded))
			if data is Dictionary:
				for key in ["id", "status"]:
					if data.get(key) is String:
						_state[key] = data[key]
				if data.get("done") is Dictionary:
					_state.done = data.done
				if data.get("log") is Array:
					_state.log = data.log
				_state.repairs = int(data.get("repairs", 0))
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
	if by_id(id).is_empty():
		return "Unknown contract."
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
static func complete(crew: Array) -> void:
	if _client() or not active():
		return
	var s := _own()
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
		"done": data.get("done", {}) if data.get("done") is Dictionary else {}, "log": []}
	revision += 1


## What goes over the network (no history).
static func packed() -> Dictionary:
	var s := _own()
	return {"id": s.id, "status": s.status, "done": s.done}


static func save() -> void:
	var file := FileAccess.open(book(), FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(_own(), "\t"))


## Test hook: forget everything (memory and file).
static func reset() -> void:
	_state = blank()
	_loaded = book()
	mirror = {}
	revision += 1
	save()


## One HUD line, "" without a contract.
static func objective() -> String:
	var c := current()
	if c.is_empty():
		return ""
	if status() == COMPLETE:
		return "%s  ·  DELIVERED" % c.title.to_upper()
	return "%s  ·  %s" % [c.title.to_upper(), c.goal]
