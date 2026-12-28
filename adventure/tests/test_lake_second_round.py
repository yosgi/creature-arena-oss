"""What two more players met at Starfall Lake: Suicune twice, no button at its feet, two answers for one question,
and a jump that is hard to find (stories/lake.py, lake_carp.py, little_one.py)."""
import unittest

import lake_steps
from battle.encounter import member
from stories.lake import LAPRAS, LEGEND, SHORE
from stories.lake_carp import AT, DEEP, NORTH, SOUTH, times
from field.staging import fits
from stories.lake_data import FRONT, ISLE, LAKE, NET_SPOT
from stories.lake_stage import AFTER, AFTERMATH, ASKED, CAME, FIRST, FREED, GIVEN_UP, HEARD, KNOT, NET, RESCUE, SEEN, SWUM, WELCOME
from test_lake_apart import leads_a_carp
from test_lake_walks import field
from world.regions import LAKE_ISLAND_CELLS, LAKE_SHORE, MAPS, TILE, center, clear

STEP = .075
HEARD_IT = {SEEN: '1', FIRST: '1', **dict.fromkeys(AFTER, '1'), HEARD: '1'}
FREE = {**HEARD_IT, CAME: 'gone', **dict.fromkeys(KNOT, '1'), NET: '1', 'spring': '1', 'lake_freed': '1', SWUM: '1'}
SAFE = {**FREE, ASKED: '1', LAPRAS: '1'}


def run_for(f, seconds, sky=None):
    end = f.now+seconds
    while f.now < end:
        if sky:
            f.sky = sky
        f.tick(STEP)


def spot(f, i, key):
    return next((s for s in f.trip_view(i)['spots'] if s['id'] == key), None)


class Suicune(unittest.TestCase):
    def test_the_island_is_quiet_once_it_goes_with_them(self):
        for sky in ('晴', '小雨', '雷雨'):
            for solo in (False, True):
                f = field(ISLE, solo, **SAFE)
                f.sky = sky
                self.assertIsNotNone(spot(f, 0, LEGEND))
                f.add_mon(0, dict(member(LEGEND, 10, LAKE), bond=LEGEND), source='befriend')
                f.sky = sky
                self.assertIsNone(spot(f, 0, LEGEND), (sky, solo))
                self.assertNotIn(center(*ISLE), f.lake_stand(LAKE))
                self.assertNotEqual(LEGEND, (f.goal(0) or {}).get('id'))

    def test_a_friend_who_was_reading_there_hears_nothing_false(self):
        f = field((32, 14), **SAFE)
        f.sky = '晴'
        f.seen[0][LEGEND] = '胜利'
        f.open_talk(0, LEGEND)
        f.add_mon(1, dict(member(LEGEND, 10, LAKE), bond=LEGEND), source='befriend')
        f.tick(STEP)
        self.assertIsNone(f.panel[0])
        self.assertFalse(any('离开了湖心' in str(n) for n in f.notices))

    def test_it_answers_at_its_feet_from_every_side(self):
        for at in LAKE_ISLAND_CELLS:
            if max(abs(at[0]-ISLE[0]), abs(at[1]-ISLE[1])) > 1 or at == ISLE:
                continue
            for face in (0, 2, 4, 6):
                f = field(at, **SAFE)
                f.players[0]['face'] = face
                shown = spot(f, 0, LEGEND)
                self.assertGreater(shown['reach']-2, 1.5*TILE)
                f.act(0, 'site', LEGEND)
                self.assertEqual(LEGEND, (f.panel[0] or [None])[0], (at, face))

    def test_nobody_stands_inside_it(self):
        f = field((32, 14), **SAFE)
        self.assertIn(center(*ISLE), f.lake_stand(LAKE))
        self.assertFalse(clear(center(*ISLE), LAKE, f.walls(0, LAKE)))

    def test_it_does_not_tell_everything_again_after_a_lost_battle(self):
        f = field((32, 14), **SAFE)
        f.offline[1] = True
        f.join_team(0, LAPRAS)  # else a boat takes them ashore
        f.act(0, 'site', LEGEND)
        page = f.actions(0)
        self.assertIn('泉水又流了', page['text'])
        f.at_end[0] = (page['ticket'], f.tells_long(page['ticket']))
        f.act(0, 'dismiss', page['ticket'])
        run_for(f, .3)
        f.act(0, 'site', LEGEND)
        self.assertNotIn('泉水又流了', f.actions(0)['text'])
        self.assertTrue(f.actions(0)['buttons'])


class LaprasJoins(unittest.TestCase):
    def test_one_answer_for_both(self):
        """Both press at once: one of them read that today is not the day, and then they rode."""
        for sky in ('晴', '小雨'):
            for both in (False, True):
                f = field(LAKE_SHORE, **FREE)
                f.sky = sky
                f.open_talk(0, RESCUE)
                f.join_in(1, 0)
                page = f.actions(0)
                f.act(0, 'resolve', [page['ticket'], 'join'])
                if both:
                    f.act(1, 'resolve', [page['ticket'], 'join'])
                self.assertEqual([1, 1], [sum(m.get('bond') == LAPRAS for m in b) for b in f.books])
                # One still reads how she comes along, the other presses once more.
                f.panel, f.listen, f.words, f.unread = [(WELCOME, 999), None], [None, None], [[], []], [[], []]
                f.sky = sky
                f.act(1, 'site', SHORE)
                self.assertEqual(SHORE, f.panel[1][0])
                page = f.actions(1)
                self.assertNotIn('今天', page['text'])
                self.assertFalse(page['buttons'])

    def test_the_invitation_works_from_as_far_as_the_page_opens(self):
        f = field((27, 37), **FREE)
        f.lake_cove = True
        f.players[0]['pos'] = center(27, 38)
        self.assertIsNotNone(spot(f, 0, SHORE))
        f.act(0, 'site', SHORE)
        page = f.actions(0)
        self.assertIn('join', dict(page['buttons']))
        f.act(0, 'resolve', [page['ticket'], 'join'])
        self.assertIn(LAPRAS, f.flags)


class TheJump(unittest.TestCase):
    def ready(self, at=AT, solo=False):
        f = field(at, solo, **SAFE)
        leads_a_carp(f)
        for _ in range(130):
            f.sky = '晴'
            f.tick(STEP)
            lake_steps.close(f)
        return f

    def test_the_mark_over_its_head_comes_with_a_button(self):
        """It noticed the water where nothing could be done, and one step aside the key was for riding."""
        f = self.ready()
        both = seen = 0
        rows = MAPS[LAKE]['rows']
        for x in range(28, 48):
            for y in range(17, 29):
                if not clear(center(x, y), LAKE, f.walls(0, LAKE)) or rows[y][x] == '~':
                    continue
                f.players[0]['pos'] = center(x, y)
                f.sky = '晴'
                f.egg_look_around()
                mark, shown = f.egg_hint[0] is not None, spot(f, 0, DEEP)
                self.assertEqual(mark, bool(shown), (x, y))
                both += mark
                if shown:
                    self.assertEqual('让它下水', shown['verb'])
                    who = min(((w['pos'][0]-center(x, y)[0])**2+(w['pos'][1]-center(x, y)[1])**2)**.5 for w in f.lake_folk.values())
                    self.assertEqual(who >= 40, bool(shown.get('first')), (x, y))
                    seen += 1
        self.assertGreater(seen, 25)

    def test_it_begins_where_the_button_is(self):
        for at in ((33, 22), (36, 25), (43, 22)):
            f = self.ready(at)
            f.players[0]['pos'] = center(*at)
            f.act(0, 'site', DEEP)
            self.assertTrue(f.egg_scene, at)
            self.assertEqual(center(*at), f.players[0]['pos'])
            self.assertIsNone(spot(f, 0, DEEP))

    def test_nobody_else_is_offered_it(self):
        f = self.ready()
        f.lake_visit = f.egg_morning()
        self.assertIsNone(spot(f, 0, DEEP))
        f.act(0, 'site', DEEP)
        self.assertIsNone(f.panel[0])

    def test_the_way_of_the_jump_is_over_water(self):
        rows = MAPS[LAKE]['rows']
        x, y = SOUTH
        for n in (1, 2):
            for k in range(35):
                self.assertEqual('~', rows[int(y+.5)][int(x+.5+k/24)])
        self.assertEqual('~', rows[NORTH[1]][NORTH[0]])
        self.assertEqual(5, len(times(1)))


class Together(unittest.TestCase):
    """The friend is far away, still looks at a result, or has a menu open when an important talk begins."""
    SCENES = (('part', FRONT, (45, 25), {SEEN: '1', FIRST: '1'}, AFTERMATH),
              ('men', NET_SPOT, (8, 24), HEARD_IT, GIVEN_UP),
              ('free', NET_SPOT, (8, 24), {**HEARD_IT, CAME: 'gone', **dict.fromkeys(KNOT, '1')}, FREED),
              ('swim', NET_SPOT, (8, 24), {k: v for k, v in FREE.items() if k != SWUM}, RESCUE))

    def play(self, near, there, away, flags, key, how):
        f = field(there, **flags)
        f.players[1-near]['pos'] = center(*(away if how == 'far' else (there[0]+2, there[1])))
        f.lake_cove = NET in flags
        busy = 1-near
        if key == AFTERMATH:
            f.lake_first = False
        if how == 'result':
            f.results[busy] = dict(id='r', outcome='A')
        if how == 'menu':
            f.menus[busy] = f.now
        if key == GIVEN_UP:
            f.flags[CAME], f.lake_scene, f.lake_go = 'beaten', None, [None, None]
            f.pressed_at[:] = [f.now, f.now]
            f.tide_open(near, GIVEN_UP)
        end, waited = f.now+60, 0
        while not (f.panel[near] and f.panel[near][0] == key):
            self.assertLess(f.now, end, (key, how, near, f.panel, f.lake_scene))
            for i in (0, 1):
                f.pressed_at[i] = f.now
                if f.panel[i] and f.panel[i][0] != key:
                    f.act(i, 'dismiss', f.panel[i][1])
            if how == 'menu' and waited < 5:
                f.menus[busy] = f.now
            if how != 'far' and waited < 5:
                self.assertIsNone(f.panel[near] and f.panel[near][0] == key or None, 'it did not wait')
            if how == 'result' and waited >= 5:
                f.results[busy] = None
            f.tick(STEP)
            waited += STEP
        for _ in range(4):
            f.tick(STEP)
        return f

    def test_both_read_it_beside_whom_it_is_about(self):
        for name, there, away, flags, key in self.SCENES:
            for how in ('far', 'result', 'menu'):
                for near in (0, 1):
                    with self.subTest(name, how=how, near=near):
                        f = self.play(near, there, away, flags, key, how)
                        self.assertEqual([key, key], [p and p[0] for p in f.panel])
                        boxes = f.lake_cast(near, key)
                        self.assertTrue(boxes)
                        self.assertTrue(fits([*boxes, *map(f.hero_box, (0, 1))]), [p['pos'] for p in f.players])
                        words = f.actions(near)
                        self.assertEqual(words['text'], f.actions(1-near)['text'])
                        # Both are there, so both speak.
                        self.assertTrue(f.lake_together(near, key))

    def test_the_welcome_is_read_where_they_asked_her(self):
        """While the card was on the screen Lapras had swum to the landing, and both were fetched there."""
        for near in (0, 1):
            f = self.play(near, NET_SPOT, (8, 24), {k: v for k, v in FREE.items() if k != SWUM}, RESCUE, 'far')
            before = [list(p['pos']) for p in f.players]
            f.act(near, 'resolve', [f.actions(near)['ticket'], 'join'])
            end = f.now+30
            while not all(p and p[0] == WELCOME for p in f.panel):
                self.assertLess(f.now, end, f.panel)
                f.pressed_at[:] = [f.now, f.now]
                f.tick(STEP)
                self.assertTrue(f.lake_cove)
            run_for(f, .3)
            self.assertEqual(before, [p['pos'] for p in f.players])
            self.assertTrue(spot(f, 0, SHORE)['cove'])

    def test_whoever_hears_of_her_later_stays_where_they_are(self):
        f = field((8, 24), **SAFE)
        f.open_talk(1, WELCOME)
        run_for(f, .3)
        self.assertEqual(center(9, 24)[1], f.players[1]['pos'][1])
        self.assertFalse(f.lake_cast(1, WELCOME))

    def test_the_cast_is_named_only_while_it_is_there(self):
        f = field(NET_SPOT, **{**SAFE})
        for key in (AFTERMATH, GIVEN_UP, FREED, RESCUE):
            self.assertFalse(f.lake_cast(0, key), key)


if __name__ == '__main__':
    unittest.main()
