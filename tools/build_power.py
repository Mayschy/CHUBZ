"""Blender -b --factory-startup -P tools/build_power.py"""
from pathlib import Path
import runpy

globals().update(runpy.run_path(str(Path(__file__).with_name("build_models.py")), run_name="hardware_library"))
cell = material("Cobalt silicon", (.027,.063,.24), .42,.21)
ice = material("Charge indicator", (.08,.85,.85), .1,.18)

def battery():
    tube("Core",0,.64,.64,.78,graphite)
    for s in (-1,1):
        dock(s*.375,.69)
        ring("Bus",s*.292,.65,.022,copper)
    for i in range(12):
        a=i*math.tau/12
        arc("Cassette",a-.233,a+.233,-.26,.26,.629,.629,.04,enamel if i%3 else teal)
        for j in range(5):
            z=-.16+.08*j
            if i%3:
                arc("Cooling",a-.145,a+.145,z,z+.034,.664,.664,.009,graphite)
            else:
                arc("Meter",a-.12,a+.12,z,z+.053,.664,.664,.012,ice if j<4 else graphite)
    radial("Lock",12,.66,.29,(.065,.044,.077),orange)

def drogue():
    panel("Rail",(-.11,0,0),(.09,.4,.54),graphite,.025)
    panel("Case",(0,0,0),(.24,.38,.49),orange,.055)
    panel("Release",(.121,0,0),(.048,.32,.4),enamel,.022)
    for s in (-1,1):
        panel("Webbing",(.06,s*.112,0),(.19,.035,.49),graphite,.012)
        panel("Latch",(.155,s*.112,.043),(.022,.06,.073),metal,.008)
    for j in range(3):
        panel("Signal",(.15,0,-.08+j*.08),(.012,.124,.038),orange,.004)

def solar():
    panel("Cradle",(-.076,0,0),(.14,.43,.78),graphite,.026)
    panel("Actuator",(.018,0,0),(.09,.395,.72),enamel,.02)
    for s in (-1,1):
        panel("Hinge",(.082,0,s*.341),(.138,.448,.066),orange,.016)
    panel("Collector",(.086,0,0),(.065,.388,.601),cell,.014)
    for i in range(6):
        panel("Contact",(.121,0,i*.09-.225),(.008,.376,.009),metal,.002)

def leaf():
    panel("Frame",(0,0,0),(.76,.434,.036),metal,.009)
    for i in range(6):
        for j in range(3):
            x,y=i*.122-.305,j*.136-.136
            panel("Silicon",(x,y,0),(.116,.13,.048),cell,.006)
            panel("Bus",(x,y,0),(.004,.127,.05),copper,.001)
    for s in (-1,1):
        panel("Pivot",(s*.376,0,0),(.035,.46,.046),orange,.009)

for build in (battery,drogue,solar,leaf):
    export(build.__name__,build)
