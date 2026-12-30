"""Whether the battle arena in build/prologue-battle was made from the sources of now.

The story runs from its sources, but battles run in an exported build of the arena. When that is
missing or older than the rules of the server, battles fail or stop half way, so the local server says
so once, at its start. adventure/build_battle.sh leaves the fingerprint of its sources beside the build
(python3 adventure/server/transport/arena_build.py prints it); a build without one goes by its date.
"""
import hashlib
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[3]
# What build_battle.sh copies or runs. Of pictures and sounds the name and size have to do.
SOURCES = ('project.godot', 'export_presets.cfg', 'scenes', 'scripts', 'data',
           *('assets/'+name for name in ('fonts', 'effects', 'props', 'ui', 'terrain', 'audio')),
           'adventure/battle/battle_client.gd', 'adventure/web/battle.html',
           'adventure/server/transport/web_audio.py', 'adventure/server/transport/web_names.py')
TEXT = {'.gd', '.tscn', '.json', '.godot', '.cfg', '.html', '.py', '.sh', '.gdshader', '.tres'}
LEFT_OUT = {'.import', '.uid'}  # written by the Godot editor
NEEDED = ('index.html', 'index.js', 'index.wasm', 'index.pck')
STAMP = 'sources.txt'
COMMAND = 'bash adventure/build_battle.sh'


def sources(project=PROJECT):
    for name in SOURCES:
        path = project/name
        for file in sorted(path.rglob('*')) if path.is_dir() else [path]:
            if file.is_file() and file.suffix not in LEFT_OUT and not file.name.startswith('.'):
                yield file


def fingerprint(project=PROJECT):
    h = hashlib.sha256()
    for file in sources(project):
        h.update(file.relative_to(project).as_posix().encode()+b'\0')
        h.update(file.read_bytes() if file.suffix in TEXT else str(file.stat().st_size).encode())
        h.update(b'\0')
    return h.hexdigest()[:16]


def arena_notice(bundle, project=PROJECT):
    """The warning for the console, or '' when battles will work."""
    if any(not (bundle/name).is_file() for name in NEEDED):
        return ('WARNING: the battle arena has not been built, so no battle can start.\n'
                f'         Build it once with: {COMMAND}')
    if not (project/'project.godot').is_file():
        return ''  # a package that brings the finished arena along
    stamp = bundle/STAMP
    if stamp.is_file():
        old = stamp.read_text(encoding='utf-8').strip() != fingerprint(project)
    else:
        built = (bundle/'index.pck').stat().st_mtime
        old = any(file.stat().st_mtime > built for file in sources(project))
    return ('WARNING: the battle arena is older than its sources, so battles may fail or stop half way.\n'
            f'         Build it again with: {COMMAND}') if old else ''


if __name__ == '__main__':
    print(fingerprint())
