"""The local server says at its start when the battle arena is missing or old
(transport/arena_build.py)."""
import os
from pathlib import Path
import tempfile
import unittest

from transport import arena_build
from transport.arena_build import COMMAND, NEEDED, STAMP, arena_notice, fingerprint

ROOT = Path(__file__).resolve().parents[1]


class ArenaBuild(unittest.TestCase):
    def setUp(self):
        self.project = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.bundle = self.project/'build/prologue-battle'
        for name in ('project.godot', 'scripts/battle/sim.gd', 'data/moves.json', 'assets/ui/a.png',
                     'adventure/web/battle.html', *('build/prologue-battle/'+n for n in NEEDED)):
            file = self.project/name
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text('one')
        self.stamp()

    def stamp(self):
        (self.bundle/STAMP).write_text(fingerprint(self.project)+'\n')

    def notice(self):
        return arena_notice(self.bundle, self.project)

    def test_quiet_while_the_build_fits(self):
        self.assertEqual('', self.notice())
        os.utime(self.project/'scripts/battle/sim.gd', (4e9, 4e9))  # another branch and back
        self.assertEqual('', self.notice())
        (self.project/'assets/ui/a.png.import').write_text('by the editor')
        (self.project/'README.md').write_text('no part of the arena')
        self.assertEqual('', self.notice())

    def test_a_changed_source_is_named_once_with_the_command(self):
        for name, text in (('scripts/battle/sim.gd', 'two'), ('assets/ui/a.png', 'longer'),
                           ('data/new.json', '{}'), ('adventure/web/battle.html', 'two')):
            with self.subTest(name):
                (self.project/name).write_text(text)
                self.assertIn('older than its sources', self.notice())
                self.assertEqual(1, self.notice().count(COMMAND))
                self.stamp()
                self.assertEqual('', self.notice())

    def test_a_missing_arena(self):
        for name in NEEDED:
            with self.subTest(name):
                (self.bundle/name).rename(self.bundle/'away')
                self.assertIn('has not been built', self.notice())
                self.assertIn(COMMAND, self.notice())
                (self.bundle/'away').rename(self.bundle/name)

    def test_a_build_without_a_fingerprint_goes_by_its_date(self):
        (self.bundle/STAMP).unlink()
        os.utime(self.bundle/'index.pck', (4e9, 4e9))
        self.assertEqual('', self.notice())
        os.utime(self.bundle/'index.pck', (1e9, 1e9))
        self.assertIn('older than its sources', self.notice())

    def test_a_package_without_sources_is_never_old(self):
        (self.project/'project.godot').unlink()
        (self.project/'scripts/battle/sim.gd').write_text('two')
        self.assertEqual('', self.notice())

    def test_the_build_leaves_its_fingerprint_and_the_server_asks(self):
        build = (ROOT/'build_battle.sh').read_text(encoding='utf-8')
        taken, copied = build.index('transport/arena_build.py)'), build.index('cp project.godot')
        self.assertLess(taken, copied)  # what changes during the build is not in it
        self.assertIn(f'> "$out/{STAMP}"', build)
        for name in arena_build.SOURCES[:5]:
            self.assertIn(name, build)
        self.assertIn('arena_notice(BUNDLE)', (ROOT/'server/server.py').read_text(encoding='utf-8'))


if __name__ == '__main__':
    unittest.main()
