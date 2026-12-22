extends SceneTree
## Regenerates the shipped map sheets after a terrain change:
##   godot --headless --path . --script res://scripts/map/bake_globe.gd [-- globe,poles,relief,relief_poles,clouds,sky,kryos]
## Writes res://assets/map/chubterra_{globe,poles,relief,relief_poles}_<terrain key>.webp and
## chubterra_clouds.webp, deep_sky.webp, kryos.webp (independent of its terrain), then run an editor import (mipmaps on,
## lossy; relief, clouds and kryos VRAM compressed, high quality: copy the previous .import params).

const GlobeBake = preload("res://scripts/fx/globe_bake.gd")
const CW := 2048
const CH := 1024
var cloud_rows: Array = []
var vortices: Array = []   # [centre, radius rad, twist, share of the arms]

func _init() -> void:
	var failed := false
	var args := OS.get_cmdline_user_args()
	var ids := args[0].split(",") if args.size() else PackedStringArray(["globe","poles","relief","relief_poles","clouds","sky","kryos"])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/map"))
	for id in ids:
		var start := Time.get_ticks_msec()
		var own := {"clouds":[bake_clouds,GlobeBake.CLOUDS],"sky":[bake_sky,GlobeBake.DEEP_SKY],"kryos":[bake_kryos,GlobeBake.KRYOS]}
		var image: Image = own[id][0].call() if own.has(id) else GlobeBake.bake_image(id)
		var path: String = own[id][1] if own.has(id) else GlobeBake.shipped_path(id)
		var err := image.save_webp(ProjectSettings.globalize_path(path),true,.95 if id in GlobeBake.RELIEF or id in ["sky","kryos"] else .88)
		print("Map %s %dx%d baked in %d ms -> %s (%s)" % [id,image.get_width(),image.get_height(),Time.get_ticks_msec()-start,path,error_string(err)])
		failed = failed or err!=OK
	quit(int(failed))


## Cloud thickness on the equirectangular grid of the globe sheet: warped noise in climate
## bands, wound around a few cyclones.
func bake_clouds() -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = 34
	while vortices.size()<9:
		var lat := rng.randf_range(12,52)*(1 if vortices.size()%2 else -1)
		var d: Vector3 = Terrain._frame(lat,rng.randf()*360.0)[0]
		var size := lerpf(.15,.40,pow(rng.randf(),1.6))
		if vortices.any(func(v): return d.angle_to(v[0])<(size+v[1])*.85): continue
		vortices.append([d,size,rng.randf_range(3.2,5.0)*(1.0 if lat>0 else -1.0),rng.randf_range(.65,1.0)])
	cloud_rows.resize(CH)
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(_cloud_row,CH,-1,true,"clouds"))
	var data := PackedByteArray()
	for row in cloud_rows: data.append_array(row)
	return Image.create_from_data(CW,CH,false,Image.FORMAT_L8,data)


func _cloud_row(j: int) -> void:
	var puff := FastNoiseLite.new()
	puff.seed = 341
	puff.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	puff.frequency = 3.1
	puff.fractal_octaves = 7
	puff.fractal_gain = .53
	var warp := FastNoiseLite.new()
	warp.seed = 77
	warp.frequency = 1.9
	warp.fractal_octaves = 3
	var climate := FastNoiseLite.new()
	climate.seed = 12
	climate.frequency = .95
	climate.fractal_octaves = 2
	var tuft := FastNoiseLite.new()
	tuft.seed = 9
	tuft.noise_type = FastNoiseLite.TYPE_CELLULAR
	tuft.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	tuft.frequency = 13.0
	tuft.fractal_octaves = 3
	var row := PackedByteArray()
	row.resize(CW)
	for i in CW:
		var d := GlobeBake.direction((i+.5)/CW,(j+.5)/CH)
		var p := d
		var storm := 0.0
		var arms := 0.0
		for v in vortices:
			var c: Vector3 = v[0]
			var r := d.angle_to(c)/float(v[1])
			if r>=1.0: continue
			var edge := (1.0-r)*(1.0-r)*(1.0+2.0*r)
			p = p.rotated(c,float(v[2])*edge)
			var east := Vector3(0,0,1).cross(c).normalized()
			var spin := atan2(p.dot(c.cross(east)),p.dot(east))
			var wave := .5+.5*cos(2.0*spin+3.0*signf(v[2])*log(r+.08))
			arms = (wave*1.05-.42)*smoothstep(1.0,.45,r)+.55*smoothstep(.34,.12,r)
			arms -= 1.5*smoothstep(.075,.03,r)
			storm = smoothstep(1.0,.55,r)*float(v[3])
		var w := Vector3(warp.get_noise_3dv(p),warp.get_noise_3dv(p+Vector3(7,1,3)),warp.get_noise_3dv(p+Vector3(2,9,5)))
		var q := p+w*.19
		# Streets run east-west, so stretch along the parallels.
		var n := puff.get_noise_3d(q.x*.8,q.y*.8,q.z*1.75)
		var bands := .10*cos(absf(d.z)*11.0)+.33*climate.get_noise_3dv(d+w*.2)
		var billow := tuft.get_noise_3d(q.x,q.y,q.z*1.3)
		var cover := lerpf(n*1.05+.17*billow+bands+.07,n*.62+.12*billow+arms*.62+.07,storm)
		row[i] = clampi(roundi(255.0*smoothstep(-.02,.78,cover)),0,255)
	cloud_rows[j] = row


func _rows(job: Callable, format: Image.Format) -> Image:
	cloud_rows.clear()
	cloud_rows.resize(CH)
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(job,CH,-1,true,"sheet"))
	var data := PackedByteArray()
	for row in cloud_rows: data.append_array(row)
	return Image.create_from_data(CW,CH,false,format,data)


static func _noise(noise_seed: int, frequency: float, octaves: int, ridged := false) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = noise_seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = frequency
	n.fractal_octaves = octaves
	if ridged: n.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	return n


# --- deep sky: u runs along the galactic plane with the core at .5, v across it -------------

const SKY_GAIN := 5.0            # horizon.gdshader divides by it again
const CORE := Vector3(.80,.58,.0094)
const GALACTIC := Vector3(.39,-.55,.74)
## Direction, radius (rad), body and heart colours.
const NEBULAE := [
	[Vector3(-.62,.30,.72),.34,Color(.004,.024,.029),Color(.022,.052,.050)],
	[Vector3(.30,-.86,-.42),.30,Color(.023,.006,.020),Color(.048,.022,.037)],
	[Vector3(.55,.18,-.82),.25,Color(.024,.012,.004),Color(.050,.032,.016)],
]


func bake_sky() -> Image:
	return _rows(_sky_row,Image.FORMAT_RGB8)


func _sky_row(j: int) -> void:
	var clump := _noise(501,3.2,6)
	var lanes := _noise(502,3.6,5,true)
	var wide := _noise(503,1.3,3)
	var dust := _noise(504,70.0,2)
	var gas := _noise(505,4.6,6)
	var thread := _noise(506,5.5,5,true)
	var pole := GALACTIC.normalized()
	var core := CORE.slide(pole).normalized()
	var side := pole.cross(core)
	var row := PackedByteArray()
	row.resize(CW*3)
	var lat := (.5-(j+.5)/CH)*PI
	for i in CW:
		var lon := ((i+.5)/CW-.5)*TAU
		var d := (core*cos(lon)+side*sin(lon))*cos(lat)+pole*sin(lat)
		var w := Vector3(wide.get_noise_3dv(d),wide.get_noise_3dv(d+Vector3(5,2,1)),wide.get_noise_3dv(d+Vector3(1,7,3)))
		var q := d+w*.16
		var bulge := exp(-lon*lon/.42)
		var b := lat+.15*w.x+.03*sin(lon*2.0)+.05*clump.get_noise_3dv(d*.8)
		var half := (.105+.10*bulge)*(1.0+.9*w.y)
		var band := exp(-b*b/(half*half))
		var n := clump.get_noise_3dv(q)
		var c := Color(.017,.021,.034).lerp(Color(.026,.0245,.027),clampf(.45+.55*bulge+n*.5,0,1))
		c *= band*(.62+1.1*n+.5*bulge)*(.92+.4*dust.get_noise_3dv(d))
		c += Color(.078,.050,.029)*exp(-lon*lon/.11-b*b/.0105)*(.8+.6*n)
		# Dark lanes run down the middle and fray towards the edges.
		var lane := smoothstep(.02,.62,lanes.get_noise_3dv(q*Vector3(1,1,1)+w*.08)+.45*exp(-b*b/.0011)-.10)
		c *= 1.0-.86*lane*exp(-b*b/(half*half*.42))
		for neb in NEBULAE:
			var axis: Vector3 = neb[0].normalized()
			var r := d.angle_to(axis)/float(neb[1])
			if r>1.5: continue
			var g := gas.get_noise_3dv(d+w*.22)
			var shape := (.80*smoothstep(1.0,.05,r+.85*g+.1)+.28*exp(-r*r*3.2))*smoothstep(1.5,.9,r)
			var f := thread.get_noise_3dv(d+w*.30)*.5+.5
			var veil: Color = neb[2]
			veil = veil.lerp(neb[3],smoothstep(.62,.1,r+.4*g))
			c += veil*shape*(.35+1.15*f*f)*(1.0-.75*smoothstep(.12,.42,gas.get_noise_3dv(d*1.7+Vector3(3,3,3)+w*.2)))
		c = Color(maxf(c.r,0),maxf(c.g,0),maxf(c.b,0))+Color(.0006,.0009,.0021)*(1.0+1.1*w.z+.9*n)+Color(.0035,.0045,.0085)*exp(-b*b/.16)*(.6+.8*n)
		var s := Color(minf(c.r*SKY_GAIN,1),minf(c.g*SKY_GAIN,1),minf(c.b*SKY_GAIN,1)).linear_to_srgb()
		# Dither: dark gradients would band in 8 bits.
		var grain := fposmod(sin(i*12.9898+j*78.233)*43758.5453,1.0)
		row[i*3] = clampi(int(s.r*255.0+grain),0,255)
		row[i*3+1] = clampi(int(s.g*255.0+grain),0,255)
		row[i*3+2] = clampi(int(s.b*255.0+grain),0,255)
	cloud_rows[j] = row


# --- Kryos: the true relief of Terrain.frost() with painted craters and cracks ---------------

const KR := 75000.0
var craters: Array = []    # [centre, radius rad, reach of the rays in radii, phase]
var lineae: Array = []     # [pole, offset, width, middle, half length]


func bake_kryos() -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = 71
	craters.clear()
	while craters.size()<64:
		var d := Vector3(rng.randfn(),rng.randfn(),rng.randfn()).normalized()
		var size := lerpf(.016,.17,pow(rng.randf(),4.2))
		if craters.any(func(c): return d.angle_to(c[0])<(size+c[1])*1.15): continue
		var young := craters.size()%9==0
		craters.append([d,maxf(size,.045) if young else size,rng.randf_range(5,8) if young else 0.0,rng.randf()*TAU])
	lineae.clear()
	for i in 17:
		var pole := Vector3(rng.randfn(),rng.randfn(),rng.randfn()).normalized()
		var middle := pole.cross(Vector3(rng.randfn(),rng.randfn(),rng.randfn())).normalized()
		lineae.append([pole,rng.randf_range(-.35,.35),rng.randf_range(.005,.0115),middle,rng.randf_range(.5,1.5)])
	return _rows(_kryos_row,Image.FORMAT_RGBA8)


func _kryos_row(j: int) -> void:
	var plains := _noise(611,1.5,5)
	var fine := _noise(612,9.0,5)
	var warp := _noise(613,3.0,3)
	var row := PackedByteArray()
	row.resize(CW*4)
	var step := .0015
	for i in CW:
		var d := GlobeBake.direction((i+.5)/CW,(j+.5)/CH)
		var east := Vector3(d.y,-d.x,0).normalized()
		var north := d.cross(east)
		var grad := Vector2(Terrain.frost(d+east*step)-Terrain.frost(d-east*step),Terrain.frost(d+north*step)-Terrain.frost(d-north*step))/(2.0*step*KR)
		var n := plains.get_noise_3dv(d)
		var f := fine.get_noise_3dv(d)
		var tone := .86+.10*f
		tone -= .40*smoothstep(.02,.24,n+.25*f)                      # old blue-grey plains
		# frost() is a regular lattice of ridges. Seen from space only belts of them stand out.
		var belt := smoothstep(-.02,.30,plains.get_noise_3dv(d*1.3+Vector3(6,2,4))+.35*f)
		tone = lerpf(tone,.08+.16*(f+.5),smoothstep(.13,.34,grad.length()+.16*f)*belt)
		grad *= .16+.84*belt
		var blue := 0.0
		var w := Vector3(warp.get_noise_3dv(d),warp.get_noise_3dv(d+Vector3(4,1,2)),warp.get_noise_3dv(d+Vector3(2,6,1)))
		var bent := (d+w*.075).normalized()
		for l in lineae:
			var off := absf(bent.dot(l[0])-float(l[1]))
			var wide: float = l[2]
			if off>wide*5.0: continue
			var along := acos(clampf(bent.slide(l[0]).normalized().dot(l[3]),-1,1))/float(l[4])
			if along>1.0: continue
			var narrow := wide*(1.0-along*along)*(.75+.8*f)
			blue = maxf(blue,1.0-smoothstep(narrow*.35,maxf(narrow,.0004),off))
			tone = lerpf(tone,.97,.65*smoothstep(narrow*3.6,narrow*1.4,off)*(1.0-along))
		for c in craters:
			var angle: float = d.angle_to(c[0])
			var size: float = c[1]
			var reach: float = maxf(c[2],1.9)
			if angle>size*reach: continue
			var r := angle/size
			var out: Vector3 = (d-c[0]*d.dot(c[0])).normalized() if r>.001 else east
			var ref: Vector3 = Vector3(0,0,1).cross(c[0]).normalized()
			var a: float = atan2(out.dot(c[0].cross(ref)),out.dot(ref))+c[3]
			if c[2]>0.0:
				var ray := pow(.5+.5*sin(a*9.0+3.0*sin(a*2.0)+w.x*3.0),2.6)*.7+.3*pow(.5+.5*sin(a*23.0+1.0),3.0)
				tone = lerpf(tone,1.0,clampf((ray+smoothstep(1.9,1.0,r)*.8)*pow(1.0-r/reach,1.5)*1.25,0,1)*smoothstep(.8,1.0,r))
				blue *= 1.0-smoothstep(2.4,1.2,r)
			var wall := smoothstep(.52,.80,r)*smoothstep(1.03,.92,r)
			var apron := smoothstep(.96,1.05,r)*smoothstep(1.75,1.05,r)
			var rim := smoothstep(.86,.98,r)*smoothstep(1.16,1.02,r)
			var slope := wall*.40-apron*.13
			grad = grad*(1.0-.8*smoothstep(1.2,.9,r))+Vector2(out.dot(east),out.dot(north))*slope
			tone = lerpf(tone,.50+.12*f,smoothstep(.80,.62,r)*.85)      # smooth dark floor
			tone = lerpf(tone,.98,rim*.8)
			if size>.05:
				var peak := smoothstep(.20,.04,r)
				tone = lerpf(tone,.95,peak*.8)
				grad -= Vector2(out.dot(east),out.dot(north))*.3*smoothstep(.0,.06,r)*smoothstep(.20,.10,r)
			blue *= smoothstep(.85,1.05,r)
		# East and north lose their meaning on the axis.
		grad *= smoothstep(1.0,.985,absf(d.z))
		row[i*4] = clampi(roundi((.5+grad.x*GlobeBake.SLOPE_GAIN*.5)*255),0,255)
		row[i*4+1] = clampi(roundi((.5+grad.y*GlobeBake.SLOPE_GAIN*.5)*255),0,255)
		row[i*4+2] = clampi(roundi(tone*255),0,255)
		row[i*4+3] = clampi(roundi((.25+.75*blue)*255),0,255)   # WebP drops the colour under zero alpha
	cloud_rows[j] = row
