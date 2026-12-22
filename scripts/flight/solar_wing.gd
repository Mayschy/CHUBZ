extends Node3D
## Three hinged leaves fold flat against the cassette in a Z pattern.
const LEAF = preload("res://assets/models/leaf.glb")
var leaves:Array[Node3D]=[]
var last := -1.0

func _ready():
	for i in 3:
		var leaf:Node3D=LEAF.instantiate()
		add_child(leaf)
		leaves.append(leaf)
	fold(0.)

func fold(fraction:float):
	if is_equal_approx(last,fraction): return
	last=fraction
	var angle:float=1.5*(1.-smoothstep(0.,1.,fraction))
	var pivot:=Vector3(.108,-.379,0)
	for i in leaves.size():
		var blade:=leaves[i]
		blade.rotation.z=angle if i%2==0 else -angle
		var span:=blade.basis.x*.76
		blade.position=pivot+span*.5
		pivot+=span
	visible=fraction>0.001
