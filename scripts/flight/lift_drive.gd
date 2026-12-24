extends RefCounted
## How the pad lift's deck moves: ramps up, brakes for the next stop and lands on it softly.
## boarding.gd owns the height, this owns the speed. Host and Solo step(), clients follow().

const TOP := 6.0             # m/s, the old deck crawled at 2.7
const PUSH := 14.0           # m/s² getting under way
const RAMP := .12            # seconds until the full push
const BRAKE := 13.0
const SOFT := 10.0           # last centimetres: speed is this times the distance left
const TAIL := BRAKE/(SOFT*SOFT)*.5   # how much longer that makes the way to a stand
const CREEP := .10
const CATCH := .30           # let go this close before a stop and the deck still docks there
const STIFF := 9.0           # follow(): how fast a client closes in, 1/s

var speed := 0.0
var way := 0.0               # seconds since the start
var docked := false          # the last step ended exactly on a stop


func halt() -> void:
	speed = 0.0
	way = 0.0


## The next stop beyond `height` in direction `d`.
static func ahead(height: float, d: float, stops: Array) -> float:
	var best := INF
	for stop in stops:
		var gap: float = (stop-height)*d
		if gap>.0005: best = minf(best,gap)
	return height+best*d


## One tick: `motion` -1..1 is what the riders ask for, `stops` every height worth docking at,
## the ends of the mast included. Returns the new height.
func step(height: float, motion: float, stops: Array, dt: float) -> float:
	docked = false
	var d := signf(speed) if speed!=0 else signf(motion)
	if d==0:
		way = 0.0
		return height
	var want: float = maxf(0,motion*d)*TOP                 # 0 when released or asked to turn round
	var stop := ahead(height,d,stops)
	var gap := absf(stop-height)
	if gap==INF:                                            # already at the end
		halt()
		return height
	var pace := absf(speed)
	if want==0 and gap>pace*pace/(2*BRAKE)+TAIL+CATCH:
		pace = maxf(0,pace-BRAKE*dt)
		if pace==0:
			halt()
			return height
	else:
		if want==0: want = TOP                              # coast on into the stop ahead
		way += dt
		pace = minf(pace+PUSH*clampf(way/RAMP,.25,1)*dt,want) if pace<want and motion*d>0 else maxf(want,pace-BRAKE*dt) if pace>want else pace
		pace = clampf(approach(gap),CREEP,maxf(pace,CREEP))
	if pace*dt>=gap-.001:                                   # ahead() overlooks a stop closer than that
		halt()
		docked = true
		return stop
	speed = pace*d
	return height+speed*dt


## Fastest allowed this far before a stop.
static func approach(gap: float) -> float:
	return SOFT*gap if gap<TAIL*2 else sqrt(2*BRAKE*(gap-TAIL))


## A client's deck: a critically damped spring to where the host's deck is by now. `goal` and
## `rate` are the host's last word, `age` seconds old; it is played on, braking for the next stop.
func follow(height: float, goal: float, rate: float, age: float, stops: Array, dt: float) -> float:
	var there := goal
	var d := signf(rate)
	var stop := goal
	if rate!=0:
		stop = ahead(goal,d,stops)
		var pace := absf(rate)
		var left := minf(age,.2)
		while left>0:
			var bit := minf(left,dt)
			var gap := absf(stop-there)
			pace = minf(pace,maxf(approach(gap),CREEP))
			if pace*bit>=gap:
				there = stop
				pace = 0
				break
			there += pace*d*bit
			left -= bit
		rate = pace*d
	if rate==0 and absf(there-height)<.0008 and absf(speed)<.03:
		halt()
		return there
	var off := height+rate*dt-there                          # both at the start of the tick
	var pull := (speed-rate+STIFF*off)*dt
	var fade := exp(-STIFF*dt)
	speed = rate+(speed-rate-STIFF*pull)*fade
	var next := there+(off+pull)*fade
	# Never faster than the host would be this close to the stop, so never through it.
	var way_left := stop-height
	var most := maxf(approach(absf(way_left)),CREEP)
	if (next-height)*way_left>0 and absf(next-height)>most*dt:
		speed = signf(way_left)*most
		next = height+signf(way_left)*minf(most*dt,absf(way_left))
	return next
