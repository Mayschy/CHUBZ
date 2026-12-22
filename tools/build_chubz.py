"""Chubz v0.0.34: a round tin suit, a glass dome and telescopic arms.

    python3 tools/build_chubz.py [--size 2048] [--render out.png]     (pip install bpy)
Blender -Y is the face; the GLB comes out facing +Z in Godot. Parts that move
are separate nodes with their origin on the joint: see scripts/chubz/chubz.gd.
"""
import math
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
import numpy as np
from mathutils import Matrix, Vector
from scipy.interpolate import PchipInterpolator
import bake_kit as kit
import bake_parts as parts

ROOT = Path(__file__).resolve().parents[1]
SIZE = int(sys.argv[sys.argv.index("--size")+1]) if "--size" in sys.argv else 2048
bpy.ops.wm.read_factory_settings(use_empty=True)

RECIPES = {
    "Teal": dict(color="#45b8a8", rough=.40, chips=.85, grime=.72, tone=.2),
    "TealDark": dict(color="#23807f", rough=.42, chips=.6, grime=.7, tone=.2),
    "Mint": dict(color="#8fdcc8", rough=.40, chips=.5, grime=.55),
    "Hull": dict(color="#7389a8", rough=.42, metal=.35, chips=.6, grime=.8),
    "Amber": dict(color="#ffa61c", rough=.36, chips=.62, grime=.62, tone=.16),
    "Orange": dict(color="#e95f24", rough=.40, chips=.72, grime=.72, tone=.2),
    "Ivory": dict(color="#f4ead6", rough=.38, chips=.45, grime=.6),
    "Pink": dict(color="#ff5fb8", rough=.4, chips=.2, grime=.3),
    "Steel": dict(color="#b8c1c4", rough=.34, metal=.9, kind="metal", grime=.75),
    "Gun": dict(color="#3b444c", rough=.42, metal=.7, kind="metal", chips=.5, grime=.5),
    "Print": dict(color="#f6eedd", rough=.42, grime=.25, tone=.05),
    "Ink": dict(color="#1a2129", rough=.55, grime=.3),
    "Rubber": dict(color="#272c33", rough=.78, kind="rubber", grime=.4),
}
KEEP = ("Skin", "Glass", "Glow", "Lamp", "Screen")
MATS = {}


def mat(name):
    if name not in MATS:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        b = m.node_tree.nodes.get("Principled BSDF")
        if name in RECIPES:
            r = RECIPES[name]
            b.inputs["Base Color"].default_value = (*kit.lin(r["color"]), 1)
            b.inputs["Roughness"].default_value = r["rough"]
            b.inputs["Metallic"].default_value = r.get("metal", 0)
        elif name == "Skin":
            b.inputs["Base Color"].default_value = (*kit.lin("#ffab14"), 1)
            b.inputs["Roughness"].default_value = .36
        elif name == "Glass":
            b.inputs["Base Color"].default_value = (*kit.lin("#cfeef2"), 1)
            b.inputs["Roughness"].default_value = .03
            b.inputs["Alpha"].default_value = .1
            m.surface_render_method = "BLENDED"
        else:
            c = {"Glow": "#b8ff5a", "Lamp": "#ffb43a", "Screen": "#10323a"}[name]
            b.inputs["Base Color"].default_value = (*kit.lin(c), 1)
            b.inputs["Emission Color"].default_value = (*kit.lin(c), 1)
            b.inputs["Emission Strength"].default_value = 1.6
        MATS[name] = m
    return MATS[name]


def mesh(name, verts, faces, material, smooth=True):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], faces)
    me.materials.append(mat(material))
    me.validate()
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    if smooth:
        me.polygons.foreach_set("use_smooth", [True]*len(me.polygons))
    return o


def curve(points, n=40):
    """Rounded profile through (z, r) points."""
    p = np.array(points, float)
    s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(p, axis=0).T))])
    t = np.linspace(0, s[-1], n)
    return np.stack([PchipInterpolator(s, p[:, 0])(t), np.maximum(0, PchipInterpolator(s, p[:, 1])(t))], 1)


def lathe(name, profile, material, n=64, squash=1.0, at=(0, 0, 0), turn=None):
    """Surface of revolution about +Z; profile rows (z, r) from bottom to top."""
    verts, faces = [], []
    for z, r in profile:
        for i in range(n):
            a = math.tau*i/n
            verts.append((r*math.sin(a), -r*math.cos(a)*squash, z))
    m = len(profile)
    for j in range(m-1):
        for i in range(n):
            k = (i+1) % n
            faces.append((j*n+i, j*n+k, (j+1)*n+k, (j+1)*n+i))
    o = mesh(name, verts, faces, material)
    o.data.validate()
    weld(o)
    if turn is not None:
        o.data.transform(turn.to_4x4())
    o.data.transform(Matrix.Translation(at))
    return o


def weld(o):
    import bmesh
    b = bmesh.new()
    b.from_mesh(o.data)
    bmesh.ops.remove_doubles(b, verts=b.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(b, faces=b.faces)
    b.to_mesh(o.data)
    b.free()


def band(z0, z1, r, edge=.008, step=2):
    """Profile of a ring with rounded edges (z0..z1, outer radius r)."""
    rows = [(z0, r-edge*2.4)]
    for i in range(step+1):
        a = math.pi/2*i/step
        rows.append((z0+edge*(1-math.sin(a)), r-edge*(1-math.sin(a)) if i else r-edge))
    for i in range(step+1):
        a = math.pi/2*i/step
        rows.append((z1-edge*(1-math.cos(a)) if i else z1-edge, r-edge*(1-math.cos(a))))
    rows.append((z1, r-edge*2.4))
    rows[1] = (z0, r-edge)
    return rows


# ---------------------------------------------------------------- the barrel
BODY = [(.170, 0), (.172, .22), (.19, .33), (.23, .415), (.30, .478), (.40, .523), (.50, .543), (.60, .544),
        (.70, .533), (.80, .511), (.87, .492), (.90, .482)]
_p = np.array(BODY)[2:]
_R = PchipInterpolator(_p[:, 0], _p[:, 1])
_D = _R.derivative()


def wrap(o, theta, z, lift=0.0, tilt=0.0):
    """Bend a flat detail (x right, z up, -y out) onto the barrel."""
    base = float(_R(z))
    ct, st = math.cos(tilt), math.sin(tilt)
    for v in o.data.vertices:
        x, d, h = v.co.x, -v.co.y+lift, v.co.z
        x, h = x*ct-h*st, x*st+h*ct
        zz = min(.90, max(.19, z+h))
        r, s = float(_R(zz)), float(_D(zz))
        q = math.hypot(1, s)
        a = theta+x/base
        rr = r+d/q
        v.co = (rr*math.sin(a), -rr*math.cos(a), z+h-d*s/q)
    return o


def plate(name, w, h, corner, layers, material, inner=3):
    """Rounded plate. layers: (inset, depth) from the rim in; then a flat fan."""
    corner = min(corner, w/2-1e-4, h/2-1e-4)
    small = max(w, h) < .07
    bend, run = (2, 1) if small else (4, 4)
    inner = 1 if small else inner

    def loop(inset):
        c = max(.0005, corner-inset)
        hw, hh = w/2-inset-c, h/2-inset-c
        pts = []
        for q, (sx, sz) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
            for i in range(bend+1):
                a = math.pi/2*(q+i/bend)
                pts.append((sx*hw+c*math.cos(a), sz*hh+c*math.sin(a)))
            nx, nz = ((-hw, hh+c), (-hw-c, -hh), (hw, -hh-c), (hw+c, hh))[q]
            x, z = pts[-1]
            for i in range(1, run):
                pts.append((x+(nx-x)*i/run, z+(nz-z)*i/run))
        return pts
    rows = [[(x, -d, z) for x, z in loop(i)] for i, d in layers]
    last = rows[-1]
    for k in range(1, inner):
        f = 1-k/inner
        rows.append([(x*f, y, z*f) for x, y, z in last])
    n = len(last)
    verts = [v for r in rows for v in r]+[(0, last[0][1], 0)]
    faces = []
    for j in range(len(rows)-1):
        for i in range(n):
            k = (i+1) % n
            faces.append((j*n+i, j*n+k, (j+1)*n+k, (j+1)*n+i))
    top = (len(rows)-1)*n
    faces += [(top+i, top+(i+1) % n, len(verts)-1) for i in range(n)]
    o = mesh(name, verts, faces, material)
    weld(o)
    return o


def pad(name, w, h, corner, depth, material, edge=.006, inner=3):
    return plate(name, w, h, corner, [(0, -.012), (0, depth-edge), (edge*.3, depth-edge*.3), (edge, depth)], material, inner)


def frame(name, w, h, corner, width, depth, sunk, material):
    e = .005
    return plate(name, w, h, corner, [(0, -.012), (0, depth-e), (e*.3, depth-e*.3), (e, depth), (width-e, depth),
                                      (width-e*.3, depth-e*.3), (width, depth-e), (width, sunk)], material)


def knob(name, r, depth, material, n=24, edge=.004):
    """Short cylinder facing -Y."""
    return lathe(name, [(-.012, r), (depth-edge, r), (depth-edge*.3, r-edge*.3), (depth, r-edge), (depth, 0)], material, n,
                 turn=Matrix.Rotation(math.pi/2, 3, "X"))


def hexbolt(name, r, depth, material):
    return lathe(name, [(-.01, r), (depth*.75, r), (depth, r*.72), (depth, 0)], material, 6, turn=Matrix.Rotation(math.pi/2, 3, "X"))


def move(o, x=0, y=0, z=0):
    o.data.transform(Matrix.Translation((x, y, z)))
    return o


def label(text, size, depth, material):
    """Raised lettering in the plate frame."""
    c = bpy.data.curves.new("t", "FONT")
    c.body = text
    c.size = size
    c.align_x = "CENTER"
    c.align_y = "CENTER"
    c.extrude = depth
    c.resolution_u = 3
    o = bpy.data.objects.new("t", c)
    bpy.context.collection.objects.link(o)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
    bpy.data.objects.remove(o)
    me.transform(Matrix.Rotation(math.pi/2, 4, "X"))
    me.materials.clear()
    me.materials.append(mat(material))
    o = bpy.data.objects.new("Label", me)
    bpy.context.collection.objects.link(o)
    return o


def join(name, objects, origin=(0, 0, 0)):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    if len(objects) > 1:
        bpy.ops.object.join()
    o = bpy.context.object
    o.name = o.data.name = name
    o.data.transform(Matrix.Translation(-Vector(origin)))
    o.location = origin
    # Flat faces stay flat next to rounded edges.
    o.data.set_sharp_from_angle(angle=math.radians(42))
    return o


def body():
    p = []
    split = .268
    prof = curve(BODY, 44)
    low = [q for q in prof if q[0] < split]+[(split, float(_R(split)))]
    top = [(split, float(_R(split)))]+[q for q in prof if q[0] > split]
    p.append(lathe("Keel", low, "Hull", 72))
    p.append(lathe("Barrel", top, "Teal", 72))
    p.append(lathe("Belt", band(split-.014, split+.014, float(_R(split))+.011, .006), "Gun", 72))
    # Neck: rubber bellows, orange pressure ring, steel seat of the dome.
    p.append(lathe("Bellows", band(.872, .900, .508, .008), "Rubber", 72))
    p.append(lathe("Collar", band(.892, .950, .553, .017, 4), "Orange", 72))
    p.append(lathe("Seat", band(.944, .968, .541, .007), "Steel", 72))
    p.append(lathe("Seal", band(.962, .985, .531, .007), "Rubber", 72))
    p.append(lathe("Neck floor", [(.962, .50), (.972, .44), (.972, 0)], "Ink", 64))
    for i in range(16):
        a = math.tau*(i+.5)/16
        b = hexbolt("Collar bolt", .0125, .008, "Steel")
        move(b, 0, -.553, .921)
        b.data.transform(Matrix.Rotation(a, 4, "Z"))
        p.append(b)
    for a in (-.62, .62):
        q = pad("Clamp", .10, .044, .012, .016, "Ivory")
        for v in q.data.vertices:
            t = a+v.co.x/.553
            r = .553-v.co.y
            v.co = (r*math.sin(t), -r*math.cos(t), v.co.z+.921)
        p.append(q)
    # Vertical service seams with real covers.
    for a in (-.62, .62, 2.35, -2.35):
        for z in (.36, .82):
            p.append(wrap(hexbolt("Bolt", .015, .009, "Steel"), a, z))
    # Porthole gauge on the belly: the dial itself is a separate node.
    c = .505
    face = Matrix.Rotation(math.pi/2, 3, "X")
    seat = float(_R(c))
    ring = [(-.05, .206), (.030, .206), (.040, .200), (.044, .190), (.044, .172), (.038, .163), (.012, .160), (.012, .0)]
    p.append(lathe("Gauge ring", ring[:6], "Orange", 72, turn=face, at=(0, -seat, c)))
    p.append(lathe("Gauge well", [(.038, .163), (.004, .158), (.004, 0)], "Ink", 72, turn=face, at=(0, -seat, c)))
    p.append(lathe("Gauge glow", [(.018, .148), (.026, .145), (.026, .131), (.018, .128)], "Glow", 72, turn=face, at=(0, -seat, c)))
    p.append(lathe("Gauge lip", [(.036, .165), (.042, .161), (.042, .153), (.034, .150)], "Steel", 72, turn=face, at=(0, -seat, c)))
    for i in range(8):
        a = math.tau*(i+.5)/8
        p.append(move(hexbolt("Gauge bolt", .010, .006, "Steel"), .186*math.sin(a), -seat-.044, c+.186*math.cos(a)))
    # Status strip, CHUBZ mark: three slanted bars.
    p.append(wrap(frame("Strip", .215, .056, .016, .010, .017, .006, "Ink"), 0, .775))
    p.append(wrap(pad("Strip lamp", .052, .024, .006, .012, "Lamp"), -.115, .775))
    p.append(wrap(pad("Strip lamp", .052, .024, .006, .012, "Glow"), -.006, .775))
    p.append(wrap(pad("Strip lamp", .052, .024, .006, .012, "Orange"), .103, .775))
    for i in range(3):
        p.append(wrap(pad("Mark", .016, .058, .005, .007, "Amber", .003), -.80+i*.052, .37, 0, -.42))
    # Left: valve, thumb switch, breaker and hatch. Right: the scope.
    p.append(wrap(pad("Panel", .150, .200, .030, .010, "TealDark", .006, 4), -.66, .655))
    for x, z, r, m in ((-.035, .045, .031, "Orange"), (.036, .045, .020, "Amber")):
        p.append(wrap(knob("Base", r*1.32, .018, "Gun"), -.66+x/.54, .655+z))
        p.append(wrap(knob("Knob", r, .034, m, 28, .008), -.66+x/.54, .655+z))
    p.append(wrap(frame("Slot", .046, .088, .014, .009, .018, .010, "Gun"), -.66-.035/.54, .655-.048))
    p.append(wrap(pad("Lever", .022, .036, .008, .032, "Ivory"), -.66-.035/.54, .655-.030))
    for i in range(3):
        p.append(wrap(pad("Key", .040, .017, .005, .018, "Mint" if i else "Pink", .004), -.66+.036/.54, .655-.018-i*.026))
    p.append(wrap(plate("Scope", .150, .262, .075, [(0, -.012), (0, .018), (.003, .024), (.009, .027), (.018, .027), (.023, .024), (.025, .014)], "Ivory", 4), .70, .625))
    p.append(wrap(plate("Scope glass", .104, .216, .052, [(0, .008), (.0, .0185), (.004, .0205)], "Screen", 5), .70, .625))
    for i in range(3):
        p.append(wrap(pad("Tick", .010, .010, .004, .010, "Orange" if i == 1 else "Ivory", .002), .70+.098/.54, .69-i*.045))
    p.append(wrap(pad("Socket", .070, .046, .014, .016, "Orange"), .52, .345))
    for i in (-1, 1):
        p.append(wrap(pad("Socket pin", .016, .026, .006, .018, "Ink", .002), .52+i*.021/.53, .345))
    for k, s in enumerate((.026, .020)):
        p.append(wrap(lathe("Badge", [(-.004, s), (.010, s), (.012, s*.8), (.012, s*.45), (.008, s*.42)], "Pink", 24,
                            turn=Matrix.Rotation(math.pi/2, 3, "X")), .92, .375+k*.043))
    p.append(wrap(label("C-34", .058, .002, "Print"), -.80, .800, .002))
    p.append(wrap(label("CHUBZ", .050, .002, "Print"), .84, .806, .002))
    # Sides: arm sockets.
    for s in (-1, 1):
        t = Matrix.Rotation(s*math.pi/2, 3, "Y")
        p.append(lathe("Socket ring", [(-.07, .150), (.012, .150), (.022, .143), (.022, .118), (.0, .110)], "Orange", 48, turn=t, at=(s*.505, 0, .775)))
        p.append(lathe("Socket", [(.004, .114), (.012, .10), (.012, 0)], "Rubber", 32, turn=t, at=(s*.505, 0, .775)))
        # Headset pod carrying the aerial.
        p.append(lathe("Pod", [(-.05, .108), (.030, .108), (.044, .100), (.050, .088), (.050, .0)], "Mint", 48, turn=t, at=(s*.528, 0, 1.055)))
        p.append(lathe("Pod ring", [(.040, .082), (.058, .080), (.062, .074), (.062, .058), (.054, .053), (.05, 0)], "Gun", 40, turn=t, at=(s*.528, 0, 1.055)))
        p.append(lathe("Pod cap", [(.05, .046), (.070, .044), (.078, .036), (.080, 0)], "Amber", 32, turn=t, at=(s*.528, 0, 1.055)))
        arm = pad("Pod stay", .10, .15, .02, .038, "Teal", .009)
        arm.data.transform(Matrix.Rotation(s*math.pi/2, 4, "Z"))
        p.append(move(arm, s*.524, 0, .985))
        p.append(lathe("Aerial base", [(0, .030), (.045, .028), (.052, .020), (.075, .018), (.078, 0)], "Orange", 24, at=(s*.566, 0, 1.135)))
    # Back: service hatch behind the jetpack mount.
    back = math.pi
    p.append(wrap(pad("Hatch", .46, .43, .06, .030, "TealDark", .010, 6), back, .60))
    p.append(wrap(pad("Hatch lid", .34, .26, .04, .044, "Ivory", .008, 6), back, .625))
    for i in range(5):
        p.append(wrap(pad("Louvre", .24, .018, .007, .050, "Ink", .003, 3), back, .545+i*.034))
    for x in (-.20, .20):
        for z in (.42, .78):
            p.append(wrap(hexbolt("Bolt", .013, .036, "Steel"), back+x/.54, z))
    p.append(wrap(pad("Handle", .16, .028, .012, .058, "Orange", .008), back, .748))
    for a in (1.95, -1.95):
        p.append(wrap(pad("Grille", .13, .22, .03, .012, "TealDark", .006, 4), a, .60))
        for i in range(5):
            p.append(wrap(pad("Slit", .086, .016, .007, .015, "Ink", .003), a, .525+i*.037))
    return join("Body", p)


def head():
    prof = curve([(-.02, .385), (.06, .418), (.16, .424), (.26, .402), (.35, .345), (.42, .255), (.462, .15), (.478, .06), (.48, 0)], 28)
    o = lathe("Head", prof, "Skin", 48, .95)
    return join("Head", [move(o, 0, 0, .975)], (0, 0, .975))


def dome():
    prof = curve([(.965, .512), (1.06, .531), (1.18, .528), (1.30, .487), (1.41, .408), (1.50, .285), (1.55, .15), (1.565, .05), (1.567, 0)], 24)
    return join("Glass", [lathe("Glass", prof[:], "Glass", 48)])


def dial(c=.505):
    seat = float(_R(c))
    t = Matrix.Rotation(math.pi/2, 3, "X")
    p = [lathe("Rotor", [(.0, .122), (.020, .122), (.026, .116), (.026, .100), (.018, .094), (.018, .070), (.030, .066), (.034, .058), (.034, .036), (.046, .032), (.050, .024), (.050, 0)], "Steel", 48, turn=t)]
    for i in range(12):
        b = pad("Vane", .010, .050, .004, .032, "Gun", .003)
        b.data.transform(Matrix.Rotation(.5, 4, "Y") @ Matrix.Translation((0, 0, 0)))
        a = math.tau*i/12
        b.data.transform(Matrix.Rotation(a, 4, "Y") @ Matrix.Translation((0, 0, .094)))
        p.append(b)
    n = pad("Needle", .012, .088, .005, .040, "Orange", .003)
    p.append(move(n, 0, 0, .066))
    return join("Dial", [move(o, 0, -seat, c) for o in p], (0, -seat, c))


def aerial(s):
    x = s*.566
    rod = lathe("Rod", [(0, .0085), (.17, .0085), (.172, .013), (.192, .013), (.194, .007), (.325, .006), (.325, 0)], "Steel", 12, at=(x, 0, 1.205))
    t = Matrix.Rotation(math.pi/2, 3, "X")
    cup = lathe("Cup", [(-.030, .02), (-.026, .046), (-.010, .064), (.012, .064), (.022, .056), (.024, .036), (.018, .030), (.018, 0)], "Ivory", 32, turn=t, at=(x, 0, 1.575))
    core = lathe("Core", curve([(.012, .032), (.030, .027), (.040, .014), (.042, 0)], 8), "Lamp", 20, turn=t, at=(x, 0, 1.575))
    return join("Aerial_"+"LR"[s > 0], [rod, cup, core], (x, 0, 1.21))


# ------------------------------------------------- limbs, built around origin
def shoulder():
    p = [lathe("Ball", curve([(-.150, .118), (-.10, .134), (-.02, .142), (.06, .125), (.115, .075), (.135, .02), (.136, 0)], 22), "Amber", 48)]
    p.append(lathe("Mouth", [(-.162, .10), (-.164, .117), (-.152, .124), (-.138, .124), (-.132, .118)], "Orange", 48))
    p.append(lathe("Bore", [(-.150, .0), (-.150, .10), (-.163, .102)], "Ink", 32))
    b = pad("Patch", .095, .075, .016, .010, "Orange", .005, 4)
    for v in b.data.vertices:
        a = v.co.x/.138
        r = .1365-v.co.y
        v.co = (r*math.sin(a), -r*math.cos(a), v.co.z-.055)
    p.append(b)
    for x in (-.034, .034):
        h = hexbolt("Bolt", .007, .013, "Steel")
        a = x/.138
        h.data.transform(Matrix.Translation((.1365*math.sin(a), -.1365*math.cos(a), -.055)))
        p.append(h)
    return join("Shoulder", p)


def forearm():
    """Cuff that rides on the wrist (origin); opens toward the shoulder (+Z)."""
    p = [lathe("Cuff", curve([(.000, .108), (.05, .124), (.12, .135), (.19, .133), (.215, .128)], 16), "Teal", 48)]
    p.append(lathe("Cuff lip", band(.205, .228, .139, .006), "Orange", 48))
    p.append(lathe("Cuff bore", [(.226, .118), (.17, .108), (.17, 0)], "Ink", 32))
    p.append(lathe("Wrist ring", band(-.018, .022, .124, .009, 3), "Orange", 48))
    p.append(lathe("Wrist seal", band(-.034, -.012, .098, .006), "Rubber", 40))
    p.append(lathe("Wrist end", [(-.036, 0), (-.036, .06), (-.03, .09)], "Gun", 32))
    b = pad("Cuff plate", .085, .10, .018, .010, "Orange", .005, 4)
    for v in b.data.vertices:
        a = v.co.x/.13
        r = .1295+(v.co.z*.05)-v.co.y
        v.co = (r*math.sin(a), -r*math.cos(a), v.co.z+.115)
    p.append(b)
    for i in range(2):
        s = pad("Cuff slit", .05, .012, .005, .014, "Ink", .003)
        for v in s.data.vertices:
            a = v.co.x/.13
            r = .1295-v.co.y
            v.co = (r*math.sin(a), -r*math.cos(a), v.co.z+.098+i*.034)
        p.append(s)
    return join("Fore", p)


def palm():
    p = [lathe("Palm", curve([(-.085, 0), (-.084, .058), (-.070, .076), (-.040, .080), (-.02, .070), (-.018, .02)], 16), "Gun", 32, .72)]
    b = pad("Back plate", .092, .056, .016, .008, "Ivory", .005)
    p.append(move(b, 0, -.0535, -.052))
    p.append(lathe("Wrist stub", [(-.05, .045), (0, .045)], "Steel", 24))
    for x in (-.048, 0, .048):
        p.append(lathe("Knuckle", [(-.021, .0), (-.021, .021), (.021, .021), (.021, 0)], "Steel", 16,
                       turn=Matrix.Rotation(math.pi/2, 3, "Y"), at=(x, 0, -.090)))
    g = pad("Grip pad", .10, .05, .015, .008, "Rubber", .005)
    g.data.transform(Matrix.Rotation(math.pi, 4, "Z"))
    p.append(move(g, 0, .0535, -.052))
    return join("Palm", p)


def finger():
    a = [lathe("A", curve([(-.066, .012), (-.064, .019), (-.03, .021), (-.004, .022), (.012, .014), (.014, 0)], 10), "Steel", 16)]
    a.append(lathe("A ring", band(-.050, -.034, .0245, .003), "Orange", 16))
    a.append(lathe("Joint", [(-.0235, 0), (-.0235, .017), (.0235, .017), (.0235, 0)], "Gun", 14, turn=Matrix.Rotation(math.pi/2, 3, "Y"), at=(0, 0, -.066)))
    b = [lathe("B", curve([(-.066, 0), (-.064, .012), (-.050, .021), (-.022, .0235), (-.004, .019), (.006, 0)], 12), "Rubber", 18)]
    b.append(lathe("B ring", band(-.016, -.006, .0245, .003), "Steel", 16))
    return [join("FingerA", a), join("FingerB", b)]


def tube():
    """Telescopic boom, unit length along -Z (stretched at runtime), with the coiled lead."""
    p = [lathe("Boom", [(0, .062), (-.36, .062), (-.36, .049), (-.70, .049), (-.70, .037), (-1, .037)][::-1], "Steel", 28)]
    verts, faces = [], []
    turns, n, m = 11, 11*14, 7
    for i in range(n+1):
        t = i/n
        a = t*turns*math.tau
        r = .079-.017*t
        c = Vector((r*math.cos(a), r*math.sin(a), -t))
        out = Vector((math.cos(a), math.sin(a), 0))
        for j in range(m):
            b = math.tau*j/m
            q = c+out*(.0085*math.cos(b))
            verts.append((q.x, q.y, q.z+.013*math.sin(b)))
            if i:
                k = (j+1) % m
                faces.append(((i-1)*m+j, (i-1)*m+k, i*m+k, i*m+j))
    p.append(mesh("Coil", verts, faces, "Orange"))
    return join("Boom", p)


def collar():
    return join("Clamp", [lathe("Clamp", band(-.020, .020, .071, .006), "Gun", 28), lathe("Clamp stripe", band(-.007, .007, .074, .003), "Amber", 28)])


def foot():
    """Ringed stub with a rubber sole; origin on the ankle, sole at -.15."""
    p = [lathe("Shin", curve([(-.03, .150), (.02, .148), (.10, .135), (.15, .12)], 8), "Orange", 40)]
    # Bellows reach up into the hull, so a jump never shows an open end.
    p.append(lathe("Hip", [(.10, .112)]+[(.12+i*.0125, .112 if i % 2 else .094) for i in range(17)]+[(.33, .08), (.332, 0)], "Rubber", 32))
    for z in (-.008, .028, .064):
        p.append(lathe("Shin ring", band(z-.008, z+.008, .158-.10*max(0, z), .005), "Gun", 40))
    p.append(lathe("Shoe", curve([(-.118, .165), (-.10, .176), (-.065, .173), (-.035, .158), (-.026, .135)], 12), "Orange", 48))
    p.append(lathe("Shoe trim", band(-.052, -.036, .172, .005), "Amber", 48))
    p.append(lathe("Sole", band(-.150, -.108, .184, .010, 3), "Rubber", 48))
    p.append(lathe("Sole cap", [(-.149, 0), (-.149, .165)], "Rubber", 32))
    o = join("Foot", p)
    # A hint of a toe, so a step reads from the side.
    for v in o.data.vertices:
        if v.co.z < -.02 and v.co.y < 0:
            v.co.y *= 1.17
    return o


def spot(o, name, at, scale=(1, 1, 1)):
    q = bpy.data.objects.new(name, o.data)
    bpy.context.collection.objects.link(q)
    q.location = at
    q.scale = scale
    return q


def seams(ctx):
    """Panel lines and rivets pressed into the barrel paint, plus drips."""
    P, h = ctx["P"], ctx["height"]
    pick = np.isin(ctx["ids"], [ctx["names"].index(k) for k in ("Teal", "Hull") if k in ctx["names"]])
    r = np.hypot(P[:, 0], P[:, 1])
    zz = P[:, 2]
    on = pick & (r > .30) & (zz > .16) & (zz < .91) & (np.abs(r-_R(np.clip(zz, .19, .9))) < .004)
    a = np.arctan2(P[:, 0], -P[:, 1])
    groove = np.zeros(len(P))
    for c in (-.40, .40, 1.05, -1.05, 1.60+.62, -1.60-.62):
        groove = np.maximum(groove, 1-kit.smooth(.0030, .0074, np.abs(a-c)*r))
    for z in (.345, .845):
        groove = np.maximum(groove, 1-kit.smooth(.0028, .0070, np.abs(zz-z)))
    dome = kit.rivets(a, zz, r, 40, (.320, .862), .0058)
    groove *= on
    dome *= on
    h -= groove*.0034
    h += dome*.0030
    ctx["color"][:] *= (1-groove*.62)[:, None]
    ctx["rough"] += groove*.2
    ctx["edge"][:] = np.maximum(ctx["edge"], on*np.clip((1-np.abs(groove-.35)*3.2), 0, 1)*.8*(ctx["mid"] > .5))
    ctx["edge"][:] = np.maximum(ctx["edge"], dome*.7)


def publish(name, maps):
    """Write the atlas next to the part textures; the GLB only names it."""
    folder = ROOT/"assets/textures/chubz"
    folder.mkdir(parents=True, exist_ok=True)
    for key, quality, scale in (("color", 93, 1), ("orm", 88, 2), ("normal", 93, 1)):
        parts.save(maps[key], folder/("%s_%s.webp" % (name, key)), quality, scale)
        parts.write_import(folder/("%s_%s.webp" % (name, key)), key == "normal")
    parts.write_material(name, folder)
    parts.link_material(ROOT/("assets/models/%s.glb" % name), name, folder)
    return bpy.data.materials.new(name+" baked")


def triangulate(objects):
    import bmesh
    for o in objects:
        b = bmesh.new()
        b.from_mesh(o.data)
        bmesh.ops.triangulate(b, faces=b.faces, quad_method="BEAUTY", ngon_method="BEAUTY")
        b.to_mesh(o.data)
        b.free()


def export(objects, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(ROOT/("assets/models/%s.glb" % name)), use_selection=True, export_apply=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(ROOT/("assets/source/%s.blend" % name)), compress=True)


def build():
    parts = {"body": body(), "head": head(), "dome": dome(), "dial": dial(), "aerial": aerial(1)}
    limbs = {"shoulder": shoulder(), "fore": forearm(), "palm": palm(), "boom": tube(), "clamp": collar(), "foot": foot()}
    fa, fb = finger()
    baked = [parts["body"], parts["dial"], parts["aerial"], *limbs.values(), fa, fb]
    # Small, close-up parts get more texels than their size asks for.
    triangulate(baked)
    kit.unwrap(baked, .0035)
    f = kit.facts(baked, SIZE, .30, .010, 40)
    skin = publish("chubz", kit.paint(f, RECIPES, 34, seams))
    kit.assign(baked, skin, KEEP)
    left = spot(parts["aerial"], "Aerial_L", (-parts["aerial"].location.x, 0, parts["aerial"].location.z))
    out = [parts["body"], parts["head"], parts["dome"], parts["dial"], parts["aerial"], left]
    for s, n in ((-1, "L"), (1, "R")):
        for key, at in (("shoulder", (s*.545, 0, .775)), ("fore", (s*.75, 0, .52)), ("palm", (s*.75, 0, .52)),
                        ("boom", (s*.545, 0, .775)), ("clamp", (s*.545, 0, .775)), ("foot", (s*.225, 0, .15))):
            out.append(spot(limbs[key], key.capitalize()+"_"+n, at))
        for i in range(4):
            out.append(spot(fa, "FingerA%d_%s" % (i, n), (s*.75+(i-1)*.048, 0, .43)))
            out.append(spot(fb, "FingerB%d_%s" % (i, n), (s*.75+(i-1)*.048, 0, .364)))
    for o in [*limbs.values(), fa, fb]:
        bpy.data.objects.remove(o)
    return out


def main():
    out = build()
    tris = {}
    for o in out:
        o.data.calc_loop_triangles()
        tris[o.data.name] = len(o.data.loop_triangles)
    print("TRIS", tris, "scene", sum(len(o.data.loop_triangles) for o in out))
    export(out, "chubz")


if __name__ == "__main__":
    main()
