"""What the page of an opponent says about the partner in front (battle/formation.advice)."""
import unittest

from battle.formation import advice, edge
from creatures.field_data import CATALOG, FORMS
from field.panels import ADVISED
from field.wild import Field
from world.places import SPOTS
from world.regions import center


def field():
    return Field([dict(partner=0, name='小岚'), dict(partner=1, name='小薇')], True, seed=2)


def page(f, key):
    s = SPOTS[key]
    f.players[0].update(region=s['z'], pos=center(s['x'], s['y']+1))
    f.inspect(0, key)
    return str(f.actions(0)['text']) if f.panel[0] else ''


class Advice(unittest.TestCase):
    def test_every_pair_reads_like_a_person(self):
        said = set()
        for form in ('charmander', 'squirtle', 'pichu', 'pidgey', 'gastly'):
            for foe in CATALOG:
                text = str(advice(form, foe))
                self.assertIn(FORMS[form], text)
                self.assertIn(FORMS[foe], text)
                for stiff in ('属性', '首发', '一般', '：', '{'):
                    self.assertNotIn(stiff, text)
                said.add(text.replace(FORMS[form], '').replace(FORMS[foe], ''))
        self.assertLessEqual(5, len(said))

    def test_it_says_what_the_chart_says(self):
        self.assertIn('打头阵吧', advice('squirtle', 'charmander'))
        self.assertIn('换个伙伴', advice('charmander', 'squirtle'))
        self.assertEqual((1, 1), edge('charmander', 'snorlax'))
        self.assertIn('谁也不怕谁', advice('charmander', 'snorlax'))

    def test_only_battle_places_say_it(self):
        self.assertEqual({'gym', 'elite', 'legend'}, ADVISED)
        words = ('打头阵', '谁也不怕谁', '互相克制', '可以慢慢来')
        spoken = set()
        for key, s in SPOTS.items():
            if not s.get('form'):
                continue
            text = page(field(), key)
            if any(word in text for word in words):
                spoken.add(s['kind'])
        self.assertIn('gym', spoken)
        self.assertLessEqual(spoken, ADVISED)

    def test_snorlax_on_the_road_only_snores(self):
        text = page(field(), 'road')
        self.assertTrue(text)
        self.assertNotIn('Lv.', text)


if __name__ == '__main__':
    unittest.main()
