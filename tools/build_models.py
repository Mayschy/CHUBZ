"""Generate the editable workshop models and Godot exports using Blender."""
from pathlib import Path
import math
import bpy

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "assets/source"
MODELS = ROOT / "assets/models"
for folder in (SOURCE, MODELS):
    folder.mkdir(parents=True, exist_ok=True)

bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)

def material(name, color, metal, rough, alpha=1):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, alpha)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    for key, value in {
        "Base Color": (*color, 1), "Metallic": metal,
        "Roughness": rough, "Alpha": alpha,
    }.items():
        shader.inputs[key].default_value = value
    return mat

enamel = material("Warm ceramic enamel", (.78, .82, .79), .15, .29)
metal = material("Brushed nickel", (.32, .39, .43), .72, .29)
graphite = material("Graphite", (.035, .055, .065), .35, .39)
copper = material("Copper", (.63, .28, .12), .69, .31)
window = material("Deep teal glazing", (.023, .16, .2), .35, .13)
teal = material("Lagoon fabric", (.025, .49, .49), .08, .39)
orange = material("Signal orange", (.93, .26, .048), .12, .33)
yellow = material("Pip yellow", (.99, .66, .037), 0, .38)
glass = material("Helmet glazing", (.51, .84, .93), .06, .12, .19)

def finish(name, mat):
    obj = bpy.context.object
    obj.name = name
    obj.data.materials.append(mat)
    for face in obj.data.polygons:
        face.use_smooth = len(face.vertices) <= 4
    return obj

def tube(name, z, lower, upper, depth, mat, x=0, y=0):
    bpy.ops.mesh.primitive_cone_add(
        vertices=32, radius1=lower, radius2=upper, depth=depth, location=(x,y,z)
    )
    obj = finish(name, mat)
    bevel = obj.modifiers.new("Machined edge", "BEVEL")
    bevel.width = .018
    bevel.segments = 2
    obj.modifiers.new("Weighted normals", "WEIGHTED_NORMAL")
    return obj

def ball(name, center, scale, mat):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=12, location=center)
    obj = finish(name, mat)
    obj.scale = scale
    return obj

def export(name, build):
    before = set(bpy.data.objects)
    build()
    objects = set(bpy.data.objects) - before
    group = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(group)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        for old in list(obj.users_collection):
            old.objects.unlink(obj)
        group.objects.link(obj)
        obj.select_set(True)
    bpy.ops.export_scene.gltf(
        filepath=str(MODELS / f"{name}.glb"), use_selection=True, export_apply=True
    )

def capsule():
    tube("Heat shield", -.56, .64, .69, .13, graphite)
    tube("Pressure shell", -.015, .69, .39, .96, enamel)
    tube("Hatch collar", .53, .41, .32, .18, metal)
    ball("Observation glazing", (0, -.505, .16), (.29, .10, .145), window)
    tube("Service line", -.1, .035, .035, .58, copper, .52, -.24)

def tank():
    tube("Pressure vessel", 0, .64, .64, 1.65, enamel)
    for z in (-.85, .85):
        tube("Interface flange", z, .68, .68, .10, metal)
    tube("Tank marking", .48, .648, .648, .16, teal)
    for x in (-.2, .2):
        tube("Feed line", 0, .027, .027, 1.54, copper, x, -.624)

def engine():
    tube("Interface flange", .43, .64, .64, .14, metal)
    tube("Powerhead", .23, .36, .51, .26, graphite)
    tube("Nozzle wall", -.15, .57, .26, .55, metal)
    tube("Nozzle lip", -.45, .59, .58, .08, graphite)
    for index in range(6):
        angle = math.tau * index / 6
        tube("Manifold", .18, .043, .043, .35, copper,
             .43 * math.cos(angle), .43 * math.sin(angle))

def pip():
    ball("Pressure suit", (0, 0, .62), (.49, .35, .45), teal)
    for x in (-.23, .23):
        ball("Boot", (x, -.09, .16), (.175, .24, .15), orange)
    for x in (-.46, .46):
        ball("Sleeve", (x, 0, .64), (.16, .19, .23), teal)
        ball("Glove", (x * 1.13, -.015, .49), (.145, .15, .13), orange)
    tube("Helmet seal", .94, .46, .48, .12, orange)
    ball("Face", (0, 0, 1.14), (.36, .31, .34), yellow)
    for x in (-.105, .105):
        ball("Eye", (x, -.291, 1.17), (.042, .026, .053), graphite)
    ball("Mouth", (0, -.309, 1.071), (.063, .021, .023), graphite)
    ball("Helmet", (0, 0, 1.18), (.467, .413, .423), glass)
    ball("Radio", (.461, .012, 1.1), (.088, .141, .146), metal)
    for z in (.61, .67, .73):
        ball("Patch stripe", (0, -.346, z), (.10, .027, .017), orange)

for model, builder in (("capsule", capsule), ("tank", tank), ("engine", engine), ("pip", pip)):
    export(model, builder)

# Lay out the source collections for review after exporting local part origins.
for offset, name in zip((-3, -1, 1, 3), ("capsule", "tank", "engine", "pip")):
    for obj in bpy.data.collections[name].objects:
        obj.location.x += offset
bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / "workshop.blend"))
