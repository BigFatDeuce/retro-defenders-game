"""Build a structured inventory of every asset in the Dofus Retro client.

Writes audit/inventory.json and audit/inventory.csv.
Usage: python inventory.py <client retroclient dir> <lang json dir> <out dir>
"""
import csv
import json
import os
import sys
import xml.etree.ElementTree as ET
from collections import Counter, defaultdict
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "swf"))
import swf as S  # noqa: E402

ANIM_PREFIXES = ("static", "walk", "run", "hit", "die", "anim", "bonus", "emote")


def scan(path: str):
    rec = {"path": path, "bytes": os.path.getsize(path)}
    try:
        s = S.SWF(path)
    except Exception as e:  # corrupt or unsupported file
        rec["error"] = str(e)
        return rec
    kinds = Counter(type(c).__name__ for k, c in s.characters.items() if not isinstance(k, tuple))
    rec.update(
        swf_version=s.version,
        width=round(s.width, 1),
        height=round(s.height, 1),
        fps=s.frame_rate,
        root_frames=len(s.root.frames),
        shapes=kinds.get("Shape", 0),
        sprites=kinds.get("Sprite", 0),
        bitmaps=kinds.get("Bitmap", 0),
        sounds=kinds.get("Sound", 0),
        exports=len(s.exports),
        export_sample=sorted(s.exports)[:12],
        imports=[u for u, _ in s.imports],
        errors=s.errors[:3],
    )
    anims = sorted(n for n in s.exports if n.startswith(ANIM_PREFIXES))
    if anims:
        rec["animations"] = anims
        frames = {}
        for n in anims:
            c = s.characters.get(s.exports[n])
            if isinstance(c, S.Sprite):
                frames[n] = c.frame_count
        rec["anim_root_frames"] = frames
    deepest = 0
    for c in s.characters.values():
        if isinstance(c, S.Sprite):
            deepest = max(deepest, c.frame_count)
    rec["max_timeline_frames"] = max(deepest, len(s.root.frames))
    rec["animated"] = rec["max_timeline_frames"] > 1
    if kinds.get("Sound"):
        rec["sound_exports"] = [n for n, cid in s.exports.items() if isinstance(s.characters.get(cid), S.Sound)]
    return rec


def load_json(p):
    with open(p, encoding="utf-8") as f:
        return json.load(f)


def main():
    root = Path(sys.argv[1])
    lang = Path(sys.argv[2])
    out = Path(sys.argv[3])
    out.mkdir(parents=True, exist_ok=True)

    files = sorted(str(p) for p in root.rglob("*.swf"))
    print(f"scanning {len(files)} swf files")
    with ProcessPoolExecutor(max_workers=max(2, (os.cpu_count() or 4) - 2)) as ex:
        recs = list(ex.map(scan, files, chunksize=32))

    # ---------------- name resolution ----------------
    classes = load_json(lang / "classes.json")["G"]
    monsters = load_json(lang / "monsters.json")
    items = load_json(lang / "items.json")["I"]
    spells = load_json(lang / "spells.json")["S"]
    maps = load_json(lang / "maps.json")["MA"]
    audio = load_json(lang / "audio.json")

    sprite_names = {}
    sx = root / "clips" / "sprites" / "sprites.xml"
    if sx.exists():
        for t in ET.parse(sx).getroot():
            for sp in t:
                sprite_names[sp.get("id")] = (sp.get("name"), t.get("name"))
    races = monsters.get("MR", {})
    mon_by_gfx = defaultdict(list)
    for mid, m in monsters["M"].items():
        if isinstance(m, dict) and "g" in m:
            lvls = [g.get("l") for k, g in m.items() if k[:1] == "g" and k[1:].isdigit() and isinstance(g, dict)]
            race = races.get(str(m.get("b")), {}).get("n")
            mon_by_gfx[str(m["g"])].append({"id": int(mid), "name": m.get("n"), "race": race,
                                             "levels": [l for l in lvls if l is not None]})
    item_by_tg = defaultdict(list)
    for iid, it in items["u"].items():
        item_by_tg[(str(it.get("t")), str(it.get("g")))].append(it.get("n"))
    item_types = {k: v.get("n") for k, v in items["t"].items()}
    class_names = {k: v.get("sn") for k, v in classes.items()}
    music_files = {}
    for i, m in enumerate(audio.get("AUM", [])):
        if m:
            music_files[m["f"]] = i

    def rel(p):
        return Path(p).relative_to(root).as_posix()

    for r in recs:
        rp = rel(r["path"])
        r["rel"] = rp
        parts = rp.split("/")
        stem = Path(rp).stem
        cat = parts[1] if parts[0] == "clips" and len(parts) > 2 else parts[0]
        if parts[0] == "data":
            cat = "data/" + parts[1]
        r["category"] = cat
        r["format"] = "SWF (Flash vector/timeline)"
        name = None
        belongs = None
        use = None
        if cat == "sprites" and len(parts) == 3:
            sid = stem
            if sid in sprite_names:
                name, grp = sprite_names[sid]
                belongs = grp
            n = int(sid) if sid.isdigit() else -1
            if 10 <= n <= 121 and n % 10 in (0, 1) and str(n // 10) in class_names:
                name = f"{class_names[str(n // 10)]} ({'mâle' if n % 10 == 0 else 'femelle'})"
                belongs = "classe"
                use = "tour (personnage de classe)"
            if sid in mon_by_gfx:
                ms = mon_by_gfx[sid]
                r["monsters"] = ms[:6]
                if not name:
                    name = ms[0]["name"]
                belongs = belongs or ms[0]["race"]
                use = use or "monstre de vague"
        elif cat == "sprites" and len(parts) > 3:
            belongs = parts[2]
            use = "équipement visible (coiffe/cape/arme/bouclier/familier)" if parts[2] == "accessories" else "monture"
        elif cat == "items" and len(parts) == 4:
            t, g = parts[2], stem
            names = item_by_tg.get((t, g), [])
            name = names[0] if names else None
            r["item_type"] = item_types.get(t)
            if len(names) > 1:
                r["item_names"] = names[:8]
            use = "icône d'objet (UI panoplies)"
        elif cat == "spells" and len(parts) == 4 and parts[2] == "icons":
            sp = spells.get(stem)
            name = sp.get("n") if sp else None
            use = "icône de sort (UI)"
        elif cat == "spells":
            use = "animation d'effet de sort (projectiles, impacts, glyphes...)"
        elif cat == "gfx":
            use = "tuiles de sol (g*) / objets de décor (o*) pour composer les cartes"
        elif cat == "artworks":
            belongs = parts[2] if len(parts) > 3 else None
            if belongs == "breeds" and stem.isdigit():
                name = class_names.get(str(int(stem) // 10) if int(stem) >= 10 else stem)
            use = "illustration (menus, encyclopédie)"
        elif cat == "data/maps":
            mid = stem.split("_")[0]
            mm = maps["m"].get(mid)
            if mm:
                sa = maps["sa"].get(str(mm.get("sa")), {})
                name = f"map {mid} [{mm.get('x')},{mm.get('y')}]"
                belongs = sa.get("n")
            use = "données de carte chiffrées (clé serveur absente) — référence de zone uniquement"
        elif cat == "audio":
            use = "musiques (musics.swf) / bruitages (effects.swf)"
        r["name"] = name
        r["belongs_to"] = belongs
        r["potential_use"] = use

    recs.sort(key=lambda r: r["rel"])
    for r in recs:
        r.pop("path", None)
    (out / "inventory.json").write_text(json.dumps(recs, ensure_ascii=False, indent=0), encoding="utf-8")
    cols = ["rel", "category", "name", "belongs_to", "format", "bytes", "width", "height", "root_frames",
            "max_timeline_frames", "animated", "shapes", "sprites", "bitmaps", "sounds", "exports",
            "animations", "potential_use", "error"]
    with open(out / "inventory.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f, delimiter=";")
        w.writerow(cols)
        for r in recs:
            row = []
            for c in cols:
                v = r.get(c)
                if isinstance(v, list):
                    v = " ".join(map(str, v))
                row.append("" if v is None else v)
            w.writerow(row)
    cats = Counter(r["category"] for r in recs)
    print(json.dumps(cats, indent=1))
    print("errors:", sum(1 for r in recs if r.get("error")))


if __name__ == "__main__":
    main()
