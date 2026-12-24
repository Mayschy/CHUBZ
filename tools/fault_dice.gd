extends "res://scripts/flight/faults.gd"
## Bad luck without consequences for check_fault_rate.gd: rolls like the real one on the same
## flight, but only writes down what would have broken.
const FIXED := 15.0            # s until somebody has repaired it
var told: Array = []           # [kind, uid, s since lift-off, phase]


func _ready() -> void:
	random.randomize()


func _process(_dt: float) -> void: pass
func _physics_process(_dt: float) -> void: pass


func strike(kind: String, uid: int) -> void:
	last = kind
	made += 1
	peace = FIXED+PEACE
	var at := _index(uid)
	if at>=0: place = flight.rocket.stack.positions[at]
	told.append([kind,uid,snappedf(hop,1.),phase()])
