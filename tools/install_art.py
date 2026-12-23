#!/usr/bin/env python3
"""Install the optional creature sprites into assets/pokemon.

Usage:
  python3 tools/install_art.py /path/to/creature-arena-assets
  python3 tools/install_art.py https://example.com/OWNER/creature-arena-assets.git

The art repository has no public address yet; the URL above is a placeholder.
Only the Python standard library is needed, plus git when a URL is given.
"""
import argparse
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT / "assets" / "pokemon"
LICENSE = "SPRITECOLLAB_LICENSE.md"
SPECIES = re.compile(r"[a-z0-9][a-z0-9_-]*")
FILES = re.compile(r"[A-Za-z0-9]+-(Anim|Offsets|Shadow)\.png|AnimData\.xml|credits\.txt")
URL = re.compile(r"(https|ssh|file)://\S+|git@[^\s:]+:\S+")


def is_original(folder):
    """Original creatures are tracked in this repository and must not be replaced."""
    credits = folder / "credits.txt"
    return credits.is_file() and "adventure/tools/art_gen/" in credits.read_text(encoding="utf-8")


def install(source, target=TARGET):
    species_root = source / "pokemon"
    if not species_root.is_dir() or not (source / LICENSE).is_file():
        raise SystemExit(f"Not an art package (need pokemon/ and {LICENSE}): {source}")
    folders = sorted(p for p in species_root.iterdir() if p.is_dir() and not p.is_symlink())
    # Check everything before writing anything.
    for folder in folders:
        if not SPECIES.fullmatch(folder.name):
            raise SystemExit(f"Unexpected directory name: {folder.name!r}")
        for name in ("credits.txt", "AnimData.xml"):
            if not (folder / name).is_file():
                raise SystemExit(f"{folder.name} has no {name}")
        if is_original(target / folder.name):
            raise SystemExit(f"{folder.name} is an original creature of this repository; refusing to replace it")
    copied = 0
    for folder in folders:
        out = target / folder.name
        out.mkdir(parents=True, exist_ok=True)
        for path in sorted(folder.iterdir()):
            if path.is_file() and not path.is_symlink() and FILES.fullmatch(path.name):
                shutil.copyfile(path, out / path.name)
                copied += 1
    shutil.copyfile(source / LICENSE, target / LICENSE)
    print(f"Installed {len(folders)} species ({copied} files) into {target}")
    print("Next: godot --headless --path . --import")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("source", help="local directory or git repository URL of the art package")
    source = parser.parse_args().source
    if not URL.fullmatch(source):
        install(Path(source).expanduser().resolve())
        return
    with tempfile.TemporaryDirectory() as tmp:
        checkout = Path(tmp) / "art"
        result = subprocess.run(["git", "clone", "--quiet", "--depth", "1", "--", source, str(checkout)])
        if result.returncode:
            sys.exit("Could not clone the art repository")
        install(checkout)


if __name__ == "__main__":
    main()
