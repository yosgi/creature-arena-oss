"""Amu, Qinghe and Bohe have words for the hour, the rain and what the players did; the story people
of the ranch have some for the rain (stories/ranch_lines.py).
"""
import json
import subprocess
import unittest
from pathlib import Path

from activities.life import HOUR, PEOPLE
from field.movement import direction
from field.wild import Field
from stories import ranch_lines
from stories.ranch import FRAUD
from stories.ranch_life import BLANKET, COUNTED, DAIRYMAID, DOG, KITE_KID, SHEPHERD, WEAVER
from world.places import SPOTS
from world.regions import center

WEB = Path(__file__).resolve().parents[1]/'web'


class RanchLines(unittest.TestCase):
    def setUp(self):
        self.f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], False, seed=5)
        self.f.tide_story['active'] = True
        self.f.sky = '晴'

    def hour(self, hour):
        now = (self.f.life.offset+self.f.now)/HOUR
        self.f.life.offset += ((hour-now) % 24)*HOUR

    def week(self, name):
        """Everything somebody says at this hour within a week."""
        out = set()
        for _ in range(7):
            out.add(ranch_lines.line(self.f, name, '平常'))
            self.f.life.offset += 24*HOUR
        return out

    def test_every_hour_and_the_rain_sound_different(self):
        for name in ranch_lines.LINES:
            seen = []
            for hour in (10, 17.5):
                self.hour(hour)
                seen.append(self.week(name))
            self.f.sky = '小雨'
            seen.append(self.week(name))
            self.f.sky = '晴'
            for n, words in enumerate(seen):
                self.assertFalse(words & set().union(*seen[:n]), name)
            self.assertIn('平常', seen[0])  # what they always said is still heard

    def test_amu_greets_only_the_one_who_came_riding(self):
        f, n = self.f, next(n for n, p in enumerate(PEOPLE) if p[0] == '阿牧')
        for i in (0, 1):
            f.steed_landed[0] = f.now
            f.life.speak(f, i, n, False)
            self.assertEqual(i == 0, '骑着马来' in str(f.life.talk[i]['text']), i)
            f.life.talk[:] = [None, None]

    def test_they_remember(self):
        self.hour(10)
        for name, flag, value in (('青禾', FRAUD, '1'), ('青禾', BLANKET, 'ewe'), ('薄荷', COUNTED, '1')):
            before = self.week(name)
            self.f.flags[flag] = value
            self.assertTrue(self.week(name)-before, (name, flag))
        self.hour(17.5)
        self.assertTrue(any('两只碗' in line for line in self.week('青禾')))

    def test_qinghe_still_sells(self):
        self.f.sky = '小雨'
        n = [p[0] for p in PEOPLE].index('青禾')
        self.f.life.speak(self.f, 0, n, False)
        self.assertIn('老杜一个', self.f.life.talk[0]['text'])
        self.assertTrue(self.f.life.talk[0]['offers'])

    def test_people_look_at_who_talks_to_them(self):
        """The picture counts directions like the server."""
        code = (f"const {{toward}} = await import({json.dumps((WEB/'ranch_people.js').as_uri())});"
                'console.log(JSON.stringify([[0,24],[-24,0],[0,-24],[24,0],[24,24]].map(([u,v]) => toward(u,v,0,0))))')
        out = subprocess.run(['node', '--input-type=module', '-e', code], capture_output=True, text=True,
                             check=True).stdout
        self.assertEqual([direction(x, y) for x, y in ((0, 24), (-24, 0), (0, -24), (24, 0), (24, 24))],
                         json.loads(out))

    def test_story_people_notice_the_rain(self):
        for key in (WEAVER, SHEPHERD, DAIRYMAID, DOG, KITE_KID):
            texts = []
            for sky in ('晴', '小雨'):
                f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], False, seed=5)
                f.tide_story['active'], f.sky = True, sky
                s = SPOTS[key]
                f.players[0].update(region=s['z'], pos=center(s['x'], s['y']+1))
                f.inspect(0, key)
                texts.append(f.actions(0)['text'])
                if key in (DOG, KITE_KID):
                    self.assertEqual(sky == '小雨', f.farm_point(dict(id=key))['rain'])
            self.assertNotEqual(*texts, key)


if __name__ == '__main__':
    unittest.main()
