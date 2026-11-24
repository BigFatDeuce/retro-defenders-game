"""Cross-check every reference in game/data against each other and against generated assets.

Usage: python tools/validate_data.py      (exit code 1 on errors)
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "game" / "data"
GEN = ROOT / "game" / "assets" / "gen"
errors, warnings = [], []


def load(name):
    return json.loads((DATA / name).read_text(encoding="utf-8"))


classes = load("classes.json")
spells = load("spells.json")["spells"]
outfits = load("outfits.json")["outfits"]
mons = load("monsters.json")
fx = load("fx.json")["fx"]
music = load("music.json")
campaign = load("campaign.json")

# classes -> levels -> spells / outfits / summons
for key, c in classes.items():
    if key.startswith("_"):
        continue
    levels = [(i, lv) for i, lv in enumerate(c["levels"])]
    for b in ("A", "B"):
        levels += [(3 + i, lv) for i, lv in enumerate(c["branches"][b]["levels"])]
    for i, lv in levels:
        where = f"{key} niveau {i}"
        for sp in [lv["attack"]] + lv.get("spells", []):
            if sp not in spells:
                errors.append(f"{where}: sort inconnu {sp}")
        o = lv["outfit"]
        if o not in outfits:
            errors.append(f"{where}: tenue inconnue {o}")
        elif not (GEN / "characters" / f"{o}.json").exists():
            errors.append(f"{where}: atlas manquant characters/{o}.json (relancer build_assets characters)")
        sm = lv.get("summon")
        if sm:
            for cr in [sm["creature"]] + ([sm["extra"]] if sm.get("extra") else []):
                if cr not in mons["summons"]:
                    errors.append(f"{where}: invocation inconnue {cr}")
    if len(c["levels"]) != 3 or any(len(c["branches"][b]["levels"]) != 2 for b in ("A", "B")):
        errors.append(f"{key}: il faut 3 niveaux communs + 2 par voie")

# spells -> catalogue (single source of truth for every visual)
catalog = load("spell_catalog.json")["spells"]
prefix = {"cra": "cra", "feca": "feca", "osa": "osamodas", "enu": "enutrof", "sram": "sram", "xel": "xelor",
          "eca": "ecaflip", "eni": "eniripsa", "iop": "iop", "sad": "sadida", "sac": "sacrieur", "pan": "pandawa"}
for k, sp in spells.items():
    for bad in ("fx", "anim", "sound"):
        if bad in sp:
            errors.append(f"sort {k}: champ visuel '{bad}' interdit hors du catalogue")
    e = catalog.get(str(sp.get("dofus")))
    if e is None:
        errors.append(f"sort {k}: sort Dofus {sp.get('dofus')} absent du catalogue")
        continue
    cls = prefix.get(k.split("_")[0])
    if cls and e.get("class") != cls:
        errors.append(f"sort {k}: le sort Dofus {sp.get('dofus')} ({e.get('name')}) appartient à {e.get('class')}, pas à {cls}")
    v = e.get("visual", {})
    if v.get("atlas") and not (GEN / "fx" / f"{v['atlas']}.json").exists():
        warnings.append(f"sort {k}: visuel {v['atlas']} pas encore généré")
    if e.get("cast", {}).get("anim") and not e["cast"].get("exists"):
        errors.append(f"sort {k}: animation {e['cast']['anim']} absente du sprite")
    if sp.get("icon") and not (GEN / "icons" / "spells" / f"{sp['icon']}.png").exists():
        warnings.append(f"sort {k}: icône {sp['icon']} non générée")
    if sp.get("kind") in ("projectile", "instant", "aoe", "line", "self_aoe", "glyph", "trap") and "dmg" not in sp:
        errors.append(f"sort {k}: dégâts manquants")

# monsters / summons -> sprites
for k, m in list(mons["monsters"].items()) + list(mons["summons"].items()):
    if not (GEN / "monsters" / f"m{m['gfx']}.json").exists():
        errors.append(f"monstre {k}: atlas manquant monsters/m{m['gfx']}.json")
    for ab in m.get("abilities", []):
        if ab["type"] == "summon" and ab["creature"] not in mons["monsters"]:
            errors.append(f"monstre {k}: invoque un monstre inconnu {ab['creature']}")

# maps -> waves, paths, slots, music, background
for entry in campaign["maps"]:
    path = DATA / "maps" / f"{entry['id']}.json"
    if not path.exists():
        if entry.get("playable"):
            errors.append(f"carte {entry['id']}: marquée jouable mais absente")
        continue
    m = json.loads(path.read_text(encoding="utf-8"))
    pids = {p["id"] for p in m["paths"]}
    for wi, w in enumerate(m["waves"]):
        for g in w["groups"]:
            if g["monster"] not in mons["monsters"]:
                errors.append(f"carte {entry['id']} vague {wi + 1}: monstre inconnu {g['monster']}")
            if g.get("path") and g["path"] not in pids and g["path"] != "random":  # "random": a fork, each monster picks a path
                errors.append(f"carte {entry['id']} vague {wi + 1}: chemin inconnu {g['path']}")
    # map elements with an area (EX-244): they stand beside a road (their effect lands on its nearest point),
    # never far from it, and not on a build slab
    import math
    for it in m.get("interactives", []):
        if it.get("type") not in ("slow_zone", "block", "scare"):
            continue
        if "at_path" in it:
            if it["at_path"][0] not in pids:
                errors.append(f"carte {entry['id']}: élément {it['id']} sur un chemin inconnu")
            if abs(it["at_path"][2]) > 320:
                errors.append(f"carte {entry['id']}: élément {it['id']} à {abs(it['at_path'][2])} px de la route (320 au plus)")
            continue
        if "x" not in it:
            continue
        best = 1e9
        for pth in m["paths"]:
            for (ax, ay), (bx, by) in zip(pth["points"], pth["points"][1:]):
                ll = (bx - ax) ** 2 + (by - ay) ** 2
                t = max(0.0, min(1.0, ((it["x"] - ax) * (bx - ax) + (it["y"] - ay) * (by - ay)) / ll))
                best = min(best, math.hypot(it["x"] - ax - t * (bx - ax), it["y"] - ay - t * (by - ay)))
        if best > 320:
            errors.append(f"carte {entry['id']}: élément {it['id']} à {best:.0f} px de la route (320 au plus) : sa zone ne touche personne")
    if not m.get("slots"):
        errors.append(f"carte {entry['id']}: aucun emplacement")
    for ctx in (m.get("music"), m.get("music_boss")):
        if ctx and ctx not in music["contexts"]:
            errors.append(f"carte {entry['id']}: contexte musical inconnu {ctx}")
    bg = m.get("background", "").replace("res://", "")
    if bg and not (ROOT / "game" / bg).exists():
        errors.append(f"carte {entry['id']}: fond manquant {bg} (relancer compose_map)")

# heroes (EX-159, EX-417): spell kinds the game knows, the summons they call, the drawn icons and bombs
heroes = load("heroes.json")
KINDS = {"strike", "bolt", "aoe", "aoe_target", "heal_self", "heal_allies", "shield_self", "summon", "leap", "bomb"}
SPECIALS = {"nova", "volley", "frenzy", "rally", "flurry", "bulwark", "detonate"}
for hid in heroes["order"]:
    if hid not in heroes["heroes"]:
        errors.append(f"héros {hid}: dans order mais non défini")
n_maps = len(campaign["maps"])
for hid, h in heroes["heroes"].items():
    if hid not in heroes["order"]:
        errors.append(f"héros {hid}: absent de order")
    if int(h.get("unlock_after", 0)) >= n_maps:
        errors.append(f"héros {hid}: unlock_after {h['unlock_after']} au-delà des {n_maps} cartes de la campagne")
    for sp in h.get("spells", []):
        if sp["type"] not in KINDS:
            errors.append(f"héros {hid}: sort {sp['id']} de type inconnu {sp['type']}")
        if sp["type"] == "summon" and sp.get("creature") not in mons["summons"]:
            errors.append(f"héros {hid}: sort {sp['id']} invoque une créature inconnue {sp.get('creature')}")
        if sp["type"] == "bomb":
            for k in ("el", "dmg", "radius", "fuse"):
                if k not in sp:
                    errors.append(f"héros {hid}: bombe {sp['id']} sans {k}")
            if not (GEN / "roublard" / f"bomb_{sp.get('el')}.png").exists():
                errors.append(f"héros {hid}: image de bombe manquante bomb_{sp.get('el')}.png (relancer roublard_art.py)")
        if sp.get("drawn_icon") and not (GEN / "icons" / "spells" / f"h{sp['dofus_spell']}.png").exists():
            errors.append(f"héros {hid}: icône dessinée manquante h{sp['dofus_spell']}.png (relancer roublard_art.py)")
    spx = h.get("special")
    if spx and spx["type"] not in SPECIALS:
        errors.append(f"héros {hid}: sort spécial de type inconnu {spx['type']}")

# special waves (EX-416): monsters that exist, events that exist, every campaign map with a pool
sw = load("special_waves.json")
for ev, e in sw["events"].items():
    for mid in e.get("monsters", []):
        if mid not in mons["monsters"]:
            errors.append(f"vague spéciale {ev}: monstre inconnu {mid}")
for mid, evs in sw.get("maps", {}).items():
    for ev in evs:
        if ev not in sw["events"]:
            errors.append(f"vague spéciale: la carte {mid} cite un événement inconnu {ev}")
for entry in campaign["maps"]:
    if not sw.get("maps", {}).get(entry["id"]):
        warnings.append(f"vague spéciale: la carte {entry['id']} n'a aucun événement")

# music files
for ctx, v in music["contexts"].items():
    if not (GEN / "audio" / "music_client" / f"{v['client']}.mp3").exists():
        errors.append(f"musique {ctx}: piste client manquante {v['client']}")
    if not (GEN / "audio" / "music_hd" / f"{v['hd']}.ogg").exists():
        warnings.append(f"musique {ctx}: piste HD manquante {v['hd']} (collection M: absente ?)")

for w in warnings:
    print("ATTENTION", w)
for e in errors:
    print("ERREUR", e)
print(f"{len(errors)} erreur(s), {len(warnings)} avertissement(s)")
sys.exit(1 if errors else 0)
