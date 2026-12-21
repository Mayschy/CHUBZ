"""Blender -b --factory-startup -P tools/build_horizon.py"""
from pathlib import Path
import runpy
from mathutils import Matrix

globals().update(runpy.run_path(str(Path(__file__).with_name("build_models.py")), run_name="hardware_library"))

def shoulder():
    dock(-.85,1.55)
    dock(.85,.69)
    tube("Tank",0,1.512,.655,1.72,graphite)
    for i in range(24):
        a=i*math.tau/24
        arc("Gore",a-.124,a+.124,-.805,.802,1.477,.68,.032,teal if i%6==0 else enamel)
    for z in (-.71,.66):
        ring("Weld",z,1.11-z*.5,.025,copper)
    radial("Anchor",24,1.48,-.77,(.109,.054,.096),metal)

def horizon(inside):
    liner=wall("Pressure shell",[(-1.83,1.403),(1.83,1.403)],.082,cabin_liner if inside else enamel)
    angles=[a*math.pi/180 for a in (55,90,125,235,270,305)]
    cut([liner],[radial_cutter(a,-.84,.364,1.12,1.74) for a in angles])
    for a in angles:
        def pt(r): return (r*math.sin(a),-r*math.cos(a),-.84)
        rot=(math.pi/2,0,a)
        disk("Glazing",pt(1.425),.37,.011,cabin_glass if inside else window,rot,48)
        for r,w,t,m in ([(1.365,.371,.038,graphite),(1.339,.364,.014,orange)] if inside else [(1.469,.37,.045,graphite),(1.494,.37,.02,metal)]):
            rim=ring("Storm seal",-.84,w,t,m,*pt(r)[:2])
            rim.rotation_euler=rot
    if not inside:
        for s in (-1,1):
            dock(s*1.85,1.55)
            radial("Latch",32,1.49,s*1.69,(.14,.075,.13),metal)
            ring("Piping",1.56*s,1.485,.027,orange)
        tube("Belt",.39,1.498,1.498,.52,teal)
        for s in (-1,1):
            panel("Hatch",(0,s*1.45,-.66),(.77,.15,1.37),graphite,.055)
            panel("Lock",(0,s*1.52,-.66),(.64,.048,1.19),paint,.024)
            panel("Handle",(0,s*1.55,-.68),(.34,.038,.06),orange)
            legend("HORIZON   /   08",(0,s*1.506,.38),.139,0 if s==1 else math.pi)
        radial("Spine",20,1.483,1.13,(.042,.029,.78),metal)
        return
    tube("Deck",-1.62,1.43,1.43,.1,polymer)
    tube("Cap",1.59,1.43,1.43,.1,enamel)
    for r in (.57,1.21):
        ring("Floor track",-1.568,r,.01,metal)
    for i in range(16):
        a=i*math.tau/16
        arc("Rib",a-.016,a+.016,-.3,1.49,1.36,1.36,.043,paint)
        arc("Upper pad",a-.172,a+.172,.57,1.34,1.369,1.27,.05,cabin_pad)
        arc("Guide",a-.158,a+.158,-1.55,-1.38,1.345,1.38,.043,teal)
    for z in (-1.46,-.25,1.38):
        ring("Light band",z,1.346,.015,screen_glow if z<0 else lamp_warm)
    for r in (.38,.51,.89):
        ring("Ceiling",1.51,r,.027,lamp_warm if r!=.51 else metal)
    for s in (-1,1):
        before=set(bpy.data.objects)
        crew_seat(1.23,-1.35,.55)
        panel("Seat base",(0,1.07,-1.46),(.48,.36,.21),graphite)
        panel("Headrest",(0,1.23,-.81),(.56,.105,.29),cabin_pad,.04)
        if s<0:
            for obj in set(bpy.data.objects)-before:
                obj.matrix_world=Matrix.Rotation(math.pi,4,"Z")@obj.matrix_world
    # Monitor faces the centre from the +X bulkhead.
    panel("Display frame",(1.264,0,-.085),(.1,.98,.593),graphite,.032)
    panel("Display",(1.21,0,-.085),(.018,.915,.532),polymer)
    for i in range(8):
        panel("Meter",(1.195,.35-i*.099,-.22+.023*i),(.015,.056,.067+.024*i),orange if i>=6 else screen_glow)
    legend("HORIZON   /   08",(1.195,0,.108),.073,math.pi/2,0,screen_glow)
    panel("Desk",(1.018,0,-1.097),(.6,.81,.065),paint,.026)
    panel("Desk lip",(.722,0,-1.094),(.024,.781,.047),teal)
    tube("Stand",-1.36,.079,.053,.44,metal,1.073)
    panel("Locker",(-1.133,0,-.928),(.365,.72,1.27),graphite,.036)
    for side in (-1,1):
        panel("Locker door",(-.94,side*.174,-.928),(.038,.331,1.227),paint)
        panel("Latch",(-.912,side*.062,-.96),(.032,.043,.19),orange)
        for i in range(4):
            panel("Vent",(-.917,side*.171,-.422-i*.03),(.012,.19,.014),graphite)

export("horizon",lambda:horizon(False))
export("horizon_interior",lambda:horizon(True))
export("shoulder",shoulder)
