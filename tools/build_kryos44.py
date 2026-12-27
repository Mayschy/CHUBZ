"""The old station on Kryos and its rover. Nobody knows who built them.

    python3 tools/build_kryos44.py [kryos_hut] [kryos_rover] [--check | --bake]      (pip install bpy)
kryos_hut writes assets/models/sites/kryos_hut.glb and data/sites/kryos_hut.json for scripts/flight/site_model.gd,
kryos_rover writes assets/models/kryos_rover.glb. Both unbaked: paint, frost, rust and occlusion live in the vertices.
The same models with plain named materials go to assets/source/parts; --bake paints those into one atlas each
and replaces the two models (run it last). --check only repeats the walk test.
Metres of the flight, origin on the ground in the middle. Blender +Y is -Z of the game. No lettering anywhere.
"""
import json
import math
import random
import struct
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
import bmesh
import numpy as np
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree
import bake_kit as kit
import bake_parts as bp
import build_parts42 as b42
import build_parts43 as b43
import build_chubz as bc
from build_chubz import move
from build_parts42 import RX, raised, export, empty
from build_parts43 import lathe, tube, to, coil, ribbon, thin, clipped, twin
from build_polar43 import sheet, lump, heap, beam, _along
from site_kit import Site

ROOT = Path(__file__).resolve().parents[1]
RY = Matrix.Rotation(math.pi/2, 3, "Y")            # lathe axis -> +X
BRICK, OXIDE, CREAM, GREY, IRON, RUST, BRASS = "Kryos brick", "Kryos oxide", "Kryos cream", "Kryos grey", "Kryos iron", "Kryos rust", "Kryos brass"
CANVAS, WOOL, WOOD, SOOT, RUBBER, SNOW, LEATHER = "Kryos canvas", "Kryos wool", "Kryos wood", "Kryos soot", "Kryos rubber", "Kryos snow", "Kryos leather"
L_CREAM, L_BRICK, L_FLOOR, PAPER, OCHRE, TEAL, CELL = "Kryos liner cream", "Kryos liner brick", "Kryos liner floor", "Kryos paper", "Kryos ochre", "Kryos teal", "Kryos cell"
GLASS, BULB, LIT = "Glass", "BeaconAmber", "BeaconWindow"      # names that site_model.gd knows
GLOWING = (GLASS, BULB, LIT)
PALETTE = {
    BRICK: dict(color="#8e3a2a", rough=.60, chips=.9, grime=.9), OXIDE: dict(color="#5f2c23", rough=.70, chips=.7, grime=.9),
    CREAM: dict(color="#d3c193", rough=.55, chips=.8, grime=.9), GREY: dict(color="#8f9496", rough=.46, metal=.65, kind="metal"),
    IRON: dict(color="#45474a", rough=.58, metal=.5, kind="metal"), RUST: dict(color="#7b4627", rough=.88),
    BRASS: dict(color="#c1913c", rough=.30, metal=.9, kind="metal"), CANVAS: dict(color="#a08a58", rough=.92, kind="rubber"),
    WOOL: dict(color="#4d5d68", rough=.95, kind="rubber"), WOOD: dict(color="#75604a", rough=.78, kind="rubber"),
    SOOT: dict(color="#1f1e1d", rough=.75, metal=.2), RUBBER: dict(color="#29292b", rough=.82, kind="rubber"),
    SNOW: dict(color="#e4edf4", rough=.80, kind="rubber"), LEATHER: dict(color="#5d3a26", rough=.62, kind="rubber"),
    L_CREAM: dict(color="#cdbd97", rough=.58), L_BRICK: dict(color="#7c382b", rough=.62), L_FLOOR: dict(color="#6f6d64", rough=.55, metal=.25, kind="metal"), PAPER: dict(color="#d8cfb6", rough=.9),
    OCHRE: dict(color="#e0a02a", rough=.60), TEAL: dict(color="#2f8f88", rough=.62), CELL: dict(color="#1c2740", rough=.20, metal=.3)}

FLOOR = .95                                        # top of the hut's floor over the ground
MAIN = (-1.6, .4)                                  # middle of the room
R, C = 2.0, .87                                    # vault inside: radius, height of its axis over the floor
SKIN = R+.12
HALF = 2.72                                        # room, from the middle to an end wall
DOOR_U, DOOR_W, DOOR_H = .40, 1.25, 1.65
PORCH = -2.50                                      # front of the sill, in the frame of the room
RAMP_RUN, RAMP_W = 2.20, 1.36
WINDOW = (.35, 1.30, .34)                          # round window at the back: along, up, radius
LAMPLIGHT = ((-1.55, 1.30, .17), (2.10, 1.34, .19)) # portholes to the door side: over the table, over the shelves
HATCH = (-.10, .88, .50)                           # sealed hatch in the left end: across, up, radius
SHED = (1.75, 5.95, -1.45, 1.75)                   # clear inside of the lean-to
WIND = Vector((-.42, .86, .28)).normalized()


# ------------------------------------------------------------------ small tools
def place(objects, at=(0, 0, 0), turn=0., m=None):
    m = m or Matrix.Translation(at) @ Matrix.Rotation(math.radians(turn), 4, "Z")
    for o in objects:
        o.data.transform(m)
    return objects


def rivets(rows, r=.013, h=.008, material=GREY):
    """Many round heads in one mesh, six triangles each: (point, normal)."""
    v, f = [], []
    for p, n in rows:
        n, p = Vector(n).normalized(), Vector(p)
        a = n.orthogonal().normalized()
        b, k = n.cross(a), len(v)
        v += [p+(a*math.cos(math.tau*i/6)+b*math.sin(math.tau*i/6))*r-n*.002 for i in range(6)]+[p+n*h]
        f += [(k+i, k+(i+1) % 6, k+6) for i in range(6)]
    return bc.mesh("Rivets", v, f, material)


def plate(points, thick, material, name="Plate"):
    """Flat polygon (counter-clockwise from its front) with a back and rims."""
    P = [Vector(p) for p in points]
    k = len(P)
    n = sum((a.cross(b) for a, b in zip(P, P[1:]+P[:1])), Vector()).normalized()
    return bc.mesh(name, P+[p-n*thick for p in P], [tuple(range(k)), tuple(reversed(range(k, 2*k)))]+[(i, k+i, k+(i+1) % k, (i+1) % k) for i in range(k)], material, False)


def wheel_(at, r, normal, material=IRON, spokes=4, wire=.011):
    """Handwheel."""
    o = [tube([(r*math.cos(math.tau*i/16), 0, r*math.sin(math.tau*i/16)) for i in range(16)], wire, material, 6, True), lathe("Boss", [(-.02, .02), (.012, .02), (.018, .012), (.018, 0)], BRASS, 10, turn=RX)]
    o += [tube([(0, 0, 0), (r*math.cos(a), 0, r*math.sin(a))], wire*.75, material, 5) for a in [math.tau*(i+.3)/spokes for i in range(spokes)]]
    return [to(q, at, normal) for q in o]


def blanket(fn, nu, nv, thick, seed, material=SNOW, ragged=.10):
    """What lies on something: fn(u, v) gives point and normal of the bed. Its rim dips under the bed."""
    def p(u, v):
        q, n = fn(u, v)
        a, b = 1-abs(2*u-1), 1-abs(2*v-1)
        e = min(1, a*(5+ragged*30*lump(v*3, seed, 0, 1, 1)))*min(1, b*(5+ragged*30*lump(u*3, seed, 0, 1, 2)))
        return Vector(q)+Vector(n)*(thick*max(0, e)**.55*(1+.35*lump(q[0], q[1], q[2], 1.6, seed))-.02)
    return sheet(p, nu, nv, material)


def drift(line, h, reach, seed, nu=34, nv=9, material=SNOW):
    """Snow blown against a wall: line(u) is the foot of the wall and its outward normal in plan.
    It starts inside the wall and ends .6 m under the ground, so that uneven ice shows no gap."""
    def p(u, v):
        q, n = line(u)
        end = math.sin(math.pi*min(1, max(0, u)))**.45
        k = 1+.22*lump(q[0], q[1], 0, .45, seed)
        t = v/.86
        z = h(u)*end*k*max(0, 1-t)**1.9*(1+.16*lump(q[0], t*2, 0, .9, seed+1))-.05*min(1, t)
        if v > .87:
            z = -.6
        s = reach*k*(.35+.65*end)*min(1, t)
        return (q[0]+n[0]*s, q[1]+n[1]*s, z-.03*(t >= 1))
    return sheet(p, nu, nv, material)


def mound(at, rx, ry, h, seed, n=16, rings=5):
    """A free heap with a skirt that goes .6 m down."""
    o = heap((at[0], at[1], at[2]-.04), rx, ry, h+.04, seed, SNOW, n, rings, .22)
    for v in o.data.vertices:
        if v.co.z < at[2]-.068:
            v.co.z = at[2]-.6
    return o


def box(w, d, h, material, edge=.008, at=(0, 0, 0), turn=None):
    """A chamfer only where it is wide enough to catch light: 44 triangles against 12."""
    if edge > .005:
        return b42.box(w, d, h, material, edge, at, turn)
    v = [(x*w/2, y*d/2, z*h/2) for z in (-1, 1) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    o = bc.mesh("Chip", v, [(4, 5, 6, 7), (3, 2, 1, 0)]+[(i, (i+1) % 4, 4+(i+1) % 4, 4+i) for i in range(4)], material, False)
    if turn is not None:
        o.data.transform(turn.to_4x4())
    return move(o, *at)


def bolt(at, normal=(0, 0, 1), r=.0085, h=.007, material=BRASS):
    """Hexagon head, sixteen triangles."""
    n, p = Vector(normal).normalized(), Vector(at)
    a = n.orthogonal().normalized()
    b = n.cross(a)
    v = [p+(a*math.cos(math.tau*i/6)+b*math.sin(math.tau*i/6))*q+n*z for q, z in ((r, -.002), (r*.9, h)) for i in range(6)]
    return bc.mesh("Rivets bolt", v, [(i, (i+1) % 6, 6+(i+1) % 6, 6+i) for i in range(6)]+[tuple(range(6, 12))], material)


def chip(w, d, h, material, at=(0, 0, 0), turn=None):
    """Small block without chamfers and without an underside: ten triangles."""
    v = [(x*w/2, y*d/2, z*h/2) for z in (-1, 1) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    o = bc.mesh("Chip", v, [(4, 5, 6, 7)]+[(i, (i+1) % 4, 4+(i+1) % 4, 4+i) for i in range(4)], material, False)
    if turn is not None:
        o.data.transform(turn.to_4x4())
    return move(o, *at)


def pad(w, h, corner, depth, material, edge):
    """Upright cushion or lid, finished on both sides."""
    o = raised(w, h, corner, depth, material, edge, 0)
    return [o, twin(o, 1)]


def shade(name, profile, material, n, inward=False, **k):
    """Open shell of revolution; a guess at its outside would be wrong half of the time."""
    o = b43._lathe(name, profile, material, n)
    if (sum(p.normal.to_2d().dot(p.center.to_2d()) for p in o.data.polygons) < 0) != inward:
        o.data.flip_normals()
    if "turn" in k:
        o.data.transform(k["turn"].to_4x4())
    return move(o, *k.get("at", (0, 0, 0)))


def dial(r, at, normal, needle, ticks=9, red=2):
    """Gauge without figures, lighter than the one of the Puffin: ticks are chips."""
    n = 20 if r > .045 else 14
    out = [lathe("Dial rim", [(-.012, r), (.008, r), (.012, r-.004), (.012, r-.008), (.003, r-.010)], BRASS, n, turn=RX), lathe("Dial", [(.003, r-.007), (.0035, 0)], SOOT, n, turn=RX)]
    lay = Matrix.Rotation(math.pi/2, 3, "X")
    for i in range(ticks):
        a = math.radians(-125+250*i/(ticks-1))
        q = r-.0165
        out.append(chip(.0034, .011, .0014, PAPER if i < ticks-red else L_BRICK, (q*math.sin(a), -.0046, q*math.cos(a)), Matrix.Rotation(a, 3, "Y") @ lay))
    a = math.radians(needle)
    out.append(chip(.0044, r*.74, .0016, OCHRE, (r*.26*math.sin(a), -.0064, r*.26*math.cos(a)), Matrix.Rotation(a, 3, "Y") @ lay))
    out.append(lathe("Hub", [(.003, .007), (.0095, .006), (.010, 0)], BRASS, 7, turn=RX))
    return [to(o, at, normal) for o in out]


def cone_tin(at, r, h, colour, band_=None):
    o = [move(lathe("Tin", [(0, 0), (0, r), (.006, r+.002), (.010, r), (h-.010, r), (h-.006, r+.002), (h, r), (h-.004, r-.006), (h-.004, 0)], colour, 10), *at)]
    if band_:
        o.append(move(lathe("Wrap", [(h*.2, r), (h*.2, r+.0025), (h*.75, r+.0025), (h*.75, r)], band_, 10), *at))
    return o


def join(name, objects, origin=(0, 0, 0)):
    """One node. Skins keep their grid, because paint and frost live in it."""
    for o in objects:
        if not o.name.startswith(("Sheet", "Shell", "Heap", "Rivets")):
            thin(o)
    o = b42.solid(name, objects, origin)
    o.location = origin
    return o


# ------------------------------------------------------------------ weather, occlusion, export
def lin(c):
    return np.array(kit.lin(c), float)


FROST, PALE, BARE, RUSTY, DIRT = map(lin, ("#dbe8f0", "#c9b8a0", "#7f8284", "#6d3d22", "#2c2622"))
ENAMEL = (BRICK, OXIDE, CREAM)
STEP = lambda a, b, x: np.clip((x-a)/(b-a), 0, 1)**2*(3-2*np.clip((x-a)/(b-a), 0, 1))
COLD = []                                          # (point, radius, strength): where frost creeps in


def corners(o):
    """Corner data in world space: points, normals, triangles, material names."""
    me = o.data
    me.calc_loop_triangles()
    n = len(me.loops)
    vi, co, no = np.empty(n, int), np.empty(len(me.vertices)*3), np.empty(n*3, np.float32)
    me.loops.foreach_get("vertex_index", vi)
    me.vertices.foreach_get("co", co)
    me.corner_normals.foreach_get("vector", no)
    F, k = np.empty(len(me.loop_triangles)*3, int), np.empty(len(me.loop_triangles), int)
    me.loop_triangles.foreach_get("loops", F)
    me.loop_triangles.foreach_get("material_index", k)
    F = F.reshape(-1, 3)
    slot = np.zeros(n, int)
    slot[F.ravel()] = np.repeat(k, 3)
    w = o.matrix_world
    V = co.reshape(-1, 3)[vi]@np.array(w.to_3x3()).T+np.array(w.translation)
    return V, no.reshape(-1, 3).astype(float), F, slot, [m.name.split(".")[0].rstrip("~") for m in me.materials]


def weather(V, N, slot, names, inside=False, amount=1.):
    """Colour and (roughness, metal) of every corner: faded enamel, rust, frost from the windward side."""
    C, U = np.zeros((len(V), 3)), np.zeros((len(V), 2))
    _, first, back = np.unique(np.round(V*500).astype(np.int64), axis=0, return_index=True, return_inverse=True)
    back = back.ravel()
    A = np.array([(noise.noise(V[i]*.9), noise.noise(V[i]*3.1+7), noise.noise(V[i]*9.+3)) for i in first])[back]
    for k, name in enumerate(names):
        at = slot == k
        if not at.any():
            continue
        b = bpy.data.materials[name].node_tree.nodes["Principled BSDF"]
        c = np.array(b.inputs["Base Color"].default_value[:3])
        u = np.array((b.inputs["Roughness"].default_value, b.inputs["Metallic"].default_value))
        a, n, v = A[at], N[at], V[at]
        c = c*(1+.20*a[:, :1]+.14*a[:, 1:2])
        u = np.tile(u, (len(c), 1))
        room = inside or name.startswith("Kryos liner")
        if name in ENAMEL and not room:
            sun = STEP(.0, 1.1, n[:, 2]+.8*a[:, 0]+.2)[:, None]
            c = c+(PALE-c)*.30*sun
            # Chalked paint, bare primer in blots, rust that runs down from the seams.
            r = STEP(.14, .40, a[:, 1]*.75+a[:, 2]*.55+.30*a[:, 0]+.10*(1-abs(n[:, 2])))[:, None]*amount
            c = c*(1-.34*STEP(.05, .55, -a[:, :1]-.4*a[:, 1:2]))
            c = c+(RUSTY*.8-c)*r*.85
            u[:, 0] += .25*r[:, 0]
        elif name in (GREY, IRON) and not room:
            r = STEP(.05, .45, a[:, 1]+a[:, 0]*.6)[:, None]*amount
            c = c+(RUSTY-c)*r*.60
            u += np.c_[.3*r, -.5*r]
        elif room:
            c = c*(1-.22*STEP(.0, .4, a[:, 1:2]))
            if name == L_FLOOR:                               # boots kept the middle of the floor bright
                w = np.exp(-((v[:, 1]-MAIN[1]+.15)/.75)**2)*(abs(v[:, 2]-FLOOR) < .01)
                c = c*(1+(.35*w+.7*a[:, 1]*w)[:, None])
        if name in (SNOW, OCHRE, TEAL, *GLOWING):
            c = c*(1-.10*a[:, :1]) if name == SNOW else np.tile(b.inputs["Base Color"].default_value[:3], (len(c), 1))
            f = np.zeros(len(c))
        elif room:
            f = np.zeros(len(c))
            for p, q, s in COLD:
                f = np.maximum(f, s*(1-STEP(.35, 1.15, np.linalg.norm(v-np.array(p), axis=1)/q+.50*a[:, 1]+.55*a[:, 2])))
        else:
            f = (.55 if name in ENAMEL else 1.)*STEP(.50, 1.05, n@np.array(WIND)*.62+np.maximum(0, n[:, 2])*.22+.55*a[:, 1]+.35*a[:, 0]+.70*a[:, 2]+.08+.34*(1-STEP(.0, 1.0, v[:, 2])))*.80*(amount if amount == 1 else .45)
        f = f[:, None]
        c = c+(FROST-c)*f
        C[at], U[at] = c, u*(1-f)+np.array((.82, 0))*f
    return np.clip(C, 0, 1), np.clip(U, 0, 1)


def godot(P):
    return np.stack([P[:, 0], P[:, 2], -P[:, 1]], 1)


def write_site(site, parts):
    """Site_kit takes the finished corners: occlusion, one draw call per node, colliders."""
    for o, inside in parts:
        V, N, F, slot, names = corners(o)
        F = F[np.linalg.norm(np.cross(V[F[:, 1]]-V[F[:, 0]], V[F[:, 2]]-V[F[:, 0]]), axis=1) > 1e-8]
        N[np.linalg.norm(N, axis=1) < .5] = (0, 0, 1)
        C_, U = weather(V, N, slot, names, inside)
        node = site.groups.setdefault(o.name, {"pivot": godot(np.array([o.location]))[0], "sets": {}})
        for key in {n if n in GLOWING else "Paint" for n in names}:
            at = np.array([(names[slot[f[0]]] == key) if key != "Paint" else names[slot[f[0]]] not in GLOWING for f in F])
            if not at.any():
                continue
            use, T = np.unique(F[at], return_inverse=True)
            T = T.reshape(-1, 3)
            row = np.concatenate([np.round(V[use], 5), np.round(N[use], 3), np.round(C_[use], 3), np.round(U[use], 3)], 1)
            _, a, b = np.unique(row, axis=0, return_index=True, return_inverse=True)
            use = use[a]
            node["sets"][key] = [(godot(V[use]), godot(N[use]), b.ravel()[T], C_[use], U[use], False)]
    # A room is small: with the usual five metres of reach it would be black.
    site.occlude = lambda V, N, tree: np.maximum(.16, Site.occlude(site, V, N, tree, reach=1.1, rays=20))
    site.save()
    # Plain importers should see glass as glass and the bulb alight.
    path = ROOT/"assets/models/sites"/(site.name+".glb")
    raw = path.read_bytes()
    n = struct.unpack("<I", raw[12:16])[0]
    doc = json.loads(raw[20:20+n])
    for m in doc["materials"]:
        if m["name"] == GLASS:
            m.update(alphaMode="BLEND", doubleSided=True)
            m["pbrMetallicRoughness"].update(baseColorFactor=[1, 1, 1, .24], roughnessFactor=.12)
        elif m["name"] == BULB:
            m["emissiveFactor"] = [1, .48, .16]
        elif m["name"] == LIT:
            m["emissiveFactor"] = [.9, .55, .22]
    j = json.dumps(doc, separators=(",", ":")).encode()
    j += b" "*(-len(j) % 4)
    path.write_bytes(struct.pack("<III", 0x46546C67, 2, 20+len(j)+len(raw)-20-n)+struct.pack("<II", len(j), 0x4E4F534A)+j+raw[20+n:])


# ------------------------------------------------------------------ hut: the pressure hull
def arc(deg, r=SKIN, u=0.):
    """On the vault: 0 is the back (+Y), 90 the top. Frame of the room."""
    a = math.radians(deg)
    return Vector((u, r*math.cos(a), C+r*math.sin(a)))


def loop(outer, n=44, low=14):
    """Cross-section (y, z), the same number of points inside and outside."""
    r = SKIN if outer else R
    z0 = -.10 if outer else -.03
    a0 = math.degrees(math.asin((z0-C)/r))
    deg = [a0*(1-i/4) for i in range(4)]+[180*i/(n-8) for i in range(n-7)]+[180-a0*(i+1)/4 for i in range(4)]
    P = [(r*math.cos(math.radians(a)), C+r*math.sin(math.radians(a))) for a in deg]
    y0 = P[0][0]
    if outer:
        q = lambda t, s: (s*((1-t)**2*y0+2*t*(1-t)*(y0-.17)+t*t*1.25), (1-t)**2*z0+2*t*(1-t)*-.42+t*t*-.42)
        k = low//2-1
        P += [q((i+1)/k, -1) for i in range(k)]+[(0, -.42)]+[q(1-i/k, 1) for i in range(k)]
    else:
        P += [(-y0+2*y0*(i+1)/low, z0) for i in range(low-1)]
    return P


def hoop(u0, u1, r0, r1, material, a0=-24., a1=204., n=30):
    """Bent bar of the vault with four faces and closed ends."""
    v, f = [], []
    for i in range(n+1):
        a = a0+(a1-a0)*i/n
        v += [arc(a, r0, u0), arc(a, r1, u0), arc(a, r1, u1), arc(a, r0, u1)]
    for i in range(n):
        f += [(4*i+k, 4*i+(k+1) % 4, 4*i+4+(k+1) % 4, 4*i+4+k) for k in range(4)]
    o = bc.mesh("Shell hoop", v, f+[(0, 3, 2, 1), tuple(4*n+k for k in range(4))], material)
    bc.weld(o)
    return o


def stringer(deg, u0, u1, r0, r1, w, material):
    a = math.degrees(w/2/max(r0, r1))
    v = [arc(deg+s*a, r, u) for u in (u0, u1) for s, r in ((-1, r0), (1, r0), (1, r1), (-1, r1))]
    o = bc.mesh("Stringer", v, [(0, 1, 2, 3), (7, 6, 5, 4)]+[(k, 4+k, 4+(k+1) % 4, (k+1) % 4) for k in range(4)], material, False)
    bc.weld(o)
    return o


def cut(o, cutters):
    for c in cutters:
        m = o.modifiers.new("Cut", "BOOLEAN")
        m.object, m.operation, m.solver = c, "DIFFERENCE", "EXACT"
    bpy.context.view_layer.update()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    o.modifiers.clear()
    o.data = me
    for c in cutters:
        bpy.data.objects.remove(c)


def barrel():
    """Wall as one closed body, so that door and windows can be cut out of it cleanly."""
    I, O = loop(False), loop(True)
    n = len(O)
    us = sorted({round(x, 4) for a, b, k in ((-2.95, -1.05, 7), (-1.05, 1.30, 9), (1.30, 2.95, 6)) for x in np.linspace(a, b, k+1)})
    v = [(u, *p) for L_ in (O, I) for u in us for p in L_]
    m = len(us)
    f, kind = [], []
    for j in range(m-1):
        for i in range(n):
            k = (i+1) % n
            f.append((j*n+i, j*n+k, (j+1)*n+k, (j+1)*n+i))
            kind.append(1 if -1.05 < (us[j]+us[j+1])/2 < 1.30 and i < 44 else 0 if i < 44 else 4)
            a = m*n
            f.append((a+j*n+i, a+(j+1)*n+i, a+(j+1)*n+k, a+j*n+k))
            kind.append(3 if i < 4 or 40 <= i else 2)
    for j, flip in ((0, 0), (m-1, 1)):
        for i in range(n):
            k = (i+1) % n
            q = (j*n+i, m*n+j*n+i, m*n+j*n+k, j*n+k)
            f.append(q[::-1] if flip else q)
            kind.append(4)
    o = bc.mesh("Shell", v, f, BRICK)
    for name in (CREAM, L_CREAM, L_BRICK, IRON):
        o.data.materials.append(bc.mat(name))
    o.data.polygons.foreach_set("material_index", kind)
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(o.data)
    bm.free()
    cy = lambda u, z, r, s: lathe("Cutter", [(1.4, 0), (1.4, r), (2.6, r), (2.6, 0)], IRON, 28, turn=RX if s < 0 else Matrix.Rotation(-math.pi/2, 3, "X"), at=(u, 0, z))
    door = box(DOOR_W+.10, 1.0, DOOR_H+.08, IRON, 0, (DOOR_U, -2.0, (DOOR_H+.08)/2-.03))
    cut(o, [door, cy(WINDOW[0], WINDOW[1], WINDOW[2]+.03, 1), *[cy(u, z, r+.025, -1) for u, z, r in LAMPLIGHT]])
    o.data.polygons.foreach_set("use_smooth", [True]*len(o.data.polygons))
    return o


def head(s):
    """Dished end, bolted on: rows from the rim to the middle, a stiffening ring and eight bars."""
    O = loop(True)
    n = len(O)
    mid = .78
    dish = lambda q: s*(2.93+.30*math.sqrt(max(0, 1-(q*.985)**2.3)))
    p = lambda i, q: Vector((dish(q), O[i % n][0]*q, mid+(O[i % n][1]-mid)*q))
    o = sheet(lambda u, v: p(int(round(u*n)), 1-v), n, 8, BRICK, True, "Shell head")
    bc.weld(o)
    out = [o]
    rows = []
    for i in range(0, 44, 1):
        for q in (.93, .62):
            a, b = p(i, q), p(i, q-.02)
            c = p(i+1, q)
            k = (c-a).cross(b-a).normalized()
            k = k if k.x*s > 0 else -k
            rows.append((a, k))
    out.append(rivets(rows, .016, .010))
    for i in (2, 9, 15, 22, 29, 35, 42):
        P = [p(i, q) for q in (.90, .78, .66, .54, .42, .30, .2)]
        out.append(ribbon(P, [(s, 0, .15)]*7, .09, OXIDE, .022))
    return out


def port(at, normal, r, inside, glass=True, ring=BRASS):
    """Bolted brass ring; the inner one is slimmer."""
    out = [to(q, at, normal) for q in [lathe("Port", [(-.05, r-.012), (.030, r-.012), (.040, r), (.040, r+.022), (.030, r+.060), (-.06, r+.066)], ring, 30, turn=RX)]]
    n = Vector(normal).normalized()
    a = n.orthogonal().normalized()
    b = n.cross(a)
    k = 8 if r < .25 else 12
    out += [bolt(Vector(at)+n*.034+(a*math.cos(math.tau*i/k)+b*math.sin(math.tau*i/k))*(r+.034), n, .012, .012, GREY) for i in range(k)]
    return out


def pane(at, normal, r):
    return to(lathe("Pane", [(-.006, 0), (-.006, r), (.006, r), (.006, 0)], GLASS, 24, turn=RX), at, normal)


def hull():
    out, glass = [barrel()]+head(-1)+head(1), []
    skip_door = lambda u, a: DOOR_U-.86 < u < DOOR_U+.86 and 140 < a < 240
    skip_port = lambda u, a: any(abs(u-q[0]) < .34 and 150 < a < 185 for q in LAMPLIGHT) or abs(u-WINDOW[0]) < .50 and -8 < a < 32
    rows = []
    # Bolted flanges between the courses, lap straps inside a course.
    for u, w, h, m, both in ((-2.93, .13, .075, OXIDE, 1), (-1.05, .15, .060, OXIDE, 1), (1.30, .15, .060, OXIDE, 1), (2.93, .13, .075, OXIDE, 1), (-2.02, .10, .014, BRICK, 0), (2.10, .10, .014, BRICK, 0)):
        out.append(hoop(u-w/2, u+w/2, SKIN-.02, SKIN+h, m))
        for i in range(-2, 27):
            for s in (-1, 1):
                a = 7.2*i+(3.6 if s > 0 else 0)
                rows.append((arc(a, SKIN+h, u+s*w*.27), arc(a, 1)-Vector((0, 0, C))))
    for deg in (38, 74, 106, 142):
        for a, b, m in ((-2.86, -1.13, BRICK), (-.97, 1.22, CREAM), (1.38, 2.86, BRICK)):
            out.append(stringer(deg, a, b, SKIN-.02, SKIN+.013, .11, m))
            k = int((b-a)/.17)
            rows += [(arc(deg+s*.85, SKIN+.013, a+(b-a)*(i+.5)/k), arc(deg, 1)-Vector((0, 0, C))) for i in range(k) for s in (-1, 1)]
    out.append(rivets([(p, n) for p, n in rows if not (skip_door(p.x, math.degrees(math.atan2(p.z-C, p.y)) % 360) or skip_port(p.x, (math.degrees(math.atan2(p.z-C, p.y))+90) % 360-90) or abs(p.x-WINDOW[0]) < .45 and 0 < math.degrees(math.atan2(p.z-C, p.y)) < 54)], .014, .010))
    # Windows. The back one is the good one: a deep brass bezel with a storm cover folded up.
    u, z, r = WINDOW
    y = math.sqrt(SKIN**2-(z-C)**2)
    n = Vector((0, y, z-C)).normalized()
    out += port((u, y, z), n, r, False)
    glass.append(pane((u, y-.06, z-.02), n, r+.01))
    lid = [lathe("Cover", [(0, 0), (0, r+.05), (.025, r+.05), (.05, r+.02), (.075, .10), (.08, 0)], CREAM, 28, turn=RX)]
    lid += [box(.05, .05, .16, IRON, .008, (e, .0, -r-.05)) for e in (-.16, .16)]
    out += [to(q, arc(41, SKIN+.14, u), arc(41, 1)-Vector((0, 0, C))) for q in lid]
    out += [tube([arc(24.0, SKIN-.01, u+e), arc(25.5, SKIN+.11, u+e), arc(29, SKIN+.14, u+e)], .014, GREY, 6) for e in (-.16, .16)]
    for u, z, r in LAMPLIGHT:
        y = -math.sqrt(SKIN**2-(z-C)**2)
        n = Vector((0, y, z-C)).normalized()
        out += port((u, y, z), n, r, False)
        # Iced over: outside a pane that site_model.gd lights at night, inside white frost.
        glass.append(to(lathe("Pane", [(0, r+.01), (.006, r+.01), (.009, r*.6), (.010, 0)], LIT, 20, turn=RX), (u, y+.045, z-.01), n))
        out.append(to(lathe("Pane in", [(0, r+.01), (.004, r+.01), (.012, r*.7), (.004, r*.35), (.004, 0)], SNOW, 20, turn=RX), (u, y+.050, z-.01), -n))
        # Eyebrow against drips.
        k = lambda a, b, q: (u+(r+q)*math.cos(math.pi*a), y+.10-.24*b, z+(r+q-.02)*math.sin(math.pi*a)+.02)
        out += [sheet(lambda a, b: k(.12+.76*a, b, .100), 12, 1, OXIDE, name="Shell hood"), sheet(lambda a, b: k(.88-.76*a, b, .088), 12, 1, OXIDE, name="Shell hood")]
    return out, glass


def legs():
    """Stilts with screw feet; the braces run from the foot of one to the shoulder of the next."""
    out = []
    X = (-2.35, -.55, 1.35, 2.45)
    for s in (-1, 1):
        for u in X:
            if s < 0 and u == -.55:
                u = -.75
            top, foot = arc(-8 if s > 0 else 188, SKIN-.03, u), Vector((u, s*2.42, -FLOOR))
            out.append(tube([top, foot+Vector((0, s*-.0, -.6))], .062, GREY, 10))
            out.append(tube([top.lerp(foot, .30), top.lerp(foot, .62)], .078, OXIDE, 10))
            out.append(box(.24, .10, .26, OXIDE, .012, tuple(top+Vector((0, s*.025, .02)))))
            out += [bolt(top+Vector((e, s*.075, q)), (0, s, 0), .018, .016, GREY) for e in (-.085, .085) for q in (-.07, .11)]
            out.append(move(lathe("Pad", [(-.04, .22), (.02, .22), (.05, .17), (.07, .09), (.10, .075), (.10, .0)], IRON, 12), *foot))
            out.append(tube([Vector((u, s*2.36, -.62)), Vector((u, s*1.2, -.44))], .028, IRON, 7))
        for a, b in ((X[2], X[3]), (X[0], -.75 if s < 0 else X[1])):
            out.append(tube([(a, s*2.36, -.80), (b, s*2.12, -.16)], .020, IRON, 6))
            out.append(tube([(b, s*2.36, -.80), (a, s*2.12, -.16)], .020, IRON, 6))
            out.append(box(.09, .03, .09, GREY, .01, ((a+b)/2, s*2.255, -.48)))
    return out


def porch():
    """Frame of the airlock-less door: thick jambs with a drip roof, sill on brackets."""
    out = []
    a, b = DOOR_U-DOOR_W/2, DOOR_U+DOOR_W/2
    y0, y1 = PORCH+.02, -1.78
    ym, d = (y0+y1)/2, y1-y0
    for x, s in ((a, -1), (b, 1)):
        out.append(box(.13, d, DOOR_H+.24, CREAM, .02, (x+s*.065, ym, (DOOR_H+.24)/2-.12)))
        out.append(box(.055, .035, DOOR_H-.06, RUBBER, .008, (x+s*.04, y0-.012, DOOR_H/2)))
        out += [bolt((x+s*.105, y0, .15+.27*i), (0, -1, 0), .013, .010, GREY) for i in range(6)]
        out.append(plate([(x+s*.128, y0+.05, .05), (x+s*.128, y0+.05, -.12), (x+s*.128, y1-.2, -.42)][::s], .02, IRON))
    out.append(box(DOOR_W+.252, d-.006, .17, CREAM, .02, (DOOR_U, ym, DOOR_H+.085)))
    out.append(box(DOOR_W+.05, .035, .055, RUBBER, .008, (DOOR_U, y0-.012, DOOR_H+.035)))
    # Shallow vault over the door.
    w, top = DOOR_W/2+.24, DOOR_H+.17
    prof = [(DOOR_U-w+2*w*i/10, top-.02+.14*math.sin(math.pi*i/10)**.8) for i in range(11)]
    out.append(b43.extrude([(x, z) for x, z in prof[::-1]]+[(DOOR_U-w, top-.055), (DOOR_U+w, top-.055)], 0, .92, OXIDE))
    out[-1].data.transform(Matrix.Translation((0, y0-.17+.92, 0)) @ RX.to_4x4())
    out.append(icicles((DOOR_U-.75, y0-.16, top-.05), (DOOR_U+.78, y0-.16, top-.05), 14, 8, .15))
    # Sill.
    out.append(box(DOOR_W+.24, -PORCH-1.80, .085, IRON, .008, (DOOR_U, (PORCH-1.80)/2, -.0435)))
    out += [box(.05, -PORCH-1.90, .008, GREY, .003, (DOOR_U-.5+.2*i, (PORCH-1.82)/2, .0015)) for i in range(6)]
    # Lamp over the door on a swan neck: dead, but the socket is still wired.
    q = Vector((DOOR_U+.02, y0-.02, top+.10))
    out.append(tube([q+Vector((0, .25, .05)), q+Vector((0, .05, .30)), q+Vector((0, -.16, .33)), q+Vector((0, -.24, .22))], .018, GREY, 8, smooth=2))
    out.append(shade("Shade", [(-.03, .115), (-.02, .118), (.05, .05), (.09, .03), (.09, 0)], CREAM, 18, at=q+Vector((0, -.24, .14))))
    out.append(shade("Shade in", [(-.03, .113), (.05, .045), (.05, .0)], GREY, 18, True, at=q+Vector((0, -.24, .137))))
    out.append(move(lathe("Dead bulb", [(-.055, 0), (-.045, .022), (-.02, .030), (.02, .018), (.05, .018)], BRASS, 10), *(q+Vector((0, -.24, .15)))))
    out.append(tube([q+Vector((0, .24, .06)), q+Vector((.30, .34, .05)), q+Vector((.72, .36, -.10)), q+Vector((.90, .50, -.42)), (1.46, -2.13, 1.02)], .011, RUBBER, 6, smooth=2))
    return out


def door():
    """Closed frame: hinge axis at x = 0, leaf towards +X, outside is -Y."""
    w, h = DOOR_W+.13, DOOR_H+.10
    M = Matrix.Translation((w/2+.02, 0, h/2-.02))
    o = [raised(w, h, .16, .055, BRICK, .014, -.02), raised(w-.24, h-.26, .11, .072, CREAM, .008, .0)]
    back = [raised(w-.02, h-.02, .15, .03, GREY, .008, -.005), raised(w-.30, h-.34, .10, .045, L_CREAM, .008, 0)]
    place(back, m=Matrix.Rotation(math.pi, 4, "Z"))
    o += back
    o += [box(w-.34, .022, .06, BRICK, .006, (0, -.080, z)) for z in (-.38, .38)]
    o += [bolt((sx*(w/2-.055), -.055, z), (0, -1, 0), .013, .011, GREY) for sx in (-1, 1) for z in (-.70, -.42, -.14, .14, .42, .70)]
    o += [bolt((x, -.055, sz*(h/2-.06)), (0, -1, 0), .013, .011, GREY) for sz in (-1, 1) for x in (-.36, 0, .36)]
    o += wheel_((.10, -.135, .0), .15, (0, -1, 0), IRON)
    o.append(lathe("Boss plate", [(.06, 0), (.06, .085), (.078, .085), (.086, .070), (.086, .024), (.13, .022)], BRASS, 20, turn=RX, at=(.10, 0, 0)))
    # Dogs driven by the wheel, inside.
    o += [to(q, (.10, .075, 0), (0, 1, 0)) for q in [lathe("Knob", [(-.03, .05), (.0, .05), (.012, .04), (.03, .022), (.05, .022), (.05, 0)], BRASS, 16, turn=RX), box(.24, .022, .035, IRON, .008, (0, -.045, 0))]]
    for z in (-.55, .0, .55):
        o.append(tube([(.10+.05*(z != 0), .056, z*.12), (w/2-.12, .056, z)], .012, GREY, 6))
        o.append(box(.16, .035, .05, IRON, .008, (w/2-.07, .050, z)))
    place(o, m=M)
    for z in (.32, h-.36):
        o.append(tube([(0, -.02, z-.10), (0, -.02, z+.10)], .026, IRON, 10))
        o.append(box(.24, .020, .10, IRON, .006, (.13, -.066, z)))
        o += [bolt((.13+e, -.076, z), (0, -1, 0), .012, .010, GREY) for e in (-.02, .07)]
    # It has been hanging in the wind: sagged a little on its hinges.
    place(o, m=Matrix.Rotation(math.radians(1.3), 4, "Y"))
    return o


def ramp():
    """Two channels, grating of slats, a handrail on one side; the other one is bent."""
    out = []
    L_ = math.hypot(RAMP_RUN, FLOOR)
    tilt = math.atan2(FLOOR, RAMP_RUN)
    k = int(L_/.135)
    for i in range(k):
        y = -(i+.5)*L_/k
        out.append(box(RAMP_W-.10, .098, .030, WOOD if i not in (5, 11) else GREY, .004, (random.Random(i).uniform(-.012, .012), y, -.015-.002*(i % 3))))
    for s in (-1, 1):
        x = s*(RAMP_W/2-.02)
        out.append(box(.045, L_+.5, .13, OXIDE, .008, (x, -L_/2-.25, -.050)))
        out += [bolt((x+s*.0225, -.18-.42*i, -.05), (s, 0, 0), .013, .010, GREY) for i in range(6)]
    out += [box(RAMP_W-.08, .06, .05, IRON, .006, (0, -y, -.062)) for y in (.30, 1.05, 1.80)]
    m = Matrix.Rotation(tilt, 4, "X")
    place(out, m=m)
    q = lambda y, x, up: m @ Vector((x, -y, 0))+Vector((0, 0, up))
    x = RAMP_W/2+.02
    P = [(.22, .84), (1.15, .86), (2.05, .82)]
    for y, h in P:
        out.append(tube([q(y, x, -.14), q(y, x, h)], .019, GREY, 8))
        out.append(box(.05, .09, .11, IRON, .006, tuple(q(y, x, -.05))))
    out.append(tube([q(.22, x, .84)+Vector((0, .20, .0)), q(.22, x, .84), q(1.15, x, .86), q(2.05, x, .82), q(2.22, x, .74), q(2.22, x, .52), q(2.05, x, .44)], .021, BRICK, 8, smooth=1))
    out.append(tube([q(.22, x, .44), q(1.15, x, .45), q(2.05, x, .44)], .014, GREY, 7))
    out.append(tube([q(1.9, -x, -.14), q(1.9, -x, .28), q(1.94, -x-.06, .46), q(1.99, -x-.26, .58)], .019, GREY, 8, smooth=2))
    out.append(tube([q(1.3, -x-.33, -.02)+Vector((0, 0, .10)), q(1.99, -x-.26, .58), q(2.25, -x-.24, .66)], .020, BRICK, 8, smooth=2))
    # Prop under the top end.
    out += [beam(tuple(q(.95, s*.5, -.09)), (s*.5, -.95*math.cos(tilt)-.02, -FLOOR-.5), .06, .06, IRON) for s in (-1, 1)]
    return place(out, (DOOR_U, PORCH, 0))


# ------------------------------------------------------------------ hut: inside
def lining():
    """Ribs, stringers, dado rail, end walls, floor plates, conduits: the back of the riveted skin."""
    out, rows = [], []
    for u in (-2.66, -1.95, -.62, 1.40, 2.66):
        out.append(hoop(u-.035, u+.035, R+.02, R-.075, L_CREAM))
        out.append(hoop(u-.062, u+.062, R-.070, R-.084, GREY))
        rows += [(arc(-20+10*i, R-.084, u+s*.045), Vector((0, 0, C))-arc(-20+10*i, 1)) for i in range(23) for s in (-1, 1)]
    for deg in (52, 90, 128):
        out.append(stringer(deg, -2.70, 2.70, R+.02, R-.045, .05, L_CREAM))
    for deg, spans in ((0, ((-2.70, 2.70),)), (180, ((-2.70, DOOR_U-DOOR_W/2-.13), (DOOR_U+DOOR_W/2+.13, 2.70)))):
        for a, b in spans:
            out.append(stringer(deg, a, b, R+.02, R-.028, .055, WOOD))
    # Screwed panels between the ribs.
    for a, b in ((-2.58, -2.03), (-1.87, -.70), (-.54, 1.32), (1.48, 2.58)):
        for deg, span in ((71, 24), (109, 24), (28, 34), (152, 34)):
            if a == -.54 and deg == 28 or a == -1.87 and deg == 152:
                continue
            if a == -.54 and deg == 152:
                deg, span = 143, 17
            v = [arc(deg-span/2+span*j/5, r, u) for r in (R-.012,) for u in (a+.05, b-.05) for j in range(6)]
            o = bc.mesh("Shell panel", v, [(j, 6+j, 7+j, j+1) for j in range(5)], L_CREAM)
            bm = bmesh.new()
            bm.from_mesh(o.data)
            e = bmesh.ops.extrude_edge_only(bm, edges=[q for q in bm.edges if q.is_boundary])
            for q in e["geom"]:
                if isinstance(q, bmesh.types.BMVert):
                    d = Vector((0, q.co.y, q.co.z-C)).normalized()
                    q.co += d*.02
            bm.to_mesh(o.data)
            bm.free()
            if o.data.polygons[2].normal.dot(Vector((0, 0, C))-arc(deg, 1)) < 0:
                o.data.flip_normals()
            out.append(o)
            rows += [(arc(deg+e*(span/2-1.2), R-.012, a+.10+(b-a-.2)*i/3), Vector((0, 0, C))-arc(deg, 1)) for e in (-1, 1) for i in range(4)]
    # End walls: the inside of the dished heads is covered with flat boards.
    I = loop(False)
    for s in (-1, 1):
        big = [(y*1.012, C+(z-C)*1.012) for y, z in I]
        P = [Vector((s*HALF, y, z)) for y, z in big]
        out.append(plate(P if s < 0 else P[::-1], .10, L_CREAM))
        out.append(box(.03, 3.62, C-.02, L_BRICK, .004, (s*(HALF-.010), 0, C/2)))
        out.append(box(.05, 3.90, .05, WOOD, .008, (s*(HALF-.012), 0, C)))
        out += [box(.024, .05, 1.75-abs(y)*.35, GREY, .004, (s*(HALF-.006), y, C+.03+(1.75-abs(y)*.35)/2)) for y in (-1.15, 0, 1.15) if not (s < 0 and y == 0)]
        rows += [((s*(HALF-.018), y+e, C+.15+.22*i), (-s, 0, 0)) for y in (-1.15, 0, 1.15) if not (s < 0 and y == 0) for e in (0,) for i in range(6)]
    # Floor: worn plates with a kick strip.
    out.append(box(5.5, 3.62, .03, SOOT, .004, (0, 0, -.020)))
    for i, (a, b) in enumerate(((-2.72, -1.625), (-1.61, -.245), (-.23, 1.025), (1.04, 2.72))):
        out.append(sheet(lambda u, v: (a+(b-a)*u, -1.80+3.60*v, 0), 8, 18, L_FLOOR))
        rows += [((x, y, 0), (0, 0, 1)) for x in (a+.05, b-.05) for y in (-1.6, -1.05, -.5, .05, .6, 1.15, 1.7)]
    out += [box(a, .03, .09, L_BRICK, .006, (u, s*1.80, .045)) for s, a, u in ((1, 5.40, 0), (-1, 2.35, -1.52), (-1, 1.50, 1.92))]
    out.append(rivets(rows, .0095, .006, BRASS))
    # Two conduits and a pipe along the vault, held by saddles, ending in boxes.
    n = Vector((0, 0, C))-arc(122, 1)
    out += clipped([arc(120, R-.10, u) for u in (-2.62, -1.0, .8, 2.60)], .014, GREY, .55, n, 7, 0)
    out += clipped([arc(62, R-.105, u) for u in (-2.68, 0, 2.68)], .028, BRICK, .9, Vector((0, 0, C))-arc(62, 1), 8, 0)
    out.append(to(raised(.16, .12, .015, .07, GREY, .006), arc(120, R-.09, -1.30), n))
    # Mat by the door: woven, faded.
    out += [box(.95, .64, .010, CANVAS, .004, (DOOR_U, -1.12, .006), Matrix.Rotation(.10, 3, "Z"))]
    out += [box(.95, .05, .004, L_BRICK, .001, (0, y, 0)) for y in (-.2, 0, .2)]
    place(out[-3:], m=Matrix.Translation((DOOR_U, -1.12, .0125)) @ Matrix.Rotation(.10, 4, "Z"))
    # Inner frames of the two windows.
    u, z, r = WINDOW
    y = math.sqrt(R**2-(z-C)**2)
    d = Vector((0, y, z-C)).normalized()
    out += port((u, y-.012, z), -d, r, True)
    out.append(tube([(u+(r+.0)*math.cos(math.tau*i/24), y+.055, z+(r)*math.sin(math.tau*i/24)) for i in range(24)], .012, RUBBER, 5, True))
    out += [tube([Vector((u, y+.03, z-.01))+Vector((q[0]*r, 0, q[1]*r)) for q in ((-e, -f), (e, f))], .011, BRASS, 6) for e, f in ((0, .99), (.99, 0))]
    for u, z, r in LAMPLIGHT:
        y = -math.sqrt(R**2-(z-C)**2)
        out += port((u, y+.012, z), (0, -y, C-z), r, True)
    return out


def bunks():
    out = []
    a, b, f, k = -2.60, -.70, 1.02, 1.70
    for x in (a, b):
        out.append(tube([(x, f, 0), (x, f, 1.86), (x, f+.05, 1.92), (x, k-.10, 1.92)], .022, IRON, 8))
        out.append(tube([(x, k, 0), (x, k, 1.70)], .022, IRON, 8))
        out += [move(lathe("Foot", [(0, .04), (.012, .04), (.02, .025)], RUBBER, 10), x, y, 0) for y in (f, k)]
    rng = random.Random(3)
    for z, m in ((.36, WOOL), (1.18, L_BRICK)):
        for y in (f, k):
            out.append(box(b-a, .035, .075, BRICK, .008, ((a+b)/2, y, z)))
        out += [box(.035, k-f, .06, BRICK, .008, (x, (f+k)/2, z)) for x in (a, b)]
        out += [box(.05, k-f-.03, .014, GREY, .003, (a+.16+.27*i, (f+k)/2, z+.015)) for i in range(7)]
        # Thick mattress with a rolled edge.
        out.append(b42.slab(b-a-.07, k-f-.05, .06, [(0, 0), (0, .085), (.012, .105), (.04, .115)], CANVAS))
        out[-1].data.transform(Matrix.Translation(((a+b)/2, (f+k)/2, z+.022)) @ Matrix.Rotation(-math.pi/2, 4, "X"))
        out.append(tube([(a+.05, f+.020, z+.115), (b-.05, f+.020, z+.115)], .012, LEATHER, 6))
        def pillow(u, v, z=z):
            p, q = 2*u-1, 2*v-1
            e = max(0, (1-p**4)*(1-q**4))**.5
            return (a+.27+.19*p*(1-.08*q*q), (f+k)/2+.26*q*(1-.10*p*p), z+.142+.085*e+.012*lump(p, q, z, 2, 3))
        out.append(sheet(pillow, 10, 10, PAPER))
    # Upper bunk: made, as one leaves it for years. Lower bunk: thrown back, somebody got up in a hurry.
    def made(u, v):
        x = a+.62+(b-a-.66)*u
        s = -.18+1.12*v
        y, z = (f+(k-f-.02)*s, 1.18+.150) if s > .03 else (f-.028, 1.33+(s-.03)*1.4)
        return (x, y+.004*lump(x, s, 0, 6, 2), z+.007*lump(x, s, 0, 4, 1))
    out.append(sheet(made, 16, 12, L_BRICK))
    out.append(sheet(lambda u, v: Vector(made(.02+.10*u, v))+(Vector((0, -.006, .004)) if v < .2 else Vector((0, 0, .008))), 3, 12, L_CREAM))
    def thrown(u, v):
        x = a+.95+(b-a-1.0)*u
        s = v
        w = lump(x*2, s*2, 0, 1.6, 9)
        y, z = f+.02+.62*s, .36+.165+.09*abs(w)+.05*math.sin(9*u+4*s)**2
        if v < .42:
            t = (.42-v)/.42
            y, z = f+.02-.055-.05*math.sin(5*u+1)*t, .525+.02*w-.50*t*(.8+.2*math.sin(7*u))+.02
            y -= .07*t
        return (x-.10*(1-v)*math.sin(3*u), y, max(.012+.01*abs(w), z))
    out.append(sheet(thrown, 26, 18, WOOL))
    # Ladder at the foot end, a trunk and boots under the bed.
    for e in (0, .26):
        out.append(tube([(b-.36+e, f-.055, .02), (b-.36+e, f-.04, 1.42), (b-.36+e, f+.0, 1.50)], .014, GREY, 7))
    out += [tube([(b-.36, f-.052, z), (b-.10, f-.052, z)], .012, GREY, 6) for z in (.28, .56, .84, 1.10)]
    out.append(box(.70, .42, .24, LEATHER, .02, (a+.50, f+.28, .135)))
    out += [box(.05, .43, .25, WOOD, .006, (a+.50+e, f+.28, .137)) for e in (-.24, .24)]
    out += [box(.05, .02, .06, BRASS, .004, (a+.50+e, f+.066, .19)) for e in (-.12, .12)]
    return out


def boots(at, turn, material=LEATHER):
    """Long ones: whoever wore them had feet, legs and height."""
    o = []
    for s in (-1, 1):
        k = [tube([(0, 0, .02), (0, .005, .14), (0, .0, .30), (0, .0, .40)], .056, material, 10, smooth=1), lathe("Cuff", [(.385, .050), (.385, .066), (.43, .068), (.435, .058), (.36, .045), (.36, 0)], CANVAS, 12)]
        k.append(sheet(lambda u, v: (.058*math.sin(math.pi*v)*math.cos(math.tau*u)*(1.05-.1*v), .10-.17*math.cos(math.pi*v)*-1-.07, max(.022, .055+.055*math.sin(math.pi*v)*math.sin(math.tau*u)*(1.2-.5*v))), 10, 8, material, True))
        bc.weld(k[-1])
        k.append(box(.105, .31, .022, RUBBER, .008, (0, .075, .011)))
        o += place(k, (s*.075, .03*s, 0), 8*s)
    return place(o, at, turn)


def table():
    out = []
    x, y, z, w, d = -1.55, -1.38, .74, 1.02, .66
    out.append(box(w, d, .035, WOOD, .012, (x, y, z-.0175)))
    out.append(box(w+.012, d+.012, .014, GREY, .004, (x, y, z-.030)))
    for s in (-1, 1):
        out.append(tube([(x+s*.42, y+.26, 0), (x+s*.42, y+.24, z-.035)], .019, GREY, 8))
        out.append(tube([(x+s*.42, y-.28, .0), (x+s*.42, y-.28, z-.035)], .019, GREY, 8))
        out.append(tube([(x+s*.42, y+.255, .20), (x+s*.42, y-.28, .20)], .012, GREY, 6))
    # Board: a game nobody finished. Pieces of turned brass and wood, one taken, one tipped over.
    M = Matrix.Translation((x+.08, y+.05, z)) @ Matrix.Rotation(.16, 4, "Z")
    o = [box(.40, .40, .016, LEATHER, .004, (0, 0, .008))]
    o += [chip(.0565, .0565, .004, PAPER if (i+j) % 2 else L_BRICK, (-.145+.058*i, -.145+.058*j, .0175)) for i in range(6) for j in range(6)]
    pawn = lambda i, j, m, h=.045: move(lathe("Pawn", [(0, .017), (.006, .017), (.012, .010), (h*.6, .007), (h*.68, .012), (h*.9, .010), (h, 0)], m, 6), -.145+.058*i, -.145+.058*j, .0192)
    o += [pawn(*p) for p in ((0, 0, BRASS, .07), (1, 0, BRASS), (3, 1, BRASS), (2, 2, BRASS), (5, 1, BRASS), (0, 5, SOOT, .07), (2, 4, SOOT), (3, 3, SOOT), (4, 4, SOOT), (5, 5, SOOT), (1, 3, SOOT))]
    q = lathe("Pawn", [(0, .017), (.006, .017), (.012, .010), (.027, .007), (.031, .012), (.041, .010), (.045, 0)], SOOT, 8, turn=RX)
    o += [q]
    place([q], (.03, .03, .031), 40)
    for i in range(3):
        o.append(move(lathe("Pawn", [(0, .017), (.006, .017), (.012, .010), (.027, .007), (.031, .012), (.041, .010), (.045, 0)], (BRASS, SOOT, SOOT)[i], 6), .235+.012*(i % 2), -.10+.05*i, .0))
    out += place(o, m=M)
    # Mug with a frozen rest, plate, a pencil.
    for (mx, my, turn, c) in ((x-.34, y+.17, 200, CREAM), (x+.40, y-.16, 20, L_BRICK)):
        o = [lathe("Mug", [(0, 0), (0, .036), (.004, .040), (.085, .042), (.088, .040), (.085, .037), (.060, .036), (.058, 0)], c, 14), tube([(.040, 0, .070), (.068, 0, .066), (.070, 0, .032), (.040, 0, .022)], .0055, c, 6, smooth=2)]
        out += place(o, (mx, my, z), turn)
    out.append(move(lathe("Plate", [(0, .05), (.004, .055), (.014, .085), (.016, .085), (.008, .055), (.006, 0)], GREY, 18), x-.33, y-.14, z))
    out.append(tube([(x-.12, y-.24, z+.005), (x+.06, y-.21, z+.005)], .0042, WOOD, 6))
    # Stools: one tucked in, one where its owner stood up.
    for sx, sy in ((x-.70, y+.08), (x+.45, y+.56)):
        out.append(move(lathe("Seat", [(.40, 0), (.40, .150), (.415, .165), (.435, .165), (.45, .150), (.455, .06), (.455, 0)], LEATHER, 18), sx, sy, 0))
        out += [tube([(sx+.10*c, sy+.10*s, .40), (sx+.16*c, sy+.16*s, 0)], .013, GREY, 6) for c, s in [(math.cos(q), math.sin(q)) for q in (.5, 2.07, 3.64, 5.21)]]
        out.append(tube([(sx+.138*math.cos(math.tau*i/12), sy+.138*math.sin(math.tau*i/12), .16) for i in range(12)], .008, GREY, 5, True))
    return out


def ceiling_lamp():
    """The one that still burns: over the table, on a chain and a lead from the junction box."""
    x, y = -1.30, -.78
    top, z = C+math.sqrt(R*R-y*y)-.02, 1.92
    out = [move(lathe("Rose", [(-.05, 0), (-.05, .05), (-.02, .065), (.02, .065)], BRASS, 14), x, y, top)]
    out.append(tube([(x, y, top-.05), (x, y, z+.13)], .006, IRON, 5))
    out.append(tube([arc(120, R-.13, -1.30), (x+.03, y+.02, top-.14), (x+.04, y, z+.30), (x+.01, y, z+.14)], .008, RUBBER, 6, smooth=2))
    out.append(shade("Shade", [(-.02, .205), (-.012, .210), (.03, .165), (.075, .085), (.10, .045), (.145, .040), (.15, 0)], BRICK, 24, at=(x, y, z)))
    out.append(shade("Shade in", [(-.02, .203), (.028, .155), (.07, .07), (.07, 0)], L_CREAM, 24, True, at=(x, y, z-.002)))
    b = move(b43._lathe("Bulb", [(-.055, 0), (-.050, .020), (-.030, .036), (-.005, .036), (.03, .020), (.065, .018)], BULB, 12), x, y, z)
    out += [tube([(x+.05*math.cos(a), y+.05*math.sin(a), z+.04), (x+.055*math.cos(a), y+.055*math.sin(a), z-.04), (x, y, z-.075)], .0035, GREY, 5) for a in (0, 1.57, 3.14, 4.71)]
    return out, b


def console():
    """Dead: every needle on its peg. Runs along the right end wall, looks to -X."""
    y0, y1 = -.88, .68
    P = [(2.70, 0), (2.26, 0), (2.26, .60), (2.06, .665), (2.06, .70), (2.24, .735), (2.42, 1.22), (2.50, 1.27), (2.70, 1.27)]
    o = b43.extrude([(x, z) for x, z in P[::-1]], y0, y1, CREAM)
    o.data.transform(Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, 1, 0, 0), (0, 0, 0, 1))))
    bc.weld(o)
    out = [o]
    n = Vector((-(1.22-.735), 0, .18)).normalized()
    up = Vector((.18, 0, .485)).normalized()
    f = lambda y, t: Vector((2.24, y, .735))+up*t
    for y in (y0-.012, y1+.012):
        q = b43.extrude([(x-.014*(i in (1, 2, 3, 4, 5)), z+.014*(i > 5)) for i, (x, z) in enumerate(P)][::-1], y-.014, y+.014, BRICK)
        q.data.transform(Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, 1, 0, 0), (0, 0, 0, 1))))
        bc.weld(q)
        out.append(q)
    out.append(to(raised(1.46, .47, .02, .006, GREY, .002), f(-.10, .258), n))
    k = n*.006
    # Round screen under a hood in the middle, gauges to both sides.
    s = [lathe("Bezel", [(-.01, .150), (.045, .150), (.055, .140), (.055, .128), (.018, .122)], IRON, 30, turn=RX), lathe("Tube", [(.016, .124), (.026, .08), (.030, 0)], CELL, 26, turn=RX)]
    out += [to(q, f(-.10, .27)+k, n) for q in s]
    for y, t, r in ((-.42, .36, .075), (-.62, .36, .075), (-.42, .18, .055), (-.57, .18, .055), (-.71, .18, .055), (.22, .36, .075), (.42, .36, .055)):
        out += dial(r, f(y, t)+k, n, -125 if (y, t) != (.22, .36) else -118)
    for i in range(6):
        p = f(.17+.065*i, .15)+k
        out.append(to(raised(.034, .07, .005, .006, SOOT, .002, 0), p, n))
        out.append(tube([p+n*.004, p+n*.03+up*(.014 if i in (1, 4) else -.014)], .0055, BRASS, 6))
    for i in range(5):
        out.append(to(lathe("Lamp", [(0, .013), (.008, .013), (.015, .008), (.016, 0)], (L_BRICK, OCHRE, L_BRICK, TEAL, L_BRICK)[i], 10, turn=RX), f(.19+.075*i, .245)+k, n))
    # An open bay lower right: the lid hangs on one screw, wires were pulled.
    out.append(to(raised(.44, .40, .015, .004, SOOT, .001), (2.26, .38, .32), (-1, 0, 0)))
    out += place(pad(.46, .42, .015, .009, CREAM, .004), m=Matrix.Translation((2.238, .30, .215)) @ Matrix.Rotation(math.radians(-90), 4, "Z") @ Matrix.Rotation(math.radians(6), 4, "X") @ Matrix.Rotation(math.radians(24), 4, "Y"))
    for i, c in enumerate((BRASS, L_BRICK, RUBBER, OCHRE)):
        out.append(tube([(2.27, .46+.03*i, .47-.03*i), (2.20, .47+.03*i, .42), (2.16-.02*i, .50+.02*i, .20+.03*i), (2.13-.03*i, .52+.02*i, .06+.03*i)], .006, c, 5, smooth=2))
    out.append(to(raised(.62, .44, .02, .012, CREAM, .004), (2.26, -.46, .31), (-1, 0, 0)))
    out += [bolt((2.247, -.46+a*.27, .31+b*.18), (-1, 0, 0), .009, .007, BRASS) for a in (-1, 1) for b in (-1, 1)]
    out += [box(.012, .34, .012, SOOT, .002, (2.244, -.46, .22+.045*i)) for i in range(5)]
    # Things left on the ledge.
    out.append(box(.12, .19, .004, PAPER, .001, (2.125, -.60, .695), Matrix.Rotation(-.18, 3, "Y")))
    # Headset on its hook, cable tree up the wall to the conduit.
    for y in (-.6, -.52, .4):
        out.append(tube([(2.62, y, 1.25), (2.655, y, 1.6), (2.655, y*.8, 2.1), (2.60, y*.7-.35, 2.42)], .013, RUBBER, 6, smooth=2))
    out += [box(.05, .20, .03, GREY, .005, (2.68, -.54, z)) for z in (1.5, 1.95)]
    # Chair pushed back and turned to the door.
    o = [lathe("Foot", [(0, .20), (.018, .20), (.035, .06), (.05, .035), (.40, .030), (.40, 0)], IRON, 20), box(.40, .40, .06, LEATHER, .03, (0, 0, .445)), box(.42, .42, .018, GREY, .006, (0, 0, .408))]
    o += place(pad(.38, .34, .06, .030, LEATHER, .014), m=Matrix.Translation((0, .195, .79)) @ Matrix.Rotation(-.14, 4, "X"))
    o += [tube([(s*.10, .15, .41), (s*.10, .235, .44), (s*.10, .245, .60), (s*.10, .235, .88)], .012, GREY, 6, smooth=1) for s in (-1, 1)]
    out += place(o, (1.52, -.12, 0), 118)
    return out


def stove():
    x, y = 1.50, 1.28
    out = [box(.72, .74, .016, GREY, .004, (x, y+.02, .009)), move(lathe("Stove", [(.13, 0), (.13, .20), (.15, .225), (.20, .225), (.21, .215), (.66, .205), (.67, .235), (.70, .235), (.71, .225), (.715, 0)], SOOT, 26), x, y)]
    out += [tube([(x+.17*c, y+.17*s, .15), (x+.21*c, y+.21*s, .016)], .017, IRON, 7) for c, s in [(math.cos(a), math.sin(a)) for a in (.8, 2.35, 3.9, 5.5)]]
    out += [move(lathe("Band", [(z-.012, .208), (z-.012, .222), (z+.012, .222), (z+.012, .208)], IRON, 26), x, y) for z in (.30, .56)]
    d = Vector((-.45, -.89, 0)).normalized()
    p = Vector((x, y, .43))+d*.205
    out += [to(q, p, d) for q in [raised(.21, .17, .03, .028, IRON, .006, -.03), box(.06, .018, .014, BRASS, .004, (.06, -.038, 0))]+[box(.02, .02, .04, IRON, .004, (-.105, -.018, z)) for z in (-.05, .05)]+[box(.13, .008, .009, SOOT, .002, (-.01, -.028, z)) for z in (-.035, -.01, .015, .04)]]
    top = C+math.sqrt(R*R-(y+.06)**2)
    P = [(x, y+.06, .70), (x, y+.06, 1.10), (x, y+.06, 1.75), (x, y+.06, top+.04)]
    out.append(tube(P, .062, IRON, 14))
    out += [move(lathe("Joint", [(z-.03, .060), (z-.03, .070), (z+.03, .070), (z+.03, .060)], SOOT, 14), x, y+.06) for z in (1.05, 1.62)]
    out.append(move(lathe("Collar", [(top-.16, .062), (top-.15, .15), (top-.13, .15), (top+.03, .10)], GREY, 18), x, y+.06))
    # Kettle, scuttle with fuel bricks.
    k = [lathe("Kettle", [(0, 0), (0, .085), (.02, .095), (.07, .080), (.10, .045), (.105, .045), (.115, .015), (.13, .012), (.135, 0)], BRASS, 18), tube([(.08, 0, .035), (.12, 0, .06), (.145, 0, .105)], .013, BRASS, 7, smooth=1), tube([(-.055, 0, .09), (-.07, 0, .16), (0, 0, .19), (.07, 0, .16), (.055, 0, .09)], .006, IRON, 6, smooth=2)]
    out += place(k, (x-.05, y-.07, .715), 210)
    b = [lathe("Scuttle", [(0, 0), (0, .12), (.22, .155), (.225, .150), (.02, .115), (.02, 0)], GREY, 16)]
    b += [box(.12, .06, .05, SOOT, .008, (.04*math.cos(i*2.1), .05*math.sin(i*2.1), .10+.045*i), Matrix.Rotation(i*1.1, 3, "Z")) for i in range(4)]
    out += place(b, (x+.52, y+.05, 0), 0)
    return out


def coat(at, turn):
    """Long, with a fur collar: hung up neatly for later. Hangs from a peg."""
    def body(u, v):
        a = math.tau*u
        w = .115+.085*min(1, v*5)**.6+.055*v
        d = .045+.035*min(1, v*4)+.03*v
        fold = 1+.09*math.sin(a*5+2*v)*v
        return (w*math.cos(a)*fold, d*math.sin(a)*fold, -.05-.98*v)
    o = [sheet(body, 26, 12, CANVAS, True)]
    o[0].data.flip_normals()
    o.append(bc.mesh("Hem", [body(i/26, .97) for i in range(26)], [tuple(range(26))], SOOT, False))
    for s in (-1, 1):
        o.append(tube([(s*.14, 0, -.10), (s*.235, -.01, -.22), (s*.265, -.02, -.45), (s*.25, -.045, -.66)], .055, CANVAS, 9, smooth=2))
        o.append(tube([(s*.252, -.040, -.62), (s*.249, -.046, -.69)], .064, LEATHER, 9))
        o.append(box(.11, .012, .12, LEATHER, .005, (s*.105, -.098, -.62)))
    o.append(tube([(-.10, .0, -.07), (-.07, -.06, -.06), (0, -.085, -.10), (.07, -.06, -.06), (.10, .0, -.07), (0, .05, -.045)], .040, PAPER, 8, True, 2))
    o += [box(.02, .012, .05, BRASS, .003, (.012, -.092-.018*i*.6, -.22-.17*i)) for i in range(4)]
    o += [tube([(0, .10, .02), (0, .0, .0), (0, -.04, .04)], .009, BRASS, 6), box(.30, .03, .07, WOOD, .008, (0, .10, .03)), tube([(-.12, .10, .02), (-.12, .03, .01), (-.12, .01, .05)], .009, BRASS, 6), tube([(.12, .10, .02), (.12, .03, .01), (.12, .01, .05)], .009, BRASS, 6)]
    return place(o, at, turn)


def shelves():
    """Right of the door: three boards on brackets with a rail, half empty."""
    out, rng = [], random.Random(12)
    a, b = 1.72, 2.60
    for z, d in ((.42, .28), (.93, .32)):
        w = math.sqrt(R*R-(z-C)**2)
        y = -w+d/2+.01
        out.append(box(b-a, d, .026, WOOD, .006, ((a+b)/2, y, z)))
        out.append(tube([(a+.01, y+d/2-.012, z+.055), (b-.01, y+d/2-.012, z+.055)], .006, BRASS, 5))
        for x in (a+.10, b-.10):
            out.append(tube([(x, -w+.02, z-.17), (x, y+d/2-.06, z-.014)], .010, IRON, 6))
            out.append(tube([(x, y+d/2-.012, z+.01), (x, y+d/2-.012, z+.055)], .005, BRASS, 5))
        x = a+.08
        while x < b-.08:
            r = rng.choice((.040, .048, .055))
            if rng.random() < (.72 if z > .6 else .9):
                h = rng.choice((.09, .11, .14)) if z < 1.3 else .10
                c = rng.choice((GREY, GREY, L_CREAM, L_BRICK, OCHRE))
                out += cone_tin((x+r*.2, y+rng.uniform(-.03, .03), z+.013), r, h, c, rng.choice((None, L_BRICK, PAPER, L_CREAM)) if c == GREY else None)
                if z == .42 and rng.random() < .55:
                    out += cone_tin((x+r*.25, y, z+.013+h), r*.92, .08, GREY, L_BRICK)
            x += 2*r+.018
    # One rolled away.
    q = cone_tin((0, 0, -.055), .048, .11, GREY, L_CREAM)
    out += place(q, m=Matrix.Translation((1.60, -.86, .051)) @ Matrix.Rotation(.7, 4, "Z") @ RX.to_4x4())
    # A crate under the lowest board.
    out.append(box(.52, .30, .26, WOOD, .01, (2.18, -1.60, .135)))
    out += [box(.54, .02, .05, WOOD, .004, (2.18, -1.445, z)) for z in (.05, .21)]
    return out


def hatch():
    """The round way into the small module. Shut, dogged and furred with frost."""
    y, z, r = HATCH
    o = [lathe("Frame", [(-.02, r+.10), (.03, r+.10), (.045, r+.08), (.045, r+.01), (.02, r)], GREY, 36, turn=RX), lathe("Lid", [(.0, r+.02), (.03, r-.01), (.055, r-.04), (.085, r*.55), (.095, 0)], L_BRICK, 36, turn=RX)]
    o += [tube([(math.cos(a)*r*.30, -.092, math.sin(a)*r*.30), (math.cos(a)*(r-.06), -.062, math.sin(a)*(r-.06))], .013, GREY, 6) for a in [math.tau*(i+.5)/6 for i in range(6)]]
    o += [box(.05, .05, .11, IRON, .008, ((r+.035)*math.cos(a), -.06, (r+.035)*math.sin(a)), Matrix.Rotation(-a, 3, "Y")) for a in [math.tau*(i+.5)/6 for i in range(6)]]
    o += [bolt(((r+.055)*math.cos(a), -.045, (r+.055)*math.sin(a)), (0, -1, 0), .012, .010, GREY) for a in [math.tau*i/18 for i in range(18)]]
    o += wheel_((0, -.155, 0), .15, (0, -1, 0), IRON, 5)
    o.append(lathe("Spindle", [(.08, .05), (.10, .05), (.11, .022), (.15, .020)], BRASS, 14, turn=RX))
    return [to(q, (-HALF+.004, y, z), (1, 0, 0)) for q in o]


def sill():
    """Shelf under the round window, and on it the thing that should not be here: a hand-carved little
    round yellow fellow in a glass dome on a teal barrel. It is decades older than the first Chubz."""
    u = WINDOW[0]
    out = [box(.86, .30, .035, WOOD, .010, (u, 1.83, .925))]
    out += [plate([(u+e+.012, 1.97, .90), (u+e+.012, 1.70, .90), (u+e+.012, 1.94, .74)], .024, BRASS) for e in (-.30, .30)]
    z = .9425
    fig = [lathe("Barrel", [(0, 0), (0, .036), (.004, .041), (.016, .052), (.050, .055), (.078, .050), (.083, .043), (.083, 0)], TEAL, 14), lathe("Belt", [(.034, .0545), (.034, .058), (.042, .058), (.042, .0550)], OCHRE, 14),
           b43._lathe("Neck", [(.083, .046), (.083, .050), (.093, .050), (.093, .044)], PAPER, 16), b43._lathe("Head", [(.088, 0)]+[(.127-.036*math.cos(math.pi*i/9), .036*math.sin(math.pi*i/9)) for i in range(1, 9)]+[(.163, 0)], OCHRE, 14)]
    fig += [tube([(s*.050, 0, .068), (s*.068, -.006, .050), (s*.066, -.014, .032)], .010, TEAL, 6) for s in (-1, 1)]+[move(lathe("Foot", [(-.002, 0), (-.002, .017), (.008, .017), (.012, 0)], WOOD, 8), s*.024, -.01, 0) for s in (-1, 1)]
    dome_ = b43._lathe("Dome", [(.090, .046), (.110, .050), (.140, .046), (.162, .030), (.170, 0)], GLASS, 16)
    # It stands at the pane and looks out, on a ring of wood that is free of dust.
    m = Matrix.Translation((u-.17, 1.79, z+.010)) @ Matrix.Rotation(math.radians(165), 4, "Z") @ Matrix.Scale(1.35, 4)
    place(fig+[dome_], m=m)
    out += fig+[move(lathe("Coaster", [(0, 0), (0, .085), (.008, .085), (.010, .08), (.010, 0)], WOOD, 20), u-.17, 1.79, z)]
    # Carving knife and shavings beside it.
    out.append(box(.10, .018, .014, LEATHER, .005, (u+.10, 1.76, z+.007), Matrix.Rotation(.3, 3, "Z")))
    out.append(plate([(u+.145, 1.767, z+.006), (u+.235, 1.800, z+.006), (u+.150, 1.785, z+.006)], .003, GREY))
    return out, dome_


def frost():
    """Ice fur with a ragged rim: round the window, on the sealed hatch, in the corners that face the wind."""
    out = []
    def fur(at, r0, r1, vault, n=56, m=7):
        """A finer skin just in front of the wall, sunk into it at its rim: the frost itself is vertex paint."""
        def p(u, v):
            q = r0+(r1-r0)*v**1.15
            x, z = at[1 if not vault else 0]+q*math.cos(math.tau*u), max(.10, min(1.96, at[2]+q*math.sin(math.tau*u)))
            h = .007 if v < .99 else -.004
            if vault:
                return (x, math.sqrt((R-h)**2-(z-C)**2), z)
            # The dado of an end wall stands 25 mm proud.
            return (-HALF+h+.026*STEP(.02, -.02, z-C+.02), x, z)
        o = sheet(p, n, m, L_CREAM, True)
        o.data.materials.append(bc.mat(L_BRICK))
        for q in o.data.polygons:
            q.material_index = int(q.center.z < C)
        want = Vector((0, -1, 0)) if vault else Vector((1, 0, 0))
        if sum(q.normal.dot(want)*q.area for q in o.data.polygons) < 0:
            o.data.flip_normals()
        return o
    out.append(fur((WINDOW[0], 0, WINDOW[1]), WINDOW[2]+.05, .92, True))
    out.append(fur((0, *HATCH[:2]), HATCH[2]+.085, 1.10, False))
    # Along the foot of the walls.
    def foot(a, b, d, h, seed):
        a, b = Vector(a), Vector(b)
        t = (b-a).normalized()
        n = Vector((-t.y, t.x, 0))
        def p(u, v):
            k = math.sin(math.pi*u)**.5*(1+.8*lump(u*4, seed, 0, 1, seed))
            return a+(b-a)*u+n*(d*k*v-.02)+Vector((0, 0, max(-.004, h*k*(1-v)**2.2-.004*(v > .99))))
        o = sheet(p, 22, 5, SNOW)
        if sum(q.normal.z for q in o.data.polygons) < 0:
            o.data.flip_normals()
        return o
    out += [foot((2.7, 1.80, 0), (-.6, 1.80, 0), .20, .10, 2), foot((-2.70, 1.7, 0), (-2.70, -1.7, 0), .22, .12, 4), foot((-.24, -1.79, 0), (-2.6, -1.79, 0), .12, .07, 6)]
    return out


def icicles(a, b, count, seed, long=.22):
    """A row under an edge; one mesh of thin cones."""
    rng, v, f = random.Random(seed), [], []
    a, b = Vector(a), Vector(b)
    for i in range(count):
        q = a.lerp(b, (i+rng.random())/count)
        l, r, k = long*rng.uniform(.25, 1), rng.uniform(.010, .019), len(v)
        v += [q+Vector((r*math.cos(math.tau*j/5), r*math.sin(math.tau*j/5), .01)) for j in range(5)]+[q+Vector((rng.uniform(-.008, .008), 0, -l))]
        f += [(k+(j+1) % 5, k+j, k+5) for j in range(5)]
    return bc.mesh("Rivets ice", v, f, SNOW)


def litter():
    rng = random.Random(9)
    out = [box(.15, .21, .002, PAPER, .0004, (x, y, .003+.0025*i), Matrix.Rotation(t, 3, "Z")) for i, (x, y, t) in enumerate(((1.05, -.62, .4), (1.18, -.50, 1.3), (.98, .82, 2.0)))]
    out += boots((-2.42, -1.02, 0), 70)
    # A clock without figures, stopped.
    y = 1.05
    p = Vector((HALF-.02, y, 1.62))
    k = [lathe("Clock", [(-.01, .13), (.035, .13), (.045, .12), (.045, .108), (.03, .105)], BRASS, 26, turn=RX), lathe("Face", [(.028, .106), (.030, 0)], PAPER, 26, turn=RX)]
    k += [chip(.007, .004, .018, SOOT, (.090*math.sin(a), -.031, .090*math.cos(a)), Matrix.Rotation(a, 3, "Y")) for a in [math.tau*i/12 for i in range(12)]]
    k += [box(.008, .004, .055, SOOT, .001, (.022*math.sin(-1.1), -.034, .022*math.cos(-1.1)), Matrix.Rotation(-1.1, 3, "Y")), box(.006, .003, .085, SOOT, .001, (.036*math.sin(.5), -.0385, .036*math.cos(.5)), Matrix.Rotation(.5, 3, "Y"))]
    out += [to(q, p, (-1, 0, 0)) for q in k]
    return out


# ------------------------------------------------------------------ hut: around it (world frame)
def lattice(P, w, material, bays=.42):
    """Three-sided mast along a polyline."""
    out = []
    for a, b in zip(P, P[1:]):
        a, b = Vector(a), Vector(b)
        d = (b-a).normalized()
        x = d.cross(Vector((0, .3, 1)) if abs(d.z) < .9 else Vector((1, 0, 0))).normalized()
        y = d.cross(x)
        c = [(x*math.cos(math.tau*i/3)+y*math.sin(math.tau*i/3))*w for i in range(3)]
        n = max(1, round((b-a).length/bays))
        for i in range(3):
            out.append(tube([a+c[i], b+c[i]], .022, material, 6))
            for k in range(n):
                p, q = a.lerp(b, k/n), a.lerp(b, (k+1)/n)
                out.append(tube([p+c[i], q+c[(i+1) % 3]], .0085, material, 4))
                out.append(tube([q+c[i], q+c[(i+1) % 3]], .0085, material, 4))
    return out


def mast():
    """Broke at the second joint; the upper half came down in front of the small module."""
    b = Vector((-5.75, -2.05, 0))
    k = b+Vector((.06, -.10, 2.75))
    e = Vector((-4.35, -4.55, .12))
    out = lattice([b-Vector((0, 0, .5)), k-Vector((0, 0, .25))], .20, BRICK)
    out += lattice([k+Vector((.10, -.18, -.06)), k.lerp(e, .55)+Vector((0, 0, -.10))], .19, CREAM)
    out += lattice([k.lerp(e, .56)+Vector((0, 0, -.11)), e], .17, BRICK)
    # Torn chords at the break.
    for i, (a, c) in enumerate((((.20, 0, 0), (.26, -.10, .22)), ((-.10, .17, 0), (-.18, .10, .30)), ((-.10, -.17, 0), (.02, -.36, .10)))):
        out.append(tube([k+Vector(a)-Vector((0, 0, .28)), k+Vector(a)*.95-Vector((0, 0, .05)), k+Vector(c)], .022, BRICK, 6, smooth=2))
    out.append(move(lathe("Foot", [(-.3, .42), (.06, .42), (.09, .38), (.09, 0)], IRON, 18), b.x, b.y, 0))
    for z in (.95, 1.9):
        out.append(tube([b+Vector((.23*math.cos(math.tau*i/3+.5), .23*math.sin(math.tau*i/3+.5), z)) for i in range(3)], .018, GREY, 6, True))
    # Antennas at the tip, half buried: a bent dish and two whips.
    d = (e-k).normalized()
    dish = lambda u, v, k: (.42*v*math.cos(math.tau*u), .42*v*math.sin(math.tau*u), .30*v*v-k-.05*(math.cos(math.tau*u) > .4)*v)
    o = [sheet(lambda u, v: dish(1-u, v, 0), 20, 5, CREAM, True), sheet(lambda u, v: dish(u, v, .012), 20, 5, GREY, True)]
    if o[0].data.polygons[-1].normal.z < 0:
        o = [q for q in o if not q.data.flip_normals()]
    o += [tube([(.38*math.cos(a), .38*math.sin(a), .24), (0, 0, .42)], .008, GREY, 5) for a in (0.3, 2.4, 4.5)]+[lathe("Horn", [(.36, .0), (.36, .04), (.44, .03), (.44, 0)], BRASS, 10)]
    out += place(o, m=Matrix.Translation(e+d*.0+Vector((.10, .55, .32))) @ Vector((.75, -.35, .55)).to_track_quat("Z", "Y").to_matrix().to_4x4())
    out.append(tube([e-d*.5+Vector((0, 0, .1)), e+Vector((.10, .50, .28))], .022, GREY, 7))
    out += [tube([e-d*q, e-d*q+Vector((s, .25*s, .45))], .008, GREY, 5) for q, s in ((.2, .5), (.9, -.45))]
    # Slack guys, one still tied to its anchor.
    out.append(tube([k+Vector((0, .1, -.4)), (-6.2, -1.1, 1.0), (-6.6, -.4, .1), (-6.75, .0, -.1)], .008, IRON, 5, smooth=2))
    out.append(tube([k+Vector((-.15, 0, -.4)), (-6.5, -2.7, .5), (-6.6, -3.0, .03), (-6.2, -3.5, .03), (-6.7, -3.8, -.05)], .008, IRON, 5, smooth=2))
    return out


def annex():
    """Small sealed module behind the hatch: cream barrel, brick end, its own stilts."""
    x0, x1, r, y, z = -4.80, -6.35, 1.12, MAIN[1]+HATCH[0], FLOOR+.60
    prof = [(0, .80), (.0, .86), (.22, .86), (.24, r), (.30, r+.035), (.38, r+.035), (.39, r), (1.05, r), (1.06, r+.035), (1.15, r+.035), (1.16, r), (1.30, r-.03), (1.44, r*.82), (1.55, r*.52), (1.60, r*.2), (1.61, 0)]
    m = Matrix.Rotation(-math.pi/2, 3, "Y")
    o = b43._lathe("Shell annex", prof[:11], CREAM, 40, turn=m, at=(x0, y, z))
    e = b43._lathe("Shell annex end", prof[10:], BRICK, 40, turn=m, at=(x0, y, z))
    out = [o, e]
    q = lambda a, r_, d: Vector((x0-d, y+r_*math.cos(a), z+r_*math.sin(a)))
    out.append(rivets([(q(math.tau*i/40, r+.035, d), q(math.tau*i/40, 1, 0)-Vector((x0, y, z))) for i in range(40) for d in (.34, 1.105)]+[(q(math.tau*i/36+.04, r*.90, 1.385), q(math.tau*i/36, .6, 1)-Vector((x0, y, z))) for i in range(36)], .015, .011))
    for a in (30, 90, 150):
        a = math.radians(a)
        v = [q(a+s*.05, r_, d) for d in (.40, 1.04) for s, r_ in ((-1, r-.02), (1, r-.02), (1, r+.014), (-1, r+.014))]
        out.append(bc.mesh("Strap", v, [(0, 1, 2, 3), (7, 6, 5, 4)]+[(k, 4+k, 4+(k+1) % 4, (k+1) % 4) for k in range(4)], CREAM, False))
        bc.weld(out[-1])
    out += port((x0-1.575, y, z), (-1, 0, 0), .20, False)
    out.append(to(lathe("Blind", [(-.02, .20), (.004, .20), (.008, 0)], CELL, 20, turn=RX), (x0-1.575, y, z), (-1, 0, 0)))
    for x in (x0-.42, x0-1.12):
        for s in (-1, 1):
            a, b = Vector((x, y+s*.78, z-.72)), Vector((x, y+s*1.12, -.6))
            out.append(tube([a, b], .048, GREY, 9))
            out.append(box(.16, .10, .20, OXIDE, .012, tuple(a+Vector((0, s*.02, .02)))))
            out.append(move(lathe("Pad", [(-.04, .17), (.02, .17), (.05, .12), (.08, .06)], IRON, 16), x, y+s*1.03, 0))
        out.append(tube([(x, y-1.0, .30), (x, y+.82, .85)], .017, IRON, 6))
    # Vent stack and a hose that leaves the big hull and comes in here.
    out.append(move(lathe("Vent", [(-.15, .10), (.18, .10), (.18, .17), (.22, .19), (.30, .12), (.32, 0)], GREY, 18), x0-.75, y, z+r))
    h = [(-4.15, MAIN[1]-2.12, FLOOR+.55), (-4.30, MAIN[1]-2.40, FLOOR+.40), (-4.95, MAIN[1]-1.75, FLOOR+.05), (-5.35, y-1.25, FLOOR+.10), (-5.40, y-1.05, FLOOR+.38)]
    out.append(tube(h, .055, RUBBER, 10, smooth=2))
    for t in (.03, .3, .5, .7, .97):
        p, d = _along(h, t)
        c = lathe("Clamp", [(-.022, .053), (-.022, .066), (.022, .066), (.022, .053)], GREY, 12)
        c.data.transform(Matrix.Translation(p) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4())
        out.append(c)
    return out


def corrugated(p, along, down, waves, amp=.018, material=GREY, rows=2, name="Sheet"):
    """Corrugated sheet with two sides; p corner, the ridges run along `down`. Front looks along x."""
    p, a, d = Vector(p), Vector(along), Vector(down)
    n = a.cross(d).normalized()
    f = lambda u, v: p+a*u+d*v+n*amp*math.sin(math.tau*waves*u)
    o = sheet(f, waves*4, rows, material, name=name)
    b = sheet(lambda u, v: f(1-u, v)-n*.008, waves*4, rows, material, name=name)
    return [o, b]


def shed():
    """Lean-to for the rover: timber and pipe posts, corrugated sheets, open towards the ramp side."""
    out = []
    x0, x1, y0, y1 = SHED
    roof = lambda x: 2.98-.175*(x-x0)
    ya, yb = y0-.42, y1+.16
    # Frame.
    P = [(x1+.08, y0+.02), (x1+.08, (y0+y1)/2), (x1+.08, y1+.06), ((x0+x1)/2+.1, y1+.06), (x0+.06, y1+.06), (x0+.06, y0+.02)]
    for x, y in P:
        out.append(beam((x, y, -.6), (x, y, roof(x)-.10), .10, .10, WOOD if x > x0+.5 else IRON))
        out.append(move(lathe("Shoe", [(-.02, .15), (.03, .15), (.05, .10), (.16, .085), (.16, 0)], IRON, 10), x, y, 0))
    for y in (y0+.02, (y0+y1)/2, y1+.06):
        out.append(beam((x0-.08, y, roof(x0-.08)-.085), (x1+.22, y, roof(x1+.22)-.085), .075, .12, WOOD))
    for x in (x0+.35, x0+1.55, x0+2.85, x1-.05):
        out.append(beam((x, ya+.06, roof(x)-.045+.01), (x, yb-.04, roof(x)-.045+.01), .06, .05, WOOD))
    out.append(tube([(x1+.08, y0+.06, .65), (x1+.08, y1-.0, 1.85)], .018, GREY, 7))
    out.append(beam((x1+.08, y0+.02, 1.62), (x1-.62, y0+.02, roof(x1-.62)-.14), .07, .07, WOOD))
    out.append(beam((x0+.06, y0+.02, 1.95), (x0+.72, y0+.02, roof(x0+.72)-.14), .07, .07, WOOD))
    # Roof in four sheets, each over the edge of the next; the last one was lifted by the wind.
    w = (yb-ya)/4
    for i in range(4):
        a = yb-w*i+.05
        lift = .012+.012*(i % 2)
        p = Vector((x0-.12, a, roof(x0-.12)+lift+.018))
        s = Vector((x1+.32, a, roof(x1+.32)+lift+.018))-p
        if i < 3:
            out += corrugated(p, (0, -w-.05, 0), s, 6, .018, (GREY, OXIDE, GREY)[i], 4)
        else:
            def bent(u, v, k=0.):
                q = p+Vector((0, -w-.0, 0))*u+s*v
                c = max(0, v-.55)/.45*max(0, u-.1)
                return q+Vector((-.10*c, .10*c*c, .55*c**1.6+.018*math.sin(math.tau*6*u)-k))
            out += [sheet(bent, 24, 12, GREY), sheet(lambda u, v: bent(1-u, v, .008), 24, 12, GREY)]
    out.append(rivets([(Vector((x, yb-w*i-.07-.16*j, roof(x)+.044+.012*(i % 2))), (0, 0, 1)) for x in (x0+.35, x0+1.55, x0+2.85) for i in range(4) for j in range(5)], .016, .012))
    # Back wall: three sheets, a gap where the fourth one flew off, laths behind it.
    ww = (x1+.10-x0)/4
    for i in range(4):
        if i == 2:
            continue
        x = x0+ww*i
        t = roof(x+ww/2)-.18
        out += corrugated((x, y1+.125, t+.04), (ww-.01, 0, 0), (0, 0, -t+.02*i), 7, .016, (GREY, BRICK, GREY, GREY)[i], 4)
    for z in (.55, 1.45):
        out.append(beam((x0, y1+.055, z), (x1+.1, y1+.055, z), .05, .07, WOOD))
    # Half a wall on the far side, a canvas laced above it.
    out += corrugated((x1+.15, y1+.05, 1.28), (0, -(y1-y0)*.62, 0), (0, 0, -1.30), 12, .016, OXIDE, 4)
    out.append(beam((x1+.08, y0+.02, 1.25), (x1+.08, y1, 1.25), .06, .07, WOOD))
    cv = lambda u, v: Vector((x1+.155+.05*math.sin(3*u+2)*math.sin(math.pi*v)+.03*lump(u*3, v*2, 0, 1, 4), y1+.02-(y1-y0)*(.60-.12*v)*u, roof(x1+.15)-.16-(.92+.10*math.sin(4*u))*v*(1-.35*u)))
    out += [sheet(cv, 10, 6, CANVAS), sheet(lambda u, v: cv(1-u, v)-Vector((.012, 0, 0)), 10, 6, CANVAS)]
    # On the wall: a spare wheel of the rover, a coil of rope, a shovel, cans on a board.
    sp = wire_wheel(.34, .18, 12)
    place(sp, m=Matrix.Translation((x0+.62, y1-.09, 1.42)) @ Matrix.Rotation(math.pi/2, 4, "Z"))
    out += sp
    out.append(tube([(x0+.62, y1+.10, 1.42), (x0+.62, y1-.24, 1.45)], .02, IRON, 6))
    out += [tube([(x0+1.62+(.17+.012*k)*math.cos(math.tau*i/16), y1-.0-.022*k, 1.24+(.20+.01*k)*math.sin(math.tau*i/16)) for i in range(16)], .014, CANVAS, 6, True) for k in range(3)]
    out.append(tube([(x0+1.62, y1+.09, 1.43), (x0+1.62, y1-.09, 1.46)], .012, IRON, 6))
    out.append(box(.95, .34, .035, WOOD, .008, (x1-.55, y1-.12, .86)))
    out += [beam((x1-.55+e, y1+.02, .55), (x1-.55+e, y1-.24, .84), .035, .035, WOOD) for e in (-.38, .38)]
    for i, (x, c) in enumerate(((x1-.88, BRICK), (x1-.66, GREY), (x1-.40, CREAM))):
        out.append(box(.17, .15, .22-.03*i, c, .02, (x, y1-.12, .99-.015*i)))
        out.append(tube([(x-.05, y1-.12, 1.09-.03*i), (x-.05, y1-.12, 1.14-.03*i), (x+.05, y1-.12, 1.14-.03*i), (x+.05, y1-.12, 1.09-.03*i)], .008, IRON, 5))
    out.append(icicles((x0+.1, ya+.03, roof(x0+.1)-.0), (x0+2.6, ya+.03, roof(x0+2.6)-.0), 20, 4, .30))
    out.append(icicles((x1+.30, yb-.1, roof(x1+.3)+.01), (x1+.30, ya+1.0, roof(x1+.3)+.01), 18, 6, .26))
    # Flashing between the roof and the round end.
    out.append(box(.32, yb-ya-.5, .03, OXIDE, .008, (x0-.17, (ya+yb)/2+.1, roof(x0-.17)+.052), Matrix.Rotation(.20, 3, "Y")))
    return out


def yard():
    """Drums, gas bottles, junction box, the cable that goes off into the snow, roof furniture."""
    out = []
    X, Y = MAIN
    def barrel_(at, c, tilt=None):
        o = [lathe("Drum", [(0, 0), (0, .29), (.02, .308), (.04, .295), (.27, .295), (.285, .311), (.30, .295), (.53, .295), (.545, .311), (.56, .295), (.79, .295), (.815, .308), (.83, .30), (.815, .28), (.815, 0)], c, 18)]
        o.append(b43._lathe("Belt", [(.36, .2945), (.36, .2985), (.47, .2985), (.47, .2945)], CREAM if c != CREAM else BRICK, 18))
        o += [move(lathe("Bung", [(0, .045), (.025, .045), (.03, .035), (.03, 0)], BRASS, 8), .16, .08, .815), move(lathe("Bung", [(0, .028), (.02, .028), (.022, 0)], BRASS, 6), -.18, -.06, .815)]
        if tilt is not None:
            place(o, m=Matrix.Rotation(tilt, 4, "Z") @ Matrix.Translation((0, 0, .31)) @ RX.to_4x4())
        return place(o, at)
    for at, c in (((.10, -2.72, -.05), BRICK), ((.78, -2.86, -.03), GREY), ((.42, -2.16, -.02), OXIDE), ((-3.30, 4.05, -.10), GREY), ((-2.62, 4.12, -.12), BRICK)):
        out += barrel_(at, c)
    out += barrel_((1.30, -3.72, -.06), CREAM, 1.0)
    # Gas bottles in a rack on the front of the big hull, manifold and gauge.
    for i in range(3):
        x = -.18+.0+.30*i
        o = b43._lathe("Bottle", [(0, 0), (0, .10), (.02, .115), (.78, .115), (.88, .085), (.93, .035), (.97, .03), (.97, 0)], (GREY, BRICK, GREY)[i], 16)
        out.append(move(o, x, Y-2.36, FLOOR-.12))
        out.append(tube([(x, Y-2.36, FLOOR+.85), (x, Y-2.36, FLOOR+.95), (x+.12, Y-2.34, FLOOR+1.02)], .013, BRASS, 6))
        out += wheel_((x, Y-2.42, FLOOR+.90), .035, (0, -1, 0), BRICK, 3, .007)
    out.append(tube([(-.10, Y-2.34, FLOOR+1.02), (.56, Y-2.34, FLOOR+1.02), (.62, Y-2.24, FLOOR+1.04), (.62, Y-2.05, FLOOR+1.04)], .015, BRASS, 7))
    out.append(box(1.0, .34, .05, IRON, .008, (.12, Y-2.32, FLOOR-.145)))
    out += [box(1.0, .025, .06, IRON, .005, (.12, Y-2.485, FLOOR+z)) for z in (.12, .58)]+[box(.04, .42, .06, IRON, .005, (.12+e, Y-2.29, FLOOR+z)) for e in (-.48, .48) for z in (.12, .58)]
    out += [plate([(.12+e+.02, Y-2.47, FLOOR-.17), (.12+e+.02, Y-1.75, FLOOR-.52), (.12+e+.02, Y-1.75, FLOOR-.17)][::-1], .03, IRON) for e in (-.42, .42)]
    # Junction box left of the door: conduit to the roof, cable to the ground and away.
    p = Vector((-3.95, Y-2.115, FLOOR+1.0))
    out += [to(q, p, (0, -1, 0)) for q in [raised(.34, .44, .03, .13, GREY, .012, -.10), raised(.28, .38, .02, .142, CREAM, .006, .10), box(.03, .03, .10, IRON, .005, (.10, -.150, 0))]+[bolt((a*.115, -.142, b*.165), (0, -1, 0), .010, .008, GREY) for a in (-1, 1) for b in (-1, 1)]]
    out += clipped([p+Vector((0, -.03, .20))]+[arc(a, SKIN+.035)+Vector((-3.95, Y, FLOOR)) for a in (158, 145, 132, 118, 104)], .017, GREY, .38, (0, -.6, .8), 7, 1)
    q = [p+Vector((-.06, -.05, -.20)), p+Vector((-.10, -.10, -.55)), (-4.15, -2.15, .42), (-4.05, -2.45, .06), (-3.55, -2.95, .03), (-3.35, -3.6, .035), (-3.9, -4.15, .03), (-5.0, -3.95, .035), (-5.9, -4.3, .03), (-6.6, -4.35, .0), (-7.05, -4.42, -.10)]
    out.append(tube(q, .026, RUBBER, 8, smooth=2))
    out.append(move(lathe("Gland", [(-.24, .03), (-.24, .042), (-.19, .042), (-.19, .03)], BRASS, 10), p.x-.06, p.y-.05, p.z))
    # Roof: stove pipe with a cowl, vents, hatch, walk board, bent solar panel.
    sx, sy = X+1.50, Y+1.34
    z = FLOOR+C+math.sqrt(SKIN**2-1.34**2)
    out.append(move(lathe("Flue", [(-.15, .085), (.95, .085), (.95, .0)], IRON, 14), sx, sy, z))
    out.append(move(lathe("Skirt", [(-.10, .20), (.03, .13), (.10, .095)], OXIDE, 16), sx, sy, z))
    out += [tube([(sx+.08*c, sy+.08*s, z+.90), (sx+.10*c, sy+.10*s, z+1.08)], .008, GREY, 5) for c, s in ((1, 0), (-.5, .87), (-.5, -.87))]
    out.append(move(lathe("Cowl", [(1.06, .0), (1.06, .16), (1.08, .165), (1.17, .03), (1.18, 0)], IRON, 16), sx, sy, z))
    out += [tube([(sx, sy, z+.72), arc(a, SKIN, u)+Vector((X, Y, FLOOR))], .006, GREY, 5) for a, u in ((88, 1.1), (88, 1.95))]
    top = FLOOR+C+SKIN
    out.append(move(lathe("Roof hatch", [(-.05, .36), (.12, .36), (.13, .40), (.17, .40), (.20, .33), (.24, .12), (.245, 0)], GREY, 26), X+.15, Y-.02, top))
    out += [bolt((X+.15+.375*math.cos(a), Y-.02+.375*math.sin(a), top+.17), (0, 0, 1), .013, .012, BRASS) for a in [math.tau*i/10 for i in range(10)]]
    out.append(move(lathe("Mushroom", [(-.1, .09), (.22, .09), (.22, .17), (.25, .18), (.32, .10), (.33, 0)], CREAM, 18), X+2.25, Y-.25, top))
    # Solar panel: on a frame over the left course; its far half is folded down where something struck it.
    h = Vector((X-1.95, Y-.10, top))
    for e in (-.62, .62):
        out.append(tube([h+Vector((e, -.62, -.12)), h+Vector((e, -.52, .10))], .020, GREY, 6))
        out.append(tube([h+Vector((e, .50, -.08)), h+Vector((e, .44, .86))], .020, GREY, 6))
        out.append(tube([h+Vector((e, -.52, .10)), h+Vector((e, .44, .86))], .020, GREY, 6))
        out.append(tube([h+Vector((e, .50, -.04)), h+Vector((e, -.02, .48))], .013, GREY, 6))
    up = Vector((0, .96, .76)).normalized()
    n = Vector((0, -up.z, up.y))
    o0 = h+Vector((0, -.56, .13))
    def cells(p, x, nx, mx):
        k = [plate([p, p+x, p+x+up*1.30, p+up*1.30], .03, GREY)]
        nx_ = x.cross(up).normalized()
        nx_ = nx_ if nx_.dot(n) > 0 else -nx_
        a = x/nx
        for i in range(nx):
            for j in range(4):
                if (i, j) in mx:
                    continue
                c = [p+a*(i+.07)+up*(1.30*(j+.05)/4), p+a*(i+.93)+up*(1.30*(j+.05)/4), p+a*(i+.93)+up*(1.30*(j+.95)/4), p+a*(i+.07)+up*(1.30*(j+.95)/4)]
                k.append(plate([q+nx_*.010 for q in c], .008, CELL))
        return k
    out += cells(o0+Vector((-.18, 0, 0)), Vector((1.20, 0, 0)), 4, ((3, 3),))
    hang = Vector((-.62, -.10, -.50))
    out += cells(o0+Vector((-.21, 0, 0))+hang, -hang, 3, ((0, 3), (1, 1), (0, 0)))
    out += [tube([o0+Vector((-.20, 0, .02))+up*t, o0+Vector((-.15, 0, .02))+up*t], .022, GREY, 6) for t in (.15, .65, 1.15)]
    out.append(tube([o0+Vector((.2, .2, .1)), h+Vector((.30, -.45, .12)), h+Vector((-.1, -.72, -.10)), Vector((-3.95, Y, FLOOR))+arc(104, SKIN+.03)], .010, RUBBER, 6, smooth=2))
    # Rungs up the front, left of the porch.
    for a in range(166, 108, -9):
        q = arc(a, SKIN)+Vector((-2.36, Y, FLOOR))
        d = (arc(a, 1)-Vector((0, 0, C))).normalized()
        out.append(tube([q-Vector((.19, 0, 0)), q-Vector((.19, 0, 0))+d*.10, q+Vector((.19, 0, 0))+d*.10, q+Vector((.19, 0, 0))], .013, GREY, 6))
    # A crate that was being unpacked.
    out += place([box(.70, .50, .42, WOOD, .012, (0, 0, .19)), box(.72, .06, .43, WOOD, .006, (0, -.235, .19)), box(.74, .52, .03, WOOD, .008, (.46, .06, .20), Matrix.Rotation(1.05, 3, "Y"))], (-3.05, -2.75, -.02), 24)
    return out


def snow():
    out = []
    X, Y = MAIN
    # The wind comes from behind on the left: a long drift up the back wall, a tongue round the small module.
    out.append(drift(lambda u: ((X-2.95+5.9*u, Y+1.99), (0, 1)), lambda u: 1.40-.55*u, 2.35, 3, 44, 11))
    out.append(drift(lambda u: ((-6.10, Y+1.35-2.5*u), (-1, .12)), lambda u: 1.05-.35*u, .85, 8, 24, 8))
    out.append(drift(lambda u: ((-6.3+1.5*u, Y+.62), (0, 1)), lambda u: .95, 1.9, 5, 24, 9))
    out.append(drift(lambda u: ((SHED[0]-.1+4.4*u, SHED[3]+.12), (0, 1)), lambda u: .85, 1.45, 11, 30, 8))
    out.append(drift(lambda u: ((SHED[1]+.14, SHED[3]+.1-2.2*u), (1, 0)), lambda u: .55, .75, 13, 18, 7))
    # Inside the shed what the gap let in, and small stuff on the lee side.
    # In front of a wall the front of the strip has to be turned round.
    out.append(drift(lambda u: ((SHED[0]+3.9-2.6*u, SHED[3]+.11), (0, -1)), lambda u: .62, 1.05, 17, 22, 8))
    for i, (x, y, rx, ry, h) in enumerate(((-4.10, -1.75, .60, .45, .20), (.45, -2.60, .95, .62, .22), (1.30, -3.75, .62, .45, .20), (-5.75, -2.1, .75, .7, .34), (-4.55, -4.30, .85, .42, .24), (-6.55, -4.30, .45, .30, .16), (-2.45, -4.0, .55, .42, .15), (-.25, -4.05, .40, .55, .13), (6.05, -1.45, .45, .5, .22), (-2.95, 4.1, 1.0, .5, .32), (-3.05, -2.80, .75, .5, .16), (4.4, -1.9, .9, .35, .07))):
        out.append(mound((x, y, 0), rx, ry, h, 20+i))
    # On the roofs. Thick towards the wind, bare where the stove used to melt it.
    bed = lambda u, v: (arc(20+88*v+8*math.sin(6*u), SKIN+.02, -2.80+5.55*u)+Vector((X, Y, FLOOR)), arc(20+88*v, 1)-Vector((0, 0, C)))
    out.append(blanket(bed, 32, 14, .15, 31))
    x0, x1, y0, y1 = SHED
    out.append(blanket(lambda u, v: ((x0+.1+3.4*u, y0+.45+(y1-y0-.35)*v, 2.98-.175*(.1+3.4*u)+.045), (0, 0, 1)), 26, 18, .15, 33))
    r = 1.12
    out.append(blanket(lambda u, v: (Vector((-6.0+1.05*u, Y+HATCH[0]+r*math.cos(math.radians(25+95*v)), FLOOR+.60+r*math.sin(math.radians(25+95*v)))), (0, math.cos(math.radians(25+95*v)), math.sin(math.radians(25+95*v)))), 14, 14, .13, 35))
    # Blown over the threshold.
    k = blanket(lambda u, v: ((X+DOOR_U-.52+.72*u, Y-2.40+1.05*v, FLOOR), (0, 0, 1)), 14, 14, .055, 37, ragged=.2)
    out.append(k)
    q = lambda y: FLOOR*(1-y/RAMP_RUN)
    out.append(blanket(lambda u, v: ((X+DOOR_U-.60+1.1*u, Y+PORCH-RAMP_RUN+.0+.95*v, q(RAMP_RUN-.95*v)), (0, -.3, 1)), 14, 12, .06, 39, ragged=.2))
    for o in out:
        up = sum(p.normal.z*p.area for p in o.data.polygons)
        if up < 0:
            o.data.flip_normals()
    return out


# ------------------------------------------------------------------ colliders of the hut
def colliders(s):
    """Blender -> Godot is (x, z, -y). Walls stand where the vault is narrowest within reach of a Chubz."""
    X, Y = MAIN
    s.data["ramps"] = []
    def bx(x, y, z, w, d, h, turn=0.):
        s.data["boxes"].append([[round(x, 3), round(z, 3), round(-y, 3)], [round(w, 3), round(h, 3), round(d, 3)], turn])
    def dr(x, y, z0, r, h):
        s.data["drums"].append([[round(x, 3), round(z0+h/2, 3), round(-y, 3)], r, h])
    def sl(a, b, w, t):
        s.data["ramps"].append([[round(a[0], 3), round(a[2], 3), round(-a[1], 3)], [round(b[0], 3), round(b[2], 3), round(-b[1], 3)], w, t])
    F = FLOOR
    dx0, dx1 = X+DOOR_U-DOOR_W/2, X+DOOR_U+DOOR_W/2
    bx(X, Y, F-.21, 5.9, 3.9, .42)                                             # floor down to the belly
    bx(X+DOOR_U, Y-2.10, F-.06, DOOR_W+.26, .80, .12)                          # sill
    sl((X+DOOR_U, Y+PORCH-RAMP_RUN, 0), (X+DOOR_U, Y+PORCH, F), RAMP_W, .12)
    # Walls: the inner faces are flat at 1.86 m, the vault itself bulges out to 2 m.
    bx(X, Y+2.01, F+.85, 5.9, .30, 1.7)
    for a, b in ((X-2.95, dx0), (dx1, X+2.95)):
        bx((a+b)/2, Y-2.01, F+.85, b-a, .30, 1.7)
    for x, k in ((dx0, -1), (dx1, 1)):                                         # jambs of the porch
        bx(x+k*.065, Y-2.14, F+.85, .13, .72, 1.7)
    bx(X+DOOR_U, Y-2.14, F+DOOR_H+.12, DOOR_W+.26, .72, .24)
    for k in (-1, 1):
        bx(X+k*2.86, Y, F+1.25, .26, 4.1, 2.5)
        bx(X+k*2.86, Y, F+2.66, .26, 2.4, .32)
    # Vault as slabs: one can stand on it.
    D = [22, 45, 68, 90, 112, 135, 158]
    P = [arc(a, SKIN)+Vector((X, Y, F)) for a in D]
    for a, b in zip(P, P[1:]):
        sl(tuple(a) if a.z < b.z else tuple(b), tuple(b) if a.z < b.z else tuple(a), 5.9, .12)
    # Annex: a barrel lying down is a box and two slopes.
    ay, az = Y+HATCH[0], F+.60
    bx(-5.55, ay, az, 1.60, 1.60, 1.60)
    bx(-5.55, ay, az, 1.50, 2.16, .84)
    # Door leaf, legs, furniture.
    h = (X+DOOR_U-DOOR_W/2-.10, Y+PORCH-.06)
    a = math.radians(-DOOR_OPEN)
    c = (h[0]+.71*math.cos(a), h[1]+.71*math.sin(a))
    bx(c[0], c[1], F+.85, 1.38, .12, 1.75, -DOOR_OPEN)
    for k in (-1, 1):
        for u in (-2.35, -.75 if k < 0 else -.55, 1.35, 2.45):
            dr(X+u, Y+k*2.36, 0, .10, .75)
    for x in (-5.22, -5.92):
        for k in (-1, 1):
            dr(x, ay+k*1.0, 0, .10, .9)
    dr(-5.75, -2.05, 0, .26, 2.6)                                              # what stands of the mast
    m = Vector((-5.62, -2.25, 2.7)), Vector((-4.35, -4.55, .10))
    sl(tuple(m[1]), tuple(m[0]), .36, .36)
    for x, y in ((.10, -2.72), (.78, -2.86), (.42, -2.16), (-3.30, 4.05), (-2.62, 4.12)):
        dr(x, y, 0, .31, .80)
    bx(1.30+.355, -3.72-.225, .28, .60, .84, .62, 57.3)
    bx(-3.05, -2.75, .20, .72, .55, .42, 24)
    bx(.12, Y-2.32, F+.38, 1.02, .36, 1.2)                                      # gas bottles
    bx(X-1.65, Y+1.42, F+.30, 1.96, .82, .60)                                  # lower bunk
    bx(X-1.65, Y+1.42, F+1.24, 1.96, .76, .20)
    for x in (-2.60, -.70):
        dr(X+x, Y+1.02, F, .03, 1.9)
    bx(X-1.55, Y-1.40, F+.37, 1.03, .68, .74)                                  # table
    dr(X-2.25, Y-1.30, F, .17, .455)
    dr(X-1.10, Y-.82, F, .17, .455)
    bx(X+2.45, Y-.10, F+.34, .52, 1.60, .68)                                   # console
    bx(X+2.55, Y-.10, F+.98, .34, 1.60, .60)
    dr(X+1.52, Y-.12, F, .22, .47)                                             # chair
    dr(X+1.50, Y+1.28, F, .24, .72)                                            # stove
    dr(X+2.02, Y+1.33, F, .15, .22)
    bx(X+2.18, Y-1.70, F+.72, .90, .36, 1.44)                                  # shelves
    bx(X+WINDOW[0], Y+1.83, F+.92, .86, .30, .05)
    # Shed: posts, back and side wall, roof, work board.
    x0, x1, y0, y1 = SHED
    for x, y in ((x1+.08, y0+.02), (x1+.08, (y0+y1)/2), (x1+.08, y1+.06), (x0+.06, y0+.02)):
        bx(x, y, 1.1, .11, .11, 2.2)
    bx((x0+x1)/2, y1+.13, 1.15, x1-x0+.3, .12, 2.3)
    bx(x1+.15, y1-.95, .64, .10, 2.0, 1.28)
    sl((x1+.32, (y0+y1)/2-.13, 2.98-.175*(x1+.32-x0)+.03), (x0-.12, (y0+y1)/2-.13, 2.98+.175*.12+.03), 3.75, .10)
    bx(x1-.55, y1-.12, .86, .95, .34, .05)
    # The long drift behind can be climbed, the rest is powder.
    sl((X-.6, Y+3.7, .0), (X-.6, Y+2.1, .85), 4.6, .3)
    # Lamps: the one that still burns, and a faint one over the ramp for the night.
    lamp = lambda x, y, z, c, reach, power: s.data["lamps"].append([[round(x, 2), round(z, 2), round(-y, 2)], c, reach, power])
    lamp(X-1.30, Y-.78, F+1.72, "#ffb163", 6, 1.5)
    lamp(X+DOOR_U, Y+PORCH-.30, F+DOOR_H+.05, "#ffcf96", 5, .5)


DOOR_OPEN = 116.


def kryos_hut():
    X, Y = MAIN
    at = (X, Y, FLOOR)
    w = Vector((X, Y, FLOOR))
    cold_spots()
    shell, glass = hull()
    lamp, bulb_ = ceiling_lamp()
    s_, dome_ = sill()
    outside = place(shell+legs()+porch()+ramp(), at)+annex()+mast()+shed()+yard()
    inside = place(lining()+bunks()+table()+lamp+console()+stove()+coat((1.33, -1.885, 1.50), 180)+shelves()+hatch()+s_+litter()+frost(), at)
    leaf = place(door(), m=Matrix.Rotation(math.radians(-DOOR_OPEN), 4, "Z"))
    hinge = (X+DOOR_U-DOOR_W/2-.10, Y+PORCH-.06, FLOOR)
    base = join("Base", outside)
    room = join("Interior", inside)
    drifts = join("Snow", snow())
    for o in leaf:
        o.data.transform(Matrix.Translation(hinge))
    leaf = join("Door", leaf, hinge)
    glazing = join("Glazing", place(glass+[dome_], at))
    lit = join("Lamp", place([bulb_], at))
    bpy.context.view_layer.update()
    parts = [base, leaf, room, drifts, glazing, lit]
    export("kryos_hut", parts)
    s = Site("kryos_hut")
    colliders(s)
    write_site(s, [(base, False), (leaf, False), (room, True), (drifts, False), (glazing, True), (lit, True)])
    for o in parts:
        print("  %-9s %6d tris" % (o.name, len(o.data.loop_triangles)))
    walk(parts)


# ------------------------------------------------------------------ the walk test
def walk(parts=None):
    """A capsule (radius .21, height .87) goes up the ramp, through the door and round the room. It is tried
    against the colliders exactly as site_model.gd builds them, and against the visible faces."""
    d = json.loads((ROOT/"data/sites/kryos_hut.json").read_text())
    rad, tall = .21, .87
    solids = []
    for c, size, yaw in d["boxes"]:
        a = math.radians(yaw)
        solids.append(("box", np.array(c), np.array([[math.cos(a), 0, math.sin(a)], [0, 1, 0], [-math.sin(a), 0, math.cos(a)]]), np.array(size)/2))
    for a, b, w, t in d["ramps"]:
        a, b = np.array(a, float), np.array(b, float)
        u = (b-a)/np.linalg.norm(b-a)
        side = np.cross(u, (0, 1, 0))
        side /= np.linalg.norm(side)
        up = np.cross(side, u)
        solids.append(("box", (a+b)/2-up*t/2, np.stack([u, up, side], 1), np.array((np.linalg.norm(b-a), t, w))/2))
    for c, r, h in d["drums"]:
        solids.append(("drum", np.array(c), None, (r, h/2)))

    def gap(p, y, r=rad, low=None):
        """Free space round a capsule whose foot is at height y (negative: it is stuck)."""
        ys = np.linspace(y+rad, y+tall-rad, 12)
        Q = np.stack([np.full(12, p[0]), ys, np.full(12, p[1])], 1)
        best = 9.
        for kind, c, m, h in solids:
            q = Q-c
            if kind == "box":
                e = np.abs(q@m)-h
            else:
                e = np.stack([np.hypot(q[:, 0], q[:, 2])-h[0], np.abs(q[:, 1])-h[1]], 1)
            s = np.linalg.norm(np.maximum(e, 0), axis=1)+np.minimum(e.max(1), 0)
            best = min(best, s.min()-r)
        return best

    X, Z = MAIN[0], -MAIN[1]
    ok = True
    def say(what, good, note=""):
        nonlocal ok
        ok &= bool(good)
        print("  %-5s %s %s" % ("ok" if good else "FAIL", what, note))
    stops = [(X+DOOR_U, Z-PORCH+RAMP_RUN+.8), (X+DOOR_U, Z-PORCH), (X+DOOR_U, Z+1.4), (X+.3, Z+.1), (X-1.7, Z+.02), (X-2.3, Z+.1), (X-1.7, Z+.02), (X+.4, Z-.2), (X+1.2, Z-.62), (X+.7, Z-.2), (X+.9, Z+.75), (X+1.65, Z+1.0)]
    line = [np.array(a)+(np.array(b)-a)*k/int(np.hypot(*(np.array(b)-a))/.05+1) for a, b in zip(stops, stops[1:]) for k in range(int(np.hypot(*(np.array(b)-a))/.05+1))]
    trees = []
    for o in parts or ():
        if o.name in ("Base", "Door", "Interior"):
            trees.append((o.name, BVHTree.FromPolygons([o.matrix_world @ v.co for v in o.data.vertices], [p.vertices for p in o.data.polygons])))
    y, worst, rise, touch = 0., 9., 0., {}
    for p in line:
        # Stand on whatever is there: the lowest free height within reach of a step.
        ground = max(0., y-.06)
        while gap(p, ground) < 0 and ground < y+.12:
            ground += .004
        rise = max(rise, ground-y)
        g = gap(p, ground+.03)
        if g < -.001:
            print("    stuck at", np.round(p, 2), "height %.2f" % ground, "by %.3f" % g)
        worst = min(worst, g)
        y = ground
        for name, t in trees:
            for h in (.32, .45, .58, .66):
                hit = t.find_nearest(Vector((p[0], -p[1], y+h)))
                q = hit[3]-rad
                if q < touch.get(name, (9,))[0]:
                    touch[name] = (q, tuple(round(c, 2) for c in hit[0]))
    say("path of %d steps, ground to floor, lane and back" % len(line), worst > -.001 and abs(y-FLOOR) < .02, "(step at most %.0f mm, ends at %.3f m)" % (rise*1000, y))
    for name, q in touch.items():
        say("visible faces of %s keep off the capsule" % name, q[0] > -.02, "(nearest %.0f mm at %s)" % (q[0]*1000, q[1]))
    say("free circle of 1.2 m in the middle", circle(gap, X+.25, Z, .60))
    lane = [(X+DOOR_U, Z+1.75), (X+DOOR_U, Z+.8), (X+.25, Z), (X-1.0, Z-.08), (X-2.05, Z-.08)]
    pts = [np.array(a)*(1-k/12)+np.array(b)*k/12 for a, b in zip(lane, lane[1:]) for k in range(13)]
    say("lane .90 m wide from the door to the left end", all(circle(gap, *p, .45) for p in pts))
    say("doorway between the jambs", circle(gap, X+DOOR_U, Z+2.2, .575), "(1.15 m at least)")
    say("headroom", all(gap(p, FLOOR+1.9-tall) > -.001 for p in pts if p[1] < Z+1.35), "(1.90 m over the lane)")
    print("HUT WALK", "OK" if ok else "FAILED")


def circle(gap, x, z, r):
    """The capsule fits anywhere inside a circle of radius r."""
    k = r-.21
    return all(gap((x+k*math.cos(a), z+k*math.sin(a)), FLOOR+.02) > -.002 for a in [math.tau*i/16 for i in range(16)])


# ------------------------------------------------------------------ rover
def wire_wheel(r=.34, w=.20, wires=26):
    """Woven wire tyre on a spun rim. Axis along X, hub in the origin; +X is the outside."""
    out = []
    prof = [(-.5, .80), (-.52, .90), (-.36, .985), (0, 1.0), (.36, .985), (.52, .90), (.5, .80)]
    p = lambda k, a: Vector((prof[k][0]*w, prof[k][1]*(r-.012)*math.cos(a), prof[k][1]*(r-.012)*math.sin(a)))
    # One mesh for all wires: square bars, no caps, nobody sees their ends in the rim.
    v, f = [], []
    for s in (-1, 1):
        for i in range(wires):
            for k in range(7):
                a = math.tau*i/wires+s*k*.105
                q = p(k, a)
                d = p(min(6, k+1), a+s*.105)-p(max(0, k-1), a-s*.105)
                d.normalize()
                n = Vector((prof[k][0]*.9, math.cos(a), math.sin(a))).normalized()
                e = d.cross(n).normalized()
                for x, y in ((1, 1), (-1, 1), (-1, -1), (1, -1)):
                    v.append(q+(e*x+n*y)*.0034+n*.002*s)
                if k:
                    b = len(v)-4
                    f += [(b-4+j, b-4+(j+1) % 4, b+(j+1) % 4, b+j) for j in range(4)]
    o = bc.mesh("Rivets wire", v, f, GREY)
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(o.data)
    bm.free()
    out.append(o)
    # Treads: riveted chevrons.
    for i in range(16):
        a = math.tau*i/16
        for s in (-1, 1):
            c = [Vector((s*x*w, (r+h)*math.cos(a+t), (r+h)*math.sin(a+t))) for h, x, t in ((-.004, .02, .06), (-.024, .45, -.05), (-.024, .45, -.15), (-.004, .02, -.04))]
            out.append(plate(c if s < 0 else c[::-1], .012, IRON))
    for x in (-.5, .5):
        out.append(b43._lathe("Rim", [(x*w-.011, r*.775), (x*w-.011, r*.83), (x*w+.011, r*.83), (x*w+.011, r*.775), (x*w-.011, r*.775)], BRICK, 28, turn=RY))
    for q, inward in ((0, False), (.010, True)):
        out.append(shade("Shell drum", [(-.5*w, r*.775-q), (-.40*w, r*.70-q), (.40*w, r*.70-q), (.5*w, r*.775-q)], OXIDE, 28, inward, turn=RY))
    # Six pressed spokes and the hub.
    for i in range(6):
        a = math.tau*i/6
        c, s = math.cos(a), math.sin(a)
        out.append(beam((.030, r*.20*c, r*.20*s), (.012, r*.70*c, r*.70*s), .050, .016, CREAM, .005))
    out.append(b43._lathe("Hub", [(-.085, 0), (-.085, .055), (-.03, .060), (-.02, .085), (.035, .085), (.045, .075), (.050, .045), (.080, .040), (.086, .030), (.086, 0)], GREY, 18, turn=RY))
    out += [bolt((.036, .067*math.cos(math.tau*(i+.5)/6), .067*math.sin(math.tau*(i+.5)/6)), (1, 0, 0), .010, .012, BRASS) for i in range(6)]
    return out


HUB_X, HUB_Y, HUB_Z, WHEEL = .605, .845, .345, (.345, .20)
SEATS = ((-.265, -.02, .735), (.265, -.02, .735), (0, -.86, .655))


def rover_body():
    out = []
    z = .50
    rail = lambda s: [(s*.26, 1.10, z-.01), (s*.36, .98, z), (s*.40, .60, z), (s*.40, -1.12, z)]
    for s in (-1, 1):
        out.append(tube(rail(s), .030, BRICK, 10, smooth=1))
        out.append(tube([(s*.40, .62, z+.02), (s*.46, .66, z+.26), (s*.44, .72, z+.40)], .020, BRICK, 8, smooth=1))
        # Double wishbones with a spring; the hub carrier is an electric motor.
        for y in (HUB_Y, -HUB_Y):
            for e in (-.13, .13):
                out.append(tube([(s*.37, y+e, z-.03), (s*.485, y+e*.35, HUB_Z+.05)], .013, GREY, 7))
                out.append(tube([(s*.36, y+e, z-.12), (s*.485, y+e*.35, HUB_Z-.06)], .013, GREY, 7))
            out.append(tube([(s*.30, y-.15, z-.12), (s*.30, y+.15, z-.12)], .020, BRICK, 8))
            out += [tube([(s*.30, y+e, z-.12), (s*.385, y+e, z-.01)], .014, BRICK, 6) for e in (-.13, .13)]
            out.append(lathe("Motor", [(-.05, 0), (-.05, .055), (-.035, .070), (.025, .070), (.030, .045), (.055, .040), (.055, 0)], IRON, 16, turn=Matrix.Rotation(s*math.pi/2, 3, "Y"), at=(s*.475, y, HUB_Z)))
            out += [b43._lathe("Fin", [(q-.003, .068), (q-.003, .078), (q+.003, .078), (q+.003, .068)], GREY, 16, turn=Matrix.Rotation(s*math.pi/2, 3, "Y"), at=(s*.475, y, HUB_Z)) for q in (-.025, -.008, .009)]
            a, b = Vector((s*.40, y+.0, z+.11)), Vector((s*.475, y, HUB_Z+.07))
            c = coil((0, 0, 0), .030, (a-b).length*.72, 5, .006, CREAM)
            c.data.transform(Matrix.Translation(b+(a-b)*.15) @ (a-b).to_track_quat("Z", "Y").to_matrix().to_4x4())
            out += [c, tube([b, a], .010, GREY, 7), box(.06, .05, .13, BRICK, .008, (s*.40, y, z+.06))]
            # Phase lead along the arm to the motor.
            out.append(tube([(s*.33, y-.17*(1 if y > 0 else -1), z+.0), (s*.40, y-.14*(1 if y > 0 else -1), z-.06), (s*.46, y-.07*(1 if y > 0 else -1), HUB_Z+.03), (s*.45, y, HUB_Z+.066)], .009, RUBBER, 6, smooth=2))
            # Fender: bent sheet on two stays.
            def fender(u, v, s=s, y=y, r=0.):
                a = math.radians(28+124*u)
                k = WHEEL[0]+.048-r
                return (s*(.485+.225*v), y+k*math.cos(a), HUB_Z+k*math.sin(a)-.02*max(0, v-.8)*5*.5)
            o, i = sheet(fender, 12, 4, CREAM), sheet(lambda u, v: fender(u, v, r=.007), 12, 4, OXIDE)
            rim_ = tube([fender(u/12, 1.0) for u in range(13)], .007, OXIDE, 5)
            for q, want in ((o, 1), (i, -1)):
                if q.data.polygons[24].normal.z*want < 0:
                    q.data.flip_normals()
            out += [o, i, rim_]
            out += [tube([(s*.40, y+e, z+.01), (s*.50, y+e, HUB_Z+math.sqrt((WHEEL[0]+.04)**2-e*e))], .009, IRON, 6) for e in (-.10, .10)]
    for y in (1.0, .55, .18, -.28, -.70, -1.10):
        out.append(tube([(-.40 if y < .9 else -.35, y, z), (.40 if y < .9 else .35, y, z)], .022, BRICK, 8))
    # Floor grating of the cab, seen through.
    for i in range(9):
        out.append(box(.74, .030, .012, GREY, .003, (0, .24+.055*i, z+.030)))
    out += [box(.028, .50, .016, IRON, .003, (x, .46, z+.018)) for x in (-.33, -.11, .11, .33)]
    # Cowl: a short cream nose with a riveted brick band, dash behind it.
    def nose(u, v):
        a = math.pi*u
        w = .40-.06*v
        return (w*math.cos(a)*(1+.02*math.sin(a)), .72+.33*v**.85, z+.03+(.40-.20*v**1.6)*math.sin(a)**.62)
    o = sheet(nose, 22, 7, CREAM, name="Shell nose")
    if o.data.polygons[11].normal.z < 0:
        o.data.flip_normals()
    out.append(o)
    front = [nose(i/22, 1) for i in range(23)]
    out.append(plate([(x, y-.004, z_) for x, y, z_ in front][::-1], .02, OXIDE))
    out.append(tube([Vector(nose(i/22, 1)) for i in range(23)], .012, BRICK, 6))
    out.append(tube([Vector(nose(i/22, .02)) for i in range(23)], .016, BRICK, 7))
    q = lambda i, v: (Vector(nose(i/22, v)), (Vector(nose(min(1, i/22+.01), v))-Vector(nose(max(0, i/22-.01), v))).cross(Vector(nose(i/22, v+.02))-Vector(nose(i/22, v-.02))))
    rows = []
    for i in range(1, 22):
        for v in (.12, .80):
            p, n = q(i, v)
            rows.append((p, n if n.dot(p-Vector((0, p.y, z+.05))) > 0 else -n))
    out.append(rivets(rows, .0085, .006))
    # Grille slats in the front plate.
    out += [box(.36-.05*abs(i-1), .014, .014, GREY, .003, (0, 1.053, z+.075+.036*i)) for i in range(4)]
    dash = [(x*.98, .735, z_) for x, y, z_ in [nose(i/22, 0) for i in range(23)]]
    out.append(plate(dash, .02, OXIDE))
    for x, zz, r in ((.20, z+.27, .052), (.08, z+.31, .038), (.31, z+.20, .034)):
        out += dial(r, (x, .733, zz), (0, -1, 0), -125)
    out += [tube([(x, .74, z+.15), (x, .705, z+.155)], .006, BRASS, 6) for x in (.10, .15, .20)]
    # Bench for two: slatted frame, leather pads with a split seam, roll bar behind.
    bz = SEATS[0][2]
    out.append(box(1.06, .40, .035, IRON, .008, (0, -.02, bz-.085)))
    for s in (-1, 1):
        out.append(b42.slab(.515, .39, .05, [(0, 0), (0, .045), (.012, .062), (.035, .070)], LEATHER))
        out[-1].data.transform(Matrix.Translation((s*.265, -.02, bz-.070)) @ Matrix.Rotation(-math.pi/2, 4, "X"))
        out += place(pad(.515, .30, .05, .040, LEATHER, .018), m=Matrix.Translation((s*.265, -.245, bz+.215)) @ Matrix.Rotation(-.16, 4, "X") @ Matrix.Rotation(math.pi, 4, "Z"))
        out += [tube([(s*.265+e, -.19, bz+.002), (s*.265+e, .14, bz+.002)], .0045, OXIDE, 5) for e in (-.12, 0, .12)]
        out += [tube([(s*.44, y, z+.01), (s*.44, y, bz-.10)], .015, BRICK, 7) for y in (-.18, .13)]
        out.append(tube([(s*.50, .17, bz-.05), (s*.535, .15, bz+.12), (s*.535, -.16, bz+.13), (s*.50, -.235, bz+.10)], .013, GREY, 7, smooth=2))
    out.append(tube([(-.42, -.285, z), (-.42, -.295, bz+.12), (-.44, -.335, bz+.40), (-.36, -.35, bz+.45), (.36, -.35, bz+.45), (.44, -.335, bz+.40), (.42, -.295, bz+.12), (.42, -.285, z)], .019, BRICK, 9, smooth=1))
    out.append(tube([(-.43, -.315, bz+.22), (.43, -.315, bz+.22)], .012, GREY, 7))
    # Fuel cell across the frame behind the bench: finned box, two round flasks, hoses with clamps.
    fy, fz = -.455, z+.16
    out.append(box(.30, .17, .27, GREY, .018, (0, fy, fz)))
    out += [box(.31, .008, .24, IRON, .002, (0, fy-.095+.0, fz))]+[box(.012, .19, .22, IRON, .003, (-.12+.04*i, fy-.012, fz+.03)) for i in range(7)]
    for s in (-1, 1):
        c = b43._lathe("Flask", [(-.16, 0), (-.155, .035), (-.13, .070), (-.10, .083), (.10, .083), (.13, .070), (.155, .035), (.16, 0)], CREAM if s < 0 else BRICK, 18, turn=RY, at=(s*.335, fy, fz-.02))
        out.append(c)
        out += [b43._lathe("Strap", [(-.012, .082), (-.012, .089), (.012, .089), (.012, .082)], GREY, 18, turn=RY, at=(s*.335+e, fy, fz-.02)) for e in (-.07, .07)]
        out += [box(.028, .16, .06, IRON, .005, (s*.335+e, fy, z+.03)) for e in (-.07, .07)]
        h = [(s*.335, fy, fz+.06), (s*.335, fy-.01, fz+.14), (s*.24, fy-.01, fz+.20), (s*.10, fy, fz+.19), (s*.08, fy, fz+.12)]
        out.append(tube(h, .015, RUBBER, 8, smooth=2))
        for t in (.06, .94):
            p, d = _along(h, t)
            c = lathe("Clamp", [(-.008, .014), (-.008, .020), (.008, .020), (.008, .014)], BRASS, 10)
            c.data.transform(Matrix.Translation(p) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4())
            out.append(c)
    # Main cable forward under the floor to the dash.
    out += clipped([(.14, fy+.08, z+.05), (.20, -.20, z-.035), (.20, .30, z-.035), (.20, .66, z-.03), (.16, .73, z+.10)], .013, RUBBER, .25, (0, 0, -1), 7, 2)
    # Cargo bed: planks in a steel tray, low rails, drop tailgate, folded pad for a third one.
    y0, y1, bz = -1.17, -.575, .585
    out += [box(.150, y1-y0, .024, WOOD, .005, (-.40+.16*i, (y0+y1)/2, bz-.012-.0015*(i % 2))) for i in range(6)]
    out += [box(.98, .035, .055, OXIDE, .006, (0, y, bz-.05)) for y in (y0+.10, y1-.10)]
    for s in (-1, 1):
        out.append(box(.022, y1-y0, .10, BRICK, .006, (s*.492, (y0+y1)/2, bz+.03)))
        out.append(tube([(s*.492, y1-.02, bz+.06), (s*.492, y1-.03, bz+.24), (s*.492, y1-.08, bz+.27), (s*.492, y0+.08, bz+.27), (s*.492, y0+.03, bz+.24), (s*.492, y0+.02, bz+.06)], .013, GREY, 7))
        out.append(tube([(s*.492, (y0+y1)/2, bz+.07), (s*.492, (y0+y1)/2, bz+.27)], .010, GREY, 6))
        out.append(rivets([((s*.503, y0+.06+.08*i, bz+.055), (s, 0, 0)) for i in range(7)], .008, .006))
    out.append(box(.96, .022, .12, BRICK, .006, (0, y0-.012, bz+.03)))
    out += [box(.05, .05, .03, IRON, .005, (x, y0-.018, bz-.04)) for x in (-.36, .36)]
    p = b42.slab(.44, .40, .05, [(0, 0), (0, .045), (.012, .062), (.03, .068)], CANVAS)
    p.data.transform(Matrix.Translation((SEATS[2][0], SEATS[2][1], SEATS[2][2]-.068)) @ Matrix.Rotation(-math.pi/2, 4, "X"))
    out.append(p)
    # Rear: tow hook and a tail lamp with a guard.
    out.append(tube([(0, -1.12, z-.02), (0, -1.21, z-.03), (0, -1.235, z-.055), (0, -1.225, z-.09), (0, -1.19, z-.095)], .015, GREY, 8, smooth=1))
    out.append(box(.12, .02, .10, IRON, .006, (0, -1.145, z-.02)))
    out.append(to(lathe("Tail lamp", [(-.02, .030), (.02, .030), (.025, .024), (.032, 0)], L_BRICK, 14, turn=RX), (-.30, -1.195, bz+.035), (0, -1, 0)))
    # Jerry can and a roll of canvas tied to the bed.
    out.append(box(.12, .26, .24, GREY, .02, (-.415, -.80, bz+.122)))
    out.append(tube([(-.415, -.87, bz+.24), (-.415, -.86, bz+.275), (-.415, -.74, bz+.275), (-.415, -.73, bz+.24)], .008, IRON, 6))
    out.append(ribbon([(-.345, -.80, bz+.01), (-.350, -.80, bz+.238), (-.36, -.80, bz+.247), (-.47, -.80, bz+.247), (-.480, -.80, bz+.238), (-.484, -.80, bz+.10)], [(1, 0, 0), (1, 0, .6), (.3, 0, 1), (-.3, 0, 1), (-1, 0, .6), (-1, 0, 0)], .030, LEATHER, .004))
    # Front bumper.
    out.append(tube([(-.44, 1.02, z-.02), (-.40, 1.13, z-.04), (-.22, 1.165, z-.05), (.22, 1.165, z-.05), (.40, 1.13, z-.04), (.44, 1.02, z-.02)], .022, GREY, 9, smooth=2))
    return out


def rover_winch():
    o = []
    for s in (-1, 1):
        o.append(box(.020, .15, .16, IRON, .008, (s*.145, 1.12, .54)))
        o += [bolt((s*.155, 1.12+a, .54+b), (s, 0, 0), .009, .008, BRASS) for a in (-.045, .045) for b in (-.05, .05)]
    o.append(b43._lathe("Drum", [(-.135, .065), (-.120, .065), (-.120, .034), (.120, .034), (.120, .065), (.135, .065)], GREY, 20, turn=RY, at=(0, 1.13, .555)))
    o += [b43._lathe("Rope", [(-.112+.224*i/9-.012, .036), (-.112+.224*i/9, .053), (-.112+.224*i/9+.012, .036)], IRON, 14, turn=RY, at=(0, 1.13, .555)) for i in range(10)]
    o.append(b43._lathe("Motor", [(.155, 0), (.155, .045), (.165, .050), (.245, .050), (.255, .040), (.255, 0)], CREAM, 16, turn=RY, at=(0, 1.13, .555)))
    o.append(tube([(-.155, 1.13, .555), (-.185, 1.13, .555), (-.185, 1.13, .635), (-.235, 1.13, .635)], .009, GREY, 6))
    # Rope out over the roller, hook hangs in the bumper.
    o.append(tube([(.03, 1.185, .55), (.03, 1.215, .52), (.03, 1.222, .44)], .006, IRON, 5))
    o.append(tube([(.03, 1.222, .44), (.03, 1.222, .40), (.055, 1.222, .375), (.055, 1.222, .345), (.03, 1.222, .33), (.005, 1.222, .345)], .009, BRASS, 7, smooth=1))
    o.append(box(.30, .16, .016, IRON, .004, (0, 1.10, .467)))
    return o


STEER, STEER_LEAN = Vector((-.24, .57, .905)), math.radians(40)


def rover_steer():
    """Column along its own Z, leaning back to the driver; a wheel with a gap at the top like a yoke."""
    o = [tube([(0, 0, -.27), (0, 0, .06)], .014, GREY, 8), lathe("Boss", [(.04, .020), (.05, .034), (.075, .030), (.08, 0)], BRASS, 14)]
    r = .125
    P = [(r*math.cos(math.radians(a)), r*math.sin(math.radians(a)), .062) for a in range(130, 411, 20)]
    o.append(tube(P, .012, RUBBER, 8))
    o += [move(lathe("End", [(-.018, .010), (-.012, .016), (.012, .016), (.018, .010)], BRASS, 10), *P[k]) for k in (0, -1)]
    o += [tube([(0, 0, .06), (r*math.cos(math.radians(a)), r*math.sin(math.radians(a)), .062)], .008, GREY, 6) for a in (180, 270, 360)]
    o.append(lathe("Collar", [(-.10, .014), (-.10, .026), (-.05, .026), (-.05, .014)], IRON, 12))
    return o


def rover_lamp():
    """Search light in a yoke; its stalk belongs to it, so the whole thing can be turned. Origin: the socket."""
    o = [lathe("Socket", [(-.03, .024), (.05, .024), (.06, .016)], IRON, 12), tube([(0, 0, .0), (.0, 0, .38), (.0, .0, .50)], .013, GREY, 8)]
    o.append(tube([(-.095, 0, .60), (-.095, 0, .54), (-.06, 0, .50), (.06, 0, .50), (.095, 0, .54), (.095, 0, .60)], .009, GREY, 6, smooth=1))
    M = Matrix.Translation((0, 0, .60)) @ Matrix.Rotation(math.radians(-8), 4, "X")
    k = [b43._lathe("Can", [(-.085, 0), (-.085, .030), (-.070, .058), (-.02, .080), (.055, .082), (.060, .090), (.072, .090), (.075, .082), (.062, .076)], BRASS, 22, turn=Matrix.Rotation(-math.pi/2, 3, "X")),
         b43._lathe("Lens", [(.060, .078), (.068, .05), (.072, 0)], "Kryos lens", 20, turn=Matrix.Rotation(-math.pi/2, 3, "X"))]
    k += [tube([(x, .078, -.075+abs(x)*.35), (x, .078, .075-abs(x)*.35)], .0036, IRON, 5) for x in (-.032, 0, .032)]
    k += [to(lathe("Pin", [(-.02, .014), (.016, .014), (.02, 0)], IRON, 8, turn=RX), (s*.09, 0, 0), (s, 0, 0)) for s in (-1, 1)]
    o += place(k, m=M)
    o.append(tube([(0, -.06, .57), (.02, -.05, .46), (.017, -.004, .36), (.017, 0, .10), (.03, -.02, .0)], .0065, RUBBER, 5, smooth=2))
    return o


def rover_snow():
    """Half a century of drift over the left front. Its own node: hide it and the rover is free."""
    out = []
    def bank(u, v):
        a = math.tau*u
        r = 1-v
        k = 1+.22*lump(math.cos(a), math.sin(a), 0, 1.1, 4)
        x, y = -.66+1.12*r*k*math.cos(a), .42+1.55*r*k*math.sin(a)
        # Highest over the left front wheel, a long tail towards the stern.
        z = .68*max(0, 1-r**1.7)**1.9*(1+.30*lump(x, y, 0, 1.5, 6))+.06*max(0, 1-r*r)-.05
        return (x, y, z if v > .001 else -.35)
    o = sheet(bank, 40, 14, SNOW, True)
    bc.weld(o)
    out.append(o)
    out.append(heap((.60, -.98, 0), .52, .45, .20, 8, SNOW, 20, 5))
    out.append(heap((.55, .98, 0), .42, .45, .17, 5, SNOW, 18, 5))
    b = SEATS[0][2]
    out.append(blanket(lambda u, v: ((-.52+.62*u, -.20+.37*v, b+.004), (0, 0, 1)), 14, 10, .085, 3))
    out.append(blanket(lambda u, v: ((-.47+.86*u, -1.14+.54*v, .59), (0, 0, 1)), 18, 14, .11, 5))
    def lid(u, v):
        a = math.pi*(.30+.52*u)
        w = .40-.06*v
        return (Vector((w*math.cos(a), .76+.25*v, .53+(.40-.20*v**1.6)*math.sin(a)**.62)), (math.cos(a)*.5, .2, 1))
    out.append(blanket(lid, 14, 10, .055, 7))
    for x, y, r in ((-.60, -HUB_Y, .34),):
        out.append(blanket(lambda u, v: ((x-.11+.22*u, y+.24-.48*v, HUB_Z+.385-.55*(.48*(v-.5))**2*2), (0, 0, 1)), 8, 10, .06, 9))
    for o in out:
        if sum(p.normal.z*p.area for p in o.data.polygons) < 0:
            o.data.flip_normals()
    return out


def kryos_rover():
    COLD[:] = []
    m = bpy.data.materials[GLASS].copy()
    m.name = "Kryos lens"
    m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*lin("#b9c4c2"), 1)
    m.node_tree.nodes["Principled BSDF"].inputs["Alpha"].default_value = 1
    bc.MATS["Kryos lens"] = m
    parts = [join("Body", rover_body())]
    for name, sx, sy in (("WheelFL", -1, 1), ("WheelFR", 1, 1), ("WheelRL", -1, -1), ("WheelRR", 1, -1)):
        o = wire_wheel(*WHEEL)
        if sx < 0:
            place(o, turn=180)
        at = (sx*HUB_X, sy*HUB_Y, HUB_Z)
        w = join(name, [move(q, *at) for q in o], at)
        parts.append(w)
    # The loose one leans on the bed rail, the empty corner stands on a stack of blocks.
    o = wire_wheel(*WHEEL)
    place(o, m=Matrix.Translation((.745, -.60, WHEEL[0]*math.cos(.24)+.075*math.sin(.24)-.01)) @ Matrix.Rotation(math.radians(9), 4, "Z") @ Matrix.Rotation(-.24, 4, "Y"))
    o += [box(.30, .13, .085, WOOD, .008, (.42, -HUB_Y+e, .042+.087*i), Matrix.Rotation(math.pi/2*(i % 2), 3, "Z")) for i, e in enumerate((0, 0, 0, 0))]
    o += [box(.30, .12, .085, WOOD, .008, (.42, -HUB_Y-.15, .042), Matrix.Rotation(.12, 3, "Z"))]
    # The wheel nuts still lie on the block.
    o += [bolt((.38+.03*i, -HUB_Y-.17+.02*(i % 2), .0845), (0, 0, 1), .011, .014, BRASS) for i in range(4)]
    parts.append(join("LooseWheel", o, (.745, -.60, 0)))
    q = join("Steer", rover_steer())
    q.data.transform(Matrix.Rotation(STEER_LEAN, 4, "X"))
    # The lean stays in the node, so that turning it about its own Z steers.
    q.data.transform(Matrix.Rotation(-STEER_LEAN, 4, "X"))
    q.location, q.rotation_euler = STEER, (STEER_LEAN, 0, 0)
    parts.append(q)
    l = join("Lamp", rover_lamp())
    l.location = (.40, .74, .80)
    parts.append(l)
    parts.append(join("Winch", rover_winch(), (0, 1.13, .555)))
    parts.append(join("Snow", rover_snow()))
    for i, p in enumerate(SEATS):
        parts.append(empty("Seat%d" % i, p))
    parts.append(empty("Hook", (0, -1.235, .42)))
    bpy.context.view_layer.update()
    export("kryos_rover", parts)
    paint(parts)
    name = ROOT/"assets/models/kryos_rover.glb"
    bpy.ops.object.select_all(action="DESELECT")
    for o in parts:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(name), use_selection=True, export_vertex_color="ACTIVE")
    for o in parts:
        if o.type == "MESH":
            P = np.array([o.matrix_world @ v.co for v in o.data.vertices])
            print("  %-10s %6d tris  %s .. %s" % (o.name, len(o.data.loop_triangles), np.round(P.min(0), 3), np.round(P.max(0), 3)))


def paint(parts):
    """Colours, frost and occlusion into the vertices; the materials only carry roughness and metal."""
    dummy = Site("kryos_rover")
    data, points, polys = {}, [], []
    for o in parts:
        if o.type != "MESH":
            continue
        data[o.name] = corners(o)
        V, N, F, _, _ = data[o.name]
        if o.name not in ("Snow", "LooseWheel"):                      # both may vanish: they throw no shade
            polys += (F+len(points)).tolist()
            points += godot(V).tolist()
    tree = BVHTree.FromPolygons(points, polys, all_triangles=True)
    kinds = {}
    for o in parts:
        if o.type != "MESH":
            continue
        V, N, F, slot, names = data[o.name]
        C_, U = weather(V, N, slot, names, False, .8)
        ao = np.maximum(.2, dummy.occlude(godot(V), godot(N), tree, reach=.7, rays=20)) if o.name != "Snow" else np.ones(len(V))
        C_ = C_*(.45+.55*ao)[:, None]
        me = o.data
        for a in list(me.color_attributes):
            me.color_attributes.remove(a)
        a = me.color_attributes.new("Color", "FLOAT_COLOR", "CORNER")
        a.data.foreach_set("color", np.c_[C_, np.ones(len(C_))].astype(np.float32).ravel())
        me.color_attributes.active_color = a
        me.color_attributes.render_color_index = 0
        old = [me.materials[i] for i in range(len(me.materials))]
        index = np.empty(len(me.polygons), int)
        me.polygons.foreach_get("material_index", index)
        use = []
        for m in old:
            b = m.node_tree.nodes["Principled BSDF"]
            key = (round(b.inputs["Roughness"].default_value*4)/4, round(b.inputs["Metallic"].default_value*1.5)/1.5)
            if key not in kinds:
                k = kinds[key] = bpy.data.materials.new("Kryos %s %d" % ("metal" if key[1] > .3 else "paint", round(key[0]*100)))
                k.use_nodes = True
                s = k.node_tree.nodes["Principled BSDF"]
                s.inputs["Roughness"].default_value, s.inputs["Metallic"].default_value = max(.2, key[0]), key[1]
                n = k.node_tree.nodes.new("ShaderNodeVertexColor")
                n.layer_name = "Color"
                k.node_tree.links.new(n.outputs[0], s.inputs["Base Color"])
            if kinds[key] not in use:
                use.append(kinds[key])
            index[index == old.index(m)] = -1-use.index(kinds[key])
        me.materials.clear()
        for k in use:
            me.materials.append(k)
        me.polygons.foreach_set("material_index", (-1-index).tolist())


def aged(ctx, P, N):
    """Weather for the bake: chalked enamel, rust running down from the seams, frost and blown snow. Indoors only the cold corners freeze."""
    kit, names = bp.kit, ctx["names"]
    is_ = lambda *k: np.isin(ctx["ids"], [i for i, n in enumerate(names) if n.rstrip("~") in k])
    big, mid, fine, ao, z = ctx["big"], ctx["mid"], ctx["fine"], ctx["ao"], P[:, 2]
    X, Y = MAIN
    # The room: inside the vault, between the end walls.
    room = (np.abs(P[:, 0]-X) < HALF+.03) & (np.hypot(P[:, 1]-Y, z-FLOOR-C) < R+.02) & (z > FLOOR-.04) if ctx["hut"] else np.zeros(len(P), bool)
    out = ~room
    enamel = is_(*ENAMEL)*out
    iron = is_(GREY, IRON)*out
    # Sun on what looks up.
    sun = np.clip(N[:, 2], 0, 1)*enamel*(.2+.6*big)
    ctx["color"] += (np.array(PALE)-ctx["color"])*(sun*.45)[:, None]
    ctx["rough"] += sun*.2
    # Rust: blisters, and runs that follow gravity.
    run = kit.fbm(P*[1, 1, .09], 9, 71, 4)
    blot = kit.fbm(P, 2.6, 72, 5)
    pit = kit.fbm(P, 31, 73, 3)
    rust = np.clip(kit.smooth(.56, .66, blot*.62+pit*.38)+kit.smooth(.60, .74, run)*(1-np.abs(N[:, 2]))*.6*kit.smooth(.35, .6, blot)+kit.smooth(.75, .35, ao)*kit.smooth(.42, .6, mid)*.7, 0, 1)
    rust *= enamel*.9+iron*.75
    ruddy = np.array(kit.lin("#7a4122"))*(.45+1.1*pit)[:, None]+np.array(kit.lin("#a85f2a"))*(.35*mid)[:, None]
    ctx["color"] += (ruddy-ctx["color"])*rust[:, None]
    ctx["rough"] += (.9-ctx["rough"])*rust
    ctx["metal"] *= 1-rust
    ctx["height"] += rust*(pit-.35)*.0035
    s = is_(WOOD)
    if s.any():
        grain = np.minimum(kit.fbm(P[s]*[1, .05, 1], 46, 65, 3), np.minimum(kit.fbm(P[s]*[1, 1, .05], 46, 66, 3), kit.fbm(P[s]*[.05, 1, 1], 46, 67, 3)))
        ctx["color"][s] *= (.55+1.0*grain)[:, None]
        ctx["height"][s] += grain*.003
    s = is_(CANVAS, WOOL)
    if s.any():
        ctx["height"][s] += np.abs(kit.fbm(P[s], 7, 68, 4)-.5)*.018
    s = is_(L_FLOOR)
    if s.any():         # boots kept the middle bright
        w = np.exp(-((P[s, 1]-Y+.15)/.75)**2)*(np.abs(z[s]-FLOOR) < .01)
        ctx["color"][s] *= (1+.45*w*(.4+mid[s]))[:, None]
        ctx["rough"][s] -= .15*w
    s = is_(SNOW)
    if s.any():
        rip = kit.fbm(P[s]*[1, .35, 1.6], 7, 61, 4)
        ctx["height"][s] += rip*.012+fine[s]*.002
        hollow = np.clip((.55-rip)*.9+kit.smooth(.8, .4, ao[s])*.5, 0, 1)
        ctx["color"][s] += (np.array(kit.lin("#a9c8dc"))-ctx["color"][s])*(hollow*.55)[:, None]
    # Frost: outdoors from the windward side and on ledges, indoors round the cold spots.
    f = kit.smooth(.62, .86, N@np.array(WIND)*.34+np.maximum(0, N[:, 2])*.30+big*.45+mid*.34+.20*kit.smooth(1.0, .0, z)-.05)*.85*out*(1. if ctx["hut"] else .55)
    f = np.where(enamel > 0, f*.75, f)
    for p, q, k in (COLD if ctx["hut"] else ()):
        d = np.linalg.norm(P-np.array(p), axis=1)/q
        f = np.maximum(f, room*k*(1-kit.smooth(.40, 1.05, d+(mid-.5)*1.1+(big-.5)*.7)))
    f *= ~is_(SNOW, OCHRE, TEAL)
    ctx["color"] += (np.array(kit.lin("#dfe9f0"))*(.86+.22*fine)[:, None]-ctx["color"])*f[:, None]
    ctx["rough"] += (.84-ctx["rough"])*f
    ctx["metal"] *= 1-f
    ctx["height"] += f*(.0015+.002*fine)
    ctx["chips"] *= 1-f
    ctx["grime"] *= 1-f


def cold_spots():
    w = Vector((*MAIN, FLOOR))
    COLD[:] = [(tuple(w+Vector((WINDOW[0], 1.95, WINDOW[1]))), .74, 1.), (tuple(w+Vector((-HALF, *HATCH[:2]))), .92, 1.), (tuple(w+Vector((-2.6, 1.7, .1))), .9, .8), (tuple(w+Vector((2.7, 1.7, .1))), .8, .7),
               (tuple(w+Vector((DOOR_U, -2.2, 0))), 1.05, .85), (tuple(w+Vector((-2.7, -1.6, 2.2))), .9, .7), *[(tuple(w+Vector((u, -1.95, z))), .42, .8) for u, z, r in LAMPLIGHT], (tuple(w+Vector((2.7, -1.6, .2))), .8, .7), (tuple(w+Vector((.4, 1.9, .1))), 1.0, .75)]


def bake(part):
    """assets/source/parts/<part>.glb -> one painted atlas."""
    hut = part == "kryos_hut"
    cold_spots()
    bp.RECIPES.update(PALETTE)
    for name in (BRICK, OXIDE, CREAM):
        bp.RECIPES[name] = dict(PALETTE[name], under="#6b4632", under_metal=.15, chips=.7)
    bp.REACH[part] = (.7, .014) if hut else (.35, .008)
    bp.EXTRA[part] = lambda ctx, P, N: aged({**ctx, "hut": hut}, P, N)
    bp.bake(part, 4096 if hut else 2048, bp.MODELS/"sites" if hut else bp.MODELS, 12 if hut else 24)


def setup():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bp.RECIPES.update(PALETTE)
    b42.materials()
    for name, c, a, glow in ((GLASS, "#a9c9d2", .24, 0), (BULB, "#ffb066", 1, 4), (LIT, "#ffc277", 1, 1)):
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        b = m.node_tree.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value = (*kit.lin(c), 1)
        b.inputs["Roughness"].default_value, b.inputs["Alpha"].default_value = .1, a
        if glow:
            b.inputs["Emission Color"].default_value, b.inputs["Emission Strength"].default_value = (*kit.lin(c), 1), glow
        bc.MATS[name] = m


if __name__ == "__main__":
    if "--bake" in sys.argv:
        for part in [a for a in sys.argv[1:] if not a.startswith("-")] or ["kryos_hut", "kryos_rover"]:
            bake(part)
        sys.exit()
    if "--check" in sys.argv:
        walk()
        sys.exit()
    for part in [a for a in sys.argv[1:] if not a.startswith("-")] or ["kryos_hut", "kryos_rover"]:
        setup()
        globals()[part]()
