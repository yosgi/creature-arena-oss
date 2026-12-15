"""Create content-addressed, streamed Godot assets for both Pages clients."""
import hashlib
import json
import shutil


def package_assets(paths, out):
    manifest = {}
    chunk_size = 20 * 1024 * 1024
    for path in paths:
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
    return manifest, loader
