#!/usr/bin/env python3
# Builds assets/effects/layered/status_atlas.png from the status animations of the Cooked FX Pixel
# pack:
#   python3 -I tools/vfx/build_status_atlas.py <Cooked_FX_FREE/Pixel dir> [--catalog assets/effects/layered/catalog.json]
# One animation per row, scaled from 128 to 64 pixels per cell. Frames, fps and loop come from the
# pack's anims.json; --catalog writes the status_* rows back. The licence covers only the combined
# atlas, so the pack itself must not be committed.
import argparse
import json
import os
import sys

from PIL import Image

# Row order equals row in the catalogue; after changing it, run again with --catalog
ROWS = ["buff", "burn", "debuff", "poison", "sleep", "stun"]
SRC_CELL = 128
CELL = 64
OUT = "assets/effects/layered/status_atlas.png"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("pack", help="unpacked Cooked_FX_FREE/Pixel folder with anims.json and PNG_1x/status")
    ap.add_argument("--out", default=OUT)
    ap.add_argument("--catalog", default="")
    args = ap.parse_args()
    with open(os.path.join(args.pack, "anims.json"), encoding="utf-8") as f:
        anims = json.load(f)
    metas = []
    for name in ROWS:
        meta = anims["status/" + name]
        if int(meta.get("cell", SRC_CELL)) != SRC_CELL:
            sys.exit(f"status/{name}: expected cells of {SRC_CELL}, found {meta.get('cell')}")
        metas.append(meta)
    cols = max(int(m["frames"]) for m in metas)
    atlas = Image.new("RGBA", (cols * CELL, len(ROWS) * CELL), (0, 0, 0, 0))
    rows = {}
    for r, (name, meta) in enumerate(zip(ROWS, metas)):
        strip = Image.open(os.path.join(args.pack, "PNG_1x", "status", name + ".png")).convert("RGBA")
        n = int(meta["frames"])
        if strip.width < n * SRC_CELL or strip.height < SRC_CELL:
            sys.exit(f"status/{name}: image {strip.size} has fewer than {n} frames")
        strip = strip.crop((0, 0, n * SRC_CELL, SRC_CELL))
        # The art uses 4-pixel blocks, so halving it by nearest neighbour adds no colours
        small = strip.resize((n * CELL, CELL), Image.NEAREST)
        atlas.paste(small, (0, r * CELL))
        rows["status_" + name] = {"sheet": "status", "cell": CELL, "row": r, "frames": n,
                                  "fps": int(meta.get("fps", 12)), "loop": bool(meta.get("loop", True))}
    # No timestamp or text chunk: equal input gives equal bytes
    atlas.save(args.out, optimize=True)
    print(f"{args.out}: {atlas.width}x{atlas.height}, {len(ROWS)} rows")
    if args.catalog:
        with open(args.catalog, encoding="utf-8") as f:
            catalog = json.load(f)
        effects = catalog.setdefault("effects", {})
        for key in [k for k in effects if k.startswith("status_")]:
            del effects[key]
        effects.update(rows)
        with open(args.catalog, "w", encoding="utf-8") as f:
            json.dump(catalog, f, indent=2, ensure_ascii=False)
            f.write("\n")
        print(f"{args.catalog}: {len(rows)} status rows")
    else:
        print(json.dumps(rows, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
