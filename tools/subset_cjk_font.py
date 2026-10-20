#!/usr/bin/env python3
"""把 Noto Sans SC 裁成网页包用的子集字体。

字符集 = ASCII + 常用中英文标点 + GB2312 一级汉字（3755 字）+ data/i18n/*.json 中出现的全部字符。
翻译表新增文字后重新运行即可。原始字体放在被忽略的 .asset-cache/fonts/（见 assets/fonts/README.md）。
用法：python3 tools/subset_cjk_font.py [源字体路径]
"""
import json
import sys
from pathlib import Path

from fontTools import subset

ROOT = Path(__file__).resolve().parent.parent
SRC = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / ".asset-cache/fonts/NotoSansSC-Regular.otf"
OUT = ROOT / "assets/fonts/NotoSansSC-Subset.otf"


def gb2312_level1() -> str:
    chars = []
    for hi in range(0xB0, 0xD8):
        for lo in range(0xA1, 0xFF):
            try:
                chars.append(bytes([hi, lo]).decode("gb2312"))
            except UnicodeDecodeError:
                pass
    return "".join(chars)


def i18n_text() -> str:
    out = []
    for path in sorted((ROOT / "data/i18n").glob("*.json")):
        def walk(v):
            if isinstance(v, dict):
                for x in v.values():
                    walk(x)
            elif isinstance(v, list):
                for x in v:
                    walk(x)
            elif isinstance(v, str):
                out.append(v)
        walk(json.loads(path.read_text(encoding="utf-8")))
    return "".join(out)


def main() -> None:
    if not SRC.is_file():
        raise SystemExit(f"source font not found: {SRC}")
    text = "".join(chr(c) for c in range(0x20, 0x7F))
    text += "，。、；：？！“”‘’（）《》【】—…·～￥％＋－×÷／　「」『』→←↑↓★☆●○▲▼✓✕"
    text += gb2312_level1() + i18n_text()
    opts = subset.Options()
    opts.layout_features = ["*"]
    opts.name_IDs = ["*"]
    opts.name_languages = ["*"]
    opts.notdef_outline = True
    font = subset.load_font(str(SRC), opts)
    sub = subset.Subsetter(opts)
    sub.populate(text=text)
    sub.subset(font)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    subset.save_font(font, str(OUT), opts)
    print(f"{OUT.relative_to(ROOT)}: {OUT.stat().st_size // 1024} KiB, {len(set(text))} chars")


if __name__ == "__main__":
    main()
