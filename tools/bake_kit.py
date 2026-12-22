"""Texture baker shared by build_chubz.py and bake_parts.py (Blender 5 / bpy).

Cycles bakes geometry facts into an atlas (position, normal, occlusion, edges,
material id). numpy paints on top of them: enamel, chips, grime, seams, rivets.
Everything is seeded, so a rebuild gives the same picture.
"""
import math
import bpy
import numpy as np
from scipy import ndimage


def lin(c):
    """'#rrggbb' -> linear rgb."""
    s = np.array([int(c[i:i+2], 16)/255 for i in (1, 3, 5)])
    return np.where(s <= .04045, s/12.92, ((s+.055)/1.055)**2.4)


def srgb(a):
    a = np.clip(a, 0, 1)
    return np.where(a <= .0031308, a*12.92, 1.055*a**(1/2.4)-.055)


def smooth(a, b, x):
    t = np.clip((x-a)/(b-a), 0, 1)
    return t*t*(3-2*t)


def _hash(x, y, z, seed):
    h = (x*374761393+y*668265263+z*2147483647*3+seed*974634777) & 0xffffffff
    h = ((h ^ (h >> 13))*1274126177) & 0xffffffff
    return ((h ^ (h >> 16)) & 0xffff)/65535.0


def noise(p, freq, seed=0):
    """Value noise in 0..1 on an (n,3) array."""
    q = p*freq+1000.0
    i = np.floor(q).astype(np.int64)
    f = q-i
    f = f*f*(3-2*f)
    out = 0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (f[:, 0] if dx else 1-f[:, 0])*(f[:, 1] if dy else 1-f[:, 1])*(f[:, 2] if dz else 1-f[:, 2])
                out = out+w*_hash(i[:, 0]+dx, i[:, 1]+dy, i[:, 2]+dz, seed)
    return out


_C = """
#include <math.h>
#include <stdint.h>
static inline double hs(int64_t x,int64_t y,int64_t z,int64_t s){
 int64_t h=(int64_t)((uint64_t)x*374761393u+(uint64_t)y*668265263u+(uint64_t)z*6442450941ull+(uint64_t)s*974634777u)&0xffffffff;
 h=((h^(h>>13))*1274126177)&0xffffffff; return ((h^(h>>16))&0xffff)/65535.0;}
void fbm(int64_t n,const double*p,double f0,int64_t seed,int oct,double*o){
 for(int64_t i=0;i<n;i++){ double t=0,a=1,m=0,f=f0;
  for(int k=0;k<oct;k++){ double q[3];int64_t c[3];double w[3];
   for(int d=0;d<3;d++){q[d]=p[i*3+d]*f+1000.0;c[d]=(int64_t)floor(q[d]);w[d]=q[d]-c[d];w[d]=w[d]*w[d]*(3-2*w[d]);}
   double v=0;int64_t s=seed+k*17;
   for(int x=0;x<2;x++)for(int y=0;y<2;y++)for(int z=0;z<2;z++)
    v+=(x?w[0]:1-w[0])*(y?w[1]:1-w[1])*(z?w[2]:1-w[2])*hs(c[0]+x,c[1]+y,c[2]+z,s);
   t+=a*v;m+=a;a*=.5;f*=2.03;}
  o[i]=t/m;}}
"""
_lib = None


def _native():
    """The same noise compiled with gcc when there is one (20x faster)."""
    global _lib
    if _lib is None:
        import ctypes, os, subprocess, tempfile
        try:
            d = tempfile.mkdtemp()
            open(os.path.join(d, "n.c"), "w").write(_C)
            subprocess.run(["gcc", "-O3", "-march=native", "-shared", "-fPIC", "-o", os.path.join(d, "n.so"), os.path.join(d, "n.c"), "-lm"], check=True, capture_output=True)
            _lib = ctypes.CDLL(os.path.join(d, "n.so"))
        except (OSError, subprocess.CalledProcessError):
            _lib = False
    return _lib


def fbm(p, freq, seed=0, octaves=4):
    if _native():
        import ctypes
        q = np.ascontiguousarray(p, np.float64)
        out = np.empty(len(q))
        D = ctypes.POINTER(ctypes.c_double)
        _lib.fbm(ctypes.c_int64(len(q)), q.ctypes.data_as(D), ctypes.c_double(freq), ctypes.c_int64(seed), octaves, out.ctypes.data_as(D))
        return out
    total, amp, norm = 0, 1.0, 0
    for k in range(octaves):
        total = total+amp*noise(p, freq*2.03**k, seed+k*17)
        norm += amp
        amp *= .5
    return total/norm


def _image(name, size):
    img = bpy.data.images.new(name, size, size, float_buffer=True, alpha=False)
    img.colorspace_settings.name = "Non-Color"
    return img


def _pixels(img):
    size = img.size[0]
    a = np.empty(size*size*4, dtype=np.float32)
    img.pixels.foreach_get(a)
    return a.reshape(size, size, 4)[:, :, :3]


def unwrap(objects, margin=.004, angle=66):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
        while o.data.uv_layers:
            o.data.uv_layers.remove(o.data.uv_layers[0])
        o.data.uv_layers.new(name="UVMap")
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(angle), island_margin=margin,
                             area_weight=.0, correct_aspect=True, scale_to_bounds=False)
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.average_islands_scale()
    bpy.ops.uv.pack_islands(rotate=True, margin=margin, shape_method="AABB")
    bpy.ops.object.mode_set(mode="OBJECT")


def facts(objects, size, ao_distance=.35, edge=.012, ao_samples=48, around=()):
    """Bake the geometry maps. Each object is baked alone, so limbs that move
    do not leave their shadow on the body. With `around` (fixed furniture,
    may be an empty list) everything shades everything."""
    together = around != ()
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.render.bake.margin = 0
    scene.render.bake.use_clear = False
    names = []
    for o in objects:
        for m in o.data.materials:
            if m.name not in names:
                names.append(m.name)
    probes = {}
    saved = {}
    for k, name in enumerate(names):
        m = bpy.data.materials[name]
        p = bpy.data.materials.new("probe")
        p.use_nodes = True
        t = p.node_tree
        t.nodes.clear()
        out = t.nodes.new("ShaderNodeOutputMaterial")
        emit = t.nodes.new("ShaderNodeEmission")
        t.links.new(emit.outputs[0], out.inputs[0])
        rgb = t.nodes.new("ShaderNodeCombineColor")
        rgb.inputs[0].default_value = (k+1)/64
        geo = t.nodes.new("ShaderNodeNewGeometry")
        bevel = t.nodes.new("ShaderNodeBevel")
        bevel.samples = 6
        bevel.inputs["Radius"].default_value = edge
        dot = t.nodes.new("ShaderNodeVectorMath")
        dot.operation = "DOT_PRODUCT"
        t.links.new(geo.outputs["Normal"], dot.inputs[0])
        t.links.new(bevel.outputs[0], dot.inputs[1])
        t.links.new(dot.outputs["Value"], rgb.inputs[1])
        ao = t.nodes.new("ShaderNodeAmbientOcclusion")
        ao.samples = 2
        ao.inputs["Distance"].default_value = ao_distance
        t.links.new(ao.outputs["AO"], rgb.inputs[2])
        t.links.new(rgb.outputs[0], emit.inputs[0])
        tex = t.nodes.new("ShaderNodeTexImage")
        t.nodes.active = tex
        probes[name] = (p, tex)
    maps = {}
    for key, kind, samples in (("pos", "POSITION", 1), ("nor", "NORMAL", 1), ("id", "EMIT", 1), ("soft", "EMIT", ao_samples)):
        img = _image(key, size)
        maps[key] = img
        for p, tex in probes.values():
            tex.image = img
        scene.cycles.samples = samples
        scene.cycles.use_denoising = False
        scene.render.bake.normal_space = "OBJECT"
        for o in objects:
            for other in objects:
                other.hide_render = other is not o and not together
            saved[o] = [s.material for s in o.material_slots]
            for s in o.material_slots:
                s.material = probes[s.material.name][0]
            bpy.ops.object.select_all(action="DESELECT")
            o.select_set(True)
            bpy.context.view_layer.objects.active = o
            bpy.ops.object.bake(type=kind)
            for s, m in zip(o.material_slots, saved[o]):
                s.material = m
    for o in objects:
        o.hide_render = False
    ident = np.rint(_pixels(maps["id"])[:, :, 0]*64).astype(int)
    soft = _pixels(maps["soft"])
    out = {"names": names, "id": ident, "pos": _pixels(maps["pos"]).copy(),
           "nor": _pixels(maps["nor"])*2-1, "edge": np.clip(1-soft[:, :, 1], 0, 1), "ao": soft[:, :, 2].copy()}
    for img in maps.values():
        bpy.data.images.remove(img)
    for p, tex in probes.values():
        bpy.data.materials.remove(p)
    return out


def rivets(theta, z, radius, count, levels, size):
    """Rows of dome rivets around a cylinder. Returns a height 0..1."""
    h = np.zeros_like(theta)
    step = math.tau/count
    a = (theta/step-np.floor(theta/step)-.5)*step*radius
    for level in levels:
        d = np.hypot(a, z-level)/size
        h = np.maximum(h, np.sqrt(np.clip(1-d*d, 0, 1)))
    return h


def paint(f, recipes, seed=1, extra=None):
    """recipes[name] = dict(color, metal, rough, kind, chips, grime, tone).
    extra(ctx) may edit ctx['height'|'color'|'rough'|'metal'] before the edges."""
    size = f["id"].shape[0]
    mask = f["id"] > 0
    P = f["pos"][mask].astype(np.float64)
    N = f["nor"][mask]
    ids = f["id"][mask]-1
    ao = f["ao"][mask]
    n = len(P)
    color = np.zeros((n, 3))
    metal = np.zeros(n)
    rough = np.zeros(n)
    height = np.zeros(n)          # metres
    chips = np.zeros(n)
    grime = np.zeros(n)
    under = np.zeros((n, 3))
    under_metal = np.ones(n)
    edge = smooth(.012, .20, f["edge"][mask])*smooth(.35, .8, ao)
    big = fbm(P, 4.2, seed, 4)
    mid = fbm(P, 19, seed+5, 4)
    fine = fbm(P, 110, seed+9, 2)
    for k, name in enumerate(f["names"]):
        s = ids == k
        if not s.any():
            continue
        r = recipes.get(name, dict(color="#808080"))
        c = lin(r["color"]) if isinstance(r["color"], str) else np.array(r["color"])
        kind = r.get("kind", "paint")
        tone = r.get("tone", .16)
        shade = 1+(big[s]-.5)*tone*2+(mid[s]-.5)*tone*.9
        color[s] = c*shade[:, None]
        metal[s] = r.get("metal", 0.0)
        rough[s] = r.get("rough", .45)+(mid[s]-.5)*.16+(fine[s]-.5)*.10
        chips[s] = r.get("chips", 0.0)
        grime[s] = r.get("grime", .5)
        under[s] = lin(r.get("under", "#aab2b4"))
        under_metal[s] = r.get("under_metal", .85)
        if kind == "metal":
            # Turned metal: rings around the axis plus fine scatter.
            ring = fbm(np.stack([P[s][:, 2]*.02, P[s][:, 2], P[s][:, 2]*0], 1), 420, seed+3, 1)
            rough[s] += (ring-.5)*.16
            height[s] += (ring-.5)*.00025
        elif kind == "rubber":
            height[s] += (fine[s]-.5)*.0012
        elif kind == "paint":
            height[s] += (fine[s]-.5)*.00035
    ctx = dict(P=P, N=N, ids=ids, names=f["names"], ao=ao, edge=edge, color=color, metal=metal, rough=rough,
               height=height, chips=chips, grime=grime, big=big, mid=mid, fine=fine, mask=mask, size=size)
    if extra:
        extra(ctx)
    color, metal, rough, height = ctx["color"], ctx["metal"], ctx["rough"], ctx["height"]
    # Painted edges rubbed to a lighter tint, then to bare metal in spots.
    rub = np.clip(edge*(.55+.9*mid), 0, 1)*np.clip(chips*1.4, 0, 1)
    color += (np.minimum(1, color*1.55+.05)-color)*(rub*.75)[:, None]
    wear = edge*.62+mid*.62+big*.34
    bare = smooth(1.10, 1.17, wear+chips*.22)*(chips > 0)
    spots = smooth(.795, .815, fbm(P, 34, seed+31, 3)+(big-.5)*.36)*(chips > .58)
    bare = np.maximum(bare, spots*.85)
    lip = smooth(1.05, 1.10, wear+chips*.22)*(chips > 0)
    color *= (1-.35*np.clip(lip-bare, 0, 1))[:, None]
    color += (under*(.8+.4*fine)[:, None]-color)*bare[:, None]
    metal += (under_metal-metal)*bare
    rough += (.38-rough)*bare
    height -= bare*.0009
    # Grime: crevices, and streaks that run down from them.
    crev = smooth(.86, .30, ao)
    streak = fbm(np.stack([P[:, 0], P[:, 1], P[:, 2]*.10], 1), 26, seed+50, 3)
    dirt = np.clip(crev*1.05+smooth(.60, .82, streak)*.40*(1-np.abs(N[:, 2])), 0, 1)*grime
    color += (color*np.array([.30, .27, .25])-color)*(dirt*.75)[:, None]
    rough += (.82-rough)*dirt*.55
    metal *= 1-.45*dirt
    maps = {}

    def back(values, channels):
        a = np.zeros((size, size, channels), np.float32)
        a[mask] = values if channels > 1 else values[:, None]
        return a
    maps["color"] = back(srgb(color), 3)
    maps["orm"] = back(np.stack([.35+.65*ao, np.clip(rough, .05, 1), np.clip(metal, 0, 1)], 1), 3)
    h = back(height, 1)[:, :, 0]
    near = ndimage.distance_transform_edt(~mask, return_distances=False, return_indices=True)
    h = h[near[0], near[1]]
    pos = f["pos"][near[0], near[1]]
    grad = []
    for axis in (1, 0):
        dp = np.linalg.norm(np.roll(pos, -1, axis)-np.roll(pos, 1, axis), axis=2)
        dh = np.roll(h, -1, axis)-np.roll(h, 1, axis)
        typical = np.median(dp[mask])
        grad.append(np.where((dp > typical*2.5) | (dp < 1e-7), 0, dh/np.maximum(dp, typical*.3)))
    nrm = np.stack([-grad[0], -grad[1], np.ones_like(h)], 2)
    nrm /= np.linalg.norm(nrm, axis=2, keepdims=True)
    maps["normal"] = nrm*.5+.5
    for key in ("color", "orm"):
        maps[key] = maps[key][near[0], near[1]]
    maps["normal"] = maps["normal"][near[0], near[1]]
    return maps


def to_image(name, a, color):
    size = a.shape[0]
    img = bpy.data.images.new(name, size, size, alpha=False)
    img.colorspace_settings.name = "sRGB" if color else "Non-Color"
    rgba = np.ones((size, size, 4), np.float32)
    rgba[:, :, :3] = np.clip(a, 0, 1)
    img.pixels.foreach_set(rgba.ravel())
    img.update()
    img.pack()
    return img


def material(name, maps):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    t = m.node_tree
    b = t.nodes.get("Principled BSDF")

    def tex(key, color):
        n = t.nodes.new("ShaderNodeTexImage")
        n.image = to_image("%s %s" % (name, key), maps[key], color)
        return n.outputs[0]
    t.links.new(tex("color", True), b.inputs["Base Color"])
    split = t.nodes.new("ShaderNodeSeparateColor")
    orm = tex("orm", False)
    t.links.new(orm, split.inputs[0])
    t.links.new(split.outputs[1], b.inputs["Roughness"])
    t.links.new(split.outputs[2], b.inputs["Metallic"])
    group = bpy.data.node_groups.get("glTF Material Output")
    if not group:
        group = bpy.data.node_groups.new("glTF Material Output", "ShaderNodeTree")
        group.interface.new_socket("Occlusion", in_out="INPUT", socket_type="NodeSocketFloat")
    g = t.nodes.new("ShaderNodeGroup")
    g.node_tree = group
    t.links.new(split.outputs[0], g.inputs[0])
    nm = t.nodes.new("ShaderNodeNormalMap")
    t.links.new(tex("normal", False), nm.inputs["Color"])
    t.links.new(nm.outputs[0], b.inputs["Normal"])
    return m


def assign(objects, baked, keep=()):
    """Replace every baked material slot with the atlas material."""
    for o in objects:
        me = o.data
        old = [m.name for m in me.materials]
        kept = [m for m in old if m in keep]
        index = np.empty(len(me.polygons), np.int32)
        me.polygons.foreach_get("material_index", index)
        new = [baked]+[bpy.data.materials[k] for k in kept]
        table = np.array([1+kept.index(m) if m in kept else 0 for m in old] or [0])
        me.materials.clear()
        for m in new:
            me.materials.append(m)
        me.polygons.foreach_set("material_index", table[index])
        me.update()
