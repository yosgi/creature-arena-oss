#!/usr/bin/env python3
"""Index local SpriteCollab snapshot without extracting its many image files."""

import argparse
import csv
import json
import re
import zipfile
from collections import defaultdict
from pathlib import Path


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()

    with zipfile.ZipFile(args.archive) as archive:
        names = archive.namelist()
        tracker_name = next(n for n in names if n.endswith("/tracker.json"))
        tracker = json.loads(archive.read(tracker_name))
        root = tracker_name[: -len("tracker.json")]
        records = defaultdict(lambda: {"actions": set(), "files": 0, "portraits": 0})
        sprite_pattern = re.compile(rf"^{re.escape(root)}sprite/(.+)/([^/]+)$")
        portrait_pattern = re.compile(rf"^{re.escape(root)}portrait/(.+)/([^/]+)$")
        for name in names:
            match = sprite_pattern.match(name)
            if match:
                path, filename = match.groups()
                records[path]["files"] += 1
                if filename.endswith("-Anim.png"):
                    records[path]["actions"].add(filename[:-9])
                continue
            match = portrait_pattern.match(name)
            if match and match.group(2).lower().endswith(".png"):
                records[match.group(1)]["portraits"] += 1

        def display_name(path: str) -> str:
            node = tracker
            labels = []
            for part in path.split("/"):
                if part not in node:
                    break
                item = node[part]
                label = item.get("name", "")
                if label:
                    labels.append(label)
                node = item.get("subgroups", {})
            return " / ".join(labels)

        args.output.parent.mkdir(parents=True, exist_ok=True)
        with args.output.open("w", encoding="utf-8", newline="") as file:
            writer = csv.writer(file)
            writer.writerow(["path", "name", "animation_count", "has_walk", "has_idle", "has_attack", "has_pain", "has_hitground", "portrait_png_count", "sprite_file_count", "actions"])
            for path, item in sorted(records.items()):
                actions = item["actions"]
                writer.writerow([path, display_name(path), len(actions), int("Walk" in actions), int("Idle" in actions), int("Attack" in actions), int("Pain" in actions), int("HitGround" in actions), item["portraits"], item["files"], ";".join(sorted(actions))])
        print(f"Indexed {len(records)} sprite/portrait paths to {args.output}")


if __name__ == "__main__":
    main()
