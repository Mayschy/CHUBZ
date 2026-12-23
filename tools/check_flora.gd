extends SceneTree
## v0.0.22 flora: vegetation models and placement.
## - every Flora kind builds, within its triangle budget;
## - inside the locked zone (30 km around the pad and stations) the scatter
##   places objects exactly where the pre-v22 generator did
##   (tools/flora_baseline.json), also with a biome forced, and adds no grass;
## - the wood around the pad (scripts/landscape.gd) thins out and avoids buildings;
## - each biome gets its own set beyond the locked zone;
## - no collision objects; shadows only on trees.
## godot --headless --path . --fixed-fps 60 --script res://tools/check_flora.gd

const FloraProbe = preload("res://tools/flora_probe.gd")
const View = preload("res://scripts/flight/terrain_view.gd")

# Godot 4.8 Windows float formatting at millimetre boundaries differs from Linux.
# Captured independently with terrain and scatter from v0.0.22 (6eeb70d).
const WINDOWS_SCATTER := {
	"pad": "428500651d7b8f233ba6ef16c0288a8470e5e294a6abfd2d5c4f32df2da9486e",
	"pad_6km": "193ddecd4373c7fb31ab780c2be31c00adc6b784de27aa173186030e842a3660",
	"pad_19km": "5f7dcd41d319ab51c60d9323555f87f45cc4a980236a9309bb3407db8a1ce106",
	"ring_27km": "1810ca8dfdd137d20b74c10f569765224ad543d51bcf6a45494f89a7ed79f5c0",
	"fade_31km": "3e5739fc09778831e3dd6c167e928e852f13ee4afe57155ec018788dbd50f870",
	"kettle": "c5917bc6c3acb7fcd9232a2c5e7da171b0b795f0e99a363ce583cd882b7b35e4",
}
var failures := 0


func expect(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ")+what)
	if not ok:
		failures += 1


func _init() -> void:
	run.call_deferred()


func run() -> void:
	var baseline = JSON.parse_string(FileAccess.get_file_as_string("res://tools/flora_baseline.json"))
	_meshes()
	_locked(baseline)
	_landscape()
	_biomes()
	_nodes()
	print("Failures: %d" % failures)
	quit(1 if failures > 0 else 0)


func _meshes() -> void:
	var worst := ""
	var bad := 0
	for kind in Flora.KINDS:
		var m := Flora.mesh(kind)
		var tris := 0
		if m and m.get_surface_count() == 1:
			tris = m.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size()/3
		var budget := 600 if kind in Flora.TREES else (400 if kind in Flora.LOW else 160)
		if tris == 0 or tris > budget:
			bad += 1
			worst += " %s=%d" % [kind,tris]
	expect(bad == 0, "%d flora meshes within budget%s" % [Flora.KINDS.size(), worst])
	var view := View.new()
	var missing := []
	for kind in view.flora.DECOR+view.flora.GRASS:
		if not kind in Flora.KINDS:
			missing.append(kind)
	view.free()
	expect(missing.is_empty(), "terrain scatter kinds all built by Flora %s" % [missing])


func _locked(baseline: Dictionary) -> void:
	var want := {}
	for s in baseline.scatter:
		want[s.name] = s
	for spot in FloraProbe.SPOTS:
		var got := FloraProbe.scatter_rows(spot)
		var ref: Dictionary = want.get(spot.name,{})
		var same: bool = ref.has("hash") and got.hash == ref.hash
		if OS.get_name()=="Windows" and WINDOWS_SCATTER.has(spot.name):
			same = got.hash==WINDOWS_SCATTER[spot.name] and got.count==ref.count
		var detail := ""
		if not same and ref.has("kinds"):
			for kind in got.kinds:
				if got.kinds[kind].hash != ref.kinds[kind].hash:
					detail += " %s %d/%d" % [kind,got.kinds[kind].count,ref.kinds[kind].count]
		expect(same, "locked %s: %d pre-v22 rows unchanged%s" % [spot.name,got.count,detail])
	# Forcing a biome changes only unlocked cells; locked ones stay as they were.
	var view := View.new()
	var spot: Dictionary = FloraProbe.SPOTS[1]
	var a := FloraProbe.anchor(spot)
	var f := View.World.tangent(a)
	var plain := view.flora.scatter(a,f,spot.cell)
	view.flora.force_biome = Terrain.Biome.DESERT
	var forced := view.flora.scatter(a,f,spot.cell)
	var same := true
	for kind in view.flora.DECOR:
		if plain.buffers[kind] != forced.buffers[kind]:
			same = false
	expect(same, "locked %s ignores a forced biome" % spot.name)
	var used := []
	for kind in view.flora.DECOR:
		if forced.buffers[kind].size() > 0:
			used.append(kind)
	var allowed := ["spruce","fir","broadleaf","birch","bush","bush_berry","hummock","rock"]
	var odd := used.filter(func(k): return not k in allowed)
	expect(odd.is_empty(), "locked zone shows only temperate models %s" % [used])
	var grass_n := 0
	for s in [FloraProbe.SPOTS[0],FloraProbe.SPOTS[4],FloraProbe.SPOTS[5]]:
		var an := FloraProbe.anchor(s)
		var fr := View.World.tangent(an)
		view.flora.force_biome = -1
		var g := view.flora.grass(an,fr,Vector2i(s.cell)*4,1.0)
		grass_n += g.buffers.grass.size()/16+g.buffers.flowers.size()/20
	expect(grass_n == 0 or view.flora.GRASS_IN_LOCKED, "no new grass objects in the locked zone (%d)" % grass_n)
	view.free()


func _landscape() -> void:
	var land = load("res://scripts/landscape.gd").new()
	land._ready()
	# Rings of 60 m: the wood thins out, no ring may drop to a third of the one before it.
	var rings := []
	var blocked := 0
	for at: Vector3 in land.spots:
		var ring := int(Vector2(at.x,at.z).length()/60)
		while rings.size()<=ring: rings.append(0)
		rings[ring] += 1
		if not land.room(at.x,at.z,0): blocked += 1
	var density := []
	for i in rings.size(): density.append(rings[i]*1000.0/(PI*3600*(2*i+1)))
	var cliff := 1.0
	for i in range(2,9): cliff = minf(cliff,density[i]/density[i-1])
	expect(land.spots.size()>1500 and land.spots.size()<5000,"the wood has %d trees" % land.spots.size())
	expect(cliff>.4,"the wood thins out without an edge: trees per 1000 m2 by ring %s" % [density.map(func(d): return snappedf(d,.1))])
	expect(density[9]<1.2,"at %d m it is as thin as the plains" % (9*60))
	expect(blocked==0,"no tree in a building or on a road (%d)" % blocked)
	var far := 0
	for kind in ["spruce","fir","broadleaf","birch"]:
		far = maxi(far,Flora.distant(kind).surface_get_arrays(0)[Mesh.ARRAY_INDEX].size()/3)
	expect(far<=100,"distant trees cost %d triangles at most" % far)
	land.free()


func _biomes() -> void:
	var want := {
		Terrain.Biome.TEMPERATE: [["spruce","broadleaf","bush","rock"],["cactus","drift","spruce_snow","tumbleweed","pine"],true],
		Terrain.Biome.SNOW: [["spruce_snow","drift","rock_snow","ice"],["broadleaf","bush","cactus","spruce","fir","birch"],false],
		Terrain.Biome.DESERT: [["cactus","cactus_barrel","tumbleweed","hoodoo","rock_sand"],["spruce","fir","broadleaf","birch","pine","bush","spruce_snow"],false],
		Terrain.Biome.ALPINE: [["pine","moss","rock"],["cactus","broadleaf","birch","drift","bush"],true],
	}
	var names := ["TEMPERATE","SNOW","DESERT","ALPINE"]
	var spot := {"dir": FloraProbe._at(90000.0,330.0), "cell": Vector2i(0,0)}
	var a := FloraProbe.anchor(spot)
	var f := View.World.tangent(a)
	var view := View.new()
	for biome in want:
		view.flora.force_biome = biome
		var t0 := Time.get_ticks_usec()
		var out := view.flora.scatter(a,f,spot.cell)
		var ms := (Time.get_ticks_usec()-t0)/1000.0
		var counts := {}
		for kind in out.buffers:
			if out.buffers[kind].size() > 0:
				counts[kind] = out.buffers[kind].size()/16
		var rule: Array = want[biome]
		var lacking: Array = rule[0].filter(func(k): return not counts.has(k))
		var stray: Array = rule[1].filter(func(k): return counts.has(k))
		expect(lacking.is_empty() and stray.is_empty(), "%s set %s (%.0f ms) lacking %s stray %s" % [names[biome],counts,ms,lacking,stray])
		var grass := 0
		var flowers := 0
		t0 = Time.get_ticks_usec()
		var windows := 0
		for c in [Vector2i(0,0),Vector2i(-9,6),Vector2i(12,-14),Vector2i(-20,-3)]:
			var g := view.flora.grass(a,f,c,1.0)
			grass += g.buffers.grass.size()/16
			flowers += g.buffers.flowers.size()/20
			windows += 1
		ms = (Time.get_ticks_usec()-t0)/1000.0/windows
		var meadow: bool = rule[2]
		var ok: bool = (grass > 0) == meadow and (flowers == 0 or biome == Terrain.Biome.TEMPERATE)
		if biome == Terrain.Biome.TEMPERATE:
			ok = ok and flowers > 0
		expect(ok, "%s grass window: %d patches, %d flower spots (%.1f ms per window)" % [names[biome],grass,flowers,ms])
	view.free()


func _nodes() -> void:
	var view := View.new()
	root.add_child(view)
	var land = load("res://scripts/landscape.gd").new()
	root.add_child(land)
	var bodies: int = view.find_children("*","CollisionObject3D",true,false).size()+land.find_children("*","CollisionObject3D",true,false).size()
	var shapes: int = view.find_children("*","CollisionShape3D",true,false).size()+land.find_children("*","CollisionShape3D",true,false).size()
	expect(bodies == 0 and shapes == 0, "vegetation has no collision (%d bodies, %d shapes)" % [bodies,shapes])
	var wrong := []
	for node in view.find_children("Flora_*","MultiMeshInstance3D",true,false)+land.find_children("Flora_*","MultiMeshInstance3D",true,false):
		var kind := String(node.name).trim_prefix("Flora_").rstrip("0123456789")
		var casts: bool = node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if kind in ["grass","flowers","tuft","tuft_flower","bush","bush_berry","hummock"] and casts:
			wrong.append(kind)
		if node.get_parent() == view and kind in Flora.TREES and not casts:
			wrong.append(kind)
	expect(wrong.is_empty(), "shadows only on trees %s" % [wrong])
	view.queue_free()
	land.queue_free()
