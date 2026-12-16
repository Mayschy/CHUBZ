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
glass = material("Helmet glazing", (.28, .58, .77), .12, .085, .064)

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
    for angle in (.19,.23,1.35,2.4,3.8,5.65):
        mark = ball("Seating scuff",(.673*math.sin(angle),-.673*math.cos(angle),z),
                    (.029,.0025,.004),edge)
        mark.rotation_euler.z = angle
    for i in range(12):
        a = i * math.tau / 12
        ball("Latch", (.659*math.cos(a), .659*math.sin(a), z), (.026,.026,.032), metal)

rubber = material("Boot tread", (.014,.019,.027), .04,.72)
edge = material("Polished contact wear", (.55,.51,.43), .82,.23)
steel = material("Heat patina", (.13,.117,.112), .69,.46)
paint = material("Service enamel", (.51,.61,.62), .26,.41)

def panel(name, pos, size, mat, radius=.02):
    bpy.ops.mesh.primitive_cube_add(size=1,location=pos)
    obj = finish(name,mat)
    obj.dimensions = size
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    bevel = obj.modifiers.new("Rolled edge","BEVEL")
    bevel.width = radius
    bevel.segments = 4
    obj.modifiers.new("Face normals","WEIGHTED_NORMAL")
    return obj

def shell(name, profile, mat, depth=1):
    verts, faces = [], []
    for row,(z,r) in enumerate(profile):
        for i in range(64):
            a = math.tau*i/64
            verts.append((r*math.cos(a),r*math.sin(a)*depth,z))
            if row:
                k = (row-1)*64+i
                j = (row-1)*64+(i+1)%64
                faces.append((k,j,j+64,k+64))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts,[],faces)
    obj = bpy.data.objects.new(name,mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(mat)
    for face in mesh.polygons:
        face.use_smooth = True
    return obj

def capsule():
    for name,y,w,h,mat in [("Porthole",- .481,.67,.36,metal),
                           ("Seal",-.502,.625,.32,rubber),
                           ("Canopy",-.52,.563,.263,window)]:
        panel(name,(0,y,.147),(w,.104,h),mat,.05).rotation_euler.x = -.3
    panel("Hatch frame",(0,-.612,-.245),(.42,.062,.28),paint).rotation_euler.x = -.3
    for z in (-.31,-.26,-.21):
        panel("Equalizer",(0,-.648+(z+.245)*.3,z),(.23,.026,.022),graphite)
    for side in (-1,1):
        for z in (-.32,-.17):
            ball("Fastener",(.163*side,-.647+(z+.245)*.3,z),(.014,)*3,edge)
    ring("Ablator rim",-.45,.677,.012,steel)
    ring("Lid wear",.583,.35,.01,edge)

    flange(-.49)
    ring("Hatch seal", .46, .4, .024, copper)
    tube("Hatch lid", .60, .28, .28, .04, graphite)
    for side in (-1,1):
        ball("Service hatch", (side*.53,-.193,-.16), (.076,.19,.24), metal)
        for z in (-.22,-.15,-.08):
            ball("Vent", (side*.587,-.205,z), (.022,.106,.014), graphite)

    tube("Heat shield", -.56, .64, .69, .13, graphite)
    tube("Pressure shell", -.015, .69, .39, .96, enamel)
    tube("Hatch collar", .53, .41, .32, .18, metal)
    tube("Service line", -.1, .035, .035, .58, copper, .52, -.24)

def tank():
    panel("Access cover",(0,-.634,-.216),(.291,.054,.4),paint)
    panel("Fuel gauge",(0,-.665,-.216),(.109,.026,.29),graphite)
    for i in range(5):
        panel("Gauge mark",(0,-.68,-.304+i*.043),(.073,.008,.021),orange if i==0 else enamel)
    for side in (-1,1):
        ring("Worn edge",side*.862,.671,.011,edge)
        for i in range(40):
            a = i*math.tau/40
            panel("Crimp",(.675*math.sin(a),-.675*math.cos(a),side*.844),
                  (.052,.026,.074),metal,.008).rotation_euler.z = a
        for z in (-.36,-.07):
            ball("Lock",(.11*side,-.666,z),(.016,)*3,metal)

    for side in (-1,1):
        flange(side*.79)
        ring("Weld", side*.698, .64, .009, metal)
        for z in (-.63,0,.63):
            tube("Union",z,.042,.042,.074,metal,side*.2,-.624)

    tube("Pressure vessel", 0, .64, .64, 1.65, enamel)
    for z in (-.85, .85):
        tube("Interface flange", z, .68, .68, .10, metal)
    tube("Tank marking", .48, .648, .648, .16, teal)
    for x in (-.2, .2):
        tube("Feed line", 0, .027, .027, 1.54, copper, x, -.624)

def engine():
    profile = [(-.47,.554),(-.41,.551),(-.32,.527),(-.21,.48),(-.1,.412),
               (.02,.293),(.073,.247),(.14,.24)]
    shell("Bell",profile,steel)
    shell("Ceramic lining",[(z,r-.035) for z,r in reversed(profile)],rubber)
    for z,r in profile[1:-1]:
        ring("Cooling rib",z,r,.013,edge if z<-.3 else metal)
        ring("Inner liner",z,r-.035,.008,steel)
    tube("Injector plate",.104,.219,.219,.014,graphite)
    for r in (.07,.13,.194):
        ring("Injector",.093,r,.009,copper)
    for side in (-1,1):
        for z in (.105,.28,.32):
            tube("Pump collar",z,.103,.103,.023,edge,side*.23,-.431)

    flange(.38)
    for side in (-1,1):
        ring("Return bend", .15, .12, .036, copper, side*.32,-.346).rotation_euler.x = math.pi/2
        tube("Pump",.205,.09,.09,.23,metal,side*.23,-.431)

    tube("Interface flange", .43, .64, .64, .14, metal)
    tube("Powerhead", .23, .36, .51, .26, graphite)
    ring("Nozzle lip", -.465, .542, .032, metal)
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
    ring("Badge frame",.655,.145,.024,metal,0,-.366).rotation_euler.x = math.pi/2
    ball("Badge",(0,-.354,.655),(.145,.027,.145),graphite)

    shell("Pressure suit",[(.246,.01),(.26,.26),(.299,.374),(.37,.45),(.49,.492),
          (.67,.497),(.78,.483),(.86,.454),(.91,.42),(.91,.01)],teal,.744)
    for z,r in [(.327,.412),(.357,.442),(.836,.466)]:
        ring("Suit welt",z,r,.012,graphite).scale.y=.75
    panel("Status bezel",(0,-.352,.825),(.195,.037,.053),metal)
    for i in range(3):
        panel("Lamp",((i-1)*.05,-.376,.825),(.039,.015,.022),orange if i==0 else enamel)
    for side in (-1,1):
        x = .288*side
        panel("Switch plate",(x,-.297,.596),(.123,.057,.225),graphite).rotation_euler.z=side*.51
        for z in (.543,.643):
            ball("Switch",(x,-.33,z),(.033,.028,.033),orange if side<0 else metal)
        for i in range(3):
            ball("Finger",(side*(.463+i*.05),-.109,.423),(.033,.066,.059),rubber)
            panel("Tread",(side*.23,-.21+i*.105,.028),(.213,.065,.044),rubber)
        ball("Thumb",(side*.448,-.1,.482),(.055,.058,.068),metal)
        ball("Headset",(side*.454,0,1.117),(.081,.128,.131),graphite)
        ball("Ear cap",(side*.506,0,1.117),(.046,.092,.096),orange)
        ball("Brow",(side*.114,-.309,1.269),(.051,.016,.012),graphite)
    tube("Telemetry",1.336,.009,.009,.354,metal,-.48)
    ball("Beacon",(-.48,0,1.519),(.038,)*3,orange)
    ring("Retainer",1.014,.444,.012,edge)
    ring("Chest dial",.655,.121,.012,copper,0,-.371).rotation_euler.x=math.pi/2
    for x in (-.23, .23):
        ball("Boot", (x, -.09, .16), (.175, .24, .15), orange)
    for x in (-.46, .46):
        ball("Sleeve", (x, 0, .64), (.16, .19, .23), teal)
        ball("Glove", (x * 1.13, -.015, .49), (.128, .125, .105), graphite)
    tube("Helmet seal", .94, .46, .48, .12, orange)
    ball("Face", (0, 0, 1.14), (.392, .345, .36), yellow)
    for x in (-.105, .105):
        ball("Eye", (x, -.328, 1.17), (.042, .026, .053), graphite)
    ball("Mouth", (0, -.342, 1.071), (.042, .021, .038), graphite)
    ball("Helmet", (0, 0, 1.18), (.463, .449, .46), glass)
    for side in (-1,1):
        for i in range(3):
            ball("Bolt",(side*(.29+i*.052),-.36+i*.048,.945),(.013,)*3,edge)
    glint = material("Visor reflection", (.78,.95,1), .21,.13,.36)
    ball("Reflection",(-.227,-.258,1.482),(.077,.013,.019),glint).rotation_euler.y = -.51
    for z in (.61, .67, .73):
        ball("Patch stripe", (0, -.389, z), (.10, .027, .017), orange)

for model, builder in (("capsule", capsule), ("tank", tank), ("engine", engine), ("pip", pip)):
    export(model, builder)

# Lay out the source collections for review after exporting local part origins.
for offset, name in zip((-3, -1, 1, 3), ("capsule", "tank", "engine", "pip")):
    for obj in bpy.data.collections[name].objects:
        obj.location.x += offset
bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / "workshop.blend"))
