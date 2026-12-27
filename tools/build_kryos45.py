"""Kryos in v0.0.44.5: the ice cave, the small outpost at its mouth, the scan probe and its rack.

    python3 tools/build_kryos45.py [rock_textures] [kryos_cave] [kryos_dig] [kryos_outpost] [kryos_probe] [probe_rack] [--bake]      (pip install bpy scikit-image)
kryos_cave writes assets/models/sites/kryos_cave.glb straight away: scripts/flight/kryos_cave.gdshader paints it, the vertices only
carry occlusion (R), how deep inside it is (G) and bare rock (B). The rest goes to assets/source/parts, --bake paints it.
Metres, origin on the ground. Blender +Y is -Z of the game. No lettering anywhere.
"""
import json
import math
import random
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
import numpy as np
from mathutils import Matrix, Vector
import bake_kit as kit
import bake_parts as bp
import build_parts42 as b42
import build_chubz as bc
from build_chubz import move
from build_parts42 import RX, box, raised, export, empty
from build_parts43 import lathe, tube, to, bolt, stud, coil, ribbon, clipped
from build_polar43 import heap, sledge, sheet, lump

ROOT = Path(__file__).resolve().parents[1]
WHITE, TEAL, ORANGE, GUN, STEEL, GOLD, RUBBER, SNOW, STRAP, PALE = ("Painted aluminium", "Lagoon enamel", "Signal orange", "Satin gunmetal", "Brushed aluminium",
                                                              "Gold foil", "Skirt rubber", "Snow", "Cargo strap", "Service enamel")
GLASS, LAMP, GREEN, AMBER = "Deep teal glazing", "Bay lamp", "LED green", "LED amber"
CELL = "Solar cell"
bp.RECIPES[CELL] = dict(color="#1b2a4a", rough=.22, metal=.35, chips=.2, grime=.35, tone=.25)
RY = Matrix.Rotation(math.pi/2, 3, "Y")


# ------------------------------------------------------------------ the cave: a solid with rooms cut out of it
VOX = .27
LO, HI = np.array((-31., -27., -2.2)), np.array((29., 34., 17.))
# Rooms: centre, radii. The hall lies askew, the back room is lower, a side pocket opens to the right.
ROOMS = [((-1.5, 6, 2.6), (12.0, 9.5, 7.4)), ((4.5, 11.5, 2.2), (8.5, 8.0, 6.0)), ((-13.0, 17.0, 1.6), (6.6, 7.2, 4.6)), ((12.8, 1.0, 1.2), (4.6, 3.6, 3.2))]
WAYS = [((-1.5, -29, 1.8), (1.8, -14, 2.0), 3.5), ((1.8, -14, 2.0), (-1.0, 1, 2.2), 3.3), ((-6, 11, 1.6), (-12, 16, 1.4), 2.6), ((8, 3, 1.4), (12, 1, 1.2), 2.2)]          # from, to, radius
SKY = ((3.9, 10.5), 1.7)                              # the hole in the ceiling: place, radius
MOUND = [((-1, 6, -3), (23, 22, 15.0)), ((-14, 17, -3), (14, 13, 11.0)), ((13, 1, -3), (12, 11, 10.0)), ((-10.5, -14, -3), (8.0, 9, 8.0)), ((9.5, -15, -3), (8.0, 10, 11.5)), ((5, 20, -3), (12, 11, 14.5))]
# What stands and hangs: foot (x, y, z), top (x, y, z), radius below, waist, above.
PILLARS = [((-6.8, 3.4, -1), (-5.6, 4.6, 11), 2.3, 1.15, 2.9), ((7.9, 13.6, -1), (6.9, 13.0, 10), 1.9, 1.0, 2.2), ((9.7, 12.4, -1), (8.6, 13.1, 9), 1.4, .75, 1.7)]
FANGS = [((-1.2, 13.4), 3.6, 1.05, 0), ((-1.6, 13.1), 2.5, .95, 1), ((-9.0, 9.0), 3.0, .8, 0), ((2.4, 3.6), 2.2, .75, 0), ((5.6, 7.0), 3.3, .8, 0), ((-3.6, 9.6), 2.6, .6, 0), ((-4.4, 8.8), 1.5, .45, 0), ((-12.4, 14.2), 1.9, .6, 0),
         ((-14.8, 18.6), 1.6, .55, 1), ((3.6, 16.2), 1.9, .75, 1), ((10.6, 7.6), 1.3, .55, 1), ((-9.6, 12.4), 1.2, .5, 1), ((-15.2, 16.4), 2.2, .5, 0), ((1.0, -3.4), 1.5, .5, 0)]      # place, length, radius, 1 stands on the floor
CEIL = 8.6


def fbm(P, freq, seed, octaves=4):
    s = P.shape[:-1]
    return kit.fbm(P.reshape(-1, 3), freq, seed, octaves).reshape(s)-.5


class Shards:
    """Broken rock: every cell of a jittered lattice is one block with its own face and its own set-back."""
    def __init__(self, size, seed, deep):
        from scipy.spatial import cKDTree
        rng = np.random.default_rng(seed)
        n = np.ceil((HI-LO)/size).astype(int)+4
        g = np.stack(np.meshgrid(*[np.arange(k) for k in n], indexing="ij"), -1).reshape(-1, 3)
        self.at = LO-1.5*size+(g+rng.random(g.shape)*.95)*size
        self.tree = cKDTree(self.at)
        self.back = (rng.random(len(g))-.5)*deep
        t = rng.normal(size=(len(g), 3))
        self.tilt = t/np.linalg.norm(t, axis=1)[:, None]*(.34*deep/size)
        self.size = size

    def __call__(self, P):
        q = P.reshape(-1, 3)
        d, i = self.tree.query(q, k=2, workers=-1)
        k = i[:, 0]
        face = self.back[k]+((q-self.at[k])*self.tilt[k]).sum(1)
        crack = np.exp(-((d[:, 1]-d[:, 0])/(.07*self.size))**2)
        return (face+.16*crack*self.size**.5).reshape(P.shape[:-1])


SHARDS = []


def ell(P, c, r):
    q = (P-np.array(c))/np.array(r)
    k = np.linalg.norm(q, axis=-1)
    return (k-1)*min(r)


def capsule(P, a, b, r):
    a, b = np.array(a, float), np.array(b, float)
    t = np.clip(((P-a)@(b-a))/((b-a)@(b-a)), 0, 1)
    return np.linalg.norm(P-a-(b-a)*t[..., None], axis=-1)-r


def smin(a, b, k):
    h = np.clip(.5+.5*(b-a)/k, 0, 1)
    return b+(a-b)*h-k*h*(1-h)


def field(P, rough=True):
    """(distance to the rock, distance to the walls of the rooms): negative inside the rock."""
    if not SHARDS:
        SHARDS.extend((Shards(3.1, 5, 1.7), Shards(1.15, 6, .62)))
    x, y, z = P[..., 0], P[..., 1], P[..., 2]
    broad, mid, fine = fbm(P, .085, 3), fbm(P, .30, 5), fbm(P, 1.1, 8, 3)
    blocks, chips = (SHARDS[0](P), SHARDS[1](P)) if rough else (0, 0)
    out = None
    for c, r in MOUND:
        d = ell(P, c, r)
        out = d if out is None else smin(out, d, 3.0)
    out = out+5.0*broad+2.2*mid+blocks*1.15+chips*.7+.3*fine
    air = None
    for c, r in ROOMS:
        d = ell(P, c, r)
        air = d if air is None else smin(air, d, 1.6)
    for a, b, r in WAYS:
        air = smin(air, capsule(P, a, b, r*(1+.30*mid)), 1.4)
    air = air+2.6*broad+1.5*mid-blocks*.95-chips*.62+.35*fine-.45
    hole = np.hypot(x-SKY[0][0]-.22*(z-9), y-SKY[0][1]+.12*(z-9))-SKY[1]*(1+.05*np.maximum(0, z-8))+.9*mid-chips*.5
    air = np.minimum(air, np.where(z > 5, hole, 9.))
    for a, b, r0, r1, r2 in PILLARS:
        a, b = np.array(a, float), np.array(b, float)
        t = np.clip((z-a[2])/(b[2]-a[2]), 0, 1)
        cx, cy = a[0]+(b[0]-a[0])*t+.9*broad, a[1]+(b[1]-a[1])*t-.7*broad
        r = np.where(t < .45, r1+(r0-r1)*np.maximum(0, 1-t/.45)**2.2, r1+(r2-r1)*np.maximum(0, (t-.45)/.55)**2.2)
        air = -smin(-air, np.hypot(x-cx, y-cy)-r-blocks*.55-chips*.4-.6*mid, .7)
    for (px, py), long, r, up in FANGS:
        t = (z if up else CEIL-z)/long
        w = np.where(t < 0, r*1.5, r*np.clip(1-t, 0, 1)**.75)
        d = np.where(t > 1.02, 9., np.hypot(x-px-.5*mid, y-py+.4*mid)-w-chips*.35)
        air = -smin(-air, d, .5)
    return np.maximum(out, -air), air


def hull(points, material, name="Rock"):
    import bmesh
    b = bmesh.new()
    for p in points:
        b.verts.new(p)
    r = bmesh.ops.convex_hull(b, input=b.verts)
    bmesh.ops.delete(b, geom=[g for g in set(r["geom_interior"]+r["geom_unused"]) if isinstance(g, bmesh.types.BMVert)], context="VERTS")
    me = bpy.data.meshes.new(name)
    bmesh.ops.dissolve_limit(b, angle_limit=.12, verts=b.verts, edges=b.edges)
    size = max((p.co-q.co).length for p in b.verts for q in b.verts)
    bmesh.ops.bevel(b, geom=b.edges[:], offset=size*.055, segments=2, profile=.55, affect="EDGES", clamp_overlap=True)
    bmesh.ops.triangulate(b, faces=b.faces)
    b.normal_update()
    b.to_mesh(me)
    b.free()
    me.materials.append(bc.mat(material))
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    return o


def boulder(at, size, rng):
    k = np.array((rng.uniform(.8, 1.5), rng.uniform(.7, 1.2), rng.uniform(.5, .9)))*size
    pts = []
    for _ in range(rng.randint(13, 22)):
        v = np.array([rng.gauss(0, 1) for _ in range(3)])
        v = np.sign(v)*np.abs(v/np.linalg.norm(v))**.6
        pts.append(v*k*rng.uniform(.82, 1.0)*.62)
    m = np.array(Matrix.Rotation(rng.random()*math.tau, 3, "Z") @ Matrix.Rotation(rng.uniform(-.5, .5), 3, "X"))
    return hull([tuple(m@p+np.array(at)+(0, 0, k[2]*.36)) for p in pts], "Cave ice")


def rubble(rng):
    """Blocks that came down: heaps along the walls, a slide by the entrance, strays."""
    out = []
    def free(x, y):
        return field(np.array([[x, y, .5]]))[0][0]
    tried = 0
    while len(out) < 150 and tried < 6000:
        tried += 1
        x, y = rng.uniform(-19, 16), rng.uniform(-24, 23)
        d = free(x, y)
        near = .25 < d < 1.3
        if not near and not (d >= 1.3 and rng.random() < .018):
            continue
        # The way in and the middle stay clear for a sled.
        if abs(x-(1.2 if y < -8 else 0)) < 1.7 and y < 9:
            continue
        size = .22+1.15*rng.random()**2.6 if near else .15+.35*rng.random()
        if near and lump(x, y, 0, .16, 9) < -.02:
            size *= .5
        out.append(boulder((x, y, -.05), size, rng))
    # The slide: big ones at the right side of the mouth, one leaning on the next.
    for x, y, z, s in ((5.6, -21.0, 0, 1.9), (6.6, -19.0, .2, 1.6), (4.6, -22.6, 0, 1.2), (6.4, -22.4, 0, 1.3), (5.2, -20.2, 1.0, 1.0), (4.2, -20.0, 0, .8), (3.8, -23.6, 0, .55), (-6.9, -22.8, 0, 1.5), (-6.0, -24.4, 0, .9), (-7.9, -21.6, .6, 1.1)):
        out.append(boulder((x, y, z-.05), s, rng))
    return out


def icicles(V, N, deep, rng):
    """In families along the lips where water comes through: at the mouth, round the hole, a few inside."""
    lip = [i for i in range(len(V)) if N[i][2] < -.55 and V[i][2] > 2.2]
    def family(i, count, longest):
        out = []
        for k in range(count):
            a, r = rng.random()*math.tau, abs(rng.gauss(0, .55))
            j = min((q for q in rng.sample(lip, min(400, len(lip)))+[i]), key=lambda q: np.linalg.norm(V[q]-V[i]-np.array((r*math.cos(a), r*math.sin(a), 0))))
            if np.linalg.norm(V[j]-V[i]) > 1.6:
                continue
            at = V[j]+np.array((0, 0, .12))
            long = longest*(.18+.82*rng.random()**1.8)*max(.25, 1-r*.5)
            w = .030+.050*long
            bend = np.array((rng.gauss(0, .03), rng.gauss(0, .03)))*long
            rows, n = [(0, 1.25), (.10, .85), (.34, .66), (.62, .40), (.86, .17)], 6
            pts = [(at[0]+bend[0]*t+w*q*rng.uniform(.85, 1.15)*math.cos(math.tau*u/n), at[1]+bend[1]*t+w*q*math.sin(math.tau*u/n), at[2]-t*(long+.12)) for t, q in rows for u in range(n)]+[(at[0]+bend[0], at[1]+bend[1], at[2]-long-.12)]
            f = [(m*n+u, (m+1)*n+u, (m+1)*n+(u+1) % n, m*n+(u+1) % n) for m in range(len(rows)-1) for u in range(n)]+[((len(rows)-1)*n+u, len(rows)*n, (len(rows)-1)*n+(u+1) % n) for u in range(n)]
            out.append(bc.mesh("Icicle", pts, f, "Cave icicle"))
        return out
    ice = []
    mouth = [i for i in lip if V[i][1] < -15]
    hole = [i for i in lip if math.hypot(V[i][0]-SKY[0][0], V[i][1]-SKY[0][1]) < 3.4]
    room = [i for i in lip if V[i][1] > -4 and V[i][2] > 3.5]
    for pool, families, count, longest in ((mouth, 11, 7, 1.5), (hole, 7, 6, 1.7), (room, 7, 5, .9)):
        for i in rng.sample(pool, min(families, len(pool))):
            ice += family(i, rng.randint(3, count), longest*rng.uniform(.6, 1))
    return ice


def shade(o):
    """Occlusion (R), inside (G), damp and dark rock (B) into the vertices."""
    me = o.data
    V, N = (np.empty(len(me.vertices)*3) for _ in "vn")
    me.vertices.foreach_get("co", V)
    me.vertices.foreach_get("normal", N)
    V, N = V.reshape(-1, 3), N.reshape(-1, 3)
    ao = np.ones(len(V))
    for d, w in ((.35, .20), (.8, .20), (1.6, .22), (3.2, .22), (6., .20)):
        ao -= w*np.clip(1-field(V+N*d)[0]/d, 0, 1)
    ao *= .55+.45*np.clip((V[:, 2]+.1)/.9, 0, 1)
    air = field(V)[1]
    deep = np.clip(1-(air-.2)/1.6, 0, 1)*np.clip((V[:, 1]+20)/14, 0, 1)
    damp = np.clip((fbm(V, .16, 12, 4)+.06)*5, 0, 1)
    c = me.color_attributes.get("Color") or me.color_attributes.new("Color", "FLOAT_COLOR", "POINT")
    c.data.foreach_set("color", np.c_[np.clip(ao, .05, 1), deep, damp, np.ones(len(V))].astype(np.float32).ravel())
    me.color_attributes.active_color = c
    return V, N, deep


def kryos_cave():
    from skimage.measure import marching_cubes
    import bmesh
    n = np.ceil((HI-LO)/VOX).astype(int)+1
    axes = [LO[k]+VOX*np.arange(n[k]) for k in range(3)]
    D = np.concatenate([field(np.stack(np.meshgrid(part, axes[1], axes[2], indexing="ij"), -1))[0] for part in np.array_split(axes[0], 12)])
    # Frost has worked on it: no corner is sharp any more.
    from scipy.ndimage import gaussian_filter
    D = gaussian_filter(D, 1.25)
    v, f, _, _ = marching_cubes(D, 0, spacing=(VOX,)*3, gradient_direction="ascent")
    v = v+LO
    # Floating crumbs go, and what nobody can see: the underside.
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    _, group = connected_components(coo_matrix((np.ones(len(f)*2), (np.r_[f[:, 0], f[:, 1]], np.r_[f[:, 1], f[:, 2]])), shape=(len(v),)*2), directed=False)
    main = group == np.bincount(group).argmax()
    keep = main & (v[:, 2] > -1.3)
    f = f[keep[f].all(1)]
    use, f = np.unique(f, return_inverse=True)
    v, f = v[use], f.reshape(-1, 3)
    me = bpy.data.meshes.new("Cave")
    me.from_pydata(v.tolist(), [], f.tolist())
    o = bpy.data.objects.new("Cave", me)
    bpy.context.collection.objects.link(o)
    if sum(p.normal.z*p.area for p in me.polygons if p.center.z > 11) < 0:
        me.flip_normals()

    def thinner(o, count):
        m = o.modifiers.new("Less", "DECIMATE")
        m.ratio = min(1, count/len(o.data.polygons))
        bpy.context.view_layer.update()
        q = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        o.modifiers.clear()
        return q
    solid = bpy.data.objects.new("Solid", thinner(o, 8000))
    bpy.context.collection.objects.link(solid)
    o.data = thinner(o, 88000)
    for q, name in ((o, "Cave ice"), (solid, "Cave solid")):
        q.data.materials.clear()
        q.data.materials.append(bc.mat(name))
    rng = random.Random(4)
    stones = b42.merge("Rubble", rubble(rng))
    for q in (o, stones):
        q.data.polygons.foreach_set("use_smooth", [True]*len(q.data.polygons))
        q.data.set_sharp_from_angle(angle=math.radians(80 if q is o else 60))
    V, N, deep = shade(o)
    shade(stones)
    # Big stones are solid too.
    ice = b42.merge("Icicles", icicles(V, N, deep, rng))
    ice.data.polygons.foreach_set("use_smooth", [True]*len(ice.data.polygons))
    drifts = [heap((SKY[0][0]+.3, SKY[0][1]-.4, 0), 2.9, 2.3, 1.15, 31, "Cave snow", 30, 10, .30), heap((SKY[0][0]-1.9, SKY[0][1]-1.5, 0), 1.6, 1.3, .45, 33, "Cave snow", 22, 7, .30), heap((-4.6, -20.5, 0), 2.6, 4.6, .9, 35, "Cave snow", 30, 9, .30),
              heap((-3.4, -14.2, 0), 1.5, 2.8, .5, 37, "Cave snow", 22, 7, .3), heap((3.9, -17.0, 0), 1.3, 2.6, .55, 38, "Cave snow", 22, 7, .3), heap((-10.6, 8.6, 0), 1.6, 1.3, .35, 39, "Cave snow", 20, 6, .3)]
    snow = b42.merge("Drifts", drifts)
    snow.data.polygons.foreach_set("use_smooth", [True]*len(snow.data.polygons))
    shade(snow)
    # Crystals grow in groups on the floor and low on the walls; the game puts its own there.
    spots = [[round(x, 2), 0, round(-y, 2), h] for x, y, h in ((-10.6, 7.0, 2.1), (-15.6, 19.6, 3.2), (-16.4, 14.4, 1.9), (3.2, 17.4, 2.3), (14.0, 2.6, 1.7), (-10.4, 21.4, 1.3), (10.9, 9.4, 1.1))]
    (ROOT/"data/sites/kryos_cave.json").write_text(json.dumps({"crystals": spots, "lamps": [[round(x, 2), z, round(-y, 2)] for x, y, z in LAMPS]}, separators=(",", ":")))
    for a, b in (((-1.5, -28), (1.8, -14)), ((1.8, -14), (0, 7)), ((0, 9), (-12.5, 17)), ((4, 4), (12, 1.2))):
        way = np.array([[a[0]+(b[0]-a[0])*t, a[1]+(b[1]-a[1])*t, 1.2] for t in np.linspace(0, 1, 60)])
        print("  way %s -> %s: narrowest %.2f m" % (a, b, field(way)[0].min()))
    path = ROOT/"assets/models/sites/kryos_cave.glb"
    bpy.ops.object.select_all(action="DESELECT")
    for q in (o, solid, ice, stones, snow):
        q.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(path), use_selection=True, export_vertex_color="ACTIVE", export_apply=True)
    print("CAVE", *[(q.name, len(q.data.polygons)) for q in (o, solid, ice, stones, snow)], "%.1f MB" % (path.stat().st_size/1e6))


# ------------------------------------------------------------------ rock texture: broken faces, cracks, grain. Tiles.
def rock_textures(size=1024, metres=3.2):
    from scipy.spatial import cKDTree
    from scipy import ndimage
    from PIL import Image
    rng = np.random.default_rng(12)

    def cloud(power, seed):
        r = np.random.default_rng(seed)
        k = np.hypot(np.fft.fftfreq(size)[:, None], np.fft.fftfreq(size)[None])*size
        k[0, 0] = 1
        a = np.fft.ifft2(np.fft.fft2(r.normal(size=(size, size)))/k**power*(k < size*.42)).real
        return (a-a.mean())/a.std()
    y, x = np.mgrid[0:size, 0:size]/size
    warp = (cloud(1.9, 1)*.012, cloud(1.9, 2)*.012)
    q = np.stack([(x+warp[0]) % 1, (y+warp[1]) % 1], -1).reshape(-1, 2)
    height, tone, crack = np.zeros(size*size), np.zeros(size*size), np.zeros(size*size)
    for count, deep, seed in ((22, 1.0, 3), (95, .50, 4), (520, .20, 5), (2600, .07, 6)):
        r = np.random.default_rng(seed)
        c = r.random((count, 2))
        stretch = np.array([1., 1.6])                    # blocks lie flatter than they are high
        big = np.concatenate([c+[i, j] for i in (-1, 0, 1) for j in (-1, 0, 1)])
        tree = cKDTree(big*stretch)
        d, i = tree.query(q*stretch, k=2, workers=-1)
        k = i[:, 0] % count
        tilt = r.normal(size=(count, 2))*2.4*count**.5
        height += deep*(.55*(r.random(count)[k]-.5)+.16*((q-big[i[:, 0]])*tilt[k]).sum(1))
        gap = (d[:, 1]-d[:, 0])*count**.5
        crack = np.maximum(crack, np.exp(-(gap/.055)**2)*deep**.5)
        tone += deep*(r.random(count)[k]-.5)
    height, tone, crack = (a.reshape(size, size) for a in (height, tone, crack))
    crack *= np.clip(.75+.45*cloud(1.4, 9), 0, 1)
    grain, soft = cloud(.75, 7), cloud(1.7, 8)
    height = height+.05*grain*.35+.06*soft-.42*crack
    slope = [(np.roll(height, -1, a)-np.roll(height, 1, a))*size/2/metres*.085 for a in (1, 0)]
    nrm = np.stack([-slope[0], slope[1], np.ones_like(height)], -1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    low = ndimage.gaussian_filter(height, 14, mode="wrap")
    cavity = np.clip((height-low)*1.1, -1, 1)
    a, b, w = (np.array(kit.lin(c)) for c in ("#6a7078", "#a0a4a5", "#b3a48f"))
    m = np.clip(.45+.55*tone+.20*soft, 0, 1)[..., None]
    col = a*(1-m)+b*m
    col = col+(w-col)*(np.clip(cloud(1.6, 10)-.7, 0, 1)*.5)[..., None]
    col *= (1+.42*cavity+.10*grain)[..., None]
    col *= (1-.55*crack)[..., None]
    col += (np.array(kit.lin("#c3c9cc"))-col)*(np.clip(cavity-.38, 0, 1)*.7)[..., None]
    rough = np.clip(.90-.10*np.clip(cavity, 0, 1)+.05*grain*.3, .6, 1)
    ao = np.clip(1-.65*crack+.35*np.minimum(cavity, 0), .2, 1)
    out = ROOT/"assets/textures/parts"
    for name, img in (("color", kit.srgb(np.clip(col, 0, 1))), ("normal", nrm*.5+.5), ("orm", np.stack([ao, rough, np.clip((height-height.min())/np.ptp(height), 0, 1)], -1))):
        p = out/("kryos_rock_%s.webp" % name)
        Image.fromarray((np.clip(img, 0, 1)*255+.5).astype(np.uint8)).save(p, quality=93, method=5)
        bp.write_import(p, name == "normal")
    print("ROCK", size, "over", metres, "m")


# ------------------------------------------------------------------ traces of somebody's work in the cave
LAMPS = [(-4.9, -24.6, 1.0), (-2.6, -13.2, 1.9), (-4.6, -3.4, 2.1), (-2.2, 9.9, 1.75), (-9.4, 13.4, 1.7)]


def kryos_dig():
    """A cable from the outpost with lamps on it, a work place under the hole: tripod lamp, crates, tools in the snow, a rope down from above."""
    out, glow = [], []
    P = [(7.5, -29.0, .03), (3.0, -28.4, .03), (-1.6, -27.0, .03), (-4.6, -24.9, .05), (-3.9, -20.0, .04), (-2.9, -16.0, .04), (-2.7, -13.4, .06), (-3.0, -9.0, .04), (-4.1, -5.6, .04), (-4.5, -3.5, .06), (-3.4, .6, .04), (-3.3, 5.4, .04), (-2.3, 9.6, .05), (-5.0, 11.4, .04), (-8.0, 12.6, .04), (-9.3, 13.3, .06)]
    out.append(tube(P, .021, ORANGE, 7, smooth=3))
    for x, y, z in LAMPS[:3]+LAMPS[4:]:
        # A spike in the ground, a caged bulb with a hat.
        out += [tube([(x, y, -.2), (x+.05, y, z*.55), (x, y, z)], .022, STEEL, 8), tube([(x, y, .05), (x+.09, y+.02, z*.45), (x+.02, y, z-.05)], .012, ORANGE, 6, smooth=2)]
        out += [move(lathe("Hat", [(.10, .13), (.11, .135), (.17, .05), (.20, .045), (.20, 0)], ORANGE, 18), x, y, z), move(lathe("Hat under", [(.165, 0), (.10, .13)], WHITE, 18), x, y, z), move(lathe("Socket", [(-.02, .03), (.0, .04), (.03, .04), (.03, 0)], GUN, 12), x, y, z)]
        for k in range(4):
            a = math.tau*k/4
            out.append(tube([(x+.042*math.cos(a), y+.042*math.sin(a), z+.02), (x+.075*math.cos(a), y+.075*math.sin(a), z+.07), (x+.07*math.cos(a), y+.07*math.sin(a), z+.12)], .004, STEEL, 5))
        glow.append(move(lathe("Bulb", [(.03, .02), (.05, .042), (.09, .046), (.115, .03), (.12, 0)], LAMP, 14), x, y, z))
    at = Vector((-2.2, 9.9, 0))
    for k in range(3):
        a = math.tau*k/3+.6
        out += [tube([at+Vector((0, 0, .95)), at+Vector((.52*math.cos(a), .52*math.sin(a), 0))], .020, ORANGE, 8)]
    out += [tube([at+Vector((0, 0, .8)), at+Vector((0, 0, 1.75))], .024, STEEL, 9)]
    m = Matrix.Translation(at+Vector((0, 0, 1.82))) @ Matrix.Rotation(math.radians(118), 4, "Z") @ Matrix.Rotation(math.radians(6), 4, "X")
    out += hang([box(.46, .16, .30, GUN, .025), tube([(-.25, 0, 0), (-.25, 0, -.16), (.25, 0, -.16), (.25, 0, 0)], .013, STEEL, 7)]+[box(.02, .08, .26, STEEL, .004, (-.18+.09*i, .11, 0)) for i in range(5)], m=m)
    glow += hang([to(raised(.41, .25, .02, .02, LAMP, .005), (0, -.08, 0))], m=m)
    def crate(x, y, z, w, h, t, c, open_=False):
        o = [box(w, w*.72, h, c, .025, (0, 0, h/2)), box(w+.02, w*.72+.02, .035, GUN, .008, (0, 0, h*.30))]
        if open_:
            o += [box(w+.02, .05, w*.70, c, .015, (0, w*.36+.10, h+w*.30), Matrix.Rotation(-.35, 3, "X")), box(w*.86, w*.58, .02, RUBBER, .004, (0, 0, h+.003))]
        else:
            o += [box(w+.03, w*.72+.03, .06, c, .018, (0, 0, h-.02)), box(w*.22, .035, .05, STEEL, .008, (0, -w*.375, h-.05))]
        for s in (-1, 1):
            o.append(tube([(s*w*.5, -.07, h*.6), (s*(w*.5+.035), -.07, h*.57), (s*(w*.5+.035), .07, h*.57), (s*w*.5, .07, h*.6)], .010, STEEL, 6))
        return hang(o, (x, y, z), t)
    out += crate(-3.7, 8.7, 0, .72, .46, 24, TEAL)+crate(-3.62, 8.72, .46, .52, .34, 6, WHITE)+crate(-4.6, 9.5, 0, .66, .42, -35, ORANGE, True)
    # A pick and a shovel left in the heap, a sieve frame, sample bags in a row.
    out += [tube([(1.55, 9.0, .25), (1.10, 8.75, 1.28)], .018, "Timber", 8), tube([(1.40, 8.45, 1.18), (1.22, 8.65, 1.27), (1.02, 8.84, 1.24), (.80, 8.98, 1.08)], .020, GUN, 7, smooth=2), tube([(2.35, 8.2, .3), (2.55, 7.75, 1.35)], .017, "Timber", 8), tube([(2.48, 7.66, 1.36), (2.62, 7.84, 1.36)], .016, ORANGE, 7)]
    for k in range(5):
        x, y = -1.4+.42*k, 7.55+.10*math.sin(k*2.1)
        out.append(move(lathe("Bag", [(0, .10), (.02, .135), (.12, .13), (.19, .085), (.215, .04), (.235, .055), (.25, .05), (.24, 0)], "Canvas orange" if k % 2 else "Canvas cream", 14), x, y, 0))
    out += hang([box(.9, .05, .05, "Timber", .008, (0, s*.3, .42)) for s in (-1, 1)]+[box(.05, .6, .05, "Timber", .008, (s*.43, 0, .42)) for s in (-1, 1)]+[tube([(sx*.42, sy*.28, .42), (sx*.50, sy*.36, 0)], .018, "Timber", 7) for sx in (-1, 1) for sy in (-1, 1)]
                +[tube([(-.42+.07*i, -.28, .41), (-.42+.07*i, .28, .41)], .003, STEEL, 5) for i in range(1, 12)], (.3, 6.6, 0), 12)
    # The rope with its knots: two pegs on the roof hold it, a sleeve keeps it off the edge of the hole
    # (the rock ends 2.1 m from the middle there, 9.0 to 9.6 m up), a coil lies at the foot.
    cx, y = SKY[0]
    x = cx+1.93
    out.append(tube([(cx+4.35, y+.05, 10.22), (cx+3.75, y, 10.27), (cx+3.0, y, 10.16), (cx+2.6, y, 10.02), (cx+2.24, y, 9.72), (cx+2.02, y, 9.36), (x, y, 8.7), (x-.01, y, 5.0), (x-.03, y, 1.0)]+[(x-.05+.27*math.cos(a*1.1), y+.27*math.sin(a*1.1), .86-.022*a) for a in range(1, 14)], .019, "Rope", 7, smooth=2))
    out.append(tube([(cx+2.72, y, 10.07), (cx+2.6, y, 10.02), (cx+2.24, y, 9.72), (cx+2.02, y, 9.36), (cx+1.95, y, 9.05)], .046, ORANGE, 10, smooth=2))
    for px, py in ((cx+3.75, y+.03), (cx+4.35, y+.08)):
        out += [tube([(px-.10, py, 9.75), (px+.09, py, 10.62)], .028, STEEL, 9), move(lathe("Peg head", [(0, 0), (.0, .055), (.035, .055), (.045, 0)], ORANGE, 12), px+.09, py, 10.60)]
        out.append(tube([(px+.02+.045*math.cos(a*.9), py+.045*math.sin(a*.9), 10.24+.012*a) for a in range(15)], .017, "Rope", 6))
    out += [move(lathe("Knot", [(-.05, .018), (-.03, .036), (.03, .036), (.05, .018)], "Rope", 9), x-.015, y, z) for z in (1.9, 2.7, 3.5, 4.3, 5.1, 5.9, 6.7, 7.5)]
    export("kryos_dig", [b42.solid("Dig", out), b42.solid("Glow", glow)])


# ------------------------------------------------------------------ the outpost
def hang(objects, at=(0, 0, 0), turn=0., m=None):
    m = m or Matrix.Translation(at) @ Matrix.Rotation(math.radians(turn), 4, "Z")
    for o in objects:
        o.data.transform(m)
    return objects


R, L, AXIS = 1.30, 1.75, 1.95                         # hull: radius, half length of the barrel, height of its axis


def skin(a, x, r=R):
    """On the barrel: a degrees from the front (-Y) upwards."""
    t = math.radians(a)
    return (x, -r*math.cos(t), AXIS+r*math.sin(t)), (0, -math.cos(t), math.sin(t))


def cabin():
    out = []
    rows = [(-L-.62, 0), (-L-.62, .42), (-L-.56, .66), (-L-.40, .94), (-L-.20, 1.16), (-L, R-.03)]
    out.append(lathe("Hull", rows+[(-z, r) for z, r in reversed(rows)], WHITE, 56, turn=RY, at=(0, 0, AXIS)))
    for x0, x1, m, r in ((-L-.02, -L+.12, GUN, R+.035), (L-.12, L+.02, GUN, R+.035), (-.58, -.50, STEEL, R+.02), (.62, .70, STEEL, R+.02)):
        out.append(lathe("Hoop", [(x0, R-.05), (x0, r-.02), (x0+.02, r), (x1-.02, r), (x1, r-.02), (x1, R-.05)], m, 56, turn=RY, at=(0, 0, AXIS)))
    out.append(lathe("Band", [(-L+.16, R-.03), (-L+.16, R+.008), (-.62, R+.008), (-.62, R-.03)], TEAL, 56, turn=RY, at=(0, 0, AXIS)))
    # Blanket pads with their buttons over the upper half.
    for i in range(3):
        for a in range(28, 180, 26):
            p, n = skin(a, 1.02+(i-1)*.30, R+.002)
            out.append(to(raised(.27, .54, .05, .045, GOLD if (i+a//26) % 5 == 0 else PALE, .02), p, n))
            out.append(stud(tuple(Vector(p)+Vector(n)*.045), n, .022))
    for s in (-1, 1):
        x = s*L
        for k in range(20):
            a = 18*k
            p, n = skin(a, x-s*.05, R+.035)
            out.append(bolt(p, n, .022, .018))
    # Dished ends: a round window left, a docking ring for the next module right.
    e = (-L-.60, 0, AXIS+.10)
    out.append(to(lathe("Frame", [(-.06, .46), (.03, .46), (.05, .43), (.05, .36), (.0, .34)], ORANGE, 32, turn=RX), e, (-1, 0, 0)))
    out.append(to(lathe("Pane", [(.015, .35), (.03, .20), (.036, 0)], GLASS, 28, turn=RX), e, (-1, 0, 0)))
    for k in range(10):
        a = math.tau*k/10
        out.append(bolt((e[0]-.05, .395*math.cos(a), e[2]+.395*math.sin(a)), (-1, 0, 0), .020, .016))
    e = (L+.55, 0, AXIS-.10)
    out.append(to(lathe("Port", [(-.10, .72), (.10, .72), (.14, .68), (.14, .60), (.06, .58), (.06, 0)], STEEL, 36, turn=RX), e, (1, 0, 0)))
    out.append(to(lathe("Lid", [(.05, .56), (.09, .54), (.12, .30), (.13, 0)], TEAL, 32, turn=RX), e, (1, 0, 0)))
    for k in range(6):
        a = math.tau*k/6
        out.append(to(box(.13, .09, .20, ORANGE, .015), (e[0]+.12, .66*math.cos(a), e[2]+.66*math.sin(a)), (1, 0, 0), -math.degrees(a)+90))
    out.append(tube([(e[0]+.16, .30*math.cos(a), e[2]+.30*math.sin(a)) for a in [math.tau*i/18 for i in range(18)]], .022, GUN, 8, True))
    return out


def door():
    """Front, left of the middle: a pressed frame that leaves the barrel upright."""
    x, y, z = -.02, -R-.10, AXIS-.32
    out = [box(1.10, .62, 1.62, WHITE, .06, (x, y+.36, z)), to(raised(.98, 1.50, .16, .05, ORANGE, .015), (x, y+.05, z)), to(raised(.80, 1.30, .13, .085, WHITE, .015), (x, y+.05, z)),
           to(raised(.30, .30, .15, .10, GUN, .012), (x, y+.05, z+.36)), to(lathe("Pane", [(.0, .115), (.012, 0)], GLASS, 22, turn=RX), (x, y-.055, z+.36)),
           box(1.30, .22, .07, GUN, .015, (x, y-.02, z+.88)), box(.60, .05, .05, LAMP, .01, (x, y-.10, z+.835))]
    for s in (-1, 1):
        out += [box(.07, .10, .16, GUN, .012, (x-.44, y+.0, z+s*.42)), box(.12, .05, .06, STEEL, .01, (x-.40, y-.04, z+s*.42))]
    out.append(tube([(x+.27, y-.045, z-.22), (x+.27, y-.12, z-.22), (x+.27, y-.12, z+.10), (x+.27, y-.045, z+.10)], .016, ORANGE, 8))
    out += [to(raised(.15, .24, .02, .035, GUN, .006), (x+.72, y+.10, z+.05)), box(.035, .02, .035, GREEN, .004, (x+.70, y+.055, z+.11)), box(.035, .02, .035, AMBER, .004, (x+.75, y+.055, z+.11))]
    # Landing and stair of perforated plate.
    f = z-.80
    out += [box(1.35, .80, .05, STEEL, .01, (x, y-.34, f)), box(1.40, .05, .10, ORANGE, .012, (x, y-.75, f-.01))]
    for k in range(4):
        out.append(box(1.05, .24, .035, STEEL, .008, (x, y-.88-.22*k, f-.19*(k+1))))
    for s in (-1, 1):
        out += [tube([(x+s*.55, y-.74, f), (x+s*.55, y-1.70, f-.90)], .026, GUN, 8), tube([(x+s*.62, y-.04, f+.02), (x+s*.62, y-.04, f+.80), (x+s*.62, y-.72, f+.80), (x+s*.62, y-1.62, f-.02)], .020, ORANGE, 8, smooth=1),
                tube([(x+s*.62, y-.72, f), (x+s*.62, y-.72, f+.80)], .016, STEEL, 7), tube([(x+s*.60, y-.70, f), (x+s*.60, y-.70, .0)], .03, GUN, 8)]
    return out


def feet():
    out = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            a, b = Vector((sx*1.35, sy*.92, AXIS-.92)), Vector((sx*1.62, sy*1.30, .10))
            out += [tube([a, b], .062, WHITE, 12), tube([a.lerp(b, .45), b], .044, STEEL, 12), move(lathe("Foot", [(-.02, 0), (-.02, .27), (.02, .28), (.06, .22), (.09, .08), (.16, .07), (.17, 0)], GUN, 24), b.x, b.y, 0),
                    tube([(sx*.70, sy*.88, AXIS-.96), a.lerp(b, .62)], .028, STEEL, 8), heap((b.x, b.y, 0), .48, .42, .15, int(sx*3+sy*5+40), SNOW, 16, 5)]
            out.append(box(.20, .14, .14, GUN, .02, tuple(a)))
        out.append(tube([(sx*1.52, -1.16, .62), (sx*1.52, 1.16, .62)], .024, STEEL, 8))
    return out


def roof():
    out = []
    # Snow on the back of the barrel.
    def bed(u, v):
        a = 62+92*v
        x = -L-.30+(2*L+.60)*u
        e = min(1, 6*min(u, 1-u))*min(1, 5*min(v, 1-v))
        p, n = skin(a+7*lump(x, v*2, 0, 1.1, 4), x, R+.02+.17*max(0, e)**.6*(1+.3*lump(x, v*3, 0, 1.6, 9)))
        return p
    out.append(sheet(bed, 30, 12, SNOW))
    top = AXIS+R
    out += [move(lathe("Socket", [(-.12, .16), (.06, .16), (.09, .12), (.09, 0)], GUN, 20), .15, 0, top), tube([(.15, 0, top), (.15, 0, top+2.5)], .040, WHITE, 12), tube([(.15, 0, top+2.45), (.15, 0, top+3.3)], .018, STEEL, 8)]
    for k in range(3):
        a = math.tau*k/3+.5
        out.append(tube([(.15, 0, top+2.2), (.15+1.0*math.cos(a), .85*math.sin(a), top-.20)], .008, STEEL, 6))
    out.append(move(lathe("Beacon foot", [(0, .05), (.05, .05), (.05, 0)], GUN, 14), .15, 0, top+3.28))
    # Dish that looks at Chubterra, two cross arms.
    d = lathe("Dish", [(.0, 0), (.012, .14), (.05, .27), (.11, .38), (.115, .385), (.105, .385), (.04, .27), (.0, .14), (-.012, 0)], WHITE, 32, turn=RX)
    out += hang([d, lathe("Horn", [(.0, .015), (.26, .012), (.30, .035), (.32, 0)], ORANGE, 10, turn=RX)], m=Matrix.Translation((.15, -.10, top+1.35)) @ Matrix.Rotation(-.55, 4, "X"))
    out += [box(.12, .16, .16, GUN, .02, (.15, -.02, top+1.35)), box(.70, .04, .04, STEEL, .008, (.15, 0, top+2.05)), box(.05, .05, .28, ORANGE, .01, (-.17, 0, top+2.12)), box(.05, .05, .28, ORANGE, .01, (.47, 0, top+2.12))]
    out += [move(lathe("Vent", [(-.10, .11), (.14, .11), (.16, .17), (.22, .17), (.26, .06), (.26, 0)], STEEL, 20), -1.05, .10, top-.01), box(.42, .30, .20, PALE, .03, (1.15, .0, top+.10))]
    return out


def power():
    """Two sun wings on a tripod, the battery box beside them."""
    out = []
    at = Vector((4.1, .9, 0))
    for k in range(3):
        a = math.tau*k/3+.4
        out += [tube([at+Vector((0, 0, 1.0)), at+Vector((.75*math.cos(a), .75*math.sin(a), .02))], .030, GUN, 8), heap((at.x+.75*math.cos(a), at.y+.75*math.sin(a), 0), .24, .22, .10, k+60, SNOW, 12, 4)]
    out += [tube([at+Vector((0, 0, .6)), at+Vector((0, 0, 1.95))], .045, STEEL, 12)]
    face = Matrix.Translation(at+Vector((0, -.05, 2.0))) @ Matrix.Rotation(math.radians(-28), 4, "Z") @ Matrix.Rotation(math.radians(-32), 4, "X")
    w = [box(.24, .16, .24, GUN, .03), tube([(-1.65, 0, 0), (1.65, 0, 0)], .030, STEEL, 10)]
    for s in (-1, 1):
        w += [box(1.36, .035, 1.05, WHITE, .012, (s*.90, -.03, 0))]
        for i in range(4):
            for j in range(3):
                w.append(to(raised(.310, .320, .012, .010, CELL, .003), (s*.90+(i-1.5)*.332, -.046, (j-1)*.340)))
        for j in (-.32, .32):
            w.append(box(1.40, .03, .03, STEEL, .006, (s*.90, .01, j)))
    out += hang(w, m=face)
    b = Vector((2.95, 1.55, 0))
    out += hang([box(.95, .60, .62, WHITE, .04, (0, 0, .41)), box(.99, .64, .07, TEAL, .02, (0, 0, .70)), box(.80, .50, .10, GUN, .02, (0, 0, .06))]
                +[box(.028, .05, .34, STEEL, .004, (-.32+.075*i, -.315, .38)) for i in range(6)]+[to(raised(.22, .26, .02, .03, ORANGE, .008), (.28, -.30, .42)), box(.03, .02, .03, GREEN, .004, (.22, -.335, .50)), box(.03, .02, .03, AMBER, .004, (.28, -.335, .50))]
                +[heap((-.1, .42, 0), .75, .34, .36, 71, SNOW, 18, 5)], tuple(b), 14)
    out += [tube([(2.7, 1.30, .22), (2.45, 1.05, .05), (2.2, .75, .04), (1.95, .55, .35), (1.80, .40, .95)], .026, RUBBER, 8, smooth=3), tube([(3.4, 1.55, .25), (3.7, 1.35, .05), (3.95, 1.1, .05), (4.08, .95, .55)], .022, RUBBER, 8, smooth=3)]
    return out


def lights():
    """A flood lamp on a tripod that looks into the cave and a cable with three pegs that shows the way in. The cave lies to -X."""
    out = []
    at = Vector((-3.1, -1.9, 0))
    for k in range(3):
        a = math.tau*k/3+1.0
        out += [tube([at+Vector((0, 0, 1.25)), at+Vector((.62*math.cos(a), .62*math.sin(a), .0))], .022, ORANGE, 8), move(lathe("Shoe", [(0, .06), (.02, .05), (.03, 0)], RUBBER, 10), at.x+.62*math.cos(a), at.y+.62*math.sin(a), 0)]
    out += [tube([at+Vector((0, 0, 1.0)), at+Vector((0, 0, 2.15))], .026, STEEL, 9)]
    m = Matrix.Translation(at+Vector((0, 0, 2.25))) @ Matrix.Rotation(math.radians(-72), 4, "Z") @ Matrix.Rotation(math.radians(8), 4, "X")
    lamp = [box(.62, .20, .40, GUN, .03), to(raised(.56, .34, .03, .02, LAMP, .006), (0, -.10, 0))]+[box(.025, .10, .36, STEEL, .005, (-.24+.08*i, .14, 0)) for i in range(7)]
    lamp += [tube([(-.34, 0, 0), (-.34, .0, -.20), (0, .0, -.30), (.34, 0, -.20), (.34, 0, 0)], .016, STEEL, 8), box(.66, .24, .03, ORANGE, .008, (0, -.02, .215))]
    out += hang(lamp, m=m)
    P = [(-1.45, -1.15, .80), (-1.75, -1.45, .06), (-2.4, -1.7, .03), (-3.0, -1.95, .03), (-4.1, -2.5, .03), (-5.2, -2.6, .03)]
    out.append(tube(P, .020, ORANGE, 7, smooth=3))
    for k, (x, y) in enumerate(((-4.1, -2.5), (-5.2, -2.6))):
        out += [tube([(x, y, -.1), (x, y, .72)], .020, STEEL, 8), move(lathe("Shade", [(.70, .03), (.74, .085), (.88, .085), (.92, .05), (.92, 0)], ORANGE, 16), x, y), move(lathe("Lens", [(.745, .088), (.80, .094), (.87, .088)], LAMP, 16), x, y), heap((x, y, 0), .16, .15, .07, 90+k, SNOW, 10, 4)]
    return out


def kryos_outpost():
    s = sledge((1.9, -3.0, 0), 1.15)
    crates = []
    for x, y, w, h, t, c in ((-2.35, .95, .80, .60, 8, TEAL), (-2.30, 1.80, .70, .52, -12, WHITE), (-2.33, 1.00, .62, .46, 20, ORANGE)):
        z = .60 if c == ORANGE else 0
        crates += hang([box(w, w*.8, h, c, .035, (0, 0, h/2)), box(w+.03, w*.8+.03, .05, GUN, .012, (0, 0, h*.80)), box(w*.25, .04, .06, STEEL, .01, (0, -w*.41, h*.62))], (x, y, z), t)
    parts = [b42.solid("Base", cabin()+door()+feet()+roof()+power()+lights()+s+crates+[heap((.2, 1.75, 0), 2.2, .75, .85, 77, SNOW, 26, 7), heap((-2.4, 1.7, 0), .95, .8, .30, 79, SNOW, 18, 5)]),
             b42.solid("Beacon", [move(lathe("Beacon", [(0, .045), (.02, .055), (.10, .055), (.14, .035), (.15, 0)], AMBER, 14), .15, 0, AXIS+R+3.33)])]
    export("kryos_outpost", parts)


# ------------------------------------------------------------------ the probe: nose along +Y, that is where it is pushed
def probe_body():
    out = [lathe("Body", [(-.155, 0), (-.155, .085), (-.145, .105), (-.10, .130), (.06, .130), (.10, .112), (.115, .085), (.115, 0)], GOLD, 10, turn=RX.inverted() if False else Matrix.Rotation(-math.pi/2, 3, "X"))]
    out += [lathe("Belt", [(z-.012, .122), (z-.012, .139), (z+.012, .139), (z+.012, .122)], c, 28, turn=Matrix.Rotation(-math.pi/2, 3, "X")) for z, c in ((-.105, GUN), (.062, TEAL))]
    fwd = Matrix.Rotation(-math.pi/2, 3, "X")
    # The eye: a big lens under a hood, it gives the thing a face.
    out += [lathe("Hood", [(.10, .098), (.185, .100), (.200, .092), (.200, .082), (.150, .074)], WHITE, 30, turn=fwd), lathe("Ring", [(.150, .078), (.166, .076), (.166, .060), (.155, .058)], ORANGE, 28, turn=fwd),
            lathe("Glass", [(.150, .062), (.168, .048), (.178, .025), (.181, 0)], GLASS, 26, turn=fwd)]
    # Four small jets behind, a grip hoop for two mittens, lamps.
    out += [lathe("Bell", [(-.235, .050), (-.232, .046), (-.185, .026), (-.150, .034), (-.150, .030)], GUN, 18, turn=fwd)]
    for k in range(4):
        a = math.tau*(k+.5)/4
        x, z = math.cos(a), math.sin(a)
        out += [box(.040, .060, .040, WHITE, .006, (x*.140, -.045, z*.140), Matrix.Rotation(-a, 3, "Y")), tube([(x*.150, -.045, z*.150), (x*.182, -.045, z*.182)], .011, STEEL, 8), bolt((x*.108, .1, z*.108), (0, 1, 0), .008, .006)]
    for s in (-1, 1):
        out.append(tube([(s*.10, -.125, .0), (s*.135, -.175, .0), (s*.215, -.175, 0), (s*.235, -.12, 0), (s*.235, .03, 0), (s*.215, .075, 0), (s*.125, .075, 0)], .0125, ORANGE, 8, smooth=1))
    out += [box(.030, .018, .014, GREEN, .003, (.045, .03, .131)), box(.030, .018, .014, AMBER, .003, (-.045, .03, .131))]
    out += [tube([(0, -.09, .125), (0, -.10, .20), (0, -.19, .275)], .005, STEEL, 6), move(lathe("Tip", [(-.012, 0), (-.008, .012), (.008, .012), (.012, 0)], ORANGE, 10), 0, -.193, .280)]
    return out


def wing():
    """Folded along the body; unfolds about its root (origin) by turning round X. Lies along +Y."""
    out = [tube([(0, 0, 0), (0, .03, .0)], .010, STEEL, 8), box(.105, .012, .010, GUN, .003, (0, .036, 0))]
    out += [box(.120, .255, .010, WHITE, .003, (0, .168, 0))]
    for j in range(4):
        for s in (-1, 1):
            for z in (-1, 1):
                out.append(to(raised(.050, .054, .004, .003, CELL, .001), (s*.028, .072+.063*j, z*.005), (0, 0, z)))
    return out


def kryos_probe():
    parts = [b42.solid("Body", probe_body())]
    for k in range(3):
        a = math.radians((90, 215, 325)[k])
        o = b42.solid("Wing%d" % k, wing())
        pivot = empty("Hinge%d" % k, (.150*math.cos(a), -.115, .150*math.sin(a)))
        pivot.rotation_euler = (0, math.pi/2-a, 0)
        o.parent = pivot
        parts += [pivot, o]
    bpy.context.view_layer.update()
    export("kryos_probe", parts)


def probe_rack():
    """An open crate of .62 m: six probes stand in it, noses up. The game puts them in and takes them out."""
    w = .31
    out = [box(.604, .604, .045, GUN, .010, (0, 0, -.2835)), box(.596, .596, .02, STEEL, .006, (0, 0, .035))]
    for x in (-1, 1):
        for y in (-1, 1):
            out += [box(.050, .050, .608, WHITE, .010, (x*(w-.025), y*(w-.025), 0)), box(.072, .072, .07, ORANGE, .014, (x*(w-.032), y*(w-.032), .275)), box(.072, .072, .07, ORANGE, .014, (x*(w-.032), y*(w-.032), -.275))]
    for s in (-1, 1):
        for z in (.285, .035, -.265):
            out += [box(.54, .030, .034, TEAL if z > 0.1 else WHITE, .006, (0, s*(w-.018), z)), box(.030, .54, .034, TEAL if z > 0.1 else WHITE, .006, (s*(w-.018), 0, z))]
        out += [tube([(-.11, s*(w-.002), .16), (-.11, s*(w+.035), .16), (.11, s*(w+.035), .16), (.11, s*(w-.002), .16)], .013, ORANGE, 8, smooth=1), box(.30, .022, .10, WHITE, .006, (0, s*(w-.016), .16))]
        out += [box(.028, .012, .028, GREEN, .003, (.20, s*(w+.002), .035))]
    # Collars: foam rings in both decks.
    for x in (-.19, 0, .19):
        for y in (-.14, .14):
            for z in (.045, -.262):
                out.append(move(lathe("Collar", [(z-.012, .088), (z+.014, .092), (z+.018, .080), (z-.004, .074)], RUBBER, 18), x, y))
    parts = [b42.solid("Rack", out)]
    for i in range(6):
        parts.append(empty("Slot%d" % i, ((i % 3-1)*.19, (-.14, .14)[i//3], .10)))
    export("probe_rack", parts)


# ------------------------------------------------------------------ the bake
def frosty(ctx, P, N):
    """Blown snow on what looks up, frost low down; metal and paint keep their recipes."""
    k = bp.kit
    s = np.isin(ctx["ids"], [i for i, n in enumerate(ctx["names"]) if n.rstrip("~") == SNOW])
    if s.any():
        rip = k.fbm(P[s]*[1, .35, 1.6], 7, 61, 4)
        ctx["height"][s] += rip*.012
        ctx["color"][s] += (np.array(k.lin("#a9c8dc"))-ctx["color"][s])*(np.clip((.55-rip)*.9+k.smooth(.8, .4, ctx["ao"][s])*.5, 0, 1)*.5)[:, None]
    f = k.smooth(.60, .84, np.maximum(0, N[:, 2])*.42+ctx["big"]*.42+ctx["mid"]*.30+.16*k.smooth(.8, 0, P[:, 2])-.08)*.8*~s
    ctx["color"] += (np.array(k.lin("#dfe9f0"))*(.86+.22*ctx["fine"])[:, None]-ctx["color"])*f[:, None]
    ctx["rough"] += (.84-ctx["rough"])*f
    ctx["metal"] *= 1-f
    ctx["height"] += f*.002


def bake(part):
    if part in ("kryos_cave", "rock_textures"):
        return
    if part in ("kryos_outpost", "kryos_dig"):
        bp.EXTRA[part] = frosty
        bp.REACH[part] = (.7, .014)
    else:
        bp.REACH[part] = (.12, .004)
        # Overlapping boxes flicker: bake_parts moves their skins apart. Nothing is stripped, the wings move.
        bp.FINE[part] = dict(gap=.0024, lift=.0036)
        bp.strip_hidden = lambda objects: (sum(len(o.data.polygons) for o in objects), 0)
    bp.bake(part, {"kryos_outpost": 4096, "kryos_dig": 2048}.get(part, 1024), bp.MODELS/"sites" if part in ("kryos_outpost", "kryos_dig") else bp.MODELS, 12 if part == "kryos_outpost" else 24)


if __name__ == "__main__":
    for part in [a for a in sys.argv[1:] if not a.startswith("-")] or ["rock_textures", "kryos_cave", "kryos_dig", "kryos_outpost", "kryos_probe", "probe_rack"]:
        if "--bake" in sys.argv:
            bake(part)
            continue
        bpy.ops.wm.read_factory_settings(use_empty=True)
        b42.materials()
        for name in ("Cave icicle", "Cave ice", "Cave solid", "Cave snow"):
            bc.MATS[name] = bpy.data.materials.new(name)
        globals()[part]()
