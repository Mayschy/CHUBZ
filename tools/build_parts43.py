"""H-3 Puffin (hovercraft) and G-12 Vehicle Bay.

    python3 tools/build_parts43.py [puffin] [garage] [--rough]      (pip install bpy)
Writes assets/source/parts/<name>.glb with plain materials; then tools/bake_parts.py <name> paints it.
--rough also puts the unpainted model into assets/models.
Metres of a rocket. Puffin: origin on the ground in the middle, Blender +Y is its nose (Godot -Z).
Garage: origin in the middle, Blender -Y is the door (Godot +Z), L is x > 0 like the doors of the hold.
"""
import math
import shutil
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
import bmesh
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
import bake_parts as bp
import build_parts42 as b42
from build_parts42 import (RX, WHITE, SERVICE, TEAL, ORANGE, STEEL, GUN, WORN, COPPER, RUBBER, PATINA, CERAMIC, STRIPE, LINER, INK, PAINT,
                           Hull, slab, raised, rim, box, merge, pipe, polar, ring, bead, around, flange, handle, empty, export)
import build_chubz as bc
from build_chubz import lathe, band, knob, hexbolt, label, move

SKIRT, MAT, YELLOW = "Skirt rubber", "Tread mat", "Pip yellow"
RY = Matrix.Rotation(-math.pi/2, 3, "X")            # lathe axis -> +Y


_lathe = lathe


def lathe(name, profile, material, n=64, **k):
    """No more sides than the size needs: a 2 cm knob gets eleven."""
    return _lathe(name, profile, material, min(n, max(6, int(8+170*max(r for _, r in profile)))), **k)


def spin(o, deg, axis="Z"):
    o.data.transform(Matrix.Rotation(math.radians(deg), 4, axis))
    return o


def side(o, s, x, y=0, z=0):
    """A flat detail (looks along -Y) onto a side wall at x*s, readable from outside."""
    return move(spin(o, 90*s), x*s, y, z)


def twin(o, axis=0):
    """Mirrored copy."""
    c = bpy.data.objects.new(o.name, o.data.copy())
    bpy.context.collection.objects.link(c)
    m = Matrix.Identity(4)
    m[axis][axis] = -1
    c.data.transform(m)
    c.data.flip_normals()
    return c


def outline(w, yf, yr, front, rear, n=10):
    """Closed plan curve, counter-clockwise from the right rear. front, rear: corner radii (x, y)."""
    front = (min(front[0], w-1e-3), front[1])
    rear = (min(rear[0], w-1e-3), rear[1])
    pts = []
    for sx, end, (rx, ry), a0 in ((1, yr, rear, -90), (1, yf, front, 0), (-1, yf, front, 90), (-1, yr, rear, 180)):
        cy = end+(ry if end == yr else -ry)
        for i in range(n+1):
            a = math.radians(a0+90*i/n)
            pts.append((sx*(w-rx)+rx*math.cos(a), cy+ry*math.sin(a)))
    return pts


def loft(rows, material, low=False, top=True, name="Loft"):
    """Skin through plan curves of equal length: (z, points)."""
    n = len(rows[0][1])
    v = [(x, y, z) for z, p in rows for x, y in p]
    f = [(j*n+i, j*n+(i+1) % n, (j+1)*n+(i+1) % n, (j+1)*n+i) for j in range(len(rows)-1) for i in range(n)]
    if low:
        f.append(tuple(reversed(range(n))))
    if top:
        f.append(tuple((len(rows)-1)*n+i for i in range(n)))
    o = bc.mesh(name, v, f, material)
    b = bmesh.new()
    b.from_mesh(o.data)
    bmesh.ops.remove_doubles(b, verts=b.verts, dist=1e-5)
    b.to_mesh(o.data)
    b.free()
    return o


def tree_of(o):
    return BVHTree.FromPolygons([v.co for v in o.data.vertices], [p.vertices for p in o.data.polygons])


def stick(o, tree, way, step=.03):
    """Press a detail that is already in front of a curved skin onto it. way: direction of sight."""
    way = Vector(way)
    k = max(range(3), key=lambda i: abs(way[i]))
    near = min(v.co.dot(-way) for v in o.data.vertices)
    if not o.name.startswith("Label"):
        dims = [0 if i == k else step for i in range(3)]
        b = bmesh.new()
        b.from_mesh(o.data)
        for axis in range(3):
            if not dims[axis]:
                continue
            lo, hi = min(v.co[axis] for v in b.verts), max(v.co[axis] for v in b.verts)
            m = math.ceil((hi-lo)/step)
            for q in range(1, m):
                co, no = [0, 0, 0], [0, 0, 0]
                co[axis], no[axis] = lo+(hi-lo)*q/m, 1
                bmesh.ops.bisect_plane(b, geom=b.verts[:]+b.edges[:]+b.faces[:], plane_co=co, plane_no=no, dist=1e-5)
        b.to_mesh(o.data)
        b.free()
    flat = sum(v.co.dot(-way) for v in o.data.vertices)/len(o.data.vertices) if o.name.startswith("Label") else None
    for v in o.data.vertices:
        lift = v.co.dot(-way)-(near if flat is None else flat)
        p = v.co-way*(v.co.dot(way)+4)
        hit = tree.ray_cast(p, way)
        if hit[0] is not None:
            v.co = hit[0]-way*(lift+(.0012 if flat is not None else -.006))
    return o


def colour_by(o, planes):
    """Cut a skin with planes (point, normal, material): what lies beyond gets the material."""
    b = bmesh.new()
    b.from_mesh(o.data)
    for co, no, m in planes:
        bmesh.ops.bisect_plane(b, geom=b.verts[:]+b.edges[:]+b.faces[:], plane_co=co, plane_no=no, dist=1e-5)
    b.to_mesh(o.data)
    b.free()
    for co, no, m in planes:
        o.data.materials.append(bc.mat(m))
        k, no = len(o.data.materials)-1, Vector(no)
        for p in o.data.polygons:
            if (p.center-Vector(co)).dot(no) > 0:
                p.material_index = k
    return o


def extrude(path, z0, z1, material, closed=True, caps=True, name="Extrusion"):
    """Plan polygon (counter-clockwise) raised from z0 to z1."""
    n = len(path)
    v = [(x, y, z) for z in (z0, z1) for x, y in path]
    f = [(i, (i+1) % n, n+(i+1) % n, n+i) for i in range(n if closed else n-1)]
    if caps and closed:
        f += [tuple(reversed(range(n))), tuple(range(n, 2*n))]
    return bc.mesh(name, v, f, material, False)


def thin(o, angle=3.2):
    """Drop edges between faces of (nearly) one plane: same look, fewer triangles."""
    if len(o.data.polygons) < 12:
        return
    b = bmesh.new()
    b.from_mesh(o.data)
    bmesh.ops.dissolve_limit(b, angle_limit=math.radians(angle), use_dissolve_boundaries=False, verts=b.verts, edges=b.edges, delimit={"MATERIAL"})
    b.to_mesh(o.data)
    b.free()


def finish(name, objects, origin=(0, 0, 0), parent=None, at=None):
    """One node; its origin goes to `origin`."""
    for q in objects:
        thin(q)
    o = b42.solid(name, objects, origin)
    o.location = Vector(origin) if at is None else Vector(at)
    return o


# ------------------------------------------------------------------ small hardware, each made to join two things
def to(o, at, normal=(0, -1, 0), roll=0.):
    """A detail of the plate frame (looks along -Y) placed at `at`, looking along `normal`."""
    n = Vector(normal).normalized()
    up = Vector((0, 0, 1)) if abs(n.z) < .9 else Vector((0, 1, 0))
    x = up.cross(-n).normalized()
    z = (-n).cross(x) * -1
    z = x.cross(-n)
    m = Matrix((x, -n, z)).transposed().to_4x4()
    o.data.transform(Matrix.Translation(at) @ m @ Matrix.Rotation(math.radians(roll), 4, "Y"))
    return o


def small(name):
    """Hardware material: its faces share one swatch of the atlas (see bake_parts.py)."""
    if not name.endswith("~") and name in bp.RECIPES:
        if name+"~" not in bc.MATS:
            bc.MATS[name+"~"] = bc.mat(name).copy()
            bc.MATS[name+"~"].name = name+"~"
        return name+"~"
    return name


def bolt(at, normal=(0, 0, 1), r=.0085, h=.007, material=WORN):
    return to(lathe("Bolt", [(-.002, r), (h, r*.86), (h, 0)], small(material), 6, turn=RX), at, normal)


def stud(at, normal=(0, 0, 1), r=.0065, material=STEEL):
    return to(lathe("Stud", [(-.001, r), (r*.48, r*.62), (r*.60, 0)], small(material), 6, turn=RX), at, normal)


def tube(points, r, material, n=6, closed=False, smooth=0):
    """Round bar through points; `smooth` inserts that many points per span (Catmull-Rom)."""
    P = [Vector(p) for p in points]
    n, smooth = min(n, 5 if r < .0055 else 6 if r < .0078 else n), min(smooth, 2)
    if smooth:
        q, m = [], len(P)
        for i in range(m if closed else m-1):
            g = lambda k: P[k % m] if closed else P[min(m-1, max(0, k))]
            p0, p1, p2, p3 = g(i-1), g(i), g(i+1), g(i+2)
            for j in range(smooth+1):
                t = j/(smooth+1)
                q.append(.5*((2*p1)+(p2-p0)*t+(2*p0-5*p1+4*p2-p3)*t*t+(3*p1-p0-3*p2+p3)*t**3))
        P = q+([] if closed else [P[-1]])
    m = len(P)
    side_, v = None, []
    for i in range(m):
        d = (P[(i+1) % m]-P[i-1]) if closed else P[min(m-1, i+1)]-P[max(0, i-1)]
        d.normalize()
        if side_ is None:
            side_ = d.cross(Vector((0, 0, 1)) if abs(d.z) < .9 else Vector((1, 0, 0))).normalized()
        else:
            side_ = (side_-d*side_.dot(d)).normalized()
        w = d.cross(side_)
        v += [P[i]+(side_*math.cos(math.tau*k/n)+w*math.sin(math.tau*k/n))*r for k in range(n)]
    f = [(i*n+k, i*n+(k+1) % n, (i+1) % m*n+(k+1) % n, (i+1) % m*n+k) for i in range(m if closed else m-1) for k in range(n)]
    if not closed:
        f += [tuple(reversed(range(n))), tuple((m-1)*n+k for k in range(n))]
    return bc.mesh("Tube", v, f, small(material) if r < .0078 else material)


def coil(at, r, h, turns, wire, material, axis="Z"):
    n = 8
    o = tube([(r*math.cos(math.tau*i/n), r*math.sin(math.tau*i/n), h*i/(n*turns)) for i in range(int(n*turns)+1)], wire, material, 4)
    if axis == "Y":
        o.data.transform(RX.to_4x4())
    return move(o, *at)


def ribbon(points, normals, w, material, thick=.0022):
    """Webbing: a flat band that lies on a surface."""
    P, N = [Vector(p) for p in points], [Vector(n).normalized() for n in normals]
    v, m = [], len(P)
    for i in range(m):
        d = (P[min(m-1, i+1)]-P[max(0, i-1)]).normalized()
        x = d.cross(N[i]).normalized()*w/2
        up = N[i]*thick
        v += [P[i]-x, P[i]+x, P[i]+x*.94+up, P[i]-x*.94+up]
    f = [(i*4+k, i*4+(k+1) % 4, i*4+4+(k+1) % 4, i*4+4+k) for i in range(m-1) for k in range(4)]+[(3, 2, 1, 0), tuple((m-1)*4+k for k in range(4))]
    o = bc.mesh("Webbing", v, f, small(material))
    bc.weld(o)
    return o


def eye(at, normal=(0, 0, 1), roll=0., r=.017):
    """Tie-down: a bolted foot with a ring through it."""
    out = [raised(.050, .034, .008, .006, GUN, .002)]
    out += [bolt((x, -.005, 0), (0, -1, 0), .0055, .005) for x in (-.017, .017)]
    out.append(tube([(-.007, 0, 0), (-.007, -.014, 0), (.007, -.014, 0), (.007, 0, 0)], .0042, STEEL, 6))
    out.append(tube([(0, -.012-r*.8+r*math.cos(a), r*math.sin(a)) for a in [math.tau*i/10 for i in range(10)]], .0036, ORANGE, 6, True))
    return [to(o, at, normal, roll) for o in out]


def clipped(points, r, material, gap=.17, normal=(0, 0, 1), n=6, smooth=2):
    """A line with saddle clips that hold it down."""
    out = [tube(points, r, material, n, smooth=smooth)]
    P, left = [Vector(p) for p in points], gap*.5
    for a, b in zip(P, P[1:]):
        d, long = (b-a).normalized(), (b-a).length
        while left < long:
            p = a+d*left
            if abs(d.dot(Vector(normal))) < .3:
                c = raised(r*2+.022, .012, .003, r*2+.003, STEEL, .0015, base=0)
                out.append(to(c, p-Vector(normal)*r, normal, math.degrees(math.atan2(d.x, d.y)) if abs(normal[2]) > .9 else 90))
            left += gap
        left -= long
    return out


# ------------------------------------------------------------------ H-3
L, W = 1.15, .60
SEATS = [(0, .55, .49), (-.305, .06, .46), (.305, .06, .46)]
CRATE = (0, -.58, .705)
FAN = (0, -.955, .81)
BOOST_X, BOOST_Z = .478, .468
DARK_PAD, PALE_PAD, WEB = "Pad charcoal", "Pad cream", "Cargo strap"
DECK_TOP = .347


def plan(inset, n=12):
    return outline(W-inset, L-inset, -L+inset, (W*.92-inset*.5, .52-inset*.5), (.20-inset*.5, .20-inset*.5), n)


class Rim:
    """The plan of the hull by arc length: at(s, inset) with s from the right rear corner, counter-clockwise."""

    def __init__(self):
        base = plan(0, 48)
        self.p, self.c = base+base[:1], [0]
        for a, b in zip(self.p, self.p[1:]):
            self.c.append(self.c[-1]+math.dist(a, b))
        self.long = self.c[-1]

    def raw(self, s):
        import bisect
        s %= self.long
        j = max(0, min(len(self.c)-2, bisect.bisect_right(self.c, s)-1))
        k = (s-self.c[j])/max(1e-9, self.c[j+1]-self.c[j])
        a, b = self.p[j], self.p[j+1]
        return a[0]+(b[0]-a[0])*k, a[1]+(b[1]-a[1])*k

    def normal(self, s):
        a, b = self.raw(s-.012), self.raw(s+.012)
        q = math.dist(a, b)
        return (b[1]-a[1])/q, -(b[0]-a[0])/q

    def at(self, s, inset, z=0.):
        (x, y), (u, v) = self.raw(s), self.normal(s)
        return Vector((x-u*inset, y-v*inset, z))

    def side(self, y, s=1):
        """Arc length where the right (s=1) or left wall passes y."""
        best = min((abs(self.raw(self.long*i/2000)[1]-y)+(0 if self.raw(self.long*i/2000)[0]*s > .2 else 9), i) for i in range(2000))
        return self.long*best[1]/2000


RIM = Rim()
JOINTS = [RIM.side(y) for y in (-.62, -.20, .22, .62)]
JOINTS += [min((abs(RIM.raw(RIM.long*i/2000)[0]-x)+(0 if RIM.raw(RIM.long*i/2000)[1] > .9 else 9), RIM.long*i/2000) for i in range(2000))[1] for x in (.235, -.235)]
JOINTS += [RIM.side(y, -1) for y in (.62, .22, -.20, -.62)]
JOINTS += [min((abs(RIM.raw(RIM.long*i/2000)[0]-x)+(0 if RIM.raw(RIM.long*i/2000)[1] < -1 else 9), RIM.long*i/2000) for i in range(2000))[1] for x in (-.32, .32)]
JOINTS.sort()


def skirt():
    """Bag skirt with fingers, a seam and a stitched tape between each two."""
    fingers, per = 40, 6
    n = fingers*per
    rows = []
    for z, inset, pleat in ((.012, .135, .0), (.0, .110, .006), (.004, .082, .014), (.030, .044, .022), (.065, .016, .026), (.105, .004, .026),
                            (.145, .010, .022), (.178, .034, .014), (.198, .066, .006), (.236, .095, 0)):
        rows.append((z, [RIM.at(RIM.long*i/n, inset+pleat*(1-abs(math.sin(math.pi*i/per))**.55)).to_2d() for i in range(n)]))
    out = [loft(rows, SKIRT, top=False), loft([(.030, plan(.13)), (.032, plan(.14))], RUBBER, low=True, top=False)]
    for f in range(fingers):
        s = RIM.long*f/fingers
        u, v = RIM.normal(s)
        path = [RIM.at(s, i+p-.0025, z) for z, i, p in ((.012, .072, .017), (.030, .044, .022), (.065, .016, .026), (.105, .004, .026), (.145, .010, .022), (.172, .030, .015))]
        out.append(ribbon(path, [(u, v, .0)]*6, .013, RUBBER, .0025))
    return out


TUB = [(.212, .024), (.216, .0165), (.226, .013), (.296, .013), (.318, .019), (.330, .028)]


def tub():
    out = []
    # Dark inner tub shows in the gaps.
    out.append(loft([(z, plan(i)) for z, i in ((.186, .10), (.186, .040), (.212, .030), (.300, .026), (.326, .034), (.341, .050), (.341, .10))], GUN, low=True))
    out.append(loft([(.09, plan(.150)), (.20, plan(.135))], RUBBER, top=False))
    gap = .0032
    ends = JOINTS+[JOINTS[0]+RIM.long]
    for k, (a, b) in enumerate(zip(ends, ends[1:])):
        a, b = a+gap, b-gap
        m = max(4, int((b-a)/.055))
        ss = [a, a+.0025]+[a+.0025+(b-a-.005)*i/m for i in range(1, m)]+[b-.0025, b]
        v, rows = [], [(TUB[0][0]-.001, .034)]+TUB+[(.3325, .040)]
        for j, (z, inset) in enumerate(rows):
            for i, s in enumerate(ss):
                v.append(RIM.at(s, inset+(.010 if i in (0, len(ss)-1) else 0), z))
        c = len(ss)
        o = bc.mesh("Panel", v, [(j*c+i, j*c+i+1, (j+1)*c+i+1, (j+1)*c+i) for j in range(len(rows)-1) for i in range(c-1)], TEAL)
        out.append(o)
        # Fasteners along both ends, sparser between.
        count = max(1, round((b-a)/.16))
        marks = [(a+.018, .240), (a+.018, .305), (b-.018, .240), (b-.018, .305)]+[(a+(b-a)*i/count, .309) for i in range(1, count)]
        for s, z in marks:
            u, w = RIM.normal(s)
            out.append(stud(RIM.at(s, .0135 if z < .3 else .0155, z), (u, w, .0 if z < .3 else .3), .0062))
        # Rub rail: one length per panel, a sleeve over each joint.
        out.append(tube([RIM.at(s, .006, .2235) for s in [a+(b-a)*i/m for i in range(m+1)]], .0150, ORANGE, 10))
    for s in JOINTS:
        out.append(tube([RIM.at(s+d, .006, .2235) for d in (-.024, -.022, .022, .024)], .0182, GUN, 10))
        for d in (-.013, .013):
            u, w = RIM.normal(s+d)
            out.append(stud(RIM.at(s+d, -.0115, .2235), (u, w, 0), .0045, WORN))
    # Retaining strip of the skirt with its clamps.
    out.append(loft([(z, plan(i, 14)) for z, i in ((.182, .034), (.182, .0225), (.184, .0205), (.200, .0205), (.202, .0225), (.202, .034))], STEEL, top=False))
    clamps = 34
    for k in range(clamps):
        s = RIM.long*(k+.5)/clamps
        u, w = RIM.normal(s)
        out.append(to(box(.030, .013, .026, GUN, .003), RIM.at(s, .0190, .1915), (u, w, 0)))
        out.append(bolt(RIM.at(s, .0135, .1915), (u, w, 0), .0062, .006))
    # Gunwale edge.
    out.append(loft([(.3295, plan(.0285)), (.3440, plan(.0335)), (.3478, plan(.0375)), (.3478, plan(.0545)), (.3420, plan(.0565))], STEEL, top=False))
    for k in range(40):
        out.append(stud(RIM.at(RIM.long*(k+.5)/40, .046, .3476), (0, 0, 1), .0048, WORN))
    return out


def plate_on(w, d, at, material=TEAL, corner=.012, h=.006, bolts=(2, 2), turn=0):
    """Deck plate lying on the tub floor, bolted along its edges."""
    x, y, z = at
    o = slab(w, d, corner, [(0, -.006), (0, h-.003), (.001, h-.0008), (.003, h)], material)
    out = [o]
    for i in range(bolts[0]):
        for j in range(bolts[1]):
            if i in (0, bolts[0]-1) or j in (0, bolts[1]-1):
                px = (-.5+i/max(1, bolts[0]-1))*(w-.030) if bolts[0] > 1 else 0
                pz = (-.5+j/max(1, bolts[1]-1))*(d-.030) if bolts[1] > 1 else 0
                out.append(stud((px, -h, pz), (0, -1, 0), .0052))
    for q in out:
        q.data.transform(Matrix.Translation(at) @ Matrix.Rotation(math.radians(turn), 4, "Z") @ Matrix.Rotation(-math.pi/2, 4, "X"))
    return out


def decking():
    out = []
    # Side decks: teal plates with a grip strip each.
    for s in (-1, 1):
        for y0, y1 in ((-.900, -.535), (-.525, -.145), (-.135, .335), (.345, .800)):
            out += plate_on(.110, y1-y0, (s*.487, (y0+y1)/2, .341), TEAL, .010, .006, (2, 3))
        out += plate_on(.245, .080, (s*.300, -1.046, .341), TEAL, .014, .006, (2, 2))
    # Floor: three plates, the lift fan breathes through the round grille.
    for y0, y1 in ((.395, .800), (-.255, .385), (-.900, -.265)):
        out += plate_on(.852, y1-y0, (0, (y0+y1)/2, .341), SERVICE, .012, .0055, (4, 3))
    c = (0, .165, .3465)
    out.append(move(lathe("Intake", [(-.004, .094), (.005, .094), (.007, .091), (.007, .080), (.001, .078)], STEEL, 32), *c))
    out.append(move(lathe("Dark", [(.0012, .079), (.0014, 0)], RUBBER, 32), *c))
    for q in (.030, .052):
        out.append(tube([(q*math.cos(math.tau*i/20), c[1]+q*math.sin(math.tau*i/20), .3515) for i in range(20)], .0024, STEEL, 5, True))
    for i in range(8):
        a = math.tau*i/8
        out.append(tube([(.012*math.cos(a), c[1]+.012*math.sin(a), .3515), (.080*math.cos(a), c[1]+.080*math.sin(a), .3515)], .0028, STEEL, 5))
        if i % 2:
            out.append(bolt((.0865*math.cos(a+.39), c[1]+.0865*math.sin(a+.39), .353), (0, 0, 1), .0050, .004))
    out.append(move(lathe("Grille hub", [(0, .015), (.008, .013), (.009, 0)], ORANGE, 12), c[0], c[1], .3465))
    return out


def cowl():
    rows = [(.340, .535, 1.105, .30), (.40, .532, 1.108, .30), (.46, .512, 1.090, .29), (.515, .470, 1.052, .26), (.560, .405, .998, .21), (.592, .320, .935, .13), (.606, .230, .890, .05)]
    rear = .838
    n = 20
    from scipy.interpolate import PchipInterpolator
    import numpy as np
    q = np.array(rows)
    t = np.linspace(0, len(rows)-1, 12)
    rows = np.stack([PchipInterpolator(range(len(rows)), q[:, k])(t) for k in range(4)], 1).tolist()
    o = loft([(z, outline(w, f, rear, (w*.90, d), (.02, .012), n)) for z, w, f, d in rows], WHITE, name="Cowl")
    skin = tree_of(o)
    tilt = Vector((0, 1, .22)).normalized()
    colour_by(o, [((0, .985, .45), tilt, GUN), ((0, .998, .45), tilt, YELLOW), ((0, 1.018, .45), tilt, GUN), ((0, 1.031, .45), tilt, ORANGE)])
    out = [o]

    def spot(p, way):
        """Point and normal of the skin seen from p along way."""
        hit = skin.ray_cast(Vector(p), Vector(way))
        return hit[0], hit[1] if hit[1].dot(Vector(way)) < 0 else -hit[1]
    # The bill is a separate shell: screws round its edge.
    c = Vector((0, .975, .30))
    d = Vector((0, -.22, 1)).normalized()
    for i in range(15):
        a = math.radians(-78+156*i/14)
        way = -(Vector((math.sin(a), 0, 0))+d*math.cos(a))
        q = spot(c-way*2, way)
        if q[0] is not None and q[0].z > .36:
            out.append(stud(q[0], q[1], .0062, WORN))
    # Headlamp in a deep cup with a wire guard and a bracket under it.
    for profile, m in (([(-.10, .080), (.028, .080), (.036, .074), (.036, .066), (.014, .060)], GUN), ([(.026, .086), (.032, .090), (.038, .086), (.040, .077), (.034, .070)], STEEL),
                       ([(.010, .064), (.022, .052), (.029, .030), (.031, 0)], "LampLens")):
        out.append(move(lathe("Lamp", profile, m, 32, turn=RY), 0, 1.100, .455))
    for z in (-.026, .026):
        k = math.sqrt(.080**2-z*z)
        out.append(tube([(-k, 1.134, .455+z), (-k*.8, 1.1405, .455+z), (k*.8, 1.1405, .455+z), (k, 1.134, .455+z)], .0028, STEEL, 6))
    for i in range(6):
        a = math.tau*i/6+.3
        out.append(bolt((.082*math.cos(a), 1.1360, .455+.082*math.sin(a)), (0, 1, 0), .0052, .004))
    # Tow hook: a plate on the bow, a ring in it.
    out.append(to(raised(.115, .052, .012, .010, GUN, .003, base=-.03), (0, 1.128, .275), (0, 1, 0)))
    for x in (-.042, .042):
        out.append(bolt((x, 1.138, .275), (0, 1, 0), .0075, .006))
    out.append(tube([(-.020, 1.120, .275), (-.018, 1.143, .268), (0, 1.151, .262), (.018, 1.143, .268), (.020, 1.120, .275)], .0068, ORANGE, 8, smooth=2))
    for s in (-1, 1):
        # Navigation lights in a bolted cup.
        p, q = spot((s*2, .895, .415), (-s, 0, 0))
        for prof, m in (([(-.01, .027), (.010, .027), (.015, .022), (.015, .018)], GUN), ([(.006, .018), (.020, .013), (.026, 0)], "NavPort" if s < 0 else "NavStarboard")):
            out.append(to(lathe("Nav", prof, m, 18, turn=RX), p, q))
        # Lifting handle.
        p0, n0 = spot((s*.34, .868, 1), (0, 0, -1))
        p1, n1 = spot((s*.34, .955, 1), (0, 0, -1))
        lift = Vector((s*.35, 0, 1)).normalized()*.034
        out.append(tube([p0-n0*.004, p0+lift, p1+lift, p1-n1*.004], .0068, ORANGE, 8, smooth=2))
        for p, q in ((p0, n0), (p1, n1)):
            out.append(to(lathe("Handle foot", [(-.004, .014), (.004, .014), (.006, .011), (.006, 0)], GUN, 12, turn=RX), p, q))
    # Bulkhead behind the bonnet: a rubber welt on the edge, a dark footwell with the lines of the dash.
    edge = [(w, z) for z, w, f, d in rows]
    out.append(tube([(w, rear, z) for w, z in edge]+[(-w, rear, z) for w, z in reversed(edge)], .0085, RUBBER, 8))
    k = [(max(.02, w-.030), min(.584, z+(.012 if i == 0 else 0))) for i, (w, z) in enumerate(edge)]
    k = [q for q in k if q[1] < .583]
    poly = [(x, rear-.0035, z) for x, z in k]+[(-x, rear-.0035, z) for x, z in reversed(k)]
    well = bc.mesh("Well", poly, [tuple(range(len(poly)))], RUBBER, False)
    if well.data.polygons[0].normal.y > 0:
        well.data.flip_normals()
    out.append(well)
    for x in (-.42, -.25, -.09, .09, .25, .42):
        out.append(stud((x, rear-.0035, .366), (0, -1, 0), .0052, WORN))
    out += windscreen()+dash(rear, spot)
    return out, skin


def windscreen():
    n = 20
    out, lo, hi = [], [], []
    for i in range(n+1):
        a = math.radians(-78+156*i/n)
        lo.append(Vector((.268*math.sin(a), .735+.208*math.cos(a), .582)))
        hi.append(Vector((.256*math.sin(a), .722+.186*math.cos(a), .655+.060*math.cos(a))))
    for sign in (1, -1):
        v = [p+(Vector((p.x, p.y-.70, 0)).normalized()*.003*sign) for row in zip(lo, hi) for p in row]
        f = [(2*i, 2*i+1, 2*i+3, 2*i+2) for i in range(n)]
        out.append(bc.mesh("Pane", v, f if sign > 0 else [q[::-1] for q in f], "Deep teal glazing"))
    # Rubber foot, steel clamping strip with screws, orange top bead, two corner posts and a middle post.
    out.append(tube([p+Vector((0, 0, .004)) for p in lo], .0115, RUBBER, 8))
    strip = [p.lerp(q, .13) for p, q in zip(lo, hi)]
    nor = [Vector((p.x, p.y-.70, 0)).normalized() for p in lo]
    out.append(ribbon([p+k*.003 for p, k in zip(strip, nor)], nor, .018, STEEL, .003))
    for i in range(1, n, 2):
        out.append(stud(strip[i]+nor[i]*.0058, nor[i], .0042, WORN))
    out.append(tube(hi, .0075, ORANGE, 8))
    for i in (0, n):
        out.append(tube([lo[i], hi[i]], .0085, ORANGE, 8))
    for i in (6, 14):
        k = nor[i]
        out.append(ribbon([lo[i]+k*.003, lo[i].lerp(hi[i], .5)+k*.003, hi[i]+k*.003], [k]*3, .013, GUN, .004))
        for t in (.30, .62, .92):
            out.append(stud(lo[i].lerp(hi[i], t)+k*.0068, k, .0038, WORN))
    return out


def dial(r, at, normal, needle, ticks=9, red=2):
    out = [lathe("Dial rim", [(-.030, r), (.006, r), (.010, r-.003), (.010, r-.007), (.003, r-.009)], STEEL, 24, turn=RX), lathe("Dial", [(.003, r-.007), (.0035, 0)], RUBBER, 24, turn=RX)]
    for i in range(ticks):
        a = math.radians(-125+250*i/(ticks-1))
        q = r-.0145
        out.append(box(.0028, .0016, .0075, PAINT if i < ticks-red else ORANGE, .0003, (q*math.sin(a), -.0042, q*math.cos(a)), Matrix.Rotation(a, 3, "Y")))
    a = math.radians(needle)
    out.append(box(.0036, .0016, r*.72, ORANGE, .0003, (r*.26*math.sin(a), -.0060, r*.26*math.cos(a)), Matrix.Rotation(a, 3, "Y")))
    out.append(knob("Hub", .0055, .0085, WORN, 10, .001))
    return [to(o, at, normal) for o in out]


def dash(rear, spot):
    """Gauges in front of the bars, two levers, a blanking plate and the lines behind them."""
    out = []
    n = Vector((0, -.62, .78)).normalized()
    pod = slab(.285, .098, .040, [(0, -.045), (0, .000), (.003, .006), (.008, .008)], GUN)
    c = Vector((0, .893, .640))
    out.append(to(pod, c, n))
    out.append(box(.17, .030, .060, GUN, .006, (0, .905, .600)))
    up = Vector((0, .78, .62))
    for x, r, needle in ((-.088, .0400, -70), (.0, .0310, 40), (.088, .0400, 12)):
        out += dial(r, c+Vector((x, 0, 0))+n*.006+up*(.0 if x else .010), n, needle)
    for k, m in enumerate(("LED green", "LED amber", "LED green")):
        out.append(to(lathe("Lamp", [(.004, .0050), (.010, .0046), (.0125, .0025), (.013, 0)], m, 10, turn=RX), c+Vector(((k-1)*.015, 0, 0))+n*.002-up*.036, n))
    # Loom from the pod into the cowl.
    for x in (-.05, .05):
        out.append(tube([c+Vector((x, .015, -.01)), c+Vector((x*1.2, .035, -.022)), (x*1.4, .926, .585)], .0055, RUBBER, 6, smooth=2))
    # Levers in slotted quadrants: boosters right, trim left.
    for s in (-1, 1):
        p, q = spot((s*.235, .868, 1), (0, 0, -1))
        out.append(to(raised(.050, .075, .010, .008, GUN, .003), p, q))
        out.append(to(box(.008, .003, .055, RUBBER, .0005), p+q*.0085, q))
        for dy in (-.030, .030):
            for dx in (-.018, .018):
                out.append(stud(p+Vector((dx, dy, 0))+q*.008-Vector((0, 0, dx*q.x*1.0)), q, .0036, WORN))
        top = p+Vector((s*.006, -.016 if s > 0 else .012, .070))
        out.append(tube([p, top], .0048, STEEL, 6))
        out.append(move(lathe("Knob", [(-.012, .006), (-.008, .012), (.002, .0145), (.011, .010), (.014, 0)], ORANGE if s > 0 else YELLOW, 14), *top))
    # Where a brake pedal would be bolted.
    out.append(move(raised(.085, .060, .008, .005, STEEL, .002, base=-.004), -.215, rear-.004, .470))
    for x in (-.034, .034):
        for z in (-.021, .021):
            out.append(bolt((-.215+x, rear-.0085, .470+z), (0, -1, 0), .0052, .004))
    return out


def bars():
    """Handlebars on a short column; pivot on the column foot."""
    out = [move(lathe("Column", [(.0, .040), (.006, .040), (.010, .034), (.012, .022), (.098, .018), (.104, .024), (.112, .024), (.118, .018), (.150, .018)], GUN, 16), 0, .862, .606)]
    for i in range(5):
        a = math.tau*i/5+.3
        out.append(bolt((.032*math.cos(a), .862+.032*math.sin(a), .6155), (0, 0, 1), .0050, .005))
    # Rubber gaiter.
    out.append(move(lathe("Gaiter", [(.012, .028)]+[(.016+.0065*i, .030-.0012*i-(0 if i % 2 else .005)) for i in range(9)]+[(.074, .018)], RUBBER, 14), 0, .862, .606))
    z = .750
    out.append(tube([(-.232, .797, z+.004), (-.130, .838, z), (-.05, .858, z-.004), (.05, .858, z-.004), (.130, .838, z), (.232, .797, z+.004)], .0108, STEEL, 8, smooth=2))
    # Clamp on the column: two halves, four bolts.
    out.append(box(.072, .040, .017, GUN, .004, (0, .860, z+.007)))
    out.append(box(.072, .040, .015, GUN, .004, (0, .860, z-.013)))
    for x in (-.026, .026):
        for y in (-.013, .013):
            out.append(bolt((x, .860+y, z+.0155), (0, 0, 1), .0055, .005))
    for s in (-1, 1):
        m = Matrix.Translation((s*.193, .8135, z+.0025)) @ Matrix.Rotation(math.radians(-s*22), 4, "Z") @ Matrix.Rotation(math.radians(s*90), 4, "Y")
        rows = [(-.050, .012), (-.050, .024), (-.045, .025), (-.043, .019)]
        for k in range(7):
            rows += [(-.038+.012*k, .0195), (-.034+.012*k, .0178)]
        rows += [(.048, .0195), (.050, .012)]
        for prof, mat_ in ((rows, RUBBER), ([(.048, .012), (.048, .0205), (.052, .0215), (.060, .0205), (.063, .016), (.063, 0)], ORANGE), ([(-.072, .012), (-.072, .017), (-.054, .017), (-.054, .012)], GUN)):
            g = lathe("Grip", prof, mat_, 14)
            g.data.transform(m)
            out.append(g)
        # Lever on a perch, its cable goes down the column.
        out.append(box(.020, .026, .020, GUN, .004, (s*.126, .850, z-.002)))
        out.append(bolt((s*.126, .853, z+.008), (0, 0, 1), .0050, .004))
        out.append(tube([(s*.126, .860, z-.002), (s*.160, .868, z-.004), (s*.200, .852, z-.006), (s*.235, .832, z-.004)], .0046, WORN, 6, smooth=2))
        out.append(tube([(s*.118, .858, z-.006), (s*.085, .885, z-.018), (s*.042, .892, z-.060), (s*.022, .884, z-.128)], .0038, RUBBER if s > 0 else COPPER, 6, smooth=3))
    return finish("Bars", out, (0, .862, .606))


# ---- seats: a shell round the trousers
_r = [0, .110, .165, .2075, .239, .262]
_z = [0, .001, .010, .030, .065, .115]


def _sit(r):
    """How high the round trousers are above their lowest point, r from their axis."""
    for a, b, p, q in zip(_r, _r[1:], _z, _z[1:]):
        if r <= b:
            return p+(q-p)*(r-a)/(b-a)
    return _z[-1]


class Bucket:
    """Surface S(u, v): u across -1..1, v 0 (front lip) .. 1 (top of the back)."""
    KEYS = (0, .07, .15, .28, .40, .50, .58, .68, .80, .92, 1.)

    def __init__(self, at, back_limit=None, tall=.335):
        self.at, self.limit, self.tall = Vector(at), back_limit, tall
        from scipy.interpolate import PchipInterpolator
        self.lines = {}
        self.P = PchipInterpolator

    def line(self, u):
        if u not in self.lines:
            x = u*.212
            a = math.radians(47*u)
            pan = lambda y, dz=0.: (x, y, _sit(math.hypot(x, y))-.007+dz)
            def back(r, z):
                k = (abs(u)**2.6)
                z = .130+(z-.130)*(self.tall-.130)/.205 if z > .130 else z
                return (r*math.sin(a), -r*math.cos(a), z-(z-.12)*k*.34 if z > .12 else z)
            pts = [(x*.90, .196-.02*u*u, -.050), (x*.98, .205-.02*u*u, -.018+.012*u*u), (x, .180-.015*u*u, .000+.016*u*u), pan(.09, .002), pan(-.02), pan(-.12),
                   back(.262+.022*abs(u)**3, .062+.018*abs(u)**3), back(.300, .130), back(.310, .205), back(.312, .280), back(.316, .335)]
            import numpy as np
            p = np.array(pts, float)
            self.lines[u] = [self.P(self.KEYS, p[:, k]) for k in range(3)]
        return self.lines[u]

    def raw(self, u, v):
        f = self.line(round(u, 5))
        p = Vector([float(g(v)) for g in f])
        return p

    def frame(self, u, v):
        e = .004
        p = self.raw(u, v)
        du = self.raw(min(1, u+e), v)-self.raw(max(-1, u-e), v)
        dv = self.raw(u, min(1, v+e))-self.raw(u, max(0, v-e))
        n = du.cross(dv)
        n.normalize()
        n = -n                          # the side of the rider
        return p, n

    def point(self, u, v, lift=0.):
        p, n = self.frame(u, v)
        p = p+n*lift+self.at
        if self.limit is not None:
            p.y = max(p.y, self.limit)
        return p


SEAM = .60
CROSS = (.20, .375, .545, .70, .845)


def bucket(at, back_limit=None, tall=.335, crate_side=0):
    B = Bucket(at, back_limit, tall)
    out = []
    # Padding: charcoal panels in the middle, cream bolsters, sunk seams between.
    us = [-1, -.94, -.80, -.66, -SEAM-.022, -SEAM, -SEAM+.022, -.40, -.13, .13, .40, SEAM-.022, SEAM, SEAM+.022, .66, .80, .94, 1]
    vs = [0, .03]
    for a, b in zip((.0,)+CROSS, CROSS+(1.0,)):
        m = 3
        vs += [a+.012] if a else [.08]
        vs += [a+.012+(b-a-.024)*i/m for i in range(1, m)] if a else [.12, .16]
        vs += [b-.012, b] if b < 1 else [.97, 1]
    vs = sorted(set(round(v, 5) for v in vs))
    v = []
    for q in vs:
        for u in us:
            mid = abs(u) < SEAM-.001
            lift = 0.
            d = abs(abs(u)-SEAM)
            lift -= .0085*max(0, 1-d/.045)
            if mid:
                near = min(abs(q-c) for c in CROSS)
                lift -= .0075*max(0, 1-near/.024)
            edge = max(0, (abs(u)-.86)/.14)
            lift -= .012*edge**2
            if q > .96:
                lift -= .012*((q-.96)/.04)**2
            # Side bolsters are the fat part, away from the rider.
            v.append(B.point(u, q, lift))
    c = len(us)
    f, mats = [], []
    for j in range(len(vs)-1):
        for i in range(c-1):
            f.append((j*c+i, (j+1)*c+i, (j+1)*c+i+1, j*c+i+1))
            mats.append(0 if abs((us[i]+us[i+1])/2) < SEAM else 1)
    pad = bc.mesh("Pad", v, f, DARK_PAD)
    pad.data.materials.append(bc.mat(PALE_PAD))
    pad.data.polygons.foreach_set("material_index", mats)
    out.append(pad)
    # Thread on both sides of the long seams, one row along the cross seams.
    def stitch(p0, p1, n, m):
        d = (p1-p0).normalized()
        x = d.cross(n).normalized()*.0013
        lift = n*.0021
        return [p0-x+lift, p0+x+lift, p1+x+lift, p1-x+lift], m
    sv, sf = {ORANGE: [], PALE_PAD: []}, {ORANGE: [], PALE_PAD: []}
    def add(q, m):
        k = len(sv[m])
        sv[m] += q
        sf[m] += [(k, k+1, k+2, k+3) if (q[1]-q[0]).cross(q[3]-q[0]).dot(way) > 0 else (k+3, k+2, k+1, k)]
    count = 32
    for s in (-1, 1):
        for i in range(2, count):
            a, b = i/count, (i+.55)/count
            if min(abs(a-x) for x in CROSS) < .010:
                continue
            for u, m in ((SEAM+.052, ORANGE),):
                n = B.frame(s*u, a)[1]
                way = n
                q, m = stitch(B.point(s*u, a, .0002), B.point(s*u, b, .0002), n, m)
                add(q, m)
    for cv in CROSS:
        for i in range(10):
            a, b = -.52+1.04*i/10, -.52+1.04*(i+.55)/10
            n = B.frame(a, cv+.026)[1]
            way = n
            q, m = stitch(B.point(a, cv+.026, .0002), B.point(b, cv+.026, .0002), n, PALE_PAD)
            add(q, m)
    for m in sv:
        o = bc.mesh("Thread", sv[m], sf[m], small(m), False)
        out.append(o)
    # Shell and the piping between shell and padding.
    su, sv_ = [-1, -.93, -.78, -.55, -.28, 0, .28, .55, .78, .93, 1], [0, .04, .10, .18, .28, .38, .48, .56, .64, .73, .82, .91, .97, 1]
    deep = lambda u, q: -.012-.020*min(1, (1-abs(u))/.09)*min(1, (1-q)/.16)*min(1, q/.05)
    v = [B.point(u, q, deep(u, q)) for q in sv_ for u in su]
    c = len(su)
    shell = bc.mesh("Shell", v, [(j*c+i, j*c+i+1, (j+1)*c+i+1, (j+1)*c+i) for j in range(len(sv_)-1) for i in range(c-1)], TEAL)
    out.append(shell)
    border = [B.point(1, .012+.976*i/32, -.010) for i in range(33)]+[B.point(u, 1, -.011) for u in reversed(us[1:-1:2])]+[B.point(-1, .988-.976*i/32, -.010) for i in range(33)]+[B.point(u, 0, -.010) for u in us[1:-1:2]]
    out.append(tube(border, .0062, ORANGE, 6, True))
    # Shell rivets where the frame holds it.
    for u in (-.9, .9):
        for q in (.62, .74, .86):
            p, n = B.frame(u, q)
            out.append(stud(B.point(u, q, -.0265), -n, .0058))
    # Headrest roll on two posts.
    top = B.at.z+tall
    y = B.at.y-.292
    lim = back_limit if back_limit is not None else -9
    roll_y = max(y, lim+.0225)
    roll_z = top+.075
    for prof, m in (([(-.110, 0), (-.110, .020), (-.104, .0255), (-.070, .0275), (-.066, .0245), (-.062, .0275), (.062, .0275), (.066, .0245), (.070, .0275), (.104, .0255), (.110, .020), (.110, 0)], DARK_PAD),
                    ([(-.112, .0175), (-.1125, .0235), (-.107, .0265), (-.104, .0245)], ORANGE), ([(.104, .0245), (.107, .0265), (.1125, .0235), (.112, .0175)], ORANGE)):
        o = lathe("Headrest", prof, m, 16, turn=Matrix.Rotation(math.pi/2, 3, "Y"))
        o.data.transform(Matrix.Diagonal((1, .80, 1.15, 1)))
        out.append(move(o, B.at.x, roll_y, roll_z))
    for s in (-1, 1):
        x = B.at.x+s*.055
        out.append(tube([(x, max(y-.012, lim+.004), top-.016), (x, max(y-.010, lim+.004), top+.02), (x, roll_y, roll_z-.01)], .0052, STEEL, 6))
    # Belts: shoulders over the back, lap from the frame over the bolsters, ends lying on the seat.
    def web(path, w=.021, lift=.0008):
        return ribbon([B.point(u, q, lift) for u, q in path], [B.frame(u, q)[1] for u, q in path], w, WEB)
    for s in (-1, 1):
        out.append(web([(s*(.30+.02*(q > .8)), q) for q in (.995, .95, .90, .85, .80, .75, .70, .65, .60, .555, .51, .47)]))
        # Adjuster and tongue.
        for q, w, h, m in ((.74, .030, .017, STEEL), (.455, .026, .030, STEEL)):
            p, n = B.frame(s*.30, q)
            o = raised(w, h, .004, .0045, m, .0015, base=0)
            out.append(to(o, B.point(s*.30, q, .0012), n))
        lap = [(s*u, .43-.055*(1-abs(u))) for u in (1., .92, .84, .76, .68, .60, .50, .40, .30)]
        if s > 0:
            lap += [(s*.20, .378), (s*.13, .374)]
        out.append(web(lap))
        p, n = B.frame(s*.52, .405)
        out.append(to(raised(.017, .030, .004, .0045, STEEL, .0015, base=0), B.point(s*.52, .404, .0012), n, 8*s))
        # Anchor on the shell.
        p, n = B.frame(s*.985, .43)
        q = B.point(s, .43, -.006)
        out.append(ribbon([q, q+Vector((s*.007, 0, -.022)), q+Vector((s*.003, 0, -.058))], [Vector((s, 0, .3))]*3, .021, WEB))
        out.append(bolt(q+Vector((s*.006, 0, -.050)), (s, 0, 0), .0085, .006))
    p, n = B.frame(.06, .372)
    q = B.point(.06, .372, .001)
    out.append(to(raised(.040, .032, .007, .0075, GUN, .003, base=0), q, n))
    out.append(to(raised(.016, .020, .003, .0092, ORANGE, .0015, base=0), q+Vector((-.006, 0, 0)), n))
    return out, B


def undercarriage(at, spread=.15, inward=0):
    """Tube frame bolted to the deck, a spring with a damper at each side."""
    x, y, z = at
    out = []
    low, high = DECK_TOP, z-.040
    for s in (-1, 1):
        px = x+s*spread
        out.append(tube([(px, y+.135, low+.006), (px, y+.125, high-.012), (px, y+.10, high), (px, y-.10, high), (px, y-.125, high-.012), (px, y-.135, low+.006)], .0085, STEEL, 8))
        for e in (-.135, .135):
            out.append(box(.040, .036, .007, GUN, .002, (px, y+e, low+.0025)))
            out.append(bolt((px+s*.013, y+e*1.0, low+.006), (0, 0, 1), .0050, .005))
        # Spring over a damper.
        q = x+s*(spread-.0)
        out.append(move(lathe("Damper", [(0, .017), (.006, .017), (.008, .008), ((high-low)*.55, .008), ((high-low)*.55, .0045), (high-low, .0045)], WORN, 10), q, y, low))
        out.append(coil((q, y, low+.008), .0145, high-low-.012, 4, .0030, ORANGE))
        out.append(move(lathe("Cup", [(-.006, 0), (-.006, .018), (.002, .018), (.002, 0)], GUN, 12), q, y, high-.002))
    for e in (-.09, .09):
        out.append(tube([(x-spread, y+e, high), (x+spread, y+e, high)], .0075, STEEL, 6))
    return out


def seats():
    out = []
    a, _ = bucket(SEATS[0], .226, .235)
    out += a+undercarriage(SEATS[0], .135)
    # The pilot's boots stand left and right of the column, the friends' beside his seat.
    out += footrest(.215, .175, (-.118, .742, .402), .028)+footrest(.215, .175, (.118, .742, .402), .028)
    for i, s in ((1, -1), (2, 1)):
        a, _ = bucket(SEATS[i], -.2640, .335)
        out += a+undercarriage(SEATS[i], .135)
        out += footrest(.330, .150, (s*.330, .272, .377), .02)
        # Rail to hold on to: bent tube, two bolted feet, a grip sleeve.
        x = s*.5165
        out.append(tube([(x, .345, .349), (x, .340, .505), (x, .312, .5375), (x, .160, .5375), (x, .132, .505), (x, .127, .349)], .0105, ORANGE, 8, smooth=1))
        out.append(tube([(x, .290, .5375), (x, .182, .5375)], .0145, RUBBER, 10))
        for y in (.345, .127):
            out.append(box(.040, .052, .008, GUN, .002, (x, y, .350)))
            for e in (-.018, .018):
                out.append(bolt((x, y+e, .354), (0, 0, 1), .0050, .005))
    return out


def footrest(w, d, at, h):
    """Plate with a grip mat on two brackets."""
    x, y, z = at
    out = [box(w, d, .010, STEEL, .003, (x, y, z-.006)), flat_mat(w-.018, d-.018, (x, y, z-.0005))]
    for e in (-1, 1):
        out.append(box(.018, d-.02, max(.01, z-.010-DECK_TOP), GUN, .003, (x+e*(w/2-.022), y, (z-.010+DECK_TOP)/2)))
        for f in (-1, 1):
            out.append(stud((x+e*(w/2-.006), y+f*(d/2-.006), z-.001), (0, 0, 1), .0042, WORN))
    return out


def flat_mat(w, d, at, material=MAT):
    o = slab(w, d, .010, [(0, -.004), (0, .002), (.002, .0035)], material)
    o.data.transform(Matrix.Translation(at) @ Matrix.Rotation(-math.pi/2, 4, "X"))
    return o


def cradle():
    x, y, z = CRATE
    floor = z-.313
    out = []
    out.append(flat_mat(.34, .56, (0, y, .3465)))
    for s in (-1, 1):
        # Bearer with a rubber strip, bolted down.
        out.append(box(.055, .61, floor-.352, STEEL, .008, (s*.235, y, (floor+.340)/2)))
        out.append(box(.034, .60, .010, RUBBER, .003, (s*.235, y, floor-.0055)))
        for e in (-1, 1):
            # Corner guides: a folded plate, its foot on the deck, a pin for the strap.
            out.append(box(.010, .080, .175, ORANGE, .004, (s*.331, y+e*.245, .432)))
            out.append(box(.034, .080, .010, ORANGE, .003, (s*.343, y+e*.245, .350)))
            out.append(tube([(s*.336, y+e*.245, .425), (s*.352, y+e*.245, .352)], .0055, STEEL, 6))
            for q in (-.024, .024):
                out.append(bolt((s*.350, y+e*.245+q, .355), (0, 0, 1), .0055, .005))
                out.append(stud((s*.3365, y+e*.245+q, .500), (s, 0, 0), .0050, WORN))
        # Ratchet: drum, handle, a turn of webbing, the hook hanging on the guide.
        out.append(box(.012, .052, .036, GUN, .003, (s*.3345, y-.030, .372)))
        out.append(lathe("Strap", [(-.018, 0), (-.018, .019), (.018, .019), (.018, 0)], WEB, 14, turn=RY, at=(s*.350, y-.030, .378)))
        out.append(lathe("Ratchet", [(-.024, 0), (-.024, .012), (.024, .012), (.024, 0)], STEEL, 8, turn=RY, at=(s*.350, y-.030, .378)))
        out.append(tube([(s*.350, y-.055, .378), (s*.352, y-.060, .405), (s*.352, y-.002, .405), (s*.350, y-.006, .378)], .0042, ORANGE, 6))
        out.append(ribbon([(s*.350, y-.012, .392), (s*.347, y+.06, .398), (s*.343, y+.14, .402), (s*.341, y+.20, .418)], [(s, 0, .4)]*4, .020, WEB))
    return out


def booster(s):
    x, z = s*BOOST_X, BOOST_Z
    r = .088
    y0 = -.60
    out = [lathe("Boost nose", [(-.375, .0), (-.372, .030), (-.350, .062), (-.310, .082), (-.272, r)], ORANGE, 28, turn=RX), lathe("Boost body", [(-.268, r), (.0, r), (.150, r)], WHITE, 28, turn=RX),
           lathe("Boost band", [(.150, r), (.152, r+.0015), (.196, r+.0015), (.198, r)], TEAL, 28, turn=RX), lathe("Boost gap", [(-.274, r-.006), (-.266, r-.006)], GUN, 28, turn=RX),
           lathe("Boost tail", [(.198, r), (.232, r), (.262, .076), (.272, .062), (.272, .0)], GUN, 28, turn=RX)]
    for i in range(10):
        a = math.tau*i/10+.31
        out.append(stud((r*.985*math.cos(a), .286, r*.985*math.sin(a)), (math.cos(a), .25, math.sin(a)), .0055))
    # Bell: ribs along it, hoops round it, heat from straw to blue.
    B = lambda q: .034+(.074-.034)*(min(1, max(0, (q-.262)/.115)))**.62
    out.append(lathe("Boost bell", [(q, B(q)) for q in (.262, .280, .300, .325, .350, .377)]+[(.386, .0765)], PATINA, 28, turn=RX))
    out.append(lathe("Boost liner", [(.386, .0765), (.387, .0725), (.372, .068), (.330, .053), (.285, .032), (.280, 0)], CERAMIC, 28, turn=RX))
    if lining_out(out[-1]):
        out[-1].data.flip_normals()
    for i in range(12):
        a = math.tau*i/12
        rib = tube([((B(q)+.002)*math.cos(a), -q, (B(q)+.002)*math.sin(a)) for q in (.272, .300, .335, .374)], .0030, PATINA, 5)
        out.append(rib)
    for q, m in ((.300, COPPER), (.340, COPPER), (.378, WORN)):
        out.append(lathe("Bell hoop", [(q-.004, B(q)), (q-.003, B(q)+.0065), (q+.003, B(q)+.0072), (q+.004, B(q))], m, 28, turn=RX))
    for o in out:
        move(o, x, y0, z)
    # Two band clamps on saddles; the lugs with their bolt sit on top.
    for y in (-.415, -.700):
        out.append(lathe("Clamp", [(-.013, r-.002), (-.013, r+.0045), (.013, r+.0045), (.013, r-.002)], STEEL, 28, turn=RX, at=(x, y, z)))
        lug = Vector((-s*.045, 0, r*.86)).normalized()
        t = Vector((lug.z, 0, -lug.x))
        for e in (-1, 1):
            o = box(.0055, .024, .024, STEEL, .001)
            out.append(to(o, Vector((x, y, z))+lug*(r+.012)+t*e*.0075, lug))
        out.append(bolt(Vector((x, y, z))+lug*(r+.014)+t*.0100, t, .0062, .006))
        out.append(tube([Vector((x, y, z))+lug*(r+.014)-t*.018, Vector((x, y, z))+lug*(r+.014)+t*.012], .0032, WORN, 6))
        out.append(box(.096, .034, .040, GUN, .006, (x, y, .3665)))
        for e in (-1, 1):
            out.append(box(.022, .050, .008, GUN, .002, (x+e*.052, y, .3505)))
            out.append(bolt((x+e*.054, y+.014, .354), (0, 0, 1), .0055, .005))
            out.append(bolt((x+e*.054, y-.014, .354), (0, 0, 1), .0055, .005))
    # Valve with a hand wheel on the shoulder, igniter plug with its lead.
    up = Vector((s*.42, 0, 1)).normalized()
    p = Vector((x, -.806, z))+up*(r-.004)
    out.append(to(lathe("Valve", [(-.004, .016), (.010, .016), (.012, .010), (.030, .010), (.031, .005), (.038, .005)], WORN, 10, turn=RX), p, up))
    out.append(to(lathe("Hand wheel", [(.0365, .010), (.0365, .0175), (.0395, .0195), (.0425, .0175), (.0425, .0)], ORANGE, 12, turn=RX), p, up))
    q = Vector((x-s*.020, -.800, z+r-.012))
    return out, p+up*.018


def lining_out(o):
    """True when a lathed cup shows its outside."""
    return sum(Vector((p.center.x, 0, p.center.z)).normalized().dot(p.normal)*p.area for p in o.data.polygons) > 0


RUD_X, RUD_Y, RUD_LOW, RUD_TOP = .205, -1.027, .575, 1.168
ROD_Z = 1.128


def cage():
    """Shroud between two welded hoops, wires on both sides, feet and rudder posts."""
    out = []
    R = .432
    add = lambda p, m, n=64: out.append(move(lathe("Duct", p, m, n, turn=RY), *FAN))
    add([(-.040, R+.004), (-.040, R+.014), (.030, R+.017), (.036, R+.014)], WHITE)
    add([(.036, R+.010), (.030, R+.001), (-.040, R+.004)], GUN)
    if lining_out(out[-1]):
        out[-1].data.flip_normals()
    hoop = lambda y, r, t, m, n=48: tube([(r*math.cos(math.tau*i/n), FAN[1]+y, FAN[2]+r*math.sin(math.tau*i/n)) for i in range(n)], t, m, 8, True)
    out.append(hoop(.038, R+.012, .0135, ORANGE))
    out.append(hoop(-.041, R+.012, .0100, STEEL))
    for y, rad in ((.043, .0040), (-.046, .0040)):
        for r in (.115, .195, .275, .355):
            o = tube([(r*math.cos(a), FAN[1]+y, FAN[2]+r*math.sin(a)) for a in [math.tau*i/(18+int(r*40)) for i in range(18+int(r*40))]], rad*.85, STEEL, 5, True)
            out.append(o)
        for i in range(12):
            a = math.tau*i/12+math.pi/12
            c, d = math.cos(a), math.sin(a)
            out.append(tube([(.05*c, FAN[1]+y*1.09, FAN[2]+.05*d), (.425*c, FAN[1]+y*1.09, FAN[2]+.425*d), (.443*c, FAN[1]+y*.98, FAN[2]+.443*d)], rad*1.15, STEEL, 6))
            # Weld on the hoop.
            w = lathe("Weld", [(-.008, .004), (-.003, .0085), (.004, .0075), (.008, .004)], small(STEEL), 7)
            w.data.transform(Matrix.Translation((.434*c, FAN[1]+y*1.02, FAN[2]+.434*d)) @ Matrix.Rotation(math.pi/2-a, 4, "Y"))
            out.append(w)
    # Shroud clips tie both hoops together.
    for i in range(12):
        a = math.tau*i/12
        if abs(math.sin(a)+1) < .2:
            continue
        m = Matrix.Translation(FAN) @ Matrix.Rotation(math.pi/2-a, 4, "Y")
        strap = box(.026, .094, .005, GUN, .0015, (0, -.002, R+.0195))
        strap.data.transform(m)
        out.append(strap)
        for y in (-.028, .022):
            b = bolt((0, y, R+.022), (0, 0, 1), .0062, .005)
            b.data.transform(m)
            out.append(b)
    # Front nose of the bearing.
    out.append(move(lathe("Badge", [(.034, .064), (.044, .064), (.0495, .056), (.0495, .030), (.046, .026), (.046, 0)], GUN, 24, turn=RY), *FAN))
    for i in range(5):
        a = math.tau*i/5
        out.append(bolt((.045*math.cos(a), FAN[1]+.049, FAN[2]+.045*math.sin(a)), (0, 1, 0), .0052, .002))
    for s in (-1, 1):
        # Feet: a welded gusset with a base plate and four bolts.
        px = s*.285
        tri = [(-.045, 0), (.045, 0), (.026, .150), (-.026, .150)]
        o = extrude([(a, b) for a, b in tri], -.011, .011, GUN)
        o.data.transform(Matrix.Translation((px, -.957, .350)) @ Matrix.Rotation(math.pi/2, 4, "X"))
        out.append(o)
        out.append(box(.125, .088, .010, GUN, .003, (px, -.957, .3515)))
        for a in (-.050, .050):
            for b in (-.031, .031):
                out.append(bolt((px+a, -.957+b, .356), (0, 0, 1), .0068, .006))
        out.append(box(.062, .098, .012, ORANGE, .003, (px-s*.004, -.957, .4675), Matrix.Rotation(-s*.72, 3, "Y")))
        # Rudder post with its two brackets on the rear hoop.
        k = math.sqrt((R+.012)**2-RUD_X**2)
        out.append(tube([(s*RUD_X, RUD_Y, FAN[2]-k-.004), (s*RUD_X, RUD_Y, FAN[2]+k+.004)], .0062, WORN, 8))
        for e in (-1, 1):
            out.append(box(.032, .050, .012, STEEL, .003, (s*RUD_X, -1.012, FAN[2]+e*(k-.002))))
            out.append(bolt((s*RUD_X, RUD_Y, FAN[2]+e*(k-.002)+.006), (0, 0, 1), .0082, .006))
    # Tie rod, bell crank and the cable that comes up the shroud.
    out.append(tube([(-RUD_X+.030, -1.0545, ROD_Z), (RUD_X-.030, -1.0545, ROD_Z)], .0046, WORN, 6))
    out.append(box(.030, .012, .150, STEEL, .003, (0, -1.012, 1.180)))
    out.append(box(.066, .030, .006, ORANGE, .002, (0, -1.040, ROD_Z-.008)))
    out.append(bolt((-.022, -1.040, ROD_Z-.004), (0, 0, 1), .0062, .006))
    out.append(tube([(.020, -1.040, ROD_Z-.012), (.020, -1.0545, ROD_Z+.006)], .0042, WORN, 6))
    ang = [90-9*i for i in range(1, 15)]
    out.append(tube([(-.022, -1.036, ROD_Z-.002), (.02, -1.022, 1.175)]+[((R+.030)*math.cos(math.radians(a)), -1.002, FAN[2]+(R+.030)*math.sin(math.radians(a))) for a in ang[2:]]+[(.415, -1.030, .52), (.420, -1.040, .3500)], .0042, RUBBER, 6, smooth=1))
    return out


def rudder(s, name):
    h0, h1 = RUD_LOW, RUD_TOP
    prof = [(.014, 0), (.010, .0085), (-.02, .0125), (-.07, .009), (-.120, .0028)]
    ring_ = prof+[(d, -t) for d, t in reversed(prof[1:])]
    m = len(ring_)
    v = [(t, d*(1 if 0 < k < 3 else .90), z) for k, z in enumerate((h0, h0+.012, h1-.012, h1)) for d, t in ring_]
    f = [(j*m+i, j*m+(i+1) % m, (j+1)*m+(i+1) % m, (j+1)*m+i) for j in range(3) for i in range(m)]+[tuple(reversed(range(m))), tuple(range(3*m, 4*m))]
    o = bc.mesh("Blade", v, f, TEAL)
    bc.weld(o)
    colour_by(o, [((0, 0, 1.035), (0, 0, 1), WHITE), ((0, 0, 1.070), (0, 0, 1), ORANGE)])
    out = [o]
    for z in (.640, .870, 1.100):
        # Hinge: barrel and a strap over the blade.
        out.append(lathe("Hinge", [(z-.022, .0), (z-.022, .0135), (z-.018, .0155), (z+.018, .0155), (z+.022, .0135), (z+.022, 0)], GUN, 12))
        for e in (-1, 1):
            strap = raised(.062, .020, .005, .0035, STEEL, .001, base=-.002)
            out.append(to(strap, (e*.0117, -.038, z), (e, -.045, 0)))
            for y in (-.030, -.058):
                out.append(stud((e*.0145, y, z), (e, 0, 0), .0042, WORN))
    # Two pressed ribs and the horn of the push rod.
    for e in (-1, 1):
        for z in (.755, .985):
            out.append(to(raised(.075, .012, .005, .004, TEAL, .0025, base=-.003), (e*.0098, -.062, z), (e, -.05, 0)))
    out.append(box(.052, .018, .005, ORANGE, .0015, (-s*.022, -.0275, ROD_Z-.007)))
    out.append(bolt((-s*.036, -.0275, ROD_Z-.0045), (0, 0, 1), .0058, .010))
    for q in out:
        move(q, s*RUD_X, RUD_Y, 0)
    return finish(name, out, (s*RUD_X, RUD_Y, .81))


def fan():
    out = [lathe("Hub", [(-.034, 0), (-.034, .058), (-.028, .068), (.016, .068), (.026, .058), (.030, .030), (.031, 0)], GUN, 28, turn=RY)]
    blades = 7
    for i in range(blades):
        rows, k = [], 9
        for j in range(k+1):
            t = j/k
            r = .072+(.422-.072)*t
            chord = .052+.105*math.sin(min(1, .06+t*1.1)*math.pi*.62)
            rows.append((r, chord*(1 if j < k else .80), math.radians(38-17*t), .035*t*t))
        for sign in (1, -1):
            v = []
            for r, c, p, sw in rows:
                for u, camber in ((-.5, 0), (-.25, .010), (.05, .013), (.5, 0)):
                    a = u*c+sw
                    v.append((a*math.cos(p), max(-.029, min(.029, a*math.sin(p)-camber+.0022*sign)), r))
            f = [(j*4+q, j*4+q+1, j*4+q+5, j*4+q+4) for j in range(k) for q in range(3)]
            o = bc.mesh("Blade", v, f if sign < 0 else [q[::-1] for q in f], GUN)
            colour_by(o, [((0, 0, .335), (0, 0, 1), YELLOW), ((0, 0, .375), (0, 0, 1), GUN)])
            out.append(spin(o, 360*i/blades, "Y"))
        # Root: a clamped shank with two bolts.
        shank = lathe("Root", [(.052, .017), (.078, .017), (.082, .021), (.092, .021), (.096, .015), (.120, .010)], STEEL, 10)
        parts = [shank]+[bolt((e*.0, e*.0205, .087), (0, e, 0), .0052, .004) for e in (-1, 1)]
        for q in parts:
            out.append(spin(q, 360*i/blades, "Y"))
    for i in range(7):
        a = math.tau*(i+.5)/7
        for y in (.021,):
            out.append(bolt((.046*math.cos(a), y, .046*math.sin(a)), (0, 1, 0), .0058, .009))
        out.append(bolt((.044*math.cos(a), -.034, .044*math.sin(a)), (0, -1, 0), .0058, .005))
    for o in out:
        move(o, *FAN)
    return finish("Fan", out, FAN)


def engine(valves):
    """A flat twin behind the fan: crankcase, two finned cylinders, a belt up to the hub, cooler, tank, exhaust."""
    out = []
    Y, Z = -1.088, .497
    # Bed: two bearers, rubber feet, the case on four studs.
    for s in (-1, 1):
        out.append(box(.030, .118, .050, STEEL, .005, (s*.062, Y, .374)))
        for e in (-.042, .042):
            out.append(move(lathe("Foot", [(0, .015), (.010, .018), (.016, .015), (.018, 0)], RUBBER, 12), s*.062, Y+e, .398))
            out.append(bolt((s*.062, Y+e, .4155), (0, 0, 1), .0062, .012))
    out.append(box(.116, .092, .122, GUN, .012, (0, Y, Z-.008)))
    out.append(move(rim(.098, .098, .030, .010, .008, .002, STEEL, .002), 0, Y-.045, Z-.008))
    out.append(move(lathe("Cover", [(-.006, .034), (.006, .034), (.010, .028), (.010, .012), (.007, .010), (.007, 0)], STEEL, 20, turn=RX), 0, Y-.045, Z-.008))
    for x in (-.043, .043):
        for z in (-.043, .043):
            out.append(bolt((x, Y-.052, Z-.008+z), (0, -1, 0), .0052, .005))
    for s in (-1, 1):
        rx = Matrix.Rotation(s*math.pi/2, 3, "Y")
        prof = [(.050, .030)]
        for k in range(7):
            q = .060+.0135*k
            prof += [(q, .030), (q, .050), (q+.0050, .050), (q+.0050, .030)]
        prof += [(.156, .030)]
        out.append(lathe("Cylinder", prof, STEEL, 20, turn=rx, at=(0, Y, Z)))
        out.append(lathe("Head", [(.154, 0), (.154, .042), (.158, .045), (.170, .045), (.178, .037), (.180, 0)], ORANGE, 20, turn=rx, at=(0, Y, Z)))
        for i in range(4):
            a = math.tau*i/4+math.pi/4
            out.append(bolt((s*.176, Y+.031*math.cos(a), Z+.031*math.sin(a)), (s, 0, 0), .0052, .006))
        # Spark lead from the magneto.
        out.append(tube([(s*.030, Y-.020, Z+.052), (s*.045, Y-.030, Z+.092), (s*.120, Y-.030, Z+.084), (s*.166, Y-.012, Z+.050), (s*.166, Y-.004, Z+.034)], .0045, RUBBER, 6, smooth=3))
        out.append(move(lathe("Plug", [(0, .008), (.010, .008), (.014, .005), (.016, 0)], CERAMIC, 8), s*.166, Y-.004, Z+.040))
        # Exhaust: down, out under the rudder, a slashed stub.
        out.append(tube([(s*.108, Y-.012, Z-.028), (s*.110, Y-.014, .420), (s*.135, Y-.016, .386), (s*.200, Y-.016, .379), (s*.246, Y-.030, .380)], .0135, PATINA, 10, smooth=3))
        stub = lathe("Stub", [(-.030, .0135), (-.028, .0175), (.012, .0185), (.013, .0160), (-.010, .0145), (-.012, 0)], PATINA, 14, turn=Matrix.Rotation(s*math.pi/2, 3, "Y"))
        out.append(move(spin(stub, -s*15), s*.262, Y-.034, .380))
        out.append(box(.012, .044, .034, STEEL, .003, (s*.205, Y-.016, .362)))
    # Belt drive to the hub, in front of the case.
    y, top, r0, r1 = -1.0265, FAN[2], .030, .046
    for z, r in ((Z, r0), (top, r1)):
        out.append(lathe("Pulley", [(-.011, 0), (-.011, r+.005), (-.008, r+.005), (-.005, r-.002), (.005, r-.002), (.008, r+.005), (.011, r+.005), (.011, 0)], STEEL, 24, turn=RX, at=(0, y, z)))
    d = top-Z
    a = math.asin((r1-r0)/d)
    loop = [(r1*math.cos(t), top+r1*math.sin(t)) for t in [-a+(math.pi+2*a)*i/12 for i in range(13)]]+[(r0*math.cos(t), Z+r0*math.sin(t)) for t in [math.pi+a+(math.pi-2*a)*i/8 for i in range(9)]]
    n = len(loop)
    v = []
    for i, (x, z) in enumerate(loop):
        c = Vector((0, 0, top if i < 13 else Z))
        o = (Vector((x, 0, z))-c).normalized()*.0035
        for h, k in ((-.0065, 0), (.0065, 0), (.0065, 1), (-.0065, 1)):
            v.append((x+o.x*k, y+h, z+o.z*k))
    belt = bc.mesh("Belt", v, [(i*4+k, i*4+(k+1) % 4, (i+1) % n*4+(k+1) % 4, (i+1) % n*4+k) for i in range(n) for k in range(4)], RUBBER, False)
    bc.weld(belt)
    out.append(belt)
    out.append(move(lathe("Hub cap", [(-.004, .020), (.012, .020), (.018, .014), (.018, 0)], ORANGE, 14, turn=RX), 0, y-.010, top))
    # Guard: a bent tube round the belt on stand-offs, with bars across.
    y -= .024
    g = [(-.052, .575), (-.066, top), (-.050, top+.048), (0, top+.068), (.050, top+.048), (.066, top), (.052, .575)]
    out.append(tube([(x, y, z) for x, z in g], .0056, YELLOW, 7, smooth=3))
    for z in (.640, .705, .765):
        k = .052+(.066-.052)*(z-.575)/(top-.575)
        out.append(tube([(-k, y, z), (k, y, z)], .0038, YELLOW, 6))
    for s in (-1, 1):
        out.append(tube([(s*.056, y, .565), (s*.050, Y, .548)], .0062, YELLOW, 7))
        out.append(tube([(s*.066, y, top+.004), (s*.100, -1.002, top+.004)], .0044, YELLOW, 6))
    # Air filter on the inlet, throttle cable, fuel line.
    out.append(move(lathe("Inlet", [(0, .016), (.022, .016), (.024, .024), (.030, .024)], WORN, 14), 0, Y-.012, Z+.050))
    out.append(move(lathe("Filter", [(.028, .0)]+[(.028, .036)]+[(.032+.0055*i, .0375 if i % 2 else .0345) for i in range(8)]+[(.074, .036)], PALE_PAD, 20), 0, Y-.012, Z+.050))
    out.append(move(lathe("Filter lid", [(.072, .040), (.080, .040), (.086, .034), (.087, 0)], ORANGE, 20), 0, Y-.012, Z+.050))
    out.append(bolt((0, Y-.012, Z+.137), (0, 0, 1), .0070, .007))
    # Oil cooler on the left corner: tanks, core, two hoses with fittings.
    cx, cy, cz = -.405, -1.055, .430
    m = Matrix.Translation((cx, cy, cz)) @ Matrix.Rotation(math.radians(-28), 4, "Z")
    part = [box(.120, .024, .012, GUN, .003, (0, 0, .056)), box(.120, .024, .012, GUN, .003, (0, 0, -.056)), box(.104, .014, .100, RUBBER, .001)]
    for i in range(9):
        part.append(box(.104, .022, .0034, STEEL, .0006, (0, 0, -.044+.011*i)))
    for e in (-1, 1):
        part.append(box(.010, .026, .124, STEEL, .002, (e*.057, 0, 0)))
        part.append(box(.018, .034, .030, GUN, .003, (e*.050, 0, -.072)))
        part.append(bolt((e*.050, -.012, -.060), (0, -1, 0), .0048, .006))
    for q in part:
        q.data.transform(m)
    out += part
    for k, (dx, z, zz) in enumerate(((.040, .056, .470), (-.030, .056, .520))):
        p = m @ Vector((dx, .0, z+.006))
        out.append(move(lathe("Fitting", [(-.004, .0085), (.010, .0085), (.012, .0062), (.018, .0062)], ORANGE if k else COPPER, 8), *p))
        out.append(tube([p+Vector((0, 0, .014)), p+Vector((.010, .010, .040)), (-.285+.02*k, -1.040, .525+.022*k), (-.225, -1.050, .430-.0*k), (-.150, -1.060, .425), (-.058, -1.062+.016*k, .440+.018*k)], .0068, RUBBER, 7, smooth=3))
    # Fuel tank on the right corner: strapped bottle, cap, tap; feeds the engine and both boosters.
    tx, ty = .400, -1.058
    out.append(move(lathe("Tank", [(0, .020), (.004, .040), (.014, .050), (.110, .050), (.126, .040), (.134, .020), (.135, 0)], WHITE, 24), tx, ty, .362))
    out.append(move(lathe("Tank foot", [(-.014, .046), (.006, .046), (.008, .052), (.016, .052), (.018, .049)], GUN, 24), tx, ty, .362))
    for z in (.034, .092):
        out.append(move(lathe("Tank strap", [(z-.007, .049), (z-.007, .0525), (z+.007, .0525), (z+.007, .049)], ORANGE if z > .05 else STEEL, 24), tx, ty, .362))
        out.append(bolt((tx+.030, ty-.044, .362+z), (.55, -.83, 0), .0062, .006))
    out.append(move(lathe("Filler", [(.128, .022), (.142, .022), (.144, .026)]+[(.146, .027), (.158, .027), (.160, .024), (.160, 0)], WORN, 12), tx, ty, .362))
    out.append(tube([(tx-.018, ty, .5225), (tx-.014, ty, .531), (tx+.014, ty, .531), (tx+.018, ty, .5225)], .0038, ORANGE, 6))
    tap = Vector((tx-.047, ty-.018, .385))
    out.append(to(lathe("Tap", [(-.006, .010), (.012, .010), (.014, .007), (.020, .007)], WORN, 8, turn=RX), tap, (-1, -.3, 0)))
    out.append(tube([tap+Vector((-.014, -.004, 0)), (.315, -1.098, .368), (.262, -1.072, .356), (.100, -1.046, .360), (.030, -1.060, .430)], .0052, COPPER, 7, smooth=3))
    rv, lv = valves[1], valves[-1]
    out.append(tube([(tx+.004, ty+.034, .490), (tx+.020, ty+.066, .515), (tx+.050, -.935, .545), rv+Vector((.004, -.060, .008)), rv], .0052, COPPER, 7, smooth=3))
    out.append(move(lathe("Tank union", [(-.006, .009), (.008, .009), (.010, .006), (.016, .006)], WORN, 8), tx+.004, ty+.030, .484))
    left = [(tx-.050, ty+.020, .378), (.340, -1.018, .3535), (.150, -1.008, .3535), (-.150, -1.008, .3535), (-.345, -1.004, .3535), (-.395, -.975, .3535), (-.392, -.905, .362), (-.405, -.872, .470), lv+Vector((.012, -.050, -.004)), lv]
    out.append(tube(left, .0052, COPPER, 7, smooth=2))
    return out


def lines():
    """What runs along the side decks: throttle and starter cable right, igniter loom left."""
    out = []
    for s in (-1, 1):
        for k, (m, r) in enumerate((((RUBBER, .0062), (COPPER, .0045)) if s > 0 else ((RUBBER, .0062), (ORANGE, .0045)))):
            x = s*(.533-.015*k) if k == 0 else s*.5475
            z = .3478+r
            pts = [(s*(.44+.012*k), .842, .372), (s*(.47+.02*k), .815, .356+r*.3), (x, .775, z+.001), (x, .44, z), (x, .06, z), (x, -.40, z), (x, -.86, z)]
            if s > 0:
                pts += [(x-.02, -.955, z), (.36+.012*k, -.992, .3500+r), (.20, -.996+.0*k, .3500+r), (.090, -1.030, .360+.02*k), (.050, -1.050, .445+.03*k)]
            else:
                pts = pts[:-2]+[(x, -.36, z), (x+.012, -.395, z)] if k else pts[:-1]+[(x, -.74, z), (x+.010, -.775, .358), (-.470, -.808, .378)]
            out += clipped(pts, r, m, .21, n=6, smooth=2) if k == 0 else [tube(pts, r, m, 6, smooth=2)]
        # Igniter lead: junction box on the deck, a coil, the plug in the nose of the booster.
        out.append(box(.030, .046, .026, GUN, .004, (s*.531, -.395 if s < 0 else -.395, .366)))
        for e in (-.015, .015):
            out.append(stud((s*.531, -.395+e, .379), (0, 0, 1), .0040, WORN))
        out.append(tube([(s*.531, -.373, .368), (s*.533, -.325, .372), (s*.545, -.300, .420), (s*.556, -.322, .462), (s*.553, -.345, .470)], .0040, ORANGE, 6, smooth=3))
        out.append(to(lathe("Igniter", [(-.006, .0105), (.006, .0105), (.008, .007), (.016, .007), (.017, 0)], WORN, 10, turn=RX), (s*.5650, -.350, .470), (s, .1, 0)))
        for y, r in ((.560, 0), (-.262, 0)):
            out += eye((s*.483, y, .3472), (0, 0, 1), 90)
    # Filler cap of the bilge, left; drain on the right.
    for s, y in ((-1, .42), (1, .02)):
        a = RIM.side(y, s)
        u, w = RIM.normal(a)
        p = RIM.at(a, .013, .266)
        out.append(to(lathe("Cap ring", [(-.006, .030), (.003, .030), (.005, .027), (.005, .022)], STEEL, 20, turn=RX), p, (u, w, 0)))
        out.append(to(lathe("Cap", [(.0, .023), (.008, .023), (.010, .020), (.010, 0)], ORANGE if s < 0 else GUN, 20, turn=RX), p, (u, w, 0)))
        out.append(to(box(.034, .006, .008, WORN, .002, (0, -.012, 0)), p, (u, w, 0)))
    return out


def hatches():
    """Inspection doors in the side panels: gap, two hinges, a turn latch."""
    out = []
    for s, y in ((-1, .02), (1, .42), (-1, -.41), (1, -.41)):
        a = RIM.side(y, s)
        u, w = RIM.normal(a)
        p = RIM.at(a, .013, .270)
        out.append(to(rim(.150, .060, .012, .006, .0022, -.003, GUN, .001), p, (u, w, 0)))
        out.append(to(raised(.136, .046, .008, .0040, TEAL, .0015, base=-.003), p, (u, w, 0)))
        for e in (-.045, .045):
            out.append(to(box(.026, .010, .010, STEEL, .002, (e, -.004, .027)), p, (u, w, 0)))
        # A plain slide latch across the lower edge.
        out.append(to(box(.034, .008, .010, GUN, .002, (0, -.005, -.021)), p, (u, w, 0)))
        out.append(to(box(.012, .012, .006, ORANGE, .001, (.004, -.007, -.021)), p, (u, w, 0)))
    return out


def puffin():
    front, skin = cowl()
    boosters, valves = [], {}
    for s in (-1, 1):
        o, valves[s] = booster(s)
        boosters += o
    hull = tub()+decking()+front+seats()+cradle()+boosters+cage()+engine(valves)+lines()+hatches()
    parts = [finish("Hull", hull), finish("Skirt", skirt()), fan(), rudder(-1, "RudderL"), rudder(1, "RudderR"), bars()]
    for o in parts:
        print("  %s %d, z from %.3f" % (o.name, len(o.data.polygons), min((o.matrix_world @ v.co).z for v in o.data.vertices)))
    for i, at in enumerate(SEATS):
        parts.append(empty("Seat%d" % i, at))
    parts.append(empty("Slot", CRATE))
    parts.append(empty("Lamp", (0, 1.14, .455)))
    for s, n in ((-1, "BoostL"), (1, "BoostR")):
        e = empty(n, (s*BOOST_X, -.988, BOOST_Z))
        e.rotation_euler.z = math.pi
        parts.append(e)
    return parts


# ------------------------------------------------------------------ G-12
SKIN = 1.50
HALF, DECK_Z, FLOOR, HEAD, CEIL = .80, -.86, -.955, .865, .885
FACE = -1.300                       # flat front, inside the round flanges
ARM_X = .66
HINGE = (0, -1.318, .878)


def shell():
    H = Hull([(-1.2, SKIN), (1.2, SKIN)])
    out = []
    A = math.degrees(math.asin(.90/SKIN))
    n = 88
    a0, a1 = math.radians(A), math.tau-math.radians(A)
    zs = [-1.0+2.0*i/4 for i in range(5)]
    v = [(SKIN*math.sin(a0+(a1-a0)*i/n), -SKIN*math.cos(a0+(a1-a0)*i/n), z) for z in zs for i in range(n+1)]
    f = [(j*(n+1)+i, j*(n+1)+i+1, (j+1)*(n+1)+i+1, (j+1)*(n+1)+i) for j in range(4) for i in range(n)]
    out.append(bc.mesh("Skin", v, f, WHITE))
    for s in (-1, 1):
        flange(s*1.10, 1.55, s, out, 24)
        out.append(bead(s*.985, SKIN+.006, .012, ORANGE, 96))
        out.append(lathe("Lid", [(s*1.092, 1.50), (s*1.10, 1.47), (s*1.10, .62), (s*1.090, .60), (s*1.090, 0)], STEEL, 96))
        if out[-1].data.polygons[-1].normal.z*s < 0:
            out[-1].data.flip_normals()
        # Ledge over and under the flat front.
        out.append(lathe("Ledge", [(s*.998, .9), (s*.998, 1.506)], GUN, 96))
        if out[-1].data.polygons[0].normal.z*s > 0:
            out[-1].data.flip_normals()
    # Portal: two jambs, sill and header.
    for s in (-1, 1):
        jamb = [(HALF, -1.20), (HALF, FACE+.006), (HALF+.006, FACE), (.846, FACE), (.950, -1.180), (.90, -1.14)]
        o = extrude(jamb if s > 0 else [(-x, y) for x, y in reversed(jamb)], -1.0, 1.0, TEAL)
        out.append(o)
        out.append(box(.030, .012, 1.80, STRIPE, .002, (s*.824, FACE-.004, -.045)))
        n = Vector((s*.755, -.655, 0))
        for k in range(12):
            z = -.88+.16*k
            out.append(bolt((s*.898, -1.2385, z), n, .0095 if k % 3 else .014, .008))
        # Door seal, and the two catches the door locks into.
        out.append(box(.014, .016, 1.80, RUBBER, .004, (s*(HALF-.004), -1.246, -.045)))
        for z in (-.70, .20):
            out.append(box(.030, .050, .110, GUN, .006, (s*(HALF+.030), FACE-.008, z)))
            out.append(tube([(s*(HALF+.030), FACE-.034, z-.035), (s*(HALF+.030), FACE-.034, z+.035)], .0075, WORN, 8))
            for e in (-.042, .042):
                out.append(bolt((s*(HALF+.030), FACE-.033, z+e), (0, -1, 0), .0075, .006))
    out.append(box(2*HALF+.02, .16, 1.0+FLOOR, TEAL, .006, (0, FACE+.08, (-1.0+FLOOR)/2)))
    out.append(box(2*HALF+.02, .14, 1.0-HEAD, TEAL, .006, (0, FACE+.07, (1.0+HEAD)/2)))
    # Hinge line of the door: fixed knuckles on the header, one long pin.
    for x in (-.70, -.54, -.08, .08, .54, .70):
        out.append(lathe("Fixed knuckle", band(-.030, .030, .0170, .004), GUN, 14, turn=Matrix.Rotation(math.pi/2, 3, "Y"), at=(x, HINGE[1]+.002, HINGE[2]-.004)))
        out.append(box(.050, .030, .044, GUN, .006, (x, FACE+.004, .905)))
        out.append(bolt((x, FACE-.011, .912), (0, -1, 0), .0075, .006))
    out.append(tube([(-.745, HINGE[1]+.002, HINGE[2]-.004), (.745, HINGE[1]+.002, HINGE[2]-.004)], .0080, WORN, 8))
    for k in range(9):
        out.append(stud((-.72+.18*k, FACE-.0005, .965), (0, -1, 0), .0085))
        out.append(stud((-.72+.18*k, FACE-.0005, -.985), (0, -1, 0), .0070))
    return out, H


def room():
    out = []
    wall = [(HALF, -1.22), (HALF, 1.215), (.735, 1.280), (-.735, 1.280), (-HALF, 1.215), (-HALF, -1.22)]
    o = extrude(wall, FLOOR, CEIL, LINER, closed=False)
    if o.data.polygons[2].normal.y > 0:
        o.data.flip_normals()
    out.append(o)
    out.append(box(1.60, 2.52, .03, GUN, .003, (0, .02, FLOOR-.015)))
    out.append(box(1.60, 2.52, .03, LINER, .003, (0, .02, CEIL+.015)))
    # Floor: two roller tracks for the deck.
    for s in (-1, 1):
        out.append(box(.07, 2.42, .012, STEEL, .003, (s*.50, 0, FLOOR+.006)))
        for k in range(9):
            r = lathe("Roller", [(-.030, 0), (-.030, .010), (.030, .010), (.030, 0)], WORN, 12, turn=Matrix.Rotation(math.pi/2, 3, "Y"))
            out.append(move(r, s*.50, -1.12+.28*k, FLOOR+.0145))
        # Walls: ribs, a kick strip and light bars.
        for y in (-.88, -.30, .30, .88):
            out.append(box(.030, .060, 1.80, STEEL, .008, (s*(HALF-.010), y, -.035)))
        out.append(box(.022, 2.38, .10, STRIPE, .004, (s*(HALF-.008), 0, -.72)))
        for y in (-.59, 0, .59):
            out.append(box(.026, .055, 1.10, GUN, .006, (s*(HALF-.010), y, .10)))
            out.append(box(.010, .026, 1.02, "Bay lamp", .003, (s*(HALF-.025), y, .10)))
        # Ceiling track of the arm.
        out.append(box(.115, 2.46, .050, GUN, .008, (s*ARM_X, 0, CEIL-.022)))
        for y in (-1.10, -.55, 0, .55, 1.10):
            out.append(box(.14, .050, .062, ORANGE, .008, (s*ARM_X, y, CEIL-.024)))
    # Winch between the tracks: four lines, one motor.
    w = lathe("Winch", [(-.27, 0), (-.27, .075), (-.255, .075), (-.250, .050), (-.02, .050), (-.012, .075), (.012, .075), (.02, .050), (.250, .050), (.255, .075), (.27, .075), (.27, 0)], STEEL, 28, turn=Matrix.Rotation(math.pi/2, 3, "Y"))
    out.append(move(w, 0, .98, CEIL-.085))
    out.append(box(.16, .17, .14, ORANGE, .016, (.36, .98, CEIL-.075)))
    out.append(box(.05, .15, .12, GUN, .010, (-.30, .98, CEIL-.065)))
    for y in (-.62, .10):
        out.append(box(.62, .10, .030, GUN, .008, (0, y, CEIL-.012)))
        out.append(box(.57, .060, .010, "Bay lamp", .003, (0, y, CEIL-.0285)))
    # Festoon: hoses of the arms under the ceiling, both to the pump on the wall.
    for s in (-1, 1):
        out += clipped([(s*.545, y, CEIL-.012) for y in (-1.10, -.4, .3, .90)]+[(s*.50, 1.10, CEIL-.014), (s*.42, 1.262, .82), (s*.42, 1.262, .52)], .0085, RUBBER, .24, (0, 0, -1), 7)
        for y in (-1.02, -.02, .98):
            out.append(bolt((s*(ARM_X-.040), y, CEIL-.047), (0, 0, -1), .0080, .006))
            out.append(bolt((s*(ARM_X+.040), y, CEIL-.047), (0, 0, -1), .0080, .006))
        for y in (-.88, -.30, .30, .88):
            for z in (-.55, -.15, .28, .68):
                out.append(stud((s*(HALF-.0245), y, z), (-s, 0, 0), .0075))
        # Lashing rings and a handrail low on the walls.
        for y in (-.60, .60):
            out += eye((s*(HALF-.002), y, -.60), (-s, 0, 0), 0, .024)
    # Lines of the winch over two pulleys to the tracks.
    for x, e in ((-.13, -1), (.13, 1)):
        out.append(tube([(x, .932, CEIL-.085), (x+e*.05, .70, CEIL-.060), (e*(ARM_X-.075), .62, CEIL-.052)], .0042, WORN, 6))
        out.append(lathe("Sheave", [(-.010, 0), (-.010, .030), (-.004, .024), (.004, .024), (.010, .030), (.010, 0)], STEEL, 18, at=(e*(ARM_X-.085), .60, CEIL-.050)))
        out.append(box(.050, .070, .020, GUN, .004, (e*(ARM_X-.085), .60, CEIL-.018)))
    for x in (.31, .41):
        for y in (.925, 1.035):
            out.append(bolt((x, y, CEIL-.146), (0, 0, -1), .0085, .006))
    # Back wall, left: charger with its plug. Right: pump and accumulator of the arms. Between them a spare blade.
    Y = 1.280
    out.append(move(slab(1.24, .92, .05, [(0, -.004), (0, .010), (.004, .016), (.010, .018)], SERVICE), 0, Y, .10))
    for x in (-.58, -.19, .19, .58):
        for z in (-.32, .52):
            out.append(stud((x, Y-.0175, z), (0, -1, 0), .0085))
    cx = -.36
    out.append(move(rim(.34, .50, .035, .020, .070, .048, GUN, .006), cx, Y, .12))
    out.append(move(slab(.305, .465, .02, [(0, .02), (0, .048), (.003, .051)], SERVICE), cx, Y, .12))
    out.append(move(lathe("Socket plate", [(.045, .092), (.056, .092), (.060, .086), (.060, .060), (.052, .056)], STEEL, 28, turn=RX), cx-.045, Y, .16))
    for i in range(6):
        a = math.tau*i/6
        out.append(bolt((cx-.045+.077*math.cos(a), Y-.0595, .16+.077*math.sin(a)), (0, -1, 0), .0062, .005))
    out.append(move(lathe("Plug", [(.045, .050), (.090, .050), (.096, .044), (.130, .036), (.136, .024), (.136, 0)], ORANGE, 22, turn=RX), cx-.045, Y, .16))
    out.append(move(lathe("Plug ring", [(.066, .049), (.066, .055), (.082, .055), (.082, .049)], RUBBER, 22, turn=RX), cx-.045, Y, .16))
    out += dial(.044, (cx+.095, Y-.052, .275), (0, -1, 0), 35, 9, 0)
    for k, m in enumerate(("LED green", "LED green", "LED amber")):
        z = .19-.036*k
        out.append(to(lathe("Lamp cup", [(-.004, .013), (.006, .013), (.008, .010)], GUN, 12, turn=RX), (cx+.095, Y-.051, z), (0, -1, 0)))
        out.append(to(lathe("Lamp", [(.0, .0095), (.008, .008), (.011, 0)], m, 12, turn=RX), (cx+.095, Y-.051, z), (0, -1, 0)))
    # The lead goes round its hook.
    out.append(tube([(cx-.045, Y-.134, .16), (cx-.045, Y-.150, .12), (cx-.075, Y-.110, -.04)]+[(cx+.02+.105*math.cos(math.radians(a)), Y-.052-.004*(a-190)/90, -.235+.105*math.sin(math.radians(a))) for a in range(190, 190+720, 40)]+[(cx+.10, Y-.085, -.13), (cx+.06, Y-.070, -.09)], .0115, RUBBER, 8, smooth=1))
    out.append(box(.030, .110, .022, STEEL, .004, (cx+.02, Y-.055, -.150)))
    out.append(box(.030, .014, .050, STEEL, .004, (cx+.02, Y-.112, -.140)))
    # Pump: motor, block, reservoir with a sight glass, two pipes up to the arms.
    px = .38
    out.append(move(raised(.36, .56, .020, .030, GUN, .006), px, Y, .10))
    for x in (-.15, .15):
        for z in (-.15, .35):
            out.append(bolt((px+x, Y-.030, z), (0, -1, 0), .0095, .008))
    motor = [(-.105, 0), (-.105, .040), (-.098, .048)]
    for k in range(8):
        motor += [(-.085+.020*k, .048), (-.085+.020*k, .058), (-.077+.020*k, .058), (-.077+.020*k, .048)]
    motor += [(.085, .048), (.095, .040), (.095, 0)]
    out.append(lathe("Motor", motor, STEEL, 24, turn=Matrix.Rotation(math.pi/2, 3, "Y"), at=(px-.010, Y-.090, -.065)))
    out.append(box(.050, .110, .125, GUN, .008, (px+.115, Y-.085, -.065)))
    for z in (-.110, -.020):
        out.append(bolt((px+.115, Y-.140, z), (0, -1, 0), .0085, .008))
    out.append(lathe("Reservoir", [(-.115, 0), (-.115, .030), (-.100, .052), (-.080, .058), (.110, .058), (.130, .052), (.145, .030), (.145, 0)], TEAL, 26, at=(px-.070, Y-.088, .190)))
    for z in (.110, .285):
        out.append(lathe("Band", [(-.010, .055), (-.010, .0615), (.010, .0615), (.010, .055)], STEEL, 26, at=(px-.070, Y-.088, z)))
    out.append(lathe("Filler", [(.140, .018), (.158, .018), (.160, .024), (.174, .024), (.176, .020), (.176, 0)], ORANGE, 12, at=(px-.070, Y-.088, .190)))
    out.append(lathe("Accumulator", [(-.085, 0), (-.082, .024), (-.060, .044), (.060, .044), (.082, .024), (.085, 0)], WHITE, 24, at=(px+.085, Y-.075, .200)))
    out.append(lathe("Band", [(-.009, .041), (-.009, .0475), (.009, .0475), (.009, .041)], STEEL, 24, at=(px+.085, Y-.075, .200)))
    out.append(tube([(px-.070, Y-.088, .078), (px-.070, Y-.090, .035), (px-.050, Y-.090, .005), (px-.050, Y-.090, -.010)], .0090, COPPER, 8, smooth=2))
    out.append(tube([(px+.115, Y-.085, .0), (px+.115, Y-.080, .06), (px+.085, Y-.076, .095), (px+.085, Y-.075, .118)], .0085, COPPER, 8, smooth=2))
    out.append(tube([(px+.130, Y-.060, .0), (px+.158, Y-.030, .06), (px+.160, Y-.026, .38), (.42, 1.262, .46), (.42, 1.262, .54)], .0078, COPPER, 8, smooth=2))
    out.append(tube([(px+.100, Y-.060, .0), (px+.020, Y-.028, .05), (px+.012, Y-.026, .41), (-.30, Y-.028, .44), (-.42, 1.262, .48), (-.42, 1.262, .54)], .0078, COPPER, 8, smooth=2))
    # Extinguisher in a clamp between the two.
    out.append(lathe("Bottle", [(-.150, 0), (-.150, .036), (-.140, .043), (.080, .043), (.105, .030), (.115, .016), (.135, .016), (.135, 0)], ORANGE, 22, at=(.02, Y-.075, .10)))
    for z in (.0, .13):
        out.append(lathe("Clamp", [(-.010, .041), (-.010, .0465), (.010, .0465), (.010, .041)], STEEL, 22, at=(.02, Y-.075, z)))
        out.append(box(.040, .050, .020, STEEL, .003, (.02, Y-.020, z)))
    out.append(box(.018, .070, .012, GUN, .003, (.02, Y-.090, .245)))
    out.append(tube([(.02, Y-.090, .222), (.055, Y-.105, .215), (.072, Y-.095, .13), (.066, Y-.085, .03)], .0075, RUBBER, 7, smooth=2))
    out.append(move(slab(1.20, .06, .004, [(0, .010), (0, .022), (.002, .023)], STRIPE), 0, Y, -.42))
    return out


def outside(H):
    out = []
    span = lambda lo, hi, z, h, m, lift: H.put(raised(math.radians(hi-lo)*SKIN, h, .004, lift, m, .002), (lo+hi)/2, z)
    out.append(span(41, 319, -.86, .15, TEAL, .004))
    out.append(span(41, 319, -.775, .012, ORANGE, .007))
    for d in range(60, 301, 24):
        if 170 < d < 190:
            continue
        out.append(H.put(raised(.055, 1.58, .014, .026, STEEL, .007), d, .055))
        for z in (-.62, -.2, .25, .72):
            out.append(H.seat(hexbolt("Rib bolt", .012, .009, WORN), d, z, .025))
    for s in (-1, 1):
        # Winch cover with louvres, a pressure tank and lines round the back.
        out.append(H.put(raised(.40, .50, .040, .030, SERVICE, .008), s*72, .32))
        for k in range(6):
            out.append(H.put(raised(.31, .024, .009, .046, GUN, .005), s*72, .16+k*.052))
        for x in (-.17, .17):
            for z in (.10, .54):
                out.append(H.seat(hexbolt("Cover bolt", .012, .009, WORN), s*72+math.degrees(x/SKIN), z, .029))
        out.append(H.seat(handle(.20, .012, .040), s*72, .50, .028))
        for d in (52, 128):
            out.append(H.seat(box(.12, .060, .075, ORANGE, .012), s*d, .905, .020))
        # Beacons by the door.
        for z in (.70,):
            out.append(H.seat(box(.10, .055, .16, GUN, .012), s*46, z, .020))
            out.append(H.seat(lathe("Door lamp", [(.0, .032), (.018, .030), (.030, .018), (.034, 0)], "LED amber", 20, turn=RX), s*46, z+.028, .046))
        for k, m in ((168, COPPER), (173, GUN)):
            out.append(pipe([polar(180+s*(180-k), SKIN+.030, z) for z in (-.97, -.4, .2, .97)], .018, m))
        for z in (-.55, 0, .55):
            out.append(H.seat(box(.25, .070, .045, STEEL, .008), 180+s*9.5, z, .020))
        out.append(H.put(raised(.42, .34, .030, .022, GUN, .006), s*108, -.45))
        out.append(H.put(raised(.36, .28, .020, .030, SERVICE, .005), s*108, -.45))
    for z in (-.60, -.24, .12, .48, .84):
        out.append(H.seat(handle(.32, .0135, .062, WORN), 144, z))
    # Air bottles of the door on the left cover plate, their line runs to the hinge; a coil of rope on the right one.
    for k in (-1, 1):
        d = 108+k*4.2
        b = lathe("Bottle", [(-.150, 0), (-.145, .030), (-.125, .046), (.100, .046), (.128, .030), (.138, .014), (.152, .014), (.152, 0)], WHITE if k < 0 else SERVICE, 22, at=polar(d, SKIN+.026, -.46))
        out.append(b)
        out.append(H.seat(lathe("Valve", [(0, .012), (.014, .012), (.016, .016), (.024, .016), (.024, 0)], ORANGE, 10, turn=RX), d, -.300, .034))
    for z in (-.54, -.39):
        out.append(H.put(raised(.300, .030, .004, .030, STEEL, .003), 108, z))
        for x in (-.128, 0, .128):
            out.append(H.seat(bolt((x, 0, 0), (0, -1, 0), .0095, .008), 108, z, .030))
    out.append(tube([polar(104, SKIN+.030, -.302), polar(103, SKIN+.034, -.22), polar(100, SKIN+.036, -.12), polar(95, SKIN+.036, -.10), polar(58, SKIN+.036, -.10), polar(47, SKIN+.036, -.06), polar(41, SKIN+.030, .10), polar(40, SKIN+.030, .80), polar(37.5, SKIN+.020, .90)], .0095, COPPER, 8, smooth=3))
    for d in (92, 78, 64, 50):
        out.append(H.seat(box(.022, .046, .040, STEEL, .004), d, -.10, .020))
    ring_ = []
    for k in range(2):
        r = .115+.004*(k % 2)
        ring_.append(tube([(r*math.cos(math.tau*i/20), -.010-.018*k, r*math.sin(math.tau*i/20)) for i in range(20)], .0105, "Cargo strap", 7, True))
    for o in ring_+[box(.030, .060, .028, STEEL, .005, (0, -.020, .096)), box(.030, .060, .028, STEEL, .005, (0, -.020, -.096)), box(.030, .012, .050, STEEL, .005, (0, -.048, .110)), box(.030, .012, .050, STEEL, .005, (0, -.048, -.110))]:
        out.append(H.seat(o, -108, -.45, .012))
    # Inspection door at the back between the lines: hinges, latch.
    out.append(H.put(rim(.26, .36, .030, .018, .016, .004, GUN, .003), 204, .40))
    out.append(H.put(raised(.222, .322, .016, .012, TEAL, .004), 204, .40))
    for z in (.29, .51):
        out.append(H.seat(box(.030, .026, .060, STEEL, .005), 204-5.0, z, .012))
    out.append(H.seat(handle(.09, .0075, .024), 204+2.4, .40, .010, math.pi/2))
    # Ground cable and its socket by the door, right.
    out.append(H.put(raised(.13, .18, .018, .030, GUN, .006), -47, -.50))
    out.append(H.seat(lathe("Socket", [(.0, .044), (.022, .044), (.026, .040), (.026, .030), (.010, .028), (.010, 0)], STEEL, 22, turn=RX), -47, -.48, .028))
    out.append(H.seat(box(.020, .020, .028, ORANGE, .004), -47, -.425, .046))
    for x in (-.048, .048):
        for z in (-.57, -.43):
            out.append(H.seat(bolt((x, 0, 0), (0, -1, 0), .0075, .006), -47, z, .030))
    out.append(tube([polar(-47, SKIN+.030, -.60), polar(-47, SKIN+.034, -.68), polar(-50, SKIN+.034, -.735), polar(-110, SKIN+.034, -.735), polar(-160, SKIN+.034, -.735), polar(-167, SKIN+.032, -.70), polar(-168, SKIN+.032, -.60)], .0110, RUBBER, 8, smooth=5))
    for d in range(-56, -160, -13):
        out.append(H.seat(box(.022, .050, .046, STEEL, .004), d, -.735, .020))
    out.append(move(slab(1.30, .034, .004, [(0, -.01), (0, .004), (.002, .006)], STRIPE), 0, FACE, -.968))
    return out


def door():
    """Closed: hangs in the opening. Its hinge is the top outer edge."""
    out = []
    z0, z1 = FLOOR+.006, HEAD-.006
    mid, tall = (z0+z1)/2, z1-z0
    w = 2*HALF-.016
    y = -1.284
    panel = slab(w, tall, .012, [(0, -.020), (0, .008), (.002, .012), (.005, .014)], TEAL)
    out.append(move(panel, 0, y, mid))
    inner = slab(w, tall, .012, [(0, 0), (0, .004), (.004, .006)], LINER)
    out.append(move(spin(inner, 180), 0, y+.016, mid))
    # Folds: five sections of a plate, ribs between them.
    for k in range(1, 5):
        z = z0+tall*k/5
        out.append(move(slab(w-.02, .046, .006, [(0, .008), (0, .022), (.003, .026)], STEEL), 0, y, z))
        for x in (-.72, -.36, 0, .36, .72):
            out.append(move(hexbolt("Rib bolt", .010, .007, WORN), x, y-.025, z))
        out.append(move(spin(slab(w-.06, .040, .006, [(0, .002), (0, .010), (.003, .013)], STEEL), 180), 0, y+.018, z))
    for s in (-1, 1):
        out.append(move(slab(.050, tall-.02, .006, [(0, .008), (0, .018), (.003, .021)], GUN), s*(w/2-.034), y, mid))
        out.append(move(spin(slab(.050, tall-.04, .006, [(0, .002), (0, .008), (.003, .010)], WHITE), 180), s*.52, y+.018, mid))
        # Lift arms on the hinge.
        for x in (.62,):
            out.append(move(slab(.075, .30, .014, [(0, .008), (0, .026), (.005, .030)], ORANGE), s*x, y, z1-.155))
            for q in (.05, .16, .26):
                out.append(move(hexbolt("Arm bolt", .012, .009, WORN), s*x, y-.029, z1-.02-q))
            out.append(lathe("Knuckle", band(-.05, .05, .018, .004), STEEL, 18, turn=Matrix.Rotation(math.pi/2, 3, "Y"), at=(s*x, HINGE[1]+.002, HINGE[2]-.004)))
    out.append(move(slab(w-.02, .11, .004, [(0, .008), (0, .018), (.002, .020)], STRIPE), 0, y, z0+.062))
    out.append(move(spin(slab(w-.02, .10, .004, [(0, .002), (0, .009), (.002, .010)], STRIPE), 180), 0, y+.018, z0+.060))
    # One long window in the second section from the top.
    z = z0+tall*.7
    out.append(move(rim(.98, .20, .055, .026, .028, .012, GUN, .005), 0, y, z))
    for x in (-.314, 0, .314):
        out.append(move(slab(.296, .150, .034, [(0, .008), (0, .0165), (.004, .018)], "Deep teal glazing"), x, y, z))
    # Lock bar: handle in the middle, a rod to each side, tongues that reach into the catches.
    z = -.70
    out.append(tube([(-w/2+.040, y-.032, z), (-.06, y-.032, z)], .0085, WORN, 8))
    out.append(tube([(.06, y-.032, z), (w/2-.040, y-.032, z)], .0085, WORN, 8))
    for x in (-.62, -.40, -.18, .18, .40, .62):
        out.append(box(.026, .040, .034, GUN, .005, (x, y-.018, z)))
    for s in (-1, 1):
        out.append(box(.075, .020, .034, STEEL, .005, (s*(w/2-.050), y-.032, z)))
    out.append(move(lathe("Lock", [(.0, .070), (.026, .070), (.034, .062), (.034, .030), (.044, .026), (.044, 0)], GUN, 26, turn=RX), 0, y, z))
    lever = box(.030, .016, .200, ORANGE, .006, (0, y-.050, z+.030))
    out.append(lever)
    for i in range(6):
        a = math.tau*i/6+.5
        out.append(bolt((.050*math.cos(a), y-.033, z+.050*math.sin(a)), (0, -1, 0), .0065, .005))
    # Stiffeners in the middle field, screws round the edge.
    for s in (-1, 1):
        out.append(move(slab(.050, tall*.2-.06, .008, [(0, .006), (0, .018), (.003, .021)], WHITE), s*.27, y, z0+tall*.5))
        for e in (-.11, .11):
            out.append(bolt((s*.27, y-.021, z0+tall*.5+e), (0, -1, 0), .0085, .006))
        for k in range(11):
            out.append(stud((s*(w/2-.034), y-.021, z0+.13+.155*k), (0, -1, 0), .0070))
            if k % 2:
                out.append(stud((s*.52, y+.028, z0+.13+.155*k), (0, 1, 0), .0070))
    for x in (-.44, -.157, .157, .44):
        for dz in (-.088, .088):
            out.append(stud((x, y-.026, z0+tall*.7+dz), (0, -1, 0), .0060, WORN))
    return finish("Door", out, HINGE)


def deck():
    out = []
    w, d = 1.44, 2.50
    out.append(box(w, d, .046, STEEL, .010, (0, 0, -.0265)))
    out.append(box(w-.20, d-.16, .026, GUN, .006, (0, 0, -.058)))
    for y in (-.95, -.475, 0, .475, .95):
        out.append(box(w-.10, .07, .030, STEEL, .006, (0, y, -.058)))
    out[0].data.transform(Matrix.Translation((0, 0, 0)))
    plate = slab(1.22, d-.20, .02, [(0, -.004), (0, -.001), (.002, 0)], MAT)
    plate.data.transform(Matrix.Translation((0, 0, -.0005)) @ Matrix.Rotation(-math.pi/2, 4, "X"))
    out.append(plate)
    for s in (-1, 1):
        edge = slab(1.22, .075, .004, [(0, -.004), (0, -.0015), (.001, 0)], STRIPE)
        edge.data.transform(Matrix.Translation((0, s*(d/2-.050), -.0005)) @ Matrix.Rotation(-math.pi/2, 4, "X"))
        out.append(edge)
        # Kerbs: a Puffin is 1.20 wide, they are 1.26 apart.
        out.append(box(.045, 1.96, .050, WHITE, .012, (s*.668, 0, .018)))
        for y in (-.55, .55):
            out.append(box(.050, .16, .052, ORANGE, .012, (s*.668, y, .018)))
        for e in (-1, 1):
            out.append(box(.095, .13, .030, GUN, .008, (s*.655, e*1.15, .008)))
            o = pipe([(0, -.035, 0), (0, -.030, .045), (0, 0, .062), (0, .030, .045), (0, .035, 0)], .010, ORANGE, 10)
            out.append(move(o, s*ARM_X, e*1.15, .015))
        for k in range(10):
            out.append(stud((s*(w/2-.0005), -1.08+.24*k, -.026), (s, 0, 0), .0075))
        # Guide shoes for the arms' lines, corner lamps, lashing rings on the mat.
        for e in (-1, 1):
            out.append(box(.040, .050, .016, GUN, .004, (s*.655, e*.965+.0, .024)))
            out.append(move(lathe("Lamp", [(.0, .0130), (.010, .0115), (.014, 0)], "LED amber", 12), s*.655, e*.965, .032))
            for q in (-.040, .040):
                out.append(bolt((s*(.655+.030), e*1.15+q, .022), (0, 0, 1), .0070, .006))
                out.append(bolt((s*(.655-.030), e*1.15+q, .022), (0, 0, 1), .0070, .006))
            out.append(to(lathe("Pit", [(.0015, .034), (.003, .034), (.004, .030), (.0010, .028), (.0010, 0)], STEEL, 18, turn=RX), (s*.40, e*.72, -.0005), (0, 0, 1)))
            out.append(tube([(s*.40-.018, e*.72, .003), (s*.40-.016, e*.72+.018, .007), (s*.40+.016, e*.72+.018, .007), (s*.40+.018, e*.72, .003)], .0045, ORANGE, 6))
    # Two grip strips where the skirt lands.
    for s in (-1, 1):
        for k in range(9):
            o = slab(.34, .022, .008, [(0, -.003), (0, .001), (.002, .0025)], STEEL)
            o.data.transform(Matrix.Translation((s*.33, -.96+.24*k, 0)) @ Matrix.Rotation(-math.pi/2, 4, "X"))
            out.append(o)
    for o in out:
        move(o, 0, 0, DECK_Z)
    return finish("Deck", out, (0, 0, DECK_Z))


def arms():
    parts = []
    long = 2.46
    for s, side_ in ((1, "L"), (-1, "R")):
        x = s*ARM_X
        # Middle stage: slides half the way.
        z = .782
        o = [box(.078, long, .056, STEEL, .006, (x, 0, z)), box(.090, long-.10, .012, GUN, .003, (x, 0, z))]
        for y in (-long/2+.03, long/2-.03):
            o.append(box(.094, .055, .068, TEAL, .006, (x, y, z-.002)))
        for k in range(9):
            for e in (-1, 1):
                o.append(move(spin(hexbolt("Stage bolt", .009, .006, WORN), 90*e), x+e*.044, -1.0+.25*k, z))
        parts.append(finish("Arm%s2" % side_, o, (x, 0, z)))
        # Outer stage with the pulleys.
        z = .712
        o = [box(.066, long, .070, ORANGE, .008, (x, 0, z))]
        for y in (-.90, -.30, .30, .90):
            o.append(bolt((x, y, z-.035), (0, 0, -1), .0085, .006))
        o.append(tube([(x-s*.040, -1.10, z-.020), (x-s*.040, 1.10, z-.020)], .0060, RUBBER, 6))
        for k in range(8):
            o.append(box(.016, .018, .020, STEEL, .003, (x-s*.038, -1.02+.29*k, z-.020)))
        for k in range(12):
            for e in (-1, 1):
                o.append(move(spin(slab(.10, .030, .012, [(0, -.004), (0, .002), (.002, .003)], GUN), 90*e), x+e*.033, -1.045+.19*k, z))
        o.append(box(.076, .10, .080, GUN, .010, (x, -long/2+.04, z)))
        o.append(box(.070, .012, .060, STRIPE, .003, (x, -long/2-.012, z)))
        o.append(box(.076, .07, .080, GUN, .010, (x, long/2-.035, z)))
        for y in (-1.15, 1.15):
            o.append(box(.060, .085, .055, GUN, .008, (x, y, z-.050)))
            o.append(lathe("Sheave", [(-.034, 0), (-.034, .026), (-.012, .026), (-.008, .018), (.008, .018), (.012, .026), (.034, .026), (.034, 0)], WORN, 20,
                           turn=Matrix.Rotation(math.pi/2, 3, "Y"), at=(x, y, z-.062)))
        arm = finish("Arm%s" % side_, o, (x, 0, z))
        parts.append(arm)
        for k, y in enumerate((-1.15, 1.15)):
            h = empty("Hook%d" % (k+(0 if s > 0 else 2)), (0, y, -.088))
            h.parent = arm
            parts.append(h)
            parts.append(empty("Eye%d" % (k+(0 if s > 0 else 2)), (x, y, DECK_Z+.077)))
    return parts


def garage():
    front, H = shell()
    parts = [finish("Hull", front+room()+outside(H)), door(), deck()]+arms()
    bpy.context.view_layer.update()
    motion(parts)
    return parts


def motion(parts):
    """The door turns, arms and deck slide out with a Puffin-sized box on the deck: nothing may touch."""
    by = {o.name: o for o in parts}
    tree = lambda o, m: BVHTree.FromPolygons([m @ v.co for v in o.data.vertices], [p.vertices for p in o.data.polygons])
    hull = tree(by["Hull"], Matrix())
    ok = True

    def clash(what, a, b, o, m, skip=lambda c: False):
        nonlocal ok
        hits = [m @ o.data.polygons[j].center for i, j in a.overlap(b)]
        spots = {tuple(round(c, 2) for c in p) for p in hits if not skip(p)}
        if spots:
            ok = False
            print("  %s: %s" % (what, sorted(spots)[:5]))
    for deg in range(0, 101, 5):
        m = by["Door"].matrix_world @ Matrix.Rotation(math.radians(-deg), 4, "X")
        clash("door at %d" % deg, hull, tree(by["Door"], m), by["Door"], m, lambda p: (p-Vector((p.x, HINGE[1], HINGE[2]))).length < .045)
    opened = tree(by["Door"], by["Door"].matrix_world @ Matrix.Rotation(math.radians(-100), 4, "X"))
    for step in range(0, 31, 2):
        t = step/10
        for name, k in (("ArmL", 1), ("ArmR", 1), ("ArmL2", .5), ("ArmR2", .5), ("Deck", 1)):
            m = Matrix.Translation((0, -t*k, 0)) @ by[name].matrix_world
            q = tree(by[name], m)
            clash("%s against hull at %.1f" % (name, t), hull, q, by[name], m, lambda p: p.z < FLOOR+.03)
            if step > 0:
                clash("%s against door at %.1f" % (name, t), opened, q, by[name], m)
    print("GARAGE GEOMETRY", "OK" if ok else "FAILED")


if __name__ == "__main__":
    for part in [a for a in sys.argv[1:] if not a.startswith("-")] or ["puffin", "garage"]:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        b42.materials()
        export(part, {"puffin": puffin, "garage": garage}[part]())
        if "--rough" in sys.argv:
            shutil.copy(bp.SOURCE/(part+".glb"), bp.MODELS/(part+".glb"))
