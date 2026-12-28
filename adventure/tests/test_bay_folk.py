"""The hut owners of Shipwreck Bay: one place at a time, on free ground, at every stage and hour."""
from math import dist

from stories import bay_data
from stories.bay_data import BAY, BUILT, DAY, GYARADOS, LANES, RAIN, SITES, TABLE
from stories.bay_folk import covers, HOSTS_AT, KEYS, PACE, REFUGE, SEATS, WORDS, WORK
from stories.bay_scenes import off_lane
from stories.homes_data import BAY_ROOMS, HOSTS
from test_bay_story import BayStoryTest
from world.places import SPOTS
from world.regions import GATES, MAPS, PASSABLE, TILE, center, clear, route


class FolkTest(BayStoryTest):
    def stage(self, days, hour=10, sky='晴'):
        """The village so many days after the rain."""
        f = self.f
        life = f.life
        f.flags.update({**dict.fromkeys(SITES, 'x'), GYARADOS: 'x', RAIN: 'x', bay_data.BYE: 'x', bay_data.SENT: 'x'})
        life.offset += (hour-life.hour(f.now)) % 24*life_hour()
        f.flags[DAY] = str(life.day(f.now)-days)
        f.flags[BUILT] = str(min(days, max(bay_data.REPAIR)))
        f.flags[bay_data.LOOKED] = str(life.day(f.now-bay_data.NIGHT_WORK[0]*life_hour()))  # no night is owed
        f.sky, f.bay_houses = sky, None
        f.tick_weather = lambda *a, **k: None
        for i in range(2):
            self.put(i, 36, 29)
        for who in (*f.bay_folk, *f.bay_pair.values()):
            f.bay_folk_settle(who)
        f.bay_settled = True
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

    def everybody(self):
        f = self.f
        return {w.n: w for w in (*f.bay_folk, *f.bay_pair.values())}

    def test_nobody_hides_whoever_they_talk_with(self):
        """Close above or below a trainer, one covers the other: they step aside for the talk and stay in reach."""
        tried = 0
        for days, hour in ((0, 10), (0, 23), (1, 10), (3, 10), (6, 18)):
            f = self.stage(days, hour)
            for n, who in self.everybody().items():
                key = KEYS[n] if n not in f.bay_pair else n
                if key in KEYS and f.bay_indoors(n):
                    continue
                for dy in (-1, 1):
                    f.bay_folk_settle(who)
                    x, y = who.goal
                    if not clear(center(x, y+dy), BAY, f.walls(0, BAY)):
                        continue
                    self.put(0, x, y+dy)
                    f.panel[0] = None
                    f.act(0, 'site', key)
                    if not f.panel[0] or f.panel[0][0] != key:
                        continue
                    with self.subTest(days=days, hour=hour, who=key, dy=dy):
                        tried += 1
                        self.run_for(1.5)
                        self.assertEqual(key, f.panel[0] and f.panel[0][0], 'the talk goes on')
                        self.assertFalse(covers(who.pos, f.players[0]['pos']), (who.pos, f.players[0]['pos']))
                        self.assertTrue(clear(who.pos, BAY))
                        for other in self.everybody().values():
                            if other is not who and (other.n in f.bay_pair or not f.bay_indoors(other.n)):
                                self.assertFalse(covers(who.pos, other.pos), other.n)
                        f.act(0, 'dismiss', None)
                        self.put(0, 36, 29)
                        self.run_for(4)
                        self.assertIsNone(who.beside)
        self.assertGreater(tried, 15)

    def test_the_villagers_never_stand_on_one_another(self):
        for days, hour in ((0, 10), (0, 23), (1, 10), (2, 10), (3, 10), (6, 18), (6, 23)):
            f = self.stage(days, hour)
            out = [w for w in self.everybody().values() if w.n in f.bay_pair or not f.bay_indoors(w.n)]
            for a in out:
                for b in out:
                    if a is not b:
                        self.assertFalse(covers(a.pos, b.pos), (days, hour, a.n, b.n, a.goal, b.goal))

    def test_two_talks_at_the_same_time_hide_nobody(self):
        """The friend stands on the other side of the same neighbour, or talks with the next one."""
        f = self.stage(3)
        for who in (f.bay_pair[bay_data.AUNT], *f.bay_folk):
            if who.n not in f.bay_pair and f.bay_indoors(who.n):
                continue
            x, y = who.goal
            if not all(clear(center(x, y+dy), BAY, f.walls(0, BAY)) for dy in (-1, 1)):
                continue
            key = who.n if who.n in f.bay_pair else KEYS[who.n]
            self.put(0, x, y-1)
            self.put(1, x, y+1)
            f.panel[:] = None, None
            f.act(0, 'site', key)
            self.run_for(1.5)
            for i in (0, 1):
                self.assertFalse(covers(who.pos, f.players[i]['pos']), (key, i))

    def test_the_way_to_the_pier_is_never_built_over(self):
        for days in range(9):
            f = self.stage(days)
            way = route(center(47, 33), center(47, 38), BAY, False, f.walls(0, BAY))
            self.assertTrue(way, days)
            self.assertLess(sum(map(dist, way, [*way[1:], center(47, 33)])), 7*TILE, days)

    def test_the_beam_never_reaches_the_refuge(self):
        for at in (*REFUGE, *bay_data.HIDE.values()):
            for lane in LANES.values():
                self.assertGreater(off_lane(center(*at), center(*lane['a']), center(*lane['b'])), 1.5*TILE, at)

    def test_the_refuge_leaves_room_to_talk_and_to_walk(self):
        """Each of them can be spoken to, and nobody stands in the way of the others."""
        self.enter(0)
        people = {bay_data.AUNT: (42, 30), **dict(zip(KEYS, REFUGE))}
        rows, taken = MAPS[BAY]['rows'], set(people.values())
        free = {(x, y) for y, row in enumerate(rows) for x, k in enumerate(row) if k in PASSABLE}-taken
        seen, todo = {(41, 30)}, [(41, 30)]
        while todo:
            x, y = todo.pop()
            for c in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)):
                if c in free and c not in seen:
                    seen.add(c)
                    todo.append(c)
        for key, (x, y) in people.items():
            beside = [c for c in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)) if c in seen]
            # A place to speak to this one, where nobody else is as near.
            alone = [c for c in beside if all(dist(c, at) > dist(c, (x, y)) for k, at in people.items() if k != key)]
            self.assertTrue(alone, key)
            self.put(0, *alone[0])
            self.assertIsNotNone(self.f.beside(0, key), key)
        for gate in GATES[BAY]:  # and every way out is still open
            self.assertTrue(any((gate['x']+dx, gate['y']+dy) in seen for dx in (-1, 0, 1) for dy in (-1, 0, 1)), gate)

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

    def test_everybody_in_the_village_is_called_to_supper_once_an_evening(self):
        f = self.stage(5, 16.5)
        told = []
        f.notice = lambda i, text, *a, **k: told.append((i, str(text)))
        calls = lambda: [i for i, text in told if '开饭' in text]
        self.assertIn('长桌', self.open(0, bay_data.AUNT)['text'] + ''.join(self.lines(0)))
        self.assertEqual([], calls())
        f.life.offset += life_hour()  # one of them is still talking
        self.run_for(.2)
        self.assertEqual([1], calls())
        f.act(0, 'dismiss', None)
        self.run_for(3)
        self.assertEqual([1, 0], calls())
        f.life.offset += 24*life_hour()
        self.run_for(.2)
        self.assertEqual(4, len(calls()))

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

    def test_pearl_and_manny_have_an_evening(self):
        rows = MAPS[BAY]['rows']
        parts = {(1, 10): ('', 'mend'), (1, 22): ('', 'night'), (5, 10): ('', ''), (5, 18): ('supper', 'supper'),
                 (5, 21): ('supper', 'supper'), (5, 22.5): ('', 'night')}
        for (days, hour), want in parts.items():
            f = self.stage(days, hour)
            pair = [f.bay_pair[k] for k in (bay_data.AUNT, bay_data.MAN)]
            self.assertEqual(want, tuple(w.part for w in pair), (days, hour))
            for who in pair:
                x, y = who.goal
                self.assertIn(rows[y][x], PASSABLE)
                self.assertNotIn(tuple(who.goal), (*TABLE, *SEATS))
        self.assertEqual('', self.stage(5, 18, '小雨').bay_pair[bay_data.AUNT].part)

    def test_they_walk_to_supper_round_the_houses(self):
        f = self.stage(5, 16.99)
        self.run_for(.1)
        f.life.offset += life_hour()*.02
        for _ in range(1200):
            f.tick(.05)
            for who in f.bay_pair.values():
                self.assertTrue(clear(who.pos, BAY), who.pos)
        for key, at in {bay_data.AUNT: (59, 36), bay_data.MAN: (59, 38)}.items():
            who = f.bay_pair[key]
            self.assertEqual(('supper', list(center(*at))), (who.part, list(who.pos)))

    def test_the_old_boatman_comes_to_the_table_once_an_evening(self):
        for hour, part, at in ((17.2, '', (49, 34)), (18.5, 'visit', (61, 37)), (19.5, '', (49, 34)), (22, '', (49, 34))):
            who = self.stage(5, hour).bay_pair[bay_data.ELDER]
            self.assertEqual((part, at), (who.part, tuple(who.goal)), hour)
            self.assertIn(MAPS[BAY]['rows'][at[1]][at[0]], PASSABLE)
        self.assertEqual('', self.stage(5, 18.5, '小雨').bay_pair[bay_data.ELDER].part)
        self.assertEqual('', self.stage(1, 18.5).bay_pair[bay_data.ELDER].part)
        self.stage(5, 18.5)
        self.assertIn('咸淡', self.open(0, bay_data.ELDER)['text'])

    def test_after_a_restart_they_are_where_they_should_be(self):
        """In the middle of supper, not on their way from the wreck."""
        self.stage(5, 18)
        self.run_for(1)
        self.f = self.restore()
        self.f.offline[:] = [False, False]
        self.f.tick(.05)
        self.assertEqual([list(center(*at)) for at in SEATS], [list(w.pos) for w in self.f.bay_folk])

    def test_nobody_jumps_when_the_beam_stops(self):
        self.enter(0)
        self.run_for(.2)
        f = self.f
        f.flags.update(dict.fromkeys(SITES, 'x'))
        before = {k: list(w.pos) for k, w in f.bay_pair.items()}
        for _ in range(400):
            f.tick(.05)
            for k, who in f.bay_pair.items():
                self.assertLessEqual(dist(who.pos, before[k]), PACE*.05+.01, k)
                before[k] = list(who.pos)
        self.assertEqual({k: list(center(*at)) for k, at in bay_data.HIDE.items()}, {k: before[k] for k in bay_data.HIDE})

    def test_the_night_watch_does_not_repeat_itself(self):
        self.stage(5, 22)
        self.open(0, bay_data.MAN)
        first = self.lines(0)
        self.f.act(0, 'dismiss', None)
        self.open(0, bay_data.MAN)
        self.assertNotEqual(first, self.lines(0))


def life_hour():
    from activities.life import HOUR
    return HOUR
