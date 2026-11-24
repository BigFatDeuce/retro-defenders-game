"""Sets a map's battlefield size from the campaign progression (campaign.json "size", EX-147) and
rescales everything authored in battlefield coordinates (paths, hand-placed decor, seas, rivers).
Idempotent: coordinates are scaled from the map's current "field" to the target one.
Usage: python scale_map.py <map_id> [size]   then recompose with compose_map.py."""
import json
import sys
from pathlib import Path

DATA = Path(__file__).resolve().parents[2] / "game" / "data"
BASE = (2560, 1440)


def main():
    map_id = sys.argv[1]
    camp = json.loads((DATA / "campaign.json").read_text(encoding="utf-8"))
    size = float(sys.argv[2]) if len(sys.argv) > 2 else next(float(m.get("size", 1.0)) for m in camp["maps"] if m["id"] == map_id)
    p = DATA / "maps" / f"{map_id}.json"
    m = json.loads(p.read_text(encoding="utf-8"))
    old = m.get("field", list(BASE))
    new = [round(BASE[0] * size), round(BASE[1] * size)]
    kx, ky = new[0] / old[0], new[1] / old[1]
    sc = lambda xy: [round(xy[0] * kx), round(xy[1] * ky)]
    for pa in m["paths"]:
        pa["points"] = [sc(q) for q in pa["points"]]
    c = m["compose"]
    for d in c.get("decor", []):
        d["x"], d["y"] = sc((d["x"], d["y"]))
    for fd in c.get("fields", []):
        fd["x"], fd["y"] = sc((fd["x"], fd["y"]))
        fd["w"], fd["h"] = round(fd["w"] * kx), round(fd["h"] * ky)
    for zone in c.get("seas", []) + c.get("rivers", []):
        zone["points"] = [sc(q) for q in zone["points"]]
        if "deep" in zone:
            zone["deep"] = sc(zone["deep"])
    m["field"] = new
    m["slots"] = "auto"
    p.write_text(json.dumps(m, ensure_ascii=False, indent=1), encoding="utf-8")
    print(map_id, "field", old, "->", new)


if __name__ == "__main__":
    main()
