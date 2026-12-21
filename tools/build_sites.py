"""Build the two CHUBZ sites. Metres, Blender Z up, +Y faces inland."""
from pathlib import Path
from math import sin, cos, pi, tau
from random import Random
import bpy, sys
from mathutils import Vector, Matrix

ROOT = Path(__file__).resolve().parents[1] / 'assets'
bpy.ops.wm.read_factory_settings(use_empty=True)
rng = Random(933)
materials = {}

def surface(name, rgb, rough=.54, metal=.05):
    mat = bpy.data.materials.new(name)
    color = tuple((channel / 255)**2.2 for channel in bytes.fromhex(rgb)) + (1,)
    mat.diffuse_color = color
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get('Principled BSDF')
    shader.inputs['Base Color'].default_value = color
    shader.inputs['Metallic'].default_value = metal
    shader.inputs['Roughness'].default_value = rough
    materials[name] = mat
    return name

steel = surface('Steel', '344754', .36, .51)
alloy = surface('Alloy', '95a7ae', .37, .68)
ivory = surface('Enamel','e5e3d8', .39,.23)
wall = surface('Cladding','81949a')
dark = surface('Rubber','192934')
amber = surface('Safety','ffad38',.43,.2)
red = surface('Rescue','d65531')
teal = surface('Lagoon','167880')
glass = surface('Tint','236479',.16,.5)
lamp = surface('BeaconStrip','fff1cd')
window = surface('BeaconWindow','76bccb')
signal = surface('BeaconAmber','ff9736')
floor = surface('Floor','61707a',.42,.09)
concrete = surface('Precast','9a9e99',.76)
asphalt = surface('Tarmac','464e55',.79)
grass = surface('Hills','627f53',.91)
pine = surface('Forest','446456',.98)
slate = surface('Ridge','70858d',.87)
snow = surface('Summit','cdd2c8',.8)
batches = {}

def geometry(mat, verts, faces):
    points, polys = batches.setdefault(mat, ([], []))
    start = len(points)
    points.extend(verts)
    polys.extend(tuple(start+i for i in face) for face in faces)

def box(mat, pos, size, angle=0):
    rotation = Matrix.Rotation(angle,3,'Z')
    pts = [Vector(pos)+rotation@Vector((x*size[0]/2,y*size[1]/2,z*size[2]/2))
           for z in (-1,1) for x,y in [(-1,-1),(1,-1),(1,1),(-1,1)]]
    geometry(mat, pts, [(3,2,1,0),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)])

def rod(mat, p, q, radius, sides=8, end=None):
    line = Vector(q)-Vector(p)
    transform = line.to_track_quat('Z','Y')
    pts = [Vector(center)+transform@Vector((r*cos(tau*i/sides),r*sin(tau*i/sides),0))
           for center,r in [(p,radius),(q,end if end is not None else radius)] for i in range(sides)]
    faces = [tuple(reversed(range(sides))), tuple(range(sides,2*sides))]
    faces.extend((i,(i+1)%sides,(i+1)%sides+sides,i+sides) for i in range(sides))
    geometry(mat,pts,faces)

def disk(mat,x,y,z,r,h):
    rod(mat,(x,y,z),(x,y,z+h),r,64)

def stripe(mat,r,w,z,segments=96,skip=0):
    for i in range(segments):
        if skip and i%skip == 0:
            continue
        a = tau*i/segments
        box(mat,(cos(a)*r,sin(a)*r,z),(w,tau*r/segments+.003,.001),a)

def finish(site):
    collection = bpy.data.collections.new(site)
    bpy.context.scene.collection.children.link(collection)
    bpy.ops.object.select_all(action='DESELECT')
    for name,(verts,faces) in batches.items():
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(verts,[],faces)
        mesh.materials.append(materials[name])
        obj = bpy.data.objects.new(name,mesh)
        collection.objects.link(obj)
        obj.select_set(True)
        if name in (amber,steel,teal,ivory):
            bevel = obj.modifiers.new('Rolled edges','BEVEL')
            bevel.width = .012
            bevel.segments = 1
            bevel.use_clamp_overlap = False
            bevel.harden_normals = True
    bpy.ops.export_scene.gltf(filepath=str(ROOT/'models'/f'{site}.glb'),use_selection=True,
                              export_apply=True,export_yup=True)
    batches.clear()
    return collection

def door(x,y):
    box(steel,(x,y,1.3),(1.6,.18,2.6))
    box(teal,(x,y-.1,1.23),(1.34,.08,2.46))
    box(glass,(x,y-.15,1.83),(.78,.02,.4))
    box(lamp,(x,y-.19,2.74),(1.25,.18,.1))
    box(alloy,(x+.43,y-.16,1.1),(.29,.06,.05))

def hangar():
    for x in range(-14,16,4):
        for y in range(-14,16,4):
            box(floor,(x,y,-.074),(3.981,3.981,.156))
    disk(steel,0,0,.005,3.84,.002)
    disk(alloy,0,0,.007,3.57,.002)
    disk(floor,0,0,.009,3.49,.002)
    stripe(amber,3.72,.085,.011,96,6)
    stripe(ivory,2.36,.046,.013)
    for i in range(16):
        a = tau*i/16
        box(dark,(3.63*cos(a),3.63*sin(a),.012),(.38,.095,.002),a)
    for side in (-1,1):
        for x in (4.72,5.04):
            box(amber,(side*x,0,.007),(.072,31,.004))
        for y in range(-14,16,2):
            box(steel,(side*7.6,y,.007),(.38,1.93,.003))
            for i in range(9):
                box(alloy,(side*7.6,y+i*.2-.8,.009),(.34,.056,.003))
        for z in (2,18.3):
            box(wall,(16*side,0,z),(.32,32,5.5))
            box(wall,(0,16*side,z),(32,.32,5.5))
        for z in (4.6,8.35,12.1,15.7):
            box(steel,(side*16,0,z),(.4,32,.14))
            box(steel,(0,side*16,z),(32,.4,.14))
        for i in range(-16,17,2):
            box(steel,(16*side,i,10),(.18,.09,11))
            box(steel,(i,16*side,10),(.09,.18,11))
        for i in range(-16,17,8):
            box(steel,(15.46*side,i,10.5),(.74,.52,21))
            box(alloy,(15.04*side,i,10.5),(.12,.95,21))
            box(steel,(i,15.6*side,10.5),(.44,.67,21))
            box(amber,(14.94*side,i,1.2),(.12,1,2.4))
            rod(steel,(15*side,i,14),(10*side,i,20),.26)
            if side > 0:
                box(steel,(0,i,20.4),(32,.48,.56))
                box(steel,(0,i,18.85),(32,.32,.28))
                for x in range(-16,16,2):
                    rod(alloy,(x,i,19),(x+1,i,20.22),.09)
                    rod(alloy,(x+1,i,20.22),(x+2,i,19),.09)
            for x in [6,12]:
                box(dark,(x*side,i,18.5),(3,.68,.26))
                box(lamp,(x*side,i,18.34),(2.8,.52,.09))
        box(steel,(side*14,0,21),(4,32,.25))
        for y in range(-14,16,4):
            box(steel,(side*7.5,y,21),(9,.14,.24))
        for x in range(4,12,2):
            box(alloy,(x*side,0,21),(.13,32,.18))
        box(teal,(side*15.78,0,1.13),(.23,32,2.26))
        box(teal,(0,side*15.78,1.13),(32,.23,2.26))
        box(amber,(side*15.64,0,2.3),(.06,32,.1))
        box(steel,(side*14,0,4.14),(2.3,32,.33))
        for z in (4.85,5.4):
            box(amber,(side*12.98,0,z),(.055,32,.055))
        for i in range(-15,16,2):
            box(amber,(side*12.98,i,4.87),(.055,.055,1.12))
            box(lamp,(side*13.12,i,3.91),(.27,1.48,.08))
        for x in (13.7,14.4):
            rod(amber,(x*side,3,0),(x*side,3,5.22),.047)
        for i in range(16):
            rod(alloy,(13.7*side,3,i*.28+.18),(14.4*side,3,i*.28+.18),.038)
        for z in (2.9,3.25,3.54):
            rod(alloy if z!=3.25 else red,(15*side,-16,z),(15*side,16,z),.088)
        for i in range(4):
            x = side*(8.4+i*.99)
            box(steel,(x,14.6,1.04),(.97,.88,2.08))
            box(ivory,(x,14.14,1.06),(.9,.06,1.94))
            box(dark,(x+.32,14.07,1.04),(.067,.07,.39))
            for z in (.4,.49,.58):
                box(steel,(x,14.09,z),(.49,.04,.027))
        for x,y in [(10,6),(8,9),(11,-6)]:
            x *= side
            box(red,(x,y,.6),(1.51,.85,.85))
            for i in range(5):
                box(steel,(x,y-.436,.34+i*.137),(1.31,.04,.052))
            box(alloy,(x,y,1.05),(1.6,.92,.07))
            for dx in (-.6,.6):
                rod(dark,(x+dx,y-.39,.14),(x+dx,y+.39,.14),.138)
        door(6.6*side,15.5)
        for y in (14.1,14.7):
            rod(steel,(side*4,y,15),(side*4,y,9),.041)
        box(amber,(4*side,14.4,8.85),(.95,.88,.44))
        box(steel,(4*side,14.4,8.38),(.14,.14,.54))
    box(wall,(0,0,21),(6,32,.25))
    box(amber,(0,14.4,15.8),(31,1.3,1.02))
    for i in range(34):
        box(steel,(0,15.4,.22+i*.438),(10.8,.23,.43))
        box(wall,(0,15.25,.22+i*.438),(10.64,.12,.366))
    for x in (-5.58,5.58):
        box(steel,(x,15,7.53),(.47,.67,15.06))
        box(lamp,(x,14.64,7.53),(.09,.06,14.8))
    box(dark,(0,15.13,1.2),(.11,.29,2.4))
    for i in range(-5,6):
        box(amber,(i,15.092,.27),(.63,.09,.19))

range_only = "--range-only" in sys.argv
if not range_only:
    hangar()
    hall = finish("hall")
def spaceport():
    for radius,level,material in [(13,.004,concrete),(8,.006,steel),(6,.008,alloy),(5.85,.01,asphalt),(2,.012,dark)]:
        disk(material,0,0,level,radius,.001)
    stripe(ivory,7.63,.19,.01)
    stripe(amber,5.25,.25,.013,96,4)
    stripe(amber,2.4,.09,.014)
    for i in range(16):
        a = i*tau/16
        box(lamp,(cos(a)*8.5,sin(a)*8.5,.018),(.16,.52,.025),a)
    box(asphalt,(0,49,.001),(8,76,.003))
    box(asphalt,(0,42,.001),(160,7,.002))
    box(asphalt,(-48,47,.001),(9,17,.002))
    for i in range(-19,20):
        if abs(i)>1:
            box(ivory,(i*4,42,.004),(2,.11,.002))
    for y in range(15,84,5):
        box(ivory,(0,y,.005),(.14,2,.002))
    for side in (-1,1):
        for y in [-10,10]:
            x = side*11
            rod(steel,(x,y,0),(x,y,8),.16)
            box(steel,(x,y,8.2),(1.72,.41,.91))
            for i in [-.52,0,.52]:
                box(lamp,(x+i,y,8.2),(.46,.43,.65))
        for i in range(10):
            x = side*13.8
            box(alloy,(x,i*2-9,.56),(.07,.08,1.12))
            for z in (.54,1.1):
                box(amber,(x,i*2-9,z),(.054,2,.057))
        box(concrete,(side*19,24,.002),(2,30,.003))
        for i in range(4):
            x,y = side*(25+i*14),26
            box(ivory,(x,y,3),(12,14,6))
            box(teal,(x,y,4.35),(12.15,14.12,1.4))
            box(steel,(x,y,6.1),(12.4,14.4,.3))
            box(steel,(x-2,y-7.03,1.8),(5,.12,3.6))
            door(x+3,y-7.13)
            for j in range(7):
                box(window,(x+j*1.6-4.8,y-7.11,4.4),(1.41,.1,.97))
        for i in range(3):
            x = side*(29+7*i)
            disk(ivory,x,57,0,3,11)
            disk(teal,x,57,8.4,3.05,.78)
            rod(alloy,(x,57,11),(x,57,12),3,32,.8)
    for x in (-11,-9):
        for y in (4,6):
            box(red,(x,y,10),( .23,.23,20))
            for i in range(5):
                z = i*4
                rod(ivory,(x,4,z),(x,6,z+4),.088)
                rod(red,(-11,y,z),(-9,y,z+4),.096)
    for z in range(4,21,4):
        box(steel,(-10,5,z),(3.1,3.1,.22))
        box(lamp,(-10,3.41,z),(2.8,.14,.12))
        for x in (-11.46,-8.54):
            box(amber,(x,5,z+.9),(.055,3,.055))
            for y in (3.55,5,6.45):
                box(amber,(x,y,z+.45),(.055,.055,.9))
    rod(alloy,(-10,5,20),(-10,5,25),.1)
    disk(signal,-10,5,25,.22,.38)
    box(wall,(-48,68,10.5),(32,32,21))
    box(steel,(-48,68,21.2),(33,33,.52))
    box(teal,(-48,68,1.2),(32.4,32.4,2.4))
    for x in range(-63,-32,2):
        for z in (6,10,14):
            # Both facades have the same sixteen bays. The east wall spans Y=52..84.
            y = x+116
            if abs(x+48)>6:
                box(steel,(x,51.936,z),(1.91,.132,3.76))
                box(window,(x,51.856,z),(1.72,.05,3.55))
                box(alloy,(x,51.809,z),(1.8,.075,.105))
            box(steel,(-31.94,y,z),(.138,1.91,3.76))
            box(window,(-31.85,y,z),(.062,1.72,3.55))
            box(alloy,(-31.8,y,z),(.075,1.8,.105))
    for z in (4,16):
        box(teal,(-31.89,68,z),(.27,32,.21))
        box(teal,(-48,51.87,z),(32,.27,.21))
    for x in (-54,-42):
        box(steel,(x,51.6,7.88),(.53,.87,15.76))
        for z in (2,7,12):
            box(lamp,(x,51.14,z),(.23,.09,1.48))
    for x in (-63,-33):
        disk(signal,x,53,21.46,.17,.35)
    box(steel,(-48,51.42,7.65),(11.3,.52,15.3))
    for i in range(30):
        box(wall,(-48,51.12,i*.5+.25),(10.6,.24,.46))
    box(amber,(-48,51.22,15.8),(12,.48,.86))
    for layer,(dist,height,mat) in enumerate([(195,22,grass),(315,48,pine),(480,85,slate)]):
        for i in range(45):
            a = tau*i/45
            d = dist*rng.uniform(.85,1.1)
            x,y = cos(a)*d,sin(a)*d
            h = height*rng.uniform(.34,1.4)
            r = dist*rng.uniform(.23,.41)
            rod(mat,(x,y,-3),(x+9,y,h*.84),r,13,r*.26)
            rod(snow if h>90 else mat,(x+9,y,h*.84),(x+12,y,h),r*.26,13,r*.046)

spaceport()
site = finish("range")
if not range_only:
    for obj in hall.objects:
        obj.location.x += 115
    bpy.ops.wm.save_as_mainfile(filepath=str(ROOT/'source'/'site.blend'))
