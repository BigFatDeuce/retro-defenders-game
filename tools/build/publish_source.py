"""Public source code (EX-429, D145): the game's code, GPL-3.0-or-later, in the public repository.

    tools/.venv/Scripts/python tools/build/publish_source.py                 copies and checks, commits nothing
    tools/.venv/Scripts/python tools/build/publish_source.py --commit "msg"  + one commit in the public repository
    tools/.venv/Scripts/python tools/build/publish_source.py --commit "msg" --push   + push

The public repository (BigFatDeuce/retro-defenders-game, cloned next to this one, or RD_PUBLIC_REPO) keeps its own
history, README.md, LICENSE (GPL-3.0 text) and media/: this script only manages game/, tools/ and .gitignore there.
What it copies is the last commit of this repository (git archive HEAD), never the working tree, minus:
  - every file of the Dofus Retro client or the music collection: they are never tracked here (game/assets/gen,
    extract/ are rebuilt from the player's own install by tools/build); images are only allowed in game/assets/brand;
  - publishing tools that name private machines (EXCLUDE).
Then every published file, name and content, is checked: generic patterns (user folders, private addresses, keys,
keys) plus the private words of tools/publish_denylist.txt (git-ignored, one regex per line: the owner's
names, e-mail, machine names, working folders, words that would show how the work was done). Any hit, a missing denylist or an image outside the brand folder: nothing is written.
The commit is authored by BigFatDeuce (GitHub no-reply address), dated in UTC, with "[skip ci]".
"""
import argparse
import io
import os
import re
import shutil
import subprocess
import sys
import tarfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PUBLIC = Path(os.environ.get("RD_PUBLIC_REPO", ROOT.parent / "retro-defenders-game"))
DENYLIST = ROOT / "tools" / "publish_denylist.txt"
AUTHOR = ("BigFatDeuce", "67258247+BigFatDeuce@users.noreply.github.com")
MANAGED = ("game/", "tools/")  # the public repository's folders this script owns (README, LICENSE, media: by hand)
BY_HAND = ("README.md", "LICENSE", "media/")  # edited by hand there; staged changes go into the same commit
EXCLUDE = {"tools/build/publish_nas.py"}
IMAGE_EXT = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp", ".ico", ".svg", ".tga", ".dds", ".ktx"}
MEDIA_EXT = {".ogg", ".mp3", ".wav", ".flac", ".opus", ".m4a", ".swf", ".mp4", ".webm", ".efk", ".efkefc"}
IMAGES_OK = ("game/assets/brand/",)
SECRET_EXT = {".jks", ".keystore", ".p12", ".pfx", ".pem", ".key", ".env"}
GENERIC = [
    r"[A-Za-z]:[\\/]+Users[\\/]",                       # a Windows user folder
    r"/home/[a-z_][a-z0-9_-]*/",                         # a Linux user folder
    r"\b192\.168\.\d{1,3}\.\d{1,3}\b", r"\b10\.\d{1,3}\.\d{1,3}\.\d{1,3}\b",
    r"@gmail\.|@outlook\.|@hotmail\.|@yahoo\.",
    r"BEGIN [A-Z ]*PRIVATE KEY", r"storepass|keypass", r"ghp_[A-Za-z0-9]{20,}", r"github_pat_",
]
PUBLIC_GITIGNORE = """# Rebuilt from your own Dofus Retro install by tools/build, or specific to a machine
game/.godot/
game/assets/gen/
/extract/
/audit/
tools/bin/
tools/.venv/
tools/publish_denylist.txt
/build/
/.wrangler/
__pycache__/
*.pyc
*.tmp
"""


def git(*args, cwd=ROOT, env=None) -> str:
    return subprocess.run(["git", *args], cwd=cwd, env=env, check=True, capture_output=True).stdout.decode("utf-8")


def head_files() -> dict:
    """{path: bytes} of the last commit, folders game/ and tools/ only."""
    data = subprocess.run(["git", "archive", "--format=tar", "HEAD", "game", "tools"], cwd=ROOT, check=True,
                          capture_output=True).stdout
    out = {}
    with tarfile.open(fileobj=io.BytesIO(data)) as tar:
        for m in tar.getmembers():
            if m.isfile():
                out[m.name] = tar.extractfile(m).read()
    return out


def selected(files: dict) -> tuple[dict, list]:
    keep, refused = {}, []
    for path, blob in sorted(files.items()):
        ext = Path(path).suffix.lower()
        if path in EXCLUDE or path.startswith("game/assets/gen/"):
            continue
        if ext in SECRET_EXT:
            refused.append(f"{path}: secret file type")
        elif ext in MEDIA_EXT:
            refused.append(f"{path}: media file (sounds, music, animations stay out)")
        elif ext in IMAGE_EXT and not path.startswith(IMAGES_OK):
            refused.append(f"{path}: image outside {IMAGES_OK}")
        else:
            keep[path] = blob
    return keep, refused


def patterns() -> list:
    if not DENYLIST.exists():
        sys.exit(f"{DENYLIST.relative_to(ROOT)} is missing (private words, one regex per line): nothing published")
    own = [ln.strip() for ln in DENYLIST.read_text(encoding="utf-8").splitlines() if ln.strip() and not ln.startswith("#")]
    if not own:
        sys.exit(f"{DENYLIST.relative_to(ROOT)} is empty: nothing published")
    return [re.compile(p, re.I) for p in GENERIC], [re.compile(p, re.I) for p in own]


def scan(name: str, blob: bytes, pats: list) -> list:
    hits = []
    texts = [name, blob.decode("utf-8", "ignore"), blob.decode("utf-16-le", "ignore") if b"\x00" in blob else ""]
    for p in pats:
        for t in texts:
            m = p.search(t)
            if m:
                line = t.count("\n", 0, m.start()) + 1
                hits.append(f"{name}:{line}: /{p.pattern}/")
                break
    return hits


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--commit", metavar="MESSAGE")
    ap.add_argument("--push", action="store_true")
    a = ap.parse_args()
    if not (PUBLIC / ".git").exists():
        sys.exit(f"public repository not found: {PUBLIC} (git clone https://github.com/BigFatDeuce/retro-defenders-game)")
    dirty = [ln[3:] for ln in git("status", "--porcelain", cwd=PUBLIC).splitlines() if not ln[3:].startswith(BY_HAND)]
    if dirty:
        sys.exit(f"{PUBLIC} has uncommitted changes outside {BY_HAND}: {dirty[:5]}")
    if git("status", "--porcelain", "--untracked-files=no").strip():
        print("note: uncommitted changes here are not published (HEAD is)")
    files, refused = selected(head_files())
    files[".gitignore"] = PUBLIC_GITIGNORE.encode("utf-8")
    generic, own = patterns()
    me = Path(__file__).resolve().relative_to(ROOT).as_posix()  # this file names the generic patterns themselves
    hits = [h for path, blob in files.items() for h in scan(path, blob, own if path == me else generic + own)]
    if a.commit:
        hits += scan("commit message", a.commit.encode("utf-8"), generic + own)
    if refused or hits:
        print("\n".join(refused + hits))
        sys.exit(f"{len(refused)} file(s) refused, {len(hits)} hit(s): nothing published")

    # sync: the managed folders become exactly the selected files
    for d in MANAGED:
        p = PUBLIC / d
        if p.exists():
            shutil.rmtree(p)
    for path, blob in files.items():
        dst = PUBLIC / path
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_bytes(blob)
    git("add", "-A", "--", *MANAGED, ".gitignore", *BY_HAND, cwd=PUBLIC)
    staged = git("diff", "--cached", "--name-only", cwd=PUBLIC).splitlines()
    tracked = set(git("ls-files", "--", *MANAGED, ".gitignore", cwd=PUBLIC).splitlines())
    lost = sorted(set(files) - tracked)
    if lost:  # an ignore pattern of the public repository hides them
        print("\n".join(lost[:20]))
        sys.exit(f"{len(lost)} selected file(s) not tracked in the public repository: not committed")
    print(f"{len(files)} files checked, {len(staged)} changed in {PUBLIC}")
    for extra in ("LICENSE", "README.md"):
        if not (PUBLIC / extra).exists():
            sys.exit(f"{extra} missing in the public repository")
    if "GNU GENERAL PUBLIC LICENSE" not in (PUBLIC / "LICENSE").read_text(encoding="utf-8")[:200]:
        sys.exit("the public LICENSE is not the GPL-3.0 text")
    if not a.commit:
        print("staged, not committed (--commit \"message\" to commit)")
        return
    if not staged:
        print("nothing changed: no commit")
    else:
        env = dict(os.environ, TZ="UTC", GIT_AUTHOR_NAME=AUTHOR[0], GIT_AUTHOR_EMAIL=AUTHOR[1],
                   GIT_COMMITTER_NAME=AUTHOR[0], GIT_COMMITTER_EMAIL=AUTHOR[1])
        msg = a.commit if "[skip ci]" in a.commit else a.commit + " [skip ci]"
        git("commit", "-q", "-m", msg, cwd=PUBLIC, env=env)
        print(git("log", "-1", "--format=%h %an <%ae> %ad %s", "--date=iso", cwd=PUBLIC, env=env).strip())
    if a.push:
        subprocess.run(["git", "push", "origin", "HEAD"], cwd=PUBLIC, check=True)


if __name__ == "__main__":
    main()
