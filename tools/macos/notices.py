"""Collect the credits and licences that travel with the macOS app.

    python3 tools/macos/notices.py <folder> <engine project>
"""
from importlib import metadata
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / 'assets'
# Python packages that offline.py puts into the app.
PACKAGES = ('aiohttp', 'aiosignal', 'async-timeout', 'attrs', 'charset-normalizer', 'frozenlist',
            'idna', 'multidict', 'yarl', 'propcache', 'typing-extensions')
START = """Pokémon Rumblefield (Creature Arena)

Unofficial, non-commercial fan project. Not affiliated with, endorsed by or licensed by Nintendo,
Creatures Inc., GAME FREAK inc., The Pokémon Company or CHUNSOFT.
非官方、非商业的粉丝项目，与上述公司均无关联，也未获得其认可或授权。

Pokémon sprites / 宝可梦图片: PMD SpriteCollab, https://sprites.pmdcollab.org/
  sprite-credits.txt names CHUNSOFT and the community artists of every creature.
  sprite-licence.txt is the licence of the community artists' own contributions.
Sounds, music and other art / 音效、音乐和其他美术: asset-licences.txt, assets.txt, sounds.txt, music.txt
Game code, data and text / 代码、数据和文字: code-licence.txt
Font / 字体: font-licence.txt
Godot Engine: godot.txt
Python and its packages: python.txt
"""


def package_licences():
    for name in PACKAGES:
        try:
            package = metadata.distribution(name)
        except metadata.PackageNotFoundError:
            continue  # offline.py leaves it out as well
        texts = [f for f in package.files or [] if '.dist-info' in str(f)
                 and f.name.upper().startswith(('LICENSE', 'LICENCE', 'NOTICE', 'COPYING'))]
        yield f'{name} {package.version}', '\n\n'.join(
            Path(f.locate()).read_text(encoding='utf-8') for f in texts
        ) or 'Licence: ' + (package.metadata['License'] or 'see https://pypi.org/project/' + name)


def write(folder, engine_project):
    folder.mkdir(parents=True, exist_ok=True)
    (folder / 'README.txt').write_text(START, encoding='utf-8')
    for source, name in (('LICENSE', 'code-licence.txt'), ('ASSET_LICENSES.md', 'asset-licences.txt'),
                         ('assets/ASSETS.md', 'assets.txt'), ('assets/audio/README.md', 'sounds.txt'),
                         ('assets/audio/music/SOURCES.md', 'music.txt'),
                         ('assets/fonts/OFL.txt', 'font-licence.txt')):
        shutil.copyfile(ROOT / source, folder / name)
    sprites = ASSETS / 'pokemon'
    # A build with stand-ins has no sprites to credit.
    if (sprites / 'SPRITECOLLAB_LICENSE.md').is_file():
        shutil.copyfile(sprites / 'SPRITECOLLAB_LICENSE.md', folder / 'sprite-licence.txt')
    (folder / 'sprite-credits.txt').write_text('\n'.join(
        f'{path.parent.name}\n{path.read_text(encoding="utf-8").strip()}\n'
        for path in sorted(sprites.glob('*/credits.txt'))), encoding='utf-8')
    python = Path(sys.base_prefix) / 'lib/python{}.{}'.format(*sys.version_info) / 'LICENSE.txt'
    parts = [('Python', python.read_text(encoding='utf-8')), *package_licences()]
    (folder / 'python.txt').write_text(
        '\n\n'.join(f'==== {name} ====\n\n{text}' for name, text in parts), encoding='utf-8')
    engine = folder / 'godot.txt'
    subprocess.run(['godot', '--headless', '--path', engine_project, '-s',
                    ROOT / 'tools/macos/notices.gd', '--', engine], check=True, stdout=subprocess.DEVNULL)
    if not engine.is_file():  # Godot can end with 0 although the script failed
        raise SystemExit('Could not read the licence of Godot')


if __name__ == '__main__':
    write(Path(sys.argv[1]).resolve(), sys.argv[2])
