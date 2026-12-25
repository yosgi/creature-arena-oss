"""The evening walk of the flock with whoever likes to come along (stories/ranch_dusk.py), what people say to
somebody who asks again, and the solo companion who comes up when she has something to say.
"""
import json
import unittest
from math import dist

from activities.life import HOUR
from stories.ranch import CALL, CHOICE, EVIDENCE, FRAUD, RANCH, RUN_FROM
from stories.ranch_dusk import ALL_IN, CAME_ALONG, SLOW
from stories.ranch_life import DAIRYMAID, DOG, UNEASY
from test_journal_way import Journal
from test_map_ranch import WEB, node
from world import ranch_flock
from world.places import SPOTS
from world.regions import center


class Evening(Journal):
    def setUp(self):
        super().setUp()
        f = self.f
        f.tide_story['active'] = True
        f.sky = '晴'
        f.seen[0][CALL] = 1
        f.flags.update({CHOICE: 'refused', EVIDENCE: '1', FRAUD: '1'})
        f.spoken = []
        f.speak_up = lambda i, text, *a: f.spoken.append((i, text))

    def hour(self, minutes):
        f = self.f
        f.life.offset += ((minutes-f.life.hour(f.now)*60) % 1440)/60*HOUR

    def evening(self, follow):
        f = self.f
        self.stand(RANCH, 16, 27)
        self.hour(ranch_flock.LEAVES[ranch_flock.LAST]+.5)
        for _ in range(int(60*20)):
            minutes = f.life.hour(f.now)*60
            tail = ranch_flock.tail(minutes)
            if tail and follow:
                f.players[0]['pos'] = [tail[0], tail[1]+40]
            elif not tail and minutes > ranch_flock.HOME+2:
                break
            f.tick_dusk(.05)
            f.now += .05

    def test_the_last_sheep_walks_from_the_pasture_to_the_fold(self):
        start = ranch_flock.LEAVES[ranch_flock.LAST]
        self.assertIsNone(ranch_flock.tail(start-1))
        self.assertIsNone(ranch_flock.tail(ranch_flock.HOME+.1))
        way = ranch_flock.WAYS[ranch_flock.LAST]
        self.assertLess(dist(ranch_flock.tail(start+.05), way[0]), 6)
        self.assertLess(dist(ranch_flock.tail(ranch_flock.HOME-.05), way[-1]), 6)

    def test_the_page_draws_the_same_sheep_last(self):
        text = (WEB/'maps/ranch_flock.js').read_text(encoding='utf-8')
        url = 'data:text/javascript,'
        code = text.replace("from '../world/day.js'", 'from '+json.dumps((WEB/'world/day.js').as_uri()))
        from urllib.parse import quote
        last = node(f'const m = await import({json.dumps(url+quote(code+"; export const tailNow = TAIL"))});'
                    'console.log(JSON.stringify(m.tailNow))')
        self.assertEqual(ranch_flock.LAST, last)

    def test_whoever_walks_along_hears_about_it_once(self):
        self.evening(True)
        self.assertEqual(SLOW, self.f.spoken[0][1])
        self.assertEqual(2, len(self.f.spoken))
        self.assertIn(self.f.spoken[1][1], CAME_ALONG)
        self.assertEqual({1}, {i for i, _ in self.f.spoken})  # the companion says it

    def test_whoever_only_stands_there_hears_that_all_are_in(self):
        self.stand(RANCH, 16, 22)
        self.hour(ranch_flock.HOME+1)
        self.f.tick_dusk(.05)
        self.assertEqual(1, len(self.f.spoken))
        self.assertIn(self.f.spoken[0][1], ALL_IN)
        self.f.tick_dusk(.05)
        self.assertEqual(1, len(self.f.spoken))
        self.f.life.offset += 24*HOUR  # and again the next evening
        self.f.tick_dusk(.05)
        self.assertEqual(2, len(self.f.spoken))

    def test_it_waits_for_a_talk_and_reaches_nobody_far_off(self):
        self.hour(ranch_flock.HOME+1)
        self.stand(RANCH, 45, 30)
        self.f.tick_dusk(.05)
        self.stand(RANCH, 16, 22)
        self.f.panel[0] = (DOG, 1)
        self.f.tick_dusk(.05)
        self.assertEqual([], self.f.spoken)
        self.f.panel[0] = None
        self.f.tick_dusk(.05)
        self.assertEqual(1, len(self.f.spoken))


class Again(Evening):
    def talk(self, key):
        s = self.f.nearest(0, key) or SPOTS[key]
        z = SPOTS[key]['z']
        self.stand(z, s['x'], s['y'])
        s = self.f.nearest(0, key)
        self.f.players[0]['pos'] = [center(s['x'], s['y'])[0]-20, center(s['x'], s['y'])[1]]
        self.f.inspect(0, key)
        first = self.f.actions(0)['text']
        self.assertEqual(first, self.f.actions(0)['text'])  # it does not change while it is read
        return first

    def test_nobody_says_the_same_twice_in_a_row(self):
        self.hour(600)
        self.f.seen[0]['wind'] = '胜利'
        for key in (DOG, DAIRYMAID, UNEASY):
            with self.subTest(key):
                self.f.panel[0] = None
                said = [self.talk(key) for _ in range(4)]
                self.assertTrue(all(a != b for a, b in zip(said, said[1:])), said)

    def test_something_new_comes_first_again(self):
        self.hour(600)
        self.talk(DAIRYMAID)
        self.talk(DAIRYMAID)
        self.f.flags['farm_kite'] = '1'
        self.assertIn('风筝找着啦', self.talk(DAIRYMAID))

    def test_the_two_sheep_go_when_the_lake_is_well(self):
        self.assertIsNone(self.f.nearest(0, UNEASY))
        self.stand(RANCH, 50, 24)
        self.f.seen[0]['wind'] = '胜利'
        self.assertTrue(self.f.nearest(0, UNEASY))
        self.f.flags['lake_net'] = '1'
        self.assertIsNone(self.f.nearest(0, UNEASY))


class Companion(Evening):
    def test_she_comes_up_when_they_confront_him(self):
        f = self.f
        him = center(*RUN_FROM)
        for start, behind in (((33, 26), (33, 23)), ((31, 34), (31, 37)), ((36, 29), (39, 29)), ((31, 25), (31, 22))):
            with self.subTest(start=start):
                f.flags.pop(FRAUD, None)
                self.stand(RANCH, *start)
                f.players[1]['pos'] = center(*behind)
                f.act(0, 'site', FRAUD)
                self.assertTrue(self.walk(lambda: f.panel[0], 8))
                self.walk(lambda: False, 3)
                me, she = (p['pos'] for p in f.players)
                self.assertLess(dist(she, him), 60)
                self.assertGreater(abs(me[0]-she[0]), 15)  # side by side, not one behind the other
                self.assertGreaterEqual(me[1], him[1]-6)
                f.act(0, 'dismiss', None)
                f.panel[:] = [None, None]


if __name__ == '__main__':
    unittest.main()
