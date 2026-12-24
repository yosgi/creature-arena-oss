"""Without the art package every sheet that the client may ask for is a stand-in."""
from pathlib import Path
import shutil
import struct
import sys
import tempfile
import unittest

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE/'server'))
from transport import stand_ins  # noqa: E402
from transport.resources import (ASSETS, FILES, STORY_ANIMS, art_notice, load_sprites,  # noqa: E402
                                 require_art, species_by_id, sprites)


class StandInTest(unittest.TestCase):
    def test_a_drawing_for_every_type(self):
        self.assertLessEqual(set(stand_ins.types().values()), set(stand_ins.COLORS))
        for kind in stand_ins.COLORS:
            head = stand_ins.sheet(kind).read_bytes()[:24]
            self.assertEqual((stand_ins.SIZE*stand_ins.FRAMES, stand_ins.SIZE*8),
                             struct.unpack('>II', head[16:24]), kind)
        self.assertEqual(stand_ins.sheet('normal'), stand_ins.sheet(None))

    def test_everything_works_without_sprites(self):
        with tempfile.TemporaryDirectory() as empty:
            files, sheets, missing = load_sprites(Path(empty))
        self.assertEqual(set(species_by_id.values()), missing)
        self.assertEqual({'/'+key+'.png' for key in sheets}, set(files))
        self.assertTrue(all(path.is_file() for path in files.values()))
        # The same sheets as with sprites, so no scene waits for one that never comes.
        self.assertLessEqual(set(sprites), set(sheets))
        for form, names in STORY_ANIMS.items():
            # The first stage of a partner goes by its number (14Sleep), every other by wild_<form>.
            idents = [ident for ident, species in species_by_id.items() if species == form]
            self.assertTrue(idents, form)
            for ident in idents:
                for name in names:
                    self.assertIn(f'{ident}{name}', sheets)

    def test_only_missing_species_are_replaced(self):
        # An original creature, so its sprites are always here.
        with tempfile.TemporaryDirectory() as folder:
            shutil.copytree(ASSETS/'pokemon/mapleling', Path(folder)/'mapleling')
            files, sheets, missing = load_sprites(Path(folder))
        self.assertEqual(set(species_by_id.values())-{'mapleling'}, missing)
        self.assertEqual('Walk-Anim.png', files['/wild_maplelingWalk.png'].name)
        self.assertEqual(sprites['wild_maplelingWalk'], sheets['wild_maplelingWalk'])

    def test_a_release_needs_all_sprites(self):
        self.assertEqual('', art_notice(set()))
        require_art(set(), {})
        require_art({'lapras'}, {'ALLOW_STAND_INS': '1'})
        with self.assertRaisesRegex(SystemExit, 'lapras'):
            require_art({'lapras'}, {})

    def test_all_sheets_are_served(self):
        for key in sprites:
            self.assertTrue(FILES['/'+key+'.png'].is_file(), key)


if __name__ == '__main__':
    unittest.main()
