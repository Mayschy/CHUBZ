extends SceneTree
## The hall says who will not get out in space: the console's line, the same test as in flight.
var failures := 0
var Hatch: GDScript      # loaded once the Workshop autoload is there


func _initialize(): run.call_deferred()


func check(ok: bool, what: String):
	print("PASS " if ok else "FAIL ",what)
	failures += int(not ok)


## `ids` stacked, bottom first.
func stack(ids: Array) -> Array:
	var w = root.get_node("Workshop")
	var rows := []
	var y := 0.0
	for id in ids:
		var h: float = w.CATALOG[id].height
		rows.append(w.item(id,Vector3.UP*(y+h*.5)))
		y += h
	return rows


## `id` on the side of row `on`, `turn` quarter turns around it (3: in front of the +Z hatch).
func hang(rows: Array, id: String, on: int, turn: float) -> Array:
	var w = root.get_node("Workshop")
	var row: Dictionary = w.item(id,rows[on].pos+Vector3.RIGHT.rotated(Vector3.UP,turn*PI/2)*(w.part(rows[on]).radius+w.CATALOG[id].radius))
	row.turn = turn
	rows.append(row)
	return rows


func run():
	Hatch = load("res://scripts/flight/eva_hatch.gd")
	var w = root.get_node("Workshop")
	for file in DirAccess.get_files_at("res://data"):
		if not file.ends_with(".json"): continue
		check(w.decode(FileAccess.get_file_as_string("res://data/"+file)),file)
		var lines = Hatch.warnings(w.layout)
		check(lines.is_empty(),"%s: every hatch opens %s" % [file,lines])
	var pods := ["engine","tank","passenger","capsule"]
	check(Hatch.warnings(stack(pods)).is_empty(),"Bare stack: nothing to say")
	var line = Hatch.warnings(hang(stack(pods),"solar",2,3))
	check(line.size()==1 and line[0]=="Hatch blocked by a solar array: nobody gets out of the C-02","Solar array on the pod: "+str(line))
	line = Hatch.warnings(hang(stack(pods),"leg",3,3))
	check(line.size()==1 and line[0].ends_with("nobody gets out of the P-01"),"Leg on the capsule: "+str(line))
	check(Hatch.warnings(hang(stack(pods),"solar",2,0)).is_empty() and Hatch.warnings(hang(stack(pods),"solar",2,1)).is_empty(),"On the other sides it is welcome")
	check(Hatch.warnings(hang(stack(pods),"ladder",2,3)).is_empty(),"A ladder leads to the hatch, it does not shut it")
	var vista := ["heavy","wide","lounge"]
	line = Hatch.warnings(hang(stack(vista),"solar",2,3))
	check(line.size()==1 and "one stays inside the C-04" in line[0],"One side of the Vista: "+str(line))
	line = Hatch.warnings(hang(hang(stack(vista),"solar",2,3),"solar",2,1))
	check(line.size()==1 and "nobody gets out of the C-04" in line[0],"Both sides: "+str(line))
	# The console and the flight agree.
	w.layout = hang(stack(pods),"solar",2,3)
	w.stages = 1
	change_scene_to_file("res://scenes/hall.tscn")
	await scene_changed
	var hall = current_scene
	for i in 20: await physics_frame
	hall.console_panel.refresh()
	check("Hatch blocked by a solar array" in hall.status.text and not hall.launch.disabled,"Console: %s (launch stays open)" % hall.status.text.replace("\n"," / "))
	change_scene_to_file("res://scenes/launch.tscn")
	await scene_changed
	var f = current_scene
	for i in 12: await physics_frame
	var b = f.boarding
	f.launched = true
	f.rocket.freeze = true
	f.rocket.on_ground = false
	f.rocket.position = Vector3.UP*90000
	f.rocket.linear_velocity = Vector3.RIGHT*sqrt(f.world.mu/(f.world.radius+90000))
	f.rocket.throttle = 0
	for h in b.hatches():
		b.enter_seat(h.uid,h.kind)
		check(b.can_exit()==(h.kind=="pilot"),"In flight, %s: %s" % [h.kind,b.exit_state()[1]])
	print("Failures: ",failures)
	quit(int(failures>0))
