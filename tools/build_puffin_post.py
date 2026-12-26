"""The charging post of the Puffin rental at Polar Cap. No lettering.   python3 tools/build_puffin_post.py"""
import math
from site_kit import Site, CREAM, TEAL, ORANGE, AMBER, NAVY, STEEL, SILVER, DARK, RUBBER, SNOW

s = Site("puffin_post")


def bolt(x, y, z, r=.010, up=False):
    s.cyl((x, y, z), r, r*.8, SILVER, seg=6, b=r*.2, pitch=0 if up else 90)


# Foot plate on two beams, bolted into the ice; snow has settled against it.
for x in (-.19, .19):
    s.box((x, .025, 0), (.10, .05, .52), DARK, .010)
s.box((0, .062, 0), (.54, .028, .42), STEEL, .008)
for x in (-.225, .225):
    for z in (-.165, .165):
        s.cyl((x, .074, z), .022, .010, DARK, seg=14, b=.003)
        bolt(x, .084, z, .015, True)
s.soft = True
s.ball((-.24, .0, .16), .15, SNOW, (1.3, .45, .9), seg=14, rows=6, cut=0)
s.ball((.20, .0, -.20), .17, SNOW, (1.4, .5, .8), seg=14, rows=6, cut=0)
s.soft = False
# Cabinet: body, door with hinges and a latch, orange lid with an overhang.
s.box((0, .365, -.007), (.31, .56, .236), CREAM, .030, hit=True)
s.box((0, .125, 0), (.330, .085, .270), TEAL, .014)
s.box((0, .665, .008), (.360, .040, .300), ORANGE, .014)
s.box((0, .690, .0), (.300, .020, .240), DARK, .008)
s.box((0, .400, .118), (.252, .430, .018), DARK, .004)
s.box((0, .400, .127), (.238, .416, .020), CREAM, .006)
for y in (.255, .545):
    s.box((-.128, y, .134), (.020, .050, .020), STEEL, .004)
    s.cyl((-.130, y-.028, .146), .0065, .056, SILVER, seg=10, b=.002)
s.box((.100, .400, .141), (.022, .066, .012), DARK, .004)
s.box((.100, .408, .150), (.012, .038, .010), ORANGE, .003)
for x in (-.106, .106):
    for y in (.205, .595):
        bolt(x, y, .137, .0065)
# Socket with its lid held open, gauge, four charge lamps.
s.cyl((-.012, .335, .136), .066, .012, STEEL, seg=26, b=.003, pitch=90)
for i in range(6):
    a = math.tau*i/6
    bolt(-.012+.056*math.cos(a), .335+.056*math.sin(a), .147, .0055)
s.cyl((-.012, .335, .147), .043, .020, DARK, seg=22, b=.004, pitch=90)
s.cyl((-.012, .335, .164), .033, .040, ORANGE, seg=18, b=.006, pitch=90)
s.cyl((-.012, .335, .200), .021, .022, RUBBER, seg=14, b=.004, pitch=90)
s.cyl((-.052, .515, .136), .037, .012, SILVER, seg=22, b=.003, pitch=90)
s.cyl((-.052, .515, .1475), .030, .002, NAVY, seg=22, b=.0005, pitch=90)
for i in range(7):
    a = math.radians(-120+40*i)
    s.box((-.052+.023*math.sin(a), .515+.023*math.cos(a), .1502), (.0028, .0075, .0014), CREAM if i < 5 else ORANGE, .0003, roll=-math.degrees(a))
s.box((-.044, .521, .1512), (.0030, .026, .0016), ORANGE, .0003, roll=-52)
for i in range(4):
    s.box((.014+.022*i, .520, .1385), (.016, .044, .006), DARK, .002)
    s.box((.014+.022*i, .520, .1425), (.010, .036, .006), "#4be08a" if i < 3 else "#33424c", .002, glow="Lens" if i < 3 else None)
# Louvres left, cable gland and conduit into the ice at the back.
for i in range(5):
    s.box((-.157, .30+.034*i, -.01), (.010, .014, .150), DARK, .003, roll=-18)
s.cyl((.06, .10, -.150), .016, .34, DARK, seg=12, b=.004)
s.box((.06, .43, -.140), (.060, .050, .040), STEEL, .008)
for y in (.20, .34):
    s.box((.06, y, -.146), (.052, .016, .036), SILVER, .004)
# The lead: over a hook with a saddle, three loose turns, back to the plug.
s.box((.180, .500, -.005), (.060, .026, .030), STEEL, .005)
s.box((.214, .520, -.005), (.016, .060, .030), STEEL, .005)
turns = []
for k in range(3):
    for i in range(16):
        a = math.tau*(i/16)+math.pi/2
        turns.append((.176+.006*k+.010*(i/16), .395-.003*k+(.104-.004*k)*math.sin(a), -.005+(.090-.003*k)*math.cos(a)))
s.tube(turns+[(.200, .480, .05), (.196, .30, .150), (.150, .205, .235), (.050, .215, .270), (-.012, .285, .250), (-.012, .335, .215)], .0110, RUBBER, 7)
# Mast: collar with bolts, striped arm that folds down in front of an empty place, lamp under a hood.
s.cyl((0, .695, -.045), .046, .050, DARK, seg=18, b=.008)
s.cyl((0, .730, -.045), .027, .560, STEEL, seg=16, b=.006)
for i in range(3):
    a = math.tau*i/3+.5
    bolt(.036*math.cos(a), .744, -.045+.036*math.sin(a), .008, True)
for i, c in enumerate((ORANGE, CREAM, ORANGE)):
    s.cyl((0, .86+.055*i, -.045), .0295, .055, c, seg=16, b=.002)
s.box((0, 1.130, -.045), (.075, .060, .085), DARK, .012)
s.cyl((0, 1.130, -.090), .020, .110, SILVER, seg=14, b=.004, pitch=90)
for i in range(6):
    s.box((.075+.083*i, 1.130, .000), (.083, .046, .022), AMBER if i % 2 == 0 else DARK, .002)
s.cyl((.585, 1.130, -.012), .034, .024, ORANGE, seg=20, b=.005, pitch=90)
s.box((-.080, 1.130, .000), (.110, .060, .040), STEEL, .010)
s.tube([(-.030, .74, -.085), (-.036, .90, -.088), (-.036, 1.10, -.088), (-.018, 1.24, -.075), (0, 1.285, -.045)], .0065, RUBBER, 6)
for y in (.80, 1.03):
    s.box((-.022, y, -.078), (.036, .012, .030), SILVER, .003)
s.cyl((0, 1.275, -.045), .044, .022, DARK, seg=20, b=.005)
s.cyl((0, 1.296, -.045), .034, .056, AMBER, seg=18, b=.012, glow="BeaconAmber")
for i in range(4):
    a = math.tau*i/4+.4
    s.tube([(.041*math.cos(a), 1.290, -.045+.041*math.sin(a)), (.043*math.cos(a), 1.350, -.045+.043*math.sin(a))], .0035, SILVER, 5)
s.lathe((0, 1.350, -.045), [(.0, .0), (.060, .0), (.062, .006), (.030, .026), (0, .030)], TEAL, 20)
s.soft = True
s.box((-.02, .706, .035), (.24, .022, .16), SNOW, .010)
s.box((0, 1.377, -.045), (.050, .014, .050), SNOW, .006)
s.lamp((0, 1.32, .10), "#ffb56a", 4, 1.4)
s.save()
