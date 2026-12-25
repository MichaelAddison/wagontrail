"""Bake the Oregon Trail into the two files the game streams at runtime.

Sources (both US Government public domain):
  * National Park Service, "OREG NHT Congressionally Designated Alignment"
  * USGS 3D Elevation Program (3DEP) ImageServer

Outputs, in resources/trail/:
  * route.bin    centreline, one sample every STEP metres (x, y, elevation)
  * terrain.bin  tiled USGS height grid covering the land around the route
  * trail.json   route length, landmarks, biome ranges and grid metadata

Coordinates are metres in EPSG:5070 (CONUS Albers), so one Godot unit is one
real metre. Needs Python 3.9+ and numpy. Blender's bundled Python works:

  "C:/Program Files/Blender Foundation/Blender 4.5/4.5/python/bin/python.exe" tools/trail/build_trail.py

Downloads are cached in tools/trail/.cache (not committed).
"""
import json
import math
import struct
import sys
import time
import urllib.parse
import urllib.request
import zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "resources" / "trail"
CACHE = Path(__file__).resolve().parent / ".cache"
NPS = ("https://services1.arcgis.com/fBc8EJBxQRMcHlei/arcgis/rest/services/"
       "OREG_NHT/FeatureServer/0/query")
USGS = ("https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/"
        "ImageServer")

MILE = 1609.344
TARGET_MILES = 2170.0     # the commonly quoted length; used to pick alternates
STEP = 100.0              # metres between route samples
CELL = 250.0              # metres between terrain grid samples
TILE = 64                 # terrain tile size in cells
CORRIDOR = 45_000.0       # how much land to keep either side, for horizons
MAX_GRADE = 0.08          # steepest wagon road we allow
ELEV_UNIT, ELEV_BASE = 0.1, -100.0
WORKERS = 4               # be polite to public services

LANDMARKS = [  # id, name, lat, lon
    ("independence", "Independence, Missouri", 39.0911, -94.4155),
    ("alcove_spring", "Alcove Spring", 39.7490, -96.6790),
    ("fort_kearny", "Fort Kearny", 40.6425, -99.0056),
    ("chimney_rock", "Chimney Rock", 41.7036, -103.3482),
    ("scotts_bluff", "Scotts Bluff", 41.8347, -103.7075),
    ("fort_laramie", "Fort Laramie", 42.2091, -104.5362),
    ("independence_rock", "Independence Rock", 42.4936, -107.1317),
    ("south_pass", "South Pass", 42.3700, -108.9140),
    ("fort_bridger", "Fort Bridger", 41.3180, -110.3890),
    ("soda_springs", "Soda Springs", 42.6544, -111.6047),
    ("fort_hall", "Fort Hall", 43.0200, -112.6350),
    ("three_island", "Three Island Crossing", 42.9430, -115.3170),
    ("fort_boise", "Fort Boise", 43.8230, -117.0200),
    ("farewell_bend", "Farewell Bend", 44.3060, -117.2250),
    ("grande_ronde", "Grande Ronde Valley", 45.3246, -118.0878),
    ("blue_mountains", "Blue Mountains Crossing", 45.6000, -118.5070),
    ("the_dalles", "The Dalles", 45.5946, -121.1787),
    ("barlow_pass", "Barlow Pass", 45.2830, -121.6850),
    ("oregon_city", "Oregon City, Oregon", 45.3573, -122.6068),
]

BIOMES = [  # biome id, landmark at which it begins
    ("tallgrass_prairie", "independence"),
    ("platte_valley", "fort_kearny"),
    ("high_plains", "chimney_rock"),
    ("sagebrush_steppe", "fort_laramie"),
    ("snake_river_plain", "fort_hall"),
    ("blue_mountains", "farewell_bend"),
    ("columbia_plateau", "blue_mountains"),
    ("cascade_forest", "the_dalles"),
]


def fetch(url, params, cache_name):
    CACHE.mkdir(parents=True, exist_ok=True)
    path = CACHE / cache_name
    if path.exists():
        return path.read_bytes()
    body = urllib.parse.urlencode(params).encode()
    for attempt in range(4):
        try:
            req = urllib.request.Request(url, data=body, headers={"User-Agent": "trail-bake/1.0"})
            with urllib.request.urlopen(req, timeout=90) as r:
                data = r.read()
            if data[:9] == b'{"error":':
                raise RuntimeError(data[:200])
            path.write_bytes(data)
            return data
        except Exception as e:  # network hiccups are common on public services
            if attempt == 3:
                raise
            print(f"  retry {cache_name}: {e}", flush=True)
            time.sleep(2 * (attempt + 1))


def albers(lat, lon):
    """Forward EPSG:5070 projection (GRS80 ellipsoid)."""
    a, f = 6378137.0, 1 / 298.257222101
    e2 = 2 * f - f * f
    e = math.sqrt(e2)
    p1, p2, p0, l0 = (math.radians(v) for v in (29.5, 45.5, 23.0, -96.0))

    def q(p):
        s = math.sin(p)
        return (1 - e2) * (s / (1 - e2 * s * s) - math.log((1 - e * s) / (1 + e * s)) / (2 * e))

    def m(p):
        return math.cos(p) / math.sqrt(1 - e2 * math.sin(p) ** 2)

    n = (m(p1) ** 2 - m(p2) ** 2) / (q(p2) - q(p1))
    c = m(p1) ** 2 + n * q(p1)
    rho = lambda p: a * math.sqrt(c - n * q(p)) / n
    th = n * (math.radians(lon) - l0)
    r = rho(math.radians(lat))
    return r * math.sin(th), rho(p0) - r * math.cos(th)


# --- route -----------------------------------------------------------------

def choose_route():
    raw = fetch(NPS, {"where": "1=1", "outFields": "OBJECTID", "outSR": 5070,
                      "geometryPrecision": 2, "f": "json"}, "nps_route.json")
    paths = [np.array(p)[:, :2] for p in json.loads(raw)["features"][0]["geometry"]["paths"]]
    # Oregon City sits mid-way along a loop (Columbia -> Oregon City -> Barlow
    # Pass), so cut that line there to make the city a place a route can end.
    city = np.array(albers(45.3573, -122.6068))
    off = [np.hypot(*(p - city).T) for p in paths]
    i = min(range(len(paths)), key=lambda k: off[k].min())
    cut = int(off[i].argmin())
    paths[i:i + 1] = [paths[i][:cut + 1], paths[i][cut:]]
    key = lambda p: (round(p[0] / 50), round(p[1] / 50))
    nodes, edges = {}, []

    def node(p):
        for k, v in nodes.items():
            if math.hypot(v[0] - p[0], v[1] - p[1]) < 60:
                return k
        nodes[key(p)] = p
        return key(p)

    for i, p in enumerate(paths):
        length = np.hypot(*np.diff(p, axis=0).T).sum()
        edges.append((node(p[0]), node(p[-1]), length, i))
    near = lambda lat, lon: min(nodes, key=lambda k: math.dist(nodes[k], albers(lat, lon)))
    start, goal = near(39.0911, -94.4155), near(45.3573, -122.6068)
    barlow = np.array(albers(45.2830, -121.6850))
    found = []

    def walk(at, seen, used, length):
        if at == goal:
            found.append((length, used))
            return
        for a, b, l, i in edges:
            for here, there, fwd in ((a, b, True), (b, a, False)):
                if here == at and there not in seen:
                    walk(there, seen | {there}, used + [(i, fwd)], length + l)

    walk(start, {start}, [], 0.0)
    build = lambda used: np.vstack([paths[i] if fwd else paths[i][::-1] for i, fwd in used])
    # Finish overland on the Barlow Road: the river route cannot be driven.
    overland = [(l, u) for l, u in found
                if np.hypot(*(build(u) - barlow).T).min() < 5000]
    print(f"{len(found)} possible routes, {len(overland)} overland, "
          f"{min(overland)[0] / MILE:.0f}-{max(overland)[0] / MILE:.0f} miles")
    length, used = min(overland, key=lambda t: abs(t[0] / MILE - TARGET_MILES))
    print(f"chosen: {length / MILE:.1f} miles")
    return build(used)


def resample(pts, step):
    d = np.hypot(*np.diff(pts, axis=0).T)
    pts = pts[np.concatenate([[True], d > 0.01])]
    s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(pts, axis=0).T))])
    t = np.arange(0, s[-1], step)
    return np.stack([np.interp(t, s, pts[:, k]) for k in range(2)], 1)


def smooth(a, sigma):
    r = int(sigma * 3)
    w = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2)
    w /= w.sum()
    if a.ndim == 1:
        return np.convolve(np.pad(a, r, mode="edge"), w, "valid")
    return np.stack([smooth(a[:, k], sigma) for k in range(a.shape[1])], 1)


def limit_grade(h, step, grade):
    """Cut the crests and fill the dips until no step is steeper than grade."""
    lo, hi = h.copy(), h.copy()
    g = grade * step
    for i in range(1, len(h)):
        lo[i], hi[i] = min(lo[i], lo[i - 1] + g), max(hi[i], hi[i - 1] - g)
    for i in range(len(h) - 2, -1, -1):
        lo[i], hi[i] = min(lo[i], lo[i + 1] + g), max(hi[i], hi[i + 1] - g)
    return (lo + hi) / 2


def add_meanders(route, miles):
    """Restore the small bends that 1:100,000 map digitising straightens out.

    The NPS line measures about 2,000 miles; the trail as travelled was about
    2,170. Adds band-limited sideways wander (roughly 1-3 km bends), scaled so
    the road has the requested driven length.
    """
    n = len(route)
    noise = np.random.default_rng(1843).standard_normal(n)
    wander = smooth(noise, 3.0) - smooth(noise, 9.0)
    wander = np.tanh(wander / wander.std() / 1.5)
    ramp = np.clip(np.minimum(np.arange(n), np.arange(n)[::-1]) / 20, 0, 1)
    seg = np.gradient(smooth(route, 6.0), axis=0)
    normal = np.stack([-seg[:, 1], seg[:, 0]], 1) / np.hypot(*seg.T)[:, None]
    bend = lambda a: route + normal * (a * wander * ramp)[:, None]
    lo, hi = 0.0, 600.0
    for _ in range(40):
        mid = (lo + hi) / 2
        if np.hypot(*np.diff(bend(mid), axis=0).T).sum() < miles * MILE:
            lo = mid
        else:
            hi = mid
    print(f"meanders: up to {lo:.0f} m either side of the NPS line")
    return bend(lo)


def sample_elevation(pts):
    batches = [pts[i:i + 300] for i in range(0, len(pts), 300)]
    tag = f"{zlib.crc32(np.round(pts, 1).tobytes()):08x}"  # new route, new cache

    def one(job):
        n, b = job
        raw = fetch(USGS + "/getSamples", {
            "geometry": json.dumps({"points": np.round(b, 1).tolist(),
                                    "spatialReference": {"wkid": 5070}}),
            "geometryType": "esriGeometryMultipoint", "returnFirstValueOnly": "true",
            # Without a pixel size the service opens its 1 m sources: 6x slower.
            "pixelSize": json.dumps({"x": 30, "y": 30, "spatialReference": {"wkid": 5070}}),
            "interpolation": "RSP_BilinearInterpolation", "f": "json"}, f"elev_{tag}_{n:03d}.json")
        out = np.full(len(b), np.nan)
        for s in json.loads(raw)["samples"]:
            try:
                out[s["locationId"]] = float(s["value"])
            except ValueError:
                pass
        return out

    with ThreadPoolExecutor(WORKERS) as ex:
        h = np.concatenate(list(ex.map(one, enumerate(batches))))
    bad = np.isnan(h) | (h < -90) | (h > 4500)
    print(f"route elevation: {len(h)} samples, {bad.sum()} filled")
    assert bad.mean() < 0.02, "too much USGS data missing"
    idx = np.arange(len(h))
    h[bad] = np.interp(idx[bad], idx[~bad], h[~bad])
    return h


# --- terrain ---------------------------------------------------------------

def build_terrain(route, elevation=None):
    span = CELL * TILE
    x0 = math.floor((route[:, 0].min() - CORRIDOR) / span) * span
    y0 = math.floor((route[:, 1].min() - CORRIDOR) / span) * span
    nx = math.ceil((route[:, 0].max() + CORRIDOR - x0) / span)
    ny = math.ceil((route[:, 1].max() + CORRIDOR - y0) / span)
    coarse = route[::20]
    need = np.zeros((ny, nx), bool)
    for j in range(ny):
        for i in range(nx):
            c = np.array([x0 + (i + .5) * span, y0 + (j + .5) * span])
            need[j, i] = np.hypot(*(coarse - c).T).min() < CORRIDOR + span * .5
    block = 24  # tiles per request side -> 1536 px
    jobs = [(bi, bj) for bj in range(0, ny, block) for bi in range(0, nx, block)
            if need[bj:bj + block, bi:bi + block].any()]
    print(f"terrain: {nx}x{ny} tiles, {need.sum()} kept, {len(jobs)} downloads")
    px = block * TILE

    def one(job):
        bi, bj = job
        # Sample points sit on cell corners, so shift the box by half a cell.
        bx, by = x0 + bi * span - CELL / 2, y0 + bj * span - CELL / 2
        raw = fetch(USGS + "/exportImage", {
            "bbox": f"{bx},{by},{bx + px * CELL},{by + px * CELL}", "bboxSR": 5070,
            "imageSR": 5070, "size": f"{px},{px}", "format": "bsq", "pixelType": "F32",
            "interpolation": "RSP_BilinearInterpolation", "f": "image"},
            f"dem_{bx:.0f}_{by:.0f}.bsq")  # keyed by place, not tile number
        img = np.frombuffer(raw, "<f4", px * px).reshape(px, px)[::-1]  # row 0 = south
        return job, np.where((img > -90) & (img < 4500), img, 0.0)

    tiles = {}
    with ThreadPoolExecutor(WORKERS) as ex:
        for (bi, bj), img in ex.map(one, jobs):
            for j in range(block):
                for i in range(block):
                    if bj + j < ny and bi + i < nx and need[bj + j, bi + i]:
                        tiles[(bi + i, bj + j)] = img[j * TILE:(j + 1) * TILE, i * TILE:(i + 1) * TILE]

    if elevation is not None:  # the two USGS downloads must describe the same land
        miss = []
        for (x, y), h in zip(route[::50], elevation[::50]):
            i, j = round((x - x0) / CELL), round((y - y0) / CELL)
            miss.append(abs(tiles[(i // TILE, j // TILE)][j % TILE, i % TILE] - h))
        print(f"terrain vs route elevation: median {np.median(miss):.1f} m apart")
        assert np.median(miss) < 10, "terrain grid does not line up with the route"

    index, blobs, pos = [], [], 0
    for j in range(ny):
        for i in range(nx):
            if (i, j) not in tiles:
                index.append((0, 0))
                continue
            v = np.round((tiles[(i, j)] - ELEV_BASE) / ELEV_UNIT).astype("<u2")
            z = zlib.compress(v.tobytes(), 9)
            index.append((pos, len(z)))
            blobs.append(z)
            pos += len(z)
    head = b"".join(struct.pack("<II", *t) for t in index)
    (OUT / "terrain.bin").write_bytes(head + b"".join(blobs))
    return {"x0": x0, "y0": y0, "tiles_x": nx, "tiles_y": ny, "tile": TILE, "cell": CELL,
            "unit": ELEV_UNIT, "base": ELEV_BASE}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    # Two passes: smooth out digitising corners, then space samples evenly.
    route = resample(smooth(resample(choose_route(), STEP / 2), 2.5), STEP)
    route = resample(add_meanders(route, TARGET_MILES), STEP)
    seg = np.diff(route, axis=0)
    turn = np.abs(np.diff(np.unwrap(np.arctan2(seg[:, 1], seg[:, 0]))))
    print(f"tightest turn radius {STEP / turn.max():.0f} m", flush=True)
    if "--terrain-only" in sys.argv:  # lets the two slow downloads run side by side
        build_terrain(route)
        return
    raw = sample_elevation(route)
    if "--elevation-only" in sys.argv:
        return
    road = limit_grade(smooth(raw, 2.0), STEP, MAX_GRADE)
    grade = lambda h: np.abs(np.diff(h)).max() / STEP * 100
    print(f"route: {len(route)} samples, {len(route) * STEP / MILE:.1f} miles")
    print(f"max grade {grade(raw):.0f}% -> {grade(road):.1f}%, "
          f"median cut/fill {np.median(np.abs(road - raw)):.2f} m, "
          f"99th pct {np.percentile(np.abs(road - raw), 99):.0f} m")

    grid = build_terrain(route, raw)
    rec = np.zeros(len(route), dtype=[("x", "<i4"), ("y", "<i4"), ("h", "<f4")])
    rec["x"], rec["y"], rec["h"] = route[:, 0] * 100, route[:, 1] * 100, road
    (OUT / "route.bin").write_bytes(rec.tobytes())

    marks, last = [], -1
    for id_, name, lat, lon in LANDMARKS:
        d = np.hypot(*(route - np.array(albers(lat, lon))).T)
        i = int(d.argmin())
        print(f"  {name:28s} mile {i * STEP / MILE:7.1f}  {d[i] / 1000:5.1f} km off trail  {road[i]:6.0f} m")
        assert i >= last, f"{name} is out of order"
        assert d[i] < 10_000, f"{name} is not on the route"
        last = i
        x, y = albers(lat, lon)  # where it really stands, which may be off the road
        marks.append({"id": id_, "name": name, "station": i * STEP, "x": round(x, 1), "y": round(y, 1)})
    at = {m["id"]: m["station"] for m in marks}
    (OUT / "trail.json").write_text(json.dumps({
        "step": STEP, "length": (len(route) - 1) * STEP, "terrain": grid, "landmarks": marks,
        "biomes": [{"id": b, "from": at[l]} for b, l in BIOMES]}, indent=1) + "\n", newline="\n")
    for f in sorted(OUT.glob("*.*")):
        print(f"{f.name}: {f.stat().st_size / 1024:.0f} KB")


if __name__ == "__main__":
    sys.exit(main())
