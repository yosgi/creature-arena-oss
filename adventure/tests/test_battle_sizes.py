"""The picture before a battle shows everybody as large against each other as the battle does."""
import json
import re
import shutil
import unittest

from battle.sizes import OVERSIZE, OVERSIZED, SHRUNK, SIZES, SPRITE, WIDTH
from creatures.field_data import FORMS
from creatures.roster import PROJECT
from field.wild import Field
from test_battle_intro import node
from world.places import SPOTS
from world.regions import center


class Sizes(unittest.TestCase):
    def test_every_form_has_one(self):
        self.assertEqual([], [form for form in FORMS if form not in SIZES])

    def test_the_numbers_are_those_of_the_arena(self):
        art = (PROJECT/'scripts/view/sprite_library.gd').read_text()
        table = re.search(r'ARENA_BODY_SIZING := \{(.*?)\n\}', art, re.S)[1]
        self.assertEqual(SHRUNK, {k: float(v) for k, v in re.findall(r'"([\w-]+)": Vector2\(([\d.]+)', table)})
        self.assertEqual(WIDTH, json.loads(re.search(r'ARENA_WIDTH_SCALES := (\{.*?\})', art)[1]))
        view = (PROJECT/'scripts/view/unit_view.gd').read_text()
        self.assertEqual([SPRITE, OVERSIZE, OVERSIZED], [
            float(re.search(name+r' := ([\d.]+)', view)[1])
            for name in ('SPRITE_SCALE', 'OVERSIZE_THRESHOLD', 'OVERSIZE_SCALE')])

    def test_some_as_the_engine_told_them(self):
        """An own entry, one by stage, a baby and a later evolution of an older line."""
        self.assertEqual([1.19, 1.05, .68, .65], [SIZES[k] for k in ('suicune', 'raichu', 'pichu', 'steelix')])

    def test_the_boss_brings_its_own_size(self):
        f = Field([dict(partner=0), dict(partner=1)], True, seed=3)
        for key, size in (('bay', 1.5), ('suicune', 1)):
            s = SPOTS[key]
            f.players[0].update(region=s['z'], pos=center(s['x'], s['y']+1))
            f.fights, f.busy_sites = [None, None], set()
            f.begin_trial(0, key, True)
            self.assertEqual(size, f.fights[0].scene(0)['foeSize'])

    @unittest.skipUnless(shutil.which('node'), 'node is required')
    def test_all_share_one_scale_and_fit(self):
        got = node("""
          const mon=(w,tall,size)=>({sheet:{w,tall},size}), out=[]
          for(const [w,h] of [[1280,720],[640,720],[1920,1080],[390,844]])
            for(const foe of [mon(91,72,.95),mon(43,33,1.19),mon(38,24,.96)]) {
              const pals=[mon(38,30,1.05),mon(40,40,1.16)], u=Math.max(2,Math.min(5,Math.round(h/210))), k=m.castScale(pals,foe,u,w,h)
              out.push([foe.sheet.tall*foe.size*k<=h*.34+.1,foe.sheet.w*foe.size*k<=w*.5+.1,pals.every(p=>p.sheet.tall*p.size*k<=h*.17+.1),k<=u*2,k>.8])
            }
          return [out.flat().every(Boolean),m.castScale([{sheet:null}],null,3,1280,720)]""")
        self.assertEqual([True, 6], got)
