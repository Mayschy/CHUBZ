extends RefCounted
## Energy in kWh. At full command one Aurora draws 1 kWh/s.
const CAPACITY := 410.0
const ARRAY_KW := 540.0
const SUNFOLD_KW := 1200.0
var rated_kw:=0.0
var batteries:Array[Dictionary]=[]
var panels:Array[Dictionary]=[]
var plasma := false
var capacity := 0.0
var charge := 0.0
var generation := 0.0
var draw := 0.0
var opened := false
var extension := 0.0

func configure(rows:Array):
	for row in rows:
		match row.id:
			"battery":
				batteries.append(row)
				capacity+=CAPACITY
				charge+=row.get("energy",CAPACITY)
			"solar","sunbook":
				panels.append(row)
				rated_kw+=SUNFOLD_KW if row.id=="sunbook" else ARRAY_KW
			"aurora": plasma=true

func toggle():
	if not panels.is_empty(): opened=not opened

func advance(body,dt:float):
	draw=0
	generation=0
	if panels.is_empty(): return
	extension=move_toward(extension,float(opened),dt/2.4)
	if extension<1: return
	var sun:Vector3=Engine.get_main_loop().root.get_node("Navigation").solar_dir()
	var r:Vector3=body.world.radial(body.position)
	if r.dot(sun)<0 and r.cross(sun).length()<body.world.radius: return
	generation=rated_kw
	charge=minf(capacity,charge+generation*dt/3600.)

func supply(request:float,dt:float) -> void:
	var used:=minf(charge,request*dt)
	charge-=used
	draw+=used*3600./dt


func store_energy():
	for row in batteries: row.energy=charge/batteries.size()
