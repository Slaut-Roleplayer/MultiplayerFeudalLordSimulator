#!/usr/bin/env python3
"""Builds the item icons in assets/icons from the CC0 source icons in assets/icons/source.

    python3 tools/icons/build_icons.py

Sources (all CC0): weapons and armour from "496 pixel art icons for medieval/fantasy RPG" by
Henrique Lazarini (7Soul1); the round shield from "Generic Fantasy RPG Items" by HomoHikka;
the horse from "pixel horse" by alizard (opengameart.org). Metal parts are recoloured by
material. Writes one 34x34 icon per kind and material, named kind_form_material.png, plus
shield.png and horse.png.
"""
import colorsys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "assets" / "icons" / "source"
OUT = ROOT / "assets" / "icons"
SIZE = 34

# material colours (the base of the metal ramp)
BONE = (217, 207, 176)
COPPER, BRONZE, IRON, STEEL = (200, 116, 58), (201, 154, 69), (150, 154, 160), (168, 184, 200)
RAWHIDE = (154, 106, 58)

# kind -> (form, [(source icon, metal colour or None) per material tier])
ICONS = {
    "melee": ("sword", [("W_Mace002", None), ("W_Sword001", COPPER), ("W_Sword001", BRONZE), ("W_Sword001", IRON), ("W_Sword001", STEEL)]),
    "polearm": ("spear", [("W_Spear001", BONE), ("W_Spear001", COPPER), ("W_Spear001", BRONZE), ("W_Spear001", IRON), ("W_Spear001", STEEL)]),
    "ranged": ("bow", [("W_Bow02", None)] * 5),
    "light": ("armour", [("A_Clothing02", None), ("A_Clothing01", None), ("A_Armour01", None), ("A_Armour01", BRONZE), ("A_Armour01", IRON)]),
    "heavy": ("armour", [("A_Armour02", RAWHIDE), ("A_Armour02", COPPER), ("A_Armour02", BRONZE), ("A_Armour02", IRON), ("A_Armour02", STEEL)]),
}


def recolour(im: Image.Image, base) -> Image.Image:
    """Greyish, not-too-dark pixels (the metal) take the material's hue, keeping their light."""
    out = im.copy()
    px = out.load()
    bh, bl, bs = colorsys.rgb_to_hls(*[c / 255 for c in base])
    for y in range(out.height):
        for x in range(out.width):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            h, l, s = colorsys.rgb_to_hls(r / 255, g / 255, b / 255)
            metal = (s < 0.25 or 0.45 < h < 0.72) and l > 0.25  # grey or steely blue
            if metal:
                nl = min(1.0, l * (bl / 0.62))
                nr, ng, nb = colorsys.hls_to_rgb(bh, nl, max(bs, 0.15) if base != STEEL else bs)
                px[x, y] = (int(nr * 255), int(ng * 255), int(nb * 255), a)
    return out


def fit(im: Image.Image) -> Image.Image:
    im = im.crop(im.getchannel("A").getbbox())
    k = min(1.0, (SIZE - 2) / max(im.width, im.height))
    if k < 1.0:
        im = im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.NEAREST)
    canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    canvas.alpha_composite(im, ((SIZE - im.width) // 2, (SIZE - im.height) // 2))
    return canvas


def outline(im: Image.Image, colour=(34, 26, 20, 255)) -> Image.Image:
    """A one-pixel dark outline, as the 7Soul icons have."""
    out = Image.new("RGBA", im.size, (0, 0, 0, 0))
    a = im.getchannel("A").load()
    o = out.load()
    for y in range(im.height):
        for x in range(im.width):
            if a[x, y] > 0:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < im.width and 0 <= ny < im.height and a[nx, ny] > 0:
                    o[x, y] = colour
                    break
    out.alpha_composite(im)
    return out


def main() -> None:
    for kind, (form, tiers) in ICONS.items():
        for m, (src, colour) in enumerate(tiers):
            im = Image.open(SRC / f"{src}.png").convert("RGBA")
            if colour is not None:
                im = recolour(im, colour)
            fit(im).save(OUT / f"{kind}_{form}_{m}.png")
    fit(Image.open(SRC / "shield_homohikka.png").convert("RGBA")).save(OUT / "shield.png")
    horse = Image.open(SRC / "horse_alizard.png").convert("RGBA")
    px = horse.load()
    for y in range(horse.height):
        for x in range(horse.width):
            r, g, b, a = px[x, y]
            if r > 240 and g > 240 and b > 240:
                px[x, y] = (0, 0, 0, 0)
    outline(fit(horse)).save(OUT / "horse.png")
    print("icons written")


if __name__ == "__main__":
    main()
