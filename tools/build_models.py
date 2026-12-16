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
glass = material("Helmet glazing", (.36, .74, .83), .06, .12, .075)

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
    bpy.ops.mesh.primitive_uv_sphere_add(segments=40, ring_count=24, location=center)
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

def ring(name, z, radius, thickness, mat, x=0, y=0):
    bpy.ops.mesh.primitive_torus_add(major_segments=40, minor_segments=10,
        major_radius=radius, minor_radius=thickness, location=(x,y,z))
    return finish(name, mat)

def flange(z):
    ring("Gasket", z, .652, .022, graphite)
    for i in range(12):
        a = i * math.tau / 12
        ball("Latch", (.659*math.cos(a), .659*math.sin(a), z), (.026,.026,.032), metal)

def capsule():
    flange(-.49)
    ring("Hatch seal", .46, .4, .024, copper)
    tube("Hatch lid", .60, .28, .28, .04, graphite)
    ball("Window surround", (0,-.478,.16), (.338,.114,.19), graphite)
    for side in (-1,1):
        ball("Service hatch", (side*.53,-.193,-.16), (.076,.19,.24), metal)
        for z in (-.22,-.15,-.08):
            ball("Vent", (side*.587,-.205,z), (.022,.106,.014), graphite)

    tube("Heat shield", -.56, .64, .69, .13, graphite)
    tube("Pressure shell", -.015, .69, .39, .96, enamel)
    tube("Hatch collar", .53, .41, .32, .18, metal)
    ball("Observation glazing", (0, -.505, .16), (.29, .10, .145), window)
    tube("Service line", -.1, .035, .035, .58, copper, .52, -.24)

def tank():
    for side in (-1,1):
        flange(side*.79)
        ring("Weld", side*.698, .64, .009, metal)
        for z in (-.63,0,.63):
            tube("Union",z,.042,.042,.074,metal,side*.2,-.624)
    ball("Inspection plate",(0,-.636,-.27),(.126,.024,.18),metal)
    ball("Latch",(0,-.661,-.27),(.071,.014,.026),graphite)

    tube("Pressure vessel", 0, .64, .64, 1.65, enamel)
    for z in (-.85, .85):
        tube("Interface flange", z, .68, .68, .10, metal)
    tube("Tank marking", .48, .648, .648, .16, teal)
    for x in (-.2, .2):
        tube("Feed line", 0, .027, .027, 1.54, copper, x, -.624)

def engine():
    flange(.38)
    for i in range(5):
        ring("Cooling jacket", -.37+i*.09, .54-i*.051, .017, copper if i==4 else graphite)
    for side in (-1,1):
        ring("Return bend", .15, .12, .036, copper, side*.32,-.346).rotation_euler.x = math.pi/2
        tube("Pump",.205,.09,.09,.23,metal,side*.23,-.431)

    tube("Interface flange", .43, .64, .64, .14, metal)
    tube("Powerhead", .23, .36, .51, .26, graphite)
    tube("Nozzle wall", -.15, .57, .26, .55, metal)
    ring("Nozzle lip", -.45, .55, .04, graphite)
    tube("Exhaust throat", -.434, .526, .526, .018, graphite)
    for index in range(6):
        angle = math.tau * index / 6
        tube("Manifold", .18, .043, .043, .35, copper,
             .43 * math.cos(angle), .43 * math.sin(angle))

def pip():
    blush = material("Peach", (1,.19,.09), 0,.49)
    for side in (-1,1):
        ball("Cheek",(side*.191,-.302,1.121),(.044,.018,.029),blush)
        ball("Catchlight",(side*.105-.009,-.353,1.188),(.012,.008,.013),enamel)
        ball("Sole",(side*.23,-.09,.06),(.17,.225,.06),graphite)
        ball("Shoulder",(side*.433,0,.757),(.151,.182,.137),orange)
        ball("Cuff",(side*.514,-.012,.536),(.151,.16,.057),graphite)
    ring("Neck bearing",.993,.448,.025,metal)
    ring("Neck gasket",.884,.44,.026,graphite)
    ring("Badge frame",.655,.145,.024,metal,0,-.335).rotation_euler.x = math.pi/2
    ball("Badge",(0,-.33,.655),(.145,.027,.145),graphite)

    ball("Pressure suit", (0, 0, .62), (.49, .35, .412), teal)
    for x in (-.23, .23):
        ball("Boot", (x, -.09, .16), (.175, .24, .15), orange)
    for x in (-.46, .46):
        ball("Sleeve", (x, 0, .64), (.16, .19, .23), teal)
        ball("Glove", (x * 1.13, -.015, .49), (.145, .15, .13), orange)
    tube("Helmet seal", .94, .46, .48, .12, orange)
    ball("Face", (0, 0, 1.14), (.392, .345, .36), yellow)
    for x in (-.105, .105):
        ball("Eye", (x, -.328, 1.17), (.042, .026, .053), graphite)
    ball("Mouth", (0, -.342, 1.071), (.042, .021, .038), graphite)
    ball("Helmet", (0, 0, 1.18), (.467, .413, .423), glass)
    ball("Radio", (.461, .012, 1.1), (.088, .141, .146), metal)
    for z in (.61, .67, .73):
        ball("Patch stripe", (0, -.362, z), (.10, .027, .017), orange)

for model, builder in (("capsule", capsule), ("tank", tank), ("engine", engine), ("pip", pip)):
    export(model, builder)

# Lay out the source collections for review after exporting local part origins.
for offset, name in zip((-3, -1, 1, 3), ("capsule", "tank", "engine", "pip")):
    for obj in bpy.data.collections[name].objects:
        obj.location.x += offset
bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / "workshop.blend"))
