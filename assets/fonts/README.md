# 字体

| 文件 | 内容 | 来源 | 许可 |
| --- | --- | --- | --- |
| `NotoSansSC-Subset.otf` | Noto Sans SC Regular 子集：ASCII、常用标点、GB2312 一级汉字及 `data/i18n/*.json` 中出现的全部字符 | [notofonts/noto-cjk](https://github.com/notofonts/noto-cjk) `Sans/SubsetOTF/SC/NotoSansSC-Regular.otf`（2026-10-19 下载，SHA-256 `faa6c9df…d5ea9`） | SIL Open Font License 1.1，见 `OFL.txt` |

翻译表增加新汉字后，把原始字体放到 `.asset-cache/fonts/NotoSansSC-Regular.otf`（已忽略，不提交）并运行 `python3 tools/subset_cjk_font.py` 重新生成子集。
