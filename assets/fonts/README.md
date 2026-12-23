# Fonts

<!-- not in the repository: Sans/SubsetOTF/SC/NotoSansSC-Regular.otf -->

| File | Content | Source | Licence |
| --- | --- | --- | --- |
| `NotoSansSC-Subset.otf` | Subset of Noto Sans SC Regular: ASCII, common punctuation, the most common Chinese characters (GB2312 level 1) and every character used in `data/i18n/*.json` | [notofonts/noto-cjk](https://github.com/notofonts/noto-cjk), `Sans/SubsetOTF/SC/NotoSansSC-Regular.otf`, downloaded 2026-10-19, SHA-256 `faa6c9df…d5ea9` | SIL Open Font License 1.1, see `OFL.txt` |

After adding new Chinese characters to a translation table, put the original font at
`.asset-cache/fonts/NotoSansSC-Regular.otf` (ignored by Git) and run
`python3 tools/subset_cjk_font.py`.
