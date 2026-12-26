"""The hut owners of Shipwreck Bay: one place at a time, on free ground, at every stage and hour."""
from math import dist

from stories import bay_data
from stories.bay_data import BAY, DAY, GYARADOS, LANES, RAIN, SITES, TABLE
from stories.bay_folk import HOSTS_AT, KEYS, PACE, REFUGE, SEATS, WORDS, WORK
from stories.bay_scenes import off_lane
from stories.homes_data import BAY_ROOMS, HOSTS
from test_bay_story import BayStoryTest
from world.places import SPOTS
from world.regions import GATES, MAPS, PASSABLE, TILE, center, clear


class FolkTest(BayStoryTest):
    def stage(self, days, hour=10, sky='晴'):
        """The village so many days after the rain."""
        f = self.f
        life = f.life
        f.flags.update({**dict.fromkeys(SITES, 'x'), GYARADOS: 'x', RAIN: 'x', bay_data.BYE: 'x', bay_data.SENT: 'x'})
        life.offset += (hour-life.hour(f.now)) % 24*life_hour()
        f.flags[DAY] = str(life.day(f.now)-days)
        f.sky, f.bay_houses = sky, None
        f.tick_weather = lambda *a, **k: None
        for i in range(2):
            self.put(i, 36, 29)
        for who in f.bay_folk:
            f.bay_folk_settle(who)
        return f

    def out(self):
        return {s['id'] for s in self.f.locations(BAY)} & set(KEYS)

    def test_posts_are_free_and_apart(self):
        rows = MAPS[BAY]['rows']
        doors = {(g['x'], g['y']) for g in GATES[BAY]}
        for name, posts in dict(refuge=REFUGE, work=WORK, seats=SEATS).items():
            self.assertEqual(5, len(set(posts)), name)
            for x, y in posts:
                with self.subTest(name=name, at=(x, y)):
                    self.assertIn(rows[y][x], PASSABLE)
                    self.assertNotIn((x, y), doors)
                    self.assertNotIn((x, y), TABLE)

    def test_the_beam_never_reaches_the_refuge(self):
        for at in (*REFUGE, *bay_data.HIDE.values()):
            for lane in LANES.values():
                self.assertGreater(off_lane(center(*at), center(*lane['a']), center(*lane['b'])), 1.5*TILE, at)

    def test_nobody_is_in_two_places(self):
        for days in range(7):
            for hour in (3, 10, 18, 22):
                f = self.stage(days, hour)
                for n, key in enumerate(KEYS):
                    home = f.location(HOSTS_AT[n], BAY_ROOMS[n]) is not None
                    self.assertNotEqual(home, key in self.out(), (days, hour, key))

    def test_they_flee_then_work_then_live_at_home(self):
        self.assertEqual(set(KEYS), self.out())
        self.assertEqual({'burn'}, {w.part for w in self.f.bay_folk})
        self.assertEqual({'ash'}, {w.part for w in self.stage(0).bay_folk})
        self.assertEqual({'night'}, {w.part for w in self.stage(0, 23).bay_folk})
        self.stage(max(bay_data.REPAIR))
        self.assertEqual(set(), self.out())

    def test_supper_at_the_long_table_but_not_in_the_rain(self):
        self.assertEqual({'supper'}, {w.part for w in self.stage(5, 18).bay_folk})
        self.assertEqual(set(), {w.part for w in self.stage(5, 18, '小雨').bay_folk} - {''})

    def test_they_walk_and_never_jump(self):
        f = self.stage(5, 16.9)
        f.life.offset += .2*life_hour()
        before, moved = [list(w.pos) for w in f.bay_folk], False
        for _ in range(1200):
            f.tick_bay_folk(.075)
            for who, old in zip(f.bay_folk, before):
                self.assertLessEqual(dist(who.pos, old), PACE*.075+.01)
                self.assertTrue(clear(who.pos, BAY), who.pos)
                moved |= who.pos != old
            before = [list(w.pos) for w in f.bay_folk]
        self.assertTrue(moved)
        self.assertEqual([center(*at) for at in SEATS], [tuple(w.pos) if isinstance(center(0, 0), tuple) else list(w.pos) for w in f.bay_folk])

    def test_the_lines_change_and_start_with_the_first(self):
        f = self.f
        f.flags[bay_data.MET] = 'x'
        for n, key in enumerate(KEYS):
            said = []
            for _ in range(2):
                self.open(0, key)
                said += self.lines(0)
                f.act(0, 'dismiss', None)
            self.assertEqual(list(WORDS[n]['burn'][:2]), said)

    def test_nobody_points_at_the_big_one_when_it_is_gone(self):
        f = self.stage(5, 18)
        self.assertIn('看得见它', f.bay_folk_words(0, 3)[0][1])
        f.flags[bay_data.JOINED] = 'x'
        self.assertIn('它不在', f.bay_folk_words(0, 3)[0][1])

    def test_everybody_has_words_for_every_part(self):
        for n, words in enumerate(WORDS):
            self.assertEqual({'burn', 'ready', 'ash', 'mend', 'supper', 'night'}, set(words), HOSTS[HOSTS_AT[n]][3])

    def test_the_refuge_is_registered(self):
        self.assertEqual(list(REFUGE), [(SPOTS[k]['x'], SPOTS[k]['y']) for k in KEYS])


def life_hour():
    from activities.life import HOUR
    return HOUR
