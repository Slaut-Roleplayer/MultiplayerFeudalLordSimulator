#!/usr/bin/env python3
"""Builds the buildings atlas from the sprite sheets in assets/buildings/sheets.

    python3 tools/buildings/build_atlas.py

Each sheet is cut into sprites (slice_sheets.py), every sprite is scaled down by SCALE and
packed into assets/buildings/buildings.png; buildings.json lists each sprite as
"<sheet>/<row>_<col>": [x, y, w, h] in the atlas and its size on the sheet. Which sprite is a
house, a shed or a temple, and which people builds what, is in data/campaign/building_styles.json.
"""
import json
import sys
import tempfile
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).parent))
from slice_sheets import slice_sheet  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
SHEETS = ROOT / "assets" / "buildings" / "sheets"
OUT = ROOT / "assets" / "buildings"
SCALE = 0.6
PAD = 4
WIDTH = 2048


def main() -> None:
    tiles = []
    with tempfile.TemporaryDirectory() as tmp:
        for sheet in sorted(SHEETS.glob("*.png")):
            for name, it in slice_sheet(sheet, Path(tmp) / sheet.stem):
                im = Image.fromarray(it[4], "RGBA")
                small = im.resize((max(1, round(im.width * SCALE)), max(1, round(im.height * SCALE))), Image.LANCZOS)
                tiles.append((f"{sheet.stem}/{name}", small, im.size))
    tiles.sort(key=lambda t: -t[1].height)
    x = y = shelf = 0
    rects = {}
    for key, im, src in tiles:
        if x + im.width + PAD > WIDTH:
            x, y, shelf = 0, y + shelf + PAD, 0
        rects[key] = [x, y, im.width, im.height, src[0], src[1]]
        x += im.width + PAD
        shelf = max(shelf, im.height)
    height = 1 << (y + shelf).bit_length()
    atlas = Image.new("RGBA", (WIDTH, height), (0, 0, 0, 0))
    for key, im, _ in tiles:
        r = rects[key]
        atlas.paste(im, (r[0], r[1]))
    atlas.save(OUT / "buildings.png")
    (OUT / "buildings.json").write_text(json.dumps({"size": [WIDTH, height], "sprites": rects}, indent=0))
    print(f"{len(rects)} sprites, atlas {WIDTH}x{height}")


if __name__ == "__main__":
    main()
