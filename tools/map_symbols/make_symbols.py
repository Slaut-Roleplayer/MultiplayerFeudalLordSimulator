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
    "treePines", "treePinesSmall", "treeTall", "bush", "palm", "palmLarge",
    "rocksMountain", "rocksA", "rocksB", "rocks", "rocksTall",
]
INK = (34, 30, 27)
PAD = 8


def fill_inside(img: Image.Image, silhouette: bool = False) -> Image.Image:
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
        for y in (0, h - 1):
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


def main() -> None:
    src = Path(sys.argv[1]) / "PNG" / "Retina"
    dst = Path(__file__).resolve().parents[2] / "assets" / "map_symbols"
    dst.mkdir(parents=True, exist_ok=True)
    tiles = []
    for name in SYMBOLS:
        im = fill_inside(Image.open(src / f"{name}.png"), silhouette=name.startswith("rocks"))
        box = im.getchannel("A").getbbox()
        tiles.append((name, im.crop(box)))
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
