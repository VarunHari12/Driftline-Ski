#!/usr/bin/env python3
"""Stage one North American mountain. See ADD_A_MOUNTAIN.md before use.
All writes are to a fresh output directory. No network, Git or publishing.
"""

import argparse, gzip, hashlib, json, math, re, struct, zlib
from pathlib import Path
from urllib.parse import urlparse
from zoneinfo import ZoneInfo
import numpy as np

GRADES = [
    None,
    "novice",
    "easy",
    "intermediate",
    "advanced",
    "expert",
    "freeride",
    "extreme",
]
LIFTS = "chair_lift gondola cable_car magic_carpet rope_tow t-bar platter j-bar mixed_lift funicular drag_lift".split()


def check(ok, msg):
    if not ok:
        raise ValueError(msg)


def read(p):
    return json.loads(p.read_text(encoding="utf8"))


def write(p, value):
    p.write_text(
        json.dumps(value, ensure_ascii=False, separators=(",", ":"), allow_nan=False),
        encoding="utf8",
    )


def digest(blob):
    return hashlib.sha256(blob).hexdigest()


def features(file, area):
    # The current OpenSkiData exporter emits one JSON feature per line.
    with file.open("rb") as h:
        compressed = h.read(2) == b"\x1f\x8b"
    with (gzip.open if compressed else open)(file, "rb") as h:
        first = next(h)
        check(
            b"FeatureCollection" in first and first.strip().endswith(b"["),
            "Unexpected GeoJSON framing; check snapshot version",
        )
        for row in h:
            if area.encode() not in row:
                continue
            item = json.loads(row.strip().rstrip(b","))
            p = item["properties"]
            if p["status"] != "operating":
                continue
            if p["id"] == area or any(
                q.get("properties", q)["id"] == area for q in p.get("skiAreas", [])
            ):
                yield item


def varint(n):
    check(0 <= n < 2**53, "Invalid unsigned value")
    b = bytearray()
    while n >= 128:
        b.append((n & 127) | 128)
        n >>= 7
    b.append(n)
    return b


def signed(x):
    return varint(2 * x if x >= 0 else -2 * x - 1)


def grid(r, n):
    d = np.linspace(-0.5, 0.5, n) * r["width"] / 111320
    return r["lon"] + d / math.cos(math.radians(r["lat"])), r["lat"] - d


def raster(path, r, n, layer):
    # Node-aligned, north-up. Require complete data rather than filling holes.
    import rasterio
    from rasterio.transform import from_bounds
    from rasterio.warp import reproject, Resampling

    x, y = grid(r, n)
    dx = (x[1] - x[0]) * 0.5
    dy = (y[0] - y[1]) * 0.5
    out = np.full((n, n), np.nan, "f")
    with rasterio.open(path) as src:
        check(src.crs is not None and src.count == 1, "Use one georeferenced band")
        reproject(
            source=rasterio.band(src, 1),
            destination=out,
            dst_crs="EPSG:4326",
            dst_nodata=np.nan,
            dst_transform=from_bounds(
                x[0] - dx, y[-1] - dy, x[-1] + dx, y[0] + dy, n, n
            ),
            resampling=Resampling.nearest if layer == "forest" else Resampling.bilinear,
        )
    check(
        np.isfinite(out).all(),
        "Raster has holes or insufficient coverage: " + str(path),
    )
    return out


def terrarium(folder, r, n):
    from PIL import Image
    from scipy.ndimage import map_coordinates

    lon, lat = grid(r, n)
    x = (180 + lon) / 360 * 16384 * 256 - 0.5
    y = 8192 * (1 - np.arcsinh(np.tan(np.radians(lat))) / np.pi) * 256 - 0.5
    x0 = int(x.min() // 256)
    y0 = int(y.min() // 256)

    def band(i, j):
        with Image.open(folder / f"14_{i}_{j}.png") as im:
            check(im.size == (256, 256), "Expected 256px tile")
            a = np.asarray(im.convert("RGB"), dtype="f")
            return a[:, :, 0] * 256 + a[:, :, 1] + a[:, :, 2] / 256 - 32768

    h = np.block(
        [
            [band(i, j) for i in range(x0, int((x.max() + 1) // 256) + 1)]
            for j in range(y0, int((y.max() + 1) // 256) + 1)
        ]
    )
    return map_coordinates(
        h, np.meshgrid(y - 256 * y0, x - 256 * x0, indexing="ij"), order=1
    )


def terrain(h):
    check(
        np.isfinite(h).all() and -90 <= h.min() <= h.max() <= 5500,
        "Check elevation units, nodata and coverage",
    )
    q = np.rint(h * 4).astype("i")
    d = q.copy()
    d[1:, :] = np.diff(q, axis=0)
    d[:, 1:] = np.diff(d, axis=1)
    check(np.abs(d).max() <= 32767, "Height overflow")
    small = np.abs(d) <= 127
    raw = (
        np.where(small, d, -128).astype("i1").tobytes()
        + d[~small].astype("<i2").tobytes()
    )
    packed = zlib.compress(raw, 6)
    chk = np.frombuffer(zlib.decompress(packed), "i1", q.size).astype("i")
    chk[chk == -128] = np.frombuffer(raw, "<i2", offset=q.size)
    check(
        np.array_equal(chk.reshape(q.shape).cumsum(1).cumsum(0), q),
        "DEM roundtrip failed",
    )
    return packed


def build(args):
    root = args.base
    cfg = read(args.config)
    area = cfg["area"]
    key = cfg["key"]
    country = cfg["country"]
    check(
        country in ["US", "CA"]
        and re.fullmatch("[a-z0-9_-]{6,40}", key)
        and not key.startswith("wa"),
        "Choose a stable non-WA key",
    )
    check(
        0 < cfg["lat"] < 80 and -180 < cfg["lon"] < 0 and 500 <= cfg["width"] <= 20000,
        "Check center / width",
    )
    check(
        urlparse(cfg["report"]).scheme == "https" and urlparse(cfg["report"]).hostname,
        "Use the public HTTPS resort URL",
    )
    ZoneInfo(cfg["tz"])
    meta = read(root / "usa.json")
    binary = (root / "usa.bin").read_bytes()
    over = read(root / "overlay.json")
    original = next((i for i, r in enumerate(meta) if r["key"] == key), None)
    check(
        (original is not None) == args.replace,
        "Key exists: use --replace only for a reviewed refresh; replacement must exist",
    )
    if original is None:
        check(
            not any(
                q["name"].casefold() == cfg["name"].casefold()
                and q.get("state", "WA") == cfg["state"]
                for q in meta + read(root / "atlas.json")
            ),
            "Possible duplicate resort",
        )
    else:
        prior = meta[original]
        check(
            all(prior[k] == cfg[k] for k in ("name", "width", "lat", "lon", "state")),
            "Changed footprint/identity needs explicit cache migration",
        )
        check(
            not prior.get("aka")
            and not prior.get("local")
            and not prior.get("unmapped")
            and all(
                not item.get("approx") and item["kind"] in ["glade", "park"]
                for item in over.get(key, [])
            ),
            "Existing curated names or geometry: merge by hand instead",
        )
    check(not args.out.exists(), "Choose a new staging directory")
    r = {
        k: cfg[k]
        for k in [
            "name",
            "state",
            "stateName",
            "town",
            "lat",
            "lon",
            "width",
            "key",
            "country",
            "tz",
            "report",
            "low",
            "high",
        ]
    }
    r.update(
        states=cfg.get("states", [r["state"]]),
        alias=cfg.get("alias", ""),
        paper=cfg.get("paper", []),
        unmapped=cfg.get("unmapped", []),
    )
    n = round(r["width"] / cfg.get("step", 10)) + 1
    check(
        32 <= n <= 2001 and r["width"] / (n - 1) <= 10.1,
        "Use 32–2001 posts at <=10.1m; split larger footprints",
    )
    areas = list(features(args.data / "ski_areas.raw", area))
    check(len(areas) == 1, "Expected one operating area in same snapshot")
    p = areas[0]["properties"]
    check(
        "downhill" in p["activities"]
        and any(v["iso3166_2"] == country + "-" + r["state"] for v in p["places"]),
        "Area type/region mismatch",
    )
    check(
        p["name"] == cfg.get("sourceName", cfg["name"]),
        "Confirm sourceName before importing",
    )
    h = raster(args.dem, r, n, "elevation") if args.dem else terrarium(args.tiles, r, n)
    dem = terrain(h)
    if args.mask:
        mask = args.mask.read_bytes()
    else:
        f = raster(args.forest, r, 481, "forest")
        check(
            np.isin(f, [10, 20, 30, 40, 50, 60, 70, 80, 90, 95, 100]).all(),
            "Expected WorldCover class codes",
        )
        mask = np.packbits(f == 10, bitorder="little").tobytes()
    check(len(mask) == 28921, "Expected 481x481 bit mask")
    forest = zlib.compress(mask, 8)
    scale = 111320 * math.cos(math.radians(r["lat"]))
    names = []
    data = bytearray()
    extra = []
    lifts = runs = zones = 0
    seen = set()
    for group in ["lifts", "runs"]:
        for q in features(args.data / (group + ".raw"), area):
            g = q["geometry"]
            p = q["properties"]
            lift = group == "lifts"
            uses = p.get("uses") or []
            park = "snow_park" in uses
            if not lift and not park and "downhill" not in uses:
                continue
            polygon = g["type"] == "Polygon"
            check(
                g["type"] == "LineString"
                or polygon
                and not lift
                and len(g["coordinates"]) == 1,
                "Review multipart/holes; do not flatten",
            )
            pts = g["coordinates"][0] if polygon else g["coordinates"]
            check(len(pts) >= 2, "Empty line")
            nm = p["name"] or p.get("ref") or ""
            src = p["sources"][0]["id"]
            num = (
                int(src.split("/")[1])
                if src.startswith("way/")
                else int(p["id"][:10], 16) + 10**10
            )
            # One OSM way may supply several distinct, named segments.
            check(p["id"] not in seen, "Duplicate snapshot feature " + p["id"])
            seen.add(p["id"])
            path = [
                ((lon - r["lon"]) * scale, (r["lat"] - lat) * 111320)
                for lon, lat, *_ in pts
            ]
            check(
                all(
                    math.isfinite(a) and abs(a) <= r["width"] / 2 - 0.5
                    for point in path
                    for a in point
                ),
                "Out of bounds: " + nm + " " + str(num),
            )
            if not lift and (park or p.get("gladed")):
                item = dict(
                    kind="park" if park else "glade",
                    name=nm or ("Terrain park" if park else "Gladed terrain"),
                    p=[[round(x, 1), round(y, 1)] for x, y in path],
                    id=num,
                )
                if polygon:
                    item["area"] = True
                if p.get("difficulty"):
                    item["grade"] = p["difficulty"]
                extra.append(item)
            if not lift and "downhill" not in uses:
                continue
            if lift:
                typ = 10 + LIFTS.index(p["liftType"])
                lifts += 1
            elif polygon:
                typ = 32
                zones += 1
            else:
                typ = GRADES.index(p["difficulty"])
                runs += 1
            if nm and nm not in names:
                names.append(nm)
            data += (
                varint(typ)
                + varint(names.index(nm) + 1 if nm else 0)
                + varint(num)
                + varint(len(path))
            )
            u = v = 0
            for east, south in path:
                x = round(2 * east)
                y = round(-2 * south)
                data += signed(x - u) + signed(y - v)
                u = x
                v = y
    check(lifts and runs, "Need at least one lift and one downhill centerline")
    for w in cfg.get("references", []):
        check(
            w["kind"] == "local"
            and w.get("approx") is True
            and w["note"]
            and w["name"]
            and len(w["p"]) == 1
            and len(w["p"][0]) == 2
            and all(abs(x) < r["width"] / 2 for x in w["p"][0]),
            "Expected approximate local reference",
        )
        extra.append(w)
    r.update(
        names=names,
        grid=n,
        bytes=len(dem),
        lifts=lifts,
        count=lifts + runs,
        zones=zones,
    )
    if extra:
        over[key] = extra
    else:
        over.pop(key, None)
    blob = dem + data + struct.pack("<I", len(forest)) + forest
    if original is None:
        r["offset"] = len(binary)
        binary += blob
        meta.append(r)
    else:
        i = original
        start = meta[i]["offset"]
        end = meta[i + 1]["offset"] if i + 1 < len(meta) else len(binary)
        r["offset"] = start
        binary = binary[:start] + blob + binary[end:]
        meta[i] = r
        for later in meta[i + 1 :]:
            later["offset"] += len(blob) - (end - start)
    args.out.mkdir(parents=True)
    write(args.out / "usa.json", meta)
    (args.out / "usa.bin").write_bytes(binary)
    write(args.out / "overlay.json", over)
    report = dict(
        key=key,
        sourceArea=area,
        sources=areas[0]["properties"]["sources"],
        runs=runs,
        lifts=lifts,
        zones=zones,
        overlays=len(extra),
        grid=n,
        spacing=r["width"] / (n - 1),
        elevation=[float(h.min()), float(h.max())],
        treeFraction=float(np.unpackbits(np.frombuffer(mask, "u1")).sum() / 481**2),
        packBytes=len(blob),
        packSHA256=digest(blob),
        atlasSHA256=digest(binary),
    )
    write(args.out / "review.json", report)
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("config", type=Path)
    p.add_argument("data", type=Path)
    p.add_argument("out", type=Path)
    p.add_argument("--base", type=Path, default=Path("assets/baker"))
    p.add_argument("--replace", action="store_true")
    d = p.add_mutually_exclusive_group(required=True)
    d.add_argument("--tiles", type=Path)
    d.add_argument("--dem", type=Path)
    d = p.add_mutually_exclusive_group(required=True)
    d.add_argument("--forest", type=Path)
    d.add_argument("--mask", type=Path)
    build(p.parse_args())
