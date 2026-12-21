extends RefCounted

const ITEMS := ["Hands","Wrench","Flag","Snowball","Spyglass","Honk"]
const MOVES := ["Laugh","Sad","Joy","Angry","Wave","Salute","Thumbs up","Thumbs down","Facepalm","Push","High five"]
const FACE := [0,1,2,3,4,3,0,3,2,2,4,3]
const STEEL := Color("9bb9cb")
const INK := Color("20374b")
const GOLD := Color("ff993b")
const ICE := Color("72f4f1")
const WHITE := Color("eefaff")

static func bit(parent: Node3D, size: Vector3, pos: Vector3, color: Color, roundness := 0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	if roundness==1:
		var s := SphereMesh.new()
		s.radius=.5
		s.height=1
		s.radial_segments=16
		s.rings=8
		m.mesh=s
	elif roundness==2:
		var c := CylinderMesh.new()
		c.height=1
		c.radial_segments=20
		m.mesh=c
	else:
		m.mesh=BoxMesh.new()
	m.position=pos
	m.scale=size
	var mat := StandardMaterial3D.new()
	mat.albedo_color=color
	mat.roughness=.38
	if color==STEEL: mat.metallic=.6
	if color==ICE:
		mat.emission_enabled=true
		mat.emission=color
	m.material_override=mat
	parent.add_child(m)
	return m

static func patch(suit: Node3D, layer := 1) -> void:
	var badge := Node3D.new()
	suit.add_child(badge)
	# Suit telemetry above the breast console and paired visor fasteners.
	bit(badge,Vector3(.269,.057,.025),Vector3(-.003,.848,.415),INK)
	for j in 5:
		bit(badge,Vector3(.031,.029,.012),Vector3(-.097+j*.048,.848,.434),ICE if j<4 else GOLD)
	for side in [-1,1]:
		for i in 2:
			bit(badge,Vector3(.033,.033,.024),Vector3(side*.214,.52+.202*i,.403),STEEL,2).rotation.x=PI/2
		bit(badge,Vector3(.114,.042,.114),Vector3(side*.505,1.045,.016),INK,2).rotation.z=PI/2
		bit(badge,Vector3(.069,.024,.069),Vector3(side*.526,1.045,.016),ICE,2).rotation.z=PI/2
	bit(badge,Vector3(.051,.29,.051),Vector3(-.43,1.275,-.11),INK,2)
	bit(badge,Vector3.ONE*.083,Vector3(-.43,1.42,-.11),ICE,1)
	for mesh in badge.get_children(): mesh.layers=layer

static func prop(id: int, tint := GOLD) -> Node3D:
	var p := Node3D.new()
	match id:
		1:
			bit(p,Vector3(.083,.65,.054),Vector3(0,.1,0),STEEL)
			bit(p,Vector3(.105,.32,.073),Vector3.ZERO,INK)
			for i in [-1,1]:
				bit(p,Vector3(.103,.22,.076),Vector3(i*.107,.49,0),STEEL).rotation.z=-i*.22
				bit(p,Vector3(.106,.022,.075),Vector3(0,.132*i,0),GOLD)
			bit(p,Vector3(.235,.105,.076),Vector3(0,.388,0),STEEL)
		2:
			bit(p,Vector3(.04,1.6,.04),Vector3(0,.32,0),STEEL,2)
			bit(p,Vector3(.078,.078,.078),Vector3(0,1.13,0),GOLD,1)
			for i in 12:
				var panel := Node3D.new()
				panel.position=Vector3(.034+.067*i,.84,.06*sin(i*.64))
				p.add_child(panel)
				bit(panel,Vector3(.07,.46,.026),Vector3.ZERO,tint)
				bit(panel,Vector3(.07,.043,.031),Vector3(0,-.17,0),WHITE)
				if i in [3,4,7,8]: bit(panel,Vector3(.07,.105,.041),Vector3(0,.047,0),INK)
		3:
			bit(p,Vector3.ONE*.32,Vector3.ZERO,WHITE,1)
			for i in 7:
				bit(p,Vector3.ONE*.094,Vector3(.112*cos(i*2),.12*sin(i*2),.06),WHITE,1)
		4:
			for i in 3:
				var r := .136+i*.041
				bit(p,Vector3(r,.31,r),Vector3(0,0,i*.22-.15),INK if i==1 else GOLD,2).rotation.x=PI/2
				bit(p,Vector3(r+.02,.034,r+.02),Vector3(0,0,i*.22-.01),STEEL,2).rotation.x=PI/2
			bit(p,Vector3(.187,.02,.187),Vector3(0,0,.457),ICE,2).rotation.x=PI/2
		5:
			bit(p,Vector3(.26,.26,.26),Vector3(0,0,-.2),Color("ec4646"),1)
			bit(p,Vector3(.1,.32,.1),Vector3.ZERO,GOLD,2).rotation.x=PI/2
			var horn := bit(p,Vector3(.38,.24,.38),Vector3(0,0,.21),GOLD,2)
			horn.mesh.bottom_radius=.12
			horn.rotation.x=PI/2
			bit(p,Vector3(.311,.017,.311),Vector3(0,0,.335),INK,2).rotation.x=PI/2
	return p

## Shared shoulder rotation for portraits, crew seats and walking players.
static func pose(action: int, t: float, side: int) -> Basis:
	var a := Vector3.ZERO
	match action:
		1: a=Vector3(-1.3+.23*sin(t*19),0,-side*.55)
		2: a=Vector3(-.27,0,-side*.19)
		3: a=Vector3(-.48,0,side*(2.45+.23*sin(t*10)))
		4: a=Vector3(-.48,0,side*.95)
		10: a=Vector3(-1.53*minf(1,t*5),0,-side*.14)
		_:
			if side<0: return Basis.IDENTITY
			match action:
				5: a.z=2.62+.42*sin(t*10)
				6: a=Vector3(-.79,0,3.04)
				7,8: a=Vector3(-1.53,0,.085)
				9: a=Vector3(-.8,0,3.88)
				11: a=Vector3(-.98,0,2.96)
				12: a=Vector3(-1.15+.89*sin(t*14),0,.38)
				13: a=Vector3(-1.34+.91*cos(t*9),0,.3)
	return Basis.from_euler(a)

static func weight(t: float) -> float:
	return smoothstep(0,.22,t)*(1.-smoothstep(1.94,2.35,t))


## Same mesh-space hand rig for seatmates and picture-in-picture portraits.
static func seat_hand(mesh:MeshInstance3D, rest:Transform3D, id:int, t:float, equipped:bool):
	var side:=1 if rest.origin.x>0 else -1
	var pivot:=Vector3(.5*side,.77,0)
	var rot:=Basis.from_euler(Vector3(-1.5,0,-.17)) if equipped and side==1 else Basis.IDENTITY
	var w:=weight(t)
	if id: rot=rot.slerp(pose(id,t,side),w)
	var target:=pivot-rot.y*.24
	if side==1:
		match id:
			6: target=target.lerp(Vector3(.34,1.30,.38),w)
			9: target=target.lerp(Vector3(.095,1.19,.47),w)
			11: target=target.lerp(Vector3(.38,1.18,.54),w)
			7,8:
				rot=rot*Basis(Vector3.UP,w*(1.55 if id==7 else -1.55))
				if String(mesh.name).begins_with("Thumb"):
					var lift:=1. if id==7 else -1.
					var out:=Transform3D(Basis.IDENTITY.scaled(Vector3(1.,2.34,1.)),target+Vector3(-.06,.16*lift,.125))
					mesh.transform=(Transform3D(rot,pivot-rot*pivot)*rest).interpolate_with(out,w)
					return
	var anchor:=pivot-Vector3.UP*.24
	if String(mesh.name).begins_with("Sleeve"):
		var link:=pivot-target
		rot=Basis(Quaternion(Vector3.UP,link.normalized())).scaled_local(Vector3(1,link.length()/.24,1))
		anchor=pivot
		target=pivot
	mesh.transform=Transform3D(rot,target-rot*anchor)*rest
