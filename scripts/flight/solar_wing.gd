extends Node3D
## S-6 folds vertically. S-12 hinges on vertical pins and extends horizontally.
const LARGE_LEAF=preload("res://assets/models/sunleaf.glb")
var large:=false
const LEAF = preload("res://assets/models/leaf.glb")
var leaves:Array[Node3D]=[]
var last := -1.0

func _ready():
	for i in (5 if large else 3):
		var leaf:Node3D=(LARGE_LEAF if large else LEAF).instantiate()
		add_child(leaf)
		leaves.append(leaf)
	fold(0.)

func fold(fraction:float):
	if is_equal_approx(last,fraction): return
	last=fraction
	if large:
		var t:=smoothstep(0.,1.,fraction)
		var yaw:=1.52*(1.-t)
		var joint:=Vector3(-.066,0,.59*sin(yaw))
		for i in leaves.size():
			var leaf:=leaves[i]
			leaf.rotation.y=yaw if i%2==0 else -yaw
			var step:=leaf.basis.x*1.18
			leaf.position=joint+step*.5
			joint+=step
		return
	var angle:float=1.5*(1.-smoothstep(0.,1.,fraction))
	var pivot:=Vector3(.108,-.379,0)
	for i in leaves.size():
		var blade:=leaves[i]
		blade.rotation.z=angle if i%2==0 else -angle
		var span:=blade.basis.x*.76
		blade.position=pivot+span*.5
		pivot+=span
	visible=fraction>0.001
