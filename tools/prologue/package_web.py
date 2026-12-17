"""Add the standalone adventure page to an already packaged production site."""
import json
from pathlib import Path
import shutil
import sys

from resources import FILES, sprites, BUNDLE
from build_id import client_build
from roster import PARTNERS
from wild import WORLD
from regions import MAPS
from story import PLACES, BLOCKS

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'cloudflare'))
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
    for i,region in enumerate(MAPS):
        (out/f'region-{i}.json').write_text(json.dumps(region,ensure_ascii=False))
    # build：这份客户端的构建号（ARENA_SOURCE_COMMIT，和 EC2 上的 .deploy_commit 是同一个提交），见 build_id.py。
    info = dict(roomUrl=ws_url, places=PLACES, blocks=BLOCKS, partners=PARTNERS, field=WORLD, sprites=sprites,
                build=client_build(FILES))
    (out / 'info.json').write_text(json.dumps(info, ensure_ascii=False))
    _, loader = package_assets((p for p in FILES.values() if p.parent == BUNDLE), arena)
    page = arena / 'index.html'
    page.write_text(page.read_text().replace('</head>', '<script>' + loader + '</script></head>'))
    with (site / '_headers').open('a') as headers:
        headers.write('/prologue/*\n  Cache-Control: no-cache\n  X-Robots-Tag: noindex\n  Referrer-Policy: no-referrer\n')
    for path in out.rglob('*'):
        if path.is_file() and path.stat().st_size >= 25 * 1024 * 1024:
            raise SystemExit(f'Pages asset too large: {path}')
    print(f'Prepared {out}')


if __name__ == '__main__':
    package(Path(sys.argv[1]).resolve(), sys.argv[2] if len(sys.argv)>2 else 'wss://arena-api.example.com/ws')
