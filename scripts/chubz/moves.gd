extends RefCounted
## Gesture and dance poses for scripts/chubz/chubz.gd: wrist transforms in the
## suit frame (faces +Z, right side +X) and claw shape [curl, spread, thumb].

const BEAT := 60.0/126.0
const LOOP := 16.0            # beats before the dance repeats


static func _hand(at: Vector3, fingers: Vector3, palm: Vector3, grip: Array) -> Dictionary:
	return {"pose":Transform3D(_aim(fingers,palm),at),"grip":grip}


static func _aim(f: Vector3, n: Vector3) -> Basis:
	var y := -f.normalized()
	var z := -(n-y*n.dot(y)).normalized()
	return Basis(y.cross(z),y,z)


## {} means the arm is not part of the gesture.
static func gesture(id: int, t: float, side: int) -> Dictionary:
	var s := float(side)
	match id:
		1:   # holds its belly
			var j := .025*sin(t*20.0+side)
			return _hand(Vector3(s*.50,.50+j,.47),Vector3(-s,.12,.12),Vector3(-s*.25,0,-1),[.35,.6,.2])
		2:   # arms hang out of their sockets, one wipes the visor
			if side>0:
				var x := .16*sin(t*5.0)
				return _hand(Vector3(.36+x,1.02,.66),Vector3(-.55,.75,.05),Vector3(0,.1,-1),[.25,.2,.2])
			return _hand(Vector3(s*.66,.40+.03*sin(t*3.0),.08),Vector3(s*.1,-1,0),Vector3(-s,0,0),[.1,.1,0.])
		3:   # both arms shoot up
			var pump := .16*absf(sin(t*9.0))
			return _hand(Vector3(s*(.72+.05*sin(t*9.0)),1.36+pump,.10),Vector3(s*.25,1,0),Vector3(0,0,1),[.0,1.,.6])
		4:   # shaking fists
			var j := .035*sin(t*34.0+side)
			return _hand(Vector3(s*.66,.86+j,.42),Vector3(-s*.15,.75,.65),Vector3(0,.6,-.8),[1.,0.,0.])
		10:  # double shove
			var hit := smoothstep(0.,.16,t)*(1.-.55*smoothstep(.3,.7,t))
			return _hand(Vector3(s*.40,.80,.30+.75*hit),Vector3(0,1,.12),Vector3(0,-.1,1),[.0,.7,.4])
	if side<0: return {}
	match id:
		5:   # big wave on a long arm
			var a := .5*sin(t*9.0)
			return _hand(Vector3(.80+.16*a,1.42,.14),Vector3(sin(a),cos(a),0),Vector3(0,0,1),[.0,1.,.7])
		6:   # salute at the visor
			return _hand(Vector3(.70,1.17,.34),Vector3(-.62,.66,.22),Vector3(.1,-.55,.75),[.0,.0,.0])
		7,8:
			var pop := .05*sin(minf(t,.6)*14.0)*exp(-t*3.0)
			return _hand(Vector3(.62,.98+pop,.74),Vector3(-1,.06,.05),Vector3(0,0,-1 if id==7 else 1),[1.,0.,1.])
		9:   # claw meets glass
			var slap := smoothstep(0.,.22,t)
			return _hand(Vector3(.34,.98,lerpf(.95,.70,slap)),Vector3(-.62,.76,-.10),Vector3(0,.05,-1),[.10,.55,.3])
		11:
			return _hand(Vector3(.46,1.24,.62),Vector3(0,1,.06),Vector3(0,0,1),[.0,.6,.4])
		12:  # tool swing
			var b := Basis.from_euler(Vector3(-1.30+.80*sin(t*14.0),0,.18))
			return {"pose":Transform3D(b,Vector3(.545,.775,0)-b.y*.36),"grip":[.95,0.,.1]}
		13:  # throw
			var b := Basis.from_euler(Vector3(-1.45+1.0*cos(t*9.0),0,.18))
			return {"pose":Transform3D(b,Vector3(.545,.775,0)-b.y*(.36+.22*maxf(0.,sin(t*9.0)))),"grip":[.5,.3,.2]}
	return {}


## Crew vote: the right arm telescopes above the dome and wags.
static func vote(clock: float) -> Transform3D:
	var a := .22*sin(clock*7.0)
	return Transform3D(_aim(Vector3(a,1,0),Vector3(0,0,1)),Vector3(.66+a*.35,1.40,.10))


## "Buddy Bop", an original loop of 16 beats. Everything is a function of time,
## so two Chubz that share a start time stay together.
##   0-7   knee-up bounce, arms pump in turns and telescope on the up beat
##   8-11  windmill: both arms long, circling in opposite directions
##   12-14 sink down in three steps, claws clicking
##   15    rocket: full turn, both arms fired at the sky
static func dance(t: float) -> Dictionary:
	var beat := fmod(t/BEAT,LOOP)
	var f := fmod(beat,1.0)
	var hop := absf(sin(PI*beat))
	var odd := 1.0 if int(beat)%2==0 else -1.0
	var swing := sin(PI*(beat+.5))          # one side per beat
	var out := {"shift":Vector3(.07*swing,.07*hop,0),"roll":-.17*swing,"twist":.30*swing,"squash":.94+.10*hop,
		"feet":[Vector3.ZERO,Vector3.ZERO],"toes":[Vector3.ZERO,Vector3.ZERO],"arms":[]}
	var arms := []
	if beat<8.0:
		for i in 2:
			var s := i*2-1
			var lift := maxf(0.,sin(PI*f))*float(s==int(odd))
			out.feet[i] = Vector3(s*.05*lift,.20*lift,.17*lift)
			out.toes[i] = Vector3(-.75*lift,0,0)
			var up := maxf(0.,sin(PI*f))*float(s!=int(odd))
			arms.append(_hand(Vector3(s*(.70+.05*up),.62+.72*up,.30-.10*up),Vector3(-s*.1,.35+up,.6-.5*up),Vector3(-s,0,0),[.9-.8*up,.8*up,.4*up]))
	elif beat<12.0:
		var a := TAU*(beat-8.0)*.5
		var grow := smoothstep(8.,8.5,beat)*(1.-smoothstep(11.6,12.,beat))
		for i in 2:
			var s := i*2-1
			var c := Vector3(s*cos(a*s),sin(a*s),0)
			var reach := lerpf(.33,.74,grow)
			var dir := Vector3(s*.55,0,.28)+c*.62
			arms.append(_hand(Vector3(s*.545,.80,.10)+dir*reach,dir,Vector3(0,0,1),[.1,.9,.5]))
			out.feet[i] = Vector3(s*.06,.05*maxf(0.,s*swing),0)
			out.toes[i] = Vector3(0,s*.25,s*.16*maxf(0.,s*swing))
		out.roll *= 1.5
	elif beat<15.0:
		var down := minf(3.,floorf(beat-12.)+smoothstep(0.,.35,f))/3.
		out.squash = 1.-.20*down+.03*sin(PI*f)
		out.shift = Vector3(.05*odd*sin(PI*f),-.03*down,0)
		out.roll = .10*odd
		out.twist = .22*odd
		for i in 2:
			var s := i*2-1
			var snap := absf(sin(TAU*f))
			out.feet[i] = Vector3(s*.07*down,0,0)
			out.toes[i] = Vector3(0,s*.35*down,0)
			arms.append(_hand(Vector3(s*(.42+.10*snap),.74-.10*down,.66),Vector3(-s*.8,.5,.2),Vector3(-s*.6,0,-.6),[.15+.75*snap,.4,.4]))
	else:
		var rise := sin(PI*f)
		var fire := smoothstep(0.,.22,f)*(1.-smoothstep(.78,1.,f))
		out.squash = lerpf(.80,1.14,smoothstep(0.,.18,f))-.14*smoothstep(.6,1.,f)
		out.shift = Vector3(0,.24*rise,0)
		out.roll = 0.
		out.twist = TAU*smoothstep(.04,.92,f)
		for i in 2:
			var s := i*2-1
			out.feet[i] = Vector3(0,.17*rise,0)
			out.toes[i] = Vector3(.5*rise,0,0)
			# The arms turn with the body.
			var turn := Basis(Vector3.UP,out.twist)
			var at := turn*Vector3(s*.66,.72+1.0*fire+.2*rise,.12)
			arms.append(_hand(at,turn*Vector3(s*.12,1,0),turn*Vector3(0,0,1),[.0,1.,.8]))
	out.arms = arms
	return out
