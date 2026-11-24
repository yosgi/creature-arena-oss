# 招式图鉴录制

在 Godot 项目根目录录制并编码冒险模式最终形态的大招。录制需要图形窗口。编码需要 Python 3 和支持 WebP 的 Pillow。

```sh
capture_dir="$(mktemp -d)"
godot --path . --rendering-method gl_compatibility --disable-vsync --resolution 440x530 --script tools/move_gallery/capture.gd -- "$capture_dir"
python3 tools/move_gallery/encode.py "$capture_dir"
```

在录制命令的输出目录参数后加形态 ID，例如 `venusaur`，即可只重录对应的大招。
网页从 `tools/cloudflare/move-gallery/moves.json` 读取每个形态的 `moves`。添加其他招式时，照同样的格式写入 `skill` 或 `basic` 记录和素材。重录大招保留已经添加的技能与普攻。标准 Web 构建会把图鉴发布在 `/move-gallery/`。
