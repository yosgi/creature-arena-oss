"""What two players on one couch ran into between the first town and the lake: calling the friend, exits
that sent them back, answers and presses that got lost."""
import unittest
from math import dist
from types import SimpleNamespace

from battle.trials import Trial
from field.capture import BALL_RESTS
from field.roads import inward
from field.together import AFRESH, ASK_AGAIN, NEAR, SILENT
from field.walking import EXIT_CLEAR
from stories.registry import hooks  # noqa: F401  (loads the stories)
from test_battle_intro import WEB, node
from test_exits import LAKE, MEADOW, RANCH, game, gate
from test_mounts import put, run
from world.places import SPOTS
from world.regions import GATES, OUTDOORS, center, clear


class Calling(unittest.TestCase):
    def called(self):
        f, door = game(), gate(RANCH, LAKE)
        f.grace[:] = [1e9, 1e9]
        put(f, 0, RANCH, door['x']-4, door['y'])
        put(f, 1, RANCH, door['x']-30, door['y'])
        run(f, .1)
        run(f, 2, axis=(1, 0))
        f.act(0, 'axis', [0, 0])
        return f, door

    def says(self, f):
        return f.waiting_view(0)

    def test_who_calls_reads_when_the_next_press_takes_both(self):
        f, _ = self.called()
        self.assertIn('回应', self.says(f)['text'])
        self.assertIsNone(f.waiting_view(1))
        for _ in range(SILENT+1):  # the friend turns the pages of the menu all the time
            f.pressed_at[1] = f.now
            run(f, 1)
        self.assertTrue(self.says(f)['ready'])
        self.assertIn('再往前走', self.says(f)['text'])
        self.assertTrue(run(f, 4, axis=(1, 0), until=lambda: f.players[0]['region'] == LAKE))
        self.assertEqual([LAKE, LAKE], [p['region'] for p in f.players])
        self.assertIn('带着你来到了', f.notices[1][1])
        self.assertIsNone(self.says(f))

    def test_who_is_busy_is_not_taken_along_and_gets_the_whole_time_afterwards(self):
        f, door = self.called()
        free, f.busy = f.busy, lambda i, include_walk=True: i == 1  # reads, fishes, fights
        for _ in range(SILENT*2):
            f.pressed_at[1] = f.now
            run(f, 1)
        self.assertIn('还在忙', self.says(f)['text'])
        self.assertIsNone(f.leaving(0, LAKE, ('cross', 0, door)))
        f.busy = free
        f.pressed_at[1] = f.now
        run(f, .1)
        self.assertIn('出发', f.departing_view(1)['text'])
        self.assertNotIn('ready', self.says(f))
        self.assertIsNone(f.leaving(0, LAKE, ('cross', 0, door)))

    def test_a_friend_who_becomes_busy_after_the_whole_time_is_asked_anew(self):
        f, door = self.called()
        run(f, SILENT+1)
        self.assertTrue(self.says(f)['ready'])
        free, f.busy = f.busy, lambda i, include_walk=True: i == 1
        run(f, 2)
        f.busy, f.notices[1], f.pressed_at[1] = free, None, f.now
        run(f, .1)
        self.assertIn('出发', f.notices[1][1])
        self.assertIsNone(f.leaving(0, LAKE, ('cross', 0, door)))
        run(f, AFRESH-1)
        self.assertNotIn('ready', self.says(f))
        run(f, 1.5)
        self.assertTrue(self.says(f)['ready'])

    def test_a_friend_who_asks_to_wait_is_named_and_may_be_called_again(self):
        f, door = self.called()
        f.act(1, 'along', [f.departing_view(1)['ticket'], False])
        self.assertIn('说等一下', self.says(f)['text'])
        run(f, ASK_AGAIN)
        f.pressed_at[1] = f.now
        self.assertIn('可以再喊', self.says(f)['text'])
        run(f, 9)
        self.assertIsNone(self.says(f))  # read, and no longer in the way
        self.assertIsNone(f.leaving(0, LAKE, ('cross', 0, door)))
        run(f, SILENT-1)
        self.assertNotIn('ready', self.says(f))  # asked anew, with the whole time to answer
        run(f, 2)
        self.assertTrue(self.says(f)['ready'])


class Arriving(unittest.TestCase):
    def test_nobody_arrives_on_an_exit_and_a_nudge_leads_nowhere(self):
        """Every road of every map, whoever goes first, with the stick kept or a short push outwards."""
        tried = 0
        for z in range(OUTDOORS):
            for g in GATES[z]:
                to = g['to']
                if g['kind'] != 'gate' or to >= OUTDOORS:
                    continue
                for who in (0, 1):
                    f = game()
                    if {z, to} & set(f.roadworks):
                        continue
                    f.gate_open, f.road_blocked = lambda *a: True, lambda *a: False
                    f.grace[:] = [1e9, 1e9]
                    for i in (0, 1):
                        put(f, i, z, g['x'], g['y'])
                    f.cross(who, g)
                    self.assertEqual([to, to], [p['region'] for p in f.players])
                    for p in f.players:
                        near = min(dist(center(q['x'], q['y']), p['pos']) for q in GATES[to])
                        self.assertGreater(near, EXIT_CLEAR, (z, g['name'], who))
                        self.assertTrue(clear(p['pos'], to))
                    back = min((q for q in GATES[to] if q['kind'] == 'gate'),
                               key=lambda q: dist((q['x'], q['y']), g['landing']))
                    # whoever turns back at once still takes the other one along
                    for p in f.players:
                        self.assertLess(dist(center(back['x'], back['y']), p['pos']), NEAR-12, (z, g['name'], who))
                    out = [-n for n in inward(to, (back['x'], back['y']))]
                    if not any(out) or back['ferry']:
                        continue
                    tried += 1
                    run(f, 1.3)
                    f.panel = [None, None]
                    for i in (0, 1):
                        f.act(i, 'axis', out)
                        run(f, .15, i, axis=out)
                        f.act(i, 'axis', [0, 0])
                    run(f, .5)
                    self.assertEqual([to, to], [p['region'] for p in f.players], (z, g['name'], who))
        self.assertGreater(tried, 60)

    def test_the_friend_is_also_called_to_a_hidden_path(self):
        """Paths and shortcuts are no gates; the words for the caller know them too."""
        f = game()
        put(f, 0, RANCH, 20, 24)
        put(f, 1, RANCH, 50, 24)
        f.busy = lambda *a, **k: False
        self.assertIs(False, f.cross(0, dict(to=MEADOW, landing=(32, 24))))
        f.departing[0]['shown'] = SILENT
        self.assertIn('再按一次', f.waiting_view(0)['text'])
        f.cross(0, dict(to=MEADOW, landing=(32, 24)))
        self.assertEqual([MEADOW, MEADOW], [p['region'] for p in f.players])

    def test_the_stick_kept_on_arriving_never_leads_back(self):
        f, g = game(), gate(MEADOW, RANCH)
        f.gate_open, f.road_blocked, f.grace = lambda *a: True, lambda *a: False, [1e9, 1e9]
        for i in (0, 1):
            put(f, i, MEADOW, g['x'], g['y'])
        out = [-n for n in inward(RANCH, g['landing'])]
        for i in (0, 1):
            f.act(i, 'axis', out)
        f.cross(0, g)
        for _ in range(30):
            f.act(1, 'axis', out)
            run(f, .1, axis=out)
        self.assertEqual([RANCH, RANCH], [p['region'] for p in f.players])
        for i in (0, 1):
            f.act(i, 'axis', [0, 0])
        run(f, .1)
        f.players[0]['pos'] = center(g['landing'][0]-3*out[0], g['landing'][1]-3*out[1])
        self.assertTrue(run(f, 2, axis=out, until=lambda: f.players[0]['region'] == MEADOW))


class Presses(unittest.TestCase):
    def test_a_door_opens_with_the_first_press_from_every_side(self):
        """Pressed while still walking: the stick is let go, or kept, right after it."""
        n, door = next((n, g) for n, g in enumerate(GATES[RANCH]) if g['kind'] == 'door')
        for dx, dy in ((0, 1), (1, 1), (-1, 1), (1, 0), (-1, 0)):
            if not clear(center(door['x']+dx, door['y']+dy), RANCH):
                continue
            for then in ([0, 0], [0, -1]):
                f = game()
                f.grace[:] = [1e9, 1e9]
                put(f, 0, RANCH, door['x']+dx, door['y']+dy)
                put(f, 1, RANCH, door['x']+dx, door['y']+dy)
                f.act(0, 'axis', [0, -1])
                f.tick(.05)
                f.act(0, 'interact', n)
                self.assertTrue(run(f, 2, axis=then, until=lambda: f.players[0]['region'] == door['to']), (dx, dy, then))

    def test_opening_the_menu_stops_the_way_to_a_door(self):
        """The page says "stop" with a -1, which is not the stick being let go."""
        n, door = next((n, g) for n, g in enumerate(GATES[RANCH]) if g['kind'] == 'door')
        for value, inside in (([0, 0], True), ([0, 0, -1], False)):
            f = game()
            f.grace[:] = [1e9, 1e9]
            for i in (0, 1):
                put(f, i, RANCH, door['x'], door['y']+1)
            f.act(0, 'interact', n)
            f.tick(.05)
            pressed = f.pressed_at[0]
            f.act(0, 'axis', value)
            self.assertEqual(pressed, f.pressed_at[0])
            run(f, 2)
            self.assertEqual(inside, f.players[0]['region'] == door['to'])
        for name in ('field.js', 'field/mate.js', 'field/minimap.js', 'field/menu.js'):
            self.assertNotRegex((WEB/name).read_text(encoding='utf-8'), r"'axis', ?\[0, ?0\]")

    def test_what_opens_from_further_away_is_answered_from_there(self):
        """The flute in the grass opens at two cells and a half; the first press closed it without picking it up."""
        s = SPOTS['flute']
        for who in (0, 1):
            f = game()
            f.tide_story['active'] = True
            f.grace[:] = [1e9, 1e9]
            put(f, 0, MEADOW, s['x']-2, s['y'])
            put(f, 1, MEADOW, s['x']-1, s['y']+1)
            f.players[0]['pos'][0] -= 4  # 52 pixels
            f.inspect(0, 'flute')
            f.tick(.05)
            self.assertIsNotNone(f.panel[who])
            f.act(who, 'resolve', [f.panel[who][1], 'help'])
            self.assertIn('flute', f.flags)


class Telling(unittest.TestCase):
    def test_a_catch_is_told_once_the_ball_lies_still(self):
        f = game()
        put(f, 0, MEADOW, 20, 26)
        put(f, 1, MEADOW, 24, 26)
        z = f.players[0]['region']
        f.ensure_wild_day(z)
        m = next(iter(f.local[z].values()))
        x, y = f.players[0]['pos']
        m.update(pos=[x+30, y], down=f.now+20)
        f.life.bags[0]['balls'] = 5
        f.rng = SimpleNamespace(randrange=lambda *a: 0)
        f.notices = [None, None]
        f.try_wild(0, 'throw', m['id'])
        self.assertEqual('caught', f.events[0][1])
        self.assertIsNone(f.notices[1])
        f.now += BALL_RESTS-.1
        f.tick_caught()
        self.assertIsNone(f.notices[1])
        f.now += .2
        f.tick_caught()
        self.assertIn('收服了', f.notices[1][1])
        self.assertEqual([None, None], f.caught_news)

    def test_only_wild_ones_hide_in_the_grass(self):
        kinds = {}
        for key, s in SPOTS.items():
            if s['kind'] in ('gym', 'gym_staff', 'boss', 'legend', 'elite') and s.get('level'):
                f = game()
                trial = Trial(f, 0, s, False)
                kinds.setdefault(s['kind'], set()).add(trial.scene(0)['met'])
                trial.game.close()
        self.assertEqual({'gym': {'gym'}, 'gym_staff': {'person'}, 'boss': {'story'}, 'legend': {'story'},
                          'elite': {'story'}}, kinds)
        lines = node("const n={mine:'喵喵',foe:'可达鸭'};return ['duel','gym','person','story'].map(kind=>"
                     "Array.from({length:60},(_,k)=>m.introLine('f'+k,{...n,kind})))")
        for row in lines:
            self.assertGreaterEqual(len(set(row)), 3)
            self.assertNotRegex(''.join(row), '草丛|偷偷|undefined')

    def test_the_battle_keys_know_that_the_friend_fights(self):
        f = game()
        self.assertIsNone(f.mate_fight_view(0))
        f.mate_fights = lambda i: True
        f.wild_fight = lambda i: object()
        self.assertEqual('help', f.mate_fight_view(0))
        f.wild_fight = lambda i: None
        self.assertEqual('wait', f.mate_fight_view(0))


if __name__ == '__main__':
    unittest.main()
