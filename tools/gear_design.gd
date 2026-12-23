extends RefCounted
## Test rockets for the K-9 legs and the R-4 blocks, shared by the checks and shots.

## A Titan lander: engine, T-96, reducer, cabin. Four K-9 on the tank and four R-4 near its top.
static func lander(w: Node, engine := "quad", gear := true, thrusters := true) -> void:
	w.layout = []
	w.stages = 1
	var y := 0.0
	for id in [engine,"titan","shoulder","capsule","chute"]:
		var h: float = w.CATALOG[id].height
		w.layout.append(w.item(id,Vector3.UP*(y+h/2)))
		y += h
	var tank: Dictionary = w.layout[1]
	if gear:
		for k in 4: hang(w,"big_leg",tank,k,0.)
	if thrusters:
		for k in 4: hang(w,"rcs",tank,k+.5,1.05)


## Hangs `id` on the side rail of `host`, `turn` in quarter turns, `y` from its centre.
static func hang(w: Node, id: String, host: Dictionary, turn: float, y: float) -> Dictionary:
	var out := Vector3.RIGHT.rotated(Vector3.UP,turn*PI/2)
	var row: Dictionary = w.item(id,host.pos+out*(w.part(host).radius+w.CATALOG[id].radius)+Vector3.UP*y,turn)
	w.layout.append(row)
	return row


## Bolts four R-4 blocks to the first rail of a finished design with room all round.
static func refit(w: Node) -> bool:
	var hosts: Array = w.layout.duplicate()
	hosts.sort_custom(func(a,b): return a.pos.y>b.pos.y)
	for host in hosts:
		var rails: bool = w.part(host).sockets(host).any(func(s): return s.kind=="mount" and "utility" in s.accepts)
		if not rails: continue
		for step in 6:
			for y in [.3,0.,-.3]:
				var before: Array = w.layout.duplicate()
				var fits := true
				for k in 4:
					var row := hang(w,"rcs",host,k+step/6.,y)
					for other in w.layout:
						if other!=row and w.overlap(row,other): fits = false
				if fits: return true
				w.layout = before
	return false
