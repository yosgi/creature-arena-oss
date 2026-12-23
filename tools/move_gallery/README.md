# 招式图鉴录制

在 Godot 项目根目录录制并编码冒险模式最终形态的招式。录制需要图形窗口。编码需要 Python 3 和支持 WebP 的 Pillow。

```sh
capture_dir="$(mktemp -d)"
godot --path . --rendering-method gl_compatibility --disable-vsync --max-fps 120 --resolution 440x530 --script tools/move_gallery/capture.gd -- "$capture_dir"
python3 tools/move_gallery/encode.py "$capture_dir"
```

输出目录参数后可以加形态 ID，例如 `venusaur`。用 `--regular` 只录普攻和常规槽位，用 `--ultimates` 只录大招。
录制器从训练模式读取冒险招式槽位。反应招式的演示会有来袭弹道，接着播放游戏里的闪避、保护或截弹。编码器按形态和槽位更新 `tools/cloudflare/move-gallery/moves.json` 和动图。
标准 Web 构建会把图鉴发布在 `/move-gallery/`。动图画面含受限的角色图，仓库不收录 `clips/`；需要时在安装美术包后本地录制，未录制时图鉴只显示文字说明。

修改招式效果后可在仓库根目录运行 `godot --headless --path . --script tools/move_gallery/effects.gd`，根据冒险模式的实际招式生成图鉴说明。

丰缘交互预览可在录制命令末尾追加 `--training-preview --hoenn-interactions banette mawile flygon metagross`。用 `encode.py --gallery <预览图鉴目录>` 更新对应的八段演示。
