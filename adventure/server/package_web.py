"""Add the standalone adventure page to an already packaged production site."""
import json
import os
from pathlib import Path
import shutil
import sys

from transport.resources import FILES, BUNDLE, art_notice
from transport.build_id import client_build
from transport.static_data import DATA, INFO

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools/cloudflare'))
from stream_parts import package_assets


def package(site, ws_url):
    out = site / 'prologue'
    arena = out / 'arena'
    arena.mkdir(parents=True, exist_ok=True)
    for url, source in FILES.items():
        if url.startswith('/arena/'):
            continue
        target = out / (url.lstrip('/') or 'index.html')
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, target)
    (out/'i18n').mkdir(exist_ok=True)
    for name, value in DATA.items():
        (out/name).write_text(json.dumps(value, ensure_ascii=False))
    # build: id of this client build (ARENA_SOURCE_COMMIT, the same commit as .deploy_commit on
    # the server); see build_id.py.
    build = client_build(FILES)
    for name, value in INFO.items():
        info = dict(value, roomUrl=ws_url, build=build)
        (out/name).write_text(json.dumps(info, ensure_ascii=False))
    _, loader = package_assets((p for p in FILES.values() if p.parent == BUNDLE), arena)
    page = arena / 'index.html'
    page.write_text(page.read_text().replace('</head>', '<script>' + loader + '</script></head>'))
    with (site / '_headers').open('a') as headers:
        headers.write(
            '/prologue/*\n  Cache-Control: no-cache\n  X-Robots-Tag: noindex\n  Referrer-Policy: no-referrer\n')
    for path in out.rglob('*'):
        if path.is_file() and path.stat().st_size >= 25 * 1024 * 1024:
            raise SystemExit(f'Pages asset too large: {path}')
    print(f'Prepared {out}')
    if notice := art_notice():
        print('Warning:', notice)


if __name__ == '__main__':
    package(Path(sys.argv[1]).resolve(), sys.argv[2] if len(sys.argv) > 2
            else os.environ.get('PROLOGUE_WS_URL') or 'ws://localhost:8081/ws')
