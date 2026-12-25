"""Every function a module of the page calls from another module is imported: the browser would only notice
when that line runs."""
import re
import unittest
from functools import lru_cache
from pathlib import Path

WEB = Path(__file__).resolve().parents[1]/'web'
IMPORT = re.compile(r"import\s*\{([^}]*)\}\s*from\s*'(\.[^']+)'")
EXPORT = re.compile(r'^export (?:async )?(?:function\*?|const|let|class) ([\w$]+)', re.M)
WORDS = re.compile(r'//[^\n]*|/\*.*?\*/|' r"'(?:\\.|[^'\\\n])*'" r'|"(?:\\.|[^"\\\n])*"', re.S)


@lru_cache(None)
def exports(path):
    return frozenset(EXPORT.findall(path.read_text())) if path.is_file() else frozenset()


def missing(path, text):
    """Names called here, exported by a module this one imports from, and neither imported nor its own."""
    taken = {part.split(' as ')[-1].strip() for names, _ in IMPORT.findall(text) for part in names.split(',')}
    code, out = WORDS.sub("''", text), []
    for _, source in IMPORT.findall(text):
        for name in exports((path.parent/source).resolve()) - taken:
            word = re.escape(name)
            if not re.search(rf'(?<![\w$.]){word}\(', code):
                continue
            # Declared, given as an argument, or a method of the same name.
            own = (rf'(?:function\*?|const|let|var|class)\s+{word}\b'
                   rf'|[(,{{\[\s]{word}\s*(?:=[^=]|[,)}}\]])|\b{word}\([^()]*\)\s*\{{')
            if not re.search(own, code):
                out.append(name)
    return out


class PageNames(unittest.TestCase):
    def test_nothing_is_called_without_its_import(self):
        found = {}
        for path in sorted(WEB.rglob('*.js')):
            names = missing(path, path.read_text())
            if names:
                found[str(path.relative_to(WEB))] = names
        self.assertEqual({}, found)

    def test_it_would_be_noticed(self):
        path = WEB/'field.js'
        text = path.read_text().replace('selected, aim, select', 'selected, select', 1)
        self.assertEqual(['aim'], missing(path, text))


if __name__ == '__main__':
    unittest.main()
