"""Turn a ClaudeTooling world (hex-grid geography + settlement database) into campaign-map data.

    python tools/map_import/import_world.py <worlds/map folder> [--out data/campaign]

Writes:
  nav.json    one entry per hex of the source grid (index r * cols + q): terrain cost, river
              class, water kind and biome, plus a smoothed relief raster for shading.
              The game paints the map itself from this, hex by hex.
  rivers.json rivers as chains of hexes, each saying where it ends (sea, lake, another river)
  world.json  factions, clans, settlements (towns, castles, villages bound to them), meta

Map units: one unit is one hex column in the source, so the source map is 500 units wide.
The world is squashed horizontally by SQUASH so the continent is less stretched.

Needs numpy and scipy.
"""
import argparse
import base64
import json
import math
from pathlib import Path

import numpy as np
from scipy import ndimage

SQUASH = 0.6          # horizontal compression of the source map
PX = 10               # game pixels per map unit
RELIEF_RES = 2        # relief raster: pixels per map unit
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


# --- terrain for the game ------------------------------------------------------

WATER_KIND = {0: 1, 1: 1, 2: 2, 3: 3}  # biome -> 1 sea, 2 lake, 3 salt lake


def hex_nav(geo, cols, rows):
    """Per hex, straight from the source world: land movement cost x10 (0 on water), river
    class, water kind and biome."""
    biome = geo["biome"].ravel().astype(np.int64)
    relief = geo["relief"].ravel()
    river = geo["river"].ravel()
    sea = geo["sea"].ravel()
    move = {int(k): v["move"] for k, v in json.loads(LEGEND)["biome"].items()}
    n = rows * cols
    cost = np.zeros(n, dtype=np.uint8)
    water = np.zeros(n, dtype=np.uint8)
    riv = np.zeros(n, dtype=np.uint8)
    for i in range(n):
        b = int(biome[i])
        if sea[i] or b in WATER_KIND:
            water[i] = 1 if (sea[i] or b in (0, 1)) else WATER_KIND[b]
            continue
        m = move.get(b) or 1.5
        cost[i] = max(1, min(255, int(round(m * RELIEF_COST.get(int(relief[i]), 1.0) * 10))))
        riv[i] = int(river[i])
    return cost, riv, water, biome.astype(np.uint8)


def relief_raster(geo, wu, hu, cols, rows):
    """Elevation in metres (sea floor below 0) on a raster of RELIEF_RES pixels per map
    unit, smoothed: the game shades hills and sea depth from it."""
    elev = geo["elevation"].ravel()
    w, h = wu * RELIEF_RES, hu * RELIEF_RES
    X, Y = np.meshgrid((np.arange(w) + 0.5) / RELIEF_RES, (np.arange(h) + 0.5) / RELIEF_RES)
    idx = lookup(X, Y, cols, rows, warp=False)
    e = np.where(idx >= 0, elev[np.maximum(idx, 0)], -3000.0).astype(np.float32)
    e = ndimage.gaussian_filter(e, 0.9)
    return np.clip(e + 10000.0, 0, 65535).astype(np.uint16), w, h


def hex_neighbours(i, cols, rows):
    q, r = i % cols, i // cols
    offs = ((1, 0), (1, -1), (0, -1), (-1, 0), (0, 1), (1, 1)) if r & 1 else ((1, 0), (0, -1), (-1, -1), (-1, 0), (-1, 1), (0, 1))
    return [(r + dr) * cols + (q + dq) for dq, dr in offs if 0 <= q + dq < cols and 0 <= r + dr < rows]


def river_chains(geo, cols):
    """Rivers of class 2 and up as chains of hexes, source to mouth. Each chain says how it
    ends: in the sea, in a lake, in another river (with that river's hex), or on land.
    A river ends as soon as it touches its sea or lake: at 8 km a hex the source world
    often runs rivers along a shore for a while, which looks wrong up close."""
    rows = geo["river"].shape[0]
    river = geo["river"].ravel()
    down = geo["downstream"].ravel()
    sea = geo["sea"].ravel()
    lake = geo["lake"].ravel()
    biome = geo["biome"].ravel()
    sources = [i for i in range(river.size) if river[i] >= 2]
    has_up = set(int(down[i]) for i in sources if down[i] >= 0)
    starts = [i for i in sources if i not in has_up]
    done = set()
    out = []
    def water_next_to(i):
        """A sea or lake hex next to hex i, preferring the downstream side; or -1."""
        best = -1
        for n in hex_neighbours(i, cols, rows):
            if sea[n] or lake[n] or int(biome[n]) in (0, 1, 2, 3):
                if n == int(down[i]):
                    return n
                best = n
        return best

    def is_water(n):
        return bool(sea[n] or lake[n] or int(biome[n]) in (0, 1, 2, 3))

    # Which body of water each water hex belongs to (a river must not leave a lake only
    # to flow back into the same lake).
    body = np.full(river.size, -1, dtype=np.int64)
    nb = 0
    for i0 in range(river.size):
        if body[i0] >= 0 or not is_water(i0):
            continue
        stack = [i0]
        body[i0] = nb
        while stack:
            x = stack.pop()
            for n in hex_neighbours(x, cols, rows):
                if body[n] < 0 and is_water(n):
                    body[n] = nb
                    stack.append(n)
        nb += 1

    for s in sorted(starts, key=lambda i: -int(river[i])):
        chain = [s]
        i = s
        end = "land"
        # A river flowing out of a lake (between two lakes, say) starts in it.
        start = "land"
        up = [n for n in hex_neighbours(s, cols, rows) if is_water(n) and not sea[n] and int(biome[n]) not in (0, 1)]
        if up:
            chain.insert(0, up[0])
            start = "lake"
        while True:
            w = water_next_to(i) if len(chain) > (2 if start != "land" else 1) else -1
            if w >= 0 and start != "land" and w == chain[0]:
                w = -1  # don't flow straight back into the lake we came from
            if w >= 0:
                chain.append(w)
                end = "sea" if (sea[w] or int(biome[w]) in (0, 1)) else "lake"
                break
            j = int(down[i])
            if j < 0:
                break
            if sea[j] or int(biome[j]) in (0, 1):
                chain.append(j)
                end = "sea"
                break
            if lake[j] or int(biome[j]) in (2, 3):
                chain.append(j)
                end = "lake"
                break
            if j in done:
                chain.append(j)
                end = "river"
                break
            chain.append(j)
            done.add(j)
            i = j
        done.add(s)
        if start == "lake" and end in ("sea", "lake") and body[chain[0]] == body[chain[-1]]:
            chain.pop(0)  # flows back into the lake it touched: it doesn't come from there
            start = "land"
        if end in ("sea", "lake") and start == "land":
            # a source right on the shore of the water it will end in: start where it leaves
            target = body[chain[-1]]
            while len(chain) > 3 and any(body[n] == target for n in hex_neighbours(chain[0], cols, rows)):
                chain.pop(0)
        out.append({"hexes": chain, "classes": [int(max(2, river[k])) for k in chain], "starts": start, "ends": end})
    return out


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
    print(f"map: {wu} x {hu} units, {cols} x {rows} hexes")

    hcost, hriver, hwater, hbiome = hex_nav(geo, cols, rows)
    relief, rw, rh = relief_raster(geo, wu, hu, cols, rows)
    rivers = river_chains(geo, cols)
    # Travel sees a river exactly where the map draws one.
    drawn = {h for r in rivers for h in r["hexes"]}
    for i in range(hriver.size):
        if hriver[i] >= 2 and i not in drawn:
            hriver[i] = 0
    (out / "rivers.json").write_text(json.dumps({
        "note": "rivers as chains of hex ids (r * cols + q), source to mouth, with the river class of each hex; starts: land, or the lake or sea it flows out of (its first hex); ends: sea, lake, river (joins the river through its last hex) or land",
        "rivers": rivers}), encoding="utf-8")
    for old in list(out.glob("map*.png")) + list(out.glob("map*.png.import")):
        old.unlink()  # the map is painted by the game now

    # Settlements: in their own hex, but not on its centre: a random spot inside it,
    # the same every import. (The game offsets every other hex's centre the same way.)
    chosen = pick_settlements(sdata, civs)
    for s in chosen:
        rng = np.random.default_rng(int(s["id"]) * 7919 + 17)
        s["x"] += rng.uniform(-0.15, 0.15)
        s["y"] += rng.uniform(-0.2, 0.2)
        s["hex"] = int(s["r"]) * cols + int(s["q"])
        if hcost[s["hex"]] == 0:  # a settlement always stands on land
            hcost[s["hex"]] = 10
            hwater[s["hex"]] = 0

    groups = terr["config"]["groups"]
    factions = [{"id": g, "name": v["name"], "colour": v["colour"]} for g, v in groups.items()]
    used_civs = sorted({s["civ"] for s in chosen})
    clans = [{"id": c, "name": civs[c]["name"], "kind": civs[c]["kind"], "faction": civs[c]["group"]} for c in used_civs]
    settlements = []
    for s in sorted(chosen, key=lambda s: s["id"]):
        settlements.append({
            "id": s["id"], "name": s["name"], "role": s["role"], "source_kind": s["kind"],
            "x": round(s["x"] * PX, 1), "y": round(s["y"] * PX, 1), "hex": s["hex"],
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
        "cols": cols, "rows": rows, "px_per_unit": PX, "squash": SQUASH, "row_height": ROW,
        "layout": "pointy-top hexes, odd-r offset; index = r * cols + q; centre of hex (q, r) at x = (q + 0.5 * (r & 1)) * squash * px_per_unit, y = r * row_height * px_per_unit, before the game's random offset",
        "units": [wu, hu],
        "note": "cost: land movement cost x10, 0 on water. river: river class in the hex (2 river, 3 navigable, 4 great). water: 0 land, 1 sea, 2 lake, 3 salt lake.",
        "cost": base64.b64encode(hcost.tobytes()).decode(),
        "biome": base64.b64encode(hbiome.tobytes()).decode(),
        "biome_names": {k: v["name"] for k, v in json.loads(LEGEND)["biome"].items()},
        "relief": {"res_per_unit": RELIEF_RES, "size": [rw, rh], "encoding": "uint16 little-endian, metres + 10000",
                   "data": base64.b64encode(relief.astype("<u2").tobytes()).decode()},
        "river": base64.b64encode(hriver.tobytes()).decode(),
        "water": base64.b64encode(hwater.tobytes()).decode(),
    }), encoding="utf-8")
    roles = [s["role"] for s in settlements]
    print(f"settlements: {roles.count('town')} towns, {roles.count('castle')} castles, {roles.count('village')} villages")


if __name__ == "__main__":
    main()
