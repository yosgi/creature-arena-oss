"""Every module of the server can be the first one that is imported. The stories, the field and the
activities use each other, so an import at the top of one of them can close a circle that only shows
when another module is loaded first, such as in a test that runs alone."""
import os
import subprocess
import sys
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

SERVER = Path(__file__).resolve().parents[1]/'server'
LIMIT = 60  # seconds for one module, on a busy machine as well


def load(name):
    try:
        run = subprocess.run([sys.executable, '-c', f'import {name}'], cwd=SERVER, capture_output=True, text=True,
                             timeout=LIMIT)
    except subprocess.TimeoutExpired:
        return f'{name}: not loaded after {LIMIT} s'
    return run.returncode and f'{name}: {run.stderr.strip().splitlines()[-1]}'


class Imports(unittest.TestCase):
    def test_every_module_can_come_first(self):
        names = sorted('.'.join(path.relative_to(SERVER).with_suffix('').parts).removesuffix('.__init__')
                       for path in SERVER.rglob('*.py'))
        self.assertGreater(len(names), 100)
        with ThreadPoolExecutor(os.cpu_count()) as pool:
            self.assertEqual([], [text for text in pool.map(load, names) if text])


if __name__ == '__main__':
    unittest.main()
