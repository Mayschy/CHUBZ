"""Repaint the rocket parts: one baked atlas per part instead of 5-18 tiled
materials, hidden faces removed. Geometry, node names and pivots stay.

    python3 tools/bake_parts.py [part ...]     (pip install bpy; all parts by default)
Reads assets/source/parts/<part>.glb (the model as built, copied there on the
first run), writes assets/models/<part>.glb, assets/textures/parts/<part>_*.webp
and <part>.tres. Rebuilt a part with another script? Delete its copy in
assets/source/parts first, then run this for that part.
"""
import json
import math
import re
import shutil
import sys
import time
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
import bmesh
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from PIL import Image, ImageDraw, ImageFont
import bake_kit as kit

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT/"assets/source/parts"
MODELS = ROOT/"assets/models"
TEXTURES = ROOT/"assets/textures/parts"

BIG = "big_leg tank wide titan capsule passenger lounge horizon booster heavy quad cargo_bay engine duo big_booster hold".split()
SMALL = ("adapter aurora battery brace chute collar crate_large crate_small dispatch drogue ejector engine_cover fairing fin "
         "heavy_cover hoist jetpack ladder lamp leaf leg rcs ring shield shoulder solar sunbook sunframe sunleaf taper titan_ring titan_shield wide_ring wing").split()
# Lights, glass, solar cells and printed labels keep their own materials: code
# switches some of them by name (worklight.gd, daylight.gd).
KEEP = re.compile(r"LED|Nav(Port|Starboard)|LampLens|lamp$|screen$|[Gg]lazing|silicon|indicator|Discharge|Dial face|beacon|Crate code|Hazard|Ready|Standby|status|Tractor|Stencil")
WHITE, TEAL, ORANGE = "#ece8db", "#2ba39a", "#f0692a"
RECIPES = {
    "Painted aluminium": dict(color=WHITE, rough=.40, chips=.55, grime=.62, tone=.12),
    "Service enamel": dict(color="#c3d2cd", rough=.42, chips=.5, grime=.65, tone=.14),
    "Lagoon enamel": dict(color=TEAL, rough=.38, chips=.72, grime=.6, tone=.2),
    "Deep lagoon": dict(color="#155e63", rough=.40, chips=.6, grime=.6),
    "Signal orange": dict(color=ORANGE, rough=.38, chips=.75, grime=.6, tone=.18),
    "Corner orange": dict(color=ORANGE, rough=.40, chips=.9, grime=.75, tone=.18),
    "Brushed aluminium": dict(color="#b9c3c8", rough=.33, metal=.88, kind="metal", grime=.7),
    "Satin gunmetal": dict(color="#424d57", rough=.42, metal=.62, kind="metal", chips=.5, grime=.5),
    "Polished contact wear": dict(color="#d9ceb0", rough=.24, metal=.9, kind="metal", grime=.45),
    "Copper": dict(color="#dc8850", rough=.30, metal=.85, kind="metal", grime=.6, tone=.3),
    "Heat patina": dict(color="#8a7f86", rough=.38, metal=.8, kind="metal", grime=.55, tone=.2, patina=1),
    "Sintered ceramic": dict(color="#5b4a3d", rough=.86, kind="rubber", grime=.7, tone=.3),
    "Boot tread": dict(color="#2a2f36", rough=.8, kind="rubber", grime=.35),
    "Polymer grip": dict(color="#303a45", rough=.6, kind="rubber", grime=.35),
    "Titanium": dict(color="#aebbc7", rough=.30, metal=.88, kind="metal", grime=.6, patina=.35),
    "Ceramic": dict(color="#eef2ee", rough=.34, chips=.35, grime=.5),
    "Carbon": dict(color="#2b333c", rough=.42, metal=.4, kind="metal", grime=.3),
    "Coil": dict(color="#e08a45", rough=.28, metal=.85, kind="metal", grime=.5),
    "Enamel": dict(color=TEAL, rough=.34, chips=.6, grime=.45),
    "Porcelain": dict(color="#f1e8d2", rough=.36, chips=.5, grime=.55),
    "Petrol": dict(color="#1d5560", rough=.40, chips=.55, grime=.5),
    "Gold foil": dict(color="#f2b445", rough=.26, metal=.85, kind="metal", grime=.25, tone=.3),
    "Cargo strap": dict(color="#3a4650", rough=.85, kind="rubber", grime=.5),
    "Pip yellow": dict(color="#ffb02a", rough=.42, chips=.75, grime=.6),
    "Heat tile": dict(color="#34373c", rough=.86, kind="rubber", chips=.5, grime=.35, tone=.22, under="#8d8579", under_metal=0),
    "Heat tile dark": dict(color="#26282d", rough=.90, kind="rubber", chips=.5, grime=.35, tone=.22, under="#8d8579", under_metal=0),
    "Heat tile pale": dict(color="#4a4b4e", rough=.82, kind="rubber", chips=.5, grime=.4, tone=.25, under="#9b9284", under_metal=0),
    "Warning stripe": dict(color="#ffb02a", rough=.45, chips=.85, grime=.7, tone=.14),
    "Bay liner": dict(color="#71858b", rough=.50, metal=.25, chips=.5, grime=.6, tone=.14),
    "Tread mat": dict(color="#3a444c", rough=.74, kind="rubber", chips=.5, grime=.6),
    "Ceramic trim": dict(color="#e6dcc0", rough=.40, chips=.5, grime=.6),
}
# Enamel shells that get panel lines: vertical seams, height step of the rings.
PANELS = {"tank": (8, .45), "wide": (10, .57), "titan": (12, .7), "capsule": (8, .5), "passenger": (8, .5), "lounge": (10, .5), "horizon": (10, .5),
          "booster": (6, .6), "battery": (8, .3), "adapter": (8, .4), "taper": (10, .4), "shoulder": (10, .4), "collar": (8, .3), "fairing": (6, .4), "cargo_bay": (8, .6),
          "duo": (9, .42), "big_booster": (8, .47), "hold": (9, .70)}
# Stencils: text, letter height (m), angle (0 faces -Y), height, colour, quarter turns.
MARKS = {
    "tank": [("CHUBZ", .20, 1.57, .0, TEAL, 1), ("T-10", .11, -1.57, .32, "#33404a", 0), ("FUEL", .075, -1.57, .16, ORANGE, 0), ("CHUBZ", .20, -2.75, .0, TEAL, 1)],
    "wide": [("CHUBZ", .30, 1.57, .0, TEAL, 1), ("T-24", .16, -1.57, .40, "#33404a", 0), ("FUEL", .10, -1.57, .18, ORANGE, 0), ("CHUBZ", .30, 3.14, .0, TEAL, 1)],
    "titan": [("CHUBZ", .46, 1.25, .0, TEAL, 1), ("T-96", .24, -1.25, .55, "#33404a", 0), ("NO SMOKING", .10, -1.25, .28, ORANGE, 0), ("CHUBZ", .46, -2.4, .0, TEAL, 1)],
    "booster": [("S-04", .13, 1.57, .45, "#33404a", 1), ("KEEP AWAY", .085, -1.57, .10, ORANGE, 1)],
    "passenger": [("CREW", .13, 1.57, .30, TEAL, 0), ("C-02", .085, -1.57, .30, "#33404a", 0)],
    "capsule": [("C-01", .085, 1.9, -.12, "#33404a", 0)],
    "battery": [("40 kWh+", .10, 1.57, .0, "#33404a", 0)],
    "taper": [("T-62", .12, 1.57, .0, "#33404a", 0)],
    "shoulder": [("T-80", .12, 1.57, .0, "#33404a", 0)],
    "duo": [("CHUBZ", .115, 2.22, .19, TEAL, 0), ("P-02", .115, -2.22, .19, "#33404a", 0)],
    "big_booster": [("S-19", .30, -.30, .80, "#33404a", 0), ("NO OFF SWITCH", .135, .05, -.92, ORANGE, 0), ("CHUBZ", .34, 1.95, .02, TEAL, 0), ("CHUBZ", .34, -2.10, .02, TEAL, 0),
                    ("STAMPEDE", .19, 2.05, -.90, "#33404a", 0), ("STAMPEDE", .19, -2.05, -.90, "#33404a", 0), ("S-19", .26, 1.95, .82, "#33404a", 0)],
    "hold": [("G-06", .27, -.47, .72, WHITE, 0), ("FREIGHT", .155, .47, .72, WHITE, 0), ("CHUBZ", .33, 1.92, .0, TEAL, 1), ("CHUBZ", .33, -1.92, .0, TEAL, 1), ("G-06", .17, 1.22, .0, "#33404a", 1),
             ("G-06", .17, -1.22, .0, "#33404a", 1)],
    "fairing": [("N-01", .08, .7, -.05, "#33404a", 0)],
}
# Soot that climbs from a hot end: from this height, over this many metres.
SCORCH = {"duo": (-.47, .34, .75), "big_booster": (-3.10, .95, .9)}
# Nested slides: metres along their own +Z, into the tube around them.
TELESCOPE = {"leg": {"SlideA": -.0015, "SlideB": .0075, "SlideC": .0165}, "big_leg": {}}
# The nozzle lip hugs a sloped liner: growing it would only chase the liner.
SINK = {"booster"}
FONT = next((f for f in ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", "C:/Windows/Fonts/arialbd.ttf") if Path(f).exists()), None)


def strip_hidden(objects):
    """Drop faces nobody can see from outside the part. Each object is tested
    alone: a gimbal or a door may move away from its neighbour."""
    rng = np.random.default_rng(5)
    dirs = rng.normal(size=(56, 3))
    dirs /= np.linalg.norm(dirs, axis=1, keepdims=True)
    total = gone = 0
    for o in objects:
        me = o.data
        tree = BVHTree.FromPolygons([v.co for v in me.vertices], [p.vertices for p in me.polygons], epsilon=0)
        size = max(o.dimensions)
        dead = []
        # Long slivers of a hull peek out between pipes: sample them densely.
        for p in me.polygons:
            n = p.normal
            c = [me.vertices[i].co for i in p.vertices]
            edge = max((c[0]-c[1]).length, (c[1]-c[2]).length, (c[2]-c[0]).length)
            count = max(6, min(260, int(edge/.012)))
            w = rng.random((count, 2))
            w[:, 0] = (np.arange(count)+w[:, 0])/count
            flip = rng.permutation(3)
            # What shows of a covered face shows at its border: walk round it every 5 mm.
            rim = [[(k == i)*(1-t)+(k == (i+1) % 3)*t for k in range(3)] for i in range(3)
                   for t in np.linspace(.01, .99, max(2, min(50, int((c[i]-c[(i+1) % 3]).length/.005))))]
            hidden = True
            for k in range(count+len(rim)):
                if k < count:
                    u, v = w[k]
                    q = (1-u, u*(1-v), u*v)
                else:
                    q = [rim[k-count][i]*.985+.005 for i in flip]
                pt = c[flip[0]]*q[0]+c[flip[1]]*q[1]+c[flip[2]]*q[2]+n*.0006
                for j in range(12 if count > 12 else 24):
                    d = Vector(dirs[(k*7+j) % len(dirs)])
                    if d.dot(n) < 0:
                        d = -d
                    if tree.ray_cast(pt, d, size*4)[0] is None:
                        hidden = False
                        break
                if not hidden:
                    break
            if hidden:
                dead.append(p.index)
        total += len(me.polygons)
        gone += len(dead)
        if dead and len(dead) < len(me.polygons):
            b = bmesh.new()
            b.from_mesh(me)
            b.faces.ensure_lookup_table()
            bmesh.ops.delete(b, geom=[b.faces[i] for i in dead], context="FACES")
            b.to_mesh(me)
            b.free()
    return total, gone


def weld(o):
    """glTF splits vertices along every seam: join them again and drop the
    zero-area faces, which would blow the unwrap up. Shading stays."""
    me = o.data
    at, where, points = {}, [], []
    for v in me.vertices:
        k = tuple(round(c, 5) for c in v.co)
        if k not in at:
            at[k] = len(points)
            points.append(v.co.copy())
        where.append(at[k])
    layer = me.uv_layers.active
    corner = me.corner_normals
    faces, mats, normals, uvs, seen = [], [], [], [], set()
    for p in me.polygons:
        f = [where[i] for i in p.vertices]
        if len(set(f)) < len(f) or p.area < 1e-9:
            continue
        # Exact duplicates (same corners, same winding) flicker for sure.
        k = f.index(min(f))
        key = tuple(f[k:]+f[:k])
        if key in seen:
            continue
        seen.add(key)
        faces.append(f)
        mats.append(p.material_index)
        for l in p.loop_indices:
            normals.append(corner[l].vector.copy())
            uvs.append(tuple(layer.data[l].uv) if layer else (0, 0))
    new = bpy.data.meshes.new(me.name)
    new.from_pydata(points, [], faces)
    for m in me.materials:
        new.materials.append(m)
    new.polygons.foreach_set("material_index", mats)
    new.polygons.foreach_set("use_smooth", [True]*len(faces))
    lay = new.uv_layers.new(name="UVMap")
    lay.data.foreach_set("uv", [c for uv in uvs for c in uv])
    new.normals_split_custom_set(normals)
    print("  welded", len(me.vertices), "->", len(points), "faces", len(me.polygons), "->", len(faces))
    o.data = new


def separate(objects, gap=.0017, lift=.0028, passes=8, most=.010, sink=False):
    """Two skins closer than `gap` flicker. Raise the smaller piece until it
    stands `lift` above the larger one; repeat, because a stack of three skins
    (hull, plate, rim) needs one step per layer. All objects are tested
    together: a stowed slide lies flush with its neighbour. `sink` lets the
    smaller piece shrink below the larger one instead."""
    rng = np.random.default_rng(3)
    where, faces, owner = [], [], []        # world corners, faces, (object, polygon)
    for n, o in enumerate(objects):
        base = len(where)
        where += [o.matrix_world@v.co for v in o.data.vertices]
        faces += [[base+i for i in p.vertices] for p in o.data.polygons]
        owner += [n]*len(o.data.polygons)
    # A piece is what hangs together through edges of exactly two faces: boxes
    # that merely touch stay apart. Seams split vertices, so weld by position.
    at = {}
    spot = [at.setdefault((tuple(round(c, 5) for c in v)), len(at)) for v in where]
    edges = {}
    for i, f in enumerate(faces):
        for a, b in zip(f, f[1:]+f[:1]):
            edges.setdefault((owner[i], min(spot[a], spot[b]), max(spot[a], spot[b])), []).append(i)
    parent = list(range(len(faces)))

    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i
    for pair in edges.values():
        if len(pair) == 2:
            parent[root(pair[0])] = root(pair[1])
    piece = [root(i) for i in range(len(faces))]
    # Give every piece corners of its own, then it can move alone.
    corner, own, points = [], {}, []
    for f, k in zip(faces, piece):
        c = []
        for i in f:
            key = (k, spot[i])
            if key not in own:
                own[key] = len(points)
                points.append(where[i].copy())
            c.append(own[key])
        corner.append(c)
    start = [p.copy() for p in points]
    cross = [(points[c[1]]-points[c[0]]).cross(points[c[2]]-points[c[0]]) for c in corner]
    area = {}
    for k, n in zip(piece, cross):
        area[k] = area.get(k, 0)+n.length/2
    out = {}
    for c, n in zip(corner, cross):
        for i in c:
            out[i] = out.get(i, Vector())+n
    push = {}
    for i, n in out.items():
        push[i] = n.normalized() if n.length > 0 else Vector()
    # At a box corner the mean normal is skew: go further so each side gains `lift`.
    tight = {}
    for c, n in zip(corner, cross):
        if n.length > 2e-8:
            for i in c:
                tight[i] = min(tight.get(i, 1), push[i].dot(n.normalized()))
    for i in push:
        push[i] = push[i]/max(.55, tight.get(i, 1))
    first, lifted, height_of = 0, set(), {}
    for turn in range(passes):
        tree = BVHTree.FromPolygons(points, corner)
        need, clash = {}, {}
        for i, c in enumerate(corner):
            a, b, d = (points[j] for j in c)
            n = (b-a).cross(d-a)
            size = n.length/2
            if size < 1e-7:
                continue
            n.normalize()
            count = max(1, min(40, int(size/1e-4)))
            w = rng.random((count, 2)) if count > 1 else [(5/9, .5)]
            for u, v in w:
                s = math.sqrt(u)
                p = a*(1-s)+b*(s*(1-v))+d*(s*v)
                q, left = p-n*gap, gap*2
                for _ in range(8):
                    hit = tree.ray_cast(q, n, left)
                    if hit[0] is None:
                        break
                    j = hit[2]
                    if piece[j] != piece[i] and hit[1].dot(n) > .97:
                        above = (hit[0]-p).dot(n)       # of the other skin
                        x, y = piece[i], piece[j]
                        if (area[x], x) < (area[y], y):
                            small, height = x, -above
                        else:
                            small, height = y, above
                        need[small] = max(need.get(small, 0), lift+height if sink else lift-height)
                        clash[small] = clash.get(small, 0)+size/count
                    step = (hit[0]-q).length+1e-5
                    q = q+n*step
                    left -= step
                    if left <= 0:
                        break
        moved = {k for k, a in clash.items() if a > 2e-5 and height_of.get(k, 0)+need[k] <= most}
        first = first or sum(clash.values())
        if not moved:
            break
        lifted |= moved
        for k in moved:
            height_of[k] = height_of.get(k, 0)+need[k]
        done = set()
        for c, k in zip(corner, piece):
            if k in moved:
                for i in c:
                    if i not in done:
                        done.add(i)
                        points[i] = points[i]+push[i]*(-need[k] if sink else need[k])
    far = max([(a-b).length for a, b in zip(points, start)] or [0])
    print("  lifted %d pieces in %d passes, at most %.1f mm, %.0f cm2 were flickering, %.1f left" % (
        len(lifted), turn+1, far*1e3, first*1e4, sum(clash.values())*1e4))
    # Back into the meshes; corners shared with a piece that stays are split.
    base = 0
    for o in objects:
        me = o.data
        count = len(me.polygons)
        mine = range(base, base+count)
        if any(piece[i] in lifted for i in mine):
            b = bmesh.new()
            b.from_mesh(me)
            tag = b.faces.layers.int.new("piece")
            b.faces.ensure_lookup_table()
            for i in mine:
                b.faces[i-base][tag] = i
            for k in sorted({piece[i] for i in mine} & lifted):
                bmesh.ops.split(b, geom=[f for f in b.faces if piece[f[tag]] == k])
            back = o.matrix_world.inverted()
            for f in b.faces:
                i = f[tag]
                if piece[i] in lifted:
                    for v in f.verts:
                        j = min(corner[i], key=lambda j: (start[j]-o.matrix_world@v.co).length_squared) if not v.tag else None
                        if j is not None:
                            v.co = back@points[j]
                            v.tag = True
            b.faces.layers.int.remove(tag)
            b.to_mesh(me)
            b.free()
            me.update()
        base += count


def kept_loops(o):
    keep = [bool(KEEP.search(m.name)) for m in o.data.materials]
    return np.array([i for p in o.data.polygons if keep[p.material_index] for i in p.loop_indices], dtype=int)


def read_uv(o):
    layer = o.data.uv_layers[0].data
    uv = np.empty(len(layer)*2, np.float32)
    layer.foreach_get("uv", uv)
    return uv.reshape(-1, 2)


def write_uv(o, loops, value):
    if len(loops):
        uv = read_uv(o)
        uv[loops] = value
        o.data.uv_layers[0].data.foreach_set("uv", uv.ravel())


def unwrap(objects, margin):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        if not o.data.uv_layers:
            o.data.uv_layers.new(name="UVMap")
        keep = [bool(KEEP.search(m.name)) for m in o.data.materials]
        for p in o.data.polygons:
            p.select = not keep[p.material_index]
        o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_mode(type="FACE")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=margin, area_weight=0, correct_aspect=True, scale_to_bounds=False)
    bpy.ops.uv.average_islands_scale()
    bpy.ops.uv.pack_islands(rotate=True, margin=margin, shape_method="AABB")
    bpy.ops.object.mode_set(mode="OBJECT")


def stencil(text, px=160):
    font = ImageFont.truetype(FONT, px)
    box = font.getbbox(text)
    img = Image.new("L", (box[2]-box[0]+20, box[3]-box[1]+20), 0)
    ImageDraw.Draw(img).text((10-box[0], 10-box[1]), text, 255, font=font)
    a = np.asarray(img, np.float32)/255
    # Stencil bridges.
    for y in (.36, .70):
        k = int(a.shape[0]*y)
        a = a.copy()
        a[k:k+max(2, a.shape[0]//34)] = 0
    return a


def details(part):
    def extra(ctx):
        P, N = ctx["P"], ctx["N"]
        names = ctx["names"]
        r = np.hypot(P[:, 0], P[:, 1])
        a = np.arctan2(P[:, 0], -P[:, 1])
        z = P[:, 2]
        out = (N[:, 0]*P[:, 0]+N[:, 1]*P[:, 1])/np.maximum(r, 1e-6)
        enamel = np.isin(ctx["ids"], [i for i, n in enumerate(names) if n in ("Painted aluminium", "Service enamel", "Lagoon enamel", "Ceramic", "Deep lagoon")])
        skin = enamel & (out > .86) & (r > .30)
        if part in PANELS and skin.any():
            count, step = PANELS[part]
            pitch = math.tau/count
            d = np.abs((a/pitch-np.floor(a/pitch)-.5)*pitch)*r
            lo, hi = np.percentile(z[skin], [1, 99])
            rows = max(1, int(round((hi-lo)/step)))
            levels = [lo+(hi-lo)*k/rows for k in range(1, rows)]
            for v in levels:
                d = np.minimum(d, np.abs(z-v))
            groove = (1-kit.smooth(.0035, .0085, d))*skin
            near = [v+s*.030 for v in levels for s in (-1, 1)] or [lo+.05, hi-.05]
            dome = kit.rivets(a, z, r, max(24, int(56*np.median(r[skin])/.7)), near, .0085)*skin
            ctx["height"] += dome*.0040-groove*.0050
            ctx["color"] *= (1-.58*groove)[:, None]
            ctx["edge"][:] = np.maximum(ctx["edge"], dome*.55)
            # Plates were never painted from one can.
            cell = np.floor(a/pitch-.5)*7+sum((z > v) for v in levels)*13
            tint = (kit._hash(cell.astype(np.int64), np.int64(3)*np.ones(len(cell), np.int64), np.ones(len(cell), np.int64), 11)-.5)*.10
            ctx["color"] *= (1+tint*skin)[:, None]
        for text, height, theta, level, colour, turn in MARKS.get(part, []):
            mask = stencil(text)
            u = np.angle(np.exp(1j*(a-theta)))*r
            v = z-level
            if turn:
                u, v = v, -u
            k = mask.shape[0]/(height*1.13)
            x = (u*k+mask.shape[1]/2).astype(int)
            y = (mask.shape[0]/2-v*k).astype(int)
            hit = skin & (np.abs(np.angle(np.exp(1j*(a-theta)))) < 1.3) & (x >= 0) & (x < mask.shape[1]) & (y >= 0) & (y < mask.shape[0])
            w = np.zeros(len(P))
            w[hit] = mask[y[hit], x[hit]]
            w *= kit.smooth(.26, .36, ctx["mid"])
            ctx["color"] += (kit.lin(colour)-ctx["color"])*w[:, None]*.92
        if part in SCORCH:
            low, reach, most = SCORCH[part]
            lick = kit.fbm(np.stack([P[:, 0], P[:, 1], P[:, 2]*.16], 1), 7.5, 91, 4)
            soot = np.clip(1.15-(z-low)/(reach*(.25+1.5*lick)), 0, 1)**1.5*most*np.isin(ctx["ids"], [i for i, n in enumerate(names) if "tile" not in n])
            ctx["color"] *= (1-.80*soot)[:, None]*(1+soot[:, None]*np.array([.10, .0, -.08]))
            ctx["rough"] += soot*.25
        for i, n in enumerate(names):
            s = ctx["ids"] == i
            if n == "Warning stripe" and s.any():
                # Diagonal black bars; along the longer way of the strip.
                side = np.abs(N[s][:, 2]) < .6
                u = np.where(side, a[s]*np.maximum(r[s], .4)+z[s], P[s][:, 0]+P[s][:, 1])
                bar = kit.smooth(.235, .265, np.abs((u/.115) % 1-.5))
                ctx["color"][s] += (kit.lin("#262b31")*(.8+.4*ctx["mid"][s])[:, None]-ctx["color"][s])*(1-bar)[:, None]
            elif n == "Tread mat" and s.any():
                x, y = P[s][:, 0]*26, P[s][:, 1]*26
                odd = (np.floor(x)+np.floor(y)) % 2 > 0
                t = np.where(odd, x-np.floor(x), y-np.floor(y))-.5
                w2 = np.where(odd, y-np.floor(y), x-np.floor(x))-.5
                bump = kit.smooth(1, .7, np.hypot(t/.12, w2/.42))*(np.abs(N[s][:, 2]) > .8)
                ctx["height"][s] += bump*.004
                ctx["color"][s] *= (1+.55*bump)[:, None]
                ctx["edge"][np.where(s)[0]] = np.maximum(ctx["edge"][s], bump*.45)
        for i, n in enumerate(names):
            p = RECIPES.get(n, {}).get("patina", 0)
            s = ctx["ids"] == i
            if p and s.any():
                # Straw, purple and blue bands of heated steel.
                t = kit.fbm(P[s]*[1, 1, 2.2], 3.1, 77, 3)*1.7-.35+(z[s]-z[s].min())/max(.05, np.ptp(z[s]))*.35
                ramp = np.array([kit.lin(c) for c in ("#9aa0a6", "#c09a62", "#8f5f7c", "#56709e", "#8d99a3")])
                q = np.clip(t, 0, .999)*4
                j = q.astype(int)
                f = (q-j)[:, None]
                ctx["color"][s] += ((ramp[j]*(1-f)+ramp[j+1]*f)*(.75+.5*ctx["mid"][s])[:, None]-ctx["color"][s])*p*.8
    return extra


def mean_colour(m):
    """Average base colour of a tiled material without a recipe."""
    node = m.node_tree.nodes.get("Principled BSDF")
    link = node.inputs["Base Color"].links
    if link:
        for n in m.node_tree.nodes:
            if n.type == "TEX_IMAGE" and n.image and n.image.colorspace_settings.name == "sRGB":
                a = np.empty(len(n.image.pixels), np.float32)
                n.image.pixels.foreach_get(a)
                c = a.reshape(-1, 4)[:, :3].mean(0)
                return np.where(c <= .04045, c/12.92, ((c+.055)/1.055)**2.4)
    return np.array(node.inputs["Base Color"].default_value[:3])


def save(a, path, quality, scale=1):
    img = Image.fromarray((np.clip(a[::-1], 0, 1)*255+.5).astype(np.uint8))
    if scale != 1:
        img = img.resize((img.width//scale, img.height//scale), Image.LANCZOS)
    img.save(path, quality=quality, method=5)


def write_import(path, normal=False):
    """VRAM compression from the first import; Godot fills in the rest."""
    f = Path(str(path)+".import")
    if f.exists():
        return
    f.write_text("[remap]\n\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\n\n[deps]\n\nsource_file=\"res://%s\"\n\n[params]\n\ncompress/mode=2\ncompress/high_quality=false\ncompress/normal_map=%d\nmipmaps/generate=true\nprocess/size_limit=%d\n" % (path.relative_to(ROOT).as_posix(), 1 if normal else 0, 1024 if normal else 0), newline="\n")


def write_material(name, folder):
    res = "res://"+folder.relative_to(ROOT).as_posix()+"/"
    (folder/(name+".tres")).write_text("""[gd_resource type="ORMMaterial3D" load_steps=4 format=3]

[ext_resource type="Texture2D" path="%(r)s%(n)s_color.webp" id="1"]
[ext_resource type="Texture2D" path="%(r)s%(n)s_orm.webp" id="2"]
[ext_resource type="Texture2D" path="%(r)s%(n)s_normal.webp" id="3"]

[resource]
resource_name = "%(n)s baked"
albedo_texture = ExtResource("1")
orm_texture = ExtResource("2")
normal_enabled = true
normal_texture = ExtResource("3")
ao_light_affect = 0.35
""" % dict(r=res, n=name), newline="\r\n")


def link_material(glb, name, folder):
    link_materials(glb, [name], folder)


def link_materials(glb, names, folder):
    """Point the model's import at the external materials."""
    f = Path(str(glb)+".import")
    rows = ['"%s baked": {\n"use_external/enabled": true,\n"use_external/path": "res://%s/%s.tres"\n}' % (n, folder.relative_to(ROOT).as_posix(), n) for n in names]
    sub = '_subresources={\n"materials": {\n'+",\n".join(rows)+"\n}\n}"
    if f.exists():
        s = f.read_text()
        s = re.sub(r"_subresources=\{.*?\n?\}(?=\n(gltf|fbx|\Z|\n))", lambda m: sub, s, count=1, flags=re.S)
        s = s.replace("gltf/embedded_image_handling=1", "gltf/embedded_image_handling=2")
    else:
        s = '[remap]\n\nimporter="scene"\nimporter_version=1\ntype="PackedScene"\n\n[deps]\n\nsource_file="res://%s"\n\n[params]\n\n%s\n' % (glb.relative_to(ROOT).as_posix(), sub)
    f.write_text(s, newline="\n")


def bake(name, size):
    start = time.time()
    SOURCE.mkdir(parents=True, exist_ok=True)
    TEXTURES.mkdir(parents=True, exist_ok=True)
    source = SOURCE/(name+".glb")
    if not source.exists():
        shutil.copy(MODELS/(name+".glb"), source)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(source))
    objects = [o for o in bpy.data.objects if o.type == "MESH"]
    poses = {o: o.matrix_world.copy() for o in objects}
    for o in objects:
        if o.data.users > 1:
            o.data = o.data.copy()
        b = bmesh.new()
        b.from_mesh(o.data)
        bmesh.ops.triangulate(b, faces=b.faces)
        b.to_mesh(o.data)
        b.free()
    total, gone = strip_hidden(objects)
    if name in TELESCOPE:
        # Tubes inside each other may not grow into their neighbours: every
        # object alone, and the flush mouths step in one after the other.
        for o in objects:
            separate([o], sink=True)
            for v in o.data.vertices:
                v.co.z += TELESCOPE[name].get(o.name, 0)
    else:
        separate(objects, sink=name in SINK)
    kept = {o: kept_loops(o) for o in objects}
    labels = {o: read_uv(o)[kept[o]] for o in objects if o.data.uv_layers}
    unwrap(objects, .003 if size > 1024 else .005)
    for o in objects:
        write_uv(o, kept[o], 20.0)      # out of the way of the atlas
    recipes = dict(RECIPES)
    for o in objects:
        for m in o.data.materials:
            if m.name not in recipes and not KEEP.search(m.name):
                recipes[m.name] = dict(color=mean_colour(m), rough=.45, chips=.55, grime=.6, metal=.05)
                print("  no recipe:", m.name)
    f = kit.facts(objects, size, .45, .014, 32)
    maps = kit.paint(f, recipes, 34+len(name), details(name))
    for o in labels:
        write_uv(o, kept[o], labels[o])
    save(maps["color"], TEXTURES/(name+"_color.webp"), 90)
    save(maps["orm"], TEXTURES/(name+"_orm.webp"), 86, 2)
    save(maps["normal"], TEXTURES/(name+"_normal.webp"), 92)
    for key in ("color", "orm", "normal"):
        write_import(TEXTURES/("%s_%s.webp" % (name, key)), key == "normal")
    write_material(name, TEXTURES)
    mat = bpy.data.materials.new(name+" baked")
    mat.use_nodes = True
    kit.assign(objects, mat, [m.name for o in objects for m in o.data.materials if KEEP.search(m.name)])
    for o in objects:
        me = o.data
        used = {p.material_index for p in me.polygons}
        for i in reversed(range(len(me.materials))):
            if i not in used:
                me.materials.pop(index=i)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=str(MODELS/(name+".glb")), use_selection=True, export_tangents=False)
    link_material(MODELS/(name+".glb"), name, TEXTURES)
    print("BAKED %s %d faces -%d hidden, %d s" % (name, total, gone, time.time()-start), flush=True)


if __name__ == "__main__":
    wanted = [a for a in sys.argv[1:] if not a.startswith("-")] or BIG+SMALL
    for part in wanted:
        bake(part, 2048 if part in BIG else 1024)
