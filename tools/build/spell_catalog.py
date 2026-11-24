"""Build the central spell catalogue: every class spell -> its original Dofus Retro visual resources.

Sources (all recorded per entry):
  * extract/lang/json/spells.json, classes.json   client lang data (names, classes, icons)
  * extract/thirdparty/spell_visuals_codebreak.json   per-spell <Sprite> and <SpriteInfos> as sent by the
    server in GA;300 (Codebreak emulator data, res/data/xml/spells.xml) — the client itself has no such table
  * clips/sprites/<class gfx>.swf                 checks the caster animation really exists
  * clips/spells/<sprite>.swf                     checks the effect clip exists and whether it moves itself
  * game/data/spell_catalog_overrides.json        documented manual corrections (optional)

Writes game/data/spell_catalog.json. Timings are filled in later by build_assets.py step "spellfx".
Usage: python spell_catalog.py
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_assets as B  # noqa: E402
import swf as S  # noqa: E402

THIRD = B.ROOT / "extract" / "thirdparty" / "spell_visuals_codebreak.json"
OUT = B.DATA / "spell_catalog.json"
OVERRIDES = B.DATA / "spell_catalog_overrides.json"

# First number of SpriteInfos (display type), as observed in the effect clips themselves:
#   1x  clip played in place (0 = on the caster, 1 = on the target)
#   2x  clip carried by the client in a straight line, 3x carried along an arc (x=1: oriented along its path)
#   4x/5x clip anchored on the caster and oriented toward the target (x=1); clips that read
#         _parent.cellFrom/cellTo/angle also cover the exact distance themselves.
DISPLAY = {
    0: ("none", False), 10: ("at_caster", False), 11: ("at_target", False),
    20: ("projectile_line", False), 21: ("projectile_line", True),
    30: ("projectile_arc", False), 31: ("projectile_arc", True),
    40: ("from_caster", False), 41: ("from_caster", True),
    50: ("from_caster", False), 51: ("from_caster", True),
}
CLASS_KEYS = {1: "feca", 2: "osamodas", 3: "enutrof", 4: "sram", 5: "xelor", 6: "ecaflip", 7: "eniripsa",
              8: "iop", 9: "cra", 10: "sadida", 11: "sacrieur", 12: "pandawa"}
ELEMENTS = {91: "eau", 92: "terre", 93: "air", 94: "feu", 95: "neutre", 96: "eau", 97: "terre", 98: "air",
            99: "feu", 100: "neutre"}


def uses_cell_params(swf_obj) -> bool:
    """True when the clip's scripts read _parent.cellFrom / cellTo (it positions itself)."""
    blobs = []
    for c in [swf_obj.root] + list(swf_obj.characters.values()):  # root instances carry clip events too
        if isinstance(c, S.Sprite):
            for fr in c.frames:
                blobs += fr.actions
                for op in fr.ops:
                    if isinstance(op, S.PlaceOp) and op.clip_actions:
                        blobs += [b for _, b in op.clip_actions]
    return any(b"cellTo" in b or b"cellFrom" in b for b in blobs)


def main():
    spells = B.jload(B.LANG / "spells.json")["S"]
    classes = B.jload(B.LANG / "classes.json")["G"]
    visuals = json.loads(THIRD.read_text(encoding="utf-8"))
    overrides = json.loads(OVERRIDES.read_text(encoding="utf-8")) if OVERRIDES.exists() else {}
    catalog = {"_doc": __doc__.strip().splitlines()[0], "sources": {
        "lang": "spells_fr / classes_fr (CDN officiel du client)",
        "visuals": "Codebreak res/data/xml/spells.xml : <Sprite> et <SpriteInfos> (données envoyées par le serveur, GA;300)",
        "display_types": {str(k): v[0] + (" (orienté)" if v[1] else "") for k, v in DISPLAY.items()},
    }, "spells": {}}
    problems = []
    class_swfs = {}
    for cid, c in classes.items():
        key = CLASS_KEYS[int(cid)]
        sw = B.get_swf(B.CLIPS / "sprites" / f"{int(cid) * 10}.swf")
        class_swfs[key] = sw
        for sid in c["s"]:
            sid = str(sid)
            sp = spells.get(sid, {})
            vis = visuals.get(sid)
            entry = {"id": int(sid), "name": sp.get("n"), "class": key, "class_name": c["sn"],
                     "icon": sp.get("i", {}).get("up")}
            lvl = sp.get("l5") or sp.get("l1") or []
            effs = lvl[0] if lvl else []
            entry["elements"] = sorted({ELEMENTS[e[0]] for e in effs if e and e[0] in ELEMENTS})
            if vis is None:
                entry["status"] = "missing_visual_data"
                problems.append(f"{sid} {entry['name']}: absent des données visuelles")
                catalog["spells"][sid] = entry
                continue
            a, b, c3 = (int(x) for x in vis["infos"].split(","))
            kind, rotate = DISPLAY.get(a, ("unknown", False))
            cast = f"anim{b}" if b >= 0 else None
            cast_ok = cast is not None and (cast + "R") in sw.exports
            entry["cast"] = {"anim": cast, "exists": cast_ok, "source": f"SpriteInfos[1]={b}"}
            if cast and not cast_ok:
                problems.append(f"{sid} {entry['name']}: animation {cast} absente du sprite {int(cid) * 10}")
            fx_swf = vis["sprite"] if vis["sprite"] > 0 else None
            fx_path = B.CLIPS / "spells" / f"{fx_swf}.swf" if fx_swf else None
            self_moves = None
            if fx_path is not None:
                if not fx_path.exists():
                    problems.append(f"{sid} {entry['name']}: clip d'effet {fx_swf} absent")
                    fx_swf = None
                else:
                    self_moves = uses_cell_params(B.get_swf(fx_path))
            entry["visual"] = {"swf": fx_swf, "kind": kind if fx_swf else "none", "rotate": rotate,
                               "raw": vis["infos"], "display": a, "flag": c3, "clip_reads_cells": self_moves,
                               "atlas": f"spell_{fx_swf}" if fx_swf else None}
            entry["resources"] = {
                "caster_sprite": f"clips/sprites/{int(cid) * 10}.swf#{cast}R/L" if cast else None,
                "fx_clip": f"clips/spells/{fx_swf}.swf" if fx_swf else None,
                "icon": f"clips/spells/icons/up/{entry['icon']}.swf" if entry["icon"] else None,
            }
            entry["status"] = "ok"
            if sid in overrides:
                ov = overrides[sid]
                for k, v in ov.items():
                    if k == "reason":
                        continue
                    if isinstance(v, dict) and isinstance(entry.get(k), dict):
                        entry[k].update(v)
                    else:
                        entry[k] = v
                entry["override_reason"] = ov.get("reason", "")
            catalog["spells"][sid] = entry
    # keep previously measured timings
    if OUT.exists():
        old = json.loads(OUT.read_text(encoding="utf-8")).get("spells", {})
        for sid, e in catalog["spells"].items():
            if sid in old and "timing" in old[sid] and old[sid].get("visual", {}).get("swf") == e.get("visual", {}).get("swf"):
                e["timing"] = old[sid]["timing"]
    # spells used outside the class lists: monster abilities, summon invocations, player spells
    mons = B.jload(B.DATA / "monsters.json")
    extra = {}
    for mk, m in mons["monsters"].items():
        for ab in m.get("abilities", []):
            if ab.get("dofus_spell"):
                extra[str(ab["dofus_spell"])] = ("monstre", m["name"], m["gfx"])
    for sk, sm in mons["summons"].items():
        if sm.get("dofus_spell") and str(sm["dofus_spell"]) not in catalog["spells"]:
            extra[str(sm["dofus_spell"])] = ("invocation", sm["name"], None)
    hp_ = B.DATA / "heroes.json"
    if hp_.exists():
        for hk, h in B.jload(hp_)["heroes"].items():
            for sp in h.get("spells", []):
                if sp.get("dofus_spell"):
                    extra.setdefault(str(sp["dofus_spell"]), ("héros", h["name"], h["gfx"]))
    extra.setdefault("157", ("joueur", "Colère céleste", None))
    extra.setdefault("369", ("joueur", "Foudroiement", None))
    for sid, (owner, owner_name, gfx) in extra.items():
        if sid in catalog["spells"]:
            continue
        vis = visuals.get(sid)
        sp = spells.get(sid, {})
        entry = {"id": int(sid), "name": sp.get("n") or (vis or {}).get("name"), "class": owner, "class_name": owner_name,
                 "icon": sp.get("i", {}).get("up"), "elements": []}
        if vis is None:
            entry["status"] = "missing_visual_data"
            problems.append(f"{sid} {entry['name']}: absent des données visuelles")
            catalog["spells"][sid] = entry
            continue
        a, b, c3 = (int(x) for x in vis["infos"].split(","))
        kind, rotate = DISPLAY.get(a, ("unknown", False))
        cast = f"anim{b}" if b >= 0 else None
        cast_ok = False
        if gfx and cast:
            msw = B.CLIPS / "sprites" / f"{gfx}.swf"
            cast_ok = msw.exists() and (cast + "R") in B.get_swf(msw).exports
        entry["cast"] = {"anim": cast, "exists": cast_ok, "source": f"SpriteInfos[1]={b}", "sprite_gfx": gfx}
        fx_swf = vis["sprite"] if vis["sprite"] > 0 and (B.CLIPS / "spells" / f"{vis['sprite']}.swf").exists() else None
        entry["visual"] = {"swf": fx_swf, "kind": kind if fx_swf else "none", "rotate": rotate, "raw": vis["infos"],
                           "display": a, "flag": c3,
                           "clip_reads_cells": uses_cell_params(B.get_swf(B.CLIPS / "spells" / f"{fx_swf}.swf")) if fx_swf else None,
                           "atlas": f"spell_{fx_swf}" if fx_swf else None}
        entry["resources"] = {"fx_clip": f"clips/spells/{fx_swf}.swf" if fx_swf else None,
                              "caster_sprite": f"clips/sprites/{gfx}.swf#{cast}R" if gfx and cast else None}
        entry["status"] = "ok"
        catalog["spells"][sid] = entry
    catalog["problems"] = problems
    OUT.write_text(json.dumps(catalog, ensure_ascii=False, indent=1), encoding="utf-8")
    kinds = {}
    for e in catalog["spells"].values():
        k = e.get("visual", {}).get("kind", "?")
        kinds[k] = kinds.get(k, 0) + 1
    print(f"{len(catalog['spells'])} sorts catalogués ; types : {kinds}")
    print(f"{len(problems)} problème(s) :")
    for p in problems:
        print("  -", p)


if __name__ == "__main__":
    main()
