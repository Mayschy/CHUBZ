"""Blender -b -P tools/build_titan.py. Reuse the workshop material and batching library."""
from pathlib import Path
import runpy
import sys
from mathutils import Matrix

globals().update(runpy.run_path(str(Path(__file__).with_name("build_models.py")), run_name="hardware_library"))
bpy.context.preferences.filepaths.save_version = 0


def belt(z, r, color):
    tube("Insulator", z, r-.03, r-.03, .17, graphite)
    radial("Lock dogs", 32, r-.024, z, (.113,.045,.134), color)
    for dz in (-.085,.085):
        ring("Wire bead", z+dz, r-.045, .016, metal)


def transition(fuel):
    h, base, neck = (.75,1.55,1.05) if fuel else (.4,1.05,.68)
    dock(.0-h+.05,base)
    dock(h-.05,neck)
    tube("Cone",0,base-.034,neck-.034,2*h-.12,enamel if fuel else graphite)
    for i in range(16):
        a = i*math.tau/16
        arc("Gore",a-.163,a+.163,-h+.123,h-.123,base-.067,neck+.012,.033,
            teal if i%4==0 else paint if fuel else enamel)
    for sign,r in [(-1,base),(1,neck)]:
        ring("Weld",sign*(h-.128),r-(.061 if sign<0 else .002),.026,copper)
    if fuel:
        tube("Fuel stripe",-.36,1.429,1.386,.12,orange)
        radial("Feed outlets",8,1.39,-.49,(.16,.19,.15),graphite)


def reservoir():
    tube("Core",0,1.47,1.47,2.9,enamel)
    for side in (-1,1):
        dock(side*1.45,1.55)
        belt(side*1.28,1.54,paint)
        tube("Band",side*1.056,1.49,1.49,.18,teal)
        ring("Pinstripe",side*.91,1.476,.016,orange)
        for x in (-.34,.34):
            tube("Fill line",0,.038,.038,2.43,copper,x,1.45*side)
            for z in (-.87,0,.87):
                tube("Coupling",z,.055,.055,.083,metal,x,1.45*side)
        panel("Instrument case",(0,1.47*side,0),(.46,.13,1.22),graphite,.055)
        for i in range(10):
            panel("Sight gauge",(0,1.536*side,.091*i-.4),(.28,.023,.052),
                  orange if i<2 else screen_glow)
    radial("Seam",12,1.47,0,(.029,.018,1.78),paint,math.pi/12)


def split():
    shell("Shear belt",[(-.15,1.32),(-.15,1.46),(.15,1.46),(.15,1.32),(-.15,1.32)],graphite)
    for s in (-1,1):
        z = s*.128
        shell("Retainer",[(z-.032,1.31),(z-.032,1.55),(z+.032,1.55),(z+.032,1.31),(z-.032,1.31)],metal)
        ring("Live wire",s*.061,1.475,.018,copper)
    radial("Cartridge",24,1.5,0,(.26,.092,.183),orange)
    radial("Charge",24,1.541,0,(.095,.03,.105),graphite)
    radial("Latch",24,1.495,0,(.052,.07,.17),paint,math.pi/24)


def bulwark():
    """H-3: a dished shield for the 3.1 m family, tiled like the H-1 but in separate bricks."""
    def dish(r):
        return -.155+.20*(r/1.5)**2.6
    shell("Backing",[(dish(r),r) for r in (0,.3,.62,.95,1.25,1.5)]+[(.1,1.5),(.1,1.2)],graphite)
    tube("Nose brick",dish(.13)-.008,.255,.262,.03,ceramic)
    rows = [(.285,.60,8),(.625,.92,14),(.945,1.21,20),(1.235,1.475,26)]
    for k,(a,b,count) in enumerate(rows):
        step = math.tau/count
        for i in range(count):
            at = (i+.5*(k%2))*step
            arc("Brick",at-step/2+.011/b,at+step/2-.011/b,dish(a)-.012,dish(b)-.012,a,b,.026,ceramic,6)
    dock(.13,1.55)
    ring("Seal",.065,1.515,.026,copper)
    radial("Clamp",24,1.505,.045,(.13,.075,.115),orange)
    radial("Clamp bolt",24,1.545,.045,(.05,.02,.05),steel)
    radial("Thermal anchor",24,1.5,.03,(.07,.06,.09),paint,math.pi/24)


def cyclone():
    dock(.85,1.55)
    tube("Thrust frame",.68,1.38,1.52,.25,graphite)
    radial("Truss",32,1.433,.67,(.084,.146,.204),paint)
    ring("Manifold",.531,1.31,.052,copper)
    for i in range(12):
        a = math.tau*i/12
        x,y = 1.24*math.cos(a),1.24*math.sin(a)
        tube("Turbopump",.34,.079,.095,.34,metal,x,y)
        ring("Valve",.213,.083,.018,orange,x,y)
        tube("Return",.36,.033,.033,.36,copper,x*1.093,y*1.093)
    for x in (-.57,.57):
        for y in (-.57,.57):
            tube("Chamber",.309,.212,.375,.51,steel,x,y)
            for z in (.21,.28,.35,.42):
                ring("Coil",z,.188+z*.32,.029,copper,x,y)
            profile = [(-.86,.52),(-.74,.51),(-.59,.48),(-.43,.433),(-.27,.36),(-.1,.25),(.064,.18),(.135,.19)]
            for name,rows,mat in [("Bell",profile,steel),("Inner liner",[(z,r-.036) for z,r in reversed(profile)],ceramic)]:
                obj = shell(name,rows,mat)
                obj.location.x, obj.location.y = x,y
            for z,r in profile:
                ring("Cooling rib",z,r,.016,metal,x,y)
                ring("Thermal lining",z,r-.04,.009,graphite,x,y)
            ring("Nozzle lip",-.86,.502,.037,edge,x,y)
            tube("Distributor",.058,.18,.18,.035,graphite,x,y)
            for r in (.06,.116,.16):
                ring("Injector",.035,r,.011,copper,x,y)


def vista(inside):
    hull = wall("Pressure shell",[(-.92,.927),(.92,.927)],.065,cabin_liner if inside else enamel)
    angles = [s*a for s in (-1,1) for a in (.96,math.pi/2,math.pi-.96)]
    cut([hull],[radial_cutter(a,.117,.258,.72,1.23) for a in angles])
    for a in angles:
        def point(r,z=.117):
            return (r*math.sin(a),-r*math.cos(a),z)
        rot = (math.pi/2,0,a)
        disk("Glazing",point(.955),.259,.012,cabin_glass if inside else window,rot,48)
        for r,w,th,mat in [(.929,.268,.039,graphite),(.947,.263,.014,copper),(.9,.26,.014,paint)] if inside else [
                (.974,.269,.044,graphite),(.997,.264,.021,metal),(.999,.245,.01,teal)]:
            obj = ring("Storm seal",.117,w,th,mat,*point(r)[:2])
            obj.rotation_euler = rot
        for i in range(8):
            b = i*math.pi/4
            x,y,z = point(.89 if inside else 1.009)
            d = .284*math.cos(b)
            disk("Frame stud",(x+d*math.cos(a),y+d*math.sin(a),z+.284*math.sin(b)),.012,.011,edge,rot,6)
    if not inside:
        for s in (-1,1):
            dock(.95*s,1.05)
            belt(.802*s,1.035,teal)
            ring("Trim",s*.668,.99,.018,orange)
            panel("Hatch seal",(0,s*.967,0),(.87,.133,1.21),graphite,.064)
            panel("Door",(0,s*1.008,0),(.78,.089,1.12),paint,.041)
            panel("Inset",(0,s*1.052,.164),(.55,.029,.41),teal,.014)
            legend("C - 04",(0,s*1.071,.16),.14,0 if s==1 else math.pi)
            panel("Handle",(0,s*1.061,-.269),(.41,.058,.056),orange)
        radial("Sill",24,.992,-.455,(.193,.046,.09),teal)
        return
    tube("Deck",-.644,.952,.952,.1,polymer)
    tube("Service ceiling",.723,.953,.953,.104,paint)
    for s in (-1,1):
        for i in range(6):
            a = math.tau*i/6
            arc("Overhead bin",a-.5,a+.5,.493,.675,.881,.747,.082,enamel)
            arc("Bin latch",a-.098,a+.098,.545,.579,.777,.75,.023,graphite)
        ring("Light strip",s*.461,.892,.016,lamp_warm if s>0 else screen_glow)
        for i in range(9):
            a = i*math.pi/9*s
            arc("Kick panel",a-.163,a+.163,-.59,-.267,.84,.9,.049,cabin_pad)
        panel("Floor guide",(.29*s,0,-.588),(.024,1.43,.012),orange)
    for r,mat in [(.52,graphite),(.422,lamp_warm),(.29,teal),(.22,metal)]:
        ring("Overhead",.64,r,.028,mat)
    for i in range(9):
        panel("Grate",(0,(i-4)*.048,.659),(.34,.02,.031),graphite)
    for s in (-1,1):
        before = set(bpy.data.objects)
        crew_seat(.761,-.322,.539)
        panel("Headrest",(0,.772,.21),(.52,.14,.342),cabin_pad,.059)
        panel("Bulkhead",(0,.842,.022),(.68,.079,.926),graphite,.036)
        panel("ID panel",(0,.777,.41),(.56,.046,.095),teal)
        legend("VISTA    /    0"+("1" if s==1 else "2"),(0,.751,.41),.055,math.pi)
        for side in (-1,1):
            x = .315*side
            panel("Arm rest",(x,.534,-.094),(.081,.383,.082),polymer)
            for i,mat in enumerate((led_green,led_amber,orange)):
                panel("Switch",(x,.403+.06*i,-.048),(.038,.03,.026),mat,.007)
            panel("Grab rail",(side*.447,.586,.099),(.036,.036,.41),orange)
            for z in (-.107,.306):
                panel("Support",(side*.447,.658,z),(.047,.163,.046),metal)
        if s<0:
            for obj in set(bpy.data.objects)-before:
                obj.matrix_world = Matrix.Rotation(math.pi,4,"Z") @ obj.matrix_world


for name,build in [("quad",cyclone),("titan",reservoir),("taper",lambda:transition(True)),
                   ("collar",lambda:transition(False)),("titan_ring",split),("titan_shield",bulwark),
                   ("lounge",lambda:vista(False)),("lounge_interior",lambda:vista(True))]:
    if "--" not in sys.argv or name in sys.argv[sys.argv.index("--")+1:]:
        export(name,build)
