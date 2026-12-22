"""Blender -b --factory-startup -P tools/build_sunbook.py"""
from pathlib import Path
import runpy

globals().update(runpy.run_path(str(Path(__file__).with_name("build_models.py")), run_name="hardware_library"))
silicon = material("Midnight silicon", (.028,.091,.265), .28,.21)
blue = material("Sapphire silicon", (.038,.119,.325), .25,.18)
gold = material("Gold foil", (.86,.49,.109), .76,.24)

def sunframe():
    panel("Rail",(-.175,0,0),(.11,.46,1.52),graphite,.024)
    panel("Yoke",(-.127,0,0),(.07,1.18,1.63),enamel,.024)
    for s in (-1,1):
        panel("Guide",(.034,0,s*.827),(.385,1.24,.055),graphite,.011)
        for side in (-1,1):
            panel("Keeper",(.04,side*.557,s*.83),(.401,.071,.074),gold,.009)
        panel("Drive",(-.15,s*.549,0),(.135,.113,.62),teal,.021)
    for i in range(6):
        panel("Rib",(-.089,0,i*.241-.6025),(.018,1.08,.031),graphite,.003)

def sunbook():
    sunframe()
    for i in range(5):
        panel("Stack",(-.073+i*.06,0,0),(.045,1.18,1.60),metal,.008)
    panel("Outer cell",(.195,0,0),(.025,1.13,1.55),silicon,.006)
    for i in range(7):
        panel("Contact",(.209,0,(i-3)*.199),(.006,1.13,.006),metal,.001)
    for s in (-1,1):
        panel("Band",(.211,s*.402,0),(.018,.045,1.62),gold,.004)

def sunleaf():
    panel("Frame",(0,0,0),(1.165,.029,1.60),metal,.009)
    for i in range(6):
        for j in range(8):
            x,z=(i-2.5)*.191,(j-3.5)*.196
            panel("Wafer",(x,0,z),(.181,.036,.192),blue if (i+j)%3==0 else silicon,.005)
        panel("Collector",((i-2.5)*.191,0,0),(.003,.038,1.56),gold,.001)
    for s in (-1,1):
        panel("Rim",(0,0,s*.795),(1.18,.047,.016),gold,.003)
        for z in (-.72,0,.72):
            panel("Hinge",(s*.589,0,z),(.035,.058,.103),gold,.007)

export("sunbook",sunbook)
export("sunframe",sunframe)
export("sunleaf",sunleaf)
