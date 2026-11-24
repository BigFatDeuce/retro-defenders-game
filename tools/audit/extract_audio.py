"""Extract the client's music and sound effects (MP3 inside DefineSound tags).

Writes raw MP3 copies to <out>/client_raw/{musics,effects}/ named by export name,
then audio_index.json mapping lang audio ids (AUM / AUE) to files.
Usage: python extract_audio.py <retroclient dir> <lang json dir> <out dir>
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "swf"))
import swf as S  # noqa: E402


def dump(swf_path: Path, out: Path):
    s = S.SWF(swf_path)
    out.mkdir(parents=True, exist_ok=True)
    names = {cid: n for n, cid in s.exports.items()}
    res = []
    for cid, c in s.characters.items():
        if not isinstance(c, S.Sound):
            continue
        name = names.get(cid, f"sound_{cid}")
        if c.fmt != 2:  # only MP3 expected in Dofus audio libraries
            res.append({"name": name, "error": f"format {c.fmt}"})
            continue
        data = c.data[2:]  # MP3SOUNDDATA starts with SeekSamples (SI16)
        fn = name if name.lower().endswith(".mp3") else name + ".mp3"
        (out / fn).write_bytes(data)
        res.append({"name": name, "file": fn, "rate": c.rate, "stereo": c.stereo,
                    "samples": c.samples, "seconds": round(c.samples / c.rate, 2)})
    return res


def main():
    client, lang, out = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    music = dump(client / "audio/musics.swf", out / "client_raw/musics")
    fx = dump(client / "audio/effects.swf", out / "client_raw/effects")
    audio = json.loads((lang / "audio.json").read_text(encoding="utf-8"))
    idx = {
        "musics": music,
        "effects_count": len(fx),
        "effects": fx,
        "lang_music_ids": {i: m["f"] for i, m in enumerate(audio.get("AUM", [])) if m},
        "lang_music_categories": audio.get("AUMC", {}),
        "lang_effect_ids": {i: m["f"] for i, m in enumerate(audio.get("AUE", [])) if m},
        "lang_effect_categories": audio.get("AUEC", {}),
        "lang_ambiances": audio.get("AUA", []),
        "lang_ambiance_categories": audio.get("AUAC", {}),
    }
    (out / "audio_index.json").write_text(json.dumps(idx, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"musics: {len(music)}  effects: {len(fx)}  total music min: {sum(m.get('seconds', 0) for m in music) / 60:.1f}")


if __name__ == "__main__":
    main()
