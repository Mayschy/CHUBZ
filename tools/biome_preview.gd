extends SceneTree
## v0.0.22 terrain previews without the 3D renderer (headless, a few seconds each):
##   godot --headless --path . --script res://tools/biome_preview.gd -- globe [width]
##       equirectangular map palette (GlobeBake.paint) with hill shading
##   godot --headless --path . --script res://tools/biome_preview.gd -- patch <lat> <lon> <km> [px] [name]
##       top-down view of Terrain.shade() colours lit from the north-west, centred
##       on a latitude/longitude (map convention: pad at 0, 0; north +Z; east +X);
##       --grid <metres> draws grid lines (darker through the centre)
## Writes builds/v22_biome/preview_*.png (not in git).

const GlobeBake = preload("res://scripts/fx/globe_bake.gd")
const R := Terrain.RADIUS

var out := ProjectSettings.globalize_path("res://builds/v22_biome/")
var width := 0
var height := 0
var rows: Array = []
var centre: Array = []     # [c, east, north]
var span := 0.0            # metres across the patch
var grid := 0.0            # metres between grid lines (--grid), 0 = none


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or args[0]=="globe":
		width = int(args[1]) if args.size()>1 else 1600
		height = width/2
		_run(_globe_row,"preview_globe.png")
	else:
		var lat := float(args[1])
		var lon := float(args[2])
		span = float(args[3])*1000.0
		width = int(args[4]) if args.size()>4 else 720
		height = width
		centre = Terrain._frame(lat,lon)
		var g := args.find("--grid")
		if g>=0 and g+1<args.size():
			grid = float(args[g+1])
		_run(_patch_row,"preview_%s.png" % (args[5] if args.size()>5 else "patch"))
	quit()


func _run(job: Callable, name: String) -> void:
	var start := Time.get_ticks_msec()
	rows.resize(height)
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(job,height,-1,true,"preview"))
	var data := PackedByteArray()
	for row in rows:
		data.append_array(row)
	var img := Image.create_from_data(width,height,false,Image.FORMAT_RGB8,data)
	img.save_png(out+name)
	print("%s %dx%d in %d ms" % [name,width,height,Time.get_ticks_msec()-start])


func _put(row: PackedByteArray, i: int, c: Color) -> void:
	row[i*3] = clampi(int(c.r*255),0,255)
	row[i*3+1] = clampi(int(c.g*255),0,255)
	row[i*3+2] = clampi(int(c.b*255),0,255)


func _globe_row(j: int) -> void:
	var t := Terrain.new()
	var row := PackedByteArray()
	row.resize(width*3)
	var step := PI/height*R
	for i in width:
		var d := GlobeBake.direction((i+.5)/width,(j+.5)/height)
		var e := t.elevation(d.x*R,d.y*R,d.z*R)
		var c := GlobeBake.paint(e,t.biome_weights(d.x,d.y,d.z))
		if e>=Terrain.SEA:
			var east := Vector3(d.y,-d.x,0)
			east = east.normalized() if east.length()>1e-6 else Vector3.RIGHT
			var north := d.cross(east)
			var de := (d+east*step/R).normalized()*R
			var dn := (d+north*step/R).normalized()*R
			var ge := (maxf(t.elevation(de.x,de.y,de.z),Terrain.SEA)-e)/step
			var gn := (maxf(t.elevation(dn.x,dn.y,dn.z),Terrain.SEA)-e)/step
			var n := Vector3(-ge*14.0,-gn*14.0,1).normalized()
			var light := Vector3(-.6,.6,.53).normalized()
			var k := clampf(.78+.5*(n.dot(light)-light.z),.5,1.3)
			k = lerpf(k,1.0,smoothstep(.75,.95,c.get_luminance())*.45)
			c = Color(c.r*k,c.g*k,c.b*k)
		_put(row,i,c)
	rows[j] = row


func _patch_point(t: Terrain, u: float, v: float) -> Vector3:
	var c: Vector3 = centre[0]
	var d: Vector3 = (c*R+centre[1]*u+centre[2]*v).normalized()
	var e := t.elevation(d.x*R,d.y*R,d.z*R)
	return d*(R+e)


func _patch_row(j: int) -> void:
	var t := Terrain.new()
	var row := PackedByteArray()
	row.resize(width*3)
	var px := span/width
	var sun := Vector3(-.55,.62,.56).normalized()     # east, north, up
	for i in width:
		var u := (i+.5-width*.5)*px
		var v := (height*.5-j-.5)*px
		var p := _patch_point(t,u,v)
		var up := p.normalized()
		var e := p.length()-R
		var h := minf(px,24.0)
		var pe := _patch_point(t,u+h,v)
		var pn := _patch_point(t,u,v+h)
		var n := (pe-p).cross(pn-p).normalized()
		if n.dot(up)<0: n = -n
		var steep := clampf(1.0-n.dot(up),0,1)*3.0
		var c := t.shade(e,steep,p.x,p.y,p.z)
		if e<Terrain.SEA:
			var depth := clampf((Terrain.SEA-e)/20.0,0,1)
			c = c.lerp(Color("#2e6f86").lerp(Color("#123a55"),depth),.78)
		else:
			var east: Vector3 = centre[1]
			var north: Vector3 = centre[2]
			var local := Vector3(n.dot(east),n.dot(north),n.dot(up))
			var k := .42+.78*maxf(local.dot(sun),0.0)
			c = Color(c.r*k,c.g*k,c.b*k)
		if grid>0.0 and (absf(fposmod(u+grid*.5,grid)-grid*.5)<px or absf(fposmod(v+grid*.5,grid)-grid*.5)<px):
			c = c.lerp(Color.BLACK,.75 if (absf(u)<px*2.0 or absf(v)<px*2.0) else .5)
		_put(row,i,c)
	rows[j] = row
