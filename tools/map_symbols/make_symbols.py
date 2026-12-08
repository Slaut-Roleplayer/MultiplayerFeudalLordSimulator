#!/usr/bin/env python3
"""Builds the map's terrain symbols (trees, mountains) from Kenney's Cartography Pack (CC0).

    python3 tools/map_symbols/make_symbols.py <path to the unzipped pack>

The pack's symbols are ink outlines with see-through insides. Each one gets its inside filled
(white, so the game can tint it with the land's colour) so symbols drawn in front hide the ones
behind: that is what lets hundreds of trees stack up into a forest. Writes
assets/map_symbols/symbols.png (an atlas) and symbols.json (each symbol's rectangle).
"""
import json
import sys
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image

SYMBOLS = [
    "treePine", "treePineLarge", "treePineTall", "treePineTallLarge", "treePineTallLow",
    "treePines", "bush", "palm", "palmLarge",
    "rocksMountain", "rocksA", "rocksB", "rocks", "rocksTall",
    "house", "houseSmall", "houseChimney", "houseTall", "houses", "houseViking", "stable",
    "tower", "towerLow", "well",
]
# Drawn here, in the pack's ink style: leafy trees (the pack has none that look right).
ROUND_TREES = 5
INK = (34, 30, 27)
PAD = 8


def fill_inside(img: Image.Image, silhouette: bool = False, closed_bottom: bool = False) -> Image.Image:
    """Fills what the outline encloses. Mountains are open at the bottom, so for them
    (silhouette=True) everything below the top outline counts as inside."""
    a = np.asarray(img.convert("RGBA"))[:, :, 3].astype(np.float32) / 255.0
    h, w = a.shape
    if silhouette:
        inside = np.zeros((h, w), bool)
        for x in range(w):
            ys = np.nonzero(a[:, x] >= 0.5)[0]
            if ys.size:
                inside[ys[0]:, x] = True
        im = np.asarray(_compose(a, inside)).astype(np.float32)
        # the fill has no bottom outline: fade it out into the land over the lowest fifth
        rows = np.clip((h - 1 - np.arange(h)) / (0.2 * h), 0.0, 1.0)[:, None]
        fill_only = 1.0 - a
        im[:, :, 3] = im[:, :, 3] * (a + fill_only * rows)
        return Image.fromarray(im.clip(0, 255).astype(np.uint8), "RGBA")
    open_ = a < 0.5
    outside = np.zeros((h, w), bool)
    q = deque()
    for x in range(w):
        for y in ((0,) if closed_bottom else (0, h - 1)):
            if open_[y, x] and not outside[y, x]:
                outside[y, x] = True
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if open_[y, x] and not outside[y, x]:
                outside[y, x] = True
                q.append((y, x))
    while q:
        y, x = q.popleft()
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            ny, nx = y + dy, x + dx
            if 0 <= ny < h and 0 <= nx < w and open_[ny, nx] and not outside[ny, nx]:
                outside[ny, nx] = True
                q.append((ny, nx))
    return _compose(a, ~outside)


def _compose(a: np.ndarray, inside: np.ndarray) -> Image.Image:
    h, w = a.shape
    out = np.zeros((h, w, 4), np.float32)
    for c in range(3):
        out[:, :, c] = 255.0 * (1 - a) + INK[c] * a  # white fill under the ink
    out[:, :, 3] = np.where(inside, 1.0, a) * 255.0
    # outside the outline, the antialiased edge is ink only
    for c in range(3):
        out[:, :, c] = np.where(inside, out[:, :, c], INK[c])
    return Image.fromarray(out.clip(0, 255).astype(np.uint8), "RGBA")


def round_tree(seed: int) -> Image.Image:
    """A leafy tree: a lumpy round crown on a short trunk, as an ink outline."""
    rng = np.random.default_rng(seed)
    S = 4  # supersampling
    w, h = 128 * S, 140 * S
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    cx, cy, R = w / 2, 62 * S, 40 * S * rng.uniform(0.85, 1.05)
    crown = np.zeros((h, w), bool)
    lobes = []
    n = int(rng.integers(8, 11))
    for k in range(n):
        ang = k / n * 2 * np.pi + rng.uniform(-0.2, 0.2)
        d = R * rng.uniform(0.6, 0.7)
        r = R * rng.uniform(0.34, 0.44)
        lobes.append((cx + np.cos(ang) * d, cy + np.sin(ang) * d * 0.85, r))
    lobes.append((cx, cy, R * 0.6))
    line = 5.5 * S
    outer = np.zeros((h, w), bool)
    for x0, y0, r in lobes:
        dist = np.hypot(xx - x0, yy - y0)
        crown |= dist < r
        outer |= dist < r + line
    ink = outer & ~crown
    # trunk: two lines from under the crown down to the ground
    # a short trunk that widens a little at the foot
    top = cy + R * 0.7
    bottom = cy + R + 16 * S
    tw = 5 * S * rng.uniform(0.9, 1.15)
    for side in (-1, 1):
        x = cx + side * (tw + (yy - top).clip(0) / (bottom - top) * 2.5 * S)
        ink |= (np.abs(xx - x) < line / 2) & (yy > top) & (yy < bottom) & ~crown
    # a nick of shade low on the crown's right side
    x0, y0 = cx + R * 0.35, cy + R * 0.25
    dist = np.hypot(xx - x0, yy - y0)
    ink |= (np.abs(dist - R * 0.3) < line * 0.4) & (xx > x0) & (yy > y0 - R * 0.1) & crown
    a = Image.fromarray((ink * 255).astype(np.uint8), "L").resize((w // S, h // S), Image.LANCZOS)
    im = Image.new("RGBA", a.size, INK + (0,))
    im.putalpha(a)
    return im


def main() -> None:
    src = Path(sys.argv[1]) / "PNG" / "Retina"
    dst = Path(__file__).resolve().parents[2] / "assets" / "map_symbols"
    dst.mkdir(parents=True, exist_ok=True)
    tiles = []
    for name in SYMBOLS:
        raw = Image.open(src / f"{name}.png").convert("RGBA")
        raw = raw.crop(raw.getchannel("A").getbbox())  # the outline touches the bottom edge
        im = fill_inside(raw, silhouette=name.startswith("rocks"),
            closed_bottom=name.startswith(("house", "stable", "tower", "well")))
        box = im.getchannel("A").getbbox()
        tiles.append((name, im.crop(box)))
    for k in range(ROUND_TREES):
        im = fill_inside(round_tree(101 + k))
        tiles.append((f"treeRound{k + 1}", im.crop(im.getchannel("A").getbbox())))
    # one row per symbol height class is plenty: simple shelf packing
    width = 1024
    x = y = shelf = 0
    rects = {}
    for name, im in tiles:
        if x + im.width + PAD > width:
            x, y, shelf = 0, y + shelf + PAD, 0
        rects[name] = [x, y, im.width, im.height]
        x += im.width + PAD
        shelf = max(shelf, im.height)
    height = 1 << (y + shelf).bit_length()
    atlas = Image.new("RGBA", (width, height), INK + (0,))
    for name, im in tiles:
        r = rects[name]
        atlas.paste(im, (r[0], r[1]))
    atlas.save(dst / "symbols.png")
    (dst / "symbols.json").write_text(json.dumps({"size": [width, height], "symbols": rects}, indent=1))
    print(f"{len(rects)} symbols, atlas {width}x{height}")


if __name__ == "__main__":
    main()
