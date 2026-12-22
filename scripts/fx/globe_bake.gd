extends RefCounted
## Bakes Chubterra's real terrain (Terrain.elevation) into the map globe's colour
## maps: lake blues, beaches, lowland greens, forests, highland browns, rock and
## snow, with north-west hill shading.
##
## Two sheets, both keyed by the terrain so a terrain change never shows a stale map:
##   globe - equirectangular W x H. Pole axis is planet +Z, so the launch pad
##           (planet +Y) sits on the equator at u = 0.5. For a unit direction d:
##           lon = atan2(d.x, d.y), lat = asin(d.z), u = lon/TAU + .5, v = .5 - lat/PI
##   poles - two azimuthal-equidistant caps side by side (north left, south
##           right), CAP radians of colatitude from the centre to the edge. They
##           replace the stretched equirectangular rows near the poles.
## Sources, fastest first: memory, the shipped maps in res://assets/map/, the
## user:// cache, and finally a threaded bake (several seconds). Headless runs
## never bake.

const W := 4096
const H := 2048
const S := 1024          # one polar cap is S x S
const CAP := 0.56        # radians of colatitude covered by a cap (32 degrees)
const VERSION := 6         # v0.0.22: biomes

## Relief sheets for the sky shader, same layouts as globe and poles. R, G: slope along
## east and north (planet X and Y on the caps), .5 + slope*SLOPE_GAIN/2. B: height, see
## _relief_row. Shipped only; without them the planet is drawn smooth.
const RELIEF := ["relief","relief_poles"]
const SLOPE_GAIN := 1.6
const CLOUDS := "res://assets/map/chubterra_clouds.webp"
## Independent of Chubterra's terrain (bake_globe.gd): deep sky around the galactic plane, and
## Kryos (R, G slopes as above, B dark rock 0 .. snow 1, A blue ice cracks).
const DEEP_SKY := "res://assets/map/deep_sky.webp"
const KRYOS := "res://assets/map/kryos.webp"

static var texture: Texture2D
static var poles: Texture2D
static var relief: Dictionary = {}
static var _baker: RefCounted

var sheet := ""
var round_sheet := true
var width := 0
var height := 0
var rows: Array = []
var colours: Array = []
var task := -1
var stage := 0
var queue: Array = []


static func key() -> String:
	var t := Terrain.main()
	var raw := "%d_%d_%d_%d_%d_%d_%d_%.3f_%.0f_%.0f_%.0f" % [VERSION,t.hills.seed,t.ridges.seed,t.basins.seed,W,H,S,CAP,Terrain.RADIUS,Terrain.TOP,Terrain.SEA*10]
	return (raw+"_"+str(t.continents.seed)).md5_text().substr(0,10)


static func shipped_path(id: String) -> String:
	return "res://assets/map/chubterra_%s_%s.webp" % [id,key()]


static func cache_path(id: String) -> String:
	return "user://chubterra_%s_%s.png" % [id,key()]


## Starts loading or baking. Returns the globe texture once both sheets exist, else null.
## Start loading the shipped globe textures in the background (map._ready),
## so the first M press does not freeze ~0.4 s loading 4K textures.
static func warm() -> void:
	if DisplayServer.get_name()=="headless" or (texture and poles):
		return
	for path in [shipped_path("globe"),shipped_path("poles"),shipped_path("relief"),shipped_path("relief_poles"),CLOUDS,DEEP_SKY,KRYOS]:
		if ResourceLoader.exists(path) and ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			ResourceLoader.load_threaded_request(path)


## Relief, polar relief, cloud, deep sky and Kryos sheets, in this order. Empty while they
## load in the background, null entries for missing files.
static func extras() -> Array:
	if relief.is_empty():
		var paths := [shipped_path("relief"),shipped_path("relief_poles"),CLOUDS,DEEP_SKY,KRYOS]
		for path in paths:
			if ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				return []
		for path in paths:
			relief[path] = null
			if ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_LOADED:
				relief[path] = ResourceLoader.load_threaded_get(path)
			elif ResourceLoader.exists(path):
				relief[path] = load(path)
	return relief.values()


static func _loading() -> bool:
	for id in ["globe","poles"]:
		if ResourceLoader.load_threaded_get_status(shipped_path(id))==ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return true
	return false


static func poll() -> Texture2D:
	if texture and poles:
		return texture
	if DisplayServer.get_name()=="headless":
		return null
	if _baker==null and _loading():
		return null              # the simplified globe shows until the textures arrive
	if _baker==null:
		texture = _load("globe",W)
		poles = _load("poles",S*2)
		if texture and poles:
			return texture
		_baker = new()
		if texture==null: _baker.queue.append("globe")
		if poles==null: _baker.queue.append("poles")
		_baker._next()
		return null
	_baker._advance()
	return texture if poles else null


static func _load(id: String, expected: int) -> Texture2D:
	var shipped := shipped_path(id)
	if ResourceLoader.exists(shipped):
		if ResourceLoader.load_threaded_get_status(shipped)==ResourceLoader.THREAD_LOAD_LOADED:
			var loaded: Texture2D = ResourceLoader.load_threaded_get(shipped)
			if loaded: return loaded
		var tex: Texture2D = load(shipped)
		if tex: return tex
	var path := cache_path(id)
	if FileAccess.file_exists(path):
		var img := Image.load_from_file(path)
		if img and img.get_width()==expected:
			img.generate_mipmaps()
			return ImageTexture.create_from_image(img)
	return null


## Blocking bake for tools.
static func bake_image(id: String) -> Image:
	var b = new()
	b._setup(id)
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(b._elevation_row,b.height,-1,true,"globe elevations"))
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(b._relief_row if id in RELIEF else b._colour_row,b.height,-1,true,"globe colours"))
	return b._image()


func _setup(id: String) -> void:
	sheet = id
	round_sheet = id in ["globe","relief"]
	width = W if round_sheet else S*2
	height = H if round_sheet else S
	rows.resize(height)
	colours.resize(height)
	stage = 0


func _next() -> void:
	if queue.is_empty():
		return
	_setup(queue.pop_front())
	task = WorkerThreadPool.add_group_task(_elevation_row,height,-1,false,"globe elevations")


func _advance() -> void:
	if task<0 or not WorkerThreadPool.is_group_task_completed(task):
		return
	WorkerThreadPool.wait_for_group_task_completion(task)
	task = -1
	if stage==0:
		stage = 1
		task = WorkerThreadPool.add_group_task(_colour_row,height,-1,false,"globe colours")
	elif stage==1:
		var image := _image()
		var saved := image.duplicate() as Image
		var path := cache_path(sheet)
		WorkerThreadPool.add_task(func(): saved.save_png(path),false,"globe cache")
		image.generate_mipmaps()
		var tex := ImageTexture.create_from_image(image)
		if sheet=="globe": texture = tex
		else: poles = tex
		_next()


func _image() -> Image:
	var data := PackedByteArray()
	for row in colours:
		data.append_array(row)
	rows.clear()
	colours.clear()
	return Image.create_from_data(width,height,false,Image.FORMAT_RGB8,data)


## Planet direction of an equirectangular texel centre.
static func direction(u: float, v: float) -> Vector3:
	var lon := (u-.5)*TAU
	var lat := (.5-v)*PI
	return Vector3(cos(lat)*sin(lon),cos(lat)*cos(lon),sin(lat))


## Planet direction of a polar-cap texel (i may run a little outside its cap).
static func cap_direction(i: float, j: float) -> Vector3:
	var south := i>=S
	var x := (i-(S if south else 0)+.5)/S*2-1
	var y := (j+.5)/S*2-1
	var rho := sqrt(x*x+y*y)
	var theta := rho*CAP
	var k := sin(theta)/rho if rho>1e-6 else CAP
	return Vector3(x*k,y*k,-cos(theta) if south else cos(theta))


func _dir(i: int, j: int) -> Vector3:
	if round_sheet:
		return direction((posmod(i,W)+.5)/W,(clampi(j,0,H-1)+.5)/H)
	return cap_direction(i,clampi(j,0,S-1))


func _elevation_row(j: int) -> void:
	var t := Terrain.new()
	var row := PackedFloat32Array()
	row.resize(width)
	for i in width:
		var d := _dir(i,j)*Terrain.RADIUS
		row[i] = t.elevation(d.x,d.y,d.z)
	rows[j] = row


## Map palette by elevation (metres above datum). Lakes sit below Terrain.SEA.
## v0.0.22: `w` is Terrain.biome_weights() (snow, desert, alpine); each biome
## has its own map palette, blended across the borders.
static func paint(e: float, w := Vector3.ZERO) -> Color:
	var c := _paint_temperate(e)
	if w.x>0.0:
		c = c.lerp(_paint_polar(e,w.x),smoothstep(.25,.6,w.x))
	if w.y>0.0:
		c = c.lerp(_paint_desert(e),smoothstep(.2,.6,w.y))
	if w.z>0.0:
		c = c.lerp(_paint_alpine(e),smoothstep(.25,.6,w.z))
	return c


static func _paint_temperate(e: float) -> Color:
	if e<Terrain.SEA:
		var depth := clampf((Terrain.SEA-e)/30.0,0,1)
		return Color("#4fa6cf").lerp(Color("#174c8a"),sqrt(depth))
	if e<Terrain.SEA+9:
		return Color("#d9c98f")
	var c := Color("#8cc05a")
	c = c.lerp(Color("#5f9e45"),smoothstep(30,140,e))
	c = c.lerp(Color("#3f7838"),smoothstep(150,280,e))
	c = c.lerp(Color("#8d9150"),smoothstep(300,440,e))
	c = c.lerp(Color("#97754d"),smoothstep(440,600,e))
	c = c.lerp(Color("#857467"),smoothstep(620,800,e))
	c = c.lerp(Color("#665b54"),smoothstep(820,1540,e))
	c = c.lerp(Color("#9eabb3"),smoothstep(1540,2260,e))
	return c.lerp(Color("#f5f8fb"),smoothstep(2260,2680,e))


static func _paint_polar(e: float, w: float) -> Color:
	if e<Terrain.SEA:
		var depth := clampf((Terrain.SEA-e)/30.0,0,1)
		return Color("#5d9ec0").lerp(Color("#1c4a72"),sqrt(depth))
	if e<Terrain.SEA+9:
		return Color("#d6e9f3")                       # sea ice, frozen lakes
	var c := Color("#9a9a74").lerp(Color("#f1f6fa"),smoothstep(.45,.8,w))   # tundra -> snow
	c = c.lerp(Color("#e2ecf5"),smoothstep(150,600,e)*.6)
	return c.lerp(Color("#f6fafc"),smoothstep(700,1300,e))


static func _paint_desert(e: float) -> Color:
	if e<Terrain.SEA:
		var depth := clampf((Terrain.SEA-e)/30.0,0,1)
		return Color("#57b8c9").lerp(Color("#1a5488"),sqrt(depth))
	if e<Terrain.SEA+9:
		return Color("#f2e4b8")
	var c := Color("#f4dfaa")
	c = c.lerp(Color("#ecc98c"),smoothstep(60,220,e))
	c = c.lerp(Color("#dca865"),smoothstep(240,360,e))
	return c.lerp(Color("#c0703f"),smoothstep(380,520,e))


static func _paint_alpine(e: float) -> Color:
	if e<Terrain.SEA:
		var depth := clampf((Terrain.SEA-e)/30.0,0,1)
		return Color("#3f8fb4").lerp(Color("#123f6c"),sqrt(depth))
	if e<Terrain.SEA+9:
		return Color("#a9a184")
	var c := Color("#6f9a4c")
	c = c.lerp(Color("#8c8c5c"),smoothstep(500,800,e))
	c = c.lerp(Color("#57524f"),smoothstep(850,1350,e))
	c = c.lerp(Color("#3f3d40"),smoothstep(1500,2000,e)*.6)
	return c.lerp(Color("#f2f6fa"),smoothstep(2150,2550,e))


func _colour_row(j: int) -> void:
	var here: PackedFloat32Array = rows[j]
	var above: PackedFloat32Array = rows[maxi(j-1,0)]
	var below: PackedFloat32Array = rows[mini(j+1,height-1)]
	var light := Vector3(-.6,.6,.53).normalized()   # east, north, up: from the north-west
	var t := Terrain.new()
	var out := PackedByteArray()
	out.resize(width*3)
	for i in width:
		var e := here[i]
		var d := _dir(i,j)
		var c := paint(e,t.biome_weights(d.x,d.y,d.z))
		if e>=Terrain.SEA:
			var lo := i-1
			var hi := i+1
			if sheet=="globe":
				lo = posmod(lo,W)
				hi = posmod(hi,W)
			else:
				var base := S if i>=S else 0
				lo = maxi(lo,base)
				hi = mini(hi,base+S-1)
			var px := _dir(hi,j)-_dir(lo,j)
			var py := _dir(i,j+1)-_dir(i,j-1)
			var gx := (maxf(here[hi],Terrain.SEA)-maxf(here[lo],Terrain.SEA))/maxf(px.length()*Terrain.RADIUS,20.0)
			var gy := (maxf(below[i],Terrain.SEA)-maxf(above[i],Terrain.SEA))/maxf(py.length()*Terrain.RADIUS,20.0)
			var grad := px.normalized()*gx+py.normalized()*gy
			var east := Vector3(d.y,-d.x,0)
			east = east.normalized() if east.length()>1e-6 else Vector3.RIGHT
			var north := d.cross(east)
			var n := Vector3(-grad.dot(east)*14.0,-grad.dot(north)*14.0,1).normalized()
			var shade := clampf(.78+.5*(n.dot(light)-light.z),.5,1.3)
			# v0.0.22: gentler relief shading on snow and ice, or it turns grey.
			shade = lerpf(shade,1.0,smoothstep(.75,.95,c.get_luminance())*.45)
			c = Color(c.r*shade,c.g*shade,c.b*shade)
		out[i*3] = clampi(int(c.r*255),0,255)
		out[i*3+1] = clampi(int(c.g*255),0,255)
		out[i*3+2] = clampi(int(c.b*255),0,255)
	colours[j] = out


## Slopes and height of one row. Height: sea floor 0 .. waterline .25, then a square root
## up to TOP, so the coast crosses .25 steeply and stays crisp under bilinear filtering.
func _relief_row(j: int) -> void:
	var here: PackedFloat32Array = rows[j]
	var above: PackedFloat32Array = rows[maxi(j-1,0)]
	var below: PackedFloat32Array = rows[mini(j+1,height-1)]
	var sea := Terrain.SEA
	var out := PackedByteArray()
	out.resize(width*3)
	for i in width:
		var e := here[i]
		var d := _dir(i,j)
		var lo := posmod(i-1,W) if round_sheet else maxi(i-1,S if i>=S else 0)
		var hi := posmod(i+1,W) if round_sheet else mini(i+1,S*2-1 if i>=S else S-1)
		var px := _dir(hi,j)-_dir(lo,j)
		var py := _dir(i,j+1)-_dir(i,j-1)
		var gx := (maxf(here[hi],sea)-maxf(here[lo],sea))/maxf(px.length()*Terrain.RADIUS,20.0)
		var gy := (maxf(below[i],sea)-maxf(above[i],sea))/maxf(py.length()*Terrain.RADIUS,20.0)
		var grad := px.normalized()*gx+py.normalized()*gy
		var a := grad.x
		var b := grad.y
		if round_sheet:
			var east := Vector3(d.y,-d.x,0).normalized()
			a = grad.dot(east)
			b = grad.dot(d.cross(east))
		var h := .25*clampf((e-sea)/34.0+1.0,0.0,1.0) if e<sea else .25+.75*sqrt(clampf((e-sea)/(Terrain.TOP-sea),0.0,1.0))
		out[i*3] = clampi(roundi((.5+a*SLOPE_GAIN*.5)*255),0,255)
		out[i*3+1] = clampi(roundi((.5+b*SLOPE_GAIN*.5)*255),0,255)
		out[i*3+2] = clampi(roundi(h*255),0,255)
	colours[j] = out
