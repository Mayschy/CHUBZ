"""Generates the CHUBZ UI textures (painted metal plates, displays, lamps,
bezels, buttons). Pure PIL + numpy, deterministic. Run from the project root:
    python3 assets/ui/make_ui.py
"""
import os, math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = os.path.dirname(os.path.abspath(__file__))
SS = 4                      # supersampling
rng = np.random.default_rng(1715)


def save(img, name):
    img.save(os.path.join(OUT, name))
    print("wrote", name, img.size)


def down(img, size):
    return img.resize(size, Image.LANCZOS)


def rounded_mask(w, h, r, inset=0):
    m = Image.new("L", (w, h), 0)
    ImageDraw.Draw(m).rounded_rectangle((inset, inset, w - 1 - inset, h - 1 - inset), r, fill=255)
    return m


def rgb(hexs):
    hexs = hexs.lstrip("#")
    return tuple(int(hexs[i:i + 2], 16) for i in (0, 2, 4))


def brushed(w, h, base, strength=10, streak=True):
    """Painted metal: base colour, horizontal brushing streaks, fine grain."""
    a = np.zeros((h, w, 3), np.float32)
    a[:] = base
    grain = rng.normal(0, 1, (h, w)).astype(np.float32)
    if streak:
        line = rng.normal(0, 1, (h, 1)).astype(np.float32)
        smear = np.array(Image.fromarray(((grain * 30) + 128).clip(0, 255).astype(np.uint8)).filter(
            ImageFilter.BoxBlur(0)).resize((w // 8 or 1, h)).resize((w, h), Image.BILINEAR), np.float32) - 128
        grain = grain * .35 + smear / 30 * .9 + line * .5
    for c in range(3):
        a[..., c] += grain * strength * .5
    return a


def bevel_plate(w, h, r, base, light=38, dark=46, screws=True, screw_inset=12, screw_r=5, wear=True, seed=0, groove=0):
    W, H, R = w * SS, h * SS, r * SS
    a = brushed(W, H, base, 9)
    # soft vertical light gradient (top lighter)
    yy = np.linspace(1, -1, H)[:, None]
    a += (yy * 9)[..., None]
    mask = rounded_mask(W, H, R)
    # bevel: distance from edge via blurred mask
    inner = np.array(mask.filter(ImageFilter.GaussianBlur(3 * SS)), np.float32) / 255
    off_tl = np.array(rounded_mask(W, H, R).transform((W, H), Image.AFFINE, (1, 0, 3 * SS, 0, 1, 3 * SS)).filter(ImageFilter.GaussianBlur(2 * SS)), np.float32) / 255
    off_br = np.array(rounded_mask(W, H, R).transform((W, H), Image.AFFINE, (1, 0, -3 * SS, 0, 1, -3 * SS)).filter(ImageFilter.GaussianBlur(2 * SS)), np.float32) / 255
    hl = np.clip(inner - off_tl, 0, 1)      # top-left rim
    sh = np.clip(inner - off_br, 0, 1)      # bottom-right rim
    a += (hl * light * 2.2)[..., None]
    a -= (sh * dark * 2.2)[..., None]
    img = Image.fromarray(a.clip(0, 255).astype(np.uint8), "RGB").convert("RGBA")
    d = ImageDraw.Draw(img)
    # thin dark outline
    d.rounded_rectangle((0, 0, W - 1, H - 1), R, outline=(10, 22, 28, 255), width=int(1.5 * SS))
    if groove:
        g = groove * SS
        d.rounded_rectangle((g, g, W - 1 - g, H - 1 - g), max(1, R - g), outline=(8, 20, 24, 120), width=SS)
        d.rounded_rectangle((g + SS, g + SS, W - g, H - g), max(1, R - g), outline=(220, 235, 235, 28), width=SS)
    if wear:
        local = np.random.default_rng(seed + 7)
        for _ in range(int((w + h) * .22)):
            # chipped paint near the edges
            side = local.integers(4)
            t = local.random()
            depth = abs(local.normal(0, 2)) + 1.5
            if side == 0: x, y = t * W, depth * SS
            elif side == 1: x, y = t * W, H - depth * SS
            elif side == 2: x, y = depth * SS, t * H
            else: x, y = W - depth * SS, t * H
            rr = local.uniform(.4, 1.0) * SS
            tone = int(local.uniform(150, 205))
            d.ellipse((x - rr, y - rr * .6, x + rr, y + rr * .6), fill=(tone, tone + 8, tone + 10, int(local.uniform(25, 70))))
    if screws:
        for sx in (screw_inset, w - screw_inset):
            for sy in (screw_inset, h - screw_inset):
                screw(d, sx * SS, sy * SS, screw_r * SS, seed=sx * 3 + sy)
    alpha = mask
    img.putalpha(Image.fromarray(np.minimum(np.array(img.getchannel("A")), np.array(alpha))))
    return down(img, (w, h))


def screw(d, x, y, r, seed=0):
    d.ellipse((x - r - SS, y - r - SS, x + r + SS, y + r + SS), fill=(8, 18, 22, 170))
    for i in range(int(r), 0, -1):
        t = i / r
        c = int(120 + 95 * (1 - t) ** .6)
        d.ellipse((x - i - SS * .4 * (1 - t), y - i - SS * .4 * (1 - t), x + i - SS * .4 * (1 - t), y + i - SS * .4 * (1 - t)), fill=(c, c + 6, c + 10, 255))
    ang = (seed * 37 % 180) * math.pi / 180
    dx, dy = math.cos(ang) * r * .75, math.sin(ang) * r * .75
    d.line((x - dx, y - dy, x + dx, y + dy), fill=(40, 52, 58, 255), width=max(1, int(r * .32)))


def recess(w, h, r, glass=(6, 20, 24)):
    W, H, R = w * SS, h * SS, r * SS
    a = np.zeros((H, W, 3), np.float32); a[:] = glass
    a += rng.normal(0, 1.2, (H, W, 1))
    mask = rounded_mask(W, H, R)
    inner = np.array(mask.filter(ImageFilter.GaussianBlur(3 * SS)), np.float32) / 255
    shifted = np.array(rounded_mask(W, H, R).transform((W, H), Image.AFFINE, (1, 0, 0, 0, 1, -3 * SS)).filter(ImageFilter.GaussianBlur(3 * SS)), np.float32) / 255
    a -= (np.clip(1 - shifted, 0, 1) * 20)[..., None]
    img = Image.fromarray(a.clip(0, 255).astype(np.uint8)).convert("RGBA")
    d = ImageDraw.Draw(img)
    # rim: dark top edge, light bottom edge -> sunken
    d.rounded_rectangle((0, 0, W - 1, H - 1), R, outline=(3, 9, 12, 255), width=2 * SS)
    d.arc((0, H - 2 * R - 1, 2 * R, H - 1), 90, 180, fill=(120, 150, 155, 160), width=SS)
    d.line((R, H - SS, W - R, H - SS), fill=(120, 150, 155, 150), width=SS)
    d.arc((W - 2 * R - 1, H - 2 * R - 1, W - 1, H - 1), 0, 90, fill=(120, 150, 155, 160), width=SS)
    # glass glare
    glare = Image.new("L", (W, H), 0)
    ImageDraw.Draw(glare).polygon([(0, 0), (W * .55, 0), (W * .35, H * .45), (0, H * .45)], fill=18)
    glare = glare.filter(ImageFilter.GaussianBlur(4 * SS))
    white = Image.new("RGBA", (W, H), (190, 240, 240, 255)); white.putalpha(glare)
    img = Image.alpha_composite(img, white)
    img.putalpha(mask)
    return down(img, (w, h))


def lamp(size=64):
    W = size * SS; c = W / 2
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # chrome bezel
    R = W * .48
    for i in range(int(R), int(R * .70), -1):
        t = (i - R * .7) / (R * .3)
        c1 = int(70 + 150 * abs(math.sin(t * 3.1)))
        d.ellipse((c - i, c - i, c + i, c + i), fill=(c1, c1 + 5, c1 + 8, 255))
    # lens: white dome, tinted in game
    r = R * .70
    for i in range(int(r), 0, -1):
        t = i / r
        v = int(255 * (0.62 + .38 * (1 - t) ** 1.4))
        d.ellipse((c - i - r * .12 * (1 - t), c - i - r * .12 * (1 - t), c + i - r * .12 * (1 - t), c + i - r * .12 * (1 - t)), fill=(v, v, v, 255))
    # facets / fresnel rings
    for k in (0.35, 0.6, 0.85):
        d.ellipse((c - r * k, c - r * k, c + r * k, c + r * k), outline=(255, 255, 255, 70), width=SS)
    # specular
    d.ellipse((c - r * .55, c - r * .62, c - r * .05, c - r * .25), fill=(255, 255, 255, 210))
    return down(img.filter(ImageFilter.GaussianBlur(SS * .3)), (size, size))


def glow(size=128):
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    rr = np.hypot(x - size / 2 + .5, y - size / 2 + .5) / (size / 2)
    a = np.clip(1 - rr, 0, 1) ** 2.2
    img = np.zeros((size, size, 4), np.uint8)
    img[..., :3] = 255
    img[..., 3] = (a * 255).astype(np.uint8)
    return Image.fromarray(img, "RGBA")


def bezel(size=256, inner=.80, screws=4):
    W = size * SS; c = W / 2
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    R = W * .5 - SS
    d.ellipse((c - R, c - R, c + R, c + R), fill=(8, 16, 20, 255))
    R2 = R - 1.5 * SS
    # brushed conical ring
    y, x = np.mgrid[0:W, 0:W].astype(np.float32)
    ang = np.arctan2(y - c, x - c)
    rr = np.hypot(x - c, y - c)
    tone = 128 + 55 * np.cos(ang * 2 + .8) + 22 * np.cos(ang * 7) + rng.normal(0, 4, (W, W))
    ring = (rr <= R2) & (rr >= R * inner)
    bevel_top = np.clip((R2 - rr) / (3 * SS), 0, 1)
    arr = np.array(img).astype(np.float32)
    for ch, k in enumerate((1.0, 1.05, 1.09)):
        arr[..., ch] = np.where(ring, (tone * k) * (.65 + .35 * bevel_top), arr[..., ch])
    arr[..., 3] = np.where(ring, 255, arr[..., 3])
    # inner lip shadow
    lip = (rr < R * inner) & (rr > R * inner - 4 * SS)
    arr[..., :3] = np.where(lip[..., None], arr[..., :3] * .3, arr[..., :3])
    arr[..., 3] = np.where(rr < R * inner, np.where(lip, 255, 0), arr[..., 3])
    img = Image.fromarray(arr.clip(0, 255).astype(np.uint8), "RGBA")
    d = ImageDraw.Draw(img)
    for k in range(screws):
        a = math.pi / 4 + k * math.tau / screws
        rad = R * (1 + inner) / 2
        screw(d, c + math.cos(a) * rad, c + math.sin(a) * rad, R * (1 - inner) * .22, seed=k * 11)
    return down(img, (size, size))


def face(size=256):
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    c = size / 2
    rr = np.hypot(x - c, y - c - size * .08) / (size / 2)
    base = np.array(rgb("#0d2228"), np.float32)
    col = base[None, None, :] * (1.25 - .55 * rr[..., None])
    col += rng.normal(0, 1.5, (size, size, 1))
    a = (np.hypot(x - c, y - c) <= c - .5).astype(np.float32) * 255
    img = np.dstack([col.clip(0, 255), a]).astype(np.uint8)
    return Image.fromarray(img, "RGBA")


def button(w, h, r, base, state, glow_col=None, pad=8):
    """Bevelled, slightly glossy button; hover gets an outer glow (pad px)."""
    W, H = (w + 2 * pad) * SS, (h + 2 * pad) * SS
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    P = pad * SS
    if glow_col:
        g = Image.new("L", (W, H), 0)
        ImageDraw.Draw(g).rounded_rectangle((P - 1 * SS, P - 1 * SS, W - P + 1 * SS, H - P + 1 * SS), r * SS, fill=200)
        g = g.filter(ImageFilter.GaussianBlur(pad * SS * .45))
        layer = Image.new("RGBA", (W, H), glow_col + (255,)); layer.putalpha(g)
        img = Image.alpha_composite(img, layer)
    bw, bh = w * SS, h * SS
    body = np.zeros((bh, bw, 3), np.float32); body[:] = base
    yy = np.linspace(0, 1, bh)[:, None, None]
    pressed = state == "pressed"
    if pressed:
        body *= (.82 + .18 * yy)
    else:
        body *= (1.16 - .30 * yy)
        body[: int(bh * .46)] += 14         # gloss band
    body += rng.normal(0, 1.4, (bh, bw, 1))
    b = Image.fromarray(body.clip(0, 255).astype(np.uint8)).convert("RGBA")
    d = ImageDraw.Draw(b)
    dark = tuple(int(v * .38) for v in base)
    lite = tuple(min(255, int(v * 1.5 + 40)) for v in base)
    d.rounded_rectangle((0, 0, bw - 1, bh - 1), r * SS, outline=dark + (255,), width=int(1.6 * SS))
    if not pressed:
        d.arc((2 * SS, 2 * SS, 2 * SS + 2 * r * SS, 2 * SS + 2 * r * SS), 180, 270, fill=lite + (150,), width=SS)
        d.line((2 * SS + r * SS, 2 * SS, bw - r * SS - 2 * SS, 2 * SS), fill=lite + (150,), width=SS)
    m = rounded_mask(bw, bh, r * SS)
    b.putalpha(m)
    img.alpha_composite(b, (P, P))
    return down(img, (w + 2 * pad, h + 2 * pad))


def stripe(w=48, h=16):
    W, H = w * SS, h * SS
    img = Image.new("RGBA", (W, H), rgb("#1b2a30") + (255,))
    d = ImageDraw.Draw(img)
    step = 16 * SS
    for x in range(-H, W + H, step):
        d.polygon([(x, H), (x + step // 2, H), (x + step // 2 + H, 0), (x + H, 0)], fill=rgb("#f29a2e") + (255,))
    a = np.array(img).astype(np.float32)
    a[..., :3] += rng.normal(0, 5, (H, W, 1))
    return down(Image.fromarray(a.clip(0, 255).astype(np.uint8)), (w, h))


def tile(w=64, h=40, r=5):
    """Annunciator window: frosted white glass, tinted in game."""
    W, H = w * SS, h * SS
    y = np.linspace(0, 1, H)[:, None]
    v = (235 - 40 * y) + rng.normal(0, 2, (H, W))
    img = np.dstack([v, v, v, np.full((H, W), 255.0)]).clip(0, 255).astype(np.uint8)
    im = Image.fromarray(img, "RGBA")
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((0, 0, W - 1, H - 1), r * SS, outline=(90, 90, 90, 255), width=2 * SS)
    d.line((r * SS, 3 * SS, W - r * SS, 3 * SS), fill=(255, 255, 255, 255), width=SS)
    im.putalpha(rounded_mask(W, H, r * SS))
    return down(im, (w, h))


def monitor(size=96, band=16, r_out=18, r_in=8):
    """Hollow bezel for live camera portraits: painted frame, screws, sunken lip."""
    plate = bevel_plate(size, size, r_out, rgb("#2f4950"), screws=False, wear=True, seed=9)
    W = size * SS
    big = plate.resize((W, W), Image.LANCZOS)
    d = ImageDraw.Draw(big)
    B = band * SS
    for sx in (band / 2, size - band / 2):
        for sy in (band / 2, size - band / 2):
            screw(d, sx * SS, sy * SS, 3.6 * SS, seed=int(sx + sy))
    # sunken lip around the hole
    d.rounded_rectangle((B - 3 * SS, B - 3 * SS, W - B + 3 * SS, W - B + 3 * SS), (r_in + 3) * SS, outline=(6, 14, 18, 255), width=3 * SS)
    hole = Image.new("L", (W, W), 255)
    ImageDraw.Draw(hole).rounded_rectangle((B, B, W - B, W - B), r_in * SS, fill=0)
    a = np.minimum(np.array(big.getchannel("A")), np.array(hole))
    big.putalpha(Image.fromarray(a))
    return down(big, (size, size))


def knob(size=36):
    W = size * SS; c = W / 2
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    R = W * .46
    d.ellipse((c - R, c - R + SS, c + R, c + R + SS), fill=(0, 0, 0, 120))
    for i in range(int(R), 0, -1):
        t = i / R
        col = rgb("#f29a2e")
        k = .75 + .45 * (1 - t) ** .8
        d.ellipse((c - i, c - i - SS * (1 - t), c + i, c + i - SS * (1 - t)), fill=tuple(min(255, int(v * k)) for v in col) + (255,))
    d.ellipse((c - R, c - R, c + R, c + R), outline=(70, 35, 8, 255), width=int(1.5 * SS))
    d.ellipse((c - R * .25, c - R * .25, c + R * .25, c + R * .25), fill=(255, 230, 190, 200))
    return down(img, (size, size))


if __name__ == "__main__":
    save(monitor(), "monitor.png")
    save(knob(), "knob.png")
    save(bevel_plate(128, 128, 14, rgb("#2f4950"), seed=1), "plate.png")
    save(bevel_plate(128, 128, 14, rgb("#22363d"), seed=2), "plate_dark.png")
    save(bevel_plate(96, 48, 10, rgb("#3a5961"), screws=False, seed=4), "header.png")
    save(recess(64, 64, 9), "recess.png")
    save(lamp(64), "lamp.png")
    save(glow(128), "glow.png")
    save(bezel(256, .82), "bezel.png")
    save(bezel(128, .78, 0), "bezel_small.png")
    save(face(256), "face.png")
    save(stripe(), "stripe.png")
    save(tile(), "tile.png")
    for kind, base, gl in (("primary", rgb("#f29a2e"), (255, 196, 110)), ("secondary", rgb("#28505a"), (110, 240, 220)), ("go", rgb("#3cc7b2"), (150, 255, 230))):
        save(button(64, 48, 9, base, "normal"), "btn_%s_normal.png" % kind)
        save(button(64, 48, 9, tuple(min(255, int(v * 1.12 + 10)) for v in base), "hover", gl), "btn_%s_hover.png" % kind)
        save(button(64, 48, 9, tuple(int(v * .8) for v in base), "pressed"), "btn_%s_pressed.png" % kind)
    save(button(64, 48, 9, rgb("#1f3036"), "normal"), "btn_disabled.png")
