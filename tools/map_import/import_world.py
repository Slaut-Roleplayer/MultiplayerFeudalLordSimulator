"""Turn a ClaudeTooling world (hex-grid geography + settlement database) into campaign-map data.

    python tools/map_import/import_world.py <worlds/map folder> [--out data/campaign]

Writes:
  map.png     the painted map (land, sea, relief, rivers), PX pixels per map unit
  world.json  factions, clans, settlements (towns, castles, villages bound to them), meta
  nav.json    one cell per map unit (base64 bytes): land movement cost x10 (0 = water),
              river class crossing the cell (0-4), water kind (0 land, 1 sea, 2 lake, 3 salt lake)

Map units: one unit is one hex column in the source, so the source map is 500 units wide.
The world is squashed horizontally by SQUASH so the continent is less stretched.

Needs numpy, scipy and Pillow.
"""
import argparse
import base64
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

SQUASH = 0.6          # horizontal compression of the source map
PX = 10               # pixels per map unit in map.png
ROW = math.sqrt(3) / 2  # vertical distance between hex rows, in units
WARP = 0.6           # how far coasts and biome edges wander from the hex grid, in units
SEED = 3

TOWN_TARGET = 64
CASTLE_TARGET = 84
CENTRE_SPACING = 4.5  # minimum distance between towns and castles, in squashed units
VILLAGE_RADIUS = 14.0

# Painter's palette per biome id (see geography.json legend).
BIOME_RGB = {
    0: (39, 72, 96), 1: (61, 104, 128), 2: (78, 124, 146), 3: (150, 186, 184),
    4: (232, 236, 238), 5: (164, 168, 146), 6: (82, 108, 74), 7: (166, 166, 120),
    8: (86, 122, 66), 9: (66, 106, 70), 10: (146, 163, 92), 11: (186, 173, 114),
    12: (217, 196, 143), 13: (230, 223, 205), 14: (168, 154, 100), 15: (184, 175, 101),
    16: (70, 118, 60), 17: (52, 96, 52), 18: (108, 126, 90), 19: (142, 152, 112),
    20: (210, 208, 200),
}
WATER_BIOMES = (0, 1, 2, 3)
RELIEF_COST = {0: 0.0, 1: 1.0, 2: 1.5, 3: 2.5, 4: 5.0}


# --- noise -----------------------------------------------------------------

def _hash(ix, iy, seed):
    v = np.sin(ix * 127.1 + iy * 311.7 + seed * 74.7) * 43758.5453
    return v - np.floor(v)


def value_noise(x, y, seed):
    ix, iy = np.floor(x), np.floor(y)
    fx, fy = x - ix, y - iy
    fx = fx * fx * (3 - 2 * fx)
    fy = fy * fy * (3 - 2 * fy)
    a = _hash(ix, iy, seed)
    b = _hash(ix + 1, iy, seed)
    c = _hash(ix, iy + 1, seed)
    d = _hash(ix + 1, iy + 1, seed)
    return (a + (b - a) * fx) + ((c + (d - c) * fx) - (a + (b - a) * fx)) * fy


def fbm(x, y, seed, freq=0.35, octaves=4):
    total, amp, norm = 0.0, 1.0, 0.0
    for o in range(octaves):
        total = total + amp * (value_noise(x * freq, y * freq, seed + o * 13) - 0.5)
        norm += amp
        amp *= 0.5
        freq *= 2.1
    return total / norm * 2.0  # roughly -1..1


# --- hex lookup ------------------------------------------------------------

def hex_centre(q, r):
    """Source hex (column q, row r, odd-r layout) -> squashed map units."""
    return ((q + 0.5 * (r & 1)) * SQUASH, r * ROW)


def lookup(xu, yu, cols, rows, warp=True):
    """Squashed map units -> flat hex index (-1 outside the grid)."""
    if warp:
        dx = fbm(xu, yu, SEED) * WARP
        dy = fbm(xu + 91.7, yu - 37.3, SEED + 50) * WARP
        xu, yu = xu + dx, yu + dy
    x = xu / SQUASH
    y = yu
    size = 1 / math.sqrt(3)
    qa = (math.sqrt(3) / 3 * x - y / 3) / size
    ra = (2 / 3 * y) / size
    # cube rounding
    cx, cz = qa, ra
    cy = -cx - cz
    rx, ry, rz = np.round(cx), np.round(cy), np.round(cz)
    dx_, dy_, dz_ = np.abs(rx - cx), np.abs(ry - cy), np.abs(rz - cz)
    fix_x = (dx_ > dy_) & (dx_ > dz_)
    fix_y = ~fix_x & (dy_ > dz_)
    rx = np.where(fix_x, -ry - rz, rx)
    ry = np.where(fix_y, -rx - rz, ry)
    rz = np.where(~fix_x & ~fix_y, -rx - ry, rz)
    row = rz.astype(np.int64)
    col = (rx + (rz - (row & 1)) / 2).astype(np.int64)
    inside = (col >= 0) & (col < cols) & (row >= 0) & (row < rows)
    return np.where(inside, row * cols + col, -1)


# --- settlements -------------------------------------------------------------

def pick_settlements(data, civs):
    alive = [s for s in data["settlements"] if s["status"] == "alive"]
    for s in alive:
        s["x"], s["y"] = hex_centre(s["q"], s["r"])

    def far_enough(s, chosen):
        return all((s["x"] - c["x"]) ** 2 + (s["y"] - c["y"]) ** 2 >= CENTRE_SPACING ** 2 for c in chosen)

    centres = []

    def take(candidates, role, limit):
        n = 0
        for c in candidates:
            if n >= limit:
                break
            if c.get("role") or not far_enough(c, centres):
                continue
            c["role"] = role
            centres.append(c)
            n += 1

    # Each people gets towns and castles in proportion to the square root of its size,
    # so small peoples still have a realm and big ones don't swallow the map.
    groups = sorted({s["group"] for s in alive})
    size = {g: math.sqrt(sum(1 for s in alive if s["group"] == g)) for g in groups}
    total = sum(size.values())
    nomads = {g for g in groups if sum(1 for s in alive if s["group"] == g and s["kind"] == "camp")
              > 0.4 * sum(1 for s in alive if s["group"] == g)}
    pop = lambda s: -s["population"]
    town_rank = {"city": 0, "port": 1, "town": 2, "camp": 2}
    for g in groups:
        mine = [s for s in alive if s["group"] == g]
        tq = max(1, round(TOWN_TARGET * size[g] / total))
        cq = max(2, round(CASTLE_TARGET * size[g] / total))
        towns = [s for s in mine if s["kind"] in ("city", "port", "town")
                 or (s["kind"] == "camp" and s["population"] >= (3000 if g in nomads else 15000))]
        take(sorted(towns, key=lambda s: (town_rank[s["kind"]], pop(s))), "town", tq)
        forts = sorted([s for s in mine if s["kind"] in ("fort", "outpost")], key=pop)
        walled = sorted([s for s in mine if s["kind"] in ("town", "port") and "wall" in s.get("defences", "")], key=pop)
        others = sorted([s for s in mine if s["kind"] in ("town", "camp", "village", "mine")], key=pop)
        take(forts + walled + others, "castle", cq)

    # Villages: everything else that people live in, bound to the nearest centre with room.
    pool = [s for s in alive if not s.get("role") and s["kind"] in ("village", "hamlet", "camp", "town", "mine")
            and s["population"] >= 200]
    def wanted(c):
        if c["role"] == "town":
            return 3 + min(2, int(c["population"] // 25000))
        return 1 + min(2, int(c["population"] // 2500))
    for c in centres:
        c["villages"] = []
        c["want"] = wanted(c)
    pairs = []
    for v in pool:
        for c in centres:
            d = math.hypot(v["x"] - c["x"], v["y"] - c["y"])
            if d <= VILLAGE_RADIUS:
                pen = 0.0 if v["civ"] == c["civ"] else (2.0 if v["group"] == c["group"] else 6.0)
                pairs.append((d + pen, v["id"], c["id"]))
    pairs.sort()
    by_id = {s["id"]: s for s in alive}
    for _, vid, cid in pairs:
        v, c = by_id[vid], by_id[cid]
        if v.get("role") or len(c["villages"]) >= c["want"]:
            continue
        v["role"] = "village"
        v["bound_to"] = cid
        c["villages"].append(vid)
    kept = [s for s in alive if s.get("role")]
    # Every settlement we don't show joins the nearest kept one of its own people as its
    # district, so its people, fields, herds and mines stay in the economy.
    for s in kept:
        s["district"] = []
    for s in alive:
        if s.get("role"):
            continue
        best, best_d = None, 1e9
        for k in kept:
            d = math.hypot(s["x"] - k["x"], s["y"] - k["y"]) + (0 if k["group"] == s["group"] else 25)
            if d < best_d:
                best, best_d = k, d
        best["district"].append({"pop": s["population"], "livelihood": s.get("livelihood", ""),
                                 "food": s.get("food") or "feeds itself", "produces": s.get("produces") or []})
    return kept


# --- painting ----------------------------------------------------------------

def _soft(img, mask, sigma):
    """Blur img inside mask only, so colours don't bleed across the coast."""
    m = ndimage.gaussian_filter(mask.astype(np.float32), sigma) + 1e-4
    out = np.empty_like(img)
    for ch in range(img.shape[2]):
        out[..., ch] = ndimage.gaussian_filter(img[..., ch] * mask, sigma) / m
    return out


def paint(geo, wu, hu, cols, rows):
    """Biome colours with organic edges: each pixel takes the biome that dominates
    a blurred neighbourhood, so hex outlines turn into rounded, wandering borders."""
    biome = geo["biome"].ravel()
    sea = geo["sea"].ravel()
    fw, fh = wu * PX, hu * PX
    b = np.zeros((fh, fw), dtype=np.int16)
    seamask = np.zeros((fh, fw), dtype=bool)
    xs = (np.arange(fw) + 0.5) / PX
    for y0 in range(0, fh, 400):
        y1 = min(fh, y0 + 400)
        ys = (np.arange(y0, y1) + 0.5) / PX
        X, Y = np.meshgrid(xs, ys)
        idx = lookup(X, Y, cols, rows)
        b[y0:y1] = np.where(idx >= 0, biome[np.maximum(idx, 0)], 0)
        seamask[y0:y1] = (idx < 0) | sea[np.maximum(idx, 0)]

    sigma = PX * 0.55
    best = np.full((fh, fw), -1.0, dtype=np.float32)
    cls = np.zeros((fh, fw), dtype=np.int16)
    for c in np.unique(b):
        m = ndimage.gaussian_filter((b == c).astype(np.float32), sigma)
        better = m > best
        best[better] = m[better]
        cls[better] = c

    # coast: a smooth water field, thresholded with a little noise for a hand-drawn line
    water_p = ndimage.gaussian_filter(np.isin(b, WATER_BIOMES).astype(np.float32), sigma)
    water_f = np.clip((water_p - 0.5) * 3.0 + 0.5, 0, 1)
    sea_f = ndimage.gaussian_filter(seamask.astype(np.float32), sigma)

    rgb_table = np.array([BIOME_RGB.get(int(i), (255, 0, 255)) for i in range(32)], dtype=np.float32) / 255.0
    col = rgb_table[cls]
    land = (water_f < 0.5).astype(np.float32)
    land_col = _soft(col, land, PX * 0.35)
    water_col = _soft(col, 1 - land, PX * 0.35)
    rgb = land_col * (1 - water_f[..., None]) + water_col * water_f[..., None]
    return rgb, water_f, sea_f


def shade(rgb, geo, wu, hu, cols, rows, water_f):
    fw, fh = wu * PX, hu * PX
    elev = geo["elevation"].ravel()
    xs = (np.arange(fw) + 0.5) / PX
    ys = (np.arange(fh) + 0.5) / PX
    X, Y = np.meshgrid(xs, ys)
    idx = lookup(X, Y, cols, rows)
    e = np.where(idx >= 0, elev[np.maximum(idx, 0)], 0.0).astype(np.float32)
    e = np.maximum(e, 0.0)
    e = ndimage.gaussian_filter(e, sigma=PX * 0.8)
    gy, gx = np.gradient(e)
    # light from the north-west
    light = (-gx * 0.7 - gy * 0.7) / (PX * 12.0)
    s = np.clip(1.0 + light, 0.45, 1.45)
    land = 1.0 - water_f
    rgb = rgb * (1.0 + (s[..., None] - 1.0) * land[..., None])
    # altitude tint: highlands a little paler
    alt = np.clip(e / 3500.0, 0, 1)
    rgb = rgb * (1 - 0.18 * alt[..., None] * land[..., None]) + 0.18 * alt[..., None] * land[..., None] * np.array([0.93, 0.92, 0.88])
    return np.clip(rgb, 0, 1)


def sea_and_coast(rgb, water_f, sea_f):
    land = water_f < 0.5
    dist = ndimage.distance_transform_edt(~land).astype(np.float32)  # distance into water
    sea = sea_f > 0.5
    # deeper water darker, shallows lighter, classic ripple lines along the coast
    shallow = np.clip(1.0 - dist / (PX * 3.5), 0, 1)
    tint = np.array([0.36, 0.55, 0.64], dtype=np.float32)
    rgb = np.where(sea[..., None], rgb * (1 - 0.35 * shallow[..., None]) + tint * 0.35 * shallow[..., None], rgb)
    for d, a in ((PX * 0.55, 0.32), (PX * 1.1, 0.22), (PX * 1.8, 0.13)):
        line = np.clip(1.0 - np.abs(dist - d) / 0.9, 0, 1) * sea
        rgb = rgb * (1 - a * line[..., None]) + a * line[..., None] * np.array([0.82, 0.88, 0.86])
    # dark ink coastline (sea and lakes)
    landf = 1.0 - water_f
    edge = np.clip(1.0 - np.abs(landf - 0.5) * 2.2, 0, 1)
    edge = ndimage.gaussian_filter(edge, 0.6)
    ink = np.array([0.16, 0.17, 0.16])
    rgb = rgb * (1 - 0.75 * edge[..., None]) + 0.75 * edge[..., None] * ink
    return rgb


def paper(rgb, fw, fh):
    rng = np.random.default_rng(SEED)
    grain = ndimage.gaussian_filter(rng.normal(0, 1, (fh, fw)).astype(np.float32), 1.2)
    grain = grain / (np.abs(grain).max() + 1e-6)
    blot = fbm(*np.meshgrid(np.arange(fw) / PX, np.arange(fh) / PX), SEED + 99, freq=0.05, octaves=3)
    return np.clip(rgb * (1 + 0.035 * grain[..., None] + 0.05 * blot[..., None]), 0, 1)


def draw_rivers(img, geo, cols):
    """Draws rivers of class 2+ and returns them as [(points in px, [class per point])]."""
    river = geo["river"].ravel()
    down = geo["downstream"].ravel()
    sea = geo["sea"].ravel()
    lake = geo["lake"].ravel()
    draw = ImageDraw.Draw(img, "RGBA")
    width = {1: 0.9, 2: 1.6, 3: 2.6, 4: 3.6}
    colour = (52, 92, 120, 235)
    lines = []
    sources = [i for i in range(river.size) if river[i] >= 2]
    has_up = set(int(down[i]) for i in sources if down[i] >= 0)
    starts = [i for i in sources if i not in has_up]
    done = set()
    for s in starts:
        chain = [s]
        i = s
        while True:
            j = int(down[i])
            if j < 0 or j in done:
                if j >= 0:
                    chain.append(j)
                break
            chain.append(j)
            if sea[j] or lake[j]:
                break
            done.add(j)
            i = j
        pts = []
        for k in chain:
            q, r = k % cols, k // cols
            x, y = hex_centre(q, r)
            pts.append((x * PX, y * PX))
        if len(pts) > 4:  # drop every other hex centre: removes the hex zigzag
            pts = pts[:1] + pts[1:-1:2] + pts[-1:]
        # Chaikin smoothing
        for _ in range(4):
            if len(pts) < 3:
                break
            sm = [pts[0]]
            for a, b in zip(pts[:-1], pts[1:]):
                sm.append((0.75 * a[0] + 0.25 * b[0], 0.75 * a[1] + 0.25 * b[1]))
                sm.append((0.25 * a[0] + 0.75 * b[0], 0.25 * a[1] + 0.75 * b[1]))
            sm.append(pts[-1])
            pts = sm
        # width grows downstream: draw segment by segment
        cls = [int(river[k]) for k in chain]
        n = len(pts)
        lines.append((pts, [cls[min(len(cls) - 1, int(t / max(1, n - 1) * len(cls)))] for t in range(n)]))
        for t in range(n - 1):
            c = cls[min(len(cls) - 1, int(t / max(1, n - 1) * len(cls)))]
            wpx = max(1, int(round(width.get(c, 1.0) * PX / 10 * 1.4)))
            draw.line([pts[t], pts[t + 1]], fill=colour, width=wpx, joint="curve")
    return lines


def rasterize_rivers(lines, wu, hu):
    """Marks every cell a drawn river passes through with the river's class."""
    grid = np.zeros((hu, wu), dtype=np.uint8)
    for pts, cls in lines:
        for t in range(len(pts) - 1):
            (x0, y0), (x1, y1) = pts[t], pts[t + 1]
            steps = max(1, int(math.hypot(x1 - x0, y1 - y0) / 2.0))
            for k in range(steps + 1):
                x = x0 + (x1 - x0) * k / steps
                y = y0 + (y1 - y0) * k / steps
                cx, cy = int(x / PX), int(y / PX)
                if 0 <= cx < wu and 0 <= cy < hu:
                    grid[cy, cx] = max(grid[cy, cx], cls[t])
    return grid


# --- navigation grid -------------------------------------------------------------

def nav_grid(geo, wu, hu, cols, rows, water_f, sea_f):
    """Per cell: land movement cost x10 (0 on water) and water kind, sampled so that
    land and water match the painted map exactly."""
    biome = geo["biome"].ravel()
    relief = geo["relief"].ravel()
    move = {int(k): v["move"] for k, v in json.loads(LEGEND)["biome"].items()}
    xs = np.arange(wu) + 0.5
    ys = np.arange(hu) + 0.5
    X, Y = np.meshgrid(xs, ys)
    idx = lookup(X, Y, cols, rows)
    cost = np.zeros((hu, wu), dtype=np.uint8)
    water = np.zeros((hu, wu), dtype=np.uint8)
    for (yy, xx), i in np.ndenumerate(idx):
        py, px = min(int((yy + 0.5) * PX), water_f.shape[0] - 1), min(int((xx + 0.5) * PX), water_f.shape[1] - 1)
        if water_f[py, px] >= 0.5:
            b = int(biome[i]) if i >= 0 else 0
            water[yy, xx] = 1 if sea_f[py, px] >= 0.5 else (3 if b == 3 else 2)
            continue
        m = move.get(int(biome[i])) if i >= 0 else None
        if m is None:
            m = 1.5  # painted as shore but the hex below is water: rough ground
        c = m * RELIEF_COST.get(int(relief[i]) if i >= 0 else 1, 1.0) or 1.5
        cost[yy, xx] = max(1, min(255, int(round(c * 10))))
    return cost, water


LEGEND = "{}"


def main():
    global LEGEND
    ap = argparse.ArgumentParser()
    ap.add_argument("src", help="the world's worlds/map folder")
    ap.add_argument("--out", default=str(Path(__file__).resolve().parents[2] / "data" / "campaign"))
    args = ap.parse_args()
    src, out = Path(args.src), Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    geo = dict(np.load(src / "geography.npz"))
    gjson = json.loads((src / "geography.json").read_text(encoding="utf-8"))
    LEGEND = json.dumps(gjson["legend"])
    rows, cols = geo["biome"].shape
    terr = json.loads((src / "territory.json").read_text(encoding="utf-8"))
    sdata = json.loads((src / "settlements.json").read_text(encoding="utf-8"))
    civs = {c["id"]: c for c in sdata["civs"]}

    wu = int(math.ceil((cols + 0.5) * SQUASH))
    hu = int(math.ceil(rows * ROW + 1))
    print(f"map: {wu} x {hu} units, {wu * PX} x {hu * PX} px")

    rgb, water_f, sea_f = paint(geo, wu, hu, cols, rows)
    rgb = shade(rgb, geo, wu, hu, cols, rows, water_f)
    rgb = sea_and_coast(rgb, water_f, sea_f)
    rgb = paper(rgb, wu * PX, hu * PX)
    img = Image.fromarray((rgb * 255).astype(np.uint8))
    river_lines = draw_rivers(img, geo, cols)
    img.save(out / "map.png", optimize=True)
    print("painted map.png")

    # Settlements, moved onto dry land if the wandering coast put them in the water.
    chosen = pick_settlements(sdata, civs)
    land = water_f < 0.5
    dist, (iy, ix) = ndimage.distance_transform_edt(~land, return_indices=True)
    nav, water = nav_grid(geo, wu, hu, cols, rows, water_f, sea_f)
    rivers = rasterize_rivers(river_lines, wu, hu)
    rivers[water > 0] = 0
    # Not on the hex centre: a random spot inside the hex, the same every import.
    for s in chosen:
        rng = np.random.default_rng(int(s["id"]) * 7919 + 17)
        s["x"] += rng.uniform(-0.22, 0.22)
        s["y"] += rng.uniform(-0.3, 0.3)
    for s in chosen:
        px, py = int(s["x"] * PX), int(s["y"] * PX)
        px, py = min(max(px, 0), wu * PX - 1), min(max(py, 0), hu * PX - 1)
        if not land[py, px]:
            ly, lx = int(iy[py, px]), int(ix[py, px])
            # step a little further inland so the marker sits clear of the shore
            s["x"], s["y"] = (lx + (lx - px) * 0.3) / PX, (ly + (ly - py) * 0.3) / PX
        # same rounding as world.json, so the game sees the same cell
        cx = min(wu - 1, int(round(s["x"] * PX, 1) // PX))
        cy = min(hu - 1, int(round(s["y"] * PX, 1) // PX))
        if nav[cy, cx] == 0:
            nav[cy, cx] = 10  # a settlement always stands on land
            water[cy, cx] = 0

    groups = terr["config"]["groups"]
    factions = [{"id": g, "name": v["name"], "colour": v["colour"]} for g, v in groups.items()]
    used_civs = sorted({s["civ"] for s in chosen})
    clans = [{"id": c, "name": civs[c]["name"], "kind": civs[c]["kind"], "faction": civs[c]["group"]} for c in used_civs]
    settlements = []
    for s in sorted(chosen, key=lambda s: s["id"]):
        settlements.append({
            "id": s["id"], "name": s["name"], "role": s["role"], "source_kind": s["kind"],
            "x": round(s["x"] * PX, 1), "y": round(s["y"] * PX, 1),
            "clan": s["civ"], "faction": s["group"], "population": s["population"],
            "defences": s.get("defences", ""), "livelihood": s.get("livelihood", ""),
            "note": s.get("note", ""),
            "produces": s.get("produces") or [], "food": s.get("food") or "feeds itself",
            "district": s.get("district", []),
            "villages": s.get("villages", []), "bound_to": s.get("bound_to", 0),
        })
    world = {
        "meta": {
            "source": "ClaudeTooling world, year 1500",
            "px_per_unit": PX, "squash": SQUASH, "units": [wu, hu],
            "km_per_unit_y": 8.0, "km_per_unit_x": round(8.0 / SQUASH, 2),
        },
        "factions": factions, "clans": clans, "settlements": settlements,
    }
    (out / "world.json").write_text(json.dumps(world, ensure_ascii=False, indent=0), encoding="utf-8")
    (out / "nav.json").write_text(json.dumps({
        "width": wu, "height": hu, "cell_px": PX,
        "note": "cost: land movement cost x10, 0 on water. river: class of river through the cell (2 river, 3 navigable, 4 great). water: 0 land, 1 sea, 2 lake, 3 salt lake.",
        "cost": base64.b64encode(nav.tobytes()).decode(),
        "river": base64.b64encode(rivers.tobytes()).decode(),
        "water": base64.b64encode(water.tobytes()).decode(),
    }), encoding="utf-8")
    roles = [s["role"] for s in settlements]
    print(f"settlements: {roles.count('town')} towns, {roles.count('castle')} castles, {roles.count('village')} villages")


if __name__ == "__main__":
    main()
