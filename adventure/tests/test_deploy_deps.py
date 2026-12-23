"""部署机器构建网页那一步只有标准库：build.sh 跑的单测不能在模块顶层硬依赖 Pillow / numpy / aiohttp。

第一章、第二章的物种测试都因为顶层 `from PIL import Image` 让部署失败过；这里按 build.sh 的单测列表
逐个检查顶层 import（放在 try/except ImportError 里的不算）。"""
import ast
import re
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
BUILD = HERE.parents[1] / 'tools/cloudflare/build.sh'
OPTIONAL = {'PIL', 'numpy', 'aiohttp'}


def listed_modules():
    m = re.search(r'python3 -m unittest ([^)\n]+)', BUILD.read_text(encoding='utf-8'))
    return m.group(1).split()


def hard_imports(path):
    """模块顶层（不在 try 里）的 import 名字。"""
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

    def test_no_hard_optional_imports(self):
        for mod in listed_modules():
            with self.subTest(mod=mod):
                bad = hard_imports(HERE / f'{mod}.py') & OPTIONAL
                self.assertFalse(bad, f'{mod} 在顶层导入了部署机器没有的 {sorted(bad)}，请放进 try/except ImportError')


if __name__ == '__main__':
    unittest.main()
