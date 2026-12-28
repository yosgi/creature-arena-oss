"""The creatures of Starfall Lake on their ways (stories/lake_walks.py): Suicune comes over the water and
goes, Ampharos runs to them and walks home, Lapras swims out and back. Nobody jumps, nobody walks through
anybody, and nobody comes or goes before the eyes of a trainer."""
import json
import subprocess
import unittest
from math import dist
from pathlib import Path
from tempfile import TemporaryDirectory

import lake_steps
from rooms.session import Adventure
from stories.lake_data import DRAGON_SPOTS, FRONT, HER_BANK, LAKE, NET_CELL, NET_SPOT, TRAIL, WATCH, WATER
from stories.lake_stage import (AFTER, AFTERMATH, ASKED, CAME, FIRST, HEAR, HEARD, HOME, KNOT, LEFT, NEARED, NET, OFF,
                                POCKET, SEEN, SWUM, TOLD)
from stories.lake_walks import APART, DRAGON, HIGH, LAPRAS, SUICUNE, WIDE, along
from test_saves import restored, room
from world.regions import MAPS, Z, cell, center, clear

STEPS = (.075, 1/30, .025)
MET = {SEEN: '1', FIRST: '1'}
FREE = {**MET, **dict.fromkeys(AFTER, '1'), HEARD: '1', CAME: 'gone', KNOT[0]: '1', KNOT[1]: '1'}


def ready(f, at=FRONT, seats=(0, 1), **flags):
    f.tide_story['active'] = True
    f.sky, f.start_weather, f.grace = '晴', lambda: None, [1e9, 1e9]
    f.flags.update(flags)
    lake_steps.put(f, seats, at)
    f.tick(.001)  # the picture of the map opens
    f.panel, f.listen, f.unseen = [None, None], [None, None], [0, 0]
    f.lake_scene, f.lake_go = None, [None, None]
    f.lake_walks.clear()
    lake_steps.put(f, seats, at)
    return f


def field(at=FRONT, solo=False, **flags):
    game = Adventure()
    game.solo = solo
    game.open_picker()
    game.choose(0, [0])
    if not solo:
        game.choose(1, [1])
    for i in (0, 1):
        game.field.act(i, 'dismiss', None)
    return ready(game.field, at, **flags)


def speed_of(f, who):
    return f.lake_walks.get(who, dict(speed=60))['speed']


class Words(unittest.TestCase):
    def test_the_welcome_tells_of_rain_only_while_it_rains(self):
        f = field(NET_SPOT, **FREE, **{LAPRAS: 'yes'})
        for sky in ('晴', '小雨'):
            f.sky = sky
            told = str(f.lake_point(0, 'lake_welcome', 'x'))
            self.assertEqual(sky == '小雨', '雨点' in told, sky)

    def test_an_open_page_alone_keeps_no_button_back(self):
        f = field(NET_SPOT, **FREE, **{LAPRAS: 'yes'})
        f.tide_open(0, 'lake_welcome')
        self.assertFalse(f.lake_leads(0))
        f = field(FRONT, **MET)
        self.assertTrue(f.lake_leads(0))  # between the talks after the fight


class Walks(unittest.TestCase):
    def watch(self, f, done, step=.075, limit=40, read=True):
        """Let time pass and look at every step of everybody. Returns the points of each creature."""
        ways, end, fast = {}, f.now+limit, {}
        was = {who: f.lake_place_of(who) for who in (SUICUNE, DRAGON, LAPRAS)}
        while not done():
            self.assertLess(f.now, end, ('never happened', f.lake_scene, f.panel, sorted(f.flags)))
            fast = {who: walk['speed'] for who, walk in f.lake_walks.items()}
            f.tick(step)
            f.sky = '晴'
            for who, old in was.items():
                at = f.lake_place_of(who)
                if at and old:
                    # The last step of a walk may be the one with which it is over.
                    speed = f.lake_walks.get(who, dict(speed=fast.get(who, 0)))['speed']
                    self.assertLessEqual(dist(at, old), speed*step+1.5, (who, old, at))
                elif at or old:
                    if who == SUICUNE and at:
                        self.assertEqual(center(*TRAIL[0]), at)  # out of the mist of its island
                    else:
                        # Out of every picture, or one step before that.
                        (x, y), near = at or old, (speed_of(f, who)*step)/24+.2
                        self.assertTrue(all(abs(p['pos'][0]-x) > (WIDE-near)*24 or abs(p['pos'][1]-y) > (HIGH-near)*24
                                            for i, p in enumerate(f.players)
                                            if p['region'] == LAKE and not f.offline[i]), (who, at, old))
                if at:
                    ways.setdefault(who, []).append(at)
                was[who] = at
            if read and any(f.panel):
                lake_steps.close(f)
        return ways

    def test_suicune_walks_over_open_water_and_stops_before_them(self):
        for solo in (False, True):
            for step in STEPS:
                with self.subTest(step, solo=solo):
                    f = field((18, 23), solo)
                    way = self.watch(f, lambda: SEEN in f.flags, step, read=False)[SUICUNE]
                    self.assertEqual(center(*WATER), way[-1])
                    self.assertEqual(FIRST, f.panel[0][0])
                    self.assertEqual([center(*c) for c in WATCH], [p['pos'] for p in f.players])
                    rows = MAPS[LAKE]['rows']
                    for at in way:
                        x, y = cell(at)
                        self.assertTrue(rows[y][x] == '~' or 27 <= x <= 36 and 10 <= y <= 16, (x, y, rows[y][x]))

    def after(self, f, step=.075, until=HOME, limit=70):
        return self.watch(f, lambda: until in f.flags, step, limit)

    def test_ampharos_comes_and_suicune_goes(self):
        for photo in (True, False):
            for solo in (False, True):
                for step in STEPS:
                    with self.subTest(step, solo=solo, photo=photo):
                        f = field(solo=solo, **MET, **({'tide_photo': '1'} if photo else {}))
                        ways = self.after(f, step, LEFT)
                        dragon, stands = ways[DRAGON], [center(*c) for c in DRAGON_SPOTS]
                        self.assertIn(dragon[-1], stands)
                        self.assertGreater(dist(dragon[0], dragon[-1]), 19*24*.7)
                        self.assertLess(ways[SUICUNE][-1][1], ways[SUICUNE][0][1]-20)  # already on its way
                        self.after(f, step, NEARED)
                        closer = f.lake_place_of(DRAGON)
                        self.assertEqual(24 if photo else 0, round(dist(closer, dragon[-1])))
                        self.after(f, step, OFF)
                        self.assertNotIn(HOME, f.flags)
                        # They stay: it walks on until it is out of their picture.
                        self.after(f, step)
                        self.assertTrue(f.lake_unseen(f.lake_dragon))
                        self.assertIsNone(f.lake_place_of(DRAGON))
                        self.assertEqual(center(*TRAIL[0]), f.lake_place_of(SUICUNE))  # seen on its island from afar
                        self.assertIn(HEARD, f.flags)

    def test_the_talks_come_in_the_order_of_the_script(self):
        f, heard = field(**MET, tide_photo='1'), []
        end = f.now+60
        while HEARD not in f.flags or any(f.panel):
            self.assertLess(f.now, end)
            f.tick(.075)
            for page in f.panel:
                if page and page[0] not in heard:
                    heard.append(page[0])
            if all(f.panel):
                lake_steps.close(f)
        self.assertEqual([AFTERMATH, POCKET, HEAR], heard)

    def test_ampharos_walks_through_nobody(self):
        """They stand in its way, before it comes and while it goes."""
        for hour in (12, 18):  # by day, and while Auntie Sedge mends the boardwalk at its place
            f = field(**MET)
            f.life.offset += (hour-f.life.hour(f.now)) % 24*3600/60 if hour == 12 else 0
            self.after(f, until=OFF)
            for i in (0, 1):
                f.players[i]['pos'] = center(20, 23+i)
            near, end = 1e9, f.now+90
            while HOME not in f.flags and f.now < end:
                f.tick(.075)
                lake_steps.close(f)
                at = f.lake_place_of(DRAGON)
                if at:
                    near = min(near, *(dist(at, p['pos']) for p in f.players))
                    self.assertTrue(clear(at, LAKE), at)
            self.assertIn(HOME, f.flags)
            self.assertGreaterEqual(near, APART-4)

    def test_lapras_swims_out_and_comes_back(self):
        for solo in (False, True):
            for step in STEPS:
                with self.subTest(step, solo=solo):
                    f = field(NET_SPOT, solo, **{k: v for k, v in FREE.items() if k not in KNOT[1:]}, **{KNOT[1]: '1'})
                    way = self.watch(f, lambda: SWUM in f.flags, step)[LAPRAS]
                    self.assertEqual(center(*NET_CELL), way[0])
                    self.assertLess(min(y for _, y in way), center(*NET_CELL)[1]-48)  # two lengths
                    self.assertEqual(center(*HER_BANK), way[-1])
                    # And she stays there while they are near.
                    for _ in range(40):
                        f.tick(step)
                    self.assertEqual(center(*HER_BANK), f.lake_place_of(LAPRAS))
                    lake_steps.put(f, (0, 1), (5, 24))
                    f.tick(step)
                    self.assertIsNone(f.lake_place_of(LAPRAS))

    def test_a_friend_elsewhere_or_in_a_battle_or_offline(self):
        f = field(**MET)
        f.players[1].update(region=Z('ranch'), pos=center(20, 20))
        self.after(f)
        f = field(**MET)
        f.players[1]['pos'] = center(40, 40)  # far away on the same map: goes on with what they do
        self.watch(f, lambda: f.lake_scene and f.lake_scene['kind'] == 'part')
        self.assertEqual([0], f.lake_scene['seats'])
        self.assertFalse(f.held(1))
        self.after(f)
        f = field(**MET)
        f.offline[1] = True
        self.after(f)
        f = field(**MET)
        f.players[1]['battling'] = True
        f.pressed_at[1] = f.now
        for _ in range(40):
            f.tick(.075)
        self.assertIsNone(f.lake_scene)  # the friend beside them is waited for
        f.players[1]['battling'] = False
        self.after(f)

    def test_nobody_waits_forever_for_a_trainer_who_has_left_the_room(self):
        f = field(**MET)
        f.players[1]['battling'] = True
        f.pressed_at[1] = -1e9
        self.watch(f, lambda: f.lake_scene)

    def test_whoever_goes_on_at_once_misses_it_and_nothing_hangs(self):
        f = field(NET_SPOT, **MET)
        self.watch(f, lambda: HEARD in f.flags, limit=5)
        self.assertIn(HOME, f.flags)

    def test_a_scene_that_nobody_sees_begins_again(self):
        for flags, kind, who in (({}, 'come', SUICUNE), (MET, 'part', DRAGON)):
            f = field(**flags)
            self.watch(f, lambda: f.lake_scene and f.lake_scene['kind'] == kind)
            for _ in range(20):
                f.tick(.075)
            f.unseen = [f.now+5, f.now+5]  # both pages load again
            f.tick(.075)
            self.assertIsNone(f.lake_scene)
            f.unseen = [0, 0]
            lake_steps.wait(f, lambda: f.lake_scene and f.lake_scene['kind'] == kind)

    def test_nothing_is_offered_while_a_scene_leads_them(self):
        f = field()
        self.watch(f, lambda: f.lake_scene)
        self.assertEqual([0, 1], f.lake_stage_view()['held'])
        for i in (0, 1):
            self.assertIsNone(f.life.cast_view(f, i))

    def test_a_restart_in_every_phase(self):
        """The room is saved and started again: the story goes on from there and comes to its end."""
        phases = (
            ({}, lambda f: f.lake_scene, SEEN), ({SEEN: '1'}, lambda f: True, None),
            (MET, lambda f: f.lake_scene, HOME), (MET, lambda f: LEFT in f.flags, HOME),
            (MET, lambda f: TOLD in f.flags, HOME), (MET, lambda f: f.lake_scene and f.lake_scene['kind'] == 'near', HOME),
            (MET, lambda f: NEARED in f.flags, HOME), (MET, lambda f: OFF in f.flags, HOME),
            (MET, lambda f: HEARD in f.flags, HOME),
            (FREE, lambda f: f.lake_scene, ASKED), (FREE, lambda f: f.lake_scene and f.lake_scene['kind'] == 'swim', ASKED),
            (FREE, lambda f: SWUM in f.flags, ASKED))
        for solo in (False, True):
            for n, (flags, stop, end) in enumerate(phases):
                with self.subTest(n, solo=solo), TemporaryDirectory() as folder:
                    r = room(folder)
                    r.game.solo = r.game.field.solo = solo
                    f = ready(r.game.field, NET_SPOT if flags is FREE else FRONT, **flags)
                    self.watch(f, lambda: stop(f))
                    before = {who: f.lake_place_of(who) for who in (DRAGON,)}
                    r.save()
                    f = restored(r.path).game.field
                    f.sky, f.start_weather, f.grace = '晴', lambda: None, [1e9, 1e9]
                    f.offline = [False, False]
                    f.unseen = [0, 0]
                    if before[DRAGON] and LEFT in f.flags and not (n == 5):
                        self.assertLess(dist(before[DRAGON], f.lake_place_of(DRAGON)), 12)
                    if end is None:
                        self.assertEqual(center(*WATER), f.lake_place_of(SUICUNE))
                    else:
                        self.watch(f, lambda: end in f.flags, limit=90)

    def test_the_page_and_the_server_agree_on_the_way(self):
        url = (Path(__file__).parents[1]/'web/maps/starfall_lake_story.js').as_uri()
        path = [center(*c) for c in TRAIL]
        out = subprocess.run(['node', '--input-type=module', '-e', f'const {{along}} = await import({json.dumps(url)})\n'
                              f'console.log(JSON.stringify([0,.5,1.3,2,4,9].map(s => along({json.dumps(path)}, s, 100))))'],
                             capture_output=True, text=True, timeout=30)
        self.assertEqual('', out.stderr)
        for seconds, (x, y, face, moving) in zip((0, .5, 1.3, 2, 4, 9), json.loads(out.stdout)):
            at, look, goes = along(path, seconds, 100)
            self.assertAlmostEqual(0, dist(at, (x, y)), 3)
            if goes:
                self.assertEqual((look, goes), (face, moving))


if __name__ == '__main__':
    unittest.main()
