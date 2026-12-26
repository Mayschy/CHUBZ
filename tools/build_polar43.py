"""Things that stand in the snow round Polar Cap: jump ramp, race gate, drop marker, camp.

    python3 tools/build_polar43.py [snow_kicker] [race_gate] [drop_marker] [polar_camp]
Writes assets/source/parts/<name>.glb; then tools/bake_parts.py <name> paints it.
Metres of the flight, origin on the ground in the middle. Blender +Y is -Z of the game. No lettering anywhere.
"""
import math
import random
import shutil
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
import bmesh
from mathutils import Matrix, Vector, noise
import bake_parts as bp
import build_parts42 as b42
import build_parts43 as b43
from build_parts42 import RX, WHITE, SERVICE, TEAL, ORANGE, STEEL, GUN, WORN, COPPER, RUBBER, PATINA, box, slab, raised, export, empty
from build_parts43 import lathe, tube, bolt, stud, to, finish, ribbon, coil, eye, YELLOW
import build_chubz as bc
from build_chubz import move, band

SNOW, CUT, ICE, WOOD = "Snow", "Snow cut", "Ice block", "Timber"
C_ORANGE, C_CREAM, C_TEAL, BURLAP, ROPE = "Canvas orange", "Canvas cream", "Canvas teal", "Burlap", "Rope"


def lump(x, y, z=0., f=1., seed=0):
    return noise.fractal(Vector((x*f+seed*7.3, y*f-seed*3.1, z*f)), 1.0, 2.0, 4)


def sheet(fn, nu, nv, material, wrap=False, name="Sheet"):
    """Grid of fn(u, v), u and v from 0 to 1; its front is du x dv."""
    v = [fn(i/nu, j/nv) for j in range(nv+1) for i in range(nu+(0 if wrap else 1))]
    c = nu if wrap else nu+1
    f = [(j*c+i, j*c+(i+1) % c, (j+1)*c+(i+1) % c, (j+1)*c+i) for j in range(nv) for i in range(nu)]
    return bc.mesh(name, v, f, material)


def heap(at, rx, ry, h, seed, material=SNOW, n=18, rings=6, rough=.22):
    """Snow that was thrown or blown somewhere."""
    def p(u, v):
        a = math.tau*u
        r = 1-v
        k = 1+rough*lump(math.cos(a), math.sin(a), 0, 1.4, seed)
        x, y = rx*r*k*math.cos(a), ry*r*k*math.sin(a)
        z = h*(1-r*r)**1.3*(1+rough*lump(x, y, 0, 2.2, seed+3))-.03
        return (at[0]+x, at[1]+y, at[2]+z)
    o = sheet(p, n, rings, material, True, "Heap")
    bc.weld(o)
    return o


def cut_block(size, at, rng, material=ICE, turn=0., edge=.03, skew=.012):
    """A sawn block: soft uneven corners."""
    o = box(*size, material, edge)
    for v in o.data.vertices:
        k = tuple(1 if c > 0 else -1 for c in v.co)
        r = random.Random(hash((k, at)) & 0xffff)
        v.co += Vector((r.uniform(-1, 1), r.uniform(-1, 1), r.uniform(-1, 1)))*skew
    o.data.transform(Matrix.Translation(at) @ Matrix.Rotation(turn, 4, "Z"))
    return o


def beam(a, b, w, d, material=WOOD, edge=.012):
    """Timber from a to b."""
    a, b = Vector(a), Vector(b)
    q = b-a
    o = box(w, d, q.length, material, edge)
    o.data.transform(Matrix.Translation((a+b)/2) @ q.to_track_quat("Z", "Y").to_matrix().to_4x4())
    return o


def peg(at, lean):
    """Ground peg with a hook; lean: direction of the pull, in plan."""
    d = Vector((-lean[0], -lean[1], 2.2)).normalized()
    p = Vector(at)
    return [tube([p-d*.05, p+d*.20], .014, ORANGE, 8), tube([p+d*.16, p+d*.16+Vector((lean[0], lean[1], 0)).normalized()*.045, p+d*.21+Vector((lean[0], lean[1], 0)).normalized()*.05], .009, STEEL, 7),
            heap((p.x, p.y, 0), .16, .14, .07, int(abs(p.x*91+p.y*37)) % 50, SNOW, 9, 3)]


def guy(top, foot):
    """Rope with a slack, a tensioner and its peg."""
    a, b = Vector(top), Vector(foot)
    lean = (a-b).to_2d().normalized()
    b = b+Vector((lean.x*-.03, lean.y*-.03, .15))
    pts = [a.lerp(b, t)-Vector((0, 0, .10*math.sin(math.pi*t))) for t in (0, .2, .4, .6, .8, 1)]
    out = [tube(pts, .0090, ROPE, 6)]
    m = pts[4]
    d = (pts[5]-pts[4]).normalized()
    t = box(.030, .016, .085, ORANGE, .004)
    t.data.transform(Matrix.Translation(m) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4())
    return out+[t]+peg((foot[0], foot[1], 0), lean)


# ------------------------------------------------------------------ jump ramp
def snow_kicker():
    rng = random.Random(5)
    W, L = 3.0, 6.5
    H = lambda u: 3.2*max(0., u)**1.7
    out = []
    # Two and a half passes of a skirt 1.2 m wide have pressed their edges in.
    tracks = [(-1.15, .10, .7), (.55, -.16, 1.9), (1.45, .12, 3.0), (-.25, .2, 4.4)]

    def groove(x, y):
        d = 0.
        for c, sway, ph in tracks:
            m = c+sway*math.sin(y*.42+ph)
            for e, deep, wide in ((-.58, .028, .055), (.58, .028, .055), (0, .010, .42)):
                d = max(d, deep*math.exp(-((x-m-e)/wide)**2))
        return d

    def top(u, v):
        x, y = -W+2*W*min(1, max(0, (u*62-1)/60)), -L+2*L*v
        turned = u < .5/62 or u > 61.5/62                    # the border is folded down behind the flank
        edge = max(0, (abs(x)-(W-.22))/.22)
        z = H(v)-groove(x, y)-.035*edge**2+.012*lump(x, y, 0, .9, 2)
        if turned:
            x *= (W-.07)/W
        return (x, y, max(z, -.04 if v < .01 else .0)-(.30 if turned else 0))
    out.append(sheet(top, 62, 64, SNOW, name="Track"))
    # Flanks: shovelled, flat bites one beside the other.
    for s in (-1, 1):
        def flank(u, v, s=s):
            y = -L+2*L*u
            h = max(.012, H(u)-.035)
            bite = .055*abs(math.sin(u*41+1.7*math.sin(v*5+u*9)))*min(1, h*1.5)*(1-v*.4)
            x = W+(1-v)*(.10+.20*h/3.2+.10*min(1, h))-bite*(v < .97)*(v > .02)+.05*lump(y, v*h, 0, .8, 4)*min(1, h)*(1-v)
            return (s*x, y, h*v-(.03 if v == 0 else 0))
        o = sheet(flank, 72, 9, CUT, name="Flank")
        if s < 0:
            o.data.flip_normals()
        out.append(o)
        for k in range(9):
            y = -5.2+1.28*k+rng.uniform(-.3, .3)
            out.append(heap((s*(W+.30+.12*k/9), y, 0), rng.uniform(.30, .5), rng.uniform(.45, .8), rng.uniform(.10, .22)+.02*k, 10+k+(30 if s > 0 else 0), SNOW, 14, 4))
        # Courses of ice where the flank is high.
        for row in range(6):
            z = .235+.47*row
            y = L-.42-.45*(row % 2)
            while y > -L:
                if H((y-.45+L)/(2*L)) < z+.26:
                    break
                out.append(cut_block((.46, .84, .44), (s*(W-.12+.03*rng.random()), y, z), rng, ICE, rng.uniform(-.02, .02)))
                y -= .88
    # Back wall.
    for row in range(7):
        z = .228+.455*row
        x = -W+.02-(.46 if row % 2 else 0)
        while x < W-.05:
            a, b = max(x, -W+.02), min(x+.92, W-.02)
            if b-a > .12:
                tall = min(.430, 2.93-z+.215)
                out.append(cut_block((b-a-.022, .55, tall), ((a+b)/2, L-.265+rng.uniform(-.02, .012), z-(.430-tall)/2), rng, ICE, rng.uniform(-.012, .012)))
            x += .92
    out.append(box(2*W-.3, .3, 2.7, CUT, .02, (0, L-.42, 1.35)))
    # The lip itself: a hand of packed snow over the top course.
    out.append(sheet(lambda u, v: (-W+2*W*u, L+.045*min(1, v*3)-.02*math.sin(u*23)*v*(1-v)*4, H(1)-.035*max(0, (abs(2*u-1)*W-(W-.22))/.22)**2+.012*lump(-W+2*W*u, L, 0, .9, 2)-groove(-W+2*W*u, L)-.34*v), 60, 3, CUT, name="Lip"))
    # Shoring: posts, two walers, raking props with steel shoes and stakes.
    Y = L+.095
    for x in (-2.35, -.80, .80, 2.35):
        out.append(beam((x, Y+.08, -.05), (x, Y+.08, 2.86), .17, .15))
        out.append(beam((x, Y+.18, 2.05), (x, L+1.18, .10), .12, .12))
        out.append(box(.30, .42, .035, STEEL, .008, (x, L+1.20, .03)))
        out.append(box(.15, .03, .20, STEEL, .006, (x, L+1.30, .12)))
        for e in (-.10, .10):
            out.append(bolt((x+e, L+1.12, .047), (0, 0, 1), .022, .02))
        for z in (.62, 2.18):
            out.append(box(.21, .02, .26, STEEL, .005, (x, Y+.335, z)))
            for e in (-.07, .07):
                for q in (-.085, .085):
                    out.append(bolt((x+e, Y+.345, z+q), (0, 1, 0), .018, .018))
        out.append(tube([(x+.02, L+1.36, -.1), (x+.0, L+1.33, .34)], .022, STEEL, 8))
        out.append(heap((x, L+1.36, 0), .34, .28, .12, int(x*10)+60, SNOW, 12, 4))
    for z in (.62, 2.18):
        out.append(beam((-2.85, Y+.24, z), (2.85, Y+.24, z), .15, .16))
    for a, b in ((-2.35, -.80), (.80, 2.35)):
        out.append(tube([(a, Y+.20, .66), (b, Y+.20, 2.12)], .018, STEEL, 8))
        t = box(.05, .05, .20, ORANGE, .01)
        t.data.transform(Matrix.Translation(((a+b)/2, Y+.20, 1.39)) @ Matrix.Rotation(math.atan2(b-a, 1.46), 4, "Y"))
        out.append(t)
    # Poles at the corners of the lip: orange, teal bands, a rag that shows the wind.
    for s in (-1, 1):
        for v, h in ((.985, 1.55), (.80, 1.25)):
            x, y, z = s*(W-.10), -L+2*L*v, H(v)
            out.append(tube([(x, y, z-.35), (x, y, z+h)], .034, ORANGE, 12))
            for q in (.35, .68):
                out.append(tube([(x, y, z+h*q-.07), (x, y, z+h*q+.07)], .0365, TEAL, 12))
            out.append(move(lathe("Cap", [(0, .046), (.03, .046), (.05, .030), (.055, 0)], WHITE, 12), x, y, z+h))
            out.append(heap((x, y, z-.02), .20, .20, .10, int(v*100)+s, SNOW, 10, 3))
            def rag(u, q, x=x, y=y, z=z+h-.06, s=s):
                w = .055*math.sin(u*7+q)*u
                return (x+.03+.42*u, y+w, z-.17*q*(1-u*.75)-.05*u-.02*math.sin(5*u))
            for k in (0, 1):
                o = sheet(rag, 8, 3, C_ORANGE if v > .9 else C_TEAL)
                if k:
                    o.data.flip_normals()
                    move(o, 0, -.004, 0)
                out.append(o)
    # The shovel stayed where the work stopped.
    out += shovel((W+.36, .9, .18), -.35, .5)
    return [finish("Kicker", out)]


def shovel(at, lean, turn):
    o = [tube([(0, 0, .22), (0, 0, 1.05)], .019, WOOD, 9), tube([(-.075, 0, 1.13), (-.05, 0, 1.06), (0, 0, 1.03), (.05, 0, 1.06), (.075, 0, 1.13)], .013, ORANGE, 7), tube([(-.085, 0, 1.13), (.085, 0, 1.13)], .017, RUBBER, 8),
         lathe("Socket", [(.20, .032), (.34, .026), (.34, .018)], STEEL, 12)]
    blade = sheet(lambda u, v: ((u-.5)*(.27-.05*(1-v)), .045*(abs(u-.5)*2)**2-.01, -.12+.36*v), 6, 4, STEEL)
    back = sheet(lambda u, v: ((u-.5)*(.27-.05*(1-v)), .045*(abs(u-.5)*2)**2-.004, -.12+.36*v), 6, 4, STEEL)
    back.data.flip_normals()
    m = Matrix.Translation(at) @ Matrix.Rotation(turn, 4, "Z") @ Matrix.Rotation(lean, 4, "X")
    for q in o+[blade, back]:
        q.data.transform(m)
    return o+[blade, back]


# ------------------------------------------------------------------ gate
def pylon(s):
    """Inflated tower of six cushions."""
    x = s*7.0
    out = []
    H, R0, R1 = 3.10, .56, .30
    k = 6
    colours = (C_TEAL, C_ORANGE, C_CREAM, C_ORANGE, C_CREAM, C_ORANGE)
    for i in range(k):
        z0, z1 = .16+(H-.16)*i/k, .16+(H-.16)*(i+1)/k
        rows = []
        for j in range(9):
            t = j/8
            z = z0+(z1-z0)*t
            r = R0+(R1-R0)*(z/H)
            rows.append((z, r*(.90+.13*math.sin(math.pi*t)**.6)))
        o = _smooth(rows, colours[i], 28)
        # Eight vertical seams pull the cloth in.
        for v in o.data.vertices:
            a = math.atan2(v.co.y, v.co.x)
            f = 1-.035*(1-abs(math.sin(a*4)))**6
            v.co.x *= f
            v.co.y *= f
        out.append(move(o, x))
        if i:
            r = (R0+(R1-R0)*z0/H)*.90
            out.append(move(lathe("Welt", [(z0-.018, r-.02), (z0-.018, r+.010), (z0, r+.018), (z0+.018, r+.010), (z0+.018, r-.02)], C_TEAL if i % 2 else GUN, 28), x))
    # Foot: a ballast collar with lacing eyes, on a sheet.
    out.append(move(lathe("Collar", [(.0, .70), (.03, .74), (.10, .73), (.17, .64), (.19, .52)], RUBBER, 32), x))
    for i in range(12):
        a = math.tau*(i+.5)/12
        out.append(stud((x+.725*math.cos(a), .725*math.sin(a), .10), (math.cos(a), math.sin(a), .3), .022))
    # Head: cap plate, D-rings for the ropes, lamp socket.
    r = R1*.93
    out.append(move(lathe("Head", [(H-.03, r-.02), (H-.03, r+.02), (H+.02, r+.02), (H+.05, r-.04), (H+.06, .10), (H+.10, .085), (H+.10, 0)], GUN, 26), x))
    for i in range(6):
        a = math.tau*i/6
        out.append(bolt((x+(r-.08)*math.cos(a), (r-.08)*math.sin(a), H+.052), (0, 0, 1), .020, .016))
    # Wire hood of the lamp.
    for i in range(4):
        a = math.tau*i/4+.4
        c, d = math.cos(a), math.sin(a)
        out.append(tube([(x+.11*c, .11*d, H+.05), (x+.125*c, .125*d, H+.17), (x+.085*c, .085*d, H+.275), (x, 0, H+.30)], .007, STEEL, 6, smooth=1))
    out.append(tube([(x+.124*math.cos(math.tau*i/16), .124*math.sin(math.tau*i/16), H+.17) for i in range(16)], .007, STEEL, 6, True))
    # Ropes in three directions.
    for a in (90, 210, 330):
        a = math.radians(a if s > 0 else 180-a)
        c, d = math.cos(a), math.sin(a)
        ring_ = Vector((x+(r+.025)*c, (r+.025)*d, H-.02))
        out.append(tube([ring_+Vector((-.03*d, .03*c, .02)), ring_+Vector((.045*c-.02*d, .045*d+.02*c, -.02)), ring_+Vector((.045*c+.02*d, .045*d-.02*c, -.02)), ring_+Vector((.03*d, -.03*c, .02))], .008, STEEL, 6))
        out += guy(ring_+Vector((.045*c, .045*d, -.02)), (x+1.75*c, 1.75*d, 0))
    # Sandbags on the collar.
    rng = random.Random(11 if s > 0 else 23)
    for i in range(7):
        a = math.tau*i/7+.2
        out.append(sandbag((x+.90*math.cos(a), .90*math.sin(a), .085), a+math.pi/2+rng.uniform(-.2, .2), i+(9 if s > 0 else 0)))
        if i in (0, 3, 5):
            b = a+.42
            out.append(sandbag((x+.86*math.cos(b), .86*math.sin(b), .235), b+math.pi/2+.2, i+20))
    # Blower: a box fan with a hose to the valve.
    bx, by = x+s*1.18, -.62
    out.append(box(.34, .30, .30, TEAL, .03, (bx, by, .19)))
    out.append(box(.38, .06, .03, GUN, .006, (bx, by-.10, .02)))
    out.append(box(.38, .06, .03, GUN, .006, (bx, by+.10, .02)))
    out.append(to(lathe("Grille", [(-.01, .12), (.015, .12), (.02, .11), (.02, .10), (.004, .098), (.004, 0)], GUN, 24, turn=RX), (bx, by-.15, .19), (0, -1, 0)))
    for q in (.035, .065):
        out.append(tube([(bx+q*math.cos(math.tau*i/14), by-.165, .19+q*math.sin(math.tau*i/14)) for i in range(14)], .004, STEEL, 5, True))
    for i in range(4):
        a = math.tau*i/4+.4
        out.append(tube([(bx, by-.165, .19), (bx+.108*math.cos(a), by-.165, .19+.108*math.sin(a))], .005, STEEL, 5))
    out.append(tube([(bx-.12, by, .34), (bx-.12, by, .42), (bx+.12, by, .42), (bx+.12, by, .34)], .012, ORANGE, 7))
    hose = [(bx-s*.12, by+.15, .19), (bx-s*.22, by+.30, .16), (bx-s*.38, by+.38, .20), (x+s*.55, -.12, .27)]
    out.append(tube(hose, .052, RUBBER, 10, smooth=2))
    for t in range(1, 9):
        p, q = _along(hose, t/9)
        w = lathe("Hoop", [(-.012, .050), (-.006, .060), (.006, .060), (.012, .050)], GUN, 12)
        w.data.transform(Matrix.Translation(p) @ q.to_track_quat("Z", "Y").to_matrix().to_4x4())
        out.append(w)
    out.append(heap((x, 0, 0), 1.25, 1.2, .09, 3 if s > 0 else 8, SNOW, 26, 4))
    return out


def _smooth(rows, material, n):
    return b43._lathe("Cushion", rows, material, n)


def _along(points, t):
    P = [Vector(p) for p in points]
    seg = [(b-a).length for a, b in zip(P, P[1:])]
    d = t*sum(seg)
    for a, b, l in zip(P, P[1:], seg):
        if d <= l:
            return a.lerp(b, d/l), (b-a).normalized()
        d -= l
    return P[-1], (P[-1]-P[-2]).normalized()


def sandbag(at, turn, seed):
    def p(u, v):
        a, b = math.tau*u, math.pi*(v-.5)
        c = math.cos(b)**.55
        x, y, z = .20*c*_pw(math.cos(a), .6), .115*c*_pw(math.sin(a), .7), .085*math.sin(b)
        k = 1+.12*lump(x*4, y*4, z*4, 1, seed)
        z = z*k
        return (x*k, y*k, max(z, -.075)+.02*math.sin(x*9+seed))
    o = sheet(p, 14, 7, BURLAP, True, "Bag")
    bc.weld(o)
    tie = tube([(.185, -.05, .0), (.205, 0, .012), (.185, .05, .0)], .010, ROPE, 6)
    b42.merge("Bag", [o, tie])
    o = bpy.context.object
    o.data.transform(Matrix.Translation(at) @ Matrix.Rotation(turn, 4, "Z"))
    return o


def _pw(v, e):
    return math.copysign(abs(v)**e, v)


def lamp(name, at, r=.075, h=.15, material="Gate lamp"):
    """The glass alone; its own node and material."""
    o = b43._lathe("Glass", [(0, r*.86), (h*.10, r), (h*.62, r), (h*.86, r*.72), (h*.97, r*.34), (h, 0)], material, 18)
    move(o, 0, 0, -h*.45)
    o = finish(name, [o], (0, 0, 0))
    o.location = at
    return o


def race_gate():
    out = pylon(-1)+pylon(1)
    return [finish("Gate", out), lamp("LampL", (-7, 0, 3.10+.10+.0675)), lamp("LampR", (7, 0, 3.10+.10+.0675))]


# ------------------------------------------------------------------ drop marker
def drop_marker():
    out = []
    # Canopy: blown over to one side, folds from the crown to the hem.
    cx, cy = -1.98, .62
    gores = 12

    def cloth(u, v, up=0.):
        a = math.tau*u
        r = 1-v
        wob = 1+.16*lump(math.cos(a), math.sin(a), 0, 1.3, 5)
        fold = math.sin(a*gores/1.0+2.2*lump(math.cos(a), math.sin(a), v, 1.0, 8))
        x = 1.05*r*wob*math.cos(a)
        y = 1.32*r*wob*math.sin(a)
        dome = (1-r**2.2)
        z = .40*dome*(1+.55*lump(x, y, 0, 1.2, 6))+.055*fold*r*(1-r*.35)*(.4+r)+.10*max(0, lump(x, y, 0, 2.4, 9))*dome
        x += .22*dome
        z = z+.02 if v > .02 else -.03
        return (cx+x, cy+y, max(z, -.03)+up)
    o = sheet(cloth, 96, 14, C_ORANGE, True, "Canopy")
    o.data.materials.append(bc.mat(C_CREAM))
    for p in o.data.polygons:
        p.material_index = (p.index % 96)//8 % 2
    bc.weld(o)
    out.append(o)
    # Vent ring and hem tape.
    crown = Vector(cloth(0, 1))
    out.append(tube([(crown.x+.075*math.cos(math.tau*i/12), crown.y+.075*math.sin(math.tau*i/12), crown.z+.012) for i in range(12)], .014, GUN, 7, True))
    # Snow over half of it.
    for i, (x, y, rx, ry, h) in enumerate(((-2.60, 1.25, .75, .62, .34), (-1.75, 1.72, .80, .45, .26), (-2.88, .45, .42, .70, .24), (-1.05, .02, .30, .40, .09), (-2.2, -.48, .62, .36, .15), (.10, 1.05, .55, .30, .10), (1.12, -.30, .42, .38, .12), (.35, -1.05, .6, .28, .08))):
        out.append(heap((x, y, 0), rx, ry, h, 30+i, SNOW, 20, 6))
    # Cords come together in a riser with a swivel, outside the free circle.
    knot = Vector((-.80, -.16, .06))
    for i in range(9):
        a = math.radians(-105+20*i)
        q = Vector(cloth((a/math.tau) % 1, .04))+Vector((0, 0, .02))
        sag = .5+.5*math.sin(i*2.1)
        m1 = q.lerp(knot, .35)+Vector((.10*math.sin(i*3.3), .08*math.cos(i*2.7), -.0))
        m2 = q.lerp(knot, .72)+Vector((.05*math.sin(i*5.1), .05*math.cos(i*4.3), .0))
        m1.z, m2.z = .015+.03*sag, .018+.02*(1-sag)
        out.append(tube([q, m1, m2, knot], .0085, ROPE, 5, smooth=2))
    out.append(lathe("Swivel", [(-.05, 0), (-.05, .030), (-.02, .036), (.02, .036), (.05, .030), (.05, 0)], STEEL, 14, turn=Matrix.Rotation(math.pi/2, 3, "Y"), at=tuple(knot)))
    out.append(tube([knot+Vector((.045+.032+.032*math.cos(math.tau*i/10), .032*math.sin(math.tau*i/10), -.01)) for i in range(10)], .009, ORANGE, 6, True))
    for s in (-1, 1):
        out.append(ribbon([knot+Vector((.10, .012*s, -.02)), knot+Vector((.13, .08*s, -.045)), knot+Vector((.08, .20*s, -.05)), knot+Vector((.0, .30*s, -.052))], [(0, 0, 1)]*4, .045, "Cargo strap", .004))
        out.append(box(.05, .06, .012, STEEL, .003, (knot.x+.0, knot.y+.31*s, .012)))
    # Pole: three stages, it took a knock at the second.
    bx, by = .98, .52
    out.append(tube([(bx, by, .0), (bx+.02, by, .72)], .036, GUN, 12))
    out.append(tube([(bx+.02, by, .70), (bx+.035, by+.005, 1.02), (bx+.075, by+.012, 1.12), (bx+.17, by+.02, 1.30)], .027, ORANGE, 10, smooth=2))
    out.append(tube([(bx+.165, by+.02, 1.29), (bx+.285, by+.03, 1.62)], .019, STEEL, 9))
    for p, r in (((bx+.02, by, .70), .047), ((bx+.165, by+.02, 1.29), .036)):
        out.append(move(lathe("Collar", [(-.035, r-.008), (-.035, r), (.025, r), (.035, r-.010)], TEAL, 14), *p))
        out.append(tube([(p[0]+r*.8, p[1], p[2]), (p[0]+r+.035, p[1], p[2]+.005)], .009, WORN, 6))
        out.append(move(lathe("Wing", [(-.012, 0), (-.012, .018), (.012, .018), (.012, 0)], ORANGE, 8), p[0]+r+.04, p[1], p[2]+.005))
    # Three legs, one of them in the air.
    for a, r, z in ((20, .42, .0), (140, .33, .0), (262, .40, .05)):
        a = math.radians(a)
        c, d = math.cos(a), math.sin(a)
        out.append(tube([(bx+.03*c, by+.03*d, .42), (bx+r*c, by+r*d, z+.02)], .014, STEEL, 8))
        out.append(tube([(bx+.03*c, by+.03*d, .16), (bx+r*.62*c, by+r*.62*d, .16+z)], .009, STEEL, 6))
        out.append(move(lathe("Foot", [(-.01, .045), (.008, .045), (.018, .020), (.018, 0)], RUBBER, 12), bx+r*c, by+r*d, z+.012))
    out.append(move(lathe("Clamp", [(.38, .040), (.38, .052), (.45, .052), (.45, .040)], ORANGE, 14), bx, by, 0))
    out.append(heap((bx, by, 0), .34, .30, .09, 44, SNOW, 14, 4))
    # Battery with a lead up the pole.
    out.append(box(.20, .13, .13, TEAL, .015, (bx+.13, by+.24, .07)))
    out.append(box(.206, .02, .136, GUN, .004, (bx+.13, by+.21, .07)))
    out.append(tube([(bx+.06, by+.22, .135), (bx+.04, by+.14, .20), (bx+.048, by+.02, .34), (bx+.060, by, .60), (bx+.075, by, .95), (bx+.21, by+.02, 1.28), (bx+.30, by+.03, 1.58)], .008, RUBBER, 6, smooth=2))
    # Socket of the lamp.
    tip = Vector((bx+.285, by+.03, 1.62))
    d = Vector((.12, .01, .33)).normalized()
    m = Matrix.Translation(tip) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4()
    c = lathe("Cup", [(-.03, .024), (.0, .052), (.03, .058), (.04, .052), (.04, 0)], GUN, 16)
    c.data.transform(m)
    out.append(c)
    l = lamp("Lamp", (0, 0, 0), .048, .11, "Marker lamp")
    l.data.transform(d.to_track_quat("Z", "Y").to_matrix().to_4x4())
    l.location = tip+d*.088
    return [finish("Marker", out), l]


# ------------------------------------------------------------------ camp
def dome(at, r, h, door, colours, seed):
    """Tent over crossed poles. door: angle (degrees, 0 = -Y) of the entrance or None."""
    out = []
    n, m = 40, 10
    ribs = 8

    def p(u, v, lift=0.):
        a = math.tau*u
        b = math.pi/2*v
        k = abs(math.cos(a*ribs/2))
        s = 1-.045*(1-k)*math.sin(2*b+.3)
        x, y, z = (r+lift)*math.cos(b)**.86*math.cos(a)*s, (r+lift)*math.cos(b)**.86*math.sin(a)*s, (h+lift)*math.sin(b)**.92*s
        return (at[0]+x, at[1]+y, z)
    o = sheet(lambda u, v: p(u, v), n, m, colours[0], True, "Tent")
    o.data.materials.append(bc.mat(colours[1]))
    o.data.materials.append(bc.mat(GUN))
    for q in o.data.polygons:
        q.material_index = 2 if q.index >= n*(m-1) else (q.index % n)//(n//ribs) % 2
    bc.weld(o)
    out.append(o)
    # Poles outside, in sleeves.
    for i in range(ribs):
        u = i/ribs
        out.append(tube([p(u, v, .018) for v in (0, .08, .17, .28, .40, .52, .65, .80, .97)], .016, STEEL, 7))
        for v in (.17, .40, .65):
            a, b = Vector(p(u, v-.03, .018)), Vector(p(u, v+.03, .018))
            out.append(tube([a, b], .026, GUN, 8))
        q = Vector(p(u, 0, .03))
        w = (q-Vector((*at[:2], 0))).normalized()
        out += peg((q.x+w.x*.12, q.y+w.y*.12, 0), (-w.x, -w.y))[:2]
    out.append(move(lathe("Crown", [(h-.02, .13), (h+.015, .13), (h+.035, .10), (h+.04, 0)], GUN, 16), *at[:2], 0))
    # Snow valance.
    k = []
    for i in range(28):
        a = math.tau*i/28
        if door is not None and abs((math.degrees(a)+90-door+180) % 360-180) < 27:
            continue
        k.append(heap((at[0]+(r+.10)*math.cos(a), at[1]+(r+.10)*math.sin(a), 0), .30, .30, .16+.08*noise.noise(Vector((i*.7, seed, 0))), seed+i, SNOW, 9, 3))
    out += k
    if door is not None:
        a = math.radians(door)
        f = Vector((math.sin(a), -math.cos(a), 0))
        x = Vector((-f.y, f.x, 0))*1.0
        o = Vector((at[0], at[1], 0))+f*(r*.80)
        # Porch: a short vestibule with a hoop; one flap rolled up, one tied back.
        deep, w, hh = .34+.20*r, .46, .92
        arch = lambda t: (w*math.cos(math.pi*t), hh*math.sin(math.pi*t)**.72)
        def porch(u, v):
            e, z = arch(u)
            q = o+f*(v*deep+.0)+x*(-e*(1-.02*math.sin(v*3)))+Vector((0, 0, z*(1-.03*v)))
            return tuple(q)
        q = sheet(porch, 18, 4, C_ORANGE if colours[0] != C_ORANGE else C_TEAL, name="Porch")
        q.data.flip_normals()
        out.append(q)
        inner = sheet(lambda u, v: tuple(Vector(porch(u, v))-Vector((0, 0, .02))), 18, 4, C_CREAM, name="Porch inside")
        out.append(inner)
        out.append(tube([Vector(porch(i/16, 1.0)) for i in range(17)], .020, STEEL, 8))
        dark = bc.mesh("Dark", [tuple(o+f*(.24*r)+x*arch(i/12)[0]*.99+Vector((0, 0, arch(i/12)[1]*.99))) for i in range(13)], [tuple(range(13))], RUBBER, False)
        if dark.data.polygons[0].normal.dot(f) < 0:
            dark.data.flip_normals()
        out.append(dark)
        roll = o+f*(deep+.03)+Vector((0, 0, hh*.93))
        out.append(tube([roll-x*.25, roll+x*.25], .050, C_CREAM, 10))
        for e in (-.15, .15):
            c = lathe("Tie", [(-.012, .048), (-.012, .056), (.012, .056), (.012, .048)], ORANGE, 12)
            c.data.transform(Matrix.Translation(roll+x*e) @ x.to_track_quat("Z", "Y").to_matrix().to_4x4())
            out.append(c)
        out.append(box(.70, .42, .03, WOOD, .008))
        out[-1].data.transform(Matrix.Translation(o+f*(deep+.26)+Vector((0, 0, .022))) @ Matrix.Rotation(a, 4, "Z"))
    # Round window.
    return out


def mitten(at, colour, turn):
    """Hung by its cuff."""
    def p(u, v):
        a = math.tau*u
        t = v
        w = .055+.030*math.sin(min(1, t*1.25)*math.pi*.62)-(.075*max(0, t-.80)/.20)
        d = .030+.012*math.sin(t*math.pi)-(.030*max(0, t-.80)/.20)
        return (max(.002, w)*math.cos(a), max(.002, d)*math.sin(a), -.05-.21*t)
    o = [sheet(p, 12, 8, colour, True), tube([(.055, 0, -.12), (.095, 0, -.135), (.108, 0, -.170)], .024, colour, 8),
         lathe("Cuff", [(-.062, .050), (-.058, .066), (-.012, .066), (-.006, .055)], C_CREAM, 14)]
    for q in o:
        if q.name.startswith("Sheet"):
            q.data.flip_normals()
            bc.weld(q)
        if q.name.startswith("Cuff"):
            q.data.transform(Matrix.Diagonal((1, .62, 1, 1)))
        q.data.transform(Matrix.Translation(at) @ Matrix.Rotation(turn, 4, "Z"))
    o.append(box(.014, .030, .050, WOOD, .003, (at[0], at[1], at[2]+.004)))
    return o


def drum(at, colour, tilt=None):
    o = lathe("Drum", [(0, 0), (0, .175), (.012, .19), (.020, .19), (.024, .182), (.17, .182), (.18, .192), (.19, .182), (.33, .182), (.34, .192), (.35, .182), (.495, .182), (.50, .19), (.510, .19), (.518, .182), (.505, .172), (.505, 0)], colour, 26)
    cap = [move(lathe("Bung", [(0, .030), (.016, .030), (.020, .024), (.020, 0)], WORN, 10), .10, .05, .505), move(lathe("Bung", [(0, .018), (.012, .018), (.014, 0)], WORN, 8), -.11, -.04, .505)]
    b = lathe("Belt", [(.225, .1815), (.225, .1845), (.295, .1845), (.295, .1815)], WHITE, 26)
    m = Matrix.Translation(at)
    if tilt is not None:
        m = m @ Matrix.Rotation(tilt, 4, "Z") @ Matrix.Translation((0, 0, .19)) @ Matrix.Rotation(math.pi/2, 4, "X")
    for q in [o, b]+cap:
        q.data.transform(m)
    return [o, b]+cap


def sledge(at, turn):
    """Two runners, slats, lashed crates and a rolled mat."""
    o = []
    for s in (-1, 1):
        x = s*.26
        o.append(tube([(x, -.78, .035), (x, .50, .035), (x, .70, .075), (x, .82, .19), (x, .80, .31), (x, .72, .35)], .024, ORANGE, 8, smooth=2))
        for y in (-.60, -.15, .30):
            o.append(tube([(x, y, .05), (x*.92, y, .215)], .016, STEEL, 7))
            o.append(stud((x*1.03, y, .205), (s, 0, 0), .014))
        o.append(beam((x*.92, -.74, .225), (x*.92, .66, .225), .035, .035))
        o.append(tube([(x*.92, .60, .23), (x*.97, .72, .35)], .014, STEEL, 7))
    for k in range(7):
        o.append(box(.58, .10, .022, WOOD, .005, (0, -.66+.20*k, .252)))
    o.append(tube([(-.26, .72, .35), (0, .77, .36), (.26, .72, .35)], .018, ORANGE, 8))
    o.append(box(.42, .46, .30, WHITE, .025, (0, -.42, .415)))
    o.append(box(.43, .47, .035, TEAL, .010, (0, -.42, .505)))
    for s in (-1, 1):
        o.append(box(.050, .018, .060, GUN, .004, (s*.11, -.66, .495)))
    o.append(box(.36, .34, .22, TEAL, .02, (.02, .06, .375)))
    o.append(tube([(-.24, .33, .355), (.24, .33, .355)], .085, C_ORANGE, 14))
    for e in (-.14, .14):
        o.append(lathe("Strap", [(-.018, .084), (-.018, .092), (.018, .092), (.018, .084)], "Cargo strap", 16, turn=Matrix.Rotation(math.pi/2, 3, "Y"), at=(e, .33, .355)))
    for y, h, w in ((-.52, .567, .222), (-.31, .567, .222), (.06, .487, .19)):
        o.append(ribbon([(-w-.03, y, .27), (-w, y, h-.03), (-w+.02, y, h), (w-.02+.01, y, h), (w+.008, y, h-.03), (w+.03, y, .27)], [(-1, 0, .1), (-1, 0, .5), (-.3, 0, 1), (.3, 0, 1), (1, 0, .5), (1, 0, .1)], .035, "Cargo strap", .006))
    o.append(tube([(-.20, .76, .355), (-.10, 1.05, .16), (.05, 1.35, .03), (.25, 1.55, .02), (.18, 1.75, .02), (-.02, 1.66, .025)], .012, ROPE, 6, smooth=3))
    m = Matrix.Translation(at) @ Matrix.Rotation(turn, 4, "Z")
    for q in o:
        q.data.transform(m)
    return o


def polar_camp():
    rng = random.Random(8)
    out = []
    A, B = (-1.95, .55), (1.55, .85)
    out += dome((*A, 0), 1.55, 1.42, 0, (C_ORANGE, C_CREAM), 3)
    out += dome((*B, 0), 1.20, 1.15, 38, (C_TEAL, C_CREAM), 40)
    # Tunnel with hoops.
    a, b = Vector((*A, 0))+Vector((1.38, .08, 0)), Vector((*B, 0))-Vector((1.08, .06, 0))
    d = (b-a).normalized()
    e = Vector((-d.y, d.x, 0))
    def tunnel(u, v, k=1.):
        t = math.pi*u
        bulge = 1+.05*abs(math.sin(v*3*math.pi))
        return tuple(a+(b-a)*v+e*(.43*k*bulge*math.cos(t))+Vector((0, 0, .74*k*bulge*math.sin(t)**.8)))
    out.append(sheet(lambda u, v: tunnel(u, v), 16, 18, C_CREAM, name="Tunnel"))
    for v in (.02, 1/3, 2/3, .98):
        out.append(tube([tunnel(i/14, v, 1.035) for i in range(15)], .018, ORANGE, 7))
    for v in (.2, .55, .85):
        for s in (-1, 1):
            q = a+(b-a)*v+e*s*.52
            out.append(heap((q.x, q.y, 0), .34, .22, .20, int(v*40)+s+80, SNOW, 12, 4))
    # Stove pipe through a plate in the big tent, elbow, hat, three stays.
    px, py = A[0]-.72, A[1]+.42
    out.append(tube([(px, py, .85), (px, py, 1.98)], .058, PATINA, 14))
    for z in (1.18, 1.52, 1.86):
        out.append(move(lathe("Pipe joint", [(z-.02, .056), (z-.015, .066), (z+.015, .066), (z+.02, .056)], STEEL, 16), px, py))
    out.append(move(lathe("Hat", [(2.05, .125), (2.055, .13), (2.12, .03), (2.125, 0)], STEEL, 18), px, py))
    out.append(move(lathe("Hat under", [(2.12, 0), (2.05, .125)], PATINA, 18), px, py))
    for i in range(3):
        t = math.tau*i/3
        out.append(tube([(px+.055*math.cos(t), py+.055*math.sin(t), 1.95), (px+.10*math.cos(t), py+.10*math.sin(t), 2.06)], .007, STEEL, 5))
    out.append(to(lathe("Flashing", [(-.02, .17), (.008, .17), (.014, .15), (.03, .065)], RUBBER, 20, turn=RX), (px+.0, py, 1.10), (-.45, .25, 1)))
    # Drying line with two pairs of mittens.
    p0, p1 = Vector((-.95, -2.45, 0)), Vector((1.65, -2.25, 0))
    for p, q in ((p0, -1), (p1, 1)):
        out.append(beam(p+Vector((0, 0, -.1)), p+Vector((0, 0, 1.28)), .05, .05))
        out.append(beam(p+Vector((0, -.14, 1.22)), p+Vector((0, .14, 1.22)), .035, .035))
        out += guy(p+Vector((0, 0, 1.24)), (p.x+q*.62, p.y+.02, 0))
        out.append(heap((p.x, p.y, 0), .22, .2, .11, int(q)+70, SNOW, 10, 4))
    line = lambda t: p0.lerp(p1, t)+Vector((0, 0, 1.24-.15*math.sin(math.pi*t)))
    out.append(tube([line(i/10) for i in range(11)], .0078, ROPE, 6))
    for k, (t, c) in enumerate(((.22, C_ORANGE), (.34, C_ORANGE), (.60, C_TEAL), (.72, C_TEAL))):
        q = line(t)
        out += mitten((q.x, q.y, q.z), c, .1+(.0 if k % 2 else math.pi)+.15*math.sin(k*2.2))
    # Fuel drums, one tipped over; a hand pump on the first.
    for x, y, c in ((3.35, .15, ORANGE), (3.78, .30, TEAL), (3.52, .60, ORANGE)):
        out += drum((x, y, 0), c)
        out.append(heap((x, y+.05, 0), .32, .30, .07, int(x*9), SNOW, 14, 3))
    out += drum((3.50, -.62, -.02), TEAL, .5)
    out.append(tube([(3.45, .20, .50), (3.45, .20, .80)], .020, STEEL, 8))
    out.append(move(lathe("Pump", [(.70, .0), (.70, .045), (.82, .045), (.84, .030), (.84, 0)], GUN, 14), 3.45, .20))
    out.append(tube([(3.45, .20, .80), (3.45, .08, .88), (3.45, -.10, .86)], .012, ORANGE, 7))
    out.append(tube([(3.41, .20, .76), (3.28, .16, .74), (3.20, .10, .55), (3.22, .02, .12), (3.34, -.10, .04)], .015, RUBBER, 7, smooth=2))
    out += sledge((-3.75, -1.55, 0), .35)
    # Wind wall of sawn snow, on the far side, lower towards its ends.
    N = 13
    for row in range(4):
        for i in range(N):
            t = (i+.5*(row % 2))/(N-1)
            if t > 1 or abs(t-.5)*2 > 1.12-.20*row-.12*(row > 2):
                continue
            ang = math.radians(152-124*t)
            x, y = 5.15*math.cos(ang), -.35+3.95*math.sin(ang)
            tx = math.atan2(3.95*math.cos(ang), -5.15*math.sin(ang))
            out.append(cut_block((.80, .36, .335), (x, y, .165+.342*row), rng, CUT, tx+rng.uniform(-.05, .05), .035, .016))
    for i in range(12):
        ang = math.radians(150-120*i/11)
        out.append(heap((5.40*math.cos(ang), -.35+4.22*math.sin(ang), 0), .62, .42, .30+.12*noise.noise(Vector((i*.9, 2, 0))), 100+i, SNOW, 12, 4))
    # Mast: lattice foot, tube, two dipoles, stays; the lamp sits on top.
    mx, my = 3.55, 2.05
    for i in range(3):
        t = math.tau*i/3+.5
        out.append(tube([(mx+.20*math.cos(t), my+.20*math.sin(t), 0), (mx+.05*math.cos(t), my+.05*math.sin(t), 1.10)], .016, STEEL, 7))
        for z in (.25, .55, .85):
            r0, r1 = .20-.15*z/1.1, .20-.15*(z+.22)/1.1
            u = t+math.tau/3
            out.append(tube([(mx+r0*math.cos(t), my+r0*math.sin(t), z), (mx+r1*math.cos(u), my+r1*math.sin(u), z+.22)], .008, STEEL, 5))
        out += guy((mx+.03*math.cos(t+.5), my+.03*math.sin(t+.5), 2.35), (mx+1.05*math.cos(t+.5), my+1.05*math.sin(t+.5), 0))
    out.append(tube([(mx, my, .95), (mx, my, 3.20)], .026, ORANGE, 10))
    for z in (1.12, 1.9, 2.6):
        out.append(move(lathe("Collar", [(z-.03, .025), (z-.03, .038), (z+.03, .038), (z+.03, .025)], GUN, 12), mx, my))
    for z, l, t in ((2.62, .52, .3), (2.88, .40, .3), (3.08, .30, .3)):
        c, d_ = math.cos(t), math.sin(t)
        out.append(tube([(mx-l*c, my-l*d_, z), (mx+l*c, my+l*d_, z)], .009, WORN, 6))
        for e in (-1, 1):
            out.append(tube([(mx+e*l*c-.02*c*e, my+e*l*d_-.02*d_*e, z), (mx+e*l*c+.01*c*e, my+e*l*d_+.01*d_*e, z)], .013, ORANGE, 6))
        out.append(box(.05, .05, .035, GUN, .005, (mx, my, z)))
    out.append(tube([(mx+.03, my-.03, 2.58), (mx+.035, my-.035, 1.6), (mx+.10, my-.05, .9), (mx+.12, my-.12, .10), (2.95, 1.55, .03), (2.60, 1.25, .16)], .010, RUBBER, 6, smooth=2))
    out.append(move(lathe("Cup", [(3.17, .03), (3.19, .055), (3.22, .060), (3.23, .054), (3.23, 0)], GUN, 14), mx, my))
    out.append(heap((mx, my, 0), .42, .40, .16, 61, SNOW, 16, 4))
    # Skis by the entrance, a box to sit on, trodden snow.
    for k in range(2):
        x = -3.20+.13*k
        out.append(ribbon([(x, -1.02+.02*k, .0), (x+.01, -.90, .60), (x+.02, -.80, 1.15), (x+.02, -.80, 1.30), (x+.02, -.86, 1.40)], [(0, -1, .2)]*5, .070, ORANGE if k else TEAL, .014))
        out[-1].data.materials[0] = bc.mat(ORANGE if k else TEAL)
    out.append(box(.50, .34, .30, WOOD, .02, (-.55, -1.35, .15)))
    out.append(box(.53, .37, .03, WOOD, .008, (-.55, -1.35, .315)))
    for e in (-.17, .17):
        out.append(box(.04, .345, .26, WOOD, .006, (-.55+e, -1.353, .15)))
    out += shovel((-2.75+5.35, -1.15, .16), -.12, .8)
    out.append(heap((2.6, -1.15, 0), .42, .36, .22, 93, SNOW, 16, 5))
    return [finish("Camp", out), lamp("Lamp", (mx, my, 3.23+.063), .052, .14, "Mast lamp")]


if __name__ == "__main__":
    for part in [a for a in sys.argv[1:] if not a.startswith("-")] or ["snow_kicker", "race_gate", "drop_marker", "polar_camp"]:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        b42.materials()
        for name in ("Gate lamp", "Marker lamp", "Mast lamp"):
            m = bpy.data.materials["LED amber"].copy()
            m.name = name
            bc.MATS[name] = m
        export(part, globals()[part]())
        if "--rough" in sys.argv:
            shutil.copy(bp.SOURCE/(part+".glb"), bp.MODELS/(part+".glb"))
