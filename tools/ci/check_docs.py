#!/usr/bin/env python3
"""Check the links and file paths in the Markdown files.

Usage: python3 tools/ci/check_docs.py

1. Relative links lead to an existing file, and #anchors to an existing heading.
2. File paths and file names in `code` exist. A path may be relative to the repository root, to the
   page, or to one of BASES. It may contain wildcards: data/johto/*.json, {a,b}, <name>.
3. Markdown files that code, tests or data mention exist.

Two kinds of names are not files of this repository and are skipped: in the sound source lists, every
table column after the first, which names files inside a downloaded pack; and names that a page lists
in a comment, <!-- not in the repository: name, name -->.

Only files tracked by Git or about to be added count, so a file that Git ignores does not hide a
broken path. GENERATED lists paths that exist only after a build or an installation. Code blocks are
skipped, because they show commands and examples.
"""
from fnmatch import fnmatchcase
import posixpath
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
BASES = ('', 'adventure', 'adventure/server', 'adventure/web', 'assets')
GENERATED = (
    'build/*', '.asset-cache/*', '.godot/*', 'assets/pokemon/*', '*.zip/*',
    'effects/layered/*_atlas.png', 'assets/effects/layered/*_atlas.png', '*_atlas.png',
    'tools/ci/deploy_signers', 'SPRITECOLLAB_LICENSE.md', 'identity_audit.md', 'report.md',
)
EXTENSIONS = ('cfg|cjs|command|css|csv|gd|gdshader|godot|html|js|json|md|mjs|mp3|ogg|otf|png|py|sh|swift|'
              'svg|tscn|txt|yml|zip')
FILE = re.compile(r'[\w.*{}<>,/-]*[\w*}>]\.(?:%s)' % EXTENSIONS)
DIRECTORY = re.compile(r'[\w.*{}<>,-]+(?:/[\w.*{}<>,-]+)*/')
LINK = re.compile(r'\[[^\]]*\]\(\s*<?([^)\s>]+)>?[^)]*\)')
FENCE = re.compile(r'^ {0,3}(```|~~~).*?^ {0,3}\1[^\n]*$', re.M | re.S)
CODE = re.compile(r'`([^`\n]+)`')
ELSEWHERE = re.compile(r'<!-- not in the repository: (.*?) -->', re.S)
MENTION = re.compile(r'(?<![\w/.$-])((?:[\w.-]+/)*[\w-]+\.md)\b')


def tracked():
    out = subprocess.run(['git', 'ls-files', '-co', '--exclude-standard'], cwd=ROOT, check=True,
                         capture_output=True, text=True).stdout
    return {f for f in out.splitlines() if (ROOT / f).is_file()}


def alternatives(path):
    """Expand {a,b} and turn <name> into a wildcard."""
    path = re.sub(r'<[^<>]*>', '*', path)
    found = re.search(r'\{([^{}]*)\}', path)
    if not found:
        return [path]
    return [p for part in found[1].split(',')
            for p in alternatives(path[:found.start()] + part.strip() + path[found.end():])]


def slug(heading):
    """The anchor GitHub gives to a heading."""
    text = re.sub(r'\[([^\]]*)\]\([^)]*\)', r'\1', heading).strip().lower()
    return re.sub(r'[^\w\- ]', '', text).replace(' ', '-')


def anchors(text):
    seen, out = {}, set()
    for heading in re.findall(r'^#{1,6}\s+(.+?)\s*#*$', FENCE.sub('', text), re.M):
        name = slug(heading)
        count = seen.get(name, 0)
        seen[name] = count + 1
        out.add(f'{name}-{count}' if count else name)
    return out


class Checker:
    def __init__(self, files):
        self.files = files
        self.directories = {str(d) for f in files for d in Path(f).parents}
        self.names = {f.rsplit('/', 1)[-1] for f in files}
        self.problems = []

    def exists(self, path, page_dir):
        """Whether one path, without alternatives, names something that is there."""
        name = path.rstrip('/')
        if any(fnmatchcase(path, g) for g in GENERATED):
            return True
        pool = self.directories if path.endswith('/') else self.files
        for base in {page_dir, *BASES}:
            full = posixpath.normpath(posixpath.join(base, name))
            if any(fnmatchcase(full, g) for g in GENERATED):
                return True
            if full in pool or '*' in full and any(fnmatchcase(f, full) for f in pool):
                return True
        # A bare file name is enough when the text around it names the directory.
        return '/' not in path and any(fnmatchcase(n, path) for n in self.names)

    def check_page(self, page):
        text = (ROOT / page).read_text(encoding='utf-8')
        page_dir = posixpath.dirname(page)

        def report(at, message):
            self.problems.append(f'{page}:{text.count(chr(10), 0, at) + 1}: {message}')

        # Blank out code blocks but keep line breaks, so that line numbers stay right.
        prose = FENCE.sub(lambda m: re.sub(r'[^\n]', ' ', m[0]), text)
        for m in LINK.finditer(CODE.sub(lambda c: ' ' * len(c[0]), prose)):
            target, _, anchor = m[1].partition('#')
            # ../../issues/new is a page of the repository on GitHub, seen from a file.
            if re.match(r'[a-z][a-z0-9+.-]*:|\.\./\.\./issues/', target):
                continue
            full = posixpath.normpath(posixpath.join(page_dir, target)) if target else page
            if full not in self.files and full not in self.directories:
                report(m.start(), f'broken link: {m[1]}')
            elif anchor and full.endswith('.md') and anchor not in anchors(
                    (ROOT / full).read_text(encoding='utf-8')):
                report(m.start(), f'no such heading: {m[1]}')
        elsewhere = {n.strip() for m in ELSEWHERE.finditer(text) for n in m[1].split(',')}
        if page.startswith('assets/audio/'):
            prose = re.sub(r'^(\|[^|\n]*\|)(.*)$', lambda m: m[1] + ' ' * len(m[2]), prose, flags=re.M)
        for m in CODE.finditer(prose):
            # An absolute path, perhaps with spaces, or a placeholder such as <one creature>.
            if m[1].startswith(('/', '~')):
                continue
            for word in re.sub(r'<[^<>]*>', '*', m[1]).split():
                word = word.removeprefix('res://').removeprefix('./').strip('\'"(),;:')
                if '://' in word or word.startswith(('/', '~', '-')) or word in elsewhere:
                    continue
                if not (FILE.fullmatch(word) or DIRECTORY.fullmatch(word)):
                    continue
                for path in alternatives(word):
                    if not self.exists(path, page_dir):
                        report(m.start(), f'no such file: {word}')
                        break

    def check_mentions(self, path):
        try:
            text = (ROOT / path).read_text(encoding='utf-8')
        except UnicodeDecodeError:
            return
        for m in MENTION.finditer(text):
            # The website links to pages on GitHub: blob/<branch>/<path>.
            if not self.exists(m[1].removeprefix('blob/main/'), posixpath.dirname(path)):
                line = text.count('\n', 0, m.start()) + 1
                self.problems.append(f'{path}:{line}: no such document: {m[1]}')


def main():
    checker = Checker(tracked())
    pages = sorted(f for f in checker.files if f.endswith('.md'))
    for page in pages:
        checker.check_page(page)
    code = ('.gd', '.py', '.sh', '.js', '.cjs', '.mjs', '.json', '.yml', '.html', '.swift', '.command')
    for path in sorted(checker.files):
        if path.endswith(code) and path != 'tools/ci/check_docs.py':
            checker.check_mentions(path)
    for problem in checker.problems:
        print(problem)
    print(f'{len(pages)} pages checked, {len(checker.problems)} problems')
    return 1 if checker.problems else 0


if __name__ == '__main__':
    sys.exit(main())
