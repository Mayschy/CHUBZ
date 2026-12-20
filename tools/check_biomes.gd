extends SceneTree
## v0.0.22 biomes (fast suite): the snow caps, the desert and the alpine
## highland exist where expected, stay away from the pad and the stations, keep
## elevations in range, have no seams or cliffs between neighbouring points
## (also across the poles), keep the v0.0.21 colours in the locked area, and
## cost at most ~2x the v0.0.21 terrain (tools/terrain_legacy.gd).
##   godot --headless --path . --script res://tools/check_biomes.gd

const Legacy = preload("res://tools/terrain_legacy.gd")
const R := Terrain.RADIUS
const B := Terrain.Biome

var failures := 0
var t := Terrain.main()
var rng := RandomNumberGenerator.new()


func check(ok: bool, text: String) -> void:
	print(("PASS " if ok else "FAIL ")+text)
	if not ok:
		failures += 1


func _init() -> void:
	rng.seed = 2207
	var clock := Time.get_ticks_msec()
	regions()
	away_from_pad()
	ranges()
	continuity()
	poles()
	features()
	locked_colours()
	speed()
	print("Elapsed %.1f s" % ((Time.get_ticks_msec()-clock)/1000.0))
	print("Failures: %d" % failures)
	quit(1 if failures else 0)


func dir(lat: float, lon: float) -> Vector3:
	return Terrain._frame(lat,lon)[0]


## Random unit direction within `deg` degrees of `c`.
func near(c: Vector3, deg: float) -> Vector3:
	var a := deg_to_rad(deg)*sqrt(rng.randf())
	var side := c.cross(Vector3(rng.randfn(),rng.randfn(),rng.randfn())).normalized()
	return (c*cos(a)+side*sin(a)).normalized()


func random_dir() -> Vector3:
	return Vector3(rng.randfn(),rng.randfn(),rng.randfn()).normalized()


func regions() -> void:
	var cases := [
		["north snow cap",dir(80,0),12.0,B.SNOW],
		["south snow cap",dir(-80,150),12.0,B.SNOW],
		["desert",dir(Terrain.DESERT_AT.x,Terrain.DESERT_AT.y),10.0,B.DESERT],
		["alpine highland",dir(Terrain.ALPINE_AT.x,Terrain.ALPINE_AT.y),7.0,B.ALPINE],
		["temperate pad side",dir(0,0),25.0,B.TEMPERATE],
	]
	for c in cases:
		var hits := 0
		var n := 400
		for i in n:
			var d := near(c[1],c[2])
			if t.biome(d.x*R,d.y*R,d.z*R)==c[3]:
				hits += 1
		check(hits>=n*.95,"%s: %d/%d points are %s" % [c[0],hits,n,B.keys()[c[3]]])
	# Shares of the planet, for the report.
	var count := [0,0,0,0]
	for i in 20000:
		var d := random_dir()
		count[t.biome(d.x,d.y,d.z)] += 1
	print("  planet: temperate %.0f%%, snow %.0f%%, desert %.0f%%, alpine %.0f%%" % [count[0]/200.0,count[1]/200.0,count[2]/200.0,count[3]/200.0])
	check(count[1]>1000 and count[2]>600 and count[3]>300,"every new biome covers a real share of the planet")
	# Height does not matter: the same biome 3 km up.
	var same := true
	for i in 300:
		var d := random_dir()
		same = same and t.biome(d.x*R,d.y*R,d.z*R)==t.biome(d.x*(R+3000),d.y*(R+3000),d.z*(R+3000))
	check(same,"biome() depends on the direction only")


## The new regions must be far from the places players start and land.
func away_from_pad() -> void:
	var places := [["pad",Vector3.UP]]
	for s in Stations.LEGACY:
		places.append([s.title,Stations.direction(s)])
	for place in places:
		var worst := Vector3.ZERO
		for i in 3000:
			var d := near(place[1],rad_to_deg(150000.0/R))
			var w := t.biome_weights(d.x,d.y,d.z)
			worst = Vector3(maxf(worst.x,w.x),maxf(worst.y,w.y),maxf(worst.z,w.z))
		check(worst==Vector3.ZERO,"no new biome within 150 km of %s %s" % [place[0],worst])
	# Nearest new ground, for the report: march out along 72 bearings.
	for place in places:
		var c: Vector3 = place[1]
		var nearest := INF
		var east := Vector3(0,0,1).cross(c).normalized()
		var north := c.cross(east)
		for k in 72:
			var a := k*TAU/72
			var side := east*cos(a)+north*sin(a)
			var km := 150.0
			while km<900.0:
				var d := c*cos(km*1000.0/R)+side*sin(km*1000.0/R)
				var w := t.biome_weights(d.x,d.y,d.z)
				if w.x+w.y+w.z>.05:
					nearest = minf(nearest,km)
					break
				km += 5.0
		print("  nearest biome border from %s: %.0f km" % [place[0],nearest])


func ranges() -> void:
	var other := Terrain.new()
	var lo := INF
	var hi := -INF
	var stable := true
	var wet := 0
	var n := 12000
	for i in n:
		var d := random_dir()*R
		var e := t.elevation(d.x,d.y,d.z)
		lo = minf(lo,e)
		hi = maxf(hi,e)
		if e<Terrain.SEA:
			wet += 1
		if i%4==0 and other.elevation(d.x,d.y,d.z)!=e:
			stable = false
	print("  planet elevations %.1f .. %.1f m, water %.1f%%" % [lo,hi,100.0*wet/n])
	check(lo>=Terrain.SEA-40.0 and hi<=Terrain.TOP,"elevations within [SEA-40, TOP]")
	check(wet>n/4 and wet<n/2,"open water still covers a quarter to half the planet")
	check(stable,"deterministic across Terrain instances")
	# The highest ground in each new region, by a coarse search.
	for c in [["alpine",dir(Terrain.ALPINE_AT.x,Terrain.ALPINE_AT.y),14.0,3000.0],["north ice sheet",dir(85,0),8.0,900.0]]:
		var top := -INF
		for i in 4000:
			var d: Vector3 = near(c[1],c[2])*R
			top = maxf(top,t.elevation(d.x,d.y,d.z))
		check(top>c[3] and top<=Terrain.TOP,"%s rises to %.0f m" % [c[0],top])


## Neighbouring points 12 m apart never differ by more than a 4:1 slope, in
## and around the new regions and on their borders.
func continuity() -> void:
	var step := 12.0
	var worst := 0.0
	var worst_at := Vector3.ZERO
	var weight := 0.0
	var centres := [dir(80,0),dir(-80,150),dir(Terrain.DESERT_AT.x,Terrain.DESERT_AT.y),dir(Terrain.ALPINE_AT.x,Terrain.ALPINE_AT.y),dir(62,-40),dir(-58,60),dir(Terrain.DESERT_AT.x+16,Terrain.DESERT_AT.y),dir(Terrain.ALPINE_AT.x-15,Terrain.ALPINE_AT.y)]
	for i in 6000:
		var d := near(centres[i%centres.size()],22.0)
		var side := d.cross(random_dir()).normalized()
		var p := d*R
		var q := (d*R+side*step).normalized()*R
		var dz := absf(t.elevation(p.x,p.y,p.z)-t.elevation(q.x,q.y,q.z))
		if dz>worst:
			worst = dz
			worst_at = d
		var w1 := t.biome_weights(p.x,p.y,p.z)
		var w2 := t.biome_weights(q.x,q.y,q.z)
		weight = maxf(weight,(w1-w2).abs().length())
	var lat := rad_to_deg(asin(worst_at.z))
	var lon := rad_to_deg(atan2(worst_at.x,worst_at.y))
	check(worst<step*4.0,"no jumps between neighbours 12 m apart (worst %.1f m at %.1f, %.1f)" % [worst,lat,lon])
	check(weight<.01,"biome weights change smoothly (worst %.4f per 12 m)" % weight)


## The poles are ordinary points: walk straight over each one.
func poles() -> void:
	for sgn in [1.0,-1.0]:
		var worst := 0.0
		for k in 6:
			var a := k*PI/6
			var side := Vector3(cos(a),sin(a),0)
			var prev := INF
			for i in range(-200,201):
				var ang := i*10.0/R
				var d := Vector3(0,0,sgn)*cos(ang)+side*sin(ang)
				var e := t.elevation(d.x*R,d.y*R,d.z*R)
				if prev!=INF:
					worst = maxf(worst,absf(e-prev))
				prev = e
		check(worst<40.0 and t.biome(0,0,sgn*R)==B.SNOW,"%s pole: snow, no seam (worst %.1f m per 10 m)" % ["north" if sgn>0 else "south",worst])


func features() -> void:
	# Frozen sea: polar sea floors are capped by ice.
	var sea := 0
	var ice := 0
	for i in 4000:
		var d := near(dir(-90,0) if i%2 else dir(90,0),25.0)
		var w := t.biome_weights(d.x,d.y,d.z)
		if w.x<.99:
			continue
		var p := d*R
		var shelf := t.continents.get_noise_3d(p.x,p.y,p.z)+.065*t.hills.get_noise_3d(p.x,p.y,p.z)
		if shelf< -.2:
			sea += 1
			if t.elevation(p.x,p.y,p.z)>Terrain.SEA:
				ice += 1
	check(sea>100 and ice>sea*.85,"polar seas are frozen (%d of %d sea points under ice)" % [ice,sea])
	# The desert has no lakes: away from its coasts nothing is under water.
	var dry := 0
	var wet := 0
	for i in 3000:
		var d := near(dir(Terrain.DESERT_AT.x,Terrain.DESERT_AT.y),14.0)
		if t.biome_weights(d.x,d.y,d.z).y<.99:
			continue
		var p := d*R
		var shelf := t.continents.get_noise_3d(p.x,p.y,p.z)+.065*t.hills.get_noise_3d(p.x,p.y,p.z)
		if shelf> -.1:
			dry += 1
			if t.elevation(p.x,p.y,p.z)<Terrain.SEA:
				wet += 1
	check(dry>500 and wet==0,"no lakes in the desert (%d inland points, %d wet)" % [dry,wet])
	# Volcano craters: the summit sits below its rim.
	var craters := 0
	for v in t.volcanoes:
		var d: Vector3 = v[0]
		var east: Vector3 = v[3]
		var r: float = v[2]*.09
		var centre := t.elevation(d.x*R,d.y*R,d.z*R)
		var rim := (d*R+east*r).normalized()*R
		if t.elevation(rim.x,rim.y,rim.z)>centre+50.0 and centre>1500.0:
			craters += 1
	check(craters==t.volcanoes.size(),"%d volcanoes with summit craters" % craters)


## Within Terrain.LOCK of the pad and the stations the colours are the
## v0.0.21 ones (tools/terrain_baseline.json points).
func locked_colours() -> void:
	var old := Legacy.new()
	var rows = JSON.parse_string(FileAccess.get_file_as_string("res://tools/terrain_baseline.json"))
	var bad := 0
	for r in rows:
		var steep := rng.randf()
		var e: float = r[3]
		var a := t.shade(e,steep,r[0],r[1],r[2])
		var b := old.shade(e,steep,r[0],r[1],r[2])
		if not a.is_equal_approx(b):
			bad += 1
	check(bad==0,"locked ground keeps its v0.0.21 colours (%d of %d differ)" % [bad,rows.size()])


func speed() -> void:
	var pts := PackedVector3Array()
	for i in 12000:
		pts.append(random_dir()*R)
	var old := Legacy.new()
	var fresh := Terrain.new()
	var best := [INF,INF]
	for round in 3:
		for k in 2:
			var terrain = old if k==0 else fresh
			var start := Time.get_ticks_usec()
			for p in pts:
				var e: float = terrain.elevation(p.x,p.y,p.z)
				terrain.shade(e,.2,p.x,p.y,p.z)
			best[k] = minf(best[k],float(Time.get_ticks_usec()-start)/pts.size())
	var ratio: float = best[1]/best[0]
	check(ratio<2.2,"elevation + shade: %.2f us per point, v0.0.21 %.2f us (%.2fx)" % [best[1],best[0],ratio])
	var biome_cost := INF
	for round in 2:
		var start := Time.get_ticks_usec()
		for p in pts:
			fresh.biome(p.x,p.y,p.z)
		biome_cost = minf(biome_cost,float(Time.get_ticks_usec()-start)/pts.size())
	check(biome_cost<1.5,"biome() %.2f us per point" % biome_cost)
