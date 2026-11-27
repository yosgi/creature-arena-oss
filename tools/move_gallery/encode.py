#!/usr/bin/env python3
"""Encode the captured frames as individually loaded animations for the move gallery."""

import argparse
import hashlib
import json
from concurrent.futures import ProcessPoolExecutor
from functools import partial
from io import BytesIO
from pathlib import Path

from PIL import Image


def encode_clip(capture, clips, row):
    form = row["id"]
    move_id = row["move_id"]
    clip_id = row.get("case_id", move_id)
    frames = []
    for index in range(row["frames"]):
        with Image.open(capture / form / clip_id / f"{index:03d}.png") as frame:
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
    stem = f"{row['dex']:03d}-{form}-{clip_id.replace('@', '-')}-{version}"
    (clips / f"{stem}.webp").write_bytes(animation)
    (clips / f"{stem}-still.webp").write_bytes(cover)
    result = {
        "id": clip_id, "name": row["move"], "english": row["move_en"], "kind": row["kind"], "slot": row["slot"],
        "animation": f"clips/{stem}.webp", "still": f"clips/{stem}-still.webp",
    }
    if "example" in row:
        result.update(effect_id=move_id, scenario=row["scenario"], example=row["example"])
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("capture", type=Path)
    parser.add_argument("--jobs", type=int, default=1, help="number of parallel encoders")
    default_gallery = Path(__file__).resolve().parents[1] / "cloudflare" / "move-gallery"
    parser.add_argument("--gallery", type=Path, default=default_gallery, help="directory to receive the gallery manifest and clips")
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    gallery = args.gallery
    clips = gallery / "clips"
    clips.mkdir(parents=True, exist_ok=True)
    manifest = gallery / "moves.json"
    captured = json.loads((args.capture / "render-manifest.json").read_text())
    if captured["failed"] or not captured["rows"]:
        raise SystemExit(f"Capture incomplete: {captured['failed']}")
    forms = {form["id"]: form for form in json.loads(manifest.read_text())} if manifest.exists() else {}
    old_assets = {clip[key] for form in forms.values() for clip in form["moves"] for key in ("animation", "still")}
    rows = captured["rows"]
    encode = partial(encode_clip, args.capture, clips)
    with ProcessPoolExecutor(max_workers=args.jobs) as pool:
        encoded = list(pool.map(encode, rows))
    for row, move in zip(rows, encoded, strict=True):
        form = forms.setdefault(row["id"], {"moves": []})
        form.update({key: row[key] for key in ("id", "dex", "name", "english")})
        slot = move["slot"], move.get("scenario", "")
        other_slots = [clip for clip in form["moves"]
                       if (clip.get("slot", -1), clip.get("scenario", "")) != slot and clip["id"] != move["id"]]
        form["moves"] = sorted([move, *other_slots], key=lambda clip: (clip.get("slot", -1), clip.get("scenario", "")))
        print(f"Encoded {row['dex']:03d} {row['name']} · {row['move']}", flush=True)
    updated = manifest.with_suffix(".tmp")
    updated.write_text(json.dumps(sorted(forms.values(), key=lambda form: form["dex"]), ensure_ascii=False, indent=2) + "\n")
    updated.replace(manifest)
    assets = {clip[key] for form in forms.values() for clip in form["moves"] for key in ("animation", "still")}
    for obsolete in old_assets - assets:
        (clips / Path(obsolete).name).unlink(missing_ok=True)


if __name__ == "__main__":
    main()
