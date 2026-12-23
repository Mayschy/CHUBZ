"""The goods of the career's contracts (scripts/cargo/goods.gd), one model a kind.

    python3 tools/build_goods.py [name ...]        (needs bpy, numpy; then import)
Writes assets/models/goods/<kind>.glb: rocket scale, origin in the middle of the cube that
Cargo.SIZE gives (.44, .5 or .62 m), front to +z. Painted in the vertices (tools/site_kit.py);
scripts/cargo/goods_look.gd gives the materials and moves Lamp, Hens, Balloon and Glow.
"""
import math
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import numpy as np
import site_kit as kit
from site_kit import Site, ROOT

RED, DARK, PAPER, INK, BRASS, STEEL, TIN = "#c5382b", "#7d2019", "#efe3c6", "#20262d", "#c39548", "#66727c", "#b9c2c6"
PINE, OAK, ROPE, TEAL, ORANGE, CREAM = "#c79a62", "#8a5f38", "#cdb58a", "#1f8f8a", "#e8742c", "#efe8d8"
kit.FINISH.update({STEEL: (.42, .65), TIN: (.34, .75), BRASS: (.34, .8), INK: (.6, 0), PINE: (.82, 0), OAK: (.8, 0), ROPE: (.95, 0),
                   RED: (.6, 0), DARK: (.7, 0), PAPER: (.9, 0), CREAM: (.55, 0), TEAL: (.5, .05), ORANGE: (.5, .05)})


class Goods(Site):
    def occlude(self, V, N, trees, reach=.16, rays=20):
        """As in the kit, for things you can carry: a short reach and no ground below."""
        k = np.arange(rays)+.5
        z = np.sqrt(1-k/rays*.96)
        a = math.pi*(1+5**.5)*k
        D = np.stack([np.sqrt(1-z*z)*np.cos(a), np.sqrt(1-z*z)*np.sin(a), z], 1)
        out = np.ones(len(V))
        for i, (v, n) in enumerate(zip(V, N)):
            t = np.cross(n, (0, 1, 0) if abs(n[1]) < .9 else (1, 0, 0))
            t /= np.linalg.norm(t)
            o = (v+n*.004).tolist()
            hits = [trees.ray_cast(o, d.tolist(), reach) for d in D@np.stack([t, np.cross(n, t), n])]
            out[i] = max(.18, 1-sum(1-h[3]/reach for h in hits if h[0] is not None)/rays*1.15)
        return out

    def b(self, at, size, color, b=.008, **k):
        self.box(at, size, color, b, grid=k.pop("grid", .2), **k)

    def finish(self):
        self.save(False)
        out = ROOT/"assets/models/goods"
        out.mkdir(parents=True, exist_ok=True)
        (ROOT/"assets/models/sites"/(self.name+".glb")).replace(out/(self.name+".glb"))
        (ROOT/"data/sites"/(self.name+".json")).unlink()


def handles(s, x, color=ROPE, y=.05, wide=.12):
    """Rope loops on both sides, where the hands go."""
    for q in (-1, 1):
        s.tube([(q*x, y, -wide/2), (q*(x+.018), y-.045, -wide*.36), (q*(x+.022), y-.058, 0), (q*(x+.018), y-.045, wide*.36), (q*x, y, wide/2)], .010, color, 8)
        for z in (-wide/2, wide/2): s.ball((q*x, y, z), .017, color, seg=10, rows=6)


def dynamite():
    s = Goods("dynamite")
    h = .205
    s.b((0, -h+.012, 0), (.41, .024, .41), OAK)
    for q in (-1, 1):                                            # an open slatted box
        for y in (-.145, -.065): s.b((0, y, q*.195), (.41, .066, .02), PINE); s.b((q*.195, y, 0), (.02, .066, .37), PINE)
        for p in (-1, 1): s.b((q*.19, -.105, p*.19), (.036, .2, .036), OAK)
    s.text("DYNAMITE", (0, -.066, .208), .048, DARK, depth=.006)
    s.text("PLEASE", (0, -.146, .208), .034, INK, depth=.005)
    for i in range(3):                                           # sticks
        for k in range(3):
            x, z = (i-1)*.112, (k-1)*.112
            top = .115+.012*((i*2+k) % 3)
            s.lathe((x, -.18, z), [(.050, 0), (.051, .02), (.051, .27+top-.115), (.046, .285+top-.115), (.018, .288+top-.115), (0, .288+top-.115)], RED, 20, sharp=40)
            s.lathe((x, -.03, z), [(.0515, 0), (.053, .004), (.053, .036), (.0515, .04)], PAPER, 20)
            a = i*1.7+k*2.3
            s.tube([(x, top, z), (x+.012*math.cos(a), top+.04, z+.012*math.sin(a)), (x*.6, top+.072, z*.6), (x*.2, .185, z*.2)], .0045, CREAM, 6)
    for y in (-.01, .06): s.ring((0, y, 0), .186, .009, ROPE, 40, 8)
    # an alarm clock nobody asked for
    with s.push((0, .035, .182), pitch=0):
        s.lathe((0, 0, 0), [(0, 0), (.066, 0), (.07, .006), (.07, .032), (.062, .038), (0, .038)], BRASS, 32, pitch=90, sharp=35)
        s.lathe((0, 0, .0), [(0, .0385), (.058, .0385), (.058, .0395), (0, .0395)], PAPER, 32, pitch=90)
        for i in range(12):
            a = i*math.tau/12; s.b((math.sin(a)*.047, math.cos(a)*.047, .040), (.005, .012 if i % 3 == 0 else .006, .002), INK, .001, roll=-math.degrees(a))
        s.b((0, .018, .042), (.007, .042, .003), INK, .001); s.b((.013, .004, .042), (.030, .006, .003), DARK, .001)
        for q in (-1, 1): s.ball((q*.036, .078, .018), .020, BRASS, seg=16, rows=8); s.cyl((q*.030, -.074, .018), .006, .02, BRASS, seg=8, b=.002)
    s.part("Lamp")
    s.lathe((0, .175, 0), [(.026, 0), (.026, .008), (.02, .03), (.009, .042), (0, .044)], RED, 20, glow="GlowRed")
    s.finish()


def eggs():
    s = Goods("eggs")
    s.b((0, -.285, 0), (.60, .05, .60), OAK, .01)
    for q in (-1, 1):
        s.b((0, -.21, q*.285), (.60, .10, .03), PINE); s.b((q*.285, -.21, 0), (.03, .10, .54), PINE)
        for p in (-1, 1): s.b((q*.275, -.02, p*.275), (.045, .50, .045), OAK)
        s.b((0, .235, q*.285), (.60, .045, .03), PINE); s.b((q*.285, .235, 0), (.03, .045, .54), PINE)
    shells = ["#f3e6d0", "#e6c7a0", "#f7efe2", "#d9ae83"]
    for n, y in enumerate((-.225, -.075, .075)):                  # three trays
        s.b((0, y, 0), (.53, .022, .53), "#a9b3ad", .006)
        for i in range(5):
            for k in range(5):
                x, z = (i-2)*.1, (k-2)*.1
                s.lathe((x, y+.011, z), [(.044, 0), (.047, .016), (.040, .022)], "#a9b3ad", 12)
                if n == 2 or i in (0, 4) or k in (0, 4):         # the ones inside are never seen
                    s.lathe((x, y+.008, z), [(.030, .014), (.0395, .044), (.033, .074), (.018, .096), (0, .103)], shells[(i*3+k*5+n) % 4], 12)
    # one of them got a face
    for q in (-1, 1): s.ball((q*.013, .148, .2405), .005, INK, seg=8, rows=5)
    s.b((0, -.21, .3015), (.36, .075, .006), PAPER, .002); s.text("200 EGGS", (0, -.208, .306), .044, INK, depth=.005)
    handles(s, .30, y=.24)
    s.finish()


def glass():
    s = Goods("glass")
    s.b((0, -.285, 0), (.60, .05, .60), OAK, .01)
    for q in (-1, 1):
        for p in (-1, 1): s.b((q*.275, 0, p*.275), (.045, .54, .045), OAK)
        s.b((0, .285, q*.275), (.60, .045, .045), OAK); s.b((q*.275, .285, 0), (.045, .045, .51), OAK)
        s.b((q*.286, 0, 0), (.02, .06, .52), PINE, pitch=43)
    s.rng = np.random.default_rng(3)
    for i in range(70):                                          # wood wool
        a, r = s.rng.uniform(0, math.tau), .25*math.sqrt(s.rng.uniform(.02, 1))
        x, z, t = r*math.cos(a), r*math.sin(a), s.rng.uniform(0, math.tau)
        y = -.25+s.rng.uniform(0, .045)
        s.tube([(x-.05*math.cos(t), y, z-.05*math.sin(t)), (x+.015*math.sin(t), y+.022, z), (x+.05*math.cos(t), y+.004, z+.05*math.sin(t))], .006, "#d9bd7e", 5)
    blue = "#2f6fae"
    s.lathe((0, -.235, 0), [(.0, 0), (.085, 0), (.10, .012), (.075, .035), (.11, .10), (.158, .19), (.160, .25), (.115, .33), (.062, .375), (.055, .41), (.085, .455), (.078, .458), (.045, .42), (0, .40)], CREAM, 48, sharp=50,
            bands=[CREAM, CREAM, blue, CREAM, CREAM, blue, CREAM, CREAM, blue, CREAM, CREAM, CREAM, CREAM])
    for q in (-1, 1): s.tube([(q*.06, .155, 0), (q*.115, .16, 0), (q*.145, .115, 0), (q*.125, .055, 0)], .013, blue, 10)
    s.text("FRAGILE", (0, .285, .3005), .040, RED, depth=.005)
    with s.push((0, -.0, .3), roll=-7):
        s.b((.15, -.17, -.004), (.17, .12, .005), PAPER, .001); s.text("THIS WAY", (.15, -.145, .0), .024, INK, depth=.004); s.text("UP", (.15, -.187, .0), .034, INK, depth=.004)
    s.part("Shine")                                              # a pane of glass on each side
    for q in (-1, 1): s.b((0, 0, q*.262), (.50, .50, .006), "#cfe9ee", .001, glow="Glass"); s.b((q*.262, 0, 0), (.006, .50, .50), "#cfe9ee", .001, glow="Glass")
    s.finish()


def soup():
    s = Goods("soup")
    s.lathe((0, -.215, 0), [(0, 0), (.165, 0), (.185, .012), (.192, .04), (.192, .262), (.200, .270), (.200, .284), (.186, .286)], TIN, 48, sharp=40)
    s.lathe((0, -.215, 0), [(.1925, .10), (.196, .104), (.196, .186), (.1925, .19)], ORANGE, 48)
    s.lathe((0, .068, 0), [(.196, 0), (.198, .012), (.17, .040), (.10, .062), (.03, .070), (0, .070)], TIN, 48, sharp=40)
    s.cyl((0, .138, 0), .014, .028, STEEL, seg=12, b=.003); s.ball((0, .172, 0), .030, OAK, squash=(1, .8, 1), seg=18, rows=9)
    for q in (-1, 1):
        s.tube([(q*.188, .02, -.055), (q*.222, .022, -.045), (q*.226, .022, .045), (q*.188, .02, .055)], .012, STEEL, 10)
        s.b((q*.195, .055, 0), (.018, .075, .05), STEEL); s.b((q*.206, .092, 0), (.012, .02, .06), RED, .004)
    s.text("SOUP", (0, -.072, .194), .060, CREAM, depth=.008)
    s.part("Steam")
    s.cyl((.075, .118, .03), .010, .012, INK, seg=10, b=.002)
    s.finish()


def ice():
    s = Goods("ice")
    s.b((0, -.29, 0), (.60, .035, .60), OAK, .008)
    for x in (-.24, 0, .24): s.b((x, -.268, 0), (.09, .02, .58), PINE, .005)
    for q in (-1, 1):                                            # tongs: two straps with a grip
        s.b((q*.283, .0, 0), (.012, .52, .05), STEEL, .004); s.b((q*.14, .262, 0), (.29, .012, .05), STEEL, .004)
        s.tube([(q*.286, .05, -.07), (q*.305, .04, -.05), (q*.307, .04, .05), (q*.286, .05, .07)], .012, OAK, 10)
    s.part("Block")
    s.b((0, 0, 0), (.545, .515, .545), "#dff3fa", .035, taper=.965, glow="Ice", grid=.12)
    s.part("Core")                                               # something waits inside
    s.lathe((-.05, -.17, -.02), [(0, 0), (.05, .004), (.085, .05), (.09, .12), (.06, .19), (.045, .22), (.05, .26), (.03, .30), (0, .31)], "#5d7f8c", 20)
    for q in (-1, 1): s.ball((-.05+q*.022, .095, .026), .008, INK, seg=8, rows=5)
    s.lathe((-.05, .062, .028), [(.016, 0), (0, .038)], ORANGE, 10, pitch=90)
    for i in range(16):
        a = i*2.4; r = .06+.011*i
        s.ball((r*math.cos(a), -.2+.026*i, r*math.sin(a)), .006+.004*(i % 3), "#ffffff", seg=8, rows=5)
    s.finish()


def hens():
    s = Goods("hens")
    s.b((0, -.285, 0), (.60, .05, .60), OAK, .01); s.b((0, .288, 0), (.60, .04, .60), OAK, .01)
    for q in (-1, 1):
        for p in (-1, 1): s.b((q*.275, 0, p*.275), (.045, .53, .045), OAK)
        for i in range(-4, 5): s.cyl((i*.055, -.265, q*.28), .008, .53, PINE, seg=8, b=.002); s.cyl((q*.28, -.265, i*.055), .008, .53, PINE, seg=8, b=.002)
        s.b((0, -.20, q*.288), (.58, .035, .02), PINE)
    s.text("LIVE", (-.14, -.285, .302), .036, CREAM, depth=.004); s.text("OPINIONS", (.08, -.285, .302), .036, CREAM, depth=.004)
    for i in range(50):
        a = i*2.399; r = .27*math.sqrt((i+.5)/50)
        s.b((r*math.cos(a), -.252, r*math.sin(a)), (.09, .008, .010), "#d9bd7e", .002, yaw=i*57)
    s.tube([(-.26, -.14, 0), (.26, -.14, 0)], .014, OAK, 10)
    handles(s, .30, y=.27)
    s.part("Hens")
    for x, z, yaw, col in ((-.13, 0, 14, "#f6efe2"), (.12, .015, -22, "#b96a35")):
        with s.push((x, -.125, z), yaw=yaw):
            s.ball((0, .09, -.005), .105, col, squash=(.86, .88, 1.15), seg=26, rows=14)
            s.lathe((0, .13, .055), [(.066, 0), (.052, .05), (.044, .09), (.036, .115), (0, .135)], col, 20, pitch=12)
            for k in range(5): s.ball((.018*(k-2), .175-.008*abs(k-2), -.105-.012*(2-abs(k-2))), .036, col, squash=(.45, 1.5, .8), seg=10, rows=7, pitch=-28)
            for q in (-1, 1):
                s.ball((q*.088, .085, -.015), .062, col, squash=(.28, .75, 1.15), seg=14, rows=8)
                s.ball((q*.030, .232, .106), .009, INK, seg=10, rows=6)
                s.tube([(q*.035, .01, .01), (q*.036, -.012, .02)], .007, ORANGE, 6)
            s.lathe((0, .222, .118), [(.014, 0), (0, .034)], ORANGE, 10, pitch=95)
            for k in range(3): s.ball((0, .272-.006*k, .085-.024*k), .015, RED, squash=(.5, 1.2, .9), seg=10, rows=6)
            s.ball((0, .196, .120), .011, RED, squash=(.7, 1.4, .7), seg=8, rows=6)
    s.finish()


def balloon():
    s = Goods("balloon")
    # a small box that hangs under what it carries
    s.b((0, -.165, 0), (.30, .11, .30), PINE, .008)
    for q in (-1, 1): s.b((0, -.165, q*.152), (.31, .035, .012), OAK, .003); s.b((q*.152, -.165, 0), (.012, .035, .31), OAK, .003)
    s.text("WEATHER", (0, -.165, .160), .030, CREAM, depth=.004)
    s.b((0, -.10, 0), (.10, .03, .10), STEEL, .006); s.cyl((.09, -.095, .06), .012, .03, BRASS, seg=10, b=.003)
    s.part("Balloon")
    for i in range(4):
        a = i*math.pi/2+math.pi/4
        s.tube([(.13*math.cos(a), -.11, .13*math.sin(a)), (.10*math.cos(a), -.06, .10*math.sin(a)), (.045*math.cos(a), -.03, .045*math.sin(a))], .004, ROPE, 5)
    prof = [(0, 0), (.045, .004), (.10, .035), (.155, .09), (.188, .15), (.192, .20), (.165, .245), (.10, .275), (.04, .285), (0, .287)]
    for i in range(12):
        s.lathe((0, -.052, 0), prof, (RED if i % 2 else CREAM), 4, arc=30, yaw=i*30, sharp=60)
    s.finish()


def lava():
    s = Goods("lava")
    s.b((0, -.20, 0), (.40, .035, .40), STEEL, .008)
    for q in (-1, 1):
        for p in (-1, 1): s.cyl((q*.175, -.195, p*.175), .016, .39, STEEL, seg=12, b=.004)
        s.b((0, .195, q*.175), (.39, .026, .03), STEEL, .006); s.b((q*.175, .195, 0), (.03, .026, .33), STEEL, .006)
        s.b((q*.197, .03, 0), (.02, .06, .17), INK, .008)
    s.lathe((0, -.18, 0), [(0, 0), (.115, 0), (.135, .012), (.165, .10), (.170, .20), (.178, .206), (.178, .226), (.155, .228), (.150, .18)], "#3a3f45", 40, sharp=35)
    s.b((0, -.085, .165), (.15, .08, .012), "#ffb03a", .003, pitch=-10); s.text("HOT", (0, -.085, .173), .050, INK, pitch=-10, depth=.004)
    r = np.random.default_rng(4)
    for i in range(16):                                          # crust
        a, d = i*2.399, .125*math.sqrt((i+.4)/16)
        s.ball((d*math.cos(a), .03+r.uniform(0, .02), d*math.sin(a)), r.uniform(.022, .042), "#151214", squash=(1, .5, 1), seg=7, rows=5, yaw=i*40)
    s.part("Glow")
    s.lathe((0, .018, 0), [(.152, 0), (.10, .014), (0, .02)], "#ff7a1e", 32, glow="Lava")
    s.finish()


def anvil():
    s = Goods("anvil")
    s.b((0, -.235, 0), (.46, .03, .40), OAK, .006)
    for z in (-.13, .13): s.b((0, -.212, z), (.47, .022, .07), PINE, .005)
    iron, worn = "#3c4349", "#8d979c"
    kit.FINISH.update({iron: (.5, .6), worn: (.3, .85)})
    s.b((0, -.170, 0), (.30, .07, .25), iron, .014, taper=.88)
    s.b((0, -.075, 0), (.16, .16, .155), iron, .02)
    s.b((0, .05, 0), (.27, .12, .19), iron, .02)
    s.b((.02, .125, 0), (.31, .05, .175), iron, .01); s.b((.02, .153, 0), (.305, .012, .17), worn, .005)
    s.lathe((-.10, .098, 0), [(.082, 0), (.078, .03), (.055, .09), (.022, .135), (0, .14)], iron, 28, yaw=-90, pitch=90, sharp=60, squash=.8)
    s.b((.205, .125, 0), (.08, .045, .13), iron, .01)
    s.text("ACCURATE", (0, .052, .097), .034, worn, depth=.006)
    for q in (-1, 1):                                            # straps, for whoever believes in straps
        s.b((q*.10, .17, 0), (.03, .008, .19), RED, .002); s.b((q*.10, -.02, .112), (.03, .38, .008), RED, .002, pitch=-2); s.b((q*.10, -.02, -.112), (.03, .38, .008), RED, .002, pitch=2)
    s.tube([(-.06, .235, 0), (-.03, .247, 0), (.05, .247, 0), (.08, .235, 0)], .010, STEEL, 8); s.tube([(-.06, .235, 0), (-.09, .172, 0)], .007, STEEL, 6); s.tube([(.08, .235, 0), (.11, .172, 0)], .007, STEEL, 6)
    s.finish()


def film():
    s = Goods("film")
    case = "#2a3138"
    kit.FINISH.update({case: (.55, .1)})
    s.b((0, -.01, 0), (.42, .36, .40), case, .02)
    for q in (-1, 1):
        for p in (-1, 1):
            for y in (-.18, .16): s.b((q*.196, y, p*.186), (.05, .05, .05), TIN, .012)
        s.b((0, .06, q*.2005), (.42, .012, .008), TIN, .002); s.b((q*.2105, .06, 0), (.008, .012, .40), TIN, .002)
        s.b((q*.12, .058, .205), (.035, .055, .014), TIN, .004)
    s.tube([(-.07, .175, 0), (-.065, .205, 0), (.065, .205, 0), (.07, .175, 0)], .012, INK, 10)
    with s.push((0, -.075, .202)):                                # a reel on the front
        s.lathe((0, 0, 0), [(0, 0), (.082, 0), (.082, .008), (0, .008)], TIN, 36, pitch=90)
        for i in range(5):
            a = i*math.tau/5; s.lathe((math.sin(a)*.047, math.cos(a)*.047, .0), [(0, .0085), (.020, .0085), (.020, .0095), (0, .0095)], INK, 16, pitch=90)
        s.lathe((0, 0, 0), [(0, .0085), (.012, .0085), (.012, .014), (0, .014)], RED, 14, pitch=90)
    s.text("KEEP DARK", (0, .115, .2015), .036, "#ffd23a", depth=.005)
    s.b((.0, .172, .10), (.24, .006, .09), "#ffd23a", .001)
    s.finish()


ALL = [dynamite, eggs, glass, soup, ice, hens, balloon, lava, anvil, film]
if __name__ == "__main__":
    for build in ALL:
        if len(sys.argv) < 2 or build.__name__ in sys.argv[1:]: build()
