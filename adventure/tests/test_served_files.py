"""Every script and style sheet the pages ask for is on the list of served files."""
import re
import unittest
from pathlib import Path
from posixpath import dirname, join, normpath

from transport.resources import FILES

WEB = Path(__file__).parents[1]/'web'


class ServedFiles(unittest.TestCase):
    def test_all_imports_and_links_are_served(self):
        missing = []
        for url, path in FILES.items():
            if WEB not in Path(path).parents or Path(path).suffix not in ('.js', '.html', '.css'):
                continue
            text = Path(path).read_text(encoding='utf-8')
            found = re.findall(r"(?:from|import)\s*\(?\s*['\"](\.[^'\"]+\.js)", text)
            found += re.findall(r'(?:src|href)="(\./[^"?]+\.(?:js|css))"', text)
            for name in found:
                target = normpath(join(dirname(url) or '/', name))
                if target not in FILES and target != '/build.js':
                    missing.append((url, target))
        self.assertEqual([], missing)


if __name__ == '__main__':
    unittest.main()
