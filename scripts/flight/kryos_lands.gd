class_name KryosLands
extends RefCounted
## What the ice plain east of the flag holds (v0.0.44): a valley of geysers, a frozen lake, fields of
## crystals, a crack nobody has measured and the hut of whoever came first. Shapes only, called
## from Terrain.frost() on every thread; kryos_field.gd puts the things on it.
##
## Metres from the flag: x = up x (0,1,0), y = x-axis x up. The flag and 450 m around it stay as they
## were, the Express lands there by itself.

const R := 75000.0
const UP := Vector3(-.496619,.074692,.864749)      # Stations.FLAG.dir
const NEAR := .99825                  # cosine of the farthest thing, 4.4 km
const LAKE := Vector2(2250,300)
const LAKE_R := 460.0
const LAKE_LEVEL := 35.0
const VALLEY := Vector2(1050,1080)
const VALLEY_AXIS := Vector2(.86,.51)
const VALLEY_SIZE := Vector2(560,210)
const VALLEY_DEEP := 16.0
## Geysers: place, how high they throw (m/s), seconds between two eruptions.
const VENTS := [[Vector2(700,900),15.0,19.0],[Vector2(790,1010),10.0,11.0],[Vector2(880,940),13.0,16.0],[Vector2(930,1090),21.0,31.0],
	[Vector2(1010,1010),11.0,12.0],[Vector2(1060,1160),16.0,21.0],[Vector2(1120,1060),27.0,43.0],[Vector2(1190,1190),12.0,13.0],
	[Vector2(1230,1090),15.0,18.0],[Vector2(1300,1240),19.0,27.0],[Vector2(1390,1200),11.0,12.5],[Vector2(1440,1330),14.0,17.0]]
const CRYSTALS := Vector2(1350,-1450)
const CRYSTALS_R := 470.0
const HUT := Vector2(2790,-880)
const HUT_LEVEL := 46.0
const DEPTH := 165.0
const WALL := 36.0                    # m from the rim to the foot
const SOUTH := -2750.0
const NORTH := 1950.0
const LEAP := -230.0                  # y of the narrows with a ramp on either side
const RAMP := 52.0

static var X := UP.normalized().cross(Vector3.UP).normalized()
static var Y := X.cross(UP.normalized())


static func spot(n: Vector3) -> Vector2:
	return Vector2(n.dot(X),n.dot(Y))*R/maxf(n.dot(UP),.1)


static func dir(q: Vector2) -> Vector3:
	return (UP.normalized()+(X*q.x+Y*q.y)/R).normalized()


## Middle and half width of the crack at `y`.
static func crack(y: float) -> Vector2:
	var narrow := exp(-pow((y-LEAP)/170.0,2.0))
	var wide := 92.0+34.0*sin(y/610.0+.7)+13.0*sin(y/97.0)+6.0*sin(y/31.0+1.0)
	return Vector2(3300.0+150.0*sin(y/560.0)+58.0*sin(y/187.0+1.0)*(1.0-narrow)+17.0*sin(y/58.0)*(1.0-narrow),lerpf(wide,54.0,narrow))


## 0 at the ends, 1 where it has its full depth: sheer in the north, a long way out in the south.
static func openness(y: float) -> float:
	return clampf((y-SOUTH)/980.0,0.0,1.0)*smoothstep(NORTH,NORTH-130.0,y)


static func lake_rim(angle: float) -> float:
	return LAKE_R*(1.0+.09*sin(3.0*angle+1.0)+.05*sin(7.0*angle)+.02*sin(17.0*angle))


static func on_lake(n: Vector3) -> bool:
	if n.dot(UP)<NEAR: return false
	var d := spot(n)-LAKE
	return d.length()<lake_rim(d.angle())


static func shape(n: Vector3, e: float) -> float:
	var q := spot(n)
	var out := e
	# The lake: dead level, whatever the plain does.
	var d := q-LAKE
	var far := d.length()
	if far<LAKE_R*1.6:
		var rim := lake_rim(d.angle())
		out = lerpf(out,LAKE_LEVEL,smoothstep(rim*1.26,rim,far))
	# The valley, and a low cone of sinter round every vent.
	d = q-VALLEY
	var along := d.dot(VALLEY_AXIS)/VALLEY_SIZE.x
	var across := d.dot(Vector2(-VALLEY_AXIS.y,VALLEY_AXIS.x))/VALLEY_SIZE.y
	var bowl := sqrt(along*along+across*across)
	if bowl<1.5:
		out -= VALLEY_DEEP*smoothstep(1.0,.62,bowl)
		out += 5.0*exp(-pow((bowl-1.12)/.14,2.0))
		for v in VENTS:
			var s: float = q.distance_squared_to(v[0])
			if s<2500.0: out += 3.6*exp(-s/150.0)-1.6*exp(-s/9.0)
	# Hummocks between the crystals.
	far = q.distance_to(CRYSTALS)
	if far<CRYSTALS_R*1.2:
		var w := smoothstep(CRYSTALS_R*1.2,CRYSTALS_R*.7,far)
		out += w*(4.5*sin(q.x/43.0+1.3*sin(q.y/71.0))*sin(q.y/39.0)+7.0*pow(maxf(0.0,sin(q.x/118.0)*sin(q.y/131.0)),2.0))
	far = q.distance_to(HUT)
	if far<90.0: out = lerpf(out,HUT_LEVEL,smoothstep(80.0,30.0,far))
	if q.x>2900.0 and q.x<3800.0 and q.y>SOUTH and q.y<NORTH:
		var c := crack(q.y)
		var side := absf(q.x-c.x)
		var k := openness(q.y)
		if side<c.y:
			var u := clampf((c.y-side)/WALL,0.0,1.0)
			# Two drops with a ledge between them.
			var fall := .46*minf(u/.40,1.0)+.03*clampf((u-.40)/.16,0.0,1.0)+.51*clampf((u-.56)/.44,0.0,1.0)
			out -= DEPTH*k*fall
			if u>=1.0: out += 3.0*sin(q.y/23.0)*sin(q.x/17.0)
		elif side<c.y+RAMP and absf(q.y-LEAP)<22.0:
			out += 9.5*pow(1.0-(side-c.y)/RAMP,1.7)*smoothstep(22.0,12.0,absf(q.y-LEAP))
		elif side<c.y+26.0:
			out += 2.2*k*(1.0-(side-c.y)/26.0)*sin(q.y/47.0)
	return out
