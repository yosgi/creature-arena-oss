#!/usr/bin/env python3
# 用法：python3 -I tools/vfx/build_status_atlas.py <Cooked_FX_FREE/Pixel 解压目录> [--catalog assets/effects/layered/catalog.json]
# 从 Cooked FX Pixel 的 status 动画合成状态图集 assets/effects/layered/status_atlas.png：
# 每个动画一行，128 格最近邻缩到 64 格（像素块对齐，颜色不变）。帧数 / fps / loop 读包内 anims.json。
# 授权只允许随游戏发布合成后的图集；原始 PNG / ZIP 不进仓库，所以本脚本不内嵌任何素材，只读传入的解压目录。
# 加 --catalog 时把 status_* 行写回 catalog.json（sheet "status"），其余行原样保留。
import argparse
import json
import os
import sys

from PIL import Image

# 图集行顺序 = catalog 的 row；改顺序要同时重跑本脚本写回 catalog
ROWS = ["buff", "burn", "debuff", "poison", "sleep", "stun"]
SRC_CELL = 128
CELL = 64
OUT = "assets/effects/layered/status_atlas.png"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("pack", help="解压后的 Cooked_FX_FREE/Pixel 目录（含 anims.json 与 PNG_1x/status）")
    ap.add_argument("--out", default=OUT)
    ap.add_argument("--catalog", default="")
    args = ap.parse_args()
    with open(os.path.join(args.pack, "anims.json"), encoding="utf-8") as f:
        anims = json.load(f)
    metas = []
    for name in ROWS:
        meta = anims["status/" + name]
        if int(meta.get("cell", SRC_CELL)) != SRC_CELL:
            sys.exit(f"status/{name}: 期望 {SRC_CELL} 格，实际 {meta.get('cell')}")
        metas.append(meta)
    cols = max(int(m["frames"]) for m in metas)
    atlas = Image.new("RGBA", (cols * CELL, len(ROWS) * CELL), (0, 0, 0, 0))
    rows = {}
    for r, (name, meta) in enumerate(zip(ROWS, metas)):
        strip = Image.open(os.path.join(args.pack, "PNG_1x", "status", name + ".png")).convert("RGBA")
        n = int(meta["frames"])
        if strip.width < n * SRC_CELL or strip.height < SRC_CELL:
            sys.exit(f"status/{name}: 图片 {strip.size} 少于 {n} 帧")
        strip = strip.crop((0, 0, n * SRC_CELL, SRC_CELL))
        # 源图是 4 像素一块的像素画，最近邻对半缩小后仍是整块，不产生新颜色
        small = strip.resize((n * CELL, CELL), Image.NEAREST)
        atlas.paste(small, (0, r * CELL))
        rows["status_" + name] = {"sheet": "status", "cell": CELL, "row": r, "frames": n,
                                  "fps": int(meta.get("fps", 12)), "loop": bool(meta.get("loop", True))}
    # 不写时间戳 / 文本块，同样输入得到同样字节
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
