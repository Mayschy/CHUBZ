"""Geometry kit for the spaceport and the stations: chunky rounded shapes with paint,
roughness and baked occlusion in the vertices, so a whole building is one draw call
(scripts/fx/site.gdshader). Coordinates are Godot's: metres, y up, z towards the viewer.

    s = Site("port"); s.box((0,1,0),(2,2,2),TEAL); s.save()
writes assets/models/sites/<name>.glb and data/sites/<name>.json (colliders, lamps, spinners).
"""
import json
import math
import struct
from pathlib import Path
import numpy as np
import bpy
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[1]
CREAM, TEAL, ORANGE, AMBER, NAVY = "#ece6d6", "#2a9d95", "#ee6a2c", "#ffae2e", "#22384a"
STEEL, SILVER, DARK, RUBBER = "#5b7080", "#b8c4ca", "#2b3842", "#262c33"
RED, PINK, SKY, LEAF, MINT = "#d8412f", "#ef7fa8", "#6fc3e0", "#5da34a", "#9fe3cf"
CONCRETE, STONE, TARMAC, SAND, SNOW, WOOD, BASALT = "#a9a79d", "#8b8a83", "#4a5158", "#d9b77c", "#eaf3f8", "#9a6b43", "#3b3a40"
GLASS = "#28556b"
# rough, metal by colour; everything else is satin paint.
FINISH = {SILVER: (.32, .85), STEEL: (.42, .6), RUBBER: (.9, 0), CONCRETE: (.9, 0), STONE: (.92, 0), TARMAC: (.94, 0),
          SAND: (.95, 0), SNOW: (.6, 0), WOOD: (.8, 0), BASALT: (.9, 0), LEAF: (.85, 0), GLASS: (.12, .3)}


def lin(c):
    a = np.array([int(c[i:i+2], 16)/255 for i in (1, 3, 5)])
    return np.where(a <= .04045, a/12.92, ((a+.055)/1.055)**2.4)


def mat(at=(0, 0, 0), yaw=0, pitch=0, roll=0, scale=1):
    cy, sy, cp, sp, cr, sr = [f(math.radians(a)) for a in (yaw, pitch, roll) for f in (math.cos, math.sin)]
    ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    rx = np.array([[1, 0, 0], [0, cp, -sp], [0, sp, cp]])
    rz = np.array([[cr, -sr, 0], [sr, cr, 0], [0, 0, 1]])
    m = np.eye(4)
    m[:3, :3] = ry@rx@rz*scale
    m[:3, 3] = at
    return m


class Site:
    def __init__(self, name):
        self.name = name
        self.groups = {}
        self.group = "Base"
        self.stack = [np.eye(4)]
        self.data = {"boxes": [], "drums": [], "lamps": [], "spin": [], "smoke": []}
        self.soft = False                                        # soft shapes can be walked through
        self.rng = np.random.default_rng(7)

    # ---- frames
    def push(self, at=(0, 0, 0), yaw=0, pitch=0, roll=0, scale=1):
        self.stack.append(self.stack[-1]@mat(at, yaw, pitch, roll, scale))
        return self

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.stack.pop()

    def part(self, name, pivot=None, spin=None):
        """Following shapes go into this node. pivot: its origin; spin: turns per minute."""
        self.group = name
        if pivot is not None:
            p = self.stack[-1]@np.array([*pivot, 1.])
            self.groups.setdefault(name, {"pivot": p[:3], "sets": {}})
            self.data["spin"].append([name, spin or 0])

    def world(self, p):
        return (self.stack[-1]@np.array([*p, 1.]))[:3]

    # ---- raw
    def add(self, V, N, F, color, glow=None, local=None, wear=1.0):
        m = self.stack[-1] if local is None else self.stack[-1]@local
        V = np.asarray(V, float)@m[:3, :3].T+m[:3, 3]
        r = m[:3, :3]/np.cbrt(abs(np.linalg.det(m[:3, :3])))
        N = np.asarray(N, float)@r.T
        if isinstance(color, str):
            c = np.tile(lin(color), (len(V), 1))
            rough, metal = FINISH.get(color, (.5, .05))
        else:
            c, rough, metal = np.asarray(color, float), .5, .05
        g = self.groups.setdefault(self.group, {"pivot": np.zeros(3), "sets": {}})
        s = g["sets"].setdefault(glow or "Paint", [])
        s.append((V, N, np.asarray(F, int), c, np.tile([rough, metal], (len(V), 1)), self.soft))

    def solid(self, at, size, yaw=0):
        m = self.stack[-1]
        turn = math.degrees(math.atan2(m[0, 2], m[0, 0]))+yaw
        k = np.linalg.norm(m[:3, 0])
        self.data["boxes"].append([[round(float(x), 3) for x in self.world(at)], [round(x*k, 3) for x in size], round(turn, 2)])

    def drum(self, at, r, h):
        """Upright cylinder collider, `at` its base centre."""
        k = np.linalg.norm(self.stack[-1][:3, 0])
        p = self.world((at[0], at[1]+h/2, at[2]))
        self.data["drums"].append([[round(float(x), 3) for x in p], round(r*k, 3), round(h*k, 3)])

    def lamp(self, at, color="#ffd9a0", reach=16, power=3.0):
        self.data["lamps"].append([[round(float(x), 2) for x in self.world(at)], color, reach, power])

    def smoke(self, at, kind="steam", size=1.0):
        self.data["smoke"].append([[round(float(x), 2) for x in self.world(at)], kind, size])

    # ---- shapes
    def box(self, at, size, color, b=.06, yaw=0, pitch=0, roll=0, glow=None, hit=False, grid=2.2, taper=1.0):
        """Rounded box. taper scales the top in x and z."""
        h = np.array(size, float)/2
        b = min(b, h.min()*.8)
        V, N, F, shade = [], [], [], []
        def face(ax, sg):
            u, v = [(1, 2), (2, 0), (0, 1)][ax]
            nu, nv = [max(1, int(math.ceil((2*h[k]-2*b)/grid))) for k in (u, v)]
            start = len(V)
            for j in range(nv+1):
                for i in range(nu+1):
                    p = np.zeros(3)
                    p[ax] = sg*h[ax]
                    p[u] = (h[u]-b)*(2*i/nu-1)
                    p[v] = (h[v]-b)*(2*j/nv-1)
                    n = np.zeros(3)
                    n[ax] = sg
                    V.append(p); N.append(n); shade.append(1.)
            for j in range(nv):
                for i in range(nu):
                    a = start+j*(nu+1)+i
                    q = [a, a+1, a+nu+2, a+nu+1]
                    q = q if sg > 0 else q[::-1]
                    F.extend([(q[0], q[1], q[2]), (q[0], q[2], q[3])])
        for ax in range(3):
            for sg in (-1, 1):
                face(ax, sg)
        for ax in range(3):                         # twelve edges along ax
            u, v = [(1, 2), (2, 0), (0, 1)][ax]
            for su in (-1, 1):
                for sv in (-1, 1):
                    n = max(1, int(math.ceil((2*h[ax]-2*b)/grid)))
                    start = len(V)
                    for i in range(n+1):
                        for k in (0, 1):
                            p = np.zeros(3); m = np.zeros(3)
                            p[ax] = (h[ax]-b)*(2*i/n-1)
                            p[u] = su*(h[u] if k == 0 else h[u]-b)
                            p[v] = sv*(h[v]-b if k == 0 else h[v])
                            m[u if k == 0 else v] = su if k == 0 else sv
                            V.append(p); N.append(m); shade.append(1.13)
                    for i in range(n):
                        a = start+2*i
                        q = [a, a+2, a+3, a+1] if su*sv < 0 else [a, a+1, a+3, a+2]
                        F.extend([(q[0], q[1], q[2]), (q[0], q[2], q[3])])
        for sx in (-1, 1):
            for sy in (-1, 1):
                for sz in (-1, 1):
                    s = np.array([sx, sy, sz]); start = len(V)
                    for k in range(3):
                        p = s*(h-b); p[k] = s[k]*h[k]
                        n = np.zeros(3); n[k] = s[k]
                        V.append(p); N.append(n); shade.append(1.18)
                    F.append((start, start+1, start+2) if sx*sy*sz > 0 else (start, start+2, start+1))
        V = np.array(V)
        if taper != 1:
            k = 1+(taper-1)*(V[:, 1:2]/h[1]*.5+.5)
            V[:, [0, 2]] *= k
        c = np.clip(np.outer(shade, lin(color)), 0, 1) if isinstance(color, str) else color
        rm = FINISH.get(color, (.5, .05))
        self._tinted(V, N, F, c, rm, glow, mat(at, yaw, pitch, roll))
        if hit:
            self.solid(at, size, yaw)

    def _tinted(self, V, N, F, c, rm, glow, local):
        before = self.groups.get(self.group, {"sets": {}})["sets"].get(glow or "Paint", [])
        n = len(before)
        self.add(V, N, F, c, glow, local)
        s = self.groups[self.group]["sets"][glow or "Paint"]
        for i in range(n, len(s)):
            v, nn, f, col, _, soft = s[i]
            s[i] = (v, nn, f, col, np.tile(rm, (len(v), 1)), soft)

    def lathe(self, at, profile, color, seg=28, glow=None, yaw=0, pitch=0, roll=0, sharp=30, arc=360, squash=1.0, bands=None):
        """Turned shape: profile [(radius, y), ...] from bottom to top. Creases over `sharp` degrees stay hard."""
        P = np.array(profile, float)
        d = np.diff(P, axis=0)
        nrm = np.stack([d[:, 1], -d[:, 0]], 1)
        nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-9)
        V, N, F, C = [], [], [], []
        n = seg if arc == 360 else seg+1
        a = np.radians(np.arange(n)*arc/seg)
        for k in range(len(d)):
            ns = []
            for e, other in ((k, k-1), (k+1, k+1)):
                m = nrm[k]
                if 0 <= other < len(d) and nrm[k]@nrm[other] > math.cos(math.radians(sharp)):
                    m = nrm[k]+nrm[other]
                    m = m/np.linalg.norm(m)
                ns.append(m)
            start = len(V)
            for (r, y), m in zip(P[k:k+2], ns):
                for t in a:
                    V.append((r*math.sin(t), y, r*math.cos(t)*squash)); N.append((m[0]*math.sin(t), m[1], m[0]*math.cos(t)))
                    if bands: C.append(lin(bands[k]))
            for i in range(seg):
                j = (i+1) % n
                q = (start+i, start+j, start+n+j, start+n+i)
                if P[k][0] > 1e-6: F.append((q[0], q[1], q[2]))
                if P[k+1][0] > 1e-6: F.append((q[0], q[2], q[3]))
                if P[k][0] <= 1e-6 and P[k+1][0] > 1e-6: pass
                elif P[k+1][0] <= 1e-6 and P[k][0] > 1e-6: pass
        self.add(V, N, F, np.array(C) if bands else color, glow, mat(at, yaw, pitch, roll))

    def cyl(self, at, r, h, color, r2=None, seg=24, b=.05, glow=None, yaw=0, pitch=0, roll=0, hit=False, bands=None):
        """Upright drum standing on `at`, softened rims."""
        r2 = r if r2 is None else r2
        b = min(b, h*.4, r*.6 if r > 0 else b)
        n = max(1, int(h/2.6))
        side = [(r+(r2-r)*i/n, b+(h-2*b)*i/n) for i in range(n+1)]
        prof = [(0, 0), (max(r-b, 0), 0)]+side+[(max(r2-b, 0), h), (0, h)]
        self.lathe(at, prof, color, seg, glow, yaw, pitch, roll, sharp=50)
        if hit:
            self.drum(at, max(r, r2), h)

    def ball(self, at, r, color, squash=(1, 1, 1), seg=24, glow=None, rows=12, yaw=0, pitch=0, roll=0, cut=-90):
        """Ellipsoid. cut: latitude where it starts (0 gives a dome)."""
        t = np.radians(np.linspace(cut, 90, rows+1))
        prof = [(max(0., math.cos(x)), math.sin(x)) for x in t]
        m = mat(at, yaw, pitch, roll)
        m[:3, :3] = m[:3, :3]@np.diag(np.array(squash, float)*r)
        self.stack.append(self.stack[-1]@m)
        count = {k: len(v) for k, v in self.groups.get(self.group, {"sets": {}})["sets"].items()}
        self.lathe((0, 0, 0), prof, color, seg, glow, sharp=60)
        inv = np.linalg.inv(np.diag(np.array(squash, float)))
        s = self.groups[self.group]["sets"][glow or "Paint"]
        rot = mat((0, 0, 0), yaw, pitch, roll)[:3, :3]
        base = self.stack[-2][:3, :3]/np.cbrt(abs(np.linalg.det(self.stack[-2][:3, :3])))
        for i in range(count.get(glow or "Paint", 0), len(s)):
            v, n, f, c, u, soft = s[i]
            local = (v-self.stack[-1][:3, 3])@np.linalg.inv(self.stack[-1][:3, :3]).T
            n = local@inv.T@rot.T@base.T
            s[i] = (v, n/np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9), f, c, u, soft)
        self.stack.pop()

    def tube(self, pts, r, color, n=8, glow=None):
        P = np.array(pts, float)
        V, N, F = [], [], []
        up = np.array([0, 1., .01])
        for i in range(len(P)):
            d = P[min(i+1, len(P)-1)]-P[max(i-1, 0)]
            d = d/np.linalg.norm(d)
            a = np.cross(d, up if abs(d[1]) < .95 else np.array([1., 0, 0]))
            a = a/np.linalg.norm(a)
            e = np.cross(d, a)
            for k in range(n):
                t = 2*math.pi*k/n
                m = a*math.cos(t)+e*math.sin(t)
                V.append(P[i]+m*(r[i] if np.ndim(r) else r)); N.append(m)
        for i in range(len(P)-1):
            for k in range(n):
                q = (i*n+k, i*n+(k+1) % n, (i+1)*n+(k+1) % n, (i+1)*n+k)
                F.extend([(q[0], q[1], q[2]), (q[0], q[2], q[3])])
        for end, sg in ((0, -1), (len(P)-1, 1)):
            d = P[min(end+1, len(P)-1)]-P[max(end-1, 0)]
            d = d/np.linalg.norm(d)*sg
            start = len(V)
            for k in range(n):
                V.append(V[end*n+k]); N.append(d)
            for k in range(1, n-1):
                F.append((start, start+k+1, start+k) if sg < 0 else (start, start+k, start+k+1))
        self.add(V, N, F, color, glow)

    def ring(self, at, R, r, color, seg=36, n=8, glow=None, yaw=0, pitch=0, roll=0, arc=360):
        """Torus lying flat."""
        V, N, F = [], [], []
        m = seg if arc == 360 else seg+1
        for i in range(m):
            a = math.radians(i*arc/seg)
            for k in range(n):
                t = 2*math.pi*k/n
                d = np.array([math.sin(a)*math.cos(t), math.sin(t), math.cos(a)*math.cos(t)])
                V.append(np.array([math.sin(a), 0, math.cos(a)])*R+d*r); N.append(d)
        for i in range(seg):
            for k in range(n):
                q = (i*n+k, (i+1) % m*n+k, (i+1) % m*n+(k+1) % n, i*n+(k+1) % n)
                F.extend([(q[0], q[1], q[2]), (q[0], q[2], q[3])])
        self.add(V, N, F, color, glow, mat(at, yaw, pitch, roll))

    def prism(self, at, poly, depth, color, yaw=0, pitch=0, roll=0, glow=None, sharp=40, rows=1):
        """Outline [(x, y), ...] counter-clockwise, extruded along z, centred on `at`. Convex or star-shaped around its mean."""
        P = np.array(poly, float)
        n = len(P)
        V, N, F = [], [], []
        mid = P.mean(0)
        for sg in (-1, 1):
            start = len(V)
            V.append((*mid, sg*depth/2)); N.append((0, 0, sg))
            for p in P:
                V.append((*p, sg*depth/2)); N.append((0, 0, sg))
            for i in range(n):
                a, b = start+1+i, start+1+(i+1) % n
                F.append((start, a, b) if sg > 0 else (start, b, a))
        e = np.roll(P, -1, 0)-P
        m = np.stack([e[:, 1], -e[:, 0]], 1)
        m /= np.maximum(np.linalg.norm(m, axis=1, keepdims=True), 1e-9)
        for i in range(n):
            j = (i+1) % n
            ends = []
            for a, b in ((i, i-1), (i, j)):
                v = m[i]
                if m[i]@m[b] > math.cos(math.radians(sharp)):
                    v = m[i]+m[b]
                    v = v/np.linalg.norm(v)
                ends.append(v)
            start = len(V)
            for k in range(rows+1):
                z = depth*(k/rows-.5)
                V.append((*P[i], z)); N.append((*ends[0], 0))
                V.append((*P[j], z)); N.append((*ends[1], 0))
            for k in range(rows):
                q = (start+2*k, start+2*k+1, start+2*k+3, start+2*k+2)
                F.extend([(q[0], q[2], q[1]), (q[0], q[3], q[2])] if False else [(q[0], q[1], q[2]), (q[0], q[2], q[3])])
        self.add(V, N, F, color, glow, mat(at, yaw, pitch, roll))

    def text(self, s, at, height, color, yaw=0, pitch=0, depth=.05, glow=None, roll=0):
        """Raised letters, centred on `at`, facing +z."""
        c = bpy.data.curves.new("t", "FONT")
        c.font = bpy.data.fonts.load(FONT, check_existing=True)
        c.body = s
        c.extrude = depth/2
        c.bevel_depth = min(.012, height*.02)
        c.bevel_resolution = 0
        c.resolution_u = 2
        c.align_x = "CENTER"
        c.align_y = "CENTER"
        o = bpy.data.objects.new("t", c)
        bpy.context.scene.collection.objects.link(o)
        dg = bpy.context.evaluated_depsgraph_get()
        dg.update()
        me = o.evaluated_get(dg).to_mesh()
        me.calc_loop_triangles()
        co = np.array([v.co for v in me.vertices])
        size = height/(co[:, 1].max()-co[:, 1].min()) if len(s) and co[:, 1].max() > co[:, 1].min() else height
        V, N, F = [], [], []
        for t in me.loop_triangles:
            for i in t.vertices:
                V.append(co[i]*(size, size, 1)); N.append(t.normal)
            F.append((len(V)-3, len(V)-2, len(V)-1))
        V = np.array(V); V[:, 1] -= (V[:, 1].max()+V[:, 1].min())/2
        bpy.data.objects.remove(o)
        self.add(V, N, F, color, glow, mat(at, yaw, pitch, roll))

    # ---- occlusion and output
    def occlude(self, V, N, trees, reach=5.0, rays=22):
        k = np.arange(rays)+.5
        z = np.sqrt(1-k/rays*.96)
        a = math.pi*(1+5**.5)*k
        D = np.stack([np.sqrt(1-z*z)*np.cos(a), np.sqrt(1-z*z)*np.sin(a), z], 1)
        key = np.round(np.concatenate([V*200, N*8], 1)).astype(np.int64)
        _, first, back = np.unique(key, axis=0, return_index=True, return_inverse=True)
        out = np.empty(len(first))
        for q, i in enumerate(first):
            n = N[i]
            t = np.cross(n, (0, 1, 0) if abs(n[1]) < .9 else (1, 0, 0))
            t /= np.linalg.norm(t)
            b = np.cross(n, t)
            o = V[i]+n*.03
            total = 0.
            for d in D@np.stack([t, b, n]):
                if d[1] < 0 and o[1] > -.02:
                    f = o[1]/-d[1]
                    ground = max(0., 1-f/reach) if f < reach else 0.
                else:
                    ground = 0.
                hit = trees.ray_cast(o.tolist(), d.tolist(), reach)
                total += max(ground*.8, 1-hit[3]/reach if hit[0] is not None else 0.)
            out[q] = 1-total/rays
            if out[q] < .14: out[q] = .62                        # buried in another shape: only tints what sticks out
        return out[back.ravel()]

    def close_gaps(self):
        """Half-metre boxes around everything at walking height that has no collider yet."""
        q, n = .5, 256
        top = np.zeros((n, n))
        for g in self.groups.values():
            for sets in g["sets"].values():
                for V, _, F, _, _, soft in sets:
                    if soft or V[:, 1].max() < .35: continue
                    P = V[F]
                    lo, hi = P.min(1), P.max(1)
                    for a, b in zip(lo, hi):
                        if a[1] > .8 or b[1] < .35 or max(b[0]-a[0], b[2]-a[2]) > 7: continue
                        i0, i1, k0, k1 = (int(v//q)+n//2 for v in (a[0]+.12, b[0]-.12, a[2]+.12, b[2]-.12))
                        i1, k1 = max(i0, i1), max(k0, k1)
                        if i0 < 0 or k0 < 0 or i1 >= n or k1 >= n: continue
                        top[i0:i1+1, k0:k1+1] = np.maximum(top[i0:i1+1, k0:k1+1], min(3., b[1]))
        X, Z = np.meshgrid((np.arange(n)-n//2+.5)*q, (np.arange(n)-n//2+.5)*q, indexing="ij")
        for (x, y, z), (w, h, l), yaw in self.data["boxes"]:
            if y-h/2 > 1 or y+h/2 < .3: continue
            a = math.radians(yaw); u = (X-x)*math.cos(a)-(Z-z)*math.sin(a); v = (X-x)*math.sin(a)+(Z-z)*math.cos(a)
            top[(abs(u) < w/2+.35) & (abs(v) < l/2+.35)] = 0
        for (x, y, z), r, h in self.data["drums"]:
            if y-h/2 < 1: top[np.hypot(X-x, Z-z) < r+.35] = 0
        for a, b, w, _ in self.data.get("ramps", []):
            v = np.array((b[0]-a[0], b[2]-a[2])); L = np.linalg.norm(v); v = v/L
            u = (X-a[0])*v[0]+(Z-a[2])*v[1]; c = (X-a[0])*v[1]-(Z-a[2])*v[0]
            top[(u > -.6) & (u < L+.4) & (abs(c) < w/2+.3)] = 0
        top = np.ceil(top*2)/2
        count = 0
        for i in range(n):
            for k in range(n):
                h = top[i, k]
                if not h: continue
                k1 = k
                while k1+1 < n and top[i, k1+1] == h: k1 += 1
                i1 = i
                while i1+1 < n and (top[i1+1, k:k1+1] == h).all(): i1 += 1
                top[i:i1+1, k:k1+1] = 0
                self.data["boxes"].append([[round((i+i1+1)*q/2-n*q/2, 2), h/2, round((k+k1+1)*q/2-n*q/2, 2)], [(i1-i+1)*q-.1, h, (k1-k+1)*q-.1], 0])
                count += 1
        print("  %d colliders added" % count)

    def save(self, ground=True):
        polys, points = [], []
        for g in self.groups.values():
            for key, sets in g["sets"].items():
                for V, N, F, C, U, _ in sets:
                    if V[:, 1].max() < .06: continue          # road paint throws no shade
                    polys.extend((F+len(points)).tolist())
                    points.extend(V.tolist())
        if self.name == "port":                                  # where nothing may grow: 2 m cells
            P = np.array(points)[np.array(polys)]
            cells = set()
            for lo, hi, y in zip(P[:, :, [0, 2]].min(1), P[:, :, [0, 2]].max(1), P[:, :, 1].min(1)):
                if y > 6: continue
                for i in range(math.floor(lo[0]/2), math.floor(hi[0]/2)+1):
                    for k in range(math.floor(lo[1]/2), math.floor(hi[1]/2)+1): cells.add((i, k))
            self.data["taken"] = sorted(map(list, cells))
        tree = BVHTree.FromPolygons(points, polys, all_triangles=True)
        blob = bytearray()
        views, access, meshes, nodes = [], [], [], []
        names = sorted({k for g in self.groups.values() for k in g["sets"]})
        def push(a, kind, target, ct, norm=False, lo=False):
            while len(blob) % 4: blob.append(0)
            views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": a.nbytes, "target": target})
            blob.extend(a.tobytes())
            d = {"bufferView": len(views)-1, "componentType": ct, "count": len(a), "type": kind}
            if norm: d["normalized"] = True
            if lo: d["min"], d["max"] = a.min(0).tolist(), a.max(0).tolist()
            access.append(d)
            return len(access)-1
        tris = 0
        for name, g in self.groups.items():
            prims = []
            for key, sets in g["sets"].items():
                n = np.cumsum([0]+[len(s[0]) for s in sets])
                V = np.concatenate([s[0] for s in sets]); N = np.concatenate([s[1] for s in sets])
                N = N/np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)
                F = np.concatenate([s[2]+n[i] for i, s in enumerate(sets)])
                C = np.concatenate([s[3] for s in sets]); U = np.concatenate([s[4] for s in sets])
                # Winding by the normals, whatever the primitive did.
                fn = np.cross(V[F[:, 1]]-V[F[:, 0]], V[F[:, 2]]-V[F[:, 0]])
                flip = (fn*N[F].mean(1)).sum(1) < 0
                F[flip] = F[flip][:, ::-1]
                F = F[np.linalg.norm(fn, axis=1) > 1e-9]
                ao = self.occlude(V, N, tree) if key == "Paint" else np.ones(len(V))
                col = np.concatenate([np.clip(C, 0, 1), ao[:, None]], 1)
                tris += len(F)
                prims.append({"attributes": {
                    "POSITION": push((V-g["pivot"]).astype("<f4"), "VEC3", 34962, 5126, lo=True),
                    "NORMAL": push(N.astype("<f4"), "VEC3", 34962, 5126),
                    "COLOR_0": push(np.round(np.concatenate([np.sqrt(col[:, :3]), col[:, 3:]], 1)*255).astype("u1"), "VEC4", 34962, 5121, norm=True),   # square root: the shader squares it
                    "TEXCOORD_0": push(np.round(U*65535).astype("<u2"), "VEC2", 34962, 5123, norm=True)},
                    "indices": push(F.astype("<u4").ravel(), "SCALAR", 34963, 5125), "material": names.index(key)})
            meshes.append({"name": name, "primitives": prims})
            nodes.append({"name": name, "mesh": len(meshes)-1, "translation": [float(x) for x in g["pivot"]]})
        while len(blob) % 4: blob.append(0)
        doc = {"asset": {"version": "2.0", "generator": "CHUBZ site_kit"}, "scene": 0, "scenes": [{"nodes": list(range(len(nodes)))}],
               "nodes": nodes, "meshes": meshes, "materials": [{"name": n, "pbrMetallicRoughness": {"metallicFactor": 0}} for n in names],
               "bufferViews": views, "accessors": access, "buffers": [{"byteLength": len(blob)}]}
        j = json.dumps(doc, separators=(",", ":")).encode()
        j += b" "*(-len(j) % 4)
        out = ROOT/"assets/models/sites"/(self.name+".glb")
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_bytes(struct.pack("<III", 0x46546C67, 2, 28+len(j)+len(blob))+struct.pack("<II", len(j), 0x4E4F534A)+j+struct.pack("<II", len(blob), 0x004E4942)+blob)
        (ROOT/"data/sites").mkdir(parents=True, exist_ok=True)
        (ROOT/"data/sites"/(self.name+".json")).write_text(json.dumps(self.data, separators=(",", ":"))+"\n")
        print("SITE %s: %d triangles, %d nodes, %d KB" % (self.name, tris, len(nodes), out.stat().st_size//1024))


FONT = next(f for f in ("/usr/share/fonts/truetype/google-fonts/Poppins-Bold.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", "C:/Windows/Fonts/arialbd.ttf") if Path(f).exists())
