"""Run from Blender with -b -P tools/build_hardware.py. All units in metres."""
from pathlib import Path
import math
import bpy
import sys
import runpy

# Use the same materials, UV mapping and bevels as the other workshop parts.
source = Path(__file__).with_name("build_models.py")
globals().update(runpy.run_path(str(source), run_name="hardware_library"))
bpy.context.preferences.filepaths.save_version = 0


def axle(x,z,y,length,r,mat):
    obj = tube("Spindle",z,r,r,length,mat,x,y)
    obj.rotation_euler.x = math.pi/2
    return obj


def ladder():
    for side in (-1,1):
        y = side*.161
        panel("Extruded rail",(.054,y,0),(.049,.044,.93),enamel,.014)
        panel("Recess",(.079,y,0),(.006,.018,.69),graphite,.003)
        for k in (-1,1):
            z = k*.385
            panel("Hull seat",(-.067,y,z),(.036,.054,.127),graphite,.01)
            panel("Standoff",(-.003,y,z),(.118,.04,.063),metal,.014)
            panel("Rail stop",(.055,y,z),(.06,.054,.071),orange,.009)
            panel("Rubber tip",(.055,y,k*.446),(.052,.047,.033),polymer,.009)
            screw = tube("Retainer",z,.012,.012,.008,steel,.085,y)
            screw.rotation_euler.y = math.pi/2
    for i in range(-2,3):
        z = .188*i
        panel("Tread",(.05,0,z),(.052,.307,.027),metal,.009)
        for k in (-1,1):
            panel("Grip",(.05+k*.011,0,z+.014),(.009,.233,.006),rubber,.002)
            axle(.05,z,.145*k,.022,.028,graphite)
            axle(.05,z,.182*k,.011,.014,edge)
        panel("Toe line",(.076,0,z),(.006,.157,.012),orange if i in [-2,2] else graphite,.002)


def cover(big):
    # A two-piece interstage with an open centre. Ends seat inside the mating lip.
    r,base,top = (1.019,-.749,.655) if big else (.65,-.499,.358)
    shell("Insulation",[(base,r-.037),(base,r-.012),(top,r-.012),
          (top,r-.037),(base,r-.037)],graphite)
    shell("Rolled panels",[(base+.064,r-.019),(base+.077,r),
          (top-.077,r),(top-.064,r-.019)],enamel)
    for z in [base+.045,top-.045]:
        shell("Seam",[(z-.039,r-.017),(z-.031,r+.009),(z+.031,r+.009),
              (z+.039,r-.017)],metal)
        ring("Cable",z,r+.011,.007,copper)
    count = 12 if big else 8
    split = top-base-.168
    radial("Panel seam",count,r-.002,(base+top)/2,(.012,.013,split),graphite)
    radial("Cleat",count,r+.002,base+.126,(.056,.022,.078),steel)
    radial("Rivet",count,r+.016,base+.126,(.018,.008,.024),edge)
    if big:
        radial("Flute",48,r,top-.215,(.037,.031,.247),paint,math.pi/48)
        belt = base+.37
        shell("Safety belt",[(belt-.067,r+.004),(belt+.067,r+.004)],orange)
        radial("Inspection hatch",6,r,-.12,(.238,.043,.249),graphite,math.pi/12)
        radial("Plate",6,r+.022,-.12,(.203,.015,.208),paint,math.pi/12)
        for i in range(3):
            radial("Vent",6,r+.031,-.171+i*.048,(.153,.012,.026),polymer,math.pi/12)
    else:
        for z in [.156,.209]:
            shell("Index stripe",[(z-.017,r+.004),(z+.017,r+.004)],teal)
        radial("Hatch",4,r,-.117,(.205,.038,.251),graphite,math.pi/8)
        radial("Inset",4,r+.017,-.117,(.171,.018,.219),paint,math.pi/8)
        radial("Latch",4,r+.028,-.091,(.069,.017,.089),orange,math.pi/8)
        radial("Slot",4,r+.036,-.091,(.035,.007,.021),polymer,math.pi/8)


def mount():
    panel("Rail seat",(-.228,0,0),(.064,.294,.958),graphite,.025)
    panel("Isolation",(-.19,0,0),(.026,.234,.89),teal,.01)
    for side in [-1,1]:
        y = side*.148
        panel("Slide",(-.191,y,0),(.047,.031,.852),metal,.012)
        panel("Pivot bracket",(-.147,y,.349),(.19,.038,.213),enamel,.018)
        for z in [-.415,-.186,.06]:
            panel("Clamp",(-.174,y,z),(.066,.051,.056),orange,.012)
    axle(-.14,.35,0,.35,.077,steel)
    for side in [-1,1]:
        axle(-.14,.35,.173*side,.027,.059,orange)
        axle(-.14,.35,.188*side,.014,.033,graphite)


def thigh():
    for side in [-1,1]:
        y = side*.098
        panel("Upper link",(0,y,-.34),(.104,.045,.69),enamel,.022)
        panel("Flange",(0,y+side*.021,-.344),(.055,.014,.413),metal,.007)
        for i in range(3):
            panel("Index",(.052,y,-.132-i*.036),(.012,.042,.022),orange,.005)
        for z in [0,-.68]:
            axle(0,z,y,.053,.092,graphite)
            axle(0,z,y,.059,.073,metal)
    axle(0,-.68,0,.299,.061,steel)
    for side in [-1,1]:
        axle(0,-.68,.15*side,.026,.067,orange)
        axle(0,-.68,.164*side,.014,.041,graphite)
        axle(0,-.68,.173*side,.01,.019,edge)
    panel("Lateral web",(0,0,-.245),(.048,.179,.267),teal,.021)


def shin():
    tube("Damper",-.246,.064,.06,.432,graphite)
    tube("Painted barrel",-.225,.066,.066,.287,orange)
    for z in [-.091,-.36,-.437]:
        tube("Swage",z,.071,.071,.036,metal)
    for z in [-.16,-.19]:
        ring("Marking",z,.066,.005,polymer)
    tube("Seal",-.469,.046,.069,.038,rubber)


def telescoping(index):
    r = .052-index*.009
    tube("Slide",.269,r,r,.424,metal if index!=1 else steel)
    tube("Bearing",.070,r+.006,r+.006,.021,copper if index==0 else graphite)
    ring("Wiper",.057,r,.003,rubber)


def ram():
    tube("Piston",.258,.025,.025,.484,metal)
    tube("Ankle fork",.045,.057,.044,.087,graphite)
    tube("Retainer",.086,.049,.049,.033,copper)
    axle(0,0,0,.222,.047,graphite)


def foot():
    panel("Foot",(0,0,-.062),(.314,.354,.047),enamel,.021)
    for i in range(-2,3):
        panel("Tread",(i*.058,0,-.088),(.049,.332,.024),rubber,.007)
    for side in [-1,1]:
        y = side*.086
        panel("Bracket",(0,y,-.014),(.118,.035,.102),metal,.015)
        axle(0,0,y,.04,.053,steel)
        axle(0,0,side*.112,.019,.032,orange)
        for x in [-.113,.113]:
            tube("Pin",-.039,.016,.016,.014,edge,x,side*.131)


def leg():
    # Keep a separate editable collection per moving link. Batch only for export.
    outputs = []
    x = -.14+.68*math.sin(.1)
    z = .35-.68*math.cos(.1)
    a = x+.54*math.sin(2.75)
    b = z-.54*math.cos(2.75)
    for name,fn,px,pz,angle in [("Mount",mount,0,0,0),("Thigh",thigh,-.14,.35,.1),
            ("Shin",shin,x,z,2.75),("SlideA",lambda:telescoping(0),a,b,2.75),
            ("SlideB",lambda:telescoping(1),a,b,2.75),
            ("SlideC",lambda:telescoping(2),a,b,2.75),("Ram",ram,a,b,2.75),("Pad",foot,a,b,math.pi/2)]:
        before=set(bpy.data.objects)
        fn()
        pieces=set(bpy.data.objects)-before
        bpy.ops.object.select_all(action="DESELECT")
        for piece in pieces:
            piece.select_set(True)
        bpy.ops.object.duplicate()
        bpy.context.view_layer.objects.active = min(bpy.context.selected_objects,key=lambda o:o.name)
        bpy.ops.object.convert(target="MESH")
        bpy.ops.object.transform_apply(location=True,rotation=True,scale=True)
        bpy.ops.object.join()
        batch=bpy.context.object
        batch.name=name
        batch.location=(px,0,pz)
        batch.rotation_euler.y=-angle
        outputs.append(batch)
        pivot=bpy.data.objects.new("Bearing "+name,None)
        bpy.context.collection.objects.link(pivot)
        pivot.empty_display_size=.06
        pivot.location=batch.location
        pivot.rotation_euler=batch.rotation_euler
        for piece in pieces:
            piece.parent=pivot
    bpy.ops.object.select_all(action="DESELECT")
    for obj in outputs:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(MODELS/"leg.glb"),use_selection=True,export_apply=True)
    bpy.ops.object.delete(use_global=False)


for name,fn,offset in [("ladder",ladder,1),("engine_cover",lambda:cover(False),2),
                       ("heavy_cover",lambda:cover(True),4),("chute",chute,6)]:
    export(name,fn)
    for obj in bpy.data.collections[name].objects:
        obj.location.x += offset
leg()
bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE/"hardware.blend"))
