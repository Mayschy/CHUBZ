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
    if kind == "quilt":
        # Bias-cut padded fabric with a depressed seam and a row of stitches.
        a,b = (u+v)*2, (u-v)*2
        puff = np.abs(np.sin(a)*np.sin(b))
        stitches = np.exp(-110*(puff-.075)**2) * np.cos(28*u)
        height = 1.8*np.sqrt(puff)-1.6*np.exp(-22*puff)+.36*stitches+.14*grain
    elif kind == "weave":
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
    strength = {"quilt":.48,"weave":.23, "ceramic":.19, "machined":.135}[kind]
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
    if name in ("engine", "heavy", "quad"):
        # Keep the entire cooled skirt rigid around the injector pivot.
        moving = ("Bell", "Ceramic lining", "Cooling rib", "Inner liner", "Injector",
                  "Nozzle stiffener", "Nozzle lip", "Thrust skirt", "Ceramic layer",
                  "Regenerative channel", "Thermal lining", "Exit reinforcement", "Distributor")
        batches = []
        for is_bell in (False, True):
            bpy.ops.object.select_all(action="DESELECT")
            for obj in objects:
                obj.select_set(obj.name.startswith(moving) == is_bell)
            bpy.ops.object.duplicate()
            bpy.context.view_layer.objects.active = min(bpy.context.selected_objects, key=lambda obj: obj.name)
            bpy.ops.object.convert(target="MESH")
            bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
            bpy.ops.object.join()
            batch = bpy.context.object
            batch.name = name + ("_gimbal" if is_bell else "_mount")
            if is_bell:
                bpy.context.scene.cursor.location = (0, 0, .1)
                bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
                bpy.context.scene.cursor.location = (0, 0, 0)
            batches.append(batch)
        for batch in batches:
            batch.select_set(True)
    elif name != "pip":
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

def passenger():
    """C-02 crew pod: one seat, capsule diameter, hatch facing -Y like the capsule."""
    def facing(name, a, r, z, radius, depth, mat):
        # A short cylinder whose axis points out of the hull at angle a.
        obj = tube(name, 0, radius, radius, depth, mat)
        obj.location = (r*math.sin(a), -r*math.cos(a), z)
        obj.rotation_euler = (math.pi/2, 0, a)
        return obj

    tube("Pressure hull", 0, .63, .63, 1.0, enamel)
    for sign in (-1,1):
        tube("Interface flange", sign*.55, .685, .685, .10, metal)
        flange(sign*.49)
        tube("Transfer hatch", sign*.595, .3, .3, .01, graphite)
    ring("Transfer seal", .588, .3, .012, copper)
    tube("Crew band", .4, .636, .636, .09, teal)
    ring("Band edge", .355, .634, .007, edge)
    radial("Lifting lug", 4, .69, .56, (.07,.05,.07), orange, math.pi/4)

    # Side hatch (Godot +Z) with a small round window and an orange grab bar.
    panel("Hatch frame", (0,-.6,-.04), (.6,.14,.76), graphite, .03)
    panel("Hatch door", (0,-.62,-.04), (.48,.12,.64), paint, .045)
    facing("Hatch window rim", 0, .685, .16, .1, .03, edge)
    facing("Hatch window", 0, .695, .16, .074, .02, window)
    panel("Grab bar", (0,-.695,-.17), (.24,.03,.03), orange, .012)
    for x in (-.1,.1):
        panel("Bar standoff", (x,-.684,-.17), (.03,.03,.03), metal, .008)
    for z in (-.25,.17):
        panel("Hinge", (-.27,-.675,z), (.05,.05,.12), metal, .01)
    for x in (-.19,.19):
        for z in (-.33,.25):
            ball("Fastener", (x,-.682,z), (.014,)*3, edge)
    panel("Kick step", (0,-.66,-.46), (.34,.07,.04), orange, .012)
    for side in (-1,1):
        rail = panel("Grab rail", (.655*math.sin(side*.62),-.655*math.cos(side*.62),-.04),
                     (.036,.036,.52), edge, .012)
        rail.rotation_euler.z = side*.62

    # Round portholes left and right of the hatch.
    for a in (math.pi/2, -math.pi/2):
        facing("Porthole rim", a, .645, .06, .17, .06, metal)
        facing("Porthole seal", a, .668, .06, .14, .03, rubber)
        facing("Porthole", a, .68, .06, .118, .02, window)
        for i in range(8):
            b = i*math.tau/8
            x = .69*math.sin(a) + .152*math.cos(b)*math.cos(a)
            y = -.69*math.cos(a) + .152*math.cos(b)*math.sin(a)
            ball("Porthole bolt", (x,y,.06+.152*math.sin(b)), (.012,)*3, edge)

    # Service run on the back face.
    tube("Service line", -.02, .03, .03, .86, copper, .24, .635)
    for z in (-.33,.03,.3):
        tube("Clamp", z, .042, .042, .04, metal, .24, .635)
    for i in range(4):
        panel("Vent", (-.18,.645,-.2+i*.07), (.2,.03,.03), graphite, .008)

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

def booster():
    tube("Solid grain casing", .20, .628, .628, 3.74, enamel)
    for z in (-1.47, -.44, .68, 1.8):
        tube("Field joint", z, .644, .644, .115, graphite)
        for side in (-1, 1):
            ring("Retainer", z+side*.053, .643, .012, edge)
    for z in (-1.23, 1.56):
        tube("Identification band", z, .633, .633, .25, orange)
    for i in range(12):
        a = i*math.tau/12
        x,y = math.sin(a), -math.cos(a)
        tube("Lock bolt", -1.68, .033, .033, .11, steel, x*.56, y*.56)
        if i%3 == 0:
            rail = panel("Igniter conduit", (x*.627,y*.627,.16),(.088,.064,3.54),metal,.012)
            rail.rotation_euler.z = a
    tube("Top coupling",2.08,.658,.658,.14,metal)
    ring("Gasket",2.1,.652,.018,graphite)
    tube("Aft closure",-1.74,.286,.56,.27,graphite)
    profile = [(-2.15,.36),(-2.06,.342),(-1.96,.29),(-1.85,.19),(-1.8,.17)]
    shell("Fixed nozzle",profile,steel)
    shell("Liner",[(z,r-.04) for z,r in reversed(profile)],ceramic)
    ring("Exit lip",-2.13,.34,.02,copper)
    ring("Collar",-1.84,.257,.027,metal)


def fairing():
    tube("Foot",-.527,.655,.655,.146,metal)
    ring("Seal",-.54,.655,.015,graphite)
    profile = [(-.48,.65),(-.35,.648),(-.2,.626),(-.04,.58),(.12,.511),
               (.27,.425),(.4,.324),(.51,.21),(.574,.11),(.596,.046),(.60,.001)]
    shell("Ogive",profile[:7],enamel)
    shell("Rescue orange tip",profile[6:],orange)
    ring("Inspection seam",.27,.424,.009,steel)
    ring("Edge",-.44,.65,.012,orange)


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

def tailored(name, x, rows, mat, power=.7, folds=0):
    """Pattern rings (height, half width, half depth, forward offset)."""
    verts, faces = [], []
    n = 20
    def curve(t):
        return math.copysign(abs(t)**power, t)
    for j,(z,w,d,f) in enumerate(rows):
        for i in range(n):
            a = math.tau*i/n
            pleat = folds*math.sin(3*a+j*.6) if 1<j<len(rows)-2 else 0
            verts.append((w*curve(math.cos(a)),d*curve(math.sin(a))-f,z+pleat))
            if j:
                k = (j-1)*n+i
                l = (j-1)*n+(i+1)%n
                faces.append((k,l,l+n,k+n))
    faces.extend([tuple(reversed(range(n))),tuple(range(len(verts)-n,len(verts)))])
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts,[],faces)
    uv = mesh.uv_layers.new()
    for face in mesh.polygons:
        face.use_smooth = True
        row,col = divmod(face.index,n)
        for loop,(du,dv) in zip(face.loop_indices,((0,0),(1,0),(1,1),(0,1))):
            uv.data[loop].uv = ((col+du)/n,(row+dv)/(len(rows)-1))
    obj = bpy.data.objects.new(name,mesh)
    bpy.context.collection.objects.link(obj)
    obj.location.x = x
    mesh.materials.append(mat)
    sub = obj.modifiers.new("Tailored silhouette","SUBSURF")
    sub.levels = sub.render_levels = 2
    return obj


def pip():
    ink = material("Ink",(.006,.009,.017),.12,.14)
    blush = material("Apricot",(1,.205,.048),0,.57)
    ivory = material("Porcelain",(.88,.81,.65),.23,.29)
    dark = material("Petrol",(.014,.128,.16),.32,.36)
    tailored("Suit",0,[(.228,.255,.19,0),(.26,.375,.264,0),(.34,.448,.33,0),
        (.41,.458,.342,0),(.45,.436,.342,0),(.47,.467,.36,0),(.51,.45,.351,0),
        (.56,.457,.36,0),(.72,.446,.338,0),(.8,.417,.33,0),(.875,.405,.36,0),
        (.924,.34,.32,0)],fabric,.8,.013)
    tailored("Harness",0,[(.32,.425,.32,0),(.336,.465,.355,0),(.402,.477,.364,0),
        (.418,.45,.35,0)],dark,.79)
    panel("Buckle",(0,-.369,.374),(.184,.038,.089),metal)
    panel("Slide",(0,-.394,.374),(.118,.017,.041),orange,.008)
    panel("Life pack",(0,.336,.622),(.58,.264,.578),graphite,.075)
    panel("Access",(0,.46,.635),(.49,.081,.43),ivory,.04)
    for i in range(5):
        panel("Vent",(0,.502,.59+i*.036),(.32,.02,.018),dark,.006)
    # Recessed regulator, slotted speaker and offset service connectors.
    for y,w,h,mat in [(.343,.417,.302,dark),(.367,.383,.276,ivory),(.386,.341,.229,teal)]:
        panel("Regulator",(0,-y,.643),(w,.048,h),mat,.023)
    for i in range(5):
        panel("Intake",(-.06,-.412,.582+i*.031),(.129,.017,.017),polymer,.008)
    for z,mat in [(.689,orange),(.602,starboard)]:
        for y,r,m in [(.416,.041,graphite),(.435,.027,mat)]:
            tube("Valve",z,r,r,.028,m,.089,-y).rotation_euler.x=math.pi/2
    for side in (-1,1):
        x = side*.269
        for z,tilt in [(.782,-.18),(.52,.15)]:
            strap = panel("Webbing",(x,-.297,z),(.078,.041,.217),dark,.018)
            strap.rotation_euler = (tilt,side*.09,side*.49)
        panel("Clip",(x,-.324,.696),(.103,.047,.093),metal).rotation_euler.z=side*.49
        panel("Lock",(x,-.352,.696),(.072,.022,.038),orange,.009).rotation_euler.z=side*.49
        tube("Reserve",.628,.074,.074,.384,orange,side*.324,.291)
        for z in (.49,.77):
            ring("Pack band",z,.075,.011,metal,side*.324,.291)
        x = side*.211
        tailored("Boot",x,[(.063,.15,.205,.059),(.115,.17,.23,.065),(.173,.167,.216,.063),
            (.219,.14,.15,.014),(.279,.131,.13,0),(.333,.129,.117,0)],orange,.54)
        tailored("Sole",x,[(.016,.158,.216,.065),(.026,.177,.239,.064),
            (.081,.177,.239,.064),(.091,.165,.229,.064)],rubber,.48)
        tailored("Toe",x,[(.076,.177,.237,.066),(.11,.18,.238,.066),
            (.175,.17,.227,.062),(.19,.154,.207,.061)],dark,.52)
        for z in [.207,.25]:
            panel("Boot strap",(x,-.166,z),(.231,.057,.032),ivory,.013)
        for i in range(5):
            panel("Tread",(x,.106-i*.093,.019),(.27,.052,.029),rubber,.008)
        x = side*.5
        tailored("Sleeve",x,[(.522,.105,.101,0),(.55,.126,.133,0),(.57,.118,.123,0),
            (.59,.145,.145,0),(.608,.121,.133,0),(.633,.142,.156,0),
            (.67,.143,.152,0),(.716,.145,.147,0),(.752,.133,.137,0)],fabric,.82,.014)
        tailored("Shoulder",x,[(.669,.144,.158,0),(.688,.153,.17,0),
            (.783,.147,.165,0),(.85,.112,.129,0),(.86,.06,.073,0)],orange,.81)
        ring("Sleeve piping",.688,.145,.009,ivory,x).scale.y=1.1
        for z,r,h,m in [(.541,.132,.066,graphite),(.524,.136,.024,edge),(.557,.135,.017,orange)]:
            tube("Cuff",z,r,r,h,m,x)
        tailored("Glove",x,[(.359,.086,.055,.033),(.382,.124,.078,.016),(.447,.12,.097,0),
            (.494,.102,.091,0),(.526,.089,.084,0)],polymer,.61)
        panel("Hand plate",(x,-.085,.444),(.164,.037,.086),orange,.018)
        for i in (-1,0,1):
            tailored("Finger",x+i*.072,[(.325,.024,.044,.035),(.34,.035,.063,.029),
                (.387,.038,.078,.015),(.407,.031,.067,.012)],rubber,.59)
        tailored("Thumb",x-side*.103,[(.375,.027,.037,.07),(.394,.049,.043,.063),
            (.448,.045,.054,.03),(.479,.028,.034,.01)],polymer)
    # Stepped pressure collar and headset with a single flexible aerial.
    for z,r,h,m in [(.872,.432,.083,dark),(.911,.451,.055,orange),
                    (.945,.456,.023,metal),(.963,.447,.021,rubber)]:
        tube("Seal",z,r,r,h,m)
    for side in (-1,1):
        for x,r,d,m in [(.426,.132,.076,polymer),(.47,.116,.048,ivory),
                         (.495,.089,.022,teal),(.509,.056,.019,copper)]:
            tube("Headset",1.109,r,r,d,m,x*side).rotation_euler.y=math.pi/2
        for i in range(3):
            panel("Receiver",(side*.521,0,1.083+i*.026),(.012,.065,.012),graphite,.005)
        for i in range(3):
            a = .54+i*.12
            panel("Catch",(side*.45*math.sin(a),-.45*math.cos(a),.911),(.021,.017,.032),graphite,.006).rotation_euler.z=side*a
    tube("Aerial",1.345,.012,.006,.326,metal,-.469)
    tube("Beacon",1.509,.026,.026,.059,orange,-.469)
    ball("Face",(0,0,1.14),(.398,.345,.374),yellow)
    for side in (-1,1):
        ball("Cheek",(side*.207,-.294,1.112),(.047,.01,.024),blush).rotation_euler.z=side*.52
        ball("Eye",(side*.126,-.325,1.174),(.039,.021,.047),ink)
        ball("Catchlight",(side*.126-.009,-.345,1.189),(.008,.004,.009),enamel)
        panel("Brow",(side*.126,-.307,1.261+side*.009),(.081,.014,.017),ink,.007).rotation_euler.y=side*.16
    ball("Mouth",(0,-.342,1.071),(.042,.021,.038),ink)
    ball("Helmet",(0,0,1.175),(.467,.451,.461),glass)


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
    # Stand clear of the capsule lid and keep the lock faces proud of the band.
    tube("Docking lip",-.158,.379,.379,.098,metal)
    ring("Compression band",-.158,.379,.004,edge)
    radial("Lock",12,.38,-.158,(.061,.014,.052),graphite)
    tube("Canister",0,.361,.315,.302,enamel)
    tube("Safety band",.055,.355,.343,.066,orange)
    tube("Cap",.165,.328,.271,.066,graphite)
    ring("Cap gasket",.134,.326,.012,edge)
    radial("Loop",6,.34,-.03,(.051,.053,.168),metal)
    ring("Ripcord bezel",.198,.149,.007,metal)
    tube("Release disc",.199,.132,.132,.022,orange)


def shield():
    tube("Seat",.075,.675,.645,.07,metal)
    ring("Seal",.043,.673,.017,copper)
    shell("Ablative face",[(-.11,0),(-.103,.242),(-.076,.496),(-.034,.64),
                           (.003,.686),(.046,.682)],ceramic)
    tube("Nose tile",-.101,.232,.24,.022,ceramic)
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


def stations():
    petrol = material("Deep lagoon",(.029,.095,.113),.35,.33)
    trim = material("Ceramic trim",(.68,.636,.504),.24,.38)
    coat(petrol,alloy_maps,.14,.12)
    def led(name,color):
        mat = material(name,color,.1,.25)
        shader = mat.node_tree.nodes.get("Principled BSDF")
        shader.inputs["Emission Color"].default_value = (*color,1)
        shader.inputs["Emission Strength"].default_value = .85
        return mat
    mint = led("Ready",(.03,.85,.58))
    amber = led("Standby",(.98,.245,.023))
    def knob(x,y,z,r,mat):
        tube("Selector",z,r,r,.06,mat,x,-y).rotation_euler.x=math.pi/2

    def console():
        for side in (-1,1):
            x = side*1.79
            panel("Plinth",(x,0,.088),(1.04,1.79,.176),graphite,.065)
            tailored("Cabinet",x,[(.13,.45,.77,0),(.21,.46,.77,0),(.8,.373,.58,-.06),
                    (1.07,.464,.716,0),(1.13,.452,.767,0)],petrol,.37)
            for i in range(6):
                panel("Cooling",(x,-.699+i*.009,.31+i*.053),(.47,.043,.026),metal,.009)
            panel("Foot",(x,-.778,.21),(.64,.04,.055),orange)
        panel("Trunk",(0,.54,.79),(3.38,.55,1.16),graphite,.09)
        panel("Shelf",(0,0,1.103),(4.87,1.888,.211),petrol,.079)
        panel("Lip",(0,-.939,1.099),(4.56,.026,.057),trim,.01)
        panel("Keyboard bed",(0,-.49,1.22),(2.32,.69,.067),graphite)
        for i in range(15):
            for j in range(4):
                panel("Key",((i-7)*.145,-.702+j*.144,1.264),(.132,.126,.055),
                      orange if i==14 else paint if j else teal,.016)
        for side in (-1,1):
            for i in range(3):
                x = side*(1.45+i*.297)
                tube("Pot",1.226,.114,.114,.056,rubber,x,-.474)
                tube("Rotary",1.291,.092,.086,.102,orange if i==2 else metal,x,-.474)
                panel("Index",(x,-.519,1.345),(.013,.072,.009),polymer,.004)
            panel("Guard",(side*2.293,-.444,1.268),(.078,.773,.21),trim,.038)
        panel("Monitor",(0,.413,2.018),(4.674,.786,1.692),petrol,.15)
        panel("Fascia",(0,.04,2.018),(4.47,.178,1.501),trim,.083)
        panel("Seal",(0,-.041,2.018),(3.341,.14,1.304),rubber,.068)
        panel("Phosphor",(0,-.088,2.018),(3.207,.083,1.168),window,.04)
        for side in (-1,1):
            x = side*1.93
            for z in [1.44,2.596]:
                for dx in [-.159,.159]:
                    knob(x+dx,.055,z,.027,graphite)
            knob(x,.069,1.762,.15,polymer)
            knob(x,.112,1.762,.113,metal)
            panel("Pointer",(x,-.144,1.822),(.022,.014,.078),rubber,.005)
            for i in range(5):
                panel("Signal",(x,-.062,2.06+i*.095),(.278,.044,.061),
                      (amber if side<0 else mint) if i<3 else graphite,.014)
        for z in [1.535,2.5]:
            panel("Trace",(0,-.131,z),(2.905,.011,.009),teal,.004)
    def hoist():
        for z,r,h,m in [(.037,.439,.074,graphite),(.108,.286,.089,petrol),
            (.558,.139,.863,metal),(.275,.16,.179,orange),(.89,.202,.187,graphite)]:
            tube("Pedestal",z,r,r,h,m)
        for i in range(8):
            a = i*math.tau/8
            tube("Anchor",.081,.032,.032,.029,edge,.358*math.cos(a),.358*math.sin(a))
        panel("Enclosure",(0,0,1.146),(.941,.536,.693),orange,.079)
        panel("Recess",(0,-.25,1.151),(.884,.116,.592),petrol,.051)
        panel("Readout",(0,-.305,1.327),(.694,.036,.129),window,.016)
        for side in [-1,1]:
            x = side*.201
            knob(x,.319,1.076,.134,rubber)
            knob(x,.354,1.076,.119,metal)
            for z in [.93,1.37]:
                knob(side*.382,.301,z,.018,edge)
            panel("Guard",(side*.416,-.303,1.079),(.051,.291,.371),orange,.025)
            for i in range(5):
                panel("Louvre",(side*.471,.05,1+i*.054),(.016,.259,.026),graphite,.007)
    export("dispatch",console)
    export("hoist",hoist)
    for obj in bpy.data.collections["hoist"].objects:
        obj.location.x += 3.5
    bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / "stations.blend"))


# --- First-person interiors (v0.0.15) --------------------------------------------
# Same frame as the exterior parts: Blender -Y is the hatch / window side (Godot +Z).
# The cabin wall is a solid ring with real openings exactly where the exterior
# windows are, so the flight scene shows the world outside through them.

def glow(name, color, strength):
    mat = material(name, color, 0, .4)
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Emission Color"].default_value = (*color, 1)
    shader.inputs["Emission Strength"].default_value = strength
    return mat

cabin_pad = material("Quilted cabin padding", (.015,.115,.145), .02,.72)
cabin_liner = material("Cabin liner", (.12,.17,.19), .1,.55)
strap = material("Harness webbing", (.85,.34,.06), .02,.7)
cabin_glass = material("Cabin glazing", (.55,.78,.86), .05,.03, .06)
dial_face = glow("Dial face", (.93,.86,.62), .45)
screen_glow = glow("Cabin screen", (.05,.55,.5), 1.2)
led_green = glow("LED green", (.05,1.,.2), 1.8)
led_amber = glow("LED amber", (1.,.42,.02), 1.8)
led_red = glow("LED red", (1.,.04,.02), 1.8)
lamp_warm = glow("Cabin lamp", (1.,.78,.48), 2.5)
cabin_maps = surface_maps("Quilt", "quilt", 512)
coat(cabin_pad, cabin_maps, .46, .06)
coat(cabin_liner, alloy_maps, .21, .08)

def legend(text, pos, size, angle=0, tilt=0, mat=dial_face):
    # Text faces the seat. The export path batches it with the other static meshes.
    bpy.ops.object.text_add(location=pos, rotation=(math.pi/2-tilt,0,math.pi+angle))
    obj = bpy.context.object
    obj.name = text
    obj.data.body = text
    obj.data.align_x = "CENTER"
    obj.data.align_y = "CENTER"
    obj.data.size = size
    obj.data.resolution_u = 3
    obj.data.materials.append(mat)

def air_register(x,y,z,width,angle=0):
    def at(offset, height):
        return (x-offset*math.sin(angle),y+offset*math.cos(angle),z+height)
    panel("Register surround",at(0,0),(width,.028,.09),graphite,.009).rotation_euler.z = angle
    panel("Duct",at(.014,0),(width-.018,.004,.07),rubber,.002).rotation_euler.z = angle
    for k in range(-2,3):
        panel("Vane",at(.018,k*.012),(width-.024,.01,.004),metal,.001).rotation_euler = (.35,0,angle)

def apply_modifiers(obj):
    with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj]):
        for mod in list(obj.modifiers):
            bpy.ops.object.modifier_apply(modifier=mod.name)

def cut(targets, cutters):
    """Boolean-subtract the cutters from every target, then drop the cutters."""
    for obj in targets:
        for cutter in cutters:
            mod = obj.modifiers.new("Opening", "BOOLEAN")
            mod.operation = "DIFFERENCE"
            mod.solver = "EXACT"
            mod.object = cutter
            with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj]):
                bpy.ops.object.modifier_apply(modifier=mod.name)
    for cutter in cutters:
        bpy.data.objects.remove(cutter, do_unlink=True)

def wall(name, profile, thickness, mat):
    """Cabin wall: `profile` is the inner surface, the solid grows outward."""
    obj = shell(name, profile, mat)
    for loop in obj.data.uv_layers.active.data:
        loop.uv.x *= 9
        loop.uv.y *= 3
    solid = obj.modifiers.new("Wall", "SOLIDIFY")
    solid.thickness = thickness
    solid.offset = 1
    solid.use_even_offset = True
    apply_modifiers(obj)
    return obj

def radial_cutter(a, z, radius, inner, outer):
    # Cylinder along the hull radius at angle a (same convention as passenger()).
    bpy.ops.mesh.primitive_cylinder_add(vertices=32, radius=radius, depth=outer-inner)
    obj = bpy.context.object
    r = (inner+outer)/2
    obj.location = (r*math.sin(a), -r*math.cos(a), z)
    obj.rotation_euler = (math.pi/2, 0, a)
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    return obj

def arc(name, a0, a1, z0, z1, r0, r1, thickness, mat, segments=10):
    """Curved panel lying on a cone/cylinder wall (inner radius r0 at z0, r1 at z1)."""
    verts, faces = [], []
    for row,(z,r) in enumerate(((z0,r0),(z1,r1))):
        for i in range(segments+1):
            a = a0 + (a1-a0)*i/segments
            verts.append((r*math.sin(a), -r*math.cos(a), z))
    for i in range(segments):
        faces.append((i, i+1, segments+2+i, segments+1+i))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    uv = mesh.uv_layers.new(name="UVMap")
    for face in mesh.polygons:
        for loop in face.loop_indices:
            v = verts[mesh.loops[loop].vertex_index]
            uv.data[loop].uv = ((a0 + (a1-a0)*(mesh.loops[loop].vertex_index%(segments+1))/segments)*.95, v[2]*2)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(mat)
    for face in mesh.polygons:
        face.use_smooth = True
    solid = obj.modifiers.new("Pad", "SOLIDIFY")
    solid.thickness = thickness
    solid.offset = 0
    bevel = obj.modifiers.new("Rolled edge", "BEVEL")
    bevel.width = min(.012, thickness*.4)
    bevel.segments = 2
    return obj

def oriented(obj, rot):
    obj.rotation_euler = rot
    return obj

def disk(name, center, radius, depth, mat, rot=(0,0,0), vertices=24):
    bpy.ops.mesh.primitive_cylinder_add(vertices=vertices, radius=radius, depth=depth, location=center)
    obj = finish(name, mat)
    obj.rotation_euler = rot
    return obj

def handwheel(z, radius, down):
    """Hatch handwheel seen from inside, on a lid at height z (down: faces -Z)."""
    s = -1 if down else 1
    ring("Handwheel", z+s*.045, radius, .011, orange)
    disk("Wheel hub", (0,0,z+s*.03), .03, .05, metal)
    for i in range(3):
        a = i*math.tau/3
        spoke = panel("Wheel spoke", (radius/2*math.cos(a), radius/2*math.sin(a), z+s*.045),
                      (radius, .014, .014), metal, .004)
        spoke.rotation_euler.z = a
    for i in range(4):
        a = i*math.tau/4 + .4
        panel("Dog latch", (.22*math.cos(a), .22*math.sin(a), z+s*.015), (.07,.03,.025), graphite, .008).rotation_euler.z = a

def crew_seat(y, z, width=.4):
    """Reclined padded seat with harness; the back follows the cabin wall slope."""
    panel("Seat pan", (0, y-.17, z), (width+.04, .38, .05), graphite, .015)
    panel("Seat cushion", (0, y-.17, z+.05), (width, .36, .07), cabin_pad, .03)
    back = panel("Seat back", (0, y, z+.27), (width+.04, .06, .46), graphite, .015)
    back.rotation_euler.x = -.3
    cush = panel("Back cushion", (0, y-.045, z+.27), (width-.02, .05, .42), cabin_pad, .025)
    cush.rotation_euler.x = -.3
    head = panel("Headrest", (0, y+.03, z+.55), (width*.62, .08, .13), cabin_pad, .03)
    head.rotation_euler.x = -.3
    for side in (-1,1):
        x = side*(width/2+.035)
        panel("Seat wing", (x, y-.08, z+.2), (.03, .16, .3), cabin_pad, .012).rotation_euler.x = -.3
        panel("Armrest", (x+side*.01, y-.2, z+.15), (.07, .24, .045), graphite, .015)
        panel("Armrest pad", (x+side*.01, y-.2, z+.18), (.06, .22, .02), cabin_pad, .008)
        # Shoulder straps lie on the backrest down to the buckle on the lap belt.
        strap_obj = panel("Shoulder strap", (side*.07, y-.08, z+.3), (.04, .012, .36), strap, .004)
        strap_obj.rotation_euler = (-.3, 0, 0)
        panel("Lap belt", (side*.1, y-.24, z+.09), (.16, .05, .012), strap, .004).rotation_euler.z = side*.15
    panel("Buckle", (0, y-.27, z+.095), (.07, .05, .02), metal, .008)
    ball("Release", (0, y-.27, z+.108), (.016,.016,.008), orange)
    tube("Seat post", z-.12, .035, .035, .18, metal, 0, y-.12)

def capsule_interior():
    # Inner radius of the pressure shell (outer .69 at z=-.495 down to .39 at z=.465).
    slope = .3/.96
    def inner(z):
        return .69 - (z+.495)*slope - .058
    rows = [(-.45 + i*.88/10, inner(-.45 + i*.88/10)) for i in range(11)]
    rows += [(.445, .27), (.57, .27)]
    hull = wall("Cabin wall", rows, .052, cabin_liner)

    # Front window: the exterior canopy (centre (0,-.52,.147), tilted -.3 about X).
    O = np.array((0, -.5, .147))
    U = np.array((1, 0, 0))
    N = np.array((0, math.cos(.3), -math.sin(.3)))   # local +Y, pointing into the cabin
    V = np.array((0, math.sin(.3), math.cos(.3)))    # local +Z along the wall
    def win(u, n, v):
        return tuple(O + u*U + n*N + v*V)
    W, H = .5, .22
    bpy.ops.mesh.primitive_cube_add(size=1, location=win(0, 0, 0))
    cutter = bpy.context.object
    # Never leave boolean cut faces coplanar with the sill and jambs.
    cutter.dimensions = (W+.018, .42, H+.018)
    cutter.rotation_euler.x = -.3
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    cut([hull], [cutter])
    # Window casing: a short tunnel from the glass to the cabin and a bezel lip.
    depth, t = .15, .023
    for v in (-1, 1):
        panel("Window sill", win(0, depth/2, v*(H/2+t/2)), (W+2*t, depth, t), graphite, .005).rotation_euler.x = -.3
    for u in (-1, 1):
        panel("Window jamb", win(u*(W/2+t/2), depth/2, 0), (t, depth, H), graphite, .005).rotation_euler.x = -.3
    for v in (-1, 1):
        panel("Bezel", win(0, depth+.008, v*(H/2+.03)), (W+.11, .02, .045), graphite, .008).rotation_euler.x = -.3
    for u in (-1, 1):
        panel("Bezel", win(u*(W/2+.03), depth+.008, 0), (.045, .02, H+.015), graphite, .008).rotation_euler.x = -.3
        for v in (-1, 1):
            ball("Bezel bolt", win(u*(W/2+.03), depth+.02, v*.09), (.008,)*3, edge)
    for u in (-.236,.236):
        ball("Bezel bolt", win(u, depth+.02, H/2+.03), (.008,)*3, edge)
    oriented(panel("Glass", win(0, .01, 0), (W+.02, .006, H+.02), cabin_glass, .003), (-.3, 0, 0))
    # Status LEDs along the top of the bezel.
    for i, label in enumerate(("BUS", "CABIN", "COM", "OXY", "PWR")):
        u = .16-i*.08
        oriented(panel("Annunciator",win(u,depth+.019,.14),(.076,.007,.03),rubber,.003),(-.3,0,0))
        legend(label,win(u-.01,depth+.024,.14),.014,tilt=-.3)
        ball("Bezel LED",win(u+.026,depth+.023,.14),(.005,)*3,led_amber if i==2 else led_green)
    for side in (-1,1):
        air_register(side*.13,-.246,.305,.13)
        for i in range(5):
            oriented(panel("Caution stripe",win(side*.28,depth+.02,.035-i*.018),(.032,.004,.009),
                           yellow,.001),(-.3,.28,0))
    panel("Air plenum",(0,-.291,.314),(.378,.078,.115),polymer,.01)
    panel("Callsign",(0,-.243,.305),(.124,.026,.088),graphite,.007)
    legend("CHUBZ",(0,-.228,.32),.025)
    legend("C-01   /   FLIGHT",(0,-.228,.286),.012,mat=screen_glow)

    # Floor, ceiling hatch and padding.
    disk("Floor", (0, 0, -.465), .63, .03, graphite, vertices=40)
    disk("Floor mat", (0, -.05, -.448), .5, .012, rubber, vertices=40)
    disk("Hatch lid", (0, 0, .575), .275, .03, graphite, vertices=40)
    ring("Hatch seal", .56, .262, .012, copper)
    handwheel(.56, .13, True)
    for a0, a1 in ((.91, 1.29), (-1.29, -.91), (1.35, 2.3), (-2.3, -1.35)):
        for z0, z1 in ((-.36, -.12), (-.1, .14), (.16, .38)):
            arc("Wall pad", a0, a1, z0, z1, inner(z0)-.016, inner(z1)-.016, .024, cabin_pad, 8)

    # Seat at the back, eye about (0, .12, .14).
    crew_seat(.27, -.3)

    # Instrument panel below the window, facing the pilot.
    C = np.array((0, -.31, -.15))
    tilt = .45
    PN = np.array((0, math.cos(tilt), math.sin(tilt)))     # panel normal
    PV = np.array((0, -math.sin(tilt), math.cos(tilt)))    # panel up
    def on(u, v, lift=0.):
        return tuple(C + u*U + v*PV + lift*PN)
    oriented(panel("Instrument panel", on(0, 0), (.54, .035, .25), graphite, .012), (tilt, 0, 0))
    oriented(panel("Panel face", on(0, 0, .02), (.5, .01, .24), polymer, .006), (tilt, 0, 0))
    oriented(panel("Glare shield", on(0, .135, .035), (.56, .07, .02), rubber, .008), (tilt+.9, 0, 0))
    dial_rot = (tilt - math.pi/2, 0, 0)
    for u, v, r, title, sweep in ((-.16,.05,.05,"PSI",1.3),(0,.055,.055,"VOLTS",.8),
                                  (.16,.05,.05,"OXY",2.3),(-.088,-.07,.035,"P",1.7),(.088,-.07,.035,"T",.6)):
        disk("Dial bezel", on(u, v, .03), r, .02, edge, dial_rot)
        disk("Dial", on(u, v, .041), r*.87, .004, rubber, dial_rot)
        legend(title,on(u,v-r*.36,.044),r*.25,tilt=tilt)
        needle = panel("Needle", on(u+r*.28*math.cos(sweep),v+r*.28*math.sin(sweep),.047),
                       (r*.78,.002,.003),orange,.0008)
        needle.rotation_mode = "YZX"
        needle.rotation_euler = (tilt,-sweep,0)
        disk("Spindle",on(u,v,.048),.005,.006,metal,dial_rot,12)
        for k in range(17):
            b = -.65+k*(math.pi+1.3)/16
            tick = panel("Tick", on(u+r*.7*math.cos(b),v+r*.7*math.sin(b),.044),
                         (r*(.2 if k%4==0 else .10),.001,.002),led_red if k>=15 else dial_face,.0002)
            tick.rotation_mode = "YZX"
            tick.rotation_euler = (tilt,-b,0)
    oriented(panel("Screen frame", on(0, -.075, .03), (.09, .012, .07), edge, .004), (tilt, 0, 0))
    oriented(panel("Screen", on(0, -.075, .038), (.075, .004, .055), screen_glow, .002), (tilt, 0, 0))
    for i in range(8):
        mat = (led_green, led_green, led_amber, led_green, led_red, led_green, led_amber, led_green)[i]
        ball("Panel LED", on(-.21+i*.06, -.105, .028), (.008,)*3, mat)
    for i in range(6):
        u = -.23+i*.025 if i < 3 else .18+(i-3)*.025
        disk("Switch boot", on(u, -.02, .03), .009, .012, metal, dial_rot, 12)
        lever = panel("Toggle", on(u, -.012, .045), (.006, .006, .03), edge, .002)
        lever.rotation_euler = (tilt+.6, 0, 0)
    # Pedestal under the panel and a footrest.
    oriented(panel("Panel pedestal", (0, -.36, -.35), (.3, .12, .2), graphite, .02), (0, 0, 0))
    panel("Footrest", (0, -.27, -.41), (.32, .1, .03), rubber, .01)

    # Side consoles: control stick (right), throttle quadrant (left).
    for side in (-1, 1):
        panel("Side console", (side*.29, -.02, -.3), (.12, .34, .14), graphite, .02)
        panel("Console top", (side*.29, -.02, -.225), (.11, .32, .012), polymer, .005)
        for i, mat in enumerate((led_green, led_amber, led_green)):
            ball("Console LED", (side*.29+side*.035, -.15+i*.03, -.217), (.006,)*3, mat)
    ball("Stick boot", (.29, -.08, -.22), (.04, .04, .025), rubber)
    tube("Control stick", -.16, .011, .011, .12, metal, .29, -.08)
    grip = ball("Stick grip", (.29, -.08, -.085), (.024, .024, .05), rubber)
    ball("Trigger", (.29, -.1, -.07), (.008, .01, .012), orange)
    ball("Hat switch", (.29, -.08, -.035), (.01,)*3, led_red)
    panel("Throttle slot", (-.29, -.04, -.219), (.016, .14, .01), rubber, .003)
    lever = panel("Throttle lever", (-.29, -.06, -.17), (.012, .012, .1), metal, .003)
    lever.rotation_euler.x = .35
    ball("Throttle knob", (-.29, -.077, -.12), (.03, .022, .022), orange)
    for i in range(5):
        panel("Throttle detent", (-.27, -.1+i*.03, -.217), (.012, .004, .004), edge, .001)

    # Side switch panels and cabin lamps.
    for side in (-1, 1):
        a = side*1.55
        arc("Switch plate", a-.28, a+.28, .0, .2, inner(0)-.03, inner(.2)-.03, .02, graphite, 6)
        for i in range(4):
            b = a + (-.18+i*.12)*side
            r = inner(.1)-.05
            disk("Switch boot", (r*math.sin(b), -r*math.cos(b), .1), .01, .02, metal, (math.pi/2, 0, b), 12)
            led = (led_green, led_amber, led_green, led_red)[i]
            r2 = inner(.04)-.045
            ball("Switch LED", (r2*math.sin(b), -r2*math.cos(b), .04), (.007,)*3, led)
        r = inner(.34)-.03
        b = side*1.1
        disk("Lamp housing", (r*math.sin(b), -r*math.cos(b), .34), .045, .03, graphite, (math.pi/2-.3, 0, b), 20)
        r -= .018
        disk("Lamp", (r*math.sin(b), -r*math.cos(b), .34+.005), .034, .012, lamp_warm, (math.pi/2-.3, 0, b), 20)
    # Grab handle on the ceiling ring and a small placard.
    panel("Overhead handle", (0, .12, .415), (.22, .025, .025), orange, .01)
    for x in (-.09, .09):
        panel("Handle standoff", (x, .12, .43), (.02, .02, .03), metal, .005)

def passenger_interior():
    R = .575
    rows = [(-.56, .29), (-.445, .29)] + [(-.44 + i*.88/8, R) for i in range(9)] + [(.445, .29), (.56, .29)]
    hull = wall("Cabin wall", rows, .055, cabin_liner)
    # Side hatch (-Y), its door seen from inside, and the window through both.
    door = arc("Hatch door", -.44, .44, -.38, .3, R-.023, R-.023, .03, enamel, 12)
    apply_modifiers(door)
    openings = [radial_cutter(0, .16, .074, .35, .8)]
    for a in (math.pi/2, -math.pi/2):
        openings.append(radial_cutter(a, .06, .118, .35, .8))
    cut([hull, door], openings)
    arc("Door frame", -.5, -.435, -.374, .294, R-.023, R-.023, .047, graphite, 2)
    arc("Door frame", .435, .5, -.374, .294, R-.023, R-.023, .047, graphite, 2)
    arc("Door frame", -.5, .5, .3, .34, R-.015, R-.015, .045, graphite, 12)
    arc("Door frame", -.5, .5, -.42, -.38, R-.015, R-.015, .045, graphite, 12)
    panel("Door handle", (0, -(R-.07), -.1), (.22, .028, .028), orange, .01)
    for x in (-.09, .09):
        panel("Handle standoff", (x, -(R-.045), -.1), (.025, .04, .025), metal, .006)
    panel("Door lever", (.178, -.463, .05), (.03, .035, .14), metal, .008)
    ball("Lever knob", (.178, -.46, .13), (.02,)*3, orange)
    panel("Lock plate",(.178,-.488,.05),(.06,.046,.22),graphite,.009)
    legend("LOCK",(.178,-.462,-.039),.014,mat=led_amber)
    panel("Hatch ID",(0,-.526,.005),(.26,.021,.047),graphite,.005)
    legend("C-02   /   CREW  HATCH",(0,-.513,.005),.019)
    for side in (-1,1):
        a = side*.66
        arc("Service bay",a-.145,a+.145,-.38,.35,.53,.53,.042,graphite)
        for z in (.264,-.23):
            air_register(.49*math.sin(a),-.49*math.cos(a),z,.134,a)
        for i in range(8):
            b = side*.466
            disk("Frame stud",(.523*math.sin(b),-.523*math.cos(b),-.32+.08*i),.008,.01,metal,(math.pi/2,0,b),6)
        def bay(d,z):
            return (d*math.sin(a),-d*math.cos(a),z)
        panel("Supply pack",bay(.496,.03),(.13,.05,.31),cabin_pad,.016).rotation_euler.z = a
        for z in (.119,-.058):
            panel("Cargo belt",bay(.468,z),(.14,.013,.024),strap,.004).rotation_euler.z = a
        panel("Pack tag",bay(.47,.03),(.117,.012,.05),graphite,.005).rotation_euler.z = a
        legend("FIRST AID" if side==1 else "OXYGEN",bay(.462,.03),.018,a)
        arc("Blanket",a-.15,a+.15,.36,.423,.534,.534,.028,cabin_pad)
    for z in (-.18,.19):
        panel("Hinge",(-.205,-.455,z),(.063,.038,.1),graphite,.008)
        tube("Hinge pin",z,.014,.014,.12,metal,-.209,-.435)
    for z in (-.23,-.27,-.31):
        panel("Door rib",(0,-.511,z),(.34,.04,.019),cabin_liner,.008)
    # Window rims, glass and bolts at every opening.
    def window(a, z, radius, depth):
        r = R-.066
        for offset, width, material in ((.008,.008,rubber),(.026,.015,graphite),(.04,.005,orange)):
            ring_obj = ring("Window rim", 0, radius+offset, width, material)
            ring_obj.location = (r*math.sin(a), -r*math.cos(a), z)
            ring_obj.rotation_euler = (math.pi/2, 0, a)
        ring_obj = ring("Collar", 0, radius+.026, .024, graphite)
        r += .022
        ring_obj.location = (r*math.sin(a), -r*math.cos(a), z)
        ring_obj.rotation_euler = (math.pi/2, 0, a)
        rr = R+.02
        disk("Glass", (rr*math.sin(a), -rr*math.cos(a), z), radius+.004, .005, cabin_glass, (math.pi/2, 0, a), 32)
        for i in range(8):
            b = i*math.tau/8
            ca, sa = math.cos(a), math.sin(a)
            rb = radius+.026
            r = R-.079
            x = r*sa + rb*math.cos(b)*ca
            y = -r*ca + rb*math.cos(b)*sa
            disk("Rim bolt", (x, y, z+rb*math.sin(b)), .007,.009,edge,(math.pi/2,0,a),6)
    window(0, .16, .074, .03)
    for a in (math.pi/2, -math.pi/2):
        window(a, .06, .118, .04)
        for side in (-1,1):
            b=a+side*.63
            arc("Padded post",b-.12,b+.12,-.125,.246,.546,.546,.03,cabin_pad)
        panel("Port ID",(.49*math.sin(a),0,.275),(.235,.05,.046),graphite,.008).rotation_euler.z = a
        legend("PORT   /   01" if a>0 else "STBD   /   02",(.463*math.sin(a),0,.275),.022,a)
        # Grab handles on both sides of each porthole.
        for d in (-.42, .42):
            b = a + d
            r = R-.06
            panel("Grab handle", (r*math.sin(b), -r*math.cos(b), .06), (.024, .024, .3), orange, .01)
            for z in (-.06, .18):
                rr = R-.03
                p = panel("Handle standoff", (rr*math.sin(b), -rr*math.cos(b), z), (.02, .05, .02), metal, .005)
                p.rotation_euler.z = b
        # Padding below and above the porthole band.
        arc("Wall pad", a-.75, a+.75, -.4, -.14, R-.022, R-.022, .035, cabin_pad, 10)
        arc("Wall pad", a-.75, a+.75, .26, .41, R-.022, R-.022, .035, cabin_pad, 10)
    arc("Wall pad", 2.35, 3.93, -.4, .41, R-.022, R-.022, .04, cabin_pad, 12)
    # Floor and ceiling transfer hatches.
    for sign in (-1, 1):
        disk("Transfer hatch", (0, 0, sign*.57), .295, .03, graphite, vertices=40)
        ring("Hatch seal", sign*.55, .282, .012, copper)
        handwheel(sign*.55, .12, sign > 0)
    disk("Floor grate", (0, 0, -.435), .5, .012, rubber, vertices=32)
    # Seat facing the hatch, small life-support panel, ceiling lamps.
    crew_seat(.32, -.3, .38)
    a = 2.55
    arc("Life support panel", a-.22, a+.22, -.06, .16, R-.03, R-.03, .02, graphite, 6)
    for i, mat in enumerate((led_green, led_green, led_amber, led_red)):
        b = a - .15 + i*.1
        r = R-.045
        ball("Status LED", (r*math.sin(b), -r*math.cos(b), .1), (.008,)*3, mat)
        disk("Switch boot", (r*math.sin(b), -r*math.cos(b), .0), .01, .02, metal, (math.pi/2, 0, b), 12)
    for x in (-.28, .28):
        disk("Lamp housing", (x, .05, .42), .05, .03, graphite, vertices=20)
        disk("Lamp", (x, .05, .403), .038, .008, lamp_warm, vertices=20)


builders = {
    "capsule": capsule, "tank": tank, "engine": engine, "booster": booster, "fairing": fairing, "pip": pip,
    "heavy": heavy, "wide": wide, "adapter": adapter, "chute": chute,
    "ring": lambda: separator(.68,.22), "wide_ring": lambda: separator(1.05,.26),
    "brace": lambda: coupling(False), "ejector": lambda: coupling(True),
    "fin": lambda: stabilizer(.32,.85), "wing": lambda: stabilizer(.52,1.45),
    "shield": shield, "lamp": lamp, "passenger": passenger,
    "capsule_interior": capsule_interior, "passenger_interior": passenger_interior,
}
import sys
bpy.context.preferences.filepaths.save_version = 0
if __name__ != "hardware_library":
    if "--stations-only" in sys.argv:
        stations()
        raise SystemExit(0)
    if "--only" in sys.argv:
        # Build one part model without touching the other exports or workshop.blend.
        name = sys.argv[sys.argv.index("--only") + 1]
        export(name, builders[name])
        bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE / f"{name}.blend"))
        raise SystemExit(0)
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
