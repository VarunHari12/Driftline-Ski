"""Compare the raw atlas sampled by tool/sample_pitch.dart with regional OSM.
No downloaded data, routing or resort ratings are edited. Requires shapely >=2;
provide locally clipped .osm.pbf file(s) with nodes (osmium) or --ways JSON.
"""

from collections import Counter, defaultdict
import argparse, csv, json, math, re, unicodedata
from pathlib import Path
from shapely.geometry import LineString


def load(p):
    return json.loads(Path(p).read_text())


def fold(s):
    return re.sub("[^a-z0-9]", "", unicodedata.normalize("NFKD", s.lower()))


def csvrow(seq):
    return [
        "'" + v
        if isinstance(v, str) and v.startswith(("=", "@", "+", "-")) and len(v) > 1
        else v
        for v in seq
    ]


def osm(paths, ids):
    import osmium

    data = {}

    class Reader(osmium.SimpleHandler):
        def way(self, w):
            if w.id not in ids:
                return
            if not any(
                x in w.tags
                for x in [
                    "piste:type",
                    "piste:name",
                    "piste:difficulty",
                    "aerialway",
                    "ski",
                    "piste:grooming",
                    "piste:status",
                ]
            ):
                return
            data[w.id] = [
                dict(w.tags),
                [(n.lat, n.lon) for n in w.nodes if n.location.valid()],
            ]

    reader = Reader()
    for path in paths:
        reader.apply_file(path, locations=True, idx="flex_mem")
    return data


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("geometry")
    p.add_argument("pitch")
    p.add_argument("out", type=Path)
    src = p.add_mutually_exclusive_group(required=True)
    src.add_argument("--ways")
    src.add_argument("--pbf", nargs="+")
    a = p.parse_args()
    a.out.mkdir(exist_ok=True, parents=True)
    folder = Path("assets/baker")
    allrows = load(folder / "atlas.json") + load(folder / "usa.json")
    maps = {r.get("key", f"wa{i}"): r for i, r in enumerate(allrows)}
    st = {k: Counter() for k in maps}
    flags = []
    roles = {
        i: key
        for key, ids in load("tool/trail_review.json")["roles"].items()
        for i in ids
    }
    with open(a.geometry) as f:
        ids = Counter((k, i) for k, i, *_ in map(json.loads, f))
    ways = (
        {int(k): v for k, v in load(a.ways)[0].items()}
        if a.ways
        else osm(a.pbf, {i for k, i in ids})
    )
    seen = defaultdict(dict)
    with open(a.geometry) as f, open(a.pitch) as g:
        for row, heights in zip(map(json.loads, f), map(json.loads, g), strict=True):
            k, i, n, d, area, routable, c = row
            assert row[:5] == heights[:5], "Geometry/profile input mismatch"
            inside, h = heights[-2:]
            r = maps[k]
            stats = st[k]
            stats["raw"] += 1
            role = roles.get(i, "base")
            stats[role] += 1
            if role == "omit":
                continue
            assert role in ("base", "connector") or not routable
            todo = []
            delta = drop = ""
            osmname = osmgrade = ""
            if not inside:
                todo.append("edge")
            if not n:
                stats["unnamed"] += 1
            if not area and inside and len(h) > 6:
                stats["profile"] += 1
                drop = round((h[0] - h[-1]) / 10)
                if drop < 0:
                    h = h[::-1]
                if max(abs(x - y) for x, y in zip(h, h[6:])) > 840:
                    todo.append("steep_60m")
                if max(y - x for x, y in zip(h, h[6:])) > 135:
                    todo.append("uphill_60m")
            if i in ways:
                stats["id_match"] += 1
                t, points = ways[i]
                osmname = t.get("piste:name") or t.get("name") or ""
                osmgrade = t.get("piste:difficulty", "")
                if n and osmname and fold(osmname) not in fold(n):
                    todo.append("name")
                if osmgrade and d != osmgrade:
                    todo.append("grade")
                if "downhill" not in t.get("piste:type", ""):
                    todo.append("use")
                if len(points) > 1 and len(c) >= 4:
                    mx = 111320 * math.cos(math.radians(r["lat"]))

                    def xy(lat, lon):
                        return ((lon - r["lon"]) * mx, (r["lat"] - lat) * 111320)

                    raw = LineString([xy(*p) for p in points])
                    coords = [xy(*p) for p in zip(c[::2], c[1::2], strict=True)]
                    delta = round(LineString(coords).hausdorff_distance(raw), 1)
                    stats["geometry"] += 1
                    if delta > 40:
                        todo.append("shape")
                    sig = tuple((round(x), round(y)) for x, y in coords)
                    sig = min(sig, sig[::-1])
                    last = seen[k].get(sig)
                    if last and n and last != n:
                        todo.append("shared_shape")
                    seen[k][sig] = n
            else:
                todo.append("no_id_match")
            if todo:
                stats.update(todo)
                stats["flagged"] += 1
                flags.append(
                    [
                        k,
                        r["name"],
                        i,
                        n,
                        d,
                        role,
                        ids[k, i],
                        ";".join(todo),
                        osmname,
                        osmgrade,
                        delta,
                        drop,
                        r.get("evidence", {}).get(str(i), ""),
                    ]
                )
    total = sum(st.values(), Counter())
    print(total)
    print(len(st), "packs")
    with open(a.out / "review-queue.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(
            "key resort id name source_grade role pieces flags osm_name osm_grade shape_diff_m net_drop_m app_note".split()
        )
        w.writerows(map(csvrow, flags))
    keys = "raw omit base connector restricted unofficial context unnamed id_match geometry profile flagged shape shared_shape grade name use edge uphill_60m steep_60m no_id_match".split()
    with open(a.out / "mountains.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["key", "resort", "state", "country"] + keys)
        for k, r in maps.items():
            w.writerow(
                csvrow(
                    [k, r["name"], r.get("state", "WA"), r.get("country", "US")]
                    + [st[k][q] for q in keys]
                )
            )


if __name__ == "__main__":
    main()
