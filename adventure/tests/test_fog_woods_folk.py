"""The three people of the misty woods: where they are by hour and weather, what they say, and that nobody
sees them move from one post to another."""
import unittest

from stories import fog_data, fog_folk
from stories.fog import BRIDGE, DETOUR, END, FOX, GRANNY, HEARD, LEAD, ROUTE, START, STRAIGHT, THIN, WOODS
from stories.fog_apart import ENTRY
from stories.fog_folk import DEWY, EAR, FOLK, WICK
from test_fog_story import Helpers
from test_meadow_story import clock
from world.regions import center, clear, route

FAR = (5, 24)


class Folk(Helpers):
    def before(self, end=None, solo=False, hour=10, at=FAR, **flags):
        self.g = self.game(solo=solo)
        f = self.f = self.g.field
        f.flags.update({START: '1', HEARD[LEAD]: '0', HEARD[GRANNY]: '1', THIN: '1'}, **flags)
        if end:
            f.flags.update({ROUTE: end, END: end, FOX: '0'})
        for i in (0, 1):
            f.seen[i][fog_data.TAG] = f.seen[i][fog_data.ENTER] = 1
        f.sky = '晴'
        clock(f, hour)
        f.fog_posts.clear()
        for i in (0, 1):
            self.put(i, (at[0]+i, at[1]))
        self.tick(1)
        for i in (0, 1):
            self.shut(i)
        return f

    def cells(self):
        return {s['id']: (s['x'], s['y']) for s in self.f.trip_view(0)['spots'] if s['id'] in FOLK}

    def test_nobody_is_there_before_the_mist_opens(self):
        f = self.before(DETOUR)
        self.assertEqual(3, len(self.cells()))
        del f.flags[THIN]
        self.assertEqual({}, self.cells())

    def test_every_post_is_free_and_can_be_walked_to(self):
        posts = [row[1] for day in fog_folk.DAYS.values() for row in day if row[1]] + list(fog_folk.WET.values())
        for spot in posts:
            with self.subTest(spot=spot):
                self.assertTrue(clear(center(*spot), WOODS))
                self.assertTrue(route(center(*FAR), center(*spot), WOODS, True))

    def test_one_place_each_at_every_hour_and_weather(self):
        f = self.before(DETOUR)
        for sky in ('晴', '小雨', '雷雨'):
            for hour in range(24):
                with self.subTest(sky=sky, hour=hour):
                    clock(f, hour+.3)
                    f.start_weather()
                    f.sky = sky
                    f.fog_posts.clear()
                    self.tick()
                    cells = self.cells()
                    self.assertEqual(len(cells), len(set(cells.values())))
                    self.assertIn(WICK, cells)
                    if sky != '晴':
                        self.assertEqual({k: v for k, v in fog_folk.WET.items() if k in cells}, cells)
                        self.assertEqual(5 <= hour < 20, DEWY in cells)

    def test_nobody_stands_where_people_come_off_the_bridge(self):
        for key, day in fog_folk.DAYS.items():
            for _, cell, _ in day:
                if cell:
                    self.assertGreater(max(abs(cell[0]-ENTRY[0]), abs(cell[1]-ENTRY[1])), 5, key)

    def test_nobody_moves_while_somebody_could_see_it(self):
        for spot in (fog_folk.DAYS[WICK][0][1], fog_folk.DAYS[WICK][1][1]):
            with self.subTest(spot=spot):
                f = self.before(hour=16, at=(spot[0], spot[1]+1))
                here = self.cells()[WICK]
                clock(f, 18)
                self.tick(2)
                self.assertEqual(here, self.cells()[WICK])
                for i in (0, 1):
                    self.put(i, (55, 14+i))
                self.tick(1)
                self.assertEqual(fog_folk.DAYS[WICK][1][1], self.cells()[WICK])

    def test_a_long_talk_once_and_then_one_line_at_a_time(self):
        for solo in (False, True):
            for key in FOLK:
                with self.subTest(solo=solo, key=key):
                    f = self.before(DETOUR, solo=solo)
                    self.put(0, (self.cells()[key][0], self.cells()[key][1]+1))
                    texts = []
                    for _ in range(3):
                        page = self.look(0, key)
                        texts.append(str(page['text']))
                        self.tick(1)  # the friend beside them reads along
                        for i in (0, 1):
                            f.act(i, 'heard', page['ticket'])
                        for i in (0, 1):
                            self.shut(i)
                        self.tick(1)
                    self.assertEqual(3, len(set(texts)), texts)
                    self.assertIn(fog_folk.FAREWELL[key], texts[0])  # of the old woman, before anything else
                    self.assertIn(str(fog_folk.NEWS[DETOUR][key])[:6], texts[2 if key == 'fog_dewy' else 0])

    def test_the_bridge_belongs_to_the_evening(self):
        f = self.before(DETOUR, hour=18)
        self.assertEqual(fog_folk.DAYS[WICK][1][1], self.cells()[WICK])
        f.fog_dream = dict(kind='fog_evening', seats={}, phase='walk')
        self.assertEqual(fog_folk.AWAY, f.fog_post(WICK)[0])
        f.fog_dream = None

    def test_a_reload_keeps_them_and_their_long_talk(self):
        def prepare():
            f = self.f
            f.flags.update({START: '1', HEARD[LEAD]: '0', HEARD[GRANNY]: '1', THIN: '1', ROUTE: STRAIGHT, END: STRAIGHT,
                            FOX: '0'})
            self.put(0, FAR)
            self.tick()
            self.put(0, (self.cells()[EAR][0], self.cells()[EAR][1]+1))
            page = self.look(0, EAR)
            f.act(0, 'heard', page['ticket'])
            self.shut(0)
        f = self.reload(prepare)
        self.put(0, FAR)
        self.tick()
        self.assertEqual(3, len(self.cells()))
        self.assertTrue(f.heard_long(0, EAR))


if __name__ == '__main__':
    unittest.main()
