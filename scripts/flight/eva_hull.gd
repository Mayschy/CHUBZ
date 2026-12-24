extends RefCounted
## The ship as EVA sees it, in the rail's frame: upright prisms, each a stadium
## (core axis to part, swept by its half width) between two heights. Every prism
## reaches the core, so the union has no gap a Chubz or the tether could wedge in.
const RADIAL := {
	"leg": [.23,.19,.48],"big_leg": [.3,.52,1.3],"rcs": [.17,.29,.29],"ladder": [.09,.19,.47],"crew_rail": [.085,.1,.95],"fin": [.32,.09,.43],"wing": [.52,.09,.73],
	"brace": [.14,.13,.48],"ejector": [.14,.13,.48],"solar": [.15,.22,.39],"sunbook": [.24,.62,.87],
	"lamp": [.15,.11,.12],"drogue": [.17,.2,.27],"side_chute": [.24,.28,.48]}   # reach past the centre, half width, half height
const OPEN_LEGS := {"leg": [.95,.19,-1.95,.35],"big_leg": [2.35,.24,-3.75,1.05]}   # reach, half width, sole, hip
const GIRTH := .3            # the suit with its pack around the belt
const STATURE := .2          # and its straight part above and below

var count := 0
var spin := 0.0              # widest prism around the core, for the quick reject
var heart := Vector2.ZERO    # core axis
var ox := PackedFloat32Array()
var oz := PackedFloat32Array()
var dx := PackedFloat32Array()
var dz := PackedFloat32Array()
var run := PackedFloat32Array()
var wide := PackedFloat32Array()
var low := PackedFloat32Array()
var high := PackedFloat32Array()
var state := -1
# Results of straddle(): GDScript cannot return two vectors without allocating.
var a_out := Vector3.ZERO
var b_out := Vector3.ZERO


## Rebuilds when wings unfold or legs swing out while somebody is outside.
func refresh(body: RocketBody, rail: Node3D) -> void:
	var now := int(body.bus.extension>.3)+2*int(body.gear_down)
	if now==state: return
	state = now
	count = 0
	spin = 0.0
	for list in [ox,oz,dx,dz,run,wide,low,high]: list.clear()
	var stack := body.stack
	var inverse := rail.transform.affine_inverse()
	var axis := inverse*Vector3.ZERO
	heart = Vector2(axis.x,axis.z)
	for i in stack.parts.size():
		var part := stack.parts[i]
		var row: Dictionary = stack.entries[i]
		var p := inverse*stack.positions[i]
		var size: Array = RADIAL.get(String(part.id),[])
		if size.is_empty():
			var off := Vector2(p.x,p.z)-heart
			if RocketPart.lying(row):
				_add(off+off.normalized()*(part.height*.5-part.radius),part.radius,p.y-part.radius,p.y+part.radius)
				continue
			var far := off.length()>.05
			_add(off if far else Vector2.ZERO,part.radius,p.y-part.height*.5,p.y+part.height*.5)
			continue
		var turn := RocketPart.orientation(row)
		var out := inverse.basis*turn.x
		var side := Vector2(p.x,p.z)-heart
		var flat := Vector2(out.x,out.z).normalized()
		_add(side+flat*maxf(0.,size[0]-size[1]),size[1],p.y-size[2],p.y+size[2])
		var up := -1. if row.get("flipped",false) else 1.
		if part.id==&"solar" and now&1:
			_add(side+flat*2.16,.23,p.y-.379*up-.05,p.y-.379*up+.05)
		elif part.id==&"sunbook" and now&1:
			_add(side+flat*5.78,.05,p.y-.8,p.y+.8)
		elif part.is_leg() and now&2:
			var open: Array = OPEN_LEGS[String(part.id)]
			_add(side+flat*open[0],open[1],p.y+minf(open[2]*up,open[3]*up),p.y+maxf(open[2]*up,open[3]*up))
	# Sink the end of a thin section into the thicker one it stands on: the way
	# out of the seam is then sideways, never back into the neighbour.
	for i in count:
		for j in count:
			if i==j or run[i]>0 or run[j]>0 or wide[j]<=wide[i]: continue
			if absf(low[i]-high[j])<.12: low[i] -= .8
			elif absf(high[i]-low[j])<.12: high[i] += .8


func _add(off: Vector2, r: float, y0: float, y1: float) -> void:
	var length := off.length()
	var d := off/length if length>0 else Vector2.RIGHT
	for i in count:
		# Stacked tanks and ladder runs are one prism.
		if absf(wide[i]-r)<.02 and absf(run[i]-length)<.02 and (length==0 or d.x*dx[i]+d.y*dz[i]>.999) and y0<high[i]+.12 and y1>low[i]-.12:
			low[i] = minf(low[i],y0)
			high[i] = maxf(high[i],y1)
			return
	ox.append(heart.x)
	oz.append(heart.y)
	dx.append(d.x)
	dz.append(d.y)
	run.append(length)
	wide.append(r)
	low.append(y0)
	high.append(y1)
	spin = maxf(spin,length+r)
	count += 1


## Moves p out of the ship grown by `grow` all round and `tall` up and down.
func push(p: Vector3, grow: float, tall := 0.0) -> Vector3:
	var cx := p.x-heart.x
	var cz := p.z-heart.y
	var limit := spin+grow
	if cx*cx+cz*cz>=limit*limit: return p
	for turn in 3:
		var moved := false
		for i in count:
			var top := p.y-high[i]-tall
			var bottom := low[i]-tall-p.y
			if top>=grow or bottom>=grow: continue
			var qx := p.x-ox[i]
			var qz := p.z-oz[i]
			var t := clampf(qx*dx[i]+qz*dz[i],0.0,run[i])
			qx -= dx[i]*t
			qz -= dz[i]*t
			var square := qx*qx+qz*qz
			var r := wide[i]
			if square>=(r+grow)*(r+grow): continue
			var flat := sqrt(square)
			if flat<.00001:
				qx = -dz[i]
				qz = dx[i]
			else:
				qx /= flat
				qz /= flat
			var beside := flat-r
			var above := maxf(top,bottom)
			var goal := 0.0            # new distances from the wall and the end plane
			if beside>0 and above>0:
				var gap := sqrt(beside*beside+above*above)
				if gap>=grow: continue
				goal = beside*grow/maxf(gap,.00001)
				p.y += (above*grow/maxf(gap,.00001)-above)*(1.0 if top>bottom else -1.0)
			elif beside>=above:
				goal = grow
			else:
				p.y += (grow-above)*(1.0 if top>bottom else -1.0)
				moved = true
				continue
			p.x += qx*(goal-beside)
			p.z += qz*(goal-beside)
			moved = true
		if not moved: break
	return p


func body(belt: Vector3) -> Vector3:
	return push(belt,GIRTH,STATURE)


## Distance to the hull, negative inside.
func distance(p: Vector3) -> float:
	var best := INF
	for i in count:
		var qx := p.x-ox[i]
		var qz := p.z-oz[i]
		var t := clampf(qx*dx[i]+qz*dz[i],0.0,run[i])
		var beside := Vector2(qx-dx[i]*t,qz-dz[i]*t).length()-wide[i]
		var above := maxf(p.y-high[i],low[i]-p.y)
		best = minf(best,minf(maxf(beside,above),0.0)+Vector2(maxf(beside,0.0),maxf(above,0.0)).length())
	return best


## A segment may cross a thin wing with both ends outside. Slide it over the
## nearest edge of the wing (tip, top, bottom), never back through the face.
## True when a_out/b_out hold corrected ends.
func straddle(a: Vector3, b: Vector3, grow: float) -> bool:
	var hit := false
	for i in count:
		if run[i]<=0: continue
		if maxf(a.y,b.y)<low[i] or minf(a.y,b.y)>high[i]: continue
		var ax := a.x-ox[i]
		var az := a.z-oz[i]
		var bx := b.x-ox[i]
		var bz := b.z-oz[i]
		var sa := ax*dz[i]-az*dx[i]
		var sb := bx*dz[i]-bz*dx[i]
		var ua := ax*dx[i]+az*dz[i]
		var ub := bx*dx[i]+bz*dz[i]
		var tip := run[i]+wide[i]
		var f := 0.0
		var shift := Vector3.ZERO
		if high[i]-low[i]<.2:
			var mid := (high[i]+low[i])*.5
			if (a.y-mid)*(b.y-mid)>=0: continue
			f = (a.y-mid)/(a.y-b.y)
			var u := lerpf(ua,ub,f)
			var s := lerpf(sa,sb,f)
			if u<0 or u>tip or absf(s)>wide[i]: continue
			if tip-u<wide[i]-absf(s): shift = Vector3(dx[i],0,dz[i])*(tip-u+grow)
			else: shift = Vector3(dz[i],0,-dx[i])*(1.0 if s>0 else -1.0)*(wide[i]-absf(s)+grow)
		else:
			if sa*sb>=0: continue
			f = sa/(sa-sb)
			var u := lerpf(ua,ub,f)
			var y := lerpf(a.y,b.y,f)
			if u<0 or u>tip or y<low[i] or y>high[i]: continue
			var away := tip-u
			var over := minf(high[i]-y,y-low[i])
			if away<over: shift = Vector3(dx[i],0,dz[i])*(away+grow)
			else: shift = Vector3.UP*(over+grow)*(1.0 if high[i]-y<y-low[i] else -1.0)
		var share := 1.0/((1.0-f)*(1.0-f)+f*f)
		a += shift*(1.0-f)*share
		b += shift*f*share
		hit = true
	a_out = a
	b_out = b
	return hit
