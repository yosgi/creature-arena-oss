"""Assemble the local adventure server and its relocatable runtime."""
import os
from pathlib import Path
import shutil
import subprocess
import sys

root = Path(__file__).resolve().parents[2]
dest = Path(sys.argv[1]).resolve()
runtime = dest / 'runtime'
game = dest / 'game'
prefix = Path(sys.base_prefix)
version = 'python%d.%d' % sys.version_info[:2]
stdlib = Path('lib') / version
packages = stdlib / 'site-packages'
skip = shutil.ignore_patterns('__pycache__', '*.pyc', '*.so', 'site-packages', 'test', 'tests',
                              'idlelib', 'tkinter', 'ensurepip', '*.a', 'config-*', 'lib-dynload')


def copy(source, target):
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, target)


def native(path):
    target = runtime / path
    source = prefix / path
    if path.parent == Path('bin'):
        source = prefix / 'Resources/Python.app/Contents/MacOS/Python'
    copy(source, target)
    target.chmod(0o755)
    deps = subprocess.check_output(['otool', '-L', target], text=True)
    for line in set(deps.splitlines()):
        dep = line.strip().split(' (compatibility')[0]
        if not dep.startswith(str(prefix) + '/') or dep == str(prefix / path):
            continue
        relative = os.path.relpath(runtime / Path(dep).relative_to(prefix), target.parent)
        subprocess.run(['install_name_tool', '-change', dep, '@loader_path/' + relative, target], check=True)
    subprocess.run(['codesign', '--force', '--sign', '-', target], check=True)


shutil.copytree(prefix / stdlib, runtime / stdlib, ignore=skip)
for package in ('aiohttp', 'aiosignal', 'async_timeout', 'attr', 'attrs', 'charset_normalizer',
                'frozenlist', 'idna', 'multidict', 'yarl', 'propcache'):
    source = prefix / packages / package
    if source.exists():
        shutil.copytree(source, runtime / packages / package, ignore=skip)
copy(prefix / packages / 'typing_extensions.py', runtime / packages / 'typing_extensions.py')
for path in ('Python', 'bin/' + version, 'lib/libcrypto.1.1.dylib', 'lib/libssl.1.1.dylib'):
    native(Path(path))
for path in (prefix / stdlib / 'lib-dynload').glob('*.so'):
    if not path.name.startswith(('_tkinter', '_curses', 'readline')):
        native(path.relative_to(prefix))
copy(Path(shutil.which('godot')).resolve(), runtime / 'bin/Godot')
subprocess.run(['codesign', '--force', '--sign', '-', runtime / 'bin/Godot'], check=True)
for folder in ('data', 'server', 'scripts'):
    shutil.copytree(root / folder, game / folder, ignore=shutil.ignore_patterns('__pycache__'))
copy(root / 'project.godot', game / 'project.godot')
source = root / 'tools/prologue'
sys.path.insert(0, str(source))
from resources import FILES
for path in set(FILES.values()):
    copy(path, game / path.relative_to(root))
for glob in ('*.py', '*.json', 'referee.gd'):
    for path in source.glob(glob):
        if not path.name.startswith('test_'):
            copy(path, game / path.relative_to(root))
for path in (root / 'assets/pokemon').glob('*/AnimData.xml'):
    copy(path, game / path.relative_to(root))
copy(root / 'tools/macos/local_server.py', game / 'tools/prologue/local_server.py')
(game / '.deploy_commit').write_text(subprocess.check_output(['git','rev-parse','HEAD'], text=True))
