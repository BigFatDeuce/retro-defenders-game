"""Godot import settings of the generated textures, by asset type (run after build_assets / compose_map).

Default DXT5 VRAM compression (compress/high_quality=false) breaks the smooth vector shading of the
client's art into 4x4 blocks and colour bands. Per type:
  characters, monsters, fx, decor : VRAM compressed, high quality (BC7 on desktop, ASTC on mobile), mipmaps
                                    (the 2560x1440 layout is drawn at 0.75 on 1080p, 0.5 on 720p)
  maps (one big background), icons: lossless, mipmaps

A changed .import is reimported by Godot (--import); outputs of changed files are removed to force it.

Usage: python tools/build/import_settings.py [--dry]
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GAME = ROOT / "game"
GEN = GAME / "assets" / "gen"
BRAND = GAME / "assets" / "brand"

PROFILES = {
    "vram_hq": {"compress/mode": "2", "compress/high_quality": "true", "mipmaps/generate": "true"},
    "lossless": {"compress/mode": "0", "compress/high_quality": "false", "mipmaps/generate": "true"},
}
BY_DIR = {"characters": "vram_hq", "characters_1x": "vram_hq", "monsters": "vram_hq", "monsters_1x": "vram_hq", "fx": "vram_hq", "vfx": "vram_hq", "decor": "vram_hq", "ultimate": "vram_hq", "loading": "vram_hq", "emotes": "vram_hq",
          "maps": "lossless", "map_thumbs": "lossless", "icons": "lossless", "brand": "lossless"}


def apply(path: Path, profile: dict) -> bool:
    text = path.read_text(encoding="utf-8")
    new = text
    for k, v in profile.items():
        new, n = re.subn(rf"^{re.escape(k)}=.*$", f"{k}={v}", new, flags=re.M)
        if n == 0:
            new = new.replace("[params]\n", f"[params]\n\n{k}={v}\n", 1)
    if new == text:
        return False
    if "--dry" not in sys.argv:
        path.write_text(new, encoding="utf-8")
        # drop the previous import outputs so Godot rebuilds them with the new settings
        for dest in re.findall(r'"(res://\.godot/imported/[^"]+)"', text):
            p = GAME / dest.replace("res://", "")
            for f in (p, p.with_suffix(".md5")):
                if f.exists():
                    f.unlink()
        md5 = GAME / ".godot" / "imported" / (path.name.replace(".import", "") + "-" + "*.md5")
        for f in md5.parent.glob(md5.name):
            f.unlink()
    return True


def main():
    changed = {}
    for d, prof in BY_DIR.items():
        for imp in ((BRAND if d == "brand" else GEN / d)).rglob("*.png.import"):
            if apply(imp, PROFILES[prof]):
                changed[d] = changed.get(d, 0) + 1
    print("réglages d'import modifiés :", changed or "aucun")


if __name__ == "__main__":
    main()
