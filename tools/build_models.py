"""Generate the editable workshop models and Godot exports using Blender."""
from pathlib import Path
import math
import bpy
import numpy as np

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
    shader = mat.node_tree.nodes.get("Principled BSDF")
    for key, value in {
        "Base Color": (*color, 1), "Metallic": metal,
        "Roughness": rough, "Alpha": alpha,
    }.items():
        shader.inputs[key].default_value = value
    return mat

enamel = material("Painted aluminium", (.68, .73, .724), .14, .37)
metal = material("Brushed aluminium", (.46, .52, .55), .85, .32)
graphite = material("Satin gunmetal", (.064, .084, .092), .61, .44)
copper = material("Copper", (.72, .295, .128), .88, .29)
window = material("Deep teal glazing", (.012, .075, .096), .42, .089)
teal = material("Lagoon enamel", (.023, .355, .385), .14, .37)
orange = material("Signal orange", (.93, .26, .048), .12, .33)
yellow = material("Pip yellow", (.98, .565, .025), 0, .49)
glass = material("Helmet glazing", (.37, .68, .82), .16, .061, .082)
fabric = material("Woven flight suit", (.018,.44,.447), .025,.57)
lamp_lens = material("LampLens", (.67,.81,.875),.24,.15)
port = material("NavPort", (.81,.037,.014),.2,.19)
starboard = material("NavStarboard", (.034,.66,.28),.2,.19)
ceramic = material("Sintered ceramic", (.142,.111,.088), .07,.76)
polymer = material("Polymer grip", (.029,.042,.062), .01,.49)


def bake(name, pixels):
    """Pack a linear data texture straight into the editable library."""
    h, w = pixels.shape[:2]
    image = bpy.data.images.new(name, width=w, height=h, alpha=False)
    image.colorspace_settings.name = "Non-Color"
    rgba = np.ones((h,w,4),dtype=np.float32)
    rgba[:,:,:3] = np.clip(pixels,0,1)
    image.pixels.foreach_set(rgba.ravel())
    image.update()
    image.pack()
    return image


def surface_maps(name, kind, size):
    # Deterministic periodic fields. Differentiate the height field on the torus
    # so both the grain and its tangent-space normals tile without border seams.
    rng = np.random.default_rng(705)
    v,u = np.indices((size,size)) * math.tau / size
    grain = rng.normal(0, .35, u.shape)
    stain = np.sin(u*3+np.sin(2*v))*np.sin(5*v+np.cos(7*u))
    if kind == "weave":
        warp = np.cos(u*48)*np.cos(v*24)
        weft = np.sin(v*48)*np.sin(u*24)
        height = np.maximum(warp,weft) + grain*.14
    elif kind == "ceramic":
        height = grain + .2*stain
    else:
        tool = rng.normal(0,.35,(size,1))
        height = grain*.3 + tool*.55 + .1*stain
        for i in range(12):
            x,y = rng.integers(0,size,2)
            run = rng.integers(6,size//7)
            line = np.arange(run)
            height[(y+np.floor(line*rng.uniform(-.35,.35)).astype(int))%size,
                   (x+line)%size] -= .69*np.sin(math.pi*line/run)
    dx,dy = (np.roll(height,1,k)-np.roll(height,-1,k) for k in (1,0))
    strength = {"weave":.23, "ceramic":.19, "machined":.135}[kind]
    normal = np.stack((dx*strength,dy*strength,np.ones_like(u)),axis=-1)
    normal /= np.linalg.norm(normal,axis=2,keepdims=True)
    return bake(name+" normal",normal*.5+.5), height, stain


def coat(mat, maps, tint, variation=.06):
    normal, height, stain = maps
    tree = mat.node_tree
    shader = tree.nodes.get("Principled BSDF")
    rough = shader.inputs["Roughness"].default_value
    color = np.array(shader.inputs["Base Color"].default_value[:3])
    wear = np.clip(height*.64+stain*.36,-1,1)
    albedo = color * (1 + wear[:,:,None]*tint)
    # Blender exports the ORM channels directly as glTF roughness/metalness.
    orm = np.ones_like(albedo)
    orm[:,:,1] = rough + wear*variation*2.2
    orm[:,:,2] = shader.inputs["Metallic"].default_value
    def texture(image, y):
        node = tree.nodes.new("ShaderNodeTexImage")
        node.image = image
        node.location = (-820,y)
        return node.outputs["Color"]
    # sRGB encoding for base colour, data encoding for the other two maps.
    encoded = np.where(albedo < .0031308,albedo*12.92,1.055*albedo**(1/2.4)-.055)
    base = bake(mat.name+" colour",encoded)
    base.colorspace_settings.name = "sRGB"
    tree.links.new(texture(base,550),shader.inputs["Base Color"])
    split = tree.nodes.new("ShaderNodeSeparateColor")
    split.location = (-430,150)
    tree.links.new(texture(bake(mat.name+" ORM",orm),160),split.inputs[0])
    tree.links.new(split.outputs["Green"],shader.inputs["Roughness"])
    tree.links.new(split.outputs["Blue"],shader.inputs["Metallic"])
    bump = tree.nodes.new("ShaderNodeNormalMap")
    bump.location = (-430,-240)
    tree.links.new(texture(normal,-240),bump.inputs["Color"])
    tree.links.new(bump.outputs["Normal"],shader.inputs["Normal"])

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
    segments = 48 if max(scale) > .3 else 24 if max(scale) > .06 else 16
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segments, ring_count=segments//2, location=center)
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
    # Batch static geometry for the runtime while keeping the original modifiers editable.
    if name != "pip":
        bpy.ops.object.duplicate()
        bpy.context.view_layer.objects.active = min(bpy.context.selected_objects, key=lambda obj: obj.name)
        bpy.ops.object.convert(target="MESH")
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        bpy.ops.object.join()
        bpy.context.object.name = name + " mesh"
    pending = SOURCE / f"{name}.pending.glb"
    bpy.ops.export_scene.gltf(filepath=str(pending), use_selection=True, export_apply=True)
    pending.replace(MODELS / f"{name}.glb")
    if name != "pip":
        bpy.ops.object.delete(use_global=False)

def ring(name, z, radius, thickness, mat, x=0, y=0):
    bpy.ops.mesh.primitive_torus_add(major_segments=40 if radius > .25 else 24, minor_segments=8,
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

alloy_maps = surface_maps("Milled", "machined", 256)
grit_maps = surface_maps("Granular", "ceramic", 128)
for alloy in (metal,graphite,copper,steel,edge):
    coat(alloy,alloy_maps,.16,.13)
coat(enamel,alloy_maps,.082,.084)
coat(ceramic,grit_maps,.28,.09)
coat(rubber,grit_maps,.14,.08)
coat(fabric,surface_maps("Twill", "weave", 256),.25,.12)

def panel(name, pos, size, mat, radius=.02):
    bpy.ops.mesh.primitive_cube_add(size=1,location=pos)
    obj = finish(name,mat)
    obj.dimensions = size
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    bevel = obj.modifiers.new("Rolled edge","BEVEL")
    bevel.width = radius
    bevel.segments = 2 if radius < .016 else 4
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
    uv = mesh.uv_layers.new(name="UVMap")
    for face in mesh.polygons:
        row,col = divmod(face.index,64)
        for loop,(du,dv) in zip(face.loop_indices,((0,0),(1,0),(1,1),(0,1))):
            uv.data[loop].uv = ((col+du)/64,(row+dv)/(len(profile)-1))
    obj = bpy.data.objects.new(name,mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(mat)
    for face in mesh.polygons:
        face.use_smooth = True
    return obj

def capsule():
    for side in (-1,1):
        x = side*.252
        panel("Landing light housing",(x,-.598,-.241),(.126,.071,.097),graphite)
        panel("Lamp rim",(x,-.627,-.241),(.109,.026,.076),edge,.012)
        panel("Lamp glass",(x,-.639,-.241),(.091,.018,.056),lamp_lens,.008)
        ball("Position light bezel",(side*.56,-.222,-.12),(.068,.056,.06),graphite)
        ball("Navigation lens",(side*.599,-.222,-.12),(.039,.042,.044),port if side<0 else starboard)
    ring("Upper seam",.347,.435,.009,metal)
    for side in (-1,1):
        panel("Window rail",(side*.326,-.477,.123),(.028,.073,.29),edge).rotation_euler.x=-.3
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
    for i in range(5):
        panel("Capacity scale",(.094,-.662,.123+i*.048),(.073 if i%2 else .104,.01,.014),graphite,.003)
    for sign in (-1,1):
        tube("Pipe collar",.26,.039,.039,.132,graphite,sign*.2,-.624)
        for z in (.19,.33):
            tube("Crimp nut",z,.042,.042,.025,edge,sign*.2,-.624)
    tube("Capacity line",.359,.645,.645,.025,graphite)
    ring("Service seam",-.507,.641,.009,metal)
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
    ring("Fuel header",.285,.491,.032,copper)
    for z in (.177,.202,.227):
        ring("Thermal insulation",z,.425+(z-.177)*.55,.018,steel)
    ring("Nozzle stiffener",-.405,.553,.012,copper)
    profile = [(-.47,.554),(-.41,.551),(-.32,.527),(-.21,.48),(-.1,.412),
               (.02,.293),(.073,.247),(.14,.24)]
    shell("Bell",profile,steel)
    shell("Ceramic lining",[(z,r-.035) for z,r in reversed(profile)],ceramic)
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
    # Service pack, pressure gauge, locking lugs and articulated mitts.
    panel("Life pack",(0,.348,.615),(.52,.245,.532),graphite,.055)
    panel("Service hatch",(0,.477,.615),(.425,.05,.403),teal,.024)
    for i in range(5):
        panel("Vent",(0,.508,.54+i*.038),(.294,.018,.017),metal,.006)
    for side in (-1,1):
        tube("Reserve",.614,.082,.082,.366,orange,side*.319,.295)
        for z in (.47,.74):
            ring("Pack band",z,.083,.012,metal,side*.319,.295)
        for i in range(4):
            panel("Receiver fin",(side*.557,-.024,.107*10+i*.029),(.017,.095,.013),copper,.005)
        for z in (.188,.224):
            panel("Boot strap",(side*.23,-.286,z),(.188,.032,.029),graphite,.012)
        panel("Boot buckle",(side*.286,-.307,.207),(.054,.025,.056),metal,.009)
        for i in range(3):
            ball("Finger pad",(side*(.463+i*.05),-.159,.427),(.027,.024,.036),orange)
        ring("Cuff lock",.554,.144,.012,copper,side*.514,-.012)
        for i in range(4):
            x = side*(.226+i*.039)
            panel("Pocket stitch",(x,-.33+i*.023,.445),(.023,.018,.012),enamel,.004)
    for i in range(16):
        a = i*math.tau/16
        ball("Dial lug",(.135*math.cos(a),-.391,.655+.135*math.sin(a)),(.009,)*3,edge)
    ring("Dial gasket",.655,.099,.009,teal,0,-.394).rotation_euler.x=math.pi/2
    for i in range(12):
        a = math.tau*i/12
        ball("Latch",(.467*math.sin(a),.467*math.cos(a),.956),(.019,.019,.016),graphite)

    lens = material("Ink", (.004,.009,.014), .18,.097)
    for side in (-1,1):
        ball("Toe guard",(side*.23,-.261,.119),(.147,.084,.085),teal)
        ring("Boot seam",.188,.17,.011,graphite,side*.23,-.09).scale.y = 1.37
        ring("Glove seam",.533,.139,.014,edge,side*.51,-.012)
        ball("Hand pad",(side*.52,-.126,.486),(.075,.023,.042),orange)
        ball("Receiver",(side*.538,0,1.117),(.023,.059,.062),metal)
        for z in (.42,.744):
            ball("Panel stud",(side*.257,-.307,z),(.015,)*3,edge)
    blush = material("Peach", (1,.19,.09), 0,.49)
    for side in (-1,1):
        ball("Cheek",(side*.191,-.302,1.121),(.054,.021,.036),blush)
        ball("Catchlight",(side*.105-.009,-.353,1.188),(.012,.008,.013),enamel)
        ball("Sole",(side*.23,-.09,.06),(.17,.225,.06),graphite)
        ball("Shoulder",(side*.433,0,.757),(.151,.182,.137),orange)
        ball("Cuff",(side*.514,-.012,.536),(.151,.16,.057),graphite)
    ring("Neck bearing",.993,.448,.025,metal)
    ring("Neck gasket",.884,.44,.026,graphite)
    ring("Badge frame",.655,.145,.024,metal,0,-.366).rotation_euler.x = math.pi/2
    ball("Badge",(0,-.354,.655),(.145,.027,.145),graphite)

    shell("Pressure suit",[(.246,.01),(.26,.26),(.299,.374),(.37,.45),(.49,.492),
          (.67,.497),(.78,.483),(.86,.454),(.91,.42),(.91,.01)],fabric,.744)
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
        ball("Brow",(side*.114,-.309,1.269),(.053,.017,.016),lens)
    tube("Telemetry",1.336,.009,.009,.354,metal,-.48)
    ball("Beacon",(-.48,0,1.519),(.038,)*3,orange)
    ring("Retainer",1.014,.444,.012,edge)
    ring("Chest dial",.655,.121,.012,copper,0,-.371).rotation_euler.x=math.pi/2
    for x in (-.23, .23):
        ball("Boot", (x, -.09, .16), (.175, .24, .15), orange)
    for x in (-.46, .46):
        ball("Sleeve", (x, 0, .64), (.16, .19, .23), fabric)
        ball("Glove", (x * 1.13, -.015, .49), (.128, .125, .105), polymer)
    tube("Helmet seal", .94, .46, .48, .12, orange)
    ball("Face", (0, 0, 1.14), (.398, .345, .374), yellow)
    for x in (-.105, .105):
        ball("Eye", (x, -.328, 1.17), (.052, .031, .059), lens)
    ball("Mouth", (0, -.342, 1.071), (.042, .021, .038), graphite)
    ball("Helmet", (0, 0, 1.18), (.463, .449, .46), glass)
    for side in (-1,1):
        for i in range(3):
            ball("Bolt",(side*(.29+i*.052),-.36+i*.048,.945),(.013,)*3,edge)
    glint = material("Visor reflection", (.78,.95,1), .21,.13,.36)
    ball("Reflection",(-.227,-.258,1.482),(.077,.013,.019),glint).rotation_euler.y = -.51
    for z in (.61, .67, .73):
        ball("Patch stripe", (0, -.389, z), (.10, .027, .017), orange)

def radial(name, count, radius, z, size, mat, offset=0):
    for i in range(count):
        a = i * math.tau / count + offset
        location = (radius*math.sin(a), -radius*math.cos(a), z)
        obj = panel(name, location, size, mat, .007)
        obj.rotation_euler.z = a


def dock(z, radius):
    tube("Docking lip",z,radius,radius,.1,metal)
    ring("Compression band",z,radius-.006,.006,edge)
    radial("Lock",12,radius-.01,z,(.087,.02,.062),graphite)


def heavy():
    dock(.7,1.05)
    tube("Mount",.558,.71,1.015,.198,graphite)
    radial("Mount rib",16,.82,.59,(.061,.193,.144),metal)
    tube("Thrust chamber",.3,.377,.495,.39,steel)
    ring("Fuel header",.468,.715,.055,copper)
    for i in range(8):
        a = math.tau*(i+.5)/8
        x,y = .61*math.cos(a), .61*math.sin(a)
        tube("Pump jacket",.278,.103,.119,.434,metal,x,y)
        for z in (.118,.367,.411):
            tube("Pump flange",z,.125,.125,.03,edge,x,y)
        tube("Downcomer",.248,.047,.047,.395,copper,x*1.25,y*1.25)
        bend = ring("Feed elbow",.074,.095,.044,copper,x*1.12,y*1.12)
        bend.rotation_euler = (math.pi/2,0,a)
    profile = [(-.71,.898),(-.59,.881),(-.46,.843),(-.29,.772),(-.13,.669),
               (.03,.504),(.114,.402),(.201,.37)]
    shell("Thrust skirt",profile,steel)
    shell("Ceramic layer",[(z,r-.05) for z,r in reversed(profile)],ceramic)
    for z,r in profile[1:-1]:
        ring("Regenerative channel",z,r,.019,metal)
        ring("Thermal lining",z,r-.056,.012,rubber)
    ring("Exit reinforcement",-.71,.873,.04,edge)
    tube("Distributor",.113,.37,.37,.032,graphite)
    for r in (.105,.177,.244,.301):
        ring("Injector",.093,r,.014,copper)


def wide():
    tube("Pressure skin",0,.99,.99,2.29,enamel)
    for sign in (-1,1):
        dock(sign*1.15,1.05)
        tube("Rib belt",sign*1.018,1.015,1.015,.203,graphite)
        radial("Stringer",40,1.017,sign*1.019,(.078,.031,.18),paint)
        ring("Belt edge",sign*.918,1.006,.019,metal)
        x = sign*.27
        tube("Transfer line",0,.032,.032,2.21,copper,x,-.978)
        for z in (-.875,-.4,.4,.875):
            tube("Clamp",z,.049,.049,.056,metal,x,-.978)
    for z in (-.7,.7):
        tube("Identification band",z,.997,.997,.116,teal)
    panel("Gauge housing",(0,-.979,0),(.38,.083,.696),metal)
    panel("Gauge",(0,-1.022,0),(.25,.03,.537),graphite)
    for i in range(8):
        panel("Level",(0,-1.038,i*.061-.216),(.195,.011,.036),orange if i<2 else enamel)
    radial("Vertical seam",8,.99,0,(.021,.013,1.265),paint,math.pi/8)


def adapter():
    dock(-.65,1.05)
    dock(.65,.68)
    tube("Taper",0,1.011,.638,1.32,enamel)
    tube("Identification band",-.41,.98,.939,.145,teal)
    tube("Cap seam",.42,.726,.707,.069,metal)
    for i in range(8):
        a = math.tau*(i+.5)/8
        obj = panel("Axial stringer",(.828*math.sin(a),-.828*math.cos(a),0),
                    (.063,.048,1.265),copper if i in (0,7) else paint)
        obj.rotation_euler = (-.275,0,a)


def separator(radius, height):
    for sign in (-1,1):
        z = sign*(height/2-.022)
        shell("Load ring",[(z-.022,radius-.128),(z-.022,radius),(z+.022,radius),
                           (z+.022,radius-.128),(z-.022,radius-.128)],metal)
        ring("Retainer",z,radius-.008,.007,edge)
    shell("Split band",[(-height*.36,radius-.12),(-height*.36,radius-.024),
                        (height*.36,radius-.024),(height*.36,radius-.12),
                        (-height*.36,radius-.12)],graphite)
    count = 12 if radius < 1 else 18
    radial("Release latch",count,radius-.023,0,(.136,.045,height*.6),orange)
    radial("Lock pin",count,radius-.007,0,(.063,.014,.056),steel)
    if radius > 1:
        radial("Actuator",count,radius-.02,0,(.055,.035,.15),paint,math.pi/count)


def coupling(detachable):
    for side in (-1,1):
        panel("Rail",(side*.113,0,0),(.054,.236,.96),metal)
        for z in (-.414,.414):
            panel("Keeper",(side*.111,-.116,z),(.05,.024,.075),graphite)
    for z in (-.35,.35):
        panel("Bridge",(0,0,z),(.23,.18,.182),orange if detachable else paint)
        panel("Bolt",(0,-.092,z),(.073,.021,.076),graphite)
    if detachable:
        tube("Separator ram",0,.051,.051,.59,copper)
        tube("Ram sleeve",-.07,.072,.072,.23,steel)
    else:
        panel("Web",(0,0,0),(.18,.064,.61),enamel)
        panel("Spine",(0,-.039,0),(.067,.041,.65),teal)


def stabilizer(r,h):
    panel("Root plate",(-r+.032,0,0),(.064,.184,h),metal)
    # A swept, tapered profile with a reinforced spar and high-visibility tip.
    stations = [(-.94,.053,.46),(-.72,.05,.396),(.64,.026,-.058),(1,.018,-.179)]
    verts = []
    for x,width,top in stations:
        for y,z in [(-width,-.46),(width,-.46),(width,top),(-width,top)]:
            verts.append((x*r,y,z*h))
    faces = [(3,2,1,0)]
    for k in (0,4,8):
        for i in range(4):
            j = (i+1)%4
            faces.append((k+i,k+j,k+j+4,k+i+4))
    faces.append((12,13,14,15))
    mesh = bpy.data.meshes.new("Swept foil")
    mesh.from_pydata(verts,[],faces)
    uv = mesh.uv_layers.new(name="UVMap")
    for f in mesh.polygons:
        axis = max(range(3),key=lambda i: abs(f.normal[i]))
        for loop in f.loop_indices:
            co = mesh.vertices[mesh.loops[loop].vertex_index].co
            uv.data[loop].uv = tuple(co[i] for i in range(3) if i!=axis)
    foil = bpy.data.objects.new("Stabilizer",mesh)
    bpy.context.collection.objects.link(foil)
    for mat in (teal,enamel,orange):
        mesh.materials.append(mat)
    for face in mesh.polygons:
        face.material_index = 0 if face.index <= 4 else 1 if face.index <= 8 else 2
    bevel = foil.modifiers.new("Edge radius","BEVEL")
    bevel.width = .008
    bevel.segments = 2


def chute():
    dock(-.16,.38)
    tube("Canister",0,.361,.315,.302,enamel)
    tube("Safety band",.055,.355,.343,.066,orange)
    tube("Cap",.171,.328,.271,.078,graphite)
    ring("Cap gasket",.134,.326,.012,edge)
    radial("Loop",6,.34,-.03,(.051,.053,.168),metal)
    tube("Release disc",.201,.132,.132,.018,orange)


def shield():
    tube("Seat",.075,.675,.645,.07,metal)
    ring("Seal",.043,.673,.017,copper)
    shell("Ablative face",[(-.11,0),(-.103,.242),(-.076,.496),(-.034,.64),
                           (.003,.686),(.046,.682)],ceramic)
    for z,r in [(-.096,.27),(-.083,.434),(-.061,.552),(-.025,.643)]:
        ring("Tile boundary",z,r,.008,rubber)
    radial("Thermal anchors",18,.674,.009,(.06,.029,.045),graphite)


def lamp():
    panel("Rail shoe",(-.128,0,0),(.044,.202,.24),metal)
    panel("Thermal block",(-.054,0,0),(.137,.166,.146),graphite)
    for x in (-.088,-.049,-.01):
        panel("Radiator fin",(x,0,0),(.014,.194,.19),metal,.004)
    panel("Light housing",(.068,0,0),(.132,.216,.2),orange,.034)
    panel("Lens gasket",(.128,0,0),(.032,.2,.185),rubber,.013)
    panel("Reflector",(.137,0,0),(.016,.181,.164),edge,.007)
    for sign in (-1,1):
        panel("Lamp diffuser",(.142,0,.035*sign),(.016,.154,.058),lamp_lens,.007)


builders = {
    "capsule": capsule, "tank": tank, "engine": engine, "pip": pip,
    "heavy": heavy, "wide": wide, "adapter": adapter, "chute": chute,
    "ring": lambda: separator(.68,.22), "wide_ring": lambda: separator(1.05,.26),
    "brace": lambda: coupling(False), "ejector": lambda: coupling(True),
    "fin": lambda: stabilizer(.32,.85), "wing": lambda: stabilizer(.52,1.45),
    "shield": shield, "lamp": lamp,
}
import sys
if "--pip-only" in sys.argv:
    export("pip", pip)
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / "pip.blend"))
    raise SystemExit(0)

for model, builder in builders.items():
    export(model, builder)

# Lay out the source collections for review after exporting local part origins.
for index, name in enumerate(builders):
    for obj in bpy.data.collections[name].objects:
        obj.location.x += (index%5-2)*2.65
        obj.location.z -= (index//5-1)*2.82
bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / "workshop.blend"))
