#!/usr/bin/env python3
"""Download only a manifest's z14 Terrarium tiles and ESA tree-cover windows.
No ski data requests. Explicit --fetch required to go online. Cache raw responses.
"""

import argparse, hashlib, json, math, struct, zlib
from pathlib import Path
import requests
import numpy as np
from PIL import Image
from add_mountain import grid, read, check


def prepare(c, cache, online):
    check(
        500 <= c["width"] <= 20000 and 0 < c["lat"] < 80 and -180 < c["lon"] < 0,
        "Expected North American coordinates",
    )
    check(0 < c.get("step", 10) <= 10.1, "Check spacing")
    n = round(c["width"] / c.get("step", 10)) + 1
    check(32 <= n <= 2001, "Review extent and grid")
    cache.mkdir(exist_ok=True, parents=True)
    report = []
    session = requests.Session()

    def obtain(url, file, offset=None, size=None):
        f = cache / file
        if not f.exists():
            check(online, "Missing cached data; --fetch to request " + file)
            headers = (
                {}
                if offset is None
                else {"Range": f"bytes={offset}-{offset + size - 1}"}
            )
            with session.get(url, headers=headers, timeout=60, stream=True) as response:
                response.raise_for_status()
                if size is not None:
                    check(
                        response.status_code == 206
                        and response.headers.get("Content-Range", "").startswith(
                            f"bytes {offset}-"
                        ),
                        "Expected ranged COG response",
                    )
                b = response.content
                check(
                    len(b) == size if size else len(b) < 2000000,
                    "Unexpected response size",
                )
                f.write_bytes(b)
        b = f.read_bytes()
        report.append(
            dict(
                file=file,
                url=url,
                offset=offset,
                size=len(b),
                sha256=hashlib.sha256(b).hexdigest(),
            )
        )
        return b

    lon, lat = grid(c, n)
    x = (lon + 180) / 360 * 16384 * 256 - 0.5
    y = (1 - np.arcsinh(np.tan(np.radians(lat))) / np.pi) * 8192 * 256 - 0.5
    for j in range(int(y.min() // 256), int((y.max() + 1) // 256) + 1):
        for i in range(int(x.min() // 256), int((x.max() + 1) // 256) + 1):
            file = f"14_{i}_{j}.png"
            obtain(
                f"https://s3.amazonaws.com/elevation-tiles-prod/terrarium/14/{i}/{j}.png",
                file,
            )
            with Image.open(cache / file) as im:
                check(im.size == (256, 256), "Unexpected tile")
                im.verify()
    x, y = grid(c, 481)
    mask = np.zeros((481, 481), bool)
    covered = np.zeros_like(mask)
    for i in sorted(set(np.floor(x / 3).astype(int) * 3)):
        for j in sorted(set(np.floor(y / 3).astype(int) * 3)):
            tag = f"N{j:02d}W{-i:03d}"
            url = (
                "https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021/map/ESA_WorldCover_10m_2021_v200_"
                + tag
                + "_Map.tif"
            )
            b = obtain(url, tag + ".header", 0, 32768)
            check(b[:4] == b"II*\x00", "Expected little-endian WorldCover TIFF")
            off = struct.unpack_from("<I", b, 4)[0]
            tags = {
                k: (n, p)
                for k, t, n, p in [
                    struct.unpack_from("<HHII", b, off + 2 + 12 * m)
                    for m in range(struct.unpack_from("<H", b, off)[0])
                ]
            }
            check(
                all(
                    tags[k][1] == v
                    for k, v in [
                        (256, 36000),
                        (257, 36000),
                        (258, 8),
                        (259, 8),
                        (322, 1024),
                        (323, 1024),
                    ]
                )
                and tags[324][0] == 1296,
                "Unexpected WorldCover schema",
            )
            a = np.floor((x - i) * 12000).astype(int)
            d = np.floor((j + 3 - y) * 12000).astype(int)
            for ix in sorted(set(a // 1024)):
                for iy in sorted(set(d // 1024)):
                    aa = (a // 1024 == ix) & (a >= 0) & (a < 36000)
                    bb = (d // 1024 == iy) & (d >= 0) & (d < 36000)
                    if not aa.any() or not bb.any():
                        continue
                    idx = iy * 36 + ix
                    start, size = [
                        struct.unpack_from("<I", b, tags[k][1] + 4 * idx)[0]
                        for k in (324, 325)
                    ]
                    check(0 < size < 2000000, "Invalid block")
                    tile = np.frombuffer(
                        zlib.decompress(
                            obtain(url, f"{tag}.{idx}.deflate", int(start), int(size))
                        ),
                        "u1",
                    ).reshape((1024, 1024))
                    sample = tile[np.ix_(d[bb] % 1024, a[aa] % 1024)]
                    check(
                        np.isin(
                            sample, [10, 20, 30, 40, 50, 60, 70, 80, 90, 95, 100]
                        ).all(),
                        "Unknown land cover class",
                    )
                    mask[np.ix_(bb, aa)] = sample == 10
                    covered[np.ix_(bb, aa)] = True
    check(covered.all(), "Forest coverage incomplete")
    packed = np.packbits(mask, bitorder="little").tobytes()
    (cache / "forest.bits").write_bytes(packed)
    (cache / "sources.json").write_text(
        json.dumps(
            {
                "manifest": c,
                "sourceWindows": report,
                "maskSHA256": hashlib.sha256(packed).hexdigest(),
            },
            indent=2,
        )
    )
    print(len(report), "cached inputs; tree fraction", round(mask.mean(), 3))


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("config", type=Path)
    p.add_argument("cache", type=Path)
    p.add_argument("--fetch", action="store_true")
    args = p.parse_args()
    prepare(read(args.config), args.cache, args.fetch)
