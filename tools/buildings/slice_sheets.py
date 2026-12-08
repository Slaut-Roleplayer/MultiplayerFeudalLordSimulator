#!/usr/bin/env python3
"""Cuts sprite sheets (sprites on transparent ground) into single sprites, row by row.

    python3 tools/buildings/slice_sheets.py OUT_DIR sheet.png [sheet.png ...]

Writes OUT_DIR/<sheet stem>/<row>_<col>.png and a numbered contact sheet per input, to check.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage


def slice_sheet(path: Path, out: Path) -> list:
    im = Image.open(path).convert("RGBA")
    a = np.asarray(im)[:, :, 3] > 24
    # label touching pixels; small loose bits (posts, ladders, pots) join the nearest sprite
    lab, n = ndimage.label(ndimage.binary_dilation(a, iterations=1))
    sizes = ndimage.sum(np.ones_like(lab), lab, range(1, n + 1))
    boxes = ndimage.find_objects(lab)
    big = [k for k in range(n) if sizes[k] >= 600]
    owner = {k: k for k in big}
    for k in range(n):
        if k in owner:
            continue
        ys, xs = boxes[k]
        best, bd = None, 14
        for b in big:
            by, bx = boxes[b]
            dy = max(by.start - ys.stop, ys.start - by.stop, 0)
            dx = max(bx.start - xs.stop, xs.start - bx.stop, 0)
            d = max(dx, dy)
            if d < bd:
                best, bd = b, d
        if best is not None:
            owner[k] = best
    items = []
    imarr = np.asarray(im)
    for b in big:
        parts = [k for k, o in owner.items() if o == b]
        mask = np.isin(lab, [k + 1 for k in parts]) & a
        ys, xs = np.nonzero(mask)
        y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
        crop = imarr[y0:y1, x0:x1].copy()
        crop[:, :, 3] = np.where(mask[y0:y1, x0:x1], crop[:, :, 3], 0)
        items.append((y0, y1, x0, x1, crop))
    # rows: group by vertical centre
    items.sort(key=lambda t: (t[0] + t[1]) / 2)
    rows = []
    for it in items:
        cy = (it[0] + it[1]) / 2
        if rows and abs(cy - rows[-1][0]) < 40:
            rows[-1][1].append(it)
        else:
            rows.append([cy, [it]])
    out.mkdir(parents=True, exist_ok=True)
    names = []
    for r, (_, row) in enumerate(rows):
        row.sort(key=lambda t: t[2])
        for c, it in enumerate(row):
            name = f"{r}_{c}"
            Image.fromarray(it[4], "RGBA").save(out / f"{name}.png")
            names.append((name, it))
    sheet = im.copy()
    bg = Image.new("RGBA", sheet.size, (255, 255, 255, 255))
    bg.alpha_composite(sheet)
    d = ImageDraw.Draw(bg)
    for name, it in names:
        d.text((it[2], it[1] - 4), name, fill=(200, 0, 0, 255))
    bg.save(out / "_contact.png")
    return names


if __name__ == "__main__":
    out = Path(sys.argv[1])
    for p in sys.argv[2:]:
        n = slice_sheet(Path(p), out / Path(p).stem)
        print(Path(p).stem, len(n))
