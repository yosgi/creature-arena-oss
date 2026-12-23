"""Numbers about the code for the page "How it is built", counted when the site is built."""
from pathlib import PurePosixPath
import subprocess

from wiki import ROOT

LANGUAGES = {'.gd': 'GDScript', '.py': 'Python', '.js': 'JavaScript', '.cjs': 'JavaScript',
             '.mjs': 'JavaScript'}


def git(*arguments):
    return subprocess.run(['git', *arguments], cwd=ROOT, check=True, capture_output=True,
                          text=True).stdout


def is_test(path):
    return 'tests' in path.parts


def facts():
    """None when this is not a Git checkout, for example a downloaded archive."""
    if not (ROOT/'.git').exists():
        return None
    files = [PurePosixPath(name) for name in git('ls-files', '-z').split('\0') if name]
    code = [path for path in files if path.suffix in LANGUAGES and (ROOT/path).is_file()]
    lines = {}
    for path in code:
        with (ROOT/path).open(encoding='utf-8') as text:
            count = sum(1 for _ in text)
        language = LANGUAGES[path.suffix]
        lines[language] = lines.get(language, 0)+count
    return dict(
        commits=int(git('rev-list', '--count', 'HEAD')),
        lines=sum(lines.values()),
        by_language=sorted(lines.items(), key=lambda row: -row[1]),
        modules=sum(1 for path in code if not is_test(path)),
        test_files=sum(1 for path in code if is_test(path) and path.name.startswith('test_')))
