# Recording the move gallery

Records and encodes the adventure moves of every final form. Run the commands in the project root.
Recording needs a display; encoding needs Python 3 and Pillow with WebP support.

```sh
capture_dir="$(mktemp -d)"
godot --path . --rendering-method gl_compatibility --disable-vsync --max-fps 120 --resolution 440x530 --script tools/move_gallery/capture.gd -- "$capture_dir"
python3 tools/move_gallery/encode.py "$capture_dir"
```

Form ids such as `venusaur` may follow the output folder. `--regular` records only basic attacks and
regular slots, `--ultimates` only signatures.

The recorder reads the adventure slots from training mode. Reaction moves are shown against an
incoming projectile. The encoder updates `tools/cloudflare/move-gallery/moves.json` and the clips by
form and slot.

<!-- not in the repository: clips/ -->

The web build publishes the gallery at `/move-gallery/`. The clips show restricted character art, so
`clips/` is not committed: record it locally after installing the art package. Without clips the
gallery shows only text.

After changing a move, regenerate the descriptions from the real adventure moves:

```sh
godot --headless --path . --script tools/move_gallery/effects.gd
```

For previews of the Hoenn interactions, append
`--training-preview --hoenn-interactions banette mawile flygon metagross` to the recording command,
then update the eight clips with `encode.py --gallery <preview gallery folder>`.
