#!/usr/bin/env python3
"""Encode the captured frames as individually loaded animations for the move gallery."""

import argparse
import hashlib
import json
from io import BytesIO
from pathlib import Path

from PIL import Image


def encode_clip(capture, clips, row):
    form = row["id"]
    move_id = row["move_id"]
    frames = []
    for index in range(row["frames"]):
        with Image.open(capture / form / f"{index:03d}.png") as frame:
            frame = frame.convert("RGB")
            frame.thumbnail((400, 482), Image.Resampling.LANCZOS)
            frames.append(frame)

    frame_ms = row["frame_seconds"] * 1000
    durations = [round((index + 1) * frame_ms) - round(index * frame_ms) for index in range(len(frames))]
    durations[0] += 150
    durations[-1] += 250
    rendered = BytesIO()
    frames[0].save(
        rendered, format="WEBP", save_all=True, append_images=frames[1:], duration=durations,
        loop=0, quality=68, method=4,
    )
    animation = rendered.getvalue()
    still = BytesIO()
    frames[0].save(still, format="WEBP", quality=85)
    cover = still.getvalue()
    version = hashlib.sha256(animation + cover).hexdigest()[:12]
    stem = f"{row['dex']:03d}-{form}-{move_id.replace('@', '-')}-{version}"
    (clips / f"{stem}.webp").write_bytes(animation)
    (clips / f"{stem}-still.webp").write_bytes(cover)
    return {
        "id": move_id, "name": row["move"], "english": row["move_en"], "kind": "ultimate",
        "animation": f"clips/{stem}.webp", "still": f"clips/{stem}-still.webp",
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("capture", type=Path)
    args = parser.parse_args()
    gallery = Path(__file__).resolve().parents[1] / "cloudflare" / "move-gallery"
    clips = gallery / "clips"
    clips.mkdir(exist_ok=True)
    manifest = gallery / "moves.json"
    captured = json.loads((args.capture / "render-manifest.json").read_text())
    if captured["failed"] or not captured["rows"]:
        raise SystemExit(f"Capture incomplete: {captured['failed']}")
    forms = {form["id"]: form for form in json.loads(manifest.read_text())} if manifest.exists() else {}
    for row in captured["rows"]:
        form = forms.setdefault(row["id"], {"moves": []})
        move = encode_clip(args.capture, clips, row)
        obsolete = [clip for clip in form["moves"] if clip["kind"] == "ultimate"]
        form.update({key: row[key] for key in ("id", "dex", "name", "english")})
        form["moves"] = [move, *(clip for clip in form["moves"] if clip["kind"] != "ultimate")]
        for clip in obsolete:
            for key in ("animation", "still"):
                if clip[key] != move[key]:
                    (clips / Path(clip[key]).name).unlink(missing_ok=True)
        print(f"Encoded {row['dex']:03d} {row['name']} · {row['move']}", flush=True)
    manifest.write_text(json.dumps(sorted(forms.values(), key=lambda form: form["dex"]), ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    main()
