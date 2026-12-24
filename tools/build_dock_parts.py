"""N-3 docking port and P-9 side parachute, the rocket parts. Vertex paint, scenes/parts/<id>.tscn wears it.

    cd tools && python3 build_dock_parts.py [dock] [side_chute]

Metres of a rocket, origin in the middle of the part. The dock mates at y = +.3: a face between .48
and .62 m from the axis and three petals at 0, 120 and 240 degrees; the station (build_orbital.py,
port()) has the same face and its own petals in the gaps.
"""
import sys
from build_crew_chair import *

FACE = .3
SKIN, INK = "#ece9e0", "#24303a"
site_kit.FINISH.update({SKIN: (.4, .02), INK: (.6, .1)})


def dock():
    s = Small("dock")
    s.part("Port", (0, LIFT, 0))
    with s.push((0, LIFT, 0)):
        s.lathe((0, 0, 0), [(0, -.3), (.385, -.3), (.40, -.285), (.40, -.235), (.385, -.22)], NAVY, 36)
        s.lathe((0, 0, 0), [(.385, -.225), (.40, -.20), (.60, -.02), (.635, .03), (.635, .06)], SKIN, 48, sharp=50)
        s.lathe((0, 0, 0), [(.635, .06), (.648, .066), (.648, .114), (.635, .12)], ORANGE, 48)
        s.lathe((0, 0, 0), [(.635, .12), (.635, .19), (.61, .225)], SKIN, 48)
        s.lathe((0, 0, 0), [(.61, .225), (.62, .235), (.62, FACE-.012), (.608, FACE), (.492, FACE), (.48, FACE-.012), (.48, .14)], STEEL, 48, sharp=50)
        s.lathe((0, 0, 0), [(.48, .14), (.36, .14), (.30, .185), (.12, .215), (0, .215)], NAVY, 40, sharp=50)
        s.ring((0, .17, 0), .335, .018, ROD, 32, 6)
        s.ring((0, .222, 0), .085, .014, ORANGE, 20, 6); s.tube([(-.085, .222, 0), (.085, .222, 0)], .011, ORANGE, 6)
        s.ring((0, FACE-.004, 0), .55, .013, RUBBER, 48, 6)
        for i in range(12):
            with s.push(yaw=i*30+15):
                s.box((0, .16, .642), (.07, .10, .05), STEEL, .010); s.box((0, .222, .632), (.045, .05, .05), INK, .006)
                if i % 3 == 0: s.box((0, .16, .67), (.034, .05, .02), AMBER, .005)
        for i in range(6):                                               # ribs under the flare
            with s.push(yaw=i*60): s.prism((0, 0, 0), [(.395, -.225), (.56, -.045), (.60, -.045), (.43, -.245)], .035, NAVY, yaw=-90)
        for i in range(3):                                               # petals
            with s.push(yaw=i*120):
                s.prism((0, 0, 0), [(.375, .14), (.445, .14), (.445, .34), (.385, .435), (.365, .435), (.365, .40)], .27, SKIN, yaw=-90)
                s.box((0, .33, .449), (.20, .05, .014), ORANGE, .004)
        for a, t in ((180, "THIS END TO THE STATION"), (0, "THE OTHER END IS WARM")):
            with s.push((0, .152, 0), yaw=a):
                s.box((0, 0, .632), (.235, .046, .02), NAVY, .004)
                s.text(t, (0, 0, .643), .0135, SKIN, depth=.003)
    s.save()


def side_chute():
    s = Small("side_chute")
    H, X = .95, .24                                                    # height, half depth
    s.part("Pack", (0, LIFT, 0))
    with s.push((0, LIFT, 0)):
        s.box((-X+.034, 0, 0), (.05, H-.04, .50), NAVY, .012, grid=.5)
        for y in (-.32, .32): s.box((-X+.031, y, 0), (.062, .09, .56), STEEL, .01, grid=.5)
        s.box((.0, -.035, 0), (.38, .80, .46), SKIN, .055, grid=.5)       # shell
        for z in (-1, 1): s.box((.01, -.035, z*.212), (.26, .60, .05), SKIN, .018, grid=.5)
        s.box((.115, -.06, 0), (.22, .60, .33), ORANGE, .05, grid=.5)     # the bag bulges out of it
        for y in (-.24, .10):                                          # straps with a buckle
            s.box((.12, y, 0), (.232, .052, .345), NAVY, .012, grid=.5)
            s.box((.238, y, 0), (.012, .068, .085), ROD, .004)
        s.box((0, -.445, 0), (.40, .05, .48), NAVY, .014, grid=.5)
        s.box((0, .385, 0), (.40, .07, .48), NAVY, .02, grid=.5)          # neck, then the lid the canopy lifts
        s.box((0, .442, 0), (.36, .064, .43), ORANGE, .022, grid=.5)
        s.box((.02, .468, 0), (.10, .014, .26), SKIN, .004)
        for z in (-1, 1):
            s.box((.0, .41, z*.232), (.09, .10, .024), STEEL, .006)
            s.tube([(-.11, .40, z*.235), (-.15, .1, z*.244), (-.15, -.3, z*.244)], .013, INK, 7)   # risers down to the frame
        s.box((.2385, -.07, 0), (.012, .17, .25), SKIN, .004)
        with s.push((.2435, -.045, 0), yaw=90): s.text("P-9", (0, 0, .001), .068, INK, depth=.003)
        with s.push((.2435, -.115, 0), yaw=90): s.text("PACKED ON A FRIDAY", (0, 0, .001), .016, INK, depth=.003)
    s.save()


if __name__ == "__main__":
    for name in sys.argv[1:] or ["dock", "side_chute"]: {"dock": dock, "side_chute": side_chute}[name]()
