class_name KryosRegions
extends RefCounted
## Six countries cover Kryos (v0.0.44.5), one round every place where the base may stand one day.
## Their middles are the ends of three axes; the flag stands where three of them meet and keeps its
## own plain (kryos_lands.gd). Heights only, called from Terrain.frost() on every thread. The same
## borders are in kryos_regions.gdshaderinc for the ground, the globe in the sky and the map.

const A := Vector3(0.4114887,-0.0618883,0.9093112)
const B := Vector3(-0.5306622,0.7948717,0.2942389)
const C := Vector3(-0.7409957,-0.6036131,0.2942389)
const FLAG := Vector3(-0.4966190,0.0746920,0.8647489)
const PURE := .99731          # cosine: nothing changes within 5.5 km of the flag
const BLEND := .98262         # .. and everything from 14 km on

## `flat`, `edge`: level ground up to here and back to the country's own shape there, in metres.
## `up`: height of the site. `good`, `bad`: what the base will gain and suffer there.
const LIST := [
	{"id":&"summit","title":"The Crown","land":"Crown Mountains","dir":A,"up":1240.0,"flat":150.0,"edge":2300.0,"good":"Light almost all day","bad":"Storms hit harder","text":"Highest seat in the house. Hold on to it."},
	{"id":&"glass","title":"Glass Island","land":"Glass Sea","dir":B,"up":34.0,"flat":120.0,"edge":300.0,"good":"All the ice you can melt","bad":"Nothing stops sliding","text":"A sea that froze in one afternoon. Nobody saw it, everybody has a theory."},
	{"id":&"plain","title":"Quiet Plain","land":"Quiet Plain","dir":C,"up":47.0,"flat":260.0,"edge":900.0,"good":"Easy landings, easy driving","bad":"Nothing of its own","text":"Nothing here. That is the point."},
	{"id":&"caves","title":"Hollow Ice","land":"Hollow Land","dir":-A,"up":50.0,"flat":120.0,"edge":330.0,"good":"No storm gets in","bad":"Dark","text":"The ice is hollow. Somebody left the light on again."},
	{"id":&"steam","title":"Steam Basin","land":"Boiling Flats","dir":-B,"up":52.0,"flat":130.0,"edge":520.0,"good":"Heat for free","bad":"The ground jumps","text":"Warm feet, for once. Mind the timetable."},
	{"id":&"violet","title":"Violet Grove","land":"Violet Reach","dir":-C,"up":58.0,"flat":120.0,"edge":420.0,"good":"Rare crystals next door","bad":"Tight landing spot","text":"Everything here is worth something. Do not park on it."}]


## Geysers round Steam Basin: metres from the middle, how high they throw (m/s), seconds between two.
const VENTS := [[Vector2(175,40),22.0,33.0],[Vector2(210,-120),12.0,14.0],[Vector2(120,190),15.0,19.0],[Vector2(-30,235),29.0,47.0],
	[Vector2(-180,130),13.0,15.0],[Vector2(-260,20),18.0,25.0],[Vector2(-190,-140),11.0,12.0],[Vector2(-60,-230),24.0,37.0],
	[Vector2(90,-290),14.0,17.0],[Vector2(330,90),17.0,23.0],[Vector2(-350,-190),20.0,29.0],[Vector2(250,330),16.0,21.0]]
const SCATTERED := 46000       # single things all over Kryos, 1.2 km apart


## East and north of a small map round `up`, for metres on the ground.
static func frame(up: Vector3) -> Basis:
	var x := up.cross(Vector3.UP).normalized()
	return Basis(x,up,x.cross(up))


static func spot(f: Basis, n: Vector3) -> Vector2:
	return Vector2(n.dot(f.x),n.dot(f.z))*75000.0/maxf(n.dot(f.y),.1)


static func dir(f: Basis, q: Vector2) -> Vector3:
	return (f.y+(f.x*q.x+f.z*q.y)/75000.0).normalized()


## The i-th of the scattered places (a spiral over the globe).
static func scattered(i: int) -> Vector3:
	var z := 1.0-2.0*(i+.5)/SCATTERED
	var a := i*2.399963229728653
	var r := sqrt(1.0-z*z)
	return Vector3(cos(a)*r,sin(a)*r,z)


## Bare ice under the feet: the lake by the flag and the level of the Glass Sea.
static func slippery(n: Vector3) -> bool:
	if KryosLands.on_lake(n): return true
	return weights(n)[1]>.7 and Terrain.frost(n)<29.2


static func site(id: StringName) -> Dictionary:
	for row in LIST:
		if row.id==id: return row
	return {}


## Share of the six countries at `n`, in the order of LIST. All zero round the flag.
static func weights(n: Vector3) -> PackedFloat32Array:
	var out := PackedFloat32Array([0,0,0,0,0,0])
	var most := 1.0-smoothstep(BLEND,PURE,n.dot(FLAG))
	if most<=0.0: return out
	# Borders wander in two sizes.
	var m := n+Vector3(sin(n.y*7.0+2.0*sin(n.z*5.0)),sin(n.z*8.0+2.0*sin(n.x*6.0)),sin(n.x*7.5+2.0*sin(n.y*5.5)))*.085
	m += Vector3(sin(n.z*31.0+n.y*17.0),sin(n.x*29.0-n.z*19.0),sin(n.y*33.0+n.x*13.0))*.018
	var x := m.dot(A)
	var y := m.dot(B)
	var z := m.dot(C)
	var p := Vector3(pow(absf(x),14.0),pow(absf(y),14.0),pow(absf(z),14.0))
	p *= most/(p.x+p.y+p.z)
	out[0 if x>0.0 else 3] = p.x
	out[1 if y>0.0 else 4] = p.y
	out[2 if z>0.0 else 5] = p.z
	return out


## The country with the largest share, -1 on the plain of the flag.
static func at(n: Vector3) -> int:
	var w := weights(n)
	var best := -1
	var most := .4
	for i in 6:
		if w[i]>most:
			most = w[i]
			best = i
	return best


static func nearest(n: Vector3) -> int:
	var best := 0
	for i in 6:
		if n.dot(LIST[i].dir)>n.dot(LIST[best].dir): best = i
	return best


## `ridge` and `small`: the folds and the ripples every place on Kryos had before.
static func shape(n: Vector3, ridge: float, small: float) -> float:
	var plain := 45.0+ridge+small
	var w := weights(n)
	var e := 0.0
	var rest := 1.0
	for i in 6:
		if w[i]<.004: continue
		rest -= w[i]
		e += w[i]*_country(i,n,ridge,small)
	e += rest*plain
	for row in LIST:
		var near: float = n.dot(row.dir)
		if near<.9994: continue          # 2.6 km
		var far := n.distance_to(row.dir)*75000.0
		if far<row.edge: e = lerpf(e,row.up,_shoulder(row,far))
	return e


static func _shoulder(row: Dictionary, far: float) -> float:
	if row.id==&"summit":
		# A mountain with its top cut off, not a table.
		var k := clampf((far-row.flat)/(row.edge-row.flat),0.0,1.0)
		return pow(1.0-k,1.35)
	return smoothstep(row.edge,row.flat,far)


## |x| with a rounded bottom, so that crests are not knives.
static func _soft(x: float, k: float) -> float:
	return sqrt(x*x+k*k)-k*.5


static func _country(i: int, n: Vector3, ridge: float, small: float) -> float:
	match i:
		0:
			# Ranges of 12 km with teeth of 4 km on them.
			var r := 1.0-_soft(sin(n.x*39.0+1.3*sin(n.y*29.0)+.7*n.z),.12)*_soft(cos(n.y*33.0+1.1*sin(n.x*24.0)),.12)
			var t := 1.0-_soft(sin(n.y*98.0+1.4*sin(n.x*83.0)),.10)
			var q := 1.0-_soft(sin(n.x*157.0+1.2*sin(n.y*131.0)),.10)
			return 70.0+ridge*.5+1050.0*r*r*(.55+.30*t+.15*q)+90.0*q*t*r+small
		1:
			# Level ice, pressed up along long seams; the old folds stand in it as islands.
			var seam := absf(sin(n.x*370.0+2.2*sin(n.y*120.0))+.25*sin(n.z*510.0))
			var isle := maxf(0.0,ridge*.75-34.0)
			return 28.0+isle+2.4*exp(-pow(seam/.05,2.0))*float(isle<=0.0)
		2:
			return 45.0+ridge*.05+5.0*pow(sin(n.x*560.0+1.6*sin(n.y*170.0)+n.z*300.0),2.0)+9.0*sin(n.z*92.0+n.y*61.0)
		3:
			# Plateaus of ice, cut by canyons that cross each other.
			var u := absf(sin(n.x*171.0+1.7*sin(n.y*59.0)+.5*sin(n.z*233.0)))
			var v := absf(sin(n.y*127.0+1.9*sin(n.x*47.0)+.5*sin(n.x*211.0)))
			var top := 74.0+26.0*sin(n.y*83.0+n.x*41.0)
			return 40.0+ridge*.3+top*smoothstep(.13,.33,u)*smoothstep(.10,.29,v)+small
		4:
			# Terraces of sinter.
			var h := 2.6*(1.0+sin(n.x*88.0+1.5*sin(n.z*61.0)))+1.7*(1.0+sin(n.z*137.0+1.2*sin(n.y*95.0)))
			var step_ := floorf(h)
			return 36.0+ridge*.25+11.0*(step_+smoothstep(.72,1.0,h-step_))+small*.5
		_:
			var g := absf(sin(n.x*205.0+1.2*sin(n.z*140.0)))*absf(sin(n.y*190.0+1.4*sin(n.x*120.0)))
			return 45.0+ridge*.8+26.0*g*g+16.0*pow(maxf(0.0,sin(n.z*430.0)*sin(n.x*390.0+n.y*210.0)),2.0)+small
