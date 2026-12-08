"""data/osm_raw.json -> data/campus.json in metres. +x along the main street, -z uphill. No OSM names kept."""
import json, math, sys

GATES, FIELD = 143798969, 19912775
KINDS = {21340756: "arts", 20168831: "museum", 19912993: "library_tower", 20168923: "library_low"}
WIDTHS = {"primary": 14, "secondary": 12, "tertiary": 10, "residential": 8, "unclassified": 8,
          "service": 5, "pedestrian": 5, "footway": 2.5, "path": 2.5, "steps": 2.5}

els = json.load(open(sys.argv[1], encoding="utf-8"))["elements"]
by_id = {e["id"]: e for e in els}
lat0 = sum(p["lat"] for p in by_id[GATES]["geometry"]) / len(by_id[GATES]["geometry"])
lon0 = sum(p["lon"] for p in by_id[GATES]["geometry"]) / len(by_id[GATES]["geometry"])

def metres(p):  # east, north
    return ((p["lon"] - lon0) * 111320 * math.cos(math.radians(lat0)), (p["lat"] - lat0) * 111132)

# Direction of the main street, from its own end points.
street = [metres(p) for e in els if e["tags"].get("name") == "Rue Sherbrooke Ouest" for p in e["geometry"]]
a, b = min(street), max(street)
angle = math.atan2(b[1] - a[1], b[0] - a[0])

def local(p):
    e, n = metres(p)
    x = e * math.cos(angle) + n * math.sin(angle)
    up = -e * math.sin(angle) + n * math.cos(angle)
    return [round(x, 1), round(-up, 1)]

def named_x(name):
    return [local(p) for e in els if e["tags"].get("name") == name for p in e["geometry"]]

def side_x(name, z=-200):
    return min(named_x(name), key=lambda p: abs(p[1] - z))[0]

# Every university building in the data, with a margin; the main street stays the south edge.
def university(t):
    return t.get("building") in ("university", "college") or "university" in str(t.get("operator", "")).lower()

campus = [local(p) for e in els if "building" in e.get("tags", {}) and university(e["tags"]) for p in e["geometry"]]
bounds = [round(min(p[0] for p in campus) - 15), round(max(p[0] for p in campus) + 15), round(min(p[1] for p in campus) - 15), 40]  # min x, max x, min z, max z
# The first, smaller map (between the two side streets): every building there keeps its roof ramp.
xs = sorted([side_x("Rue McTavish"), side_x("Rue University")])
core = [round(xs[0] - 12), round(xs[1] + 12), -520, 40]

def inside(p):
    return bounds[0] <= p[0] <= bounds[1] and bounds[2] <= p[1] <= bounds[3]

def number(text):
    try:
        return float(str(text).split()[0])
    except (ValueError, IndexError):
        return None

def outline(e):
    pts = [local(p) for p in e["geometry"]]
    if len(pts) > 1 and pts[0] == pts[-1]:
        pts = pts[:-1]
    area = sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(pts, pts[1:] + pts[:1]))
    return pts if area > 0 else pts[::-1]

def centre(pts):
    return [sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts)]

out = {"bounds": bounds, "buildings": [], "roads": [], "field": outline(by_id[FIELD]),
       "gates": [round(v, 1) for v in centre(outline(by_id[GATES]))]}
for e in els:
    t = e["tags"]
    if "building" in t and e["id"] != GATES:
        pts = outline(e)
        if len(pts) < 3 or not inside(centre(pts)):
            continue
        h = number(t.get("height")) or (number(t.get("building:levels")) or 0) * 3.5 or 11.0
        c = centre(pts)
        in_core = core[0] <= c[0] <= core[1] and core[2] <= c[1] <= core[3]
        ramp = in_core or (university(t) and h <= 15.0)  # roof ramps: the old map, plus low campus buildings
        out["buildings"].append({"id": e["id"], "h": h, "kind": KINDS.get(e["id"], ""), "ramp": ramp, "pts": pts})
    elif t.get("highway") in WIDTHS and t.get("tunnel") != "yes" and t.get("indoor") != "yes" and not t.get("layer", "0").startswith("-"):
        pts = [local(p) for p in e["geometry"]]
        run = []
        for p in pts + [None]:
            if p is not None and inside(p):
                run.append(p)
                continue
            if len(run) > 1:
                out["roads"].append({"w": WIDTHS[t["highway"]], "pts": run})
            run = []

json.dump(out, open(sys.argv[2], "w", newline="\n"), separators=(",", ":"))
print("ramps", sum(1 for b in out["buildings"] if b["ramp"]), "bounds", bounds, "gates", out["gates"], "buildings", len(out["buildings"]), "roads", len(out["roads"]))
for bld in out["buildings"]:
    if bld["kind"]:
        c = centre(bld["pts"])
        w = [max(p[i] for p in bld["pts"]) - min(p[i] for p in bld["pts"]) for i in (0, 1)]
        print(bld["kind"], [round(v) for v in c], "size", [round(v) for v in w], bld["h"])
print("field", [round(v) for v in centre(out["field"])])
for n in ("Rue Sherbrooke Ouest", "Avenue du Docteur-Penfield"):
    near = [p for p in named_x(n) if bounds[0] - 60 <= p[0] <= bounds[1] + 60]
    print(n, "z", min((p[1] for p in near), default=None), max((p[1] for p in near), default=None))
