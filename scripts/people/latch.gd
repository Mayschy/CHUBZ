extends Node
## The resident of Halfway Station, a part of people.gd. The others stand on the ground and are
## built by it; this one lives in the cabin of the station's model (orbital_model.gd) and is met
## through the glass: from any seat of a docked ship, or on the cable near the window.
##
## Every machine watches its own flight.orbital, which knows the state on guests too, so nothing
## here is sent over the network.

const ID := &"halfway"
const REACH := 6.5            # m from the window on the cable
const RADIO := 400.0          # m: heard in the headset
const HARD := 14.0            # m/s at which the station caught the ship: worth a remark
const DULL := 45.0            # s between two remarks to a docked crew that says nothing

var people: Node
var flight: Node
var fast := 0.0               # m/s, last seen before the pull began
var hard := false
var quiet := 0.0
var _state := 0
var _line := false
var _from := INF              # m to the port at the last look
var _span := 0.0


func figure() -> Node3D:
	return flight.orbital.model.resident


## Somebody is close enough to be worth a word: also puts Latch on the list of people.gd.
func survey() -> bool:
	var o = flight.orbital
	var close: bool = o.visible and o.gap()<RADIO
	if close and not people.crew.has(ID):
		people.crew[ID] = {"figure":figure(),"cabin":true,"station":ID,"away":0.,"mood":0.}
	elif not close and people.crew.has(ID):
		if people.talk.client==ID: people.talk.close()
		people.crew.erase(ID)
	if close: people.crew[ID].away = window()
	return close


## m from the local Chubz to the glass of a docked ship. Reckoned in the ship, from the port on:
## the ship and the station move 24 m a tick and not in the same moment.
func window() -> float:
	var o = flight.orbital
	var b = flight.boarding
	var ship: RocketBody = flight.rocket
	var port: Vector3 = o.face(ship)
	var glass: Vector3 = port+ship.global_basis.inverse()*(o.global_basis*o.Model.WINDOW)
	return glass.distance_to(ship.to_local(b.player.global_position) if b.outside and is_instance_valid(b.player) else port)


## Close enough to talk, whatever else is going on.
func within() -> bool:
	var o = flight.orbital
	var b = flight.boarding
	if not o.docked() or not people.crew.has(ID) or flight.rocket.broken: return false
	return window()<REACH if b.outside else b.seat!="" and b.seat_body()==flight.rocket


## E is free: no hatch, handrail or repair wants it. In the jump seat it is the way in, if
## there is one. From the
## seats inside it would be the way out to the jump seat: at the port talking goes first.
func addressed() -> bool:
	if not within() or people.talk.client!=&"" or Navigation.page!="" or flight.chart.visible or flight.mission.open or flight.social.wheel: return false
	if flight.faults and not flight.faults.job.is_empty(): return false
	var b = flight.boarding
	if b.outside: return b.eva.active and not b.eva.held and not b.eva.winding and not b.eva.near(b.player)
	if flight.cabin and flight.cabin.walking(): return false
	return b.seat!="chair" or flight.chairs.way_in()<0 and not flight.chairs.pilot_out()


## The greeting that fits this visit, "" for the usual ones.
func moment() -> String:
	if hard:
		hard = false
		return "hard"
	return ""


func _physics_process(dt: float) -> void:
	var o = flight.orbital
	if not is_instance_valid(flight.rocket): return
	_clock_in(dt)
	if o.state!=_state:
		var before := _state
		_state = o.state
		match _state:
			o.PULLED:
				hard = fast>HARD
				_say("pull")
			o.DOCKED:
				if before!=o.FREE:                  # a guest who joins finds it docked already
					figure().wave(3.2)
					_say("hard" if hard else "landed")
				quiet = 0.
			o.LEAVING:
				if people.talk.client==ID: people.talk.close()
				_say("leave")
	if o.line and not _line: _say("line")
	_line = o.line
	if _state!=o.DOCKED or people.talking(): quiet = 0.
	else:
		quiet += dt
		if quiet>DULL:
			quiet = 0.
			if randf()<.5: _say("waiting" if waiting() else "idle")


## How fast the ship comes, from the distance itself: the same on the host and on guests.
func _clock_in(dt: float) -> void:
	var o = flight.orbital
	if o.state!=o.FREE or not o.visible:
		_span = 0.
		_from = INF
		return
	_span += dt
	if _span<.2: return
	var gap: float = o.gap()
	fast = (_from-gap)/_span if _from<RADIO else 0.
	_from = gap
	_span = 0.


static func waiting() -> bool:
	return Career.on() and Contracts.active() and Contracts.current().get("client_id",&"")==ID


func _say(what: String) -> void:
	survey()
	people.say(ID,what)


## Talking from a seat: the flight keys belong to the window until they are let go.
func _process(dt: float) -> void:
	if people.talk.client==ID and not flight.boarding.outside: flight.hands_off = true
	if people.crew.has(ID):
		var c: Dictionary = people.crew[ID]
		c.mood -= dt
		if c.mood<=0. and figure().cheering<=0.: figure().mood = "IDLE"
