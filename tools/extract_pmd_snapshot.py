#!/usr/bin/env python3
"""Extract one Pokémon or form from the local, ignored PMD reference archive."""

import argparse
import zipfile
from pathlib import Path


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("path", help="Catalog path such as 0025 or 0025/0000/0002")
    parser.add_argument("destination", type=Path, help="Local directory under assets/pokemon")
    args = parser.parse_args()
    path = args.path.strip("/")
    if not path or any(part in (".", "..") for part in path.split("/")):
        parser.error("invalid catalog path")

    with zipfile.ZipFile(args.archive) as archive:
        tracker = next(n for n in archive.namelist() if n.endswith("/tracker.json"))
        prefix = tracker[: -len("tracker.json")] + "sprite/" + path + "/"
        members = [n for n in archive.namelist() if n.startswith(prefix) and not n.endswith("/") and "/" not in n[len(prefix) :]]
        if not members:
            parser.error(f"no files found for {path}")
        args.destination.mkdir(parents=True, exist_ok=True)
        for member in members:
            (args.destination / member[len(prefix) :]).write_bytes(archive.read(member))
    print(f"Extracted {len(members)} files from {path} to {args.destination}")


if __name__ == "__main__":
    main()
