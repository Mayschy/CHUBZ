"""P-02 Duo Capsule, S-19 Stampede and G-06 Freight Hold, the hulls.

    python3 tools/build_parts42.py [duo] [big_booster] [hold]      (pip install bpy)
Writes assets/source/parts/<part>.glb with plain materials; then tools/bake_parts.py <part> paints it.
Metres of a rocket, origin in the middle of the part, Blender -Y is the hatch side (Godot +Z).
Flat details are drawn in the plate frame (x right, z up, -y at the viewer) and bent onto a Hull.
The Duo's outline and window table are read by build_duo_cabin.py, so the glass has a hole behind it.
"""
import math
import random
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
import bmesh
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from scipy.interpolate import PchipInterpolator
import bake_kit as kit
import bake_parts as bp
import build_chubz as bc
from build_chubz import lathe, band, curve, knob, hexbolt, label, move, triangulate

RX = Matrix.Rotation(math.pi/2, 3, "X")
WHITE, SERVICE, TEAL, ORANGE = "Painted aluminium", "Service enamel", "Lagoon enamel", "Signal orange"
STEEL, GUN, WORN, COPPER, RUBBER = "Brushed aluminium", "Satin gunmetal", "Polished contact wear", "Copper", "Boot tread"
PATINA, CERAMIC, STRIPE, LINER = "Heat patina", "Sintered ceramic", "Warning stripe", "Bay liner"
TILES = ("Heat tile", "Heat tile dark", "Heat tile pale")
INK, PAINT = "Stencil ink", "Stencil paint"

# ------------------------------------------------------------------ Duo: numbers shared with the cabin
DUO = [(-.47, 1.004), (-.30, .985), (-.10, .945), (.10, .892), (.30, .826), (.50, .750), (.62, .702), (.72, .664)]
# Windscreen panes: middle (degrees, 0 = -Y), width (degrees), low and high edge. Mirrored.
PANES = [(18.6, 32.4), (54.0, 30.0)]
PANE_Z = (.045, .435)
PORTHOLE = (98.0, .215, .118)                 # degrees, height, radius


def materials():
    """Slots for the baker, plus the ones that keep their own material in the game."""
    bc.MATS.clear()
    for name, r in bp.RECIPES.items():
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        b = m.node_tree.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value = (*kit.lin(r["color"]), 1)
        b.inputs["Roughness"].default_value = r["rough"]
        b.inputs["Metallic"].default_value = r.get("metal", 0)
        bc.MATS[name] = m
    for name, c, metal, rough, glow in (("Deep teal glazing", "#0e3440", .42, .07, 0), ("LampLens", "#d5e6ef", .24, .15, 0),
            ("NavPort", "#e8361f", .2, .19, 0), ("NavStarboard", "#33d48c", .2, .19, 0), (INK, "#26313a", 0, .55, 0), (PAINT, "#efe9da", 0, .55, 0),
            ("LED green", "#38ff7a", 0, .4, 1.6), ("LED amber", "#ffb02a", 0, .4, 1.6), ("Bay lamp", "#ffeccd", 0, .4, 3.0),
            ("Tractor emitter", "#62ffe0", 0, .4, 2.4), ("Tractor coil", "#3fd0c0", 0, .4, 1.0)):
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        b = m.node_tree.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value = (*kit.lin(c), 1)
        b.inputs["Roughness"].default_value = rough
        b.inputs["Metallic"].default_value = metal
        if glow:
            b.inputs["Emission Color"].default_value = (*kit.lin(c), 1)
            b.inputs["Emission Strength"].default_value = glow
        bc.MATS[name] = m


def slab(w, h, corner, layers, material, cap=True, bend=None, name="Slab"):
    """Rounded plate, (inset, depth) from the rim in. Hull.put() adds the cuts it needs to bend."""
    corner = min(corner, w/2-1e-4, h/2-1e-4)
    if bend is None:
        bend = 1 if corner < .0065 else 2 if corner < .022 else 3 if corner < .05 else 6

    def loop(inset):
        c = max(.0005, corner-inset)
        hw, hh = w/2-inset-c, h/2-inset-c
        return [(sx*hw+c*math.cos(math.pi/2*(q+i/bend)), sz*hh+c*math.sin(math.pi/2*(q+i/bend)))
                for q, (sx, sz) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))) for i in range(bend+1)]
    rows = [[(x, -d, z) for x, z in loop(i)] for i, d in layers]
    n = len(rows[0])
    verts = [v for r in rows for v in r]
    faces = [(j*n+i, j*n+(i+1) % n, (j+1)*n+(i+1) % n, (j+1)*n+i) for j in range(len(rows)-1) for i in range(n)]
    if cap:
        faces.append(tuple((len(rows)-1)*n+i for i in range(n)))
    o = bc.mesh(name, verts, faces, material)
    b = bmesh.new()
    b.from_mesh(o.data)
    bmesh.ops.remove_doubles(b, verts=b.verts, dist=1e-5)
    b.normal_update()
    b.faces.ensure_lookup_table()
    if max(b.faces, key=lambda f: f.calc_area()).normal.y > .5:
        bmesh.ops.reverse_faces(b, faces=b.faces)
    b.to_mesh(o.data)
    b.free()
    return o


def cuts(o, dx, dz):
    """Slice a flat detail on a grid, so that it can be bent."""
    b = bmesh.new()
    b.from_mesh(o.data)
    for axis, step in ((0, dx), (2, dz)):
        if not step:
            continue
        lo, hi = min(v.co[axis] for v in b.verts), max(v.co[axis] for v in b.verts)
        n = math.ceil((hi-lo)/step)
        for k in range(1, n):
            co, no = [0, 0, 0], [0, 0, 0]
            co[axis], no[axis] = lo+(hi-lo)*k/n, 1
            bmesh.ops.bisect_plane(b, geom=b.verts[:]+b.edges[:]+b.faces[:], plane_co=co, plane_no=no, dist=1e-5)
    b.to_mesh(o.data)
    b.free()


def raised(w, h, corner, depth, material, edge=.006, base=-.012, **k):
    return slab(w, h, corner, [(0, base), (0, depth-edge), (edge*.3, depth-edge*.3), (edge, depth)], material, **k)


def rim(w, h, corner, width, depth, sunk, material, edge=.006, **k):
    """Frame: a raised border with a floor at `sunk` inside it."""
    return slab(w, h, corner, [(0, -.012), (0, depth-edge), (edge*.3, depth-edge*.3), (edge, depth), (width-edge, depth),
                               (width-edge*.3, depth-edge*.3), (width, depth-edge), (width, sunk)], material, **k)


def box(w, d, h, material, edge=.008, at=(0, 0, 0), turn=None):
    """Box with one soft chamfer, around its middle."""
    b = bmesh.new()
    bmesh.ops.create_cube(b, size=1)
    for v in b.verts:
        v.co = (v.co.x*w, v.co.y*d, v.co.z*h)
    bmesh.ops.bevel(b, geom=b.edges[:], offset=min(edge*.8, w*.4, d*.4, h*.4), segments=1, affect="EDGES")
    me = bpy.data.meshes.new("Box")
    b.to_mesh(me)
    b.free()
    me.materials.append(bc.mat(material))
    o = bpy.data.objects.new("Box", me)
    bpy.context.collection.objects.link(o)
    if turn is not None:
        me.transform(turn.to_4x4())
    return move(o, *at)


def merge(name, objects):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    if len(objects) > 1:
        bpy.ops.object.join()
    o = bpy.context.object
    o.name = o.data.name = name
    return o


def pipe(points, r, material, n=8, closed=False):
    c = bpy.data.curves.new("p", "CURVE")
    c.dimensions = "3D"
    c.bevel_depth = r
    c.bevel_resolution = max(1, n//4)
    c.resolution_u = 3
    s = c.splines.new("BEZIER")
    s.bezier_points.add(len(points)-1)
    s.use_cyclic_u = closed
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


class Hull:
    """Surface of revolution r(z) that details are bent onto."""

    def __init__(self, rows):
        z, r = zip(*rows)
        self.lo, self.hi = z[0], z[-1]
        self.f = PchipInterpolator(z, r)
        self.d = self.f.derivative()

    def r(self, z):
        return float(self.f(min(self.hi, max(self.lo, z))))

    def put(self, o, deg, z, lift=0.0, roll=0.0, inward=False):
        base, a0 = self.r(z), math.radians(deg)
        if o.name.startswith("Slab"):
            straight = abs(self.r(self.hi)-self.r(self.lo)) < 1e-6
            flat = abs(math.sin(roll)) < .5
            around_step, up_step = base*math.radians(5), None if straight else .10
            cuts(o, around_step if flat else up_step, up_step if flat else around_step)
        c, s = math.cos(roll), math.sin(roll)
        for v in o.data.vertices:
            x, d, h = v.co.x, -v.co.y+lift, v.co.z
            x, h = x*c-h*s, x*s+h*c
            zz = min(self.hi, max(self.lo, z+h))
            r, k = float(self.f(zz)), float(self.d(zz))
            q = math.hypot(1, k)
            if inward:
                x, d = -x, -d
            a = a0+x/base
            rr = r+d/q
            v.co = (rr*math.sin(a), -rr*math.cos(a), z+h-d*k/q)
        return o

    def seat(self, o, deg, z, lift=0.0, roll=0.0):
        """Stiff: turned to the surface, not bent."""
        r, k = self.r(z), float(self.d(min(self.hi, max(self.lo, z))))
        turn = Matrix.Rotation(math.radians(deg), 4, "Z") @ Matrix.Translation((0, -r, z)) @ Matrix.Rotation(math.atan(k), 4, "X")
        o.data.transform(turn @ Matrix.Translation((0, -lift, 0)) @ Matrix.Rotation(-roll, 4, "Y"))
        return o


def ring(z0, z1, r, material, edge=.008, n=96, core=None):
    """Closed belt with chamfered edges."""
    core = r-.05 if core is None else core
    e = edge*.8
    return lathe("Ring", [(z0, core), (z0, r-e), (z0+e, r), (z1-e, r), (z1, r-e), (z1, core)], material, n)


def bead(z, r, thick, material, n=72, sides=5):
    """The outer half of a wire hoop."""
    rows = [(z-thick*math.cos(math.pi*i/sides), r+thick*(math.sin(math.pi*i/sides)*1.25-.25)) for i in range(sides+1)]
    return lathe("Bead", rows, material, n)


def around(make, count, start=0.0):
    out = []
    for i in range(count):
        for o in make(i):
            o.data.transform(Matrix.Rotation(math.tau*i/count+start, 4, "Z"))
            out.append(o)
    return out


def flange(z, r, sign, out, bolts=16):
    """The coupling ring of the stack family: machined ring, latch blocks and a dark gasket."""
    a, b = sorted((z, z-sign*.10))
    out.append(ring(a, b, r, STEEL, .010))
    inner = z-sign*.10
    out.append(bead(inner-sign*.004, r-.022, .016, GUN))

    def dog(i):
        items = [raised(.105, .056, .008, .006, GUN, .003)]
        items = [Hull([(-9, r-.001), (9, r-.001)]).put(o, 0, z-sign*.05) for o in items]
        if i % 2 == 0:
            items.append(move(hexbolt("Bolt", .012, .012, WORN), 0, -r+.001, z-sign*.05) if r < 1 else move(hexbolt("Bolt", .014, .011, WORN), 0, -r+.004, z-sign*.05))
        return items
    out += around(dog, bolts)


def handle(w, r=.014, stand=.055, material=ORANGE):
    """Bar on two feet, along x."""
    return merge("Handle", [pipe([(-w/2, .0, 0), (-w/2, -stand*.75, 0), (-w/2+.025, -stand, 0), (w/2-.025, -stand, 0), (w/2, -stand*.75, 0), (w/2, 0, 0)], r, material),
                            move(knob("Foot", r*1.9, .012, GUN, 14), -w/2), move(knob("Foot", r*1.9, .012, GUN, 14), w/2)])


def bricks(row, count, r0, r1, z, shift, rng, out, gap=.008, thick=.016):
    """One ring of floor tiles that look down."""
    step = math.tau/count
    for i in range(count):
        a0, a1 = (i+shift)*step+gap/max(r1, .1)/2, (i+1+shift)*step-gap/max(r1, .1)/2
        n = max(2, int((a1-a0)/.16))
        v, f, e = [], [], .004
        for inset, h in ((0, z+thick), (0, z+e), (e, z)):
            for r, order in ((r0+gap/2+inset, 1), (r1-gap/2-inset, -1)):
                pts = [a0+inset/max(r, .05)+(a1-a0-2*inset/max(r, .05))*k/n for k in range(n+1)]
                v += [(r*math.sin(a), -r*math.cos(a), h) for a in pts[::order]]
        m = 2*(n+1)
        for j in range(2):
            f += [(j*m+k, j*m+(k+1) % m, (j+1)*m+(k+1) % m, (j+1)*m+k) for k in range(m)]
        f += [(2*m+k, 2*m+k+1, 2*m+m-2-k, 2*m+m-1-k) for k in range(n)]
        o = bc.mesh("Brick", v, f, rng.choice(TILES), False)
        bc.weld(o)
        if o.data.polygons and sum(p.normal.z*p.area for p in o.data.polygons) > 0:
            o.data.flip_normals()
        out.append(o)


# ------------------------------------------------------------------ P-02
def duo():
    rng = random.Random(42)
    H = Hull(DUO)
    out = []
    # Pressure hull, tiled skirt, coupling ring with the tunnel to the next part.
    out.append(lathe("Hull", [(z, H.r(z)) for z in [-.47+1.19*i/12 for i in range(13)]], WHITE, 96))
    skirt = Hull([(-.80, .985), (-.785, 1.012), (-.75, 1.030), (-.62, 1.031), (-.47, 1.008)])
    out.append(lathe("Tile bed", [(z, skirt.r(z)-.004) for z in (-.80, -.785, -.75, -.68, -.62, -.54, -.47)]+[(-.462, .98)], GUN, 96))
    out.append(lathe("Floor bed", [(-.788, 0), (-.788, .99)], GUN, 64))
    out[-1].data.flip_normals() if out[-1].data.polygons[0].normal.z > 0 else None
    for k, (z0, z1, count) in enumerate(((-.772, -.632, 36), (-.624, -.484, 36))):
        w = math.tau*1.03/count-.009
        for i in range(count):
            t = slab(w, z1-z0, .010, [(0, -.004), (0, .012), (.0015, .0165), (.005, .0185)], rng.choice(TILES))
            out.append(skirt.put(t, (i+.5*k)*360/count, (z0+z1)/2))
    for row, (r0, r1, count) in enumerate(((.0, .15, 1), (.15, .36, 8), (.36, .57, 14), (.57, .78, 20), (.78, .985, 28))):
        if row:
            bricks(row, count, r0, r1, -.80, .5*(row % 2), rng, out)
        else:
            cap = lathe("Nose tile", [(-.784, .143), (-.796, .143), (-.80, .139), (-.80, 0)], TILES[1], 24)
            out.append(cap)
    out.append(bead(-.468, 1.006, .013, ORANGE))
    out.append(lathe("Waist", [(-.452, H.r(-.452)-.01), (-.452, H.r(-.452)+.006), (-.405, H.r(-.405)+.006), (-.405, H.r(-.405)-.01)], TEAL, 96))
    flange(.80, .69, 1, out, 12)
    out.append(lathe("Neck", [(.600, H.r(.6)-.01), (.604, H.r(.604)+.012), (.690, .682), (.70, .670)], GUN, 96))
    out.append(lathe("Lid", [(.79, .645), (.80, .640), (.80, .46), (.792, .45), (.776, .44), (.776, .33), (.786, .32), (.790, .31), (.790, 0)], STEEL, 64))
    out.append(lathe("Lid seal", [(.774, .425), (.785, .415), (.785, .365), (.774, .355)], RUBBER, 64))
    out.append(lathe("Lid cap", [(.788, .235), (.7965, .230), (.7965, 0)], GUN, 48))
    for i in range(3):
        a = i*math.tau/3+.3
        out.append(box(.12, .035, .010, ORANGE, .003, (0, 0, 0)))
        out[-1].data.transform(Matrix.Rotation(a, 4, "Z") @ Matrix.Translation((.17, 0, .7955)))

    # The windscreen: one dark visor band, four panes in it, a brow against the glare.
    zc, h = (PANE_Z[0]+PANE_Z[1])/2, PANE_Z[1]-PANE_Z[0]
    base = H.r(zc)
    width = lambda deg: math.radians(deg)*base
    edge = PANES[1][0]+PANES[1][1]/2+3.6
    out.append(H.put(raised(width(2*edge), h+.112, .11, .020, GUN, .010), 0, zc))
    for s in (-1, 1):
        for deg, wide in PANES:
            w = width(wide)
            out.append(H.put(rim(w+.032, h+.032, .070, .020, .042, .012, STEEL, .005), s*deg, zc))
            out.append(H.put(slab(w-.004, h-.004, .052, [(0, .012), (0, .024), (.004, .0265)], RUBBER), s*deg, zc))
            out.append(H.put(slab(w-.030, h-.030, .042, [(0, .02), (0, .0285), (.003, .0300)], "Deep teal glazing"), s*deg, zc))
            for x in (-.5, .5):
                for z in (-.5, .5):
                    out.append(H.seat(hexbolt("Pane bolt", .0085, .008, WORN), s*deg+math.degrees(x*(w+.040)/base*.955), zc+z*(h+.040)*.93, .034))
    brow = raised(width(2*edge-6), .040, .016, .075, WHITE, .012)
    out.append(H.put(brow, 0, PANE_Z[1]+.075))
    out.append(H.put(raised(width(2*edge-9), .012, .004, .079, ORANGE, .003), 0, PANE_Z[1]+.068))
    # A wiper. Only on the pilot's side (+X).
    out.append(H.seat(knob("Wiper pivot", .024, .066, GUN, 20), 6.5, PANE_Z[0]-.030))
    arm = pipe([(0, -.060, 0), (.05, -.068, .055), (.155, -.060, .165)], .0065, STEEL, 8)
    blade = box(.012, .014, .27, RUBBER, .003, (0, 0, 0), Matrix.Rotation(-.25, 3, "Y"))
    out.append(H.seat(merge("Wiper", [arm, move(blade, .155, -.047, .165)]), 6.5, PANE_Z[0]-.030, .0))

    # Portholes left and right.
    deg, z, r = PORTHOLE
    for s in (-1, 1):
        for profile, m in (([(-.03, r+.058), (.022, r+.058), (.032, r+.048), (.036, r+.036), (.036, r+.012), (.030, r+.006), (.012, r+.004)], GUN),
                           ([(.010, r+.010), (.042, r+.008), (.045, r+.002), (.040, r-.004), (.012, r-.006)], TEAL),
                           ([(.014, r), (.020, r*.7), (.022, 0)], "Deep teal glazing")):
            out.append(H.seat(lathe("Porthole", profile, m, 36, turn=RX), s*deg, z))
        for k in range(8):
            a = k*math.tau/8+.39
            out.append(H.seat(move(hexbolt("Port bolt", .0095, .010, WORN), (r+.030)*math.cos(a), 0, (r+.030)*math.sin(a)), s*deg, z, .033))

    # Two hatches. The plates say whose is whose.
    for at, z, high, text in ((0, -.207, .335, "PILOT"), (180, -.115, .52, "NOT THE PILOT")):
        out.append(H.put(rim(.70, high+.06, .075, .040, .042, .010, GUN, .008), at, z))
        out.append(H.put(raised(.602, high-.038, .045, .034, SERVICE, .008), at, z))
        for s in (-1, 1):
            for k in (-1, 1):
                out.append(H.seat(hexbolt("Hatch bolt", .011, .011, WORN), at+s*17.3, z+k*(high/2-.055), .032))
            out.append(H.seat(box(.05, .035, .085, STEEL, .008), at-20.2, z+s*(high/2-.075), .045))
            out.append(H.seat(box(.066, .030, .036, ORANGE, .008), at+20.0, z+s*(high/2-.085), .042))
        low = z-high/2+.085 if at else z-.045
        out.append(H.seat(handle(.30, .0130, .030), at, low, .032))
        if at:
            out.append(H.seat(lathe("Hatch port", [(-.01, .098), (.018, .098), (.025, .090), (.025, .076), (.010, .070)], GUN, 28, turn=RX), at, z+.105, .032))
            out.append(H.seat(lathe("Hatch glass", [(.012, .073), (.015, .04), (.016, 0)], "Deep teal glazing", 28, turn=RX), at, z+.105, .032))
            plate_z, size = z-.055, .040
        else:
            plate_z, size = z+.075, .052
        t = label(text, size, .0012, PAINT)
        w = max(v.co.x for v in t.data.vertices)*2+.07
        out.append(H.put(raised(w, size+.038, .012, .040, TEAL, .003), at, plate_z))
        out.append(H.put(t, at, plate_z, .0412))

    # Landing lights, position lights, rails and service gear.
    for s in (-1, 1):
        out.append(H.seat(box(.205, .13, .150, GUN, .022), s*35, -.250, .030))
        out.append(H.seat(rim(.175, .120, .034, .014, .016, .004, STEEL, .004), s*35, -.250, .092))
        for x in (-.038, .038):
            out.append(H.seat(move(lathe("Lens", [(-.004, .033), (.006, .031), (.012, .018), (.014, 0)], "LampLens", 24, turn=RX), x), s*35, -.250, .098))
        out.append(H.seat(lathe("Nav foot", [(-.02, .066), (.020, .064), (.034, .050), (.034, .040)], GUN, 32, turn=RX), s*90, -.215))
        out.append(H.seat(lathe("Nav lens", [(.026, .041), (.046, .037), (.060, .022), (.064, 0)], "NavPort" if s < 0 else "NavStarboard", 32, turn=RX), s*90, -.215))
        rail = handle(.40, .0125, .055, WORN)
        out.append(H.seat(rail, s*62, -.215, 0, math.pi/2))
        # Service bay: a teal cover, louvres under it.
        out.append(H.put(raised(.30, .25, .030, .018, TEAL, .006), s*127, -.225))
        for x in (-.12, .12):
            for k in (-.095, .095):
                out.append(H.seat(hexbolt("Cover bolt", .010, .008, WORN), s*127+math.degrees(x/.97), -.225+k, .017))
        for k in range(5):
            out.append(H.put(raised(.21, .017, .006, .034, GUN, .004), s*127, -.302+k*.034))
        # Feed line from the tile bed to the neck.
        x = s*151
        line = [Vector(polar(x, H.r(q)+.030, q)) for q in (-.40, -.2, .0, .2, .4, .57)]
        out.append(pipe(line, .0155, COPPER))
        for q in (-.33, .02, .36):
            out.append(H.seat(box(.066, .070, .036, STEEL, .008), x, q, .020))
        # Tie-down eyes on the shoulder.
        out.append(H.seat(box(.075, .05, .055, ORANGE, .010), s*78, .535, .018))
        out.append(H.seat(box(.075, .05, .055, ORANGE, .010), s*140, .535, .018))
    out.append(H.put(label("THIS SIDE DOWN", .030, .0012, INK), 48, -.372, .0012))
    out.append(H.put(label("NO STEP", .030, .0012, INK), -47, -.372, .0012))
    return out


# ------------------------------------------------------------------ S-19
def big_booster():
    out = []
    skin = .985
    H = Hull([(-3.3, skin), (3.3, skin)])
    ogive = [(1.42, skin), (1.70, .972), (2.0, .922), (2.3, .822), (2.6, .665), (2.85, .478), (3.03, .295), (3.12, .165)]
    N = Hull(ogive)
    joints = (-2.30, -1.37, -.44, .49, 1.42)
    # Four grain segments, a clevis joint between each two.
    out.append(lathe("Casing", [(joints[0]+(joints[4]-joints[0])*i/2, skin) for i in range(3)], WHITE, 96))
    for k, z in enumerate(joints):
        out.append(ring(z-.080, z+.080, 1.018, GUN, .010, 96))
        for s in (-1, 1):
            out.append(ring(z+s*.066-.018, z+s*.066+.018, 1.046, STEEL, .007, 96))
            out.append(bead(z+s*.092, skin+.004, .010, WORN if k % 2 else COPPER))
        out += around(lambda i: [move(hexbolt("Joint pin", .0155, .014, WORN), 0, -1.017, z)], 40)
        if k in (1, 2, 3):
            out += around(lambda i: [Hull([(-9, 1.045), (9, 1.045)]).seat(box(.10, .024, .115, ORANGE, .008), 0, z, -.006)], 8, math.tau/16)
    # Colour: a broad orange belt under the nose, a teal one over the skirt.
    for z0, z1, m in ((1.06, 1.31, ORANGE), (-2.16, -1.98, TEAL)):
        out.append(lathe("Band", [(z0, skin-.01), (z0, skin+.004), (z1, skin+.004), (z1, skin-.01)], m, 96))
    # Ogive: two gores and a cap, the seam where they are bolted.
    out.append(lathe("Nose", [(1.42+(2.60-1.42)*i/9, N.r(1.42+(2.60-1.42)*i/9)) for i in range(10)], WHITE, 96))
    out.append(lathe("Nose tip", [(2.60+(3.12-2.60)*i/6, N.r(2.60+(3.12-2.60)*i/6)) for i in range(7)], ORANGE, 96))
    out.append(N.put(raised(math.tau*N.r(2.6), .052, .001, .012, STEEL, .004), 0, 2.60))
    out += around(lambda i: [N.seat(hexbolt("Nose bolt", .012, .010, WORN), 0, 2.60, .011)], 24)
    out.append(lathe("Cap", curve([(3.10, .186), (3.125, .172), (3.165, .118), (3.19, .055), (3.20, 0)], 10), STEEL, 48))
    # Separation motors, two groups of three, facing away from the rocket they hang on.
    for deg in (-32, 32):
        out.append(N.put(raised(.50, .30, .055, .022, GUN, .008), deg, 1.80))
        for x in (-.145, 0, .145):
            bell = lathe("Sep motor", [(-.02, .036), (.040, .040), (.088, .056), (.092, .054), (.086, .049), (.030, .026), (.026, 0)], PATINA, 24, turn=RX)
            out.append(N.seat(move(bell, x, 0, .02), deg, 1.80, .015))
            out.append(N.seat(move(knob("Sep collar", .052, .012, ORANGE, 24), x, 0, .02), deg, 1.80, .020))
        out.append(N.put(label("KEEP CLEAR", .036, .0012, PAINT), deg, 1.695, .0226))
    # Systems tunnel along the back, boxes on it.
    out.append(H.put(raised(.21, 3.60, .02, .072, SERVICE, .010), 180, -.42))
    out.append(H.put(raised(.10, 3.44, .02, .080, GUN, .005), 180, -.42))
    for z in (-1.85, -.90, .03, .97):
        out.append(H.seat(box(.27, .10, .11, STEEL, .012), 180, z, .041))
        for x in (-.105, .105):
            out.append(H.seat(move(hexbolt("Tunnel bolt", .012, .010, WORN), x), 180, z, .089))
    # Rate box and pressure line on the front, small print.
    out.append(H.put(rim(.40, .56, .040, .026, .036, .014, GUN, .006), 24, .04))
    out.append(H.put(raised(.33, .49, .022, .022, SERVICE, .004), 24, .04))
    dial = [lathe("Dial rim", [(-.01, .092), (.020, .092), (.026, .086), (.026, .076), (.012, .072)], STEEL, 28, turn=RX), lathe("Dial", [(.012, .076), (.013, 0)], GUN, 28, turn=RX)]
    for i in range(9):
        a = math.radians(-120+30*i)
        dial.append(box(.006, .003, .016, PAINT if i < 6 else ORANGE, .001, (.058*math.sin(a), -.014, .058*math.cos(a)), Matrix.Rotation(a, 3, "Y")))
    a = math.radians(98)
    dial.append(box(.007, .004, .058, ORANGE, .001, (.024*math.sin(a), -.0165, .024*math.cos(a)), Matrix.Rotation(a, 3, "Y")))
    dial.append(move(knob("Hub", .010, .021, WORN, 12, .002)))
    out.append(H.seat(merge("Gauge", dial), 24, .150, .022))
    out.append(H.put(label("PSI", .026, .001, INK), 24, .030, .0232))
    # The switch: ON is a big lever, the place for OFF is a blank plate.
    out.append(H.put(raised(.105, .13, .012, .030, GUN, .004), 24-3.9, -.095))
    out.append(H.seat(box(.026, .06, .070, ORANGE, .008), 24-3.9, -.078, .050))
    out.append(H.put(raised(.105, .13, .012, .027, STEEL, .003), 24+3.9, -.095))
    for x in (-.040, .040):
        for z in (-.050, .050):
            out.append(H.seat(hexbolt("Blank screw", .006, .005, WORN), 24+3.9+math.degrees(x/skin), -.095+z, .026))
    out.append(H.put(label("ON", .026, .001, INK), 24-3.9, -.012, .0232))
    line = [polar(24, skin+.022, z) for z in (.31, .36)]+[polar(d, skin+.028, z) for d, z in ((21.5, .60), (18, .8), (17, 1.0), (17, 1.36))]
    line = [polar(24, skin+.030, .30), polar(24, 1.066, .42), polar(24, 1.066, .56), polar(24, skin+.034, .68), polar(24, skin+.030, 1.0), polar(24, skin+.030, 1.35)]
    # Aft skirt: a flared cone with ribs and four hold-down shoes; the nozzle hangs inside it.
    S = Hull([(-3.10, 1.040), (-2.95, 1.030), (-2.55, .995), (-2.38, .985)])
    out.append(lathe("Skirt", [(z, S.r(z)) for z in (-3.10, -3.02, -2.95, -2.75, -2.55, -2.38)], WHITE, 96))
    out.append(lathe("Skirt lip", [(-3.09, 1.0), (-3.118, 1.006), (-3.13, 1.018), (-3.13, 1.040), (-3.118, 1.050), (-3.03, 1.050), (-3.02, 1.04), (-3.02, 1.02)], STEEL, 96))
    out.append(lathe("Skirt inside", [(-2.42, .30), (-2.42, .90), (-2.60, .955), (-3.09, 1.002)], GUN, 96))
    if sum(p.normal.z*p.area for p in out[-1].data.polygons) > 0:
        out[-1].data.flip_normals()
    out += around(lambda i: [S.put(raised(.036, .52, .012, .028, STEEL, .006), 0, -2.735)] if i % 6 != 3 else [], 24)
    for i in range(4):
        d = 45+90*i
        out.append(S.put(raised(.25, .40, .030, .034, GUN, .008), d, -2.80))
        out.append(S.seat(box(.17, .10, .20, ORANGE, .016), d, -2.95, -.008))
        out.append(S.seat(move(hexbolt("Hold-down", .030, .012, WORN), 0, 0, .10), d, -2.80, .032))
    out += around(lambda i: [box(.026, .16, .30, STEEL, .006, (0, -.88, -2.60))], 12, math.tau/24)
    # Nozzle: throat, bell with cooling bands, ceramic lining, boot.
    bell = [(-3.20, .735), (-3.12, .722), (-3.0, .690), (-2.86, .632), (-2.74, .560), (-2.62, .462), (-2.52, .385), (-2.42, .350)]
    B = Hull(bell)
    out.append(lathe("Bell", [(z, B.r(z)) for z in [-3.20+.78*i/10 for i in range(11)]], PATINA, 96))
    out.append(lathe("Lining", [(z, B.r(z)-.040) for z in [-2.42-.775*i/9 for i in range(10)]]+[(-3.20, .70), (-3.20, .735)], CERAMIC, 96))
    out.append(lathe("Throat", [(-2.43, .32), (-2.44, .10), (-2.40, 0)], RUBBER, 48))
    if sum(p.normal.z*p.area for p in out[-1].data.polygons) > 0:
        out[-1].data.flip_normals()
    for z in (-3.17, -3.04, -2.90, -2.77):
        out.append(bead(z, B.r(z)+.004, .016, COPPER if z > -3.1 else WORN, 72))
    out.append(lathe("Boot", curve([(-2.62, .47), (-2.57, .60), (-2.60, .68), (-2.53, .76), (-2.56, .84), (-2.47, .93)], 13), RUBBER, 72))
    if sum(p.normal.z*p.area for p in out[-1].data.polygons) > 0:
        out[-1].data.flip_normals()
    for s in (-1, 1):
        for a in (0, 90):
            o = pipe([(s*.80, 0, -2.52), (s*.60, 0, -2.86)], .030, STEEL, 12)
            o.data.transform(Matrix.Rotation(math.radians(a+20), 4, "Z"))
            out.append(o)
    # Lifting eyes, rivet straps and the stencilled remarks that must stay sharp.
    for d in (-90, 0, 90, 180):
        out.append(N.seat(box(.10, .07, .075, ORANGE, .012), d+45, 1.545, .018))
    out.append(H.put(label("GRAIN 1900 KG", .046, .0012, INK), -45, -1.20, .0012))
    return out


# ------------------------------------------------------------------ G-06
SKIN = 1.462
HALF_W, OPEN_Z = 1.10, 1.05
A_OPEN = math.degrees(math.asin(HALF_W/SKIN))        # 48.8
A_HINGE, R_HINGE = 50.6, 1.516
DOOR_Z = 1.092
BACK = .10
SLOT_X, SLOT_Y, SLOT_Z = .735, -.60, (-.550, .490)
FLOOR, SHELF, CEIL = -.93, 0.0, .95
EMIT_Y = .012


def deck(z0, z1, front, material, edge=.006, back=BACK, half=HALF_W):
    """Floor that follows the round front of the hull."""
    a = math.asin(half/front)
    n = 28
    line = [(front*math.sin(-a+2*a*i/n), -front*math.cos(-a+2*a*i/n)) for i in range(n+1)]+[(half, back), (-half, back)]
    m = len(line)
    v = [(x, y, z) for z in (z0, z1) for x, y in line]
    f = [(i, (i+1) % m, m+(i+1) % m, m+i) for i in range(m)]
    f += [tuple(reversed(range(m))), tuple(range(m, 2*m))]
    return bc.mesh("Deck", v, f, material, False)


def bay():
    """Everything of the hold that stands still."""
    H = Hull([(-1.5, SKIN), (1.5, SKIN)])
    out = []
    # Skin round the back, a full belt above and below the doors.
    n = 96
    a0, a1 = math.radians(A_OPEN), math.tau-math.radians(A_OPEN)
    rows = [-1.12+2.24*i/6 for i in range(7)]
    v = [(SKIN*math.sin(a0+(a1-a0)*i/n), -SKIN*math.cos(a0+(a1-a0)*i/n), z) for z in rows for i in range(n+1)]
    f = [(j*(n+1)+i, j*(n+1)+i+1, (j+1)*(n+1)+i+1, (j+1)*(n+1)+i) for j in range(6) for i in range(n)]
    out.append(bc.mesh("Skin", v, f, WHITE))
    for s in (-1, 1):
        flange(s*1.40, 1.55, s, out, 24)
        lo, hi = sorted((s*1.095, s*1.31))
        out.append(ring(lo, hi, SKIN+.004, GUN, .006, 128, SKIN-.03))
        out += around(lambda i: [H.seat(box(.150, .070, .118, TEAL if s < 0 else WHITE, .012), 0, s*1.215, .036)], 32, math.tau/64)
        out.append(bead(s*1.135, SKIN+.012, .013, ORANGE, 96))
        out.append(lathe("Lid", [(s*1.392, 1.50), (s*1.40, 1.47), (s*1.40, .62), (s*1.390, .60), (s*1.390, 0)], STEEL, 96))
        if out[-1].data.polygons[-1].normal.z*s < 0:
            out[-1].data.flip_normals()
        out.append(lathe("Lid seal", [(s*1.388, .56), (s*1.398, .55), (s*1.398, .50), (s*1.388, .49)], RUBBER, 64))
        if sum(p.normal.z*p.area for p in out[-1].data.polygons)*s < 0:
            out[-1].data.flip_normals()
    # The room: floor on a plinth, ceiling with a coffer, side walls, back wall.
    out.append(deck(-1.10, FLOOR, 1.440, GUN))
    out.append(deck(CEIL, 1.10, 1.440, GUN))
    out.append(deck(SHELF-.030, SHELF+.030, 1.425, GUN))
    F = Hull([(-1.5, 1.441), (1.5, 1.441)])
    for z, r, h in ((-1.015, 1.441, .085), (0, 1.426, .044)):
        out.append(Hull([(-2, r), (2, r)]).put(raised(2*r*math.asin(1.075/r), h, .008, .006, STRIPE, .002), 0, z))
    out.append(F.put(raised(2*1.441*math.asin(1.075/1.441), .085, .008, .006, TEAL, .002), 0, 1.00))
    front = -math.sqrt(SKIN**2-HALF_W**2)
    for s in (-1, 1):
        wall = slab(BACK-front, 2.10, .004, [(0, -.02), (0, 0)], LINER)
        wall.data.transform(Matrix.Translation((s*HALF_W, (BACK+front)/2, 0)) @ Matrix.Rotation(-s*math.pi/2, 4, "Z"))
        out.append(wall)
        # Jamb: covers the edge between skin and wall, the door seal lies on it.
        out.append(H.put(raised(.085, 2.19, .010, .012, GUN, .004, base=-.05), s*(A_OPEN+1.55), 0))
        out.append(box(.036, .030, 2.02, RUBBER, .010, (s*(HALF_W-.008), front-.012, .01)))
    out.append(slab(2*HALF_W, 2.10, .004, [(0, -.02), (0, 0)], LINER))
    move(out[-1], 0, BACK, 0)
    # Posts between the cells carry the light strips; the walls have the outer ones.
    for level, (z0, z1) in enumerate(((FLOOR, SHELF-.03), (SHELF+.03, CEIL))):
        mid, tall = (z0+z1)/2, z1-z0
        for x in (-SLOT_X/2, SLOT_X/2):
            out.append(box(.050, .085, tall, STEEL, .008, (x, -1.16, mid)))
            out.append(box(.062, .06, .05, ORANGE, .008, (x, -1.179, z0+.026)))
            out.append(box(.062, .06, .05, ORANGE, .008, (x, -1.179, z1-.026)))
            out.append(box(.036, .036, tall, GUN, .006, (x, -.30, mid)))
            for z in (mid-.22, mid+.20):
                out.append(box(.020, .80, .034, STEEL, .006, (x, -.72, z)))
            for s in (-1, 1):
                out.append(box(.007, .020, tall-.22, "Bay lamp", .002, (x+s*.0262, -1.155, mid)))
        for s in (-1, 1):
            x = s*HALF_W
            out.append(box(.030, .055, tall-.10, GUN, .008, (x-s*.012, -.905, mid)))
            out.append(box(.007, .026, tall-.20, "Bay lamp", .002, (x-s*.0295, -.905, mid)))
            for z in (mid-.22, mid+.20):
                out.append(box(.022, .84, .045, STEEL, .007, (x-s*.010, -.42, z)))
            for y in (-.70, -.10):
                out.append(box(.030, .055, .05, ORANGE, .008, (x-s*.012, y, z0+.10)))
        for k in range(3):
            x = (k-1)*SLOT_X
            i = level*3+k
            # Tread mat with four yellow corner marks.
            out.append(slab(.640, .86, .02, [(0, -.004), (0, .006), (.004, .010)], "Tread mat"))
            out[-1].data.transform(Matrix.Translation((x, -.60, z0)) @ Matrix.Rotation(-math.pi/2, 4, "X"))
            for sx in (-1, 1):
                for sy in (-1, 1):
                    out.append(box(.10, .020, .006, "Pip yellow", .001, (x+sx*.255, -.60+sy*.305, z0+.0125)))
                    out.append(box(.020, .10, .006, "Pip yellow", .001, (x+sx*.295, -.60+sy*.265, z0+.0150)))
            # Back wall of the cell: panel, number, load limit, state lamp.
            out.append(slab(.66, tall-.10, .035, [(0, -.004), (0, .010), (.004, .016), (.010, .018)], SERVICE))
            move(out[-1], x, BACK, mid)
            z = z1-.125
            out.append(move(slab(.150, .115, .014, [(0, .010), (0, .026), (.003, .028)], TEAL), x-.215, BACK, z))
            out.append(move(label(str(i+1), .088, .0012, PAINT), x-.215, BACK-.0292, z))
            out.append(move(label("MAX 80 KG", .034, .0012, INK), x+.055, BACK-.0192, z))
            out.append(move(knob("Lamp cup", .020, .030, GUN, 16), x+.235, BACK, z))
            out.append(move(knob("Lamp", .013, .036, "LED green", 14, .005), x+.235, BACK, z))
            out.append(move(slab(.56, .040, .004, [(0, .010), (0, .022), (.002, .023)], STRIPE), x, BACK, z0+.115))
        # Ceiling lights over each row.
        for k in range(3):
            out.append(box(.50, .075, .030, GUN, .008, ((k-1)*SLOT_X, -.96, z1-.012)))
            out.append(box(.46, .045, .010, "Bay lamp", .003, ((k-1)*SLOT_X, -.96, z1-.0285)))
    # Hinges: fixed knuckles on the hull.
    for s in (-1, 1):
        x, y, _ = polar(s*A_HINGE, R_HINGE, 0)
        for z in (-.86, -.05, .76):
            for dz in (-.105, .105):
                out.append(lathe("Knuckle", band(z+dz-.048, z+dz+.048, .029, .006), STEEL, 20, at=(x, y, 0)))
                out[-1].data.transform(Matrix.Identity(4))
                out.append(H.seat(box(.10, .062, .086, GUN, .008), s*(A_HINGE+2.4), z+dz, .020))
            out.append(lathe("Pin", [(z-.165, 0), (z-.165, .013), (z+.165, .013), (z+.165, 0)], WORN, 14, at=(x, y, 0)))
    # Round the back: bands, ribs, cover plates, lines, ladder rungs, lamps.
    side = lambda lo, hi, z, h, m, lift: H.put(raised(math.radians(hi-lo)*SKIN, h, .004, lift, m, .002), (lo+hi)/2, z)
    for z in (-.985, .985):
        out.append(side(57, 303, z, .15, TEAL, .004))
        for e in (-.088, .088):
            out.append(side(57, 303, z+e, .012, ORANGE, .007))
    for d in range(60, 301, 20):
        if d in (180,):
            continue
        out.append(H.put(raised(.055, 1.74, .014, .024, STEEL if d in (60, 300) else WHITE, .007), d, 0))
        for z in (-.80, -.4, 0, .4, .80):
            out.append(H.seat(hexbolt("Rib bolt", .012, .009, WORN), d, z, .023))
    for s in (-1, 1):
        out.append(H.put(rim(.36, .50, .040, .030, .034, .012, GUN, .007), s*90, -.42))
        out.append(H.put(raised(.292, .432, .020, .026, SERVICE, .006), s*90, -.42))
        out.append(H.seat(handle(.16, .011, .040), s*90, -.52, .026))
        out.append(H.put(raised(.30, .19, .025, .022, GUN, .006), s*90, .60))
        for k in range(4):
            out.append(H.put(raised(.25, .020, .007, .036, STEEL, .005), s*90, .54+k*.040))
        for k, m in ((168, COPPER), (172, COPPER), (176.5, GUN)):
            d = 180+s*(180-k)
            out.append(pipe([polar(d, SKIN+.030, z) for z in (-1.09, -.55, 0, .55, 1.09)], .018, m))
        for z in (-.75, -.25, .25, .75):
            out.append(H.seat(box(.29, .070, .045, STEEL, .008), 180+s*8.3, z, .020))
        out.append(H.seat(box(.10, .055, .13, GUN, .012), s*56, .86, .020))
        out.append(H.seat(lathe("Door lamp", [(.0, .030), (.018, .028), (.030, .016), (.034, 0)], "LED amber", 20, turn=RX), s*56, .885, .046))
        for d in (70, 110, 150):
            out.append(H.seat(box(.12, .052, .075, ORANGE, .012), s*d, 1.215, .058))
    for z in (-.72, -.36, 0, .36, .72):
        out.append(H.seat(handle(.34, .0135, .062, WORN), 130, z))
    return out


def leaf(s):
    """One door. s = 1 is DoorL (x > 0)."""
    D = Hull([(-2, 1.488), (2, 1.488)])
    lo, hi = .16, 47.6
    mid, arc = s*(lo+hi)/2, math.radians(hi-lo)*1.488
    out = []
    tall = 2*DOOR_Z
    skin = lambda: raised(arc, tall, .014, .012, TEAL, .005, base=0)
    out.append(D.put(skin(), mid, 0))
    back = slab(arc, tall, .014, [(0, 0), (0, .009), (.0015, .0125), (.005, .014)], LINER)
    out.append(D.put(back, mid, 0, inward=True))
    # Outside: border, two belts, a diagonal brace in each field.
    out.append(D.put(slab(arc-.02, tall-.02, .030, [(0, .008), (0, .022), (.002, .025), (.006, .026), (.046, .026), (.050, .025), (.052, .022), (.052, .008)], STEEL, cap=False), mid, 0))
    for z in (-.36, .36):
        out.append(D.put(raised(arc-.12, .060, .006, .025, STEEL, .005, base=0), mid, z))
        for x in (-.42, -.21, 0, .21, .42):
            out.append(D.seat(hexbolt("Rib bolt", .011, .008, WORN), mid+math.degrees(x/1.488), z, .024))
    # The seam: warning stripe, dogs and one long orange handle.
    seam = s*(lo+4.55)
    out.append(D.put(raised(.105, tall-.14, .004, .020, STRIPE, .002, base=0), seam, 0))
    for z in (-.82, -.55, .55, .82):
        out.append(D.seat(box(.095, .036, .060, GUN, .009), s*(lo+2.3), z, .026))
        out.append(D.seat(move(hexbolt("Dog bolt", .013, .008, WORN), 0), s*(lo+2.3), z, .043))
    bar = handle(.44, .0145, .040)
    out.append(D.seat(bar, s*(lo+10.2), -.02, .012, math.pi/2))
    # Inside: ribs and the seal.
    for z in (-.72, 0, .72):
        out.append(D.put(raised(arc-.16, .060, .010, .026, STEEL, .006, base=0), mid, z, .0, inward=True))
    for x in (-.40, .0, .40):
        out.append(D.put(raised(.050, tall-.16, .010, .022, WHITE, .006, base=0), mid+math.degrees(x/1.488), 0, .0, inward=True))
    # Hinge arms and moving knuckles.
    x, y, _ = polar(s*A_HINGE, R_HINGE, 0)
    for z in (-.86, -.05, .76):
        out.append(lathe("Door knuckle", band(z-.052, z+.052, .029, .006), GUN, 20, at=(x, y, 0)))
        ex, ey, _ = polar(s*42.5, 1.516, 0)
        arm = box(math.hypot(x-ex, y-ey), .026, .098, GUN, .007, (0, 0, 0))
        arm.data.transform(Matrix.Translation(((x+ex)/2, (y+ey)/2, z)) @ Matrix.Rotation(math.atan2(y-ey, x-ex), 4, "Z"))
        out.append(arm)
        for d in (43.4, 45.4):
            out.append(D.seat(hexbolt("Arm bolt", .012, .009, WORN), s*d, z, .040))
    if s > 0:
        out.append(D.put(label("SIX CRATES.  NOT SEVEN.", .062, .0012, PAINT), mid+3.0, -.56, .0122))
    else:
        out.append(D.put(label("6 x 80 KG", .062, .0012, PAINT), mid-3.0, -.56, .0122))
    return out


def emitter():
    """Tractor emitter, origin on its lens, looks along -Y. The wall is at y = BACK."""
    w = BACK-EMIT_Y
    out = [lathe("Base", [(-w+.0, .185), (-w+.030, .185), (-w+.036, .178), (-w+.036, .14)], GUN, 28, turn=RX),
           lathe("Housing", [(-w+.02, .148), (-.030, .140), (-.018, .128), (-.018, .098)], STEEL, 28, turn=RX),
           lathe("Coil", [(-.050, .150), (-.040, .160), (-.028, .160), (-.018, .150), (-.028, .140)], "Tractor coil", 28, turn=RX),
           lathe("Bezel", [(-.030, .104), (-.004, .104), (.000, .098), (-.004, .088), (-.014, .084)], GUN, 28, turn=RX),
           lathe("Lens", [(-.014, .086), (-.004, .060), (.0, 0)], "Tractor emitter", 28, turn=RX)]
    for i in range(3):
        a = i*math.tau/3+math.pi/2
        t = Matrix.Rotation(-a, 3, "Y")
        out.append(box(.032, w+.004, .034, GUN, .006, (.170*math.cos(a), w/2-.010, .170*math.sin(a))))
        out.append(box(.040, .022, .042, ORANGE, .007, (.163*math.cos(a), -.008, .163*math.sin(a))))
    for i in range(6):
        a = i*math.tau/6+.52
        out.append(move(hexbolt("Base bolt", .009, .008, WORN), .168*math.cos(a), w-.036, .168*math.sin(a)))
    return out


def solid(name, objects, origin=(0, 0, 0)):
    o = merge(name, objects)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    o.data.transform(Matrix.Translation(-Vector(origin)))
    o.data.set_sharp_from_angle(angle=math.radians(40))
    triangulate([o])
    return o


def empty(name, at):
    e = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(e)
    e.location = at
    return e


def hold():
    parts = [solid("Hold", bay())]
    for name, s in (("DoorL", 1), ("DoorR", -1)):
        x, y, _ = polar(s*A_HINGE, R_HINGE, 0)
        pivot = empty(name, (x, y, 0))
        door = solid(name+"_leaf", leaf(s), (x, y, 0))
        door.parent = pivot
        parts += [pivot, door]
    for i in range(6):
        x, z = (i % 3-1)*SLOT_X, SLOT_Z[i//3]
        # Seen from the open doors slot 0 is on the left: that is -X.
        parts.append(empty("Slot%d" % i, (x, SLOT_Y, z)))
        lens = empty("Emitter%d" % i, (x, EMIT_Y, z))
        e = solid("Emitter%d_hw" % i, emitter())
        e.parent = lens
        parts += [lens, e]
    bpy.context.view_layer.update()
    swing(parts)
    return parts


def swing(parts):
    """The doors turn 105 degrees without touching the hull, a 62 cm crate passes between them."""
    by = {o.name: o for o in parts}
    tree = lambda o, m: BVHTree.FromPolygons([m @ v.co for v in o.data.vertices], [p.vertices for p in o.data.polygons])
    still = tree(by["Hold"], Matrix())
    ok = True
    for name, s in (("DoorL", 1), ("DoorR", -1)):
        pivot = by[name].matrix_world
        for deg in range(0, 106, 5):
            hits = still.overlap(tree(by[name+"_leaf"], pivot @ Matrix.Rotation(math.radians(s*deg), 4, "Z")))
            spots = {tuple(round(c, 2) for c in by["Hold"].data.polygons[i].center) for i, j in hits
                     if (by["Hold"].data.polygons[i].center-by[name].location).to_2d().length > .036}      # the pin itself
            if spots and deg:
                ok = False
                print("  %s touches at %d deg: %s" % (name, deg, sorted(spots)[:6]))
    open_doors = [tree(by[n+"_leaf"], by[n].matrix_world @ Matrix.Rotation(math.radians(s*105), 4, "Z")) for n, s in (("DoorL", 1), ("DoorR", -1))]
    for i in range(6):
        at = by["Slot%d" % i].location
        for step in range(30):
            c = Vector((at.x, at.y-step*.05, at.z))
            h = .318
            v = [c+Vector((x*h, y*h, z*h)) for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]
            f = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
            crate = BVHTree.FromPolygons(v, f)
            n = len(still.overlap(crate))+sum(len(d.overlap(crate)) for d in open_doors)
            if n:
                ok = False
                print("  slot %d blocked at y %.2f" % (i, c.y))
                break
    print("HOLD GEOMETRY", "OK" if ok else "FAILED")


def export(name, objects):
    lo = [min((o.matrix_world @ v.co)[k] for o in objects if o.type == "MESH" for v in o.data.vertices) for k in range(3)]
    hi = [max((o.matrix_world @ v.co)[k] for o in objects if o.type == "MESH" for v in o.data.vertices) for k in range(3)]
    r = max(math.hypot(*(o.matrix_world @ v.co).to_2d()) for o in objects if o.type == "MESH" for v in o.data.vertices)
    print("PART", name, "tris", sum(len(o.data.polygons) for o in objects if o.type == "MESH"), "low", [round(x, 3) for x in lo], "high", [round(x, 3) for x in hi], "radius %.3f" % r)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    bp.SOURCE.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(bp.SOURCE/(name+".glb")), use_selection=True, export_apply=True)


if __name__ == "__main__":
    for part in [a for a in sys.argv[1:] if not a.startswith("-")] or ["duo", "big_booster", "hold"]:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        materials()
        if part == "hold":
            export(part, hold())
        else:
            export(part, [solid(part+" mesh", {"duo": duo, "big_booster": big_booster}[part]())])
