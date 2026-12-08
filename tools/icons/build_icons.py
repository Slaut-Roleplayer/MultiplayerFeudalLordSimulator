#!/usr/bin/env python3
"""Builds the item icons in assets/icons.

    python3 tools/icons/build_icons.py

Weapons and the shield: "Ancient Armory" by JoeRaig (opengameart.org, CC0), cut out by hand
into assets/icons/source/ancient_armory; metal parts are recoloured by material. Armour is
drawn here in the same flat style (ours). The horse: "pixel horse" by alizard (CC0).
Writes 64x64 icons: kind_form_material.png, shield.png, horse.png.
"""
import colorsys
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "assets" / "icons" / "source"
AA = SRC / "ancient_armory"
OUT = ROOT / "assets" / "icons"
SIZE = 64
OUTLINE = (58, 56, 54, 255)

BONE = (217, 207, 176)
COPPER, BRONZE, IRON, STEEL = (196, 112, 60), (196, 150, 70), (150, 152, 156), (176, 190, 206)
STONE = (140, 134, 126)

# kind -> (form, [(source, metal colour or None, crop of the top share or 1.0)] per material)
WEAPONS = {
    "melee": ("sword", [("club", None, 1.0), ("sword_leaf", COPPER, 1.0), ("sword_leaf", BRONZE, 1.0),
                        ("sword_gladius", IRON, 1.0), ("sword_gladius", STEEL, 1.0)]),
    "polearm": ("spear", [("spear_simple", BONE, 0.45), ("spear_leaf", COPPER, 0.4), ("spear_leaf", BRONZE, 0.4),
                          ("spear_long", IRON, 0.4), ("spear_long", STEEL, 0.4)]),
    "ranged": ("bow", [("bow_simple", None, 1.0), ("bow_simple", None, 1.0), ("bow_recurve", None, 1.0),
                       ("bow_recurve", None, 1.0), ("bow_recurve", None, 1.0)]),
}


def recolour(im: Image.Image, base) -> Image.Image:
    """Grey, light pixels (the metal) take the material's hue, keeping their light."""
    out = im.copy()
    px = out.load()
    bh, bl, bs = colorsys.rgb_to_hls(*[c / 255 for c in base])
    for y in range(out.height):
        for x in range(out.width):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            h, l, s = colorsys.rgb_to_hls(r / 255, g / 255, b / 255)
            if s < 0.12 and l > 0.45:
                nr, ng, nb = colorsys.hls_to_rgb(bh, min(1.0, l * bl / 0.75), bs)
                px[x, y] = (int(nr * 255), int(ng * 255), int(nb * 255), a)
    return out


def weapon_icon(src: str, colour, crop: float) -> Image.Image:
    im = Image.open(AA / f"{src}.png").convert("RGBA")
    if crop < 1.0:
        im = im.crop((0, 0, im.width, int(im.height * crop)))
    if colour is not None:
        im = recolour(im, colour)
    im = im.rotate(-45, resample=Image.BICUBIC, expand=True)  # point up and to the right
    return fit(im)


def fit(im: Image.Image, margin: int = 3) -> Image.Image:
    im = im.crop(im.getchannel("A").getbbox())
    k = (SIZE - 2 * margin) / max(im.width, im.height)
    im = im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.LANCZOS)
    canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    canvas.alpha_composite(im, ((SIZE - im.width) // 2, (SIZE - im.height) // 2))
    return canvas


# --- armour, drawn in the same flat style ----------------------------------------------

S = 256  # drawing size


def torso(d: ImageDraw.ImageDraw, fill, outline=OUTLINE, sleeves=False):
    body = [(70, 40), (100, 30), (128, 46), (156, 30), (186, 40), (206, 70), (200, 110), (186, 112),
            (184, 200), (176, 224), (80, 224), (72, 200), (70, 112), (56, 110), (50, 70)]
    if sleeves:
        body = [(70, 40), (100, 30), (128, 46), (156, 30), (186, 40), (222, 92), (206, 128), (186, 118),
                (184, 200), (176, 224), (80, 224), (72, 200), (70, 118), (50, 128), (34, 92)]
    d.polygon(body, fill=fill, outline=outline, width=9)
    return body


def shade(c, k):
    return tuple(max(0, min(255, int(v * k))) for v in c[:3]) + (255,)


def armour_icon(kind: str, tier: int) -> Image.Image:
    """Draws the armour, then keeps only what falls inside the body (patterns don't spill)
    and redraws the outline on top."""
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    sleeves = (kind == "light" and tier == 0) or (kind == "heavy" and tier == 3)
    _armour(d, kind, tier)
    mask = Image.new("L", (S, S), 0)
    md = ImageDraw.Draw(mask)
    torso(md, 255, outline=255, sleeves=sleeves)
    shoulders = Image.new("L", (S, S), 0)
    sd = ImageDraw.Draw(shoulders)
    if kind == "heavy":
        sd.pieslice((40, 40, 110, 110), 180, 290, fill=255, outline=255, width=7)
        sd.pieslice((146, 40, 216, 110), 250, 360, fill=255, outline=255, width=7)
    if kind == "light" and tier == 0:
        sd.rectangle((80, 200, 180, 240), fill=255)
    mask = Image.composite(Image.new("L", (S, S), 255), mask, shoulders)
    clipped = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    clipped.paste(im, (0, 0), mask)
    d2 = ImageDraw.Draw(clipped)
    torso(d2, None, sleeves=sleeves)
    if kind == "heavy":
        c = [(196, 170, 120), COPPER, BRONZE, IRON, STEEL][tier] + (255,)
        d2.pieslice((40, 40, 110, 110), 180, 290, fill=shade(c, 0.95), outline=OUTLINE, width=7)
        d2.pieslice((146, 40, 216, 110), 250, 360, fill=shade(c, 0.95), outline=OUTLINE, width=7)
    return fit(clipped, 4)


def _armour(d: ImageDraw.ImageDraw, kind: str, tier: int) -> None:
    if kind == "light":
        if tier == 0:  # hide coat
            torso(d, (150, 110, 70, 255), sleeves=True)
            for x, y in [(96, 80), (150, 120), (110, 170), (160, 190), (90, 130)]:
                d.ellipse((x, y, x + 22, y + 14), fill=(120, 86, 52, 255))
            d.line([(84, 224), (92, 236), (104, 224), (116, 238), (128, 224), (142, 236), (156, 224), (168, 238), (176, 224)], fill=OUTLINE, width=6)
        elif tier == 1:  # quilted linen
            torso(d, (226, 214, 184, 255))
            for y in range(70, 220, 22):
                d.line([(76, y), (180, y)], fill=(184, 170, 140, 255), width=4)
            for x in range(96, 180, 26):
                d.line([(x, 60), (x, 220)], fill=(196, 182, 152, 255), width=3)
        else:  # leather, studded, scaled
            torso(d, (128, 84, 52, 255))
            d.line([(128, 50), (128, 222)], fill=(96, 62, 38, 255), width=5)
            d.rectangle((74, 150, 182, 166), fill=(84, 54, 34, 255))
            if tier == 3:
                for y in range(70, 145, 24):
                    for x in range(88, 176, 24):
                        d.ellipse((x - 6, y - 6, x + 6, y + 6), fill=BRONZE + (255,), outline=OUTLINE, width=2)
            if tier == 4:
                for row, y in enumerate(range(62, 146, 16)):
                    for x in range(80 + (row % 2) * 10, 180, 20):
                        d.chord((x - 10, y - 6, x + 10, y + 14), 0, 180, fill=IRON + (255,), outline=OUTLINE, width=2)
    else:
        cols = [(196, 170, 120), COPPER, BRONZE, IRON, STEEL]
        c = cols[tier] + (255,)
        if tier == 2:  # bronze muscle cuirass
            torso(d, c)
            d.arc((82, 70, 132, 120), 200, 340, fill=shade(c, 0.7), width=6)
            d.arc((124, 70, 174, 120), 200, 340, fill=shade(c, 0.7), width=6)
            d.line([(128, 110), (128, 200)], fill=shade(c, 0.75), width=5)
            for y in (140, 170):
                d.arc((100, y - 14, 156, y + 14), 20, 160, fill=shade(c, 0.75), width=5)
        else:
            torso(d, shade(c, 0.85), sleeves=(tier == 3))
            if tier == 3:  # mail: rings
                for row, y in enumerate(range(56, 220, 12)):
                    for x in range(48 + (row % 2) * 6, 214, 12):
                        d.ellipse((x - 5, y - 5, x + 5, y + 5), outline=shade(c, 0.6), width=2)
            else:  # lamellar and scale: rows of plates
                for row, y in enumerate(range(54, 216, 18)):
                    for x in range(72 + (row % 2) * 9, 186, 18):
                        if tier in (1,):
                            d.chord((x - 9, y - 8, x + 9, y + 14), 0, 180, fill=c, outline=OUTLINE, width=2)
                        else:
                            d.rectangle((x - 7, y - 7, x + 7, y + 9), fill=c, outline=OUTLINE, width=2)


def main() -> None:
    for kind, (form, tiers) in WEAPONS.items():
        for m, (src, colour, crop) in enumerate(tiers):
            weapon_icon(src, colour, crop).save(OUT / f"{kind}_{form}_{m}.png")
    for kind in ("light", "heavy"):
        for m in range(5):
            armour_icon(kind, m).save(OUT / f"{kind}_armour_{m}.png")
    fit(Image.open(AA / "shield_round.png").convert("RGBA")).save(OUT / "shield.png")
    horse = Image.open(SRC / "horse_alizard.png").convert("RGBA")
    px = horse.load()
    for y in range(horse.height):
        for x in range(horse.width):
            r, g, b, a = px[x, y]
            if r > 240 and g > 240 and b > 240:
                px[x, y] = (0, 0, 0, 0)
    horse = horse.crop(horse.getchannel("A").getbbox())
    horse = horse.resize((horse.width * 4, horse.height * 4), Image.NEAREST)
    fit(horse).save(OUT / "horse.png")
    print("icons written")


if __name__ == "__main__":
    main()
