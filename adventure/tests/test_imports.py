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


def load(name):
    run = subprocess.run([sys.executable, '-c', f'import {name}'], cwd=SERVER, capture_output=True, text=True)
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
