"""Studio pictures of the K-9 and the R-4 with their game textures (Cycles, CPU).
python3 tools/render_gear.py <folder> [big_leg] [rcs] [--samples=96] [--scale=100]"""
import math
import runpy
import sys
from pathlib import Path

ARGS = sys.argv[1:]
sys.argv = ["build_gear.py", "nothing"]
kit = runpy.run_path(str(Path(__file__).with_name("build_gear.py")))
import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[1]
OUT = Path(ARGS[0])
OPT = dict(a[2:].split("=") for a in ARGS if a.startswith("--"))
WANT = [a for a in ARGS[1:] if not a.startswith("--")] or ["big_leg", "rcs"]


def baked(part):
    """The three game textures on one material."""
    m = bpy.data.materials.new(part+" studio")
    m.use_nodes = True
    t = m.node_tree
    shade = t.nodes["Principled BSDF"]
    def image(kind, data):
        n = t.nodes.new("ShaderNodeTexImage")
        n.image = bpy.data.images.load(str(ROOT/("assets/textures/parts/%s_%s.webp" % (part, kind))))
        if data:
            n.image.colorspace_settings.name = "Non-Color"
        return n
    t.links.new(image("color", False).outputs[0], shade.inputs["Base Color"])
    split = t.nodes.new("ShaderNodeSeparateColor")
    t.links.new(image("orm", True).outputs[0], split.inputs[0])
    t.links.new(split.outputs[1], shade.inputs["Roughness"])
    t.links.new(split.outputs[2], shade.inputs["Metallic"])
    bump = t.nodes.new("ShaderNodeNormalMap")
    t.links.new(image("normal", True).outputs[0], bump.inputs["Color"])
    t.links.new(bump.outputs[0], shade.inputs["Normal"])
    return m


def load(part, paint):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(ROOT/("assets/models/%s.glb" % part)))
    new = [o for o in bpy.data.objects if o not in before]
    for o in new:
        for s in getattr(o, "material_slots", []):
            if s.material and "baked" in s.material.name:
                s.material = paint
    return {o.name.split(".")[0]: o for o in new if o.type == "MESH"}


def unfold(links, base):
    """titan_leg.gd at t = 1."""
    hip, axis = kit["HIP"], Vector((math.sin(kit["SWEEP"]), 0, -math.cos(kit["SWEEP"])))
    turn = Matrix.Rotation(-kit["SWEEP"], 4, "Y")
    out = kit["STROKE"]
    knee = hip+axis*(kit["KNEE"]+out*2/3)
    ankle = hip+axis*(kit["FOOT"]+out)
    pose = {"Mount": Matrix(), "Pad": Matrix.Translation(ankle)}
    for name, at in (("Barrel", hip), ("First", hip+axis*(kit["FIRST"]+out/3)), ("Second", knee), ("Ram", ankle)):
        pose[name] = Matrix.Translation(at) @ turn
    bracket, lug = kit["BRACKET"], kit["LUG"]
    length = (knee+Vector((0, lug, 0))-bracket).length*.5*1.004
    for name, s in (("L", 1), ("R", -1)):
        a = Vector((bracket.x, s*bracket.y, bracket.z))
        b = knee+Vector((0, s*lug, 0))
        d = b-a
        pole = Vector((0, 0, 1))
        pole = (pole-d*pole.dot(d)/d.length_squared).normalized()
        elbow = (a+b)/2+pole*math.sqrt(length**2-d.length_squared/4)
        pose["Strut"+name+"A"] = kit["along"](a, elbow-a, d.cross(pole))
        pose["Strut"+name+"B"] = kit["along"](b, elbow-b, d.cross(pole))
    for name, m in pose.items():
        links[name].matrix_world = base @ m


def flat(name, colour, rough, metal=0.):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    s = m.node_tree.nodes["Principled BSDF"]
    s.inputs["Base Color"].default_value = (*colour, 1)
    s.inputs["Roughness"].default_value = rough
    s.inputs["Metallic"].default_value = metal
    return m


def area(at, to, size, watts, colour):
    lamp = bpy.data.lights.new("Softbox", "AREA")
    lamp.shape = "RECTANGLE"
    lamp.size, lamp.size_y = size
    lamp.energy = watts
    lamp.color = colour
    o = bpy.data.objects.new("Softbox", lamp)
    bpy.context.collection.objects.link(o)
    o.location = at
    o.rotation_euler = (Vector(to)-Vector(at)).to_track_quat("-Z", "Y").to_euler()


def hull(r, low, high, at=(0, 0), bevel=.03):
    bpy.ops.mesh.primitive_cylinder_add(vertices=256, radius=r, depth=high-low, location=(*at, (low+high)/2))
    o = bpy.context.object
    bpy.ops.object.shade_auto_smooth()
    b = o.modifiers.new("Edge", "BEVEL")
    b.width = bevel
    b.segments = 3
    return o


def studio(floor):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.device = "CPU"
    s.cycles.samples = int(OPT.get("samples", 96))
    s.cycles.use_denoising = True
    s.render.resolution_x, s.render.resolution_y = 1600, 1000
    s.render.resolution_percentage = int(OPT.get("scale", 100))
    s.view_settings.view_transform = "AgX"
    s.view_settings.look = "AgX - Medium High Contrast"
    s.world = bpy.data.worlds.new("Studio")
    s.world.use_nodes = True
    s.world.node_tree.nodes["Background"].inputs[0].default_value = (.045, .05, .055, 1)
    # A seamless sweep: floor, curve, wall.
    rows = [(-30, 0), (9, 0)]+[(9+5*math.sin(a), 5-5*math.cos(a)) for a in [math.pi/2*k/24 for k in range(1, 25)]]+[(14, 40)]
    mesh = bpy.data.meshes.new("Sweep")
    mesh.from_pydata([(x, y, floor+z) for y, z in rows for x in (-60, 60)], [], [(2*i, 2*i+1, 2*i+3, 2*i+2) for i in range(len(rows)-1)])
    mesh.polygons.foreach_set("use_smooth", [True]*len(mesh.polygons))
    sweep = bpy.data.objects.new("Sweep", mesh)
    bpy.context.collection.objects.link(sweep)
    mesh.materials.append(flat("Backdrop", (.036, .039, .043), .62))


def shoot(name, at, to, lens):
    cam = bpy.data.cameras.new("Camera")
    cam.lens = lens
    o = bpy.data.objects.new("Camera", cam)
    bpy.context.collection.objects.link(o)
    o.location = at
    o.rotation_euler = (Vector(to)-Vector(at)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.camera = o
    bpy.context.scene.render.filepath = str(OUT/(name+".png"))
    bpy.ops.render.render(write_still=True)
    print("RENDERED", name, flush=True)


if "big_leg" in WANT:
    studio(0)
    paint = baked("big_leg")
    # Test column with the radius of a T-96: one leg open, one stowed round the side.
    column = hull(1.55, 1.5, 5.9)
    column.data.materials.append(flat("Column", (.055, .062, .068), .42, .5))
    for z in (1.62, 5.78):
        ring = hull(1.575, z-.05, z+.05, bevel=.012)
        ring.data.materials.append(flat("Band", (.30, .32, .33), .3, .9))
    for k, angle in enumerate((-28, -100)):
        base = Matrix.Rotation(math.radians(angle), 4, "Z") @ Matrix.Translation((1.85, 0, 3.75))
        links = load("big_leg", paint)
        if k == 0:
            unfold(links, base)
        else:
            for o in links.values():
                o.matrix_world = base @ o.matrix_world
    area((6.5, -7, 9), (1.5, -1, 2.5), (4, 4), 2100, (1, .95, .88))
    area((-7, -5, 5), (0, 0, 3), (3, 6), 700, (.72, .86, 1))
    area((3.5, 6, 7), (1.5, 0, 3), (5, 2), 900, (.8, .92, 1))
    area((7.5, 1.5, 2.5), (2.5, -1, 1.8), (1, 4), 220, (1, .84, .66))
    shoot("k9_beauty", (7.0, -12.4, 2.7), (1.15, -.6, 2.27), 45)

if "rcs" in WANT:
    studio(-.62)
    plate = hull(1.55, -.62, .9, (-1.72, 0), .02)
    plate.data.materials.append(flat("Column", (.055, .062, .068), .42, .5))
    load("rcs", baked("rcs"))
    area((1.5, -1.5, 1.7), (0, 0, 0), (.9, .9), 58, (1, .95, .88))
    area((.4, 2.0, .9), (0, 0, 0), (.6, 1.4), 40, (.75, .88, 1))
    area((1.6, .5, -.4), (0, 0, 0), (.8, .4), 7, (1, .84, .66))
    area((-.6, -2.2, .5), (-.1, 0, 0), (.5, 1.4), 16, (.72, .86, 1))
    shoot("r4_beauty", (1.48, -.98, .52), (-.03, .0, .0), 58)
