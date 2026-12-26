extends SceneTree
## Poses of a Chubz for render_parts42.py: where every mesh of chubz.glb stands, in his own frame.
## godot --headless --path . --script res://tools/dump_poses.gd     writes tools/poses.json
## Run with a window (not headless) it also saves tools/duo_screen.png, the Duo's display in flight.
const POSES := {
	"stand": {},
	"look_up": {"turn":-.35},
	"point": {"targets":[null,Vector3(.95,1.35,.75)]},
	"carry": {"targets":[Vector3(-.60,.62,.72),Vector3(.60,.62,.72)]},
	"fly": {"seated":true,"targets":[Vector3(-.27,.36,1.22),Vector3(.27,.36,1.22)]},
	"wave": {"seated":true,"targets":[Vector3(-.27,.36,1.22),Vector3(.80,1.45,.45)]},
	# On the Puffin: hands on the bars; one hand on the rail (Seat1 left, Seat2 right); the same with a wave.
	"ride": {"seated":true,"targets":[Vector3(-.39,.70,.55),Vector3(.39,.70,.55)]},
	"rail_l": {"seated":true,"targets":[Vector3(-.26,.42,.66),Vector3(.52,.36,.38)]},
	"rail_r": {"seated":true,"targets":[Vector3(-.52,.36,.38),Vector3(.26,.42,.66)]},
	"cheer": {"seated":true,"targets":[Vector3(-.52,.36,.38),Vector3(.62,1.62,.30)]},
}


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var Chubz = load("res://scripts/chubz/chubz.gd")
	var out := {}
	for id in POSES:
		var c = Chubz.new()
		root.add_child(c)
		c.seated = POSES[id].get("seated",false)
		c.targets = POSES[id].get("targets",[null,null])
		for i in 90: c.animate(1./60.)
		if POSES[id].has("turn"): c.head.rotation.x = POSES[id].turn
		var rows := {}
		for m in c.find_children("*","MeshInstance3D",true,false):
			var t := Transform3D.IDENTITY
			var node: Node3D = m
			while node!=c:
				t = node.transform*t
				node = node.get_parent()
			if not m.visible: continue
			rows[String(m.name)] = [t.basis.x.x,t.basis.x.y,t.basis.x.z,t.basis.y.x,t.basis.y.y,t.basis.y.z,t.basis.z.x,t.basis.z.y,t.basis.z.z,t.origin.x,t.origin.y,t.origin.z].map(func(v): return snappedf(v,.0001))
		out[id] = rows
		c.queue_free()
	FileAccess.open("res://tools/poses.json",FileAccess.WRITE).store_string(JSON.stringify(out))
	print("poses ",out.keys()," ",out.stand.keys())
	if DisplayServer.get_name()!="headless":
		var screen: SubViewport = load("res://scripts/flight/duo_screen.gd").new()
		root.add_child(screen)
		screen.values = {"alt":8420.,"speed":412.,"climb":396.,"fuel":.64,"lean":Vector2(.10,.17),"deg":11.}
		screen.face.queue_redraw()
		screen.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		for i in 4: await process_frame
		screen.get_texture().get_image().save_png("res://tools/duo_screen.png")
		print("shot screen")
	quit()
