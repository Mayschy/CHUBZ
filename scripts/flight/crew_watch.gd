extends Node
## v0.0.40: a rocket may leave without somebody. When it gets too far from them the flight is
## over: CREW LOST, and everybody is back on the pad. The world of every machine follows the
## rocket (world.gd), so nobody can be left alone far away from it.

const LOST := 2500.0          # m between the rocket and a Chubz without a seat on it
const GRACE := 5.0            # s the news is on screen

var flight
var lost := 0                 # peer
var left := 0.0
var far := {}                 # peer -> m, for the crew list and tests


func _physics_process(dt: float) -> void:
	if lost:
		left -= dt/maxf(1.,Engine.time_scale)
		if left<=0. and not Session.is_client():
			left = INF
			Navigation.go(Navigation.PAD)
		return
	if not flight.net or not flight.net.authority() or not flight.launched or flight.rocket.broken: return
	far.clear()
	if flight.rocket.on_ground: return
	for peer in Session.players:
		var metres := gap(peer)
		if metres<=0.: continue
		far[peer] = metres
		if metres>LOST:
			leave(peer,metres)
			return


## Metres between the rocket and this player, 0 for whoever is on it.
func gap(peer: int) -> float:
	var net = flight.net
	if net.eva_crew.has(peer): return 0.
	if net.outside_of.get(peer,false):
		var at: Variant = null
		if peer==Session.me():
			if is_instance_valid(flight.boarding.player): at = flight.boarding.player.global_position
		elif net.places.has(peer): at = flight.world.local(net.places[peer])
		return flight.rocket.global_position.distance_to(at) if at!=null else 0.
	var uid: int = net.my_seat_of(peer)
	if uid<0: return 0.
	var body: RocketBody = net.seat_body(uid)
	if body==flight.rocket or not is_instance_valid(body): return 0.
	return flight.rocket.global_position.distance_to(body.global_position)


func leave(peer: int, metres: float) -> void:
	Career.spare()
	flight.pilot.mode = ""
	flight.throttle_command = 0.
	flight.jobs.news("crew_lost",[peer,metres])


## Every machine.
func show(peer: int, metres: float) -> void:
	lost = peer
	left = GRACE
	flight.finished = true
	flight.success = false
	flight.mission.report("CREW LOST")
	var who := Session.player_name(peer) if peer!=Session.me() else "You"
	flight.station.plate("CREW LOST","%s stayed %.1f km behind. Back to the pad, all of you." % [who,metres/1000.] if peer!=Session.me() else "The rocket left without you. It is on its way back, and so are you.",true)
	if Navigation.sound: Navigation.sound.alarm(true)
