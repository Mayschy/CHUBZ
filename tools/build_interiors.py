"""Cabins of C-01, C-02, C-04 Vista and C-08 Horizon.
    python3 tools/build_interiors.py [duo|capsule|passenger|lounge|horizon ...]   (pip install bpy)
The shells (windows, hatches, seats) come from assets/source/parts/*_interior.glb,
so eyes and openings stay where the game expects them. This script furnishes
them, drops what no crew member can see and bakes one atlas per group."""
import math
import random
import shutil
import sys
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
import build_chubz as bc
import bake_kit as kit
import bake_parts as bp
from build_chubz import RECIPES, lathe, pad, plate, frame, band, curve, knob, hexbolt, label, move, join, triangulate

RX = Matrix.Rotation(math.pi/2, 3, "X")
CREAM, TEAL, ORANGE = "#efe7d4", "#2ba39a", "#f0692a"
RECIPES.update({
    "Cabin liner": dict(color=CREAM, rough=.55, chips=.25, grime=.45, tone=.08),
    "Painted aluminium": dict(color="#e6e0d0", rough=.45, chips=.45, grime=.5, tone=.1),
    "Service enamel": dict(color="#cfdcd4", rough=.42, chips=.5, grime=.5, tone=.1),
    "Lagoon enamel": dict(color=TEAL, rough=.40, chips=.6, grime=.5),
    "Signal orange": dict(color=ORANGE, rough=.40, chips=.55, grime=.45),
    "Brushed aluminium": dict(color="#c2cace", rough=.36, metal=.85, kind="metal", grime=.5),
    "Satin gunmetal": dict(color="#4b5863", rough=.46, metal=.45, kind="metal", chips=.5, grime=.4),
    "Polished contact wear": dict(color="#dccfae", rough=.28, metal=.85, kind="metal", grime=.4),
    "Copper": dict(color="#dc8850", rough=.32, metal=.85, kind="metal", grime=.4),
    "Quilted cabin padding": dict(color="#33a79d", rough=.80, kind="rubber", grime=.35, tone=.12),
    "Deep lagoon": dict(color="#155e63", rough=.42, chips=.5, grime=.4),
    "Harness webbing": dict(color="#f2883a", rough=.85, kind="rubber", grime=.35),
    "Polymer grip": dict(color="#34414c", rough=.62, kind="rubber", grime=.35),
    "Boot tread": dict(color="#2c3740", rough=.82, kind="rubber", grime=.4),
    "Pip yellow": dict(color="#ffb02a", rough=.42, chips=.5, grime=.4),
    "Red": dict(color="#ea4a3c", rough=.36, chips=.35, grime=.3),
    "Leaf": dict(color="#6cc24a", rough=.6, kind="rubber", grime=.2, tone=.35),
    "Leaf dark": dict(color="#2f8f4e", rough=.6, kind="rubber", grime=.2, tone=.35),
    "Soil": dict(color="#5a3d2a", rough=.95, kind="rubber", grime=.3, tone=.4),
    "Paper": dict(color="#f7efd8", rough=.9, grime=.25, tone=.06),
    "Sky": dict(color="#6cc4e4", rough=.5, chips=.3, grime=.3),
    "Cardboard": dict(color="#c69a62", rough=.92, grime=.45, tone=.2),
    "Berry": dict(color="#c65b9c", rough=.75, grime=.3),
    "Mustard": dict(color="#e8b23c", rough=.85, kind="rubber", grime=.3, tone=.2),
    "Net": dict(color="#f0e2bd", rough=.9, grime=.2),
    "Floor plate": dict(color="#7c8d93", rough=.6, metal=.3, chips=.6, grime=.7, tone=.2),
})
bc.KEEP = bc.KEEP+("Grow light", "Arcade glow", "Arcade rose")
KEEP = bp.KEEP
GLOW = {"LED green": "#38ff7a", "LED amber": "#ffb02a", "Cabin lamp": "#ffe2b0", "Grow light": "#ff6fd0", "Arcade glow": "#5ff2ff", "Arcade rose": "#ff5fa8", "Glow": "#b8ff5a", "Lamp": "#ffb43a"}


def glows():
    for name, c in GLOW.items():
        if name in bc.MATS:
            continue
        m = bc.mat("Glow") if name == "Glow" else bpy.data.materials.new(name)
        m.use_nodes = True
        b = m.node_tree.nodes.get("Principled BSDF")
        b.inputs["Base Color"].default_value = (*kit.lin(c), 1)
        b.inputs["Emission Color"].default_value = (*kit.lin(c), 1)
        b.inputs["Emission Strength"].default_value = 1.3
        bc.MATS[name] = m


class Wall:
    """Places details made in the plate frame (x right, z up, -y at the viewer)
    on the inside of a round cabin. Angle 0 faces -Y, 90 faces +X."""
    shell = None               # BVH of the cabin being furnished

    def __init__(self, radius, fit=False):
        self.r = radius
        self.fit = fit         # sit on whatever padding or panel is there
        self.out = []

    def inner(self, deg, z, wide=5, tall=.05):
        if not self.fit:
            return self.r
        near = []
        for d in (-wide, 0, wide):
            for h in (-tall, 0, tall):
                hit = Wall.shell.ray_cast(Vector((0, 0, z+h)), Vector(polar(deg+d, 1, 0)))
                if hit[0] is not None:
                    near.append(hit[3])
        return min(self.r, min(near)+.004) if near else self.r

    def run(self, a, b, z, r, material, off=.0, step=12):
        n = max(3, int(abs(b-a)/step))
        spots = [a+(b-a)*i/n for i in range(n+1)]
        self.out.append(tube([polar(d, self.inner(d, z, 2, r)-r-off, z) for d in spots], r, material))

    def at(self, o, deg, z, off=0.0, bend=True, roll=0.0, radius=None):
        a = math.radians(deg)
        r0 = (self.r if radius is None else radius)-off
        for v in o.data.vertices:
            x, y, h = v.co
            if roll:
                x, h = x*math.cos(roll)-h*math.sin(roll), x*math.sin(roll)+h*math.cos(roll)
            if bend:
                t, r = a-x/r0, r0+y
                v.co = (r*math.sin(t), -r*math.cos(t), z+h)
            else:
                v.co = (r0*math.sin(a)+y*math.sin(a)-x*math.cos(a), -r0*math.cos(a)-y*math.cos(a)-x*math.sin(a), z+h)
        self.out.append(o)
        return o

    def many(self, objects, *a, **k):
        if self.fit:
            low = min(v.co.z for o in objects for v in o.data.vertices)
            top = max(v.co.z for o in objects for v in o.data.vertices)
            half = max(abs(v.co.x) for o in objects for v in o.data.vertices)
            k["radius"] = self.inner(a[0], a[1]+(low+top)/2, math.degrees(half*.7/self.r), (top-low)*.35)
            if k["radius"] < self.r*.72:
                print("  no wall there, skipped", objects[0].name, a[:2])
                for o in objects:
                    bpy.data.objects.remove(o)
                return
        for o in objects:
            self.at(o, *a, **k)

    def add(self, *objects):
        self.out += objects


def box(w, d, h, material, edge=.012, at=(0, 0, 0)):
    """Rounded box standing on z=0 with its back at y=0, reaching -d."""
    o = plate("Box", w, h, min(w, h)*.12, [(0, 0), (0, d-edge), (edge*.3, d-edge*.3), (edge, d)], material, 3)
    return move(o, at[0], at[1], at[2]+h/2)


def tube(points, r, material, n=10):
    """Smooth pipe through points."""
    c = bpy.data.curves.new("p", "CURVE")
    c.dimensions = "3D"
    c.bevel_depth = r
    c.bevel_resolution = max(1, n//4)
    c.resolution_u = 6
    s = c.splines.new("BEZIER")
    s.bezier_points.add(len(points)-1)
    for b, p in zip(s.bezier_points, points):
        b.co = p
        b.handle_left_type = b.handle_right_type = "AUTO"
    o = bpy.data.objects.new("p", c)
    bpy.context.collection.objects.link(o)
    me = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    bpy.data.objects.remove(o)
    me.materials.clear()
    me.materials.append(bc.mat(material))
    o = bpy.data.objects.new("Pipe", me)
    bpy.context.collection.objects.link(o)
    me.polygons.foreach_set("use_smooth", [True]*len(me.polygons))
    return o


def polar(deg, r, z):
    a = math.radians(deg)
    return (r*math.sin(a), -r*math.cos(a), z)


def handle(w, material="Signal orange", r=.013, stand=.05):
    return [tube([(-w/2, .0, 0), (-w/2, -stand*.8, 0), (-w/2+.03, -stand, 0), (w/2-.03, -stand, 0), (w/2, -stand*.8, 0), (w/2, 0, 0)], r, material)] + \
           [move(knob("Foot", r*1.9, .012, "Satin gunmetal", 16), s*w/2, 0, 0) for s in (-1, 1)]


def plaque(text, size, material="Satin gunmetal", ink="Paper"):
    t = label(text, size, .0016, ink)
    w = max(v.co.x for v in t.data.vertices)-min(v.co.x for v in t.data.vertices)
    return [pad("Plaque", w+size*1.1, size*1.9, size*.3, .008, material, .003), move(t, 0, -.009, 0)]


def switches(n, step, material="Satin gunmetal", seed=1):
    """Panel of toggles, guards and lamps."""
    rng = random.Random(seed)
    w = n*step+.03
    out = [pad("Panel", w, .13, .014, .014, material, .004, 4)]
    for i in range(n):
        x = (i-(n-1)/2)*step
        up = rng.random() > .4
        out.append(move(knob("Nut", .011, .020, "Brushed aluminium", 6, .002), x, 0, .015))
        t = lathe("Toggle", [(0, .0035), (.022, .0045), (.027, .004), (.029, 0)], "Brushed aluminium", 10, turn=Matrix.Rotation(math.pi/2+(.5 if up else -.5), 3, "X"))
        out.append(move(t, x, -.018, .015))
        out.append(move(knob("Dot", .006, .018, rng.choice(["LED green", "LED green", "LED amber", "Signal orange"]), 12, .002), x, 0, .047))
        out.append(move(pad("Tag", step*.62, .010, .002, .0155, "Paper", .001), x, 0, -.024))
    return out


def valve(r=.05, material="Red"):
    out = [lathe("Rim", [(r+.0065*math.cos(a), .0065*math.sin(a)) for a in ()] or band(-.006, .006, r, .004), material, 24, turn=RX)]
    out = [move(tube([(r*math.cos(a), -.045, r*math.sin(a)) for a in np.linspace(0, math.tau, 13)], .0065, material, 8), 0, 0, 0)]
    for k in range(3):
        a = k*math.tau/3
        out.append(tube([(0, -.045, 0), (r*math.cos(a), -.045, r*math.sin(a))], .005, material, 6))
    out.append(knob("Hub", .012, .055, "Brushed aluminium", 14))
    return out


def plant(seed, r=.055, h=.10):
    rng = random.Random(seed)
    out = [lathe("Pot", [(0, 0), (0, r*.62), (.008, r*.72), (h*.42, r*.92), (h*.45, r), (h*.52, r), (h*.52, r*.86), (h*.46, r*.8), (h*.46, 0)], rng.choice(["Signal orange", "Paper", "Sky"]), 24)]
    out[0].data.materials.clear()
    out[0].data.materials.append(bc.mat(["Signal orange", "Paper", "Sky"][seed % 3]))
    out.append(lathe("Soil", [(h*.44, r*.84), (h*.475, r*.6), (h*.485, 0)], "Soil", 16))
    for i in range(11):
        a = i*2.4+rng.random()
        ln = h*(.75+.8*rng.random())
        lean = .25+.65*(i/11)
        leaf = leafy(ln, ln*.24, "Leaf" if i % 3 else "Leaf dark")
        leaf.data.transform((Matrix.Rotation(a, 4, "Z") @ Matrix.Rotation(lean, 4, "X")))
        out.append(move(leaf, 0, 0, h*.46))
    return out


def leafy(length, width, material):
    v, f = [], []
    n = 6
    for i in range(n+1):
        t = i/n
        w = width*math.sin(math.pi*min(1, t*.94+.06))**.8
        bend = -.35*length*t*t
        for s, dip in ((-1, .18), (0, 0), (1, .18)):
            v.append((s*w, bend+dip*w, length*t))
        if i:
            b = (i-1)*3
            f += [(b, b+1, b+4, b+3), (b+1, b+2, b+5, b+4)]
    top = len(v)
    v += [(x, y+.002, z) for x, y, z in v]
    f += [tuple(top+k for k in reversed(q)) for q in f]
    return bc.mesh("Leaf", v, f, material)


def mug(material="Sky"):
    return [lathe("Mug", [(0, 0), (0, .026), (.004, .030), (.062, .030), (.064, .028), (.062, .025), (.052, .0245), (.050, 0)], material, 24),
            tube([(.029, 0, .050), (.050, 0, .046), (.050, 0, .018), (.029, 0, .014)], .0055, material, 8),
            lathe("Tea", [(.0515, .0245), (.0516, 0)], "Copper", 20)]


def kettle():
    return [lathe("Kettle", curve([(0, 0), (0, .062), (.012, .074), (.05, .078), (.09, .064), (.112, .036), (.118, .030)], 18), "Signal orange", 36),
            lathe("Lid", curve([(.112, .034), (.124, .028), (.130, .010), (.142, .012), (.148, .008), (.150, 0)], 10), "Brushed aluminium", 24),
            tube([(.068, 0, .045), (.105, 0, .066), (.118, 0, .102)], .012, "Signal orange", 10),
            tube([(-.055, 0, .10), (-.052, 0, .165), (.0, 0, .185), (.052, 0, .165), (.055, 0, .10)], .008, "Polymer grip", 8),
            lathe("Base", band(-.012, .004, .082, .004), "Satin gunmetal", 32)]


def extinguisher():
    return [lathe("Bottle", curve([(0, 0), (.0, .038), (.01, .045), (.17, .045), (.20, .034), (.212, .016), (.225, .014)], 18), "Red", 28),
            lathe("Belt", band(.085, .13, .0465, .003), "Paper", 28),
            box(.05, .03, .02, "Polymer grip", .004, (.012, .015, .225)),
            tube([(.0, 0, .235), (.05, -.01, .22), (.058, -.01, .13), (.055, -.01, .08)], .007, "Polymer grip", 8)]


def books(n, seed):
    rng = random.Random(seed)
    out, x = [], 0
    for i in range(n):
        w, h = rng.uniform(.014, .030), rng.uniform(.10, .145)
        out.append(box(w, rng.uniform(.075, .095), h, rng.choice(["Red", "Sky", "Mustard", "Lagoon enamel", "Berry", "Paper", "Signal orange"]), .003, (x+w/2, 0, 0)))
        x += w+.0015
    return [move(o, -x/2, 0, 0) for o in out]


def crate(w, h, d, material, tag=None):
    out = [box(w, d, h, material, .010)]
    for s in (-1, 1):
        out.append(box(.018, d+.006, h*.98, "Harness webbing", .003, (s*w*.30, 0, h*.01)))
    if tag:
        out.append(move(label(tag, h*.26, .0015, "Paper"), 0, -d-.0015, h*.5))
    return out


def net(w, h, sag=.03, step=.055):
    out = []
    nx, nz = max(2, round(w/step)), max(2, round(h/step))
    f = lambda u, v: (w*(u-.5), -sag*math.sin(math.pi*u)*math.sin(math.pi*min(1, v*1.1)), h*v)
    for i in range(nx+1):
        out.append(tube([f(i/nx, k/4) for k in range(5)], .0028, "Net", 4))
    for k in range(nz+1):
        out.append(tube([f(i/6, k/nz) for i in range(7)], .0028 if 0 < k < nz else .006, "Net" if 0 < k < nz else "Signal orange", 4))
    return out


def shelf(w, d, rail=True):
    out = [box(w, d, .018, "Painted aluminium", .005, (0, 0, -.018))]
    if rail:
        out += [tube([(-w/2+.01, -d+.008, 0), (-w/2+.012, -d+.008, .04), (w/2-.012, -d+.008, .04), (w/2-.01, -d+.008, 0)], .005, "Signal orange", 6)]
    for s in (-1, 1):
        out.append(tube([(s*w*.38, 0, -.09), (s*w*.38, -d*.8, -.02)], .006, "Satin gunmetal", 6))
    return out


def photo(w, h, material, sun="Mustard"):
    """Pinned picture: sky, a hill and a sun, each a paper cut-out."""
    out = [pad("Card", w, h, .006, .004, "Paper", .001, 2), move(pad("Sky", w*.86, h*.78, .004, .0052, material, .0008, 2), 0, 0, h*.04)]
    out.append(move(knob("Sun", h*.11, .0062, sun, 16, .001), w*.18, 0, h*.18))
    out.append(move(pad("Hill", w*.80, h*.22, h*.10, .0064, "Leaf", .001, 2), 0, 0, -h*.20))
    out.append(move(knob("Pin", .006, .013, "Red", 12, .003), 0, 0, h*.45))
    return out


def rocket_toy():
    out = [lathe("Hull", curve([(0, .018), (.02, .026), (.07, .027), (.11, .018), (.135, 0)], 14), "Paper", 24),
           lathe("Tip", curve([(.103, .0205), (.12, .013), (.137, 0)], 8), "Signal orange", 24), lathe("Bell", [(-.012, .016), (.002, .010)], "Satin gunmetal", 16)]
    out.append(move(knob("Port", .009, .004, "Sky", 14, .001), 0, -.0255, .072))
    for k in range(3):
        fin = pad("Fin", .034, .045, .006, .004, "Lagoon enamel", .001, 2)
        fin.data.transform(Matrix.Rotation(k*math.tau/3, 4, "Z") @ Matrix.Translation((.034, 0, .016)))
        out.append(fin)
    return out


def bobble():
    """Dashboard Chubz on a spring."""
    out = [lathe("Foot", band(0, .012, .030, .004), "Satin gunmetal", 24), tube([(0, 0, .01), (.004, 0, .02), (-.004, 0, .03), (0, 0, .04)], .004, "Brushed aluminium", 6)]
    out.append(lathe("Body", curve([(.036, .010), (.04, .022), (.058, .027), (.076, .022)], 10), "Lagoon enamel", 24))
    out.append(lathe("Ring", band(.074, .082, .026, .003), "Signal orange", 24))
    out.append(lathe("Head", curve([(.080, .022), (.095, .024), (.112, .018), (.120, 0)], 10), "Pip yellow", 24))
    for s in (-1, 1):
        out.append(move(knob("Eye", .003, .004, "Polymer grip", 10, .001), s*.010, -.0205, .100))
    return out


def shift(objects, x=0, y=0, z=0, turn=0.0):
    for o in objects:
        if turn:
            o.data.transform(Matrix.Rotation(turn, 4, "Z"))
        move(o, x, y, z)
    return objects


# ------------------------------------------------------------------- cabins
def capsule():
    """R about .62 at the shoulders; the pilot looks along -Y at the window."""
    w = Wall(.60, True)
    for s in (-1, 1):
        w.many(switches(5, .040, seed=3+s), s*62, .335, 0, False)
        w.many(handle(.16, r=.010, stand=.038), s*100, .20, 0, False, math.pi/2*0)
        w.many(plaque("AIR" if s < 0 else "NAV", .018), s*62, .245, 0)
        w.many(valve(.034, "Red" if s < 0 else "Mustard"), s*50, .02, .0, False)
        w.many(plaque("TEA PIPE" if s < 0 else "OTHER PIPE", .011), s*50, -.045, 0)
        w.run(s*42, s*150, .415, .0095, "Copper", .006)
        w.run(s*42, s*150, .392, .006, "Signal orange", .006)
        for d in (56, 80, 104, 128):
            w.many([pad("Clip", .024, .050, .005, .026, "Satin gunmetal", .003)], s*d, .404, 0, False)
    w.many(photo(.085, .068, "Sky"), 112, .085, 0, False, .10)
    w.many(photo(.066, .085, "Berry"), -112, .085, 0, False, -.12)
    w.many(plaque("DO NOT PRESS", .012, "Signal orange"), -53, .155, 0, False)
    w.many(plaque("PRESS THIS ONE", .012, "Lagoon enamel"), 53, .155, 0, False)
    # Dashboard friend on the coaming.
    seat = Wall.shell.ray_cast(Vector((.150, -.335, .20)), Vector((0, 0, -1)))
    if seat[0] is not None:
        toy = bobble()
        for o in toy:
            o.data.transform(Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Scale(.62, 4))
            w.add(move(o, .150, -.335, seat[0].z))
    return w.out


def passenger():
    w = Wall(.60, True)
    for s in (-1, 1):
        w.run(s*36, s*170, .405, .010, "Copper", .006)
        w.run(s*36, s*170, .380, .006, "Sky", .006)
        for d in (50, 80, 110, 140):
            w.many([pad("Clip", .024, .054, .005, .026, "Satin gunmetal", .003)], s*d, .393, 0, False)
        w.many(net(.20, .14, .035, .042), s*46, -.315, .012)
        w.many(plaque("SNACKS" if s < 0 else "SPARE SOCKS", .015), s*46, -.150, 0)
        w.many(handle(.14, "Mustard", .009, .035), s*46, .225, 0, False)
    w.many(crate(.12, .08, .045, "Cardboard", "TEA"), -46, -.300, .004, False)
    w.many(crate(.12, .09, .045, "Berry"), 46, -.300, .004, False)
    w.many(photo(.095, .075, "Sky"), 58, .075, 0, False, .08)
    w.many(photo(.085, .068, "Berry"), -58, .075, 0, False, -.07)
    w.many(plaque("ARE WE THERE YET?", .013, "Signal orange"), -124, .10, 0)
    w.many(switches(4, .038, seed=9), 58, -.045, 0, False)
    w.many(valve(.032, "Red"), -58, -.045, 0, False)
    w.many(shelf(.13, .080), -122, .205, 0, False)
    w.many([move(o, 0, -.042, 0) for o in plant(5, .031, .065)], -122, .205, 0, False)
    return w.out


def lounge():
    w = Wall(.86, True)
    for s in (-1, 1):
        for d in (57, 123):
            w.many(net(.28, .17, .05, .05), s*d, -.50, .012)
        w.many(crate(.15, .10, .06, "Cardboard", "GAMES" if s > 0 else "TEA"), s*57, -.485, .004, False)
        w.many(books(7, 20+s), s*123, -.485, .004, False)
        w.run(s*24, s*168, .395, .011, "Copper", .004)
        for d in (36, 72, 108, 144):
            w.many([pad("Clip", .034, .05, .006, .028, "Satin gunmetal", .004)], s*d, .395, 0, False)
        w.many(handle(.22), s*90, .33, 0, False)
        w.many(plaque("PLANET SIDE" if s > 0 else "SPACE SIDE", .020), s*90, -.255, 0)
        w.many(photo(.09, .07, "Sky" if s > 0 else "Berry"), s*27, .16, 0, False, .08*s)
        w.many(photo(.07, .09, "Lagoon enamel"), s*153, .14, 0, False, -.09*s)
    # A tea tray between the seats.
    t = [lathe("Post", [(-.62, .05), (-.60, .030), (-.44, .022)], "Satin gunmetal", 20), lathe("Tray", [(-.44, 0), (-.44, .115), (-.425, .125), (-.418, .125), (-.418, .117), (-.428, .112), (-.428, 0)], "Painted aluminium", 40),
         lathe("Trim", band(-.443, -.436, .128, .003), "Signal orange", 40)]
    w.add(*t)
    w.add(*shift(mug("Sky"), .055, .02, -.428, .6))
    w.add(*shift(mug("Red"), -.055, -.02, -.428, 3.6))
    w.add(*shift(plant(3, .028, .06), 0, .055, -.428))
    return w.out


def horizon():
    w = Wall(1.335)
    # -- crew ends: bunks, names, lamps above the seats
    for end, name in ((0, "PILOT'S NAP"), (180, "CREW NAP")):
        bag = plate("Bunk", .62, 1.02, .16, [(0, 0), (0, .06), (.03, .105), (.07, .125)], "Mustard" if end else "Quilted cabin padding", 6)
        w.at(bag, end, .78, .015)
        w.at(plate("Pillow", .46, .20, .09, [(0, 0), (0, .10), (.02, .145), (.05, .155)], "Paper", 4), end, 1.13, .015)
        for z in (.47, .80):
            w.at(pad("Strap", .74, .045, .01, .140, "Harness webbing", .006, 8), end, z, .010)
            w.at(pad("Buckle", .075, .062, .012, .154, "Brushed aluminium", .006), end, z, .010)
        w.many(plaque(name, .036, "Satin gunmetal"), end, .155, .02)
        for s in (-1, 1):
            w.many(net(.30, .30, .07, .055), end+s*27, .33, .035)
            w.many(handle(.30), end+s*17.5, -.12, .03, roll=math.pi/2)
            w.at(knob("Lamp cup", .045, .05, "Satin gunmetal", 24), end+s*18, 1.05, .02, False)
            w.at(knob("Lamp", .034, .053, "Lamp", 24, .008), end+s*18, 1.05, .02, False)
    w.many(crate(.20, .13, .09, "Cardboard", "TEA"), 27, .345, .03, False)
    w.many(crate(.15, .10, .08, "Sky"), 27, .48, .03, False)
    w.many(books(9, 7), -27, .345, .03, False)
    w.many(crate(.19, .14, .09, "Berry", "SOCKS"), 207, .345, .03, False)
    w.many(crate(.20, .12, .09, "Cardboard", "BOLTS"), 153, .345, .03, False)
    w.many(books(6, 12), 153, .475, .03, False)
    # -- port side (270): greenhouse above the lockers
    w.at(frame("Greenhouse", 1.10, .62, .07, .045, .075, .015, "Lagoon enamel"), 270, .30, .02)
    w.at(pad("Back", 1.02, .54, .05, .018, "Paper", .004, 6), 270, .30, .02)
    for z in (.04, .30):
        w.at(box(.98, .15, .035, "Painted aluminium", .008, (0, 0, -.035)), 270, z+.02, .03)
        for i in range(5):
            w.many(plant(int(i+z*50), .058, .105), 270+(i-2)*8.0, z+.022, .115, False)
    for z in (.285, .565):
        w.at(pad("Tube", .92, .020, .01, .10, "Grow light", .006, 8), 270, z, .02)
    w.many(plaque("GREENHOUSE", .040, "Satin gunmetal"), 270, .665, .02)
    # -- upper lockers all round between the ends
    for d, m, t in ((52, "Service enamel", "SUITS"), (128, "Painted aluminium", "TOOLS"), (232, "Service enamel", "SPARES"), (308, "Painted aluminium", "???")):
        w.at(pad("Locker", .50, .44, .05, .10, m, .016, 6), d, .92, .015)
        w.at(pad("Door", .43, .37, .035, .116, "Cabin liner", .008, 6), d, .92, .015)
        w.many(handle(.15, "Signal orange", .011, .135), d, .80, .015)
        w.many(plaque(t, .034, "Lagoon enamel"), d, 1.02, .129)
        for x in (-.18, .18):
            w.at(move(hexbolt("Bolt", .013, .124, "Brushed aluminium"), x, 0, .15), d, .92, .015)
    # -- starboard side (90): Buddy Beat arcade around the display (x 1.21)
    cab = [frame("Bezel", 1.10, .72, .07, .065, .150, .040, "Berry"), move(pad("Marquee", 1.10, .20, .05, .175, "Satin gunmetal", .014, 6), 0, 0, .47),
           move(label("BUDDY BEAT", .118, .006, "Arcade rose"), 0, -.177, .468), move(pad("Marquee light", 1.0, .014, .006, .186, "Arcade glow", .003, 6), 0, 0, .385),
           move(pad("Marquee light", 1.0, .014, .006, .186, "Arcade glow", .003, 6), 0, 0, .555)]
    for s in (-1, 1):
        cab.append(move(pad("Speaker", .19, .46, .06, .13, "Satin gunmetal", .012, 5), s*.68, 0, .0))
        for z in (-.11, .11):
            cab.append(move(lathe("Cone", [(.12, .075), (.142, .075), (.145, .066), (.128, .055), (.120, .024), (.130, .020), (.134, 0)], "Polymer grip", 32, turn=RX), s*.68, 0, z))
            cab.append(move(lathe("Cone ring", [(.128, .082), (.146, .080), (.147, .074), (.140, .072)], "Arcade glow", 32, turn=RX), s*.68, 0, z))
    for o in cab:
        w.at(o, 90, -.045, .035, False)
    # Arrow buttons on the desk in front of it.
    for player in (-1, 1):
        y = player*.215
        w.add(move(lathe("Deck", band(-1.066, -1.044, .150, .006), "Satin gunmetal", 36), .955, y, 0))
        for k, m in enumerate(("Arcade rose", "Mustard", "LED green", "Sky")):
            a = k*math.pi/2
            b = lathe("Button", [(-1.046, .038), (-1.026, .038), (-1.020, .032), (-1.020, 0)], m, 24)
            w.add(move(b, .955+.082*math.cos(a), y+.082*math.sin(a), 0))
        w.add(*shift(mug("Red" if player < 0 else "Sky"), 1.21, player*.33, -1.064, player*1.2))
    w.add(*shift(kettle(), 1.225, 0, -1.052, 2.2))
    # -- pipes, rails and signs
    for z, r, m in ((.20, .016, "Copper"), (.235, .010, "Signal orange"), (1.225, .018, "Copper"), (1.265, .011, "Sky")):
        for a, b in ((22, 62), (118, 158), (202, 240), (300, 338)) if z < 1 else ((5, 355),):
            n = max(4, int((b-a)/9))
            w.add(tube([polar(a+(b-a)*i/n, 1.315, z) for i in range(n+1)], r, m))
    for d in range(12, 360, 24):
        w.at(pad("Clamp", .040, .085, .008, .042, "Satin gunmetal", .005), d, 1.243, .012)
    for d in (32, 148, 212, 328):
        w.many(valve(.055, "Red" if d < 180 else "Mustard"), d, .215, .03, False)
        w.at(pad("Gauge box", .10, .10, .03, .050, "Satin gunmetal", .008), d+7, .215, .02, False)
        w.at(knob("Gauge", .038, .054, "Paper", 28, .003), d+7, .215, .02, False)
        w.at(pad("Hand", .005, .030, .002, .0555, "Red", .0008), d+7, .222, .02, False, .6)
    for d in (72, 108, 252, 288):
        w.many(handle(.42, "Signal orange", .017, .06), d, -.355, .03)
    for d, t in ((55, "WINDOW 1"), (125, "WINDOW 2"), (235, "WINDOW 3"), (305, "ALSO A WINDOW")):
        w.many(plaque(t, .026), d, -.415, .025)
    w.many(extinguisher(), 163, -1.32, .09, False)
    w.many(plaque("NO FIRE PLEASE", .022, "Red"), 163, -1.02, .025)
    w.many(photo(.20, .15, "Sky"), 197, -.55, .025, False, .06)
    w.many(photo(.13, .17, "Berry"), 190, -.80, .025, False, -.09)
    w.many(photo(.17, .13, "Lagoon enamel"), -17, -.55, .025, False, -.07)
    w.many(photo(.13, .17, "Mustard", "Red"), -10, -.80, .025, False, .08)
    w.many(plaque("GRAVITY: OUT OF ORDER", .030, "Signal orange"), 17, -.62, .025)
    # -- floor: plates, hatch, boot marks
    for r0, r1, n in ((.32, .86, 8), (.90, 1.30, 12)):
        for i in range(n):
            a0, a1 = math.tau*(i+.03)/n, math.tau*(i+.97)/n
            m = 8
            v = [(r*math.cos(a0+(a1-a0)*k/m), r*math.sin(a0+(a1-a0)*k/m), -1.570+(0 if r in (r0, r1) else .012)) for r in (r0, r0+.010, r1-.010, r1) for k in range(m+1)]
            f = [(j*(m+1)+k, (j+1)*(m+1)+k, (j+1)*(m+1)+k+1, j*(m+1)+k+1) for j in range(3) for k in range(m)]
            w.add(bc.mesh("Floor plate", v, f, "Floor plate" if (i+(n > 8)) % 2 else "Painted aluminium", False))
    w.add(lathe("Hatch", [(-1.572, .29), (-1.552, .285), (-1.550, .24), (-1.558, .235), (-1.558, .06), (-1.545, .05), (-1.545, 0)], "Signal orange", 48))
    w.add(tube([(-.08, 0, -1.55), (-.07, 0, -1.515), (.07, 0, -1.515), (.08, 0, -1.55)], .010, "Brushed aluminium"))
    # -- ceiling: dome lamp, fan, hanging rocket
    w.add(lathe("Dome", [(1.49, .40), (1.47, .385), (1.462, .36), (1.462, .30), (1.48, .29)], "Lagoon enamel", 56))
    w.add(lathe("Dome lamp", [(1.485, .30), (1.452, .24), (1.438, .12), (1.435, 0)], "Cabin lamp", 40))
    for d in (45, 135, 225, 315):
        x, y, _ = polar(d, .92, 0)
        w.add(move(lathe("Fan ring", [(1.53, .17), (1.495, .17), (1.488, .16), (1.495, .145), (1.53, .14)], "Satin gunmetal", 36), x, y, 0))
        for k in range(5):
            b = pad("Blade", .050, .115, .02, .006, "Brushed aluminium", .002, 3)
            b.data.transform(Matrix.Rotation(k*math.tau/5, 4, "Z") @ Matrix.Translation((0, .075, 1.512)) @ Matrix.Rotation(.45, 4, "Y") @ Matrix.Rotation(-math.pi/2, 4, "X"))
            w.add(b)
    w.add(tube([(.36, -.36, 1.50), (.36, -.36, 1.20)], .003, "Net", 4))
    w.add(*shift(rocket_toy(), .36, -.36, 1.06))
    return w.out


def portrait():
    """Set behind the crew camera: it stands at (0,-2.62,1.2) and never moves.
    Angles are measured from the middle of the back wall, right is positive."""
    w = Wall(1.5)
    at = lambda o, d, *a, **k: w.at(o, 180-d, *a, **k)
    many = lambda o, d, *a, **k: w.many(o, 180-d, *a, **k)
    v, f = [], []
    n, m = 48, 14
    for j in range(m+1):
        for i in range(n+1):
            v.append(polar(180-72+144*i/n, 1.5, -.35+3.1*j/m))
    for j in range(m):
        for i in range(n):
            a = j*(n+1)+i
            f.append((a, a+1, a+n+2, a+n+1))
    shell = bc.mesh("Back wall", v, f, "Cabin liner")
    if shell.data.polygons[0].normal.dot(Vector(shell.data.polygons[0].center).normalized()) > 0:
        shell.data.flip_normals()
    w.add(shell)
    # Frames between the panels, padding below, pipes above.
    for d in (-52, -21, 21, 52):
        at(pad("Rib", .070, 3.0, .02, .050, "Satin gunmetal", .010), d, 1.15, .0)
        for z in (.35, .75, 1.15, 1.55, 1.95):
            at(hexbolt("Bolt", .013, .060, "Brushed aluminium"), d, z, .0)
    for d in (-36.5, 36.5, 0):
        at(plate("Quilt", .62 if d else .86, .82, .10, [(0, 0), (0, .035), (.02, .065), (.05, .075)], "Quilted cabin padding", 5), d, .28, .0)
        at(pad("Rail", .62 if d else .86, .045, .02, .085, "Signal orange", .010), d, .725, .0)
    for z, r, m2 in ((2.10, .030, "Copper"), (2.18, .020, "Sky"), (2.245, .026, "Signal orange")):
        w.add(tube([polar(180-d, 1.43, z+.012*math.sin(d*.2+z)) for d in range(-66, 67, 11)], r, m2))
    for d in (-44, -30, -10, 10, 30, 44):
        at(pad("Clamp", .055, .235, .012, .11, "Satin gunmetal", .008), d, 2.17, .0)
    # Left: a porthole. The view behind it is drawn by pip_cam.gd.
    hoop = lambda r0, r1, y0, y1, m3: lathe("Hoop", [(y0, r1), (y1-.012, r1), (y1, r1-.012), (y1, r0+.012), (y1-.012, r0), (y0, r0)], m3, 64, turn=RX)
    at(hoop(.285, .365, .0, .085, "Satin gunmetal"), -36.5, 1.44, .0, False)
    at(hoop(.262, .300, .0, .062, "Signal orange"), -36.5, 1.44, .0, False)
    for k in range(10):
        a = k*math.tau/10
        at(hexbolt("Bolt", .014, .098, "Brushed aluminium"), -36.5, 1.44, .0, False)
        move(w.out[-1], 0, 0, 0)
        o = w.out[-1]
        c = Vector(polar(180+36.5, 1.5, 0))
        side = Vector((-c.y, c.x, 0)).normalized()
        o.data.transform(Matrix.Translation(side*(.325*math.cos(a))+Vector((0, 0, .325*math.sin(a)))))
    many(plaque("OUTSIDE", .040), -36.5, .985, .01, False)
    # Right: instruments, a shelf of important things and snapshots.
    at(frame("Rack", .60, .42, .05, .035, .085, .012, "Lagoon enamel"), 36.5, 1.66, .0, False)
    at(pad("Rack back", .55, .37, .03, .030, "Satin gunmetal", .004, 6), 36.5, 1.66, .0, False)
    for k, (x, z, r) in enumerate(((-.165, .055, .080), (.025, .055, .080), (.19, .085, .050))):
        at(move(hoop(r, r+.016, .02, .060, "Brushed aluminium"), x, 0, z), 36.5, 1.66, .0, False)
        at(move(knob("Dial", r, .040, "Paper", 32, .002), x, 0, z), 36.5, 1.66, .0, False)
        for t in range(7):
            a = math.radians(-120+40*t)
            at(move(pad("Tick", .006, r*.2, .002, .0425, "Satin gunmetal" if t < 5 else "Red", .0006), 0, 0, r*.8), 36.5, 0, .0, False, a)
            o = w.out.pop()
            back = Matrix.Translation(Vector((0, 0, 0)))
            c = Vector(polar(180-36.5, 1.5, 0))
            side = Vector((-c.y, c.x, 0)).normalized()
            o.data.transform(Matrix.Translation(-side*x+Vector((0, 0, 1.66+z))))
            w.out.append(o)
        at(move(pad("Needle", .008, r*.75, .003, .046, "Red", .001), x, 0, z+r*.3), 36.5, 1.66, .0, False)
        at(move(knob("Pin", .012, .052, "Satin gunmetal", 16, .003), x, 0, z), 36.5, 1.66, .0, False)
    many([move(o, -.02, 0, -.115) for o in switches(8, .056, "Lagoon enamel", 5)], 36.5, 1.66, .025, False)
    many(shelf(.62, .20), 36.5, 1.10, .0, False)
    many([move(o, -.17, -.04, 0) for o in books(8, 31)], 36.5, 1.102, .03, False)
    many([move(o, .06, -.09, 0) for o in plant(4, .055, .13)], 36.5, 1.102, .0, False)
    many([move(o, .20, -.10, 0) for o in rocket_toy()], 36.5, 1.118, .0, False)
    many(photo(.20, .155, "Sky"), 36.5, .885, .010, False, .06)
    w.out[-1:] = w.out[-1:]
    many(plaque("CREW CAM", .045, "Signal orange"), 0, 1.985, .01)
    many(net(.50, .26, .07, .06), -36.5, .63, .05, False)
    many([move(o, -.08, 0, 0) for o in crate(.20, .14, .08, "Cardboard", "TEA")], -36.5, .655, .03, False)
    many([move(o, .12, 0, 0) for o in crate(.15, .11, .08, "Berry", "SOCKS")], -36.5, .655, .03, False)
    many(extinguisher(), 58, .30, .10, False)
    many(valve(.085, "Red"), -59, 1.55, .03, False)
    many(valve(.065, "Mustard"), -60, 1.28, .03, False)
    # The seat behind the Chubz.
    seat = plate("Seat", 1.02, 1.74, .40, [(0, 0), (0, .10), (.03, .16), (.08, .19)], "Quilted cabin padding", 9)
    w.add(move(seat, 0, .98, .94))
    w.add(move(frame("Seat rim", 1.12, 1.84, .44, .065, .215, .022, "Signal orange"), 0, .98, .94))
    for s in (-1, 1):
        w.add(move(knob("Post", .022, .05, "Brushed aluminium", 16), s*.17, .96, 1.45))
        w.add(tube([(s*.30, .76, 1.44), (s*.34, .72, 1.0), (s*.42, .70, .35)], .028, "Harness webbing"))
        # Bright practicals at the edges of the picture.
        at(pad("Lamp case", .09, .52, .035, .055, "Satin gunmetal", .010), s*20.8, 1.28, .05)
        at(pad("Lamp", .045, .46, .02, .066, "Lamp" if s > 0 else "Arcade glow", .008), s*20.8, 1.28, .05)
    return w.out


def duo():
    """Pilot at +X, friend at -X, both look along -Y. The shell comes from build_duo_cabin.py."""
    w = Wall(.93, True)
    low, high = Wall(.840), Wall(.775)       # beside the seats, where a ray from the middle does not reach
    for s in (-1, 1):
        # Along the outer wall: pipes over the porthole, a rail, a net of small things under it.
        w.run(s*78, s*172, .545, .0095, "Copper", .004)
        w.run(s*78, s*172, .520, .006, "Sky" if s < 0 else "Signal orange", .004)
        for d in (86, 112, 140, 166):
            w.many([pad("Clip", .028, .050, .005, .024, "Satin gunmetal", .003)], s*d, .533, 0, False)
        w.many(handle(.20, r=.011, stand=.040), s*124, .425, 0, False)
        w.many(switches(4, .038, seed=11+s), s*79, .075, 0, False)
        low.many(net(.26, .15, .045, .045), s*73, -.265, .012)
        high.many(photo(.10, .078, "Sky" if s > 0 else "Berry"), s*130, .125, 0, False, .07*s)
        w.many(plaque("PORT ENOUGH" if s < 0 else "THE GOOD SEAT", .015), s*98, .395, 0)
    low.many(crate(.13, .085, .045, "Cardboard", "TEA"), 73, -.250, .004, False)
    low.many(crate(.11, .10, .045, "Berry", "SOCKS"), -73, -.250, .004, False)
    w.many(plaque("BACK DOOR", .022, "Lagoon enamel"), 180, .215, 0)
    w.out += low.out+high.out
    # On the shelf over the dashboard: one friend for the friend, the pilot has to fly.
    toy = bobble()
    for o in toy:
        o.data.transform(Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Scale(.80, 4))
        w.add(move(o, -.135, -.425, .053))
    w.add(*shift(mug("Red"), 0, .215, -.254, 1.9))
    w.add(*shift(plant(3, .026, .055), .0, .120, -.254))
    return w.out


BUILD = {"duo": duo, "capsule": capsule, "passenger": passenger, "lounge": lounge, "horizon": horizon, "portrait": portrait}
EYE = {"duo": .66, "capsule": .55, "passenger": .55, "lounge": .72, "horizon": 1.12, "portrait": 1.44}


def strip_unseen(objects, name):
    """Keep faces that look at any of many points in the free middle."""
    rng = np.random.default_rng(3)
    top = 1.42 if name == "horizon" else .40
    low = -1.48 if name == "horizon" else -.36
    eyes = [Vector((r*math.cos(a), r*math.sin(a), z)) for r, a, z in zip(EYE[name]*np.sqrt(rng.random(110)), rng.random(110)*math.tau, rng.uniform(low, top, 110))]
    V, F, own = [], [], []
    for o in objects:
        b = len(V)
        V += [v.co.copy() for v in o.data.vertices]
        for p in o.data.polygons:
            F.append([b+i for i in p.vertices])
            own.append((o, p.index))
    if name == "portrait":
        eyes = [Vector((x*.25, -2.62+y*.2, 1.2+z*.25)) for x, y, z in rng.uniform(-1, 1, (24, 3))]
    tree = BVHTree.FromPolygons(V, F)
    dead = {o: [] for o in objects}
    for (o, i), f in zip(own, F):
        p = o.data.polygons[i]
        c = [V[k] for k in f]
        n = p.normal
        pts = [p.center]+[k*.9+p.center*.1 for k in c]
        edge = max((c[0]-c[1]).length, (c[1]-c[2]).length, (c[2]-c[0]).length)
        for _ in range(min(60, 5+int(edge/.03))):
            u, v = rng.random(2)
            u = math.sqrt(u)
            pts.append(c[0]*(1-u)+c[1]*(u*(1-v))+c[2]*(u*v))
        if "glazing" in o.data.materials[p.material_index].name.lower():
            continue
        if name == "horizon" and o is objects[0]:
            # The tunnels behind the portholes stay whole.
            a = math.degrees(math.atan2(c[0].x, -c[0].y)) % 360
            if math.hypot(c[0].x, c[0].y) > 1.2 and any(math.hypot((a-w+180) % 360-180, (c[0].z+.84)*42) < 17 for w in (55, 90, 125, 235, 270, 305)):
                continue
        seen = False
        for q in pts:
            q = q+n*.0006
            for e in eyes:
                d = e-q
                if d.dot(n) <= 0:
                    continue
                if tree.ray_cast(q, d.normalized(), d.length)[0] is None:
                    seen = True
                    break
            if seen:
                break
        if not seen:
            dead[o].append(i)
    import bmesh
    total = 0
    for o, idx in dead.items():
        total += len(idx)
        if idx:
            b = bmesh.new()
            b.from_mesh(o.data)
            b.faces.ensure_lookup_table()
            bmesh.ops.delete(b, geom=[b.faces[i] for i in idx], context="FACES")
            b.to_mesh(o.data)
            b.free()
    return len(F), total


def cloth(name):
    def extra(ctx):
        P, N, names = ctx["P"], ctx["N"], ctx["names"]
        r = np.hypot(P[:, 0], P[:, 1])
        a = np.arctan2(P[:, 0], -P[:, 1])
        flat = np.abs(N[:, 2]) > .6
        wall = (~flat) & (r > EYE[name]*.98)
        u = np.where(wall, a*np.maximum(r, .2), np.where(np.abs(N[:, 0]) > np.abs(N[:, 1]), P[:, 1], P[:, 0]))
        v = np.where(flat, P[:, 1], P[:, 2])
        for i, n in enumerate(names):
            s = ctx["ids"] == i
            if not s.any():
                continue
            if n == "Quilted cabin padding":
                k = math.pi/(.105 if name != "horizon" else .15)
                x, y = (u[s]+v[s])*k*.7071, (u[s]-v[s])*k*.7071
                puff = np.sqrt(np.abs(np.sin(x)*np.sin(y)))
                seam = np.exp(-14*np.minimum(np.abs(np.sin(x)), np.abs(np.sin(y))))
                ctx["height"][s] += puff*.0085-seam*.002
                ctx["color"][s] *= (1-.42*seam)[:, None]*(.90+.16*puff)[:, None]
            elif n in ("Mustard", "Harness webbing", "Net"):
                ctx["height"][s] += .0007*np.sin(u[s]*1500)*np.sin(v[s]*1500)
            elif n in ("Cabin liner", "Painted aluminium") and True:
                skin = s & wall & (np.abs(N[:, 2]) < .3)
                step = .36 if name == "horizon" else .30
                pitch = math.tau/(24 if name in ("horizon", "portrait") else 12)
                d = np.minimum(np.abs((a/pitch-np.floor(a/pitch)-.5)*pitch)*r, np.abs((v/step-np.floor(v/step)-.5)*step))
                g = (1-kit.smooth(.0016, .0042, d))*skin
                near = kit.rivets(a, v, np.maximum(r, .2), 96 if name in ("horizon", "portrait") else 60, [step*(k+.5)+s2*.018 for k in range(-6, 6) for s2 in (-1, 1)], .0042)*skin
                ctx["height"] += near*.0018-g*.0026
                ctx["color"] *= (1-.45*g)[:, None]
                ctx["edge"][:] = np.maximum(ctx["edge"], near*.4)
            elif n == "Floor plate" or n == "Boot tread":
                # Diamond tread.
                x, y = P[s][:, 0]*70, P[s][:, 1]*70
                t = np.where((np.floor(x)+np.floor(y)) % 2 > 0, x-np.floor(x)-.5, y-np.floor(y)-.5)
                w2 = np.where((np.floor(x)+np.floor(y)) % 2 > 0, y-np.floor(y)-.5, x-np.floor(x)-.5)
                bump = kit.smooth(1, .7, np.hypot(t/.12, w2/.42))*(np.abs(N[s][:, 2]) > .8)
                ctx["height"][s] += bump*.0022
                ctx["edge"][np.where(s)[0]] = np.maximum(ctx["edge"][s], bump*.35)
    return extra


def make(name):
    part = name+"_interior"
    source = bp.SOURCE/(part+".glb")
    bp.SOURCE.mkdir(parents=True, exist_ok=True)
    if name != "portrait" and not source.exists():
        shutil.copy(bp.MODELS/(part+".glb"), source)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bc.MATS.clear()
    if name != "portrait":
        bpy.ops.import_scene.gltf(filepath=str(source))
    for m in bpy.data.materials:
        bc.MATS[m.name] = m
    glows()
    shell = [o for o in bpy.data.objects if o.type == "MESH"]
    for o in shell:
        o.data.transform(o.matrix_world)
        o.matrix_world = Matrix.Identity(4)
    if name == "horizon":
        drop_old(shell[0])
    if shell:
        V, F = [], []
        for o in shell:
            b = len(V)
            V += [v.co.copy() for v in o.data.vertices]
            F += [[b+i for i in p.vertices] for p in o.data.polygons]
        Wall.shell = BVHTree.FromPolygons(V, F)
    extra = BUILD[name]()
    if name == "portrait":
        shell = [extra.pop(0)]
    shell = join(part, shell)
    props = join(part+"_kit", extra)
    objects = [shell, props]
    triangulate(objects)
    bp.weld(shell)
    total, gone = strip_unseen(objects, name)
    bp.separate(objects)
    groups = [[shell], [props]] if name == "horizon" else [objects]
    for g in groups:
        for o in g:
            if not o.data.uv_layers:
                o.data.uv_layers.new(name="UVMap")
    out = []
    recipes = dict(RECIPES)
    for i, g in enumerate(groups):
        kept = {o: bp.kept_loops(o) for o in g}
        labels = {o: bp.read_uv(o)[kept[o]] for o in g}
        bp.unwrap(g, .003)
        for o in g:
            bp.write_uv(o, kept[o], 20.0)
            for m in o.data.materials:
                if m.name not in recipes and not KEEP.search(m.name) and m.name not in bc.KEEP:
                    recipes[m.name] = dict(color=bp.mean_colour(m), rough=.5, chips=.4, grime=.4)
                    print("  no recipe:", m.name)
        others = [o for o in objects if o not in g]
        f = kit.facts(g, 1024 if name == "portrait" else 2048, .30, .008, 32, others)
        maps = kit.paint(f, recipes, 80+i, cloth(name))
        for o in g:
            bp.write_uv(o, kept[o], labels[o])
        tag = part+("_kit" if i else "")
        for key, q, sc in (("color", 90, 1), ("orm", 86, 2), ("normal", 92, 1)):
            path = bp.TEXTURES/("%s_%s.webp" % (tag, key))
            bp.save(maps[key], path, q, sc)
            bp.write_import(path, key == "normal")
        bp.write_material(tag, bp.TEXTURES)
        m = bpy.data.materials.new(tag+" baked")
        kit.assign(g, m, [x.name for o in g for x in o.data.materials if KEEP.search(x.name) or x.name in bc.KEEP])
        out.append(tag)
    for o in objects:
        used = {p.material_index for p in o.data.polygons}
        for i in reversed(range(len(o.data.materials))):
            if i not in used:
                o.data.materials.pop(index=i)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    glb = bp.MODELS/(part+".glb")
    bpy.ops.export_scene.gltf(filepath=str(glb), use_selection=True, export_tangents=False)
    bp.link_materials(glb, out, bp.TEXTURES)
    print("CABIN %s faces %d hidden %d" % (name, total, gone), flush=True)


def drop_old(o):
    """The bare wall display and the desk legs are rebuilt as the arcade."""
    import bmesh
    b = bmesh.new()
    b.from_mesh(o.data)
    names = [m.name for m in o.data.materials]
    doomed = []
    seen = set()
    for f in b.faces:
        if f in seen:
            continue
        island, todo = [], [f]
        seen.add(f)
        while todo:
            g = todo.pop()
            island.append(g)
            for e in g.edges:
                for h in e.link_faces:
                    if h not in seen:
                        seen.add(h)
                        todo.append(h)
        c = sum((g.calc_center_median() for g in island), Vector())/len(island)
        if c.x > 1.15 and abs(c.y) < .52 and -.40 < c.z < .23 and max(abs(v.co.y-c.y) for g in island for v in g.verts) < .6:
            doomed += island
    bmesh.ops.delete(b, geom=doomed, context="FACES")
    b.to_mesh(o.data)
    b.free()
    print("  old display faces", len(doomed), names[:2])


if __name__ == "__main__":
    for n in [a for a in sys.argv[1:] if a in BUILD] or list(BUILD):
        make(n)
