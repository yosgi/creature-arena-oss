#!/usr/bin/env python3
"""Import only the selected line's runtime sprites from an existing snapshot.

No battle design is generated here. Preserve AnimData and attribution verbatim;
resolve CopyOf for the same action fallbacks used by SpriteLibrary.
"""
import argparse
import zipfile
from pathlib import Path
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]


def import_line(archive, entries):
    with zipfile.ZipFile(archive) as z:
        names = set(z.namelist())
        for dex, slug in entries:
            prefix = f"SpriteCollab-master/sprite/{dex:04}/"
            raw = z.read(prefix + "AnimData.xml")
            actions = {a.findtext("Name"): a.findtext("CopyOf") or a.findtext("Name")
                       for a in ET.fromstring(raw).findall(".//Anim")}
            selected = {"AnimData.xml", "credits.txt"}
            for options in [("Idle", "Walk"), ("Walk",), ("Attack",),
                            ("Pain", "Hurt", "Cringe", "Idle"),
                            ("HitGround", "Faint", "Sleep", "Idle"), ("Shoot", "Attack")]:
                for action in options:
                    if action not in actions:
                        continue
                    visited = set()
                    while actions.get(action, action) != action:
                        if action in visited:
                            raise ValueError(f"{slug}: cyclic animation alias")
                        visited.add(action)
                        action = actions[action]
                    filename = action + "-Anim.png"
                    if prefix + filename in names:
                        selected.add(filename)
                        break
                else:
                    raise ValueError(f"{slug}: no animation for {options}")
            target = ROOT / "assets/pokemon" / slug
            target.mkdir(parents=True, exist_ok=True)
            for filename in sorted(selected):
                (target / filename).write_bytes(z.read(prefix + filename))
            print(f"{dex:03} {slug}: {', '.join(sorted(selected))}")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("archive", type=Path)
    p.add_argument("entries", nargs="+", help="dex:slug, e.g. 155:cyndaquil")
    args = p.parse_args()
    entries = []
    for value in args.entries:
        dex, slug = value.split(":", 1)
        if not 152 <= int(dex) <= 251 or not slug.replace("-", "").isalnum():
            p.error(f"invalid Johto entry: {value}")
        entries.append((int(dex), slug))
    import_line(args.archive, entries)
