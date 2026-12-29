# Compile OSM resort-scale reference layers from local files, not patrol data.
from pathlib import Path
import osmium, math, json, zlib, collections, argparse
from shapely.geometry import Point, box, LineString, Polygon
from shapely.strtree import STRtree
from shapely.affinity import affine_transform

A = Path(__file__).resolve().parents[1] / "assets" / "baker"
parser = argparse.ArgumentParser(
    description="Rebuild per-pack context from regional PBF cuts. See ADD_A_MOUNTAIN.md."
)
parser.add_argument(
    "input", type=Path, help="Directory containing PBF files and dump/<key>.json"
)
parser.add_argument(
    "output", type=Path, help="Staging directory, NOT the assets folder"
)
args = parser.parse_args()
if args.output.resolve() == A:
    parser.error("Use a staging directory")
args.output.mkdir(parents=True, exist_ok=True)
out = []
cnt = collections.Counter()


class H(osmium.SimpleHandler):
    def way(s, w):
        t = dict(w.tags)
        k = None
        if t.get("landuse") == "winter_sports":
            k = "edge"
        elif t.get("piste:boundary") or "ski" in t.get("boundary", ""):
            k = "bound"
        elif (
            t.get("hazard")
            in ["avalanche", "falling_rocks", "landslide", "rockfall", "cliff"]
            or t.get("piste:type") == "downhill"
            and (t.get("access") == "no" or t.get("ski") == "no")
        ):
            k = "danger"
        elif "skitour" in t.get("piste:type", "") and "highway" not in t:
            k = "tour"
        elif t.get("natural") in ("cliff", "water", "bare_rock", "scree", "glacier"):
            k = t["natural"]
        elif t.get("waterway") in ("river", "stream", "canal"):
            k = "river" if t["waterway"] == "river" else "creek"
        elif (
            t.get("highway")
            in [
                "motorway",
                "trunk",
                "primary",
                "secondary",
                "tertiary",
                "unclassified",
                "residential",
                "service",
                "living_street",
                "track",
            ]
            and t.get("service") not in ["driveway", "parking_aisle"]
            and "piste:type" not in t
        ):
            k = (
                "road"
                if t["highway"]
                not in ["service", "track", "residential", "living_street"]
                else "lane"
            )
        if not k:
            return
        g = [(p.location.lon, p.location.lat) for p in w.nodes if p.location.valid()]
        if len(g) > 1:
            out.append((k, t.get("name", ""), g))
            cnt[k] += 1
        if k == "bound":
            print(t)


for c in ["us", "canada"]:
    H().apply_file(str(args.input / (c + ".cut.osm.pbf")), locations=True)

rows = {
    **{"wa" + str(i): r for i, r in enumerate(json.load(open(A / "atlas.json")))},
    **{r["key"]: r for r in json.load(open(A / "usa.json"))},
}
lines = [(k, n, LineString(g)) for k, n, g in out if k != "edge"]


class H(osmium.SimpleHandler):
    def area(s, a):
        if a.tags.get("landuse") != "winter_sports":
            return
        for o in a.outer_rings():
            if len(list(a.inner_rings(o))):
                continue
            p = Polygon([(q.lon, q.lat) for q in o])
            if p.is_valid:
                lines.append(("edge", a.tags.get("name", ""), p))


for c in ["us", "canada"]:
    H().apply_file(str(args.input / (c + ".osm.pbf")), locations=True)
tree = STRtree([v[2] for v in lines])
index = {}
cnt = collections.Counter()
fs = collections.Counter()
f = open(args.output / "land.bin", "wb")
edges = {}
for key, r in rows.items():
    h = r["width"] / 2
    lat = r["lat"]
    lon = r["lon"]
    x = 111320 * math.cos(math.radians(lat))
    z = 111320
    bb = box(-h, -h, h, h)
    out = []
    per = []
    for i in sorted(
        tree.query(box(lon - h / x, lat - h / z, lon + h / x, lat + h / z))
    ):
        k, n, g = lines[i]
        g = affine_transform(g, [x, 0, 0, -z, -x * lon, z * lat])
        if k == "edge":
            if g.area < 20000:
                continue
            if g.distance(box(-h * 0.18, -h * 0.18, h * 0.18, h * 0.18)) > 0:
                continue
            if not per:
                loc = json.load(open(args.input / "dump" / (key + ".json")))
                tests = [
                    Point(*a[:2])
                    for w in loc["items"]
                    if w["kind"] == "lift"
                    for a in (w["p"][0], w["p"][-1])
                ]
            if (
                not tests
                or sum(g.buffer(25).covers(a) for a in tests) < len(tests) * 0.8
            ):
                continue
            if max(abs(v) for v in g.bounds) > h * 2.2:
                continue
            g = LineString(g.exterior)
            per.append(n)
        else:
            g = g.intersection(bb)
        if g.is_empty:
            continue
        for p in getattr(g, "geoms", [g]):
            if p.geom_type != "LineString":
                continue
            if p.length < {"lane": 55, "water": 60, "bare_rock": 125, "scree": 125}.get(
                k, 8
            ):
                continue
            coords = p.simplify(
                {
                    "edge": 2,
                    "cliff": 1,
                    "danger": 1,
                    "creek": 3,
                    "lane": 3,
                    "road": 2,
                }.get(k, 5)
            ).coords
            q = []
            u = v = 0
            for a, b in coords:
                a, b = round(a), round(b)
                q.extend([a - u, b - v])
                u, v = a, b
            out.append(
                [k, n[:44] if k not in ("lane", "bare_rock", "scree") else "", q]
            )
            cnt[k] += 1
    if per:
        edges[key] = per
    fs.update(set(a[0] for a in out))
    data = zlib.compress(
        json.dumps(out, separators=(",", ":"), ensure_ascii=False).encode(), 9
    )
    index[key] = [f.tell(), len(data)]
    f.write(data)
print(cnt, fs, f.tell(), edges.get("wa0"))
json.dump({"index": index}, open(args.output / "land.json", "w"))
json.dump(edges, open(args.output / "per.json", "w"))
