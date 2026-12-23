#!/usr/bin/env python3
"""Build the project website into build/site/web.

    python3 site/build.py             # needs Godot, to read the numbers of the creatures
    python3 site/build.py --serve     # build, then show it at http://127.0.0.1:8870/

site/README.md explains the content and the settings.
"""
import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
import subprocess

from wiki import ROOT
from wiki.dex import EXPORT
from wiki.pages import Options, Site, read_settings

OUT = ROOT/'build/site/web'


def export_dex():
    """Ask the game for the numbers of all creatures and moves."""
    EXPORT.unlink(missing_ok=True)
    godot = os.environ.get('GODOT', 'godot')
    run = subprocess.run([godot, '--headless', '--path', str(ROOT), '-s',
                          'res://site/export/dex.gd'], capture_output=True, text=True)
    # Godot can end with 0 although the script failed, so the file is what counts.
    if run.returncode or not EXPORT.is_file():
        raise SystemExit('The export of the creatures failed:\n'+run.stdout+run.stderr)


def main():
    options = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    options.add_argument('--serve', action='store_true', help='show the site afterwards')
    options.add_argument('--port', type=int, default=8870)
    options.add_argument('--keep-dex', action='store_true',
                         help='use the creature data of the last build, without Godot')
    options.add_argument('--game', type=Path, metavar='FOLDER',
                         help='web export of the auto-battler to put on the site')
    chosen = options.parse_args()
    if not (chosen.keep_dex and EXPORT.is_file()):
        export_dex()
    if chosen.game and not (chosen.game/'index.html').is_file():
        raise SystemExit(f'{chosen.game} holds no web export (index.html is missing).')
    pages = Site(Options(OUT, read_settings(), preview=chosen.serve, game=chosen.game)).build()
    print(f'Wrote {pages} pages to {OUT}')
    if chosen.serve:
        handler = partial(SimpleHTTPRequestHandler, directory=str(OUT))
        print(f'Open http://127.0.0.1:{chosen.port}/', flush=True)
        ThreadingHTTPServer(('127.0.0.1', chosen.port), handler).serve_forever()


if __name__ == '__main__':
    main()
