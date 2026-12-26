"""Studio pictures of the v0.0.42 parts with their game textures (Cycles, CPU).

    python3 tools/render_parts42.py <folder> [shot ...] [--samples=128] [--scale=100] [--raw]
Shots: duo duo_cut cabin booster hold family (and back under shut). --raw takes the unpainted hulls (a look at the shapes).
Metres of a rocket, Blender axes: -Y is the hatch side.
"""
import json
import math
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import bpy
import bmesh
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[1]
ARGS = sys.argv[1:]
OUT = Path(ARGS[0])
OUT.mkdir(parents=True, exist_ok=True)
OPT = dict((a[2:].split("=")+["1"])[:2] for a in ARGS if a.startswith("--"))
RAW = "raw" in OPT


# ------------------------------------------------------------------ materials
def flat(name, colour, rough, metal=0., glow=0.):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    s = m.node_tree.nodes["Principled BSDF"]
    s.inputs["Base Color"].default_value = (*colour, 1)
    s.inputs["Roughness"].default_value = rough
    s.inputs["Metallic"].default_value = metal
    if glow:
        s.inputs["Emission Color"].default_value = (*colour, 1)
        s.inputs["Emission Strength"].default_value = glow
    return m


def baked(name, folder="parts"):
    """The three game textures on one material."""
    key = name+" studio"
    if key in bpy.data.materials:
        return bpy.data.materials[key]
    m = bpy.data.materials.new(key)
    m.use_nodes = True
    t = m.node_tree
    s = t.nodes["Principled BSDF"]

    def image(kind, data):
        n = t.nodes.new("ShaderNodeTexImage")
        n.image = bpy.data.images.load(str(ROOT/("assets/textures/%s/%s_%s.webp" % (folder, name, kind))), check_existing=True)
        n.interpolation = "Cubic"
        if data:
            n.image.colorspace_settings.name = "Non-Color"
        return n
    t.links.new(image("color", False).outputs[0], s.inputs["Base Color"])
    split = t.nodes.new("ShaderNodeSeparateColor")
    t.links.new(image("orm", True).outputs[0], split.inputs[0])
    t.links.new(split.outputs[1], s.inputs["Roughness"])
    t.links.new(split.outputs[2], s.inputs["Metallic"])
    bump = t.nodes.new("ShaderNodeNormalMap")
    t.links.new(image("normal", True).outputs[0], bump.inputs["Color"])
    t.links.new(bump.outputs[0], s.inputs["Normal"])
    return m


GLOW = {"Bay lamp": 15.0, "Tractor emitter": 5.0, "Tractor coil": 2.0, "LampLens": 3.0, "NavPort": 2.5, "NavStarboard": 2.5}


def load(name, at=(0, 0, 0), turn=0., scale=1., folder="parts", path=None):
    """A game model standing at `at`; {node name: object}."""
    before = set(bpy.data.objects)
    where = ROOT/("assets/source/parts/%s.glb" % name if RAW and name in ("duo", "big_booster", "hold") else path or "assets/models/%s.glb" % name)
    bpy.ops.import_scene.gltf(filepath=str(where))
    new = [o for o in bpy.data.objects if o not in before]
    for o in new:
        for s in getattr(o, "material_slots", []):
            if not s.material:
                continue
            n = s.material.name.split(".")[0]
            if n.endswith(" baked"):
                s.material = baked(n[:-6], folder)
            elif n in GLOW and s.material.use_nodes:
                b = s.material.node_tree.nodes.get("Principled BSDF")
                b.inputs["Emission Color"].default_value = b.inputs["Base Color"].default_value
                b.inputs["Emission Strength"].default_value = GLOW[n]
    frame = Matrix.Translation(at) @ Matrix.Rotation(math.radians(turn), 4, "Z") @ Matrix.Scale(scale, 4)
    root = bpy.data.objects.new(name+" root", None)
    bpy.context.collection.objects.link(root)
    for o in new:
        if o.parent is None:
            o.parent = root
    root.matrix_world = frame
    bpy.context.view_layer.update()
    out = {}
    for o in new:
        out.setdefault(o.name.split(".")[0], o)
    out["root"] = root
    return out


def swing(parts, share=1.):
    for name, s in (("DoorL", 1), ("DoorR", -1)):
        o = parts[name]
        o.rotation_mode = "QUATERNION"
        o.rotation_quaternion = Matrix.Rotation(math.radians(105*share*s), 3, "Z").to_quaternion() @ o.rotation_quaternion
    bpy.context.view_layer.update()


# ------------------------------------------------------------------ studio
def studio(floor=0., back=9., tone=(.036, .039, .043)):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.device = "CPU"
    s.cycles.samples = int(OPT.get("samples", 128))
    s.cycles.use_adaptive_sampling = True
    s.cycles.adaptive_threshold = .015
    s.cycles.use_denoising = True
    s.cycles.denoiser = "OPENIMAGEDENOISE"
    s.cycles.max_bounces = 7
    s.cycles.transparent_max_bounces = 16
    s.cycles.sample_clamp_indirect = 6
    s.cycles.caustics_reflective = s.cycles.caustics_refractive = False
    s.render.resolution_x, s.render.resolution_y = 1920, 1080
    s.render.resolution_percentage = int(OPT.get("scale", 100))
    s.view_settings.view_transform = "AgX"
    s.view_settings.look = "AgX - Medium High Contrast"
    s.world = bpy.data.worlds.new("Studio")
    s.world.use_nodes = True
    s.world.node_tree.nodes["Background"].inputs[0].default_value = (.050, .055, .061, 1)
    # A seamless sweep: floor, curve, wall.
    rows = [(-40, 0), (back, 0)]+[(back+6*math.sin(a), 6-6*math.cos(a)) for a in [math.pi/2*k/24 for k in range(1, 25)]]+[(back+6, 60)]
    mesh = bpy.data.meshes.new("Sweep")
    mesh.from_pydata([(x, y, floor+z) for y, z in rows for x in (-80, 80)], [], [(2*i, 2*i+1, 2*i+3, 2*i+2) for i in range(len(rows)-1)])
    mesh.polygons.foreach_set("use_smooth", [True]*len(mesh.polygons))
    o = bpy.data.objects.new("Sweep", mesh)
    bpy.context.collection.objects.link(o)
    mesh.materials.append(flat("Backdrop", tone, .55))


def area(at, to, size, watts, colour=(1, 1, 1), hidden=False):
    lamp = bpy.data.lights.new("Softbox", "AREA")
    lamp.shape = "RECTANGLE"
    lamp.size, lamp.size_y = size
    lamp.energy = watts
    lamp.color = colour
    o = bpy.data.objects.new("Softbox", lamp)
    bpy.context.collection.objects.link(o)
    o.location = at
    o.rotation_euler = (Vector(to)-Vector(at)).to_track_quat("-Z", "Y").to_euler()
    o.visible_camera = False
    if hidden:
        o.visible_glossy = False
    return o


def shoot(name, at, to, lens, stop=None, focus=None):
    cam = bpy.data.cameras.new("Camera")
    cam.lens = lens
    cam.clip_start = .01
    if stop:
        cam.dof.use_dof = True
        cam.dof.aperture_fstop = stop
        cam.dof.focus_distance = (Vector(focus or to)-Vector(at)).length
    o = bpy.data.objects.new("Camera", cam)
    bpy.context.collection.objects.link(o)
    o.location = at
    o.rotation_euler = (Vector(to)-Vector(at)).to_track_quat("-Z", "Y").to_euler()
    s = bpy.context.scene
    s.camera = o
    s.render.image_settings.file_format = "PNG"
    s.render.filepath = str(OUT/(name+".png"))
    bpy.ops.render.render(write_still=True)
    print("RENDERED", name, flush=True)


WARM, COOL, AMBER = (1, .95, .88), (.72, .86, 1), (1, .84, .66)


# ------------------------------------------------------------------ actors and cargo
def face():
    """The idle face of scripts/chubz/face.gdshader as a picture (x along the arc, y above the neck)."""
    import numpy as np
    if "Chubz face" in bpy.data.images:
        return bpy.data.images["Chubz face"]
    n = 1536
    x, y = np.meshgrid(np.linspace(-.64, .64, n), np.linspace(-.1, .54, n))
    w = 1.28/n*1.2
    cover = lambda d, soft=w: 1-np.clip((d+soft)/(2*soft), 0, 1)
    mix = lambda c, k, m: c*(1-m[..., None])+np.array(k)*m[..., None]
    t = np.clip((y+.06)/.36, 0, 1)
    t = t*t*(3-2*t)
    c = np.array((.93, .235, .004))*(1-t[..., None])+np.array((1., .475, .018))*t[..., None]
    side = np.sign(x)
    cheek = np.hypot(x-side*.262, (y-.158)*1.08)
    c = mix(c, (1, .055, .36), .85*np.clip(.88*cover(cheek-.040, .004)+.25*np.clip((.076-cheek)/.036, 0, 1), 0, 1))
    qx, qy = x-side*.200, y-.232
    k = np.hypot(qx/.043, qy/.050)
    eye = k*(k-1)/np.maximum(np.hypot(qx/.043**2, qy/.050**2), 1e-3)
    c = mix(c, (.006, .007, .012), cover(eye))
    for dx, dy, r in ((-.014, .019, .0125), (.015, -.017, .0058)):
        c = mix(c, (.95, .98, 1.), cover(np.hypot(qx-dx, qy-dy)-r))
    m = y-.186
    cx = np.clip(x, -.034, .034)
    line = .35*.030*((cx/.034)**2-.35)
    c = mix(c, (.006, .007, .012), cover(np.hypot(x-cx, m-line)-.0088))
    c = np.where(c < .0031308, c*12.92, 1.055*np.maximum(c, 1e-6)**(1/2.4)-.055)
    img = bpy.data.images.new("Chubz face", n, n)
    img.pixels.foreach_set(np.concatenate([c, np.ones((n, n, 1))], 2).astype(np.float32).ravel())
    img.update()
    img.pack()
    return img


def glass(name, tint, rough=.02):
    """Thin glazing: a reflection over a clear view, no refraction."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    out = t.nodes.new("ShaderNodeOutputMaterial")
    blend = t.nodes.new("ShaderNodeMixShader")
    clear = t.nodes.new("ShaderNodeBsdfTransparent")
    clear.inputs[0].default_value = (*tint, 1)
    shine = t.nodes.new("ShaderNodeBsdfGlossy")
    shine.inputs["Roughness"].default_value = rough
    edge = t.nodes.new("ShaderNodeFresnel")
    edge.inputs[0].default_value = 1.45
    t.links.new(edge.outputs[0], blend.inputs[0])
    t.links.new(clear.outputs[0], blend.inputs[1])
    t.links.new(shine.outputs[0], blend.inputs[2])
    t.links.new(blend.outputs[0], out.inputs[0])
    return m


AXES = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))        # Godot -> Blender


def chubz(pose, at, turn=0., scale=.5):
    """A Chubz in one of the poses of tools/poses.json; turn 0 looks along -Y."""
    rows = json.loads((ROOT/"tools/poses.json").read_text())[pose]
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(ROOT/"assets/models/chubz.glb"))
    new = [o for o in bpy.data.objects if o not in before]
    frame = Matrix.Translation(at) @ Matrix.Rotation(math.radians(turn), 4, "Z") @ Matrix.Scale(scale, 4)
    dome = bpy.data.materials.get("Dome") or glass("Dome", (.97, .99, 1.))
    skin = bpy.data.materials.get("Jelly")
    if not skin:
        skin = flat("Jelly", (1, .5, .02), .34)
        n = skin.node_tree.nodes.new("ShaderNodeTexImage")
        n.image = face()
        n.extension = "EXTEND"            # no second face on the back of the head
        b = skin.node_tree.nodes["Principled BSDF"]
        skin.node_tree.links.new(n.outputs[0], b.inputs["Base Color"])
        b.inputs["Subsurface Weight"].default_value = .12
        b.inputs["Subsurface Scale"].default_value = .05
    for o in new:
        name = o.name.split(".")[0]
        if name not in rows:
            bpy.data.objects.remove(o)
            continue
        v = rows[name]
        g = Matrix(((v[0], v[3], v[6], v[9]), (v[1], v[4], v[7], v[10]), (v[2], v[5], v[8], v[11]), (0, 0, 0, 1)))
        o.parent = None
        o.matrix_world = frame @ AXES @ g @ AXES.inverted()
        for s in o.material_slots:
            n = s.material.name.split(".")[0]
            if n == "chubz baked":
                s.material = baked("chubz", "chubz")
            elif n == "Glass":
                s.material = dome
            elif n == "Skin":
                s.material = skin
        if name == "Head":
            me = o.data
            if not me.uv_layers:
                me.uv_layers.new(name="UVMap")
            uv = me.uv_layers[0].data
            co = lambda i: me.vertices[me.loops[i].vertex_index].co
            for p in me.polygons:
                a = [math.atan2(co(i).x, -co(i).y) for i in p.loop_indices]
                if max(a)-min(a) > math.pi:
                    a = [q+math.tau if q < 0 else q for q in a]
                for i, q in zip(p.loop_indices, a):
                    uv[i].uv = ((q*.415+.64)/1.28, (co(i).z+.1)/.64)


def goods(name, at, turn=0., scale=1.):
    """Goods of the contracts: colour lives in the corners."""
    parts = load("goods/"+name, at, turn, scale)
    for o in parts.values():
        for s in getattr(o, "material_slots", []):
            n = s.material.name.split(".")[0]
            if n in ("Glass", "Ice"):
                s.material = glass(n, (.90, .97, 1.) if n == "Glass" else (.70, .88, .96), .03 if n == "Glass" else .15)
            elif n == "GlowRed":
                s.material = flat(n, (1, .05, .02), .3, 0, 3)
            elif n == "Lava":
                s.material = flat(n, (1, .10, .01), .6, 0, 6)
            else:
                m = flat(n, (1, 1, 1), .55)
                a = m.node_tree.nodes.new("ShaderNodeVertexColor")
                a.layer_name = o.data.color_attributes[0].name if o.data.color_attributes else ""
                m.node_tree.links.new(a.outputs[0], m.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
                s.material = m


def keys(k=1., at=(0, 0, 0), size=1.):
    """The usual softboxes around a subject about `size` x 2 m wide."""
    at = Vector(at)
    q = lambda x, y, z: tuple(at+Vector((x, y, z))*size)
    k *= size*size
    area(q(3.4, -4.6, 4.4), at, (2.6*size, 2.6*size), 620*k, WARM)
    area(q(-4.4, -2.8, 2.0), at, (1.6*size, 3.4*size), 210*k, COOL)
    area(q(1.8, 4.0, 3.2), at, (3.4*size, 1.4*size), 420*k, (.8, .92, 1))
    area(q(3.8, .9, .2), at, (.7*size, 2.2*size), 60*k, AMBER)


def bulb(at, watts, colour=(1, .82, .60)):
    lamp = bpy.data.lights.new("Cabin", "POINT")
    lamp.energy, lamp.color, lamp.shadow_soft_size = watts, colour, .05
    o = bpy.data.objects.new("Cabin", lamp)
    bpy.context.collection.objects.link(o)
    o.location = at


# ------------------------------------------------------------------ shots
def duo():
    studio(-.80)
    load("duo")
    chubz("stand", (1.52, -.62, -.80), 14)
    keys(at=(.3, 0, 0), size=1.1)
    shoot("duo", (2.3, -6.6, 1.05), (.42, 0, -.02), 62)


def back():
    studio(-.80)
    load("duo", turn=200)
    keys()
    shoot("duo_back", (1.6, -6.2, 1.1), (0, 0, 0), 62)


def under():
    studio(-2.4)
    load("duo")
    area((3.4, -4.6, -1.4), (0, 0, -.6), (2.6, 2.6), 420, WARM)
    area((-4.4, -2.8, 2.0), (0, 0, 0), (1.6, 3.4), 210, COOL)
    shoot("duo_under", (1.6, -3.6, -2.3), (0, 0, -.4), 55)


def crew(wave=False):
    """Pilot and friend on their seats (DUO_SEAT in cockpit_view.gd)."""
    chubz("fly", (.31, .232, -.273), 0, .36)
    chubz("wave" if wave else "fly", (-.31, .232, -.273), 0, .36)


def sector(parts, a0, a1, low=-9., high=9.):
    """Cut the wedge between two angles (0 = -Y) out of a hull."""
    for o in parts.values():
        if o.type != "MESH":
            continue
        inv = o.matrix_world.inverted()
        b = bmesh.new()
        b.from_mesh(o.data)
        planes = [((0, 0, 0), (math.cos(math.radians(a)), math.sin(math.radians(a)), 0)) for a in (a0, a1)]
        planes += [((0, 0, z), (0, 0, 1)) for z in (low, high) if abs(z) < 9]
        for co, no in planes:
            bmesh.ops.bisect_plane(b, geom=b.verts[:]+b.edges[:]+b.faces[:], plane_co=inv @ Vector(co), plane_no=(inv.to_3x3() @ Vector(no)).normalized(), dist=1e-6)
        dead = []
        for f in b.faces:
            c = o.matrix_world @ f.calc_center_median()
            if a0 < math.degrees(math.atan2(c.x, -c.y)) < a1 and low < c.z < high:
                dead.append(f)
        bmesh.ops.delete(b, geom=dead, context="FACES")
        b.to_mesh(o.data)
        b.free()


def section(outer, inner, a0, a1, material):
    """The cut through the wall, as in a museum: one flat colour. Two sides, a sill and a lintel."""
    at = lambda a, z, r: (r*math.sin(math.radians(a)), -r*math.cos(math.radians(a)), z)
    v, f = [], []
    for a in (a0, a1):
        k = len(v)
        v += [at(a, z, r) for z, r in outer]+[at(a, z, r) for z, r in inner]
        n = len(outer)
        f += [(k+i, k+i+1, k+n+i+1, k+n+i) for i in range(n-1)]
    for row in (0, -1):
        k, n = len(v), 24
        for i in range(n+1):
            a = a0+(a1-a0)*i/n
            v += [at(a, *outer[row]), at(a, *inner[row])]
        f += [(k+2*i, k+2*i+2, k+2*i+3, k+2*i+1) for i in range(n)]
    me = bpy.data.meshes.new("Section")
    me.from_pydata(v, [], f)
    me.materials.append(material)
    bpy.context.collection.objects.link(bpy.data.objects.new("Section", me))


def screens():
    """The live displays, frozen: a picture written by dump_poses.gd."""
    path = ROOT/"tools/duo_screen.png"
    m = flat("Live screen", (.02, .1, .1), .3)
    if path.exists():
        n = m.node_tree.nodes.new("ShaderNodeTexImage")
        n.image = bpy.data.images.load(str(path), check_existing=True)
        b = m.node_tree.nodes["Principled BSDF"]
        m.node_tree.links.new(n.outputs[0], b.inputs["Emission Color"])
        b.inputs["Emission Strength"].default_value = 1.6
    for x in (.31, -.31):
        me = bpy.data.meshes.new("Screen")
        w, h = .100, .0578
        # The seats look along -Y: their right hand is -X.
        me.from_pydata([(w, 0, -h), (-w, 0, -h), (-w, 0, h), (w, 0, h)], [], [(0, 1, 2, 3)])
        uv = me.uv_layers.new()
        for i, c in enumerate(((0, 0), (1, 0), (1, 1), (0, 1))):
            uv.data[i].uv = c
        me.materials.append(m)
        o = bpy.data.objects.new("Screen", me)
        bpy.context.collection.objects.link(o)
        o.matrix_world = Matrix.Translation((x, -.3816, -.0490)) @ Matrix.Rotation(.5, 4, "X")


def duo_cut():
    """A wedge taken out of the pilot's side: two Chubz at one dashboard."""
    studio(-.80)
    skin, room = load("duo"), load("duo_interior")
    a0, a1 = 36, 132
    sector(skin, a0, a1, -.44, .60)
    sector(room, a0, a1, -.585)
    outer = [(-.44, 1.0), (-.30, .985), (-.10, .945), (.10, .892), (.30, .826), (.50, .750), (.60, .710)]
    section(outer, [(z, r-.085) for z, r in outer], a0, a1, flat("Section orange", (.86, .16, .03), .5))
    crew()
    screens()
    bulb((0, .05, .50), 9)
    keys(.9)
    area((4.2, -.6, 1.2), (0, 0, 0), (1.6, 1.6), 130, WARM)
    shoot("duo_cutaway", (5.4, -2.5, 1.35), (.05, .02, -.04), 66)


def inside(night=(.02, .03, .05)):
    studio(-3.0, 60, night)
    room = load("duo_interior")
    for o in room.values():
        for s in getattr(o, "material_slots", []):
            if s.material and "glazing" in s.material.name.lower():
                s.material = glass("Pane", (.93, .98, 1.), .02)
    screens()
    for x in (-.40, .40):
        bulb((x, .16, .54), 5)


def cabin():
    """The two of them, seen from the windscreen."""
    inside()
    crew()
    area((.9, -2.2, 1.0), (0, .2, .1), (1.4, 1.0), 120, WARM)
    bulb((0, -.62, .50), 2.2, COOL)
    shoot("duo_cabin", (.0, -.685, .30), (0, .30, .03), 17)


def dash():
    """One dashboard, two seats, one pilot."""
    inside()
    area((1.5, -4, 3), (0, 0, 0), (2, 2), 380, WARM)
    shoot("duo_dashboard", (.13, .42, .30), (-.02, -.6, .03), 19)


def booster():
    """Two of them on a rocket for two."""
    studio(0, 16)
    z = 0
    for part, h, lift in (("heavy", 1.5, .75), ("wide", 2.4, 1.2), ("wide", 2.4, 1.2), ("duo", 1.6, .8), ("chute", .42, .21)):
        load(part, (0, 0, z+lift), 22 if part == "duo" else -40)
        z += h
    for s in (-1, 1):
        load("ejector", (s*1.19, 0, 3.75), 0 if s > 0 else 180)
        load("big_booster", (s*2.38, 0, 3.2), 38 if s > 0 else -30)
    chubz("look_up", (4.15, -1.25, 0), 20)
    keys(.95, (.6, 0, 3.4), 2.5)
    area((9, -7, 1.2), (2.4, 0, 1.5), (3, 2), 420, WARM)
    shoot("booster", (6.9, -9.6, .95), (.80, 0, 3.78), 26.5)


def hold():
    studio(-1.4, 10)
    h = load("hold", turn=12)
    swing(h)
    cargo = [("crate_large", 0), ("eggs", 4), ("crate_small", -5), ("hens", 0), ("dynamite", 6), None]
    for i, item in enumerate(cargo):
        if item:
            p = h["Slot%d" % i].matrix_world.translation
            (load if item[0].startswith("crate") else goods)(item[0], tuple(p), 12+item[1])
    keys(1., (0, 0, 0), 1.7)
    chubz("stand", (2.75, -2.4, -1.4), 10)
    shoot("hold", (2.4, -11.2, 1.0), (.38, -.6, -.20), 56)


def shut():
    studio(-1.4)
    load("hold", turn=24)
    load("hold", (3.9, 1.2, 0), turn=205)
    keys(1., (1.8, 0, 0), 1.9)
    shoot("hold_shut", (2.6, -9.6, 1.6), (1.9, 0, -.1), 45)


def family():
    studio(0, 12)
    load("big_booster", (-.65, 1.5, 3.2), 6)
    h = load("hold", (3.05, .3, 1.4), 6)
    swing(h, .85)
    for i, item in enumerate(("crate_large", "crate_small", "eggs", None, "soup", "crate_large")):
        if item:
            p = h["Slot%d" % i].matrix_world.translation
            (load if item.startswith("crate") else goods)(item, tuple(p), 6)
    load("duo", (-2.95, -.7, .8), -10)
    chubz("point", (-1.25, -2.2, 0), 4)
    keys(1.25, (0, 0, 2.2), 2.6)
    area((-6, -9, 2.5), (-1, 0, 2), (4, 3), 520, (.9, .95, 1))
    shoot("family", (.5, -17.5, 2.7), (.42, 0, 2.93), 49)


SHOTS = {"duo": duo, "duo_cut": duo_cut, "cabin": cabin, "dash": dash, "back": back, "under": under, "booster": booster, "hold": hold, "shut": shut, "family": family}
if __name__ == "__main__":
    for key in [a for a in ARGS[1:] if not a.startswith("--")] or ["duo", "duo_cut", "cabin", "booster", "hold", "family"]:
        SHOTS[key]()
