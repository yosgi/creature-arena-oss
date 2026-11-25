#!/usr/bin/env python3
"""Package a Godot Web export for Cloudflare Pages' per-file size limit."""
import hashlib
import json
import os
import re
import shutil
import sys
from pathlib import Path

tool_dir = Path(__file__).parent
source_commit = os.environ.get("ARENA_SOURCE_COMMIT", "unknown")
release = {"source_commit": source_commit, "notes": {}}
notes_path = tool_dir / "release_notes.json"
if os.environ.get("ARENA_RELEASE_NOTES_COMMIT") == source_commit and notes_path.is_file():
    release["notes"] = json.loads(notes_path.read_text())

source = Path(sys.argv[1]).resolve()
out = Path(sys.argv[2]).resolve()
# The 1080x1920 back buffer adds substantial WebGL render-target pressure on
# iPhone. 900x1600 still provides more than 2 physical pixels per CSS pixel on
# the common 390px-wide portrait viewport while reducing its area by 31%.
canvas_width = 900
canvas_height = 1600
if not (source / "index.html").is_file():
    raise SystemExit(f"No Godot Web export at {source}")
if out == source or source in out.parents:
    raise SystemExit("Output must not be inside the Web export")
if out.exists():
    shutil.rmtree(out)
out.mkdir(parents=True)
manifest = {}
chunk_size = 20 * 1024 * 1024
for path in source.iterdir():
    if not path.is_file():
        continue
    # Even a small game pack or engine binary gets a content-addressed URL.
    if path.suffix not in {".pck", ".wasm"} and path.stat().st_size <= chunk_size:
        shutil.copy2(path, out / path.name)
        continue
    data = path.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    parts = []
    (out / "parts").mkdir(exist_ok=True)
    for index, start in enumerate(range(0, len(data), chunk_size)):
        name = f"parts/{path.name}.{digest[:12]}.{index}"
        (out / name).write_bytes(data[start:start + chunk_size])
        parts.append(name)
    if hashlib.sha256(b"".join((out / name).read_bytes() for name in parts)).hexdigest() != digest:
        raise SystemExit(f"Hash mismatch while splitting {path.name}")
    manifest[path.name] = {"parts": parts, "size": len(data), "type": "application/wasm" if path.suffix == ".wasm" else "application/octet-stream"}

loader = r'''(() => {
  const assets = ASSET_MANIFEST;
  const nativeFetch = window.fetch.bind(window);
  window.fetch = async (input, options) => {
    const url = new URL(input instanceof Request ? input.url : input, document.baseURI);
    const asset = url.origin === location.origin && assets[url.pathname.split('/').pop()];
    const method = options?.method || (input instanceof Request ? input.method : 'GET');
    if (!asset || method !== 'GET') return nativeFetch(input, options);
    const abort = new AbortController();
    const signal = options?.signal || (input instanceof Request ? input.signal : null);
    if (signal?.aborted) abort.abort();
    signal?.addEventListener('abort', () => abort.abort(), { once: true });
    const base = new URL('.', url);
    let partIndex = 0;
    let reader = null;
    const stream = new ReadableStream({
      async pull(controller) {
        try {
          for (;;) {
            if (!reader) {
              if (partIndex >= asset.parts.length) { controller.close(); return; }
              const response = await nativeFetch(new URL(asset.parts[partIndex++], base), { ...options, signal: abort.signal });
              if (!response.ok) throw new Error('Game asset download failed: ' + response.status);
              reader = response.body.getReader();
            }
            const { done, value } = await reader.read();
            if (done) { reader.releaseLock(); reader = null; continue; }
            controller.enqueue(value);
            return;
          }
        } catch (error) { abort.abort(); controller.error(error); }
      },
      cancel() { abort.abort(); if (reader) return reader.cancel(); }
    });
    return new Response(stream, { headers: { 'Content-Type': asset.type, 'Content-Length': String(asset.size) } });
  };
})();
'''.replace("ASSET_MANIFEST", json.dumps(manifest, separators=(",", ":")))
def fingerprint(name, data):
    path = Path(name)
    digest = hashlib.sha256(data).hexdigest()[:16]
    filename = f"{path.stem}.{digest}{path.suffix}"
    (out / filename).write_bytes(data)
    return filename


loader_name = fingerprint("cloudflare-loader.js", loader.encode())
diagnostics = (tool_dir / "browser_diagnostics.js").read_text().replace("ARENA_BUILD_ID", json.dumps(source_commit))
diagnostics_name = fingerprint("browser-diagnostics.js", diagnostics.encode())
updates = (tool_dir / "web_updates.js").read_text().replace("ARENA_RELEASE", json.dumps(release))
updates_name = fingerprint("web-updates.js", updates.encode())
update_styles = fingerprint("web-updates.css", (tool_dir / "web_updates.css").read_bytes())
engine_name = fingerprint("index.js", (source / "index.js").read_bytes())
html = (out / "index.html").read_text()
if "<head>" not in html:
    raise SystemExit("Godot HTML head not found")
canvas_tag = '<canvas id="canvas">'
if canvas_tag not in html:
    raise SystemExit("Godot canvas tag not found")
html = html.replace(canvas_tag, f'<canvas id="canvas" width="{canvas_width}" height="{canvas_height}">', 1)
html, viewport_count = re.subn(r'<meta\s+name=["\']viewport["\'][^>]*>\s*', '', html, flags=re.IGNORECASE)
if viewport_count == 0:
    raise SystemExit("Godot HTML viewport meta not found")
html = html.replace("</head>", '<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no, viewport-fit=cover">\n</head>', 1)
html = html.replace("<head>", '''<head>
<base href="/">
<style>
/* iOS clipboard fallback can focus a temporary field. Keep browser scrolling
   disabled; scrolling inside Godot panels remains available. */
html, body {
  margin: 0 !important;
  width: 100%;
  height: 100%;
  overflow: hidden !important;
  overscroll-behavior: none;
}
/* Render portrait content sharply on high-density phones while keeping the
   WebGL back buffer below the old adaptive desktop allocation. The visual
   viewport excludes mobile browser toolbars; safe-area insets exclude the
   notch and home indicator when viewport-fit=cover is active. */
:root {
  --arena-vw: 100vw;
  --arena-vh: 100vh;
  --arena-vx: 0px;
  --arena-vy: 0px;
}
@supports (height: 100dvh) {
  :root { --arena-vh: 100dvh; }
}
#canvas {
  --arena-safe-width: calc(var(--arena-vw) - env(safe-area-inset-left, 0px) - env(safe-area-inset-right, 0px));
  --arena-safe-height: calc(var(--arena-vh) - env(safe-area-inset-top, 0px) - env(safe-area-inset-bottom, 0px));
  position: absolute !important;
  left: calc(var(--arena-vx) + env(safe-area-inset-left, 0px) + var(--arena-safe-width) / 2) !important;
  top: calc(var(--arena-vy) + env(safe-area-inset-top, 0px) + var(--arena-safe-height) / 2) !important;
  width: min(var(--arena-safe-width), calc(var(--arena-safe-height) * 9 / 16)) !important;
  height: min(var(--arena-safe-height), calc(var(--arena-safe-width) * 16 / 9)) !important;
  transform: translate(-50%, -50%);
}
#status {
  left: var(--arena-vx) !important;
  top: var(--arena-vy) !important;
  width: var(--arena-vw) !important;
  height: var(--arena-vh) !important;
  right: auto !important;
  bottom: auto !important;
}
@media (min-width: 700px) and (min-aspect-ratio: 1/1) {
  body {
    background: radial-gradient(circle at 50% 45%, #25443e 0%, #102225 52%, #071518 100%) !important;
  }
  #canvas {
    border-left: 2px solid #89764b !important;
    border-right: 2px solid #89764b !important;
    box-shadow: 0 0 48px #061013, 0 0 0 1px #0c1b1f !important;
  }
}
</style>''', 1)
viewport_fit = r'''<script>
(() => {
  const viewport = window.visualViewport;
  if (!viewport) return; // 100dvh handles browsers without VisualViewport.
  const root = document.documentElement;
  let pending = false;
  function fit() {
    if (pending) return;
    pending = true;
    requestAnimationFrame(() => {
      pending = false;
      root.style.setProperty('--arena-vw', `${Math.max(1, viewport.width)}px`);
      root.style.setProperty('--arena-vh', `${Math.max(1, viewport.height)}px`);
      root.style.setProperty('--arena-vx', `${viewport.offsetLeft}px`);
      root.style.setProperty('--arena-vy', `${viewport.offsetTop}px`);
    });
  }
  fit();
  viewport.addEventListener('resize', fit, { passive: true });
  viewport.addEventListener('scroll', fit, { passive: true });
  window.addEventListener('resize', fit, { passive: true });
  window.addEventListener('orientationchange', fit, { passive: true });
})();
</script>'''
html = html.replace("</head>", viewport_fit + "\n</head>", 1)
needle = '<script src="index.js"></script>'
if needle not in html:
    raise SystemExit("Godot loader script tag not found")
html = html.replace("</head>", f'<link rel="stylesheet" href="{update_styles}">\n</head>', 1)
scripts = (loader_name, diagnostics_name, updates_name, engine_name)
(out / "index.html").write_text(html.replace(needle, "\n".join(f'<script src="{name}"></script>' for name in scripts)))
(out / "version.json").write_text(json.dumps(release) + "\n")
(out / "_redirects").write_text("/join/* /index.html 200\n")
shutil.copytree(tool_dir / "move-gallery", out / "move-gallery", ignore=shutil.ignore_patterns(".gdignore", ".DS_Store"))
immutable_assets = (*scripts, update_styles, "parts/*", "move-gallery/clips/*")
gallery_files = ("move-gallery", "move-gallery/", "move-gallery/index.html", "move-gallery/moves.json",
                 "move-gallery/gallery.js", "move-gallery/gallery.css", "move-gallery/effects.json")
(out / "_headers").write_text(
    "/\n  Cache-Control: no-cache\n/index.html\n  Cache-Control: no-cache\n"
    + "/join/*\n  Cache-Control: no-cache\n/index.js\n  Cache-Control: no-cache\n"
    + "/version.json\n  Cache-Control: no-store\n"
    + "".join(f"/{name}\n  Cache-Control: no-cache\n" for name in gallery_files)
    + "".join(f"/{name}\n  Cache-Control: public, max-age=31536000, immutable\n" for name in immutable_assets)
    + "/*.wasm\n  Content-Type: application/wasm\n"
    + "/*.worklet.js\n  Content-Type: application/javascript\n  Cache-Control: no-cache\n"
)
for path in out.rglob("*"):
    if path.is_file() and path.stat().st_size >= 25 * 1024 * 1024:
        raise SystemExit(f"Pages asset too large: {path}")
print(f"Prepared {out}: {len(list(out.rglob('*')))} entries, {len(manifest)} streamed assets")
