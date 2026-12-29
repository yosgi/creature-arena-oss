"""The machine that builds the pages only has the standard library, so the tests run by build.sh
must not need Pillow, numpy or aiohttp at module level. A top-level `from PIL import Image` has
broken a deployment before. Checks the top-level imports of every test listed in build.sh;
imports inside try/except ImportError are fine.
"""
import ast
import re
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
BUILD = HERE.parents[1] / 'tools/cloudflare/build.sh'
OPTIONAL = {'PIL', 'numpy', 'aiohttp'}
# These start the real server, which needs aiohttp, some of them through other modules (test_tandem and
# test_balance_probe through the try-out page), so the build leaves them out.
NEED_SERVER = {'test_balance_probe', 'test_lan', 'test_photo_view', 'test_photos', 'test_room_limits',
               'test_stage', 'test_tandem', 'test_try_battles'}


def listed_modules():
    m = re.search(r'python3 -m unittest ([^)\n]+)', BUILD.read_text(encoding='utf-8'))
    return m.group(1).split()


def hard_imports(path):
    """Names imported at module level outside of a try."""
    names = set()
    for node in ast.parse(path.read_text(encoding='utf-8')).body:
        if isinstance(node, ast.Import):
            names |= {a.name.split('.')[0] for a in node.names}
        elif isinstance(node, ast.ImportFrom) and node.module and not node.level:
            names.add(node.module.split('.')[0])
    return names


class DeployDeps(unittest.TestCase):
    def test_build_list_is_parsed(self):
        mods = listed_modules()
        self.assertIn('test_deploy_deps', mods)
        self.assertGreater(len(mods), 10)

    def test_every_module_runs_in_the_build_or_is_named_here(self):
        there = {p.stem for p in HERE.glob('test_*.py')}
        self.assertEqual(there-NEED_SERVER, set(listed_modules()))

    def test_no_hard_optional_imports(self):
        for mod in listed_modules():
            with self.subTest(mod=mod):
                bad = hard_imports(HERE / f'{mod}.py') & OPTIONAL
                self.assertFalse(
                    bad, f'{mod} 在顶层导入了部署机器没有的 {sorted(bad)}，请放进 try/except ImportError')


if __name__ == '__main__':
    unittest.main()
