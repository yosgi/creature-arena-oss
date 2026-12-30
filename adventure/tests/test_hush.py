"""No wild battle and no ball in the middle of a scene (stories/scenes.py), for every registered story
and egg, and a hook of a story that goes wrong never stops the room."""
import dataclasses
import json
import re
import subprocess
import unittest
from pathlib import Path
from random import Random
from unittest import mock

from activities import fishing
from activities.map_play import SPOTS as THINGS
from battle.encounter import member
from field.wild import Field
from sample_egg import SAMPLE
from test_meadow_story import clock
from stories import bay, eggs, registry, scenes
from stories.bay_data import DOWN
from stories.registry import EPISODES
from world.places import SPOTS
from world.regions import GATES, MAPS, OUTDOORS, center

WEB = Path(__file__).resolve().parents[1]/'web'
SHOWING = [e.name for e in EPISODES if e.playing]
EGGS = {**eggs.TABLE, SAMPLE.id: SAMPLE}
FAR = 20


class Case(unittest.TestCase):
    def setUp(self):
        self.f = f = Field([dict(partner=0), dict(partner=1)], False, seed=5)
        f.tide_story.update(active=True, met=True, heard=True, accepted=True, choice=['keep', 'keep'],
                            opening=[True, True], departure=[True, True])
        f.sky = '晴'
        f.wild.clear()
        for local in f.local:
            local.clear()
        self.enterContext(mock.patch.object(scenes, 'told', set()))

    def stand(self, i, z, x, y):
        self.f.players[i].update(region=z, pos=list(center(x, y)))
        self.f.ensure_wild_day(z)

    def far(self, i, z, x, y):
        """Stand on open ground far away from this cell."""
        rows = MAPS[z]['rows']
        self.stand(i, z, *next((u, v) for v in range(4, len(rows)-4) for u in range(4, len(rows[v])-6)
                               if set(rows[v][u:u+3]) <= set('.,') and max(abs(u-x), abs(v-y)) >= FAR))

    def wild(self, i):
        """A wild partner beside this trainer; both kinds of press are tried on it."""
        p = self.f.players[i]
        for m in list(self.f.local[p['region']].values()):
            self.f.take(m)
        return self.f.spawn(p['region'], [p['pos'][0]+20, p['pos'][1]], 'pidgey')

    def press(self, i, action):
        f, m = self.f, self.wild(i)
        f.cooldown[i], f.fights[i], f.results[i], f.panel[i], f.notices[i] = 0, None, None, None, None
        f.act(i, action, m['id'])
        return m

    def refused(self, i, words=None):
        f = self.f
        for action in ('challenge', 'throw'):
            bag = dict(f.life.bags[i])
            self.press(i, action)
            self.assertIsNone(f.fights[i])
            self.assertEqual(bag, f.life.bags[i])
            if words:
                self.assertEqual(words, str(f.notices[i][1]))
        self.assertTrue(f.trip_view(i)['hush'][i])

    def free(self, i):
        f = self.f
        self.assertFalse(f.trip_view(i)['hush'][i])
        self.press(i, 'challenge')
        self.assertTrue(f.fights[i])
        f.fights[i] = f.results[i] = None
        f.players[i]['battling'] = False

    def with_hooks(self, name, **hooks):
        rows = tuple(dataclasses.replace(e, **hooks) if e.name == name else e for e in EPISODES)
        return mock.patch.object(registry, 'EPISODES', rows)


class Hush(Case):
    # ---- Every registered story ----
    def test_there_are_stories_to_look_at(self):
        self.assertLessEqual({'bay', 'school', 'valley', 'eggs'}, set(SHOWING))

    def test_nothing_is_hushed_without_a_scene(self):
        for z in (0, 5):
            self.stand(0, z, 20, 20)
            self.assertEqual('', self.f.hushed(0))
        self.assertEqual(frozenset(), scenes.playing(self.f))
        self.assertFalse(scenes.showing(self.f))
        self.assertFalse(scenes.told)

    def test_every_story_can_answer_in_any_form(self):
        f, own = self.f, {e.name: scenes.own_regions(e) for e in EPISODES}
        for name in SHOWING:
            for answer, found in ((True, own[name]), ((3,), {3}), ([3, 4], {3, 4}), (3, own[name]), ('x', own[name]),
                                  (False, set()), (None, set()), ((), set())):
                with self.subTest(name, answer=answer), self.with_hooks(name, playing=lambda f, a=answer: a, hush=None):
                    scenes.told.clear()
                    logs = self.assertLogs(level='WARNING') if answer in (True, 3, 'x') else (
                        self.assertNoLogs(level='WARNING'))
                    with logs as seen:
                        for _ in range(3):
                            self.assertEqual(found, scenes.playing(f))
                    if seen:
                        self.assertEqual(1, len(seen.output))
                    self.assertEqual(bool(answer), scenes.showing(f))
                    for z in found:
                        f.players[0]['region'] = z
                        self.assertTrue(f.left_alone(0))
                        self.assertTrue(f.hushed(0))

    def test_a_failing_story_never_stops_the_room(self):
        def fail(*_):
            raise KeyError('oops')
        f = self.f
        self.stand(0, 5, 36, 27)  # not on a quiet cell, where nobody asks the stories
        self.assertFalse(f.left_alone(0))
        for name in {e.name for e in EPISODES if e.playing or e.hush}:
            with self.subTest(name), self.with_hooks(name, playing=fail, hush=fail):
                scenes.told.clear()
                with self.assertLogs(level='ERROR') as seen:
                    f.left_alone(0)
                    for _ in range(40):
                        self.wild(0)
                        f.tick(.05)
                        f.trip_view(0)
                self.assertEqual(2, len(seen.output))

    def test_a_running_scene_refuses_and_lets_go(self):
        f = self.f
        for name in SHOWING:
            for words in ('', '小声一点。'):
                with self.subTest(name, words=words):
                    on = [True]
                    hooks = dict(playing=lambda f: on[0] and (5,), hush=words and (lambda f, i: on[0] and words) or None)
                    self.stand(0, 5, 20, 20)
                    self.stand(1, 6, 40, 40)  # open ground on the ranch
                    with self.with_hooks(name, **hooks):
                        self.refused(0, words or scenes.HUSH)
                        if not words:
                            self.free(1)  # somewhere else
                        on[0] = False
                        self.free(0)

    # ---- The scenes themselves ----
    def test_school_and_valley_leave_a_far_friend_alone(self):
        f = self.f
        school, valley = 5, next(e for e in EPISODES if e.name == 'valley')
        self.stand(0, school, 20, 20)
        scene = dict(kind='theft', z=school, seat=0, hold=[], at=0)
        with mock.patch.object(f, 'school_scene', scene):
            self.stand(1, school, 24, 20)
            self.refused(0)
            self.refused(1)
            self.far(1, school, 20, 20)
            self.free(1)
        self.free(0)
        from stories.valley import VALLEY, VILLAGE
        a, b, c, d = VILLAGE['rect']
        with mock.patch.object(f, 'valley_parting', lambda: True):
            self.stand(0, VALLEY, (a+c)//2, (b+d)//2)
            self.stand(1, VALLEY, 2, 2)
            self.assertTrue(valley.hush(f, 0))
            self.assertFalse(valley.hush(f, 1))

    def test_every_egg(self):
        f = self.f
        for egg in EGGS.values():
            for take in egg.takes:
                with self.subTest(egg.id, take=take), mock.patch.dict(eggs.TABLE, {egg.id: egg}):
                    f.now += 1
                    form = next(form for form, name in egg.who.items() if name == take)
                    f.books[0][0].update(member(form, 5, egg.z), form=form)
                    f.party[0] = [0]
                    f.sync_lead(0)
                    if not f.egg_here(egg, 0, 0):  # some are only there for a part of the day
                        next(hour for hour in range(24) if clock(f, hour) or f.egg_here(egg, 0, 0))
                    self.stand(0, egg.z, *egg.at)
                    if egg.z < OUTDOORS:
                        self.far(1, egg.z, *egg.at)
                    f.panel, f.title_until = [None, None], [0, 0]
                    f.egg_begin(egg, take, 0, 0)
                    self.assertTrue(f.egg_scene)
                    if egg.z < OUTDOORS:
                        self.refused(0, egg.hush or scenes.HUSH)
                    else:  # nothing wild in a house
                        self.assertEqual(egg.hush or scenes.HUSH, str(f.hushed(0)))
                        self.assertTrue(f.trip_view(0)['hush'][0])
                    if egg.z < OUTDOORS:
                        self.free(1)
                    self.assertTrue(f.egg_scene)  # it went on through all of this
                    f.egg_return()
                    self.assertEqual('', f.hushed(0))
                    f.egg_scene = None
                    self.assertEqual('', f.hushed(0))

    def test_leaving_and_losing_the_connection_lets_go(self):
        f, egg = self.f, SAMPLE
        with mock.patch.dict(eggs.TABLE, {egg.id: egg}):
            for change in (lambda: f.players[0].update(region=0), lambda: f.offline.__setitem__(0, True)):
                f.offline[0] = False
                f.books[0][0].update(member('charmander', 5, egg.z), form='charmander')
                f.sync_lead(0)
                self.stand(0, egg.z, *egg.at)
                self.stand(1, 0, 20, 20)
                f.panel, f.title_until, f.words = [None, None], [0, 0], [[], []]
                f.egg_begin(egg, 'small', 0, 0)
                self.assertTrue(f.hushed(0))
                change()
                f.tick(.05)
                self.assertEqual('', f.hushed(0))
                f.egg_scene = None

    def test_the_egg_has_its_own_words(self):
        f, egg = self.f, dataclasses.replace(SAMPLE, hush='嘘，火刚点着。')
        with mock.patch.dict(eggs.TABLE, {egg.id: egg}):
            self.stand(0, egg.z, *egg.at)
            f.egg_begin(egg, 'small', 0, 0)
            self.refused(0, '嘘，火刚点着。')

    # ---- Things to do with the hands, and with each other ----
    def test_things_that_run_by_themselves(self):
        f = self.f
        key, s = next((k, s) for k, s in THINGS.items() if s['do'] == 'ring')
        self.stand(0, s['z'], *s['at'])
        self.stand(1, s['z'], 4, 4)
        f.play_at[key] = f.now
        self.refused(0)
        self.free(1)
        f.now += 3
        self.free(0)

    def test_a_meal_lasts_until_one_walks_away(self):
        f = self.f
        self.stand(0, 5, 20, 20)
        self.stand(1, 5, 21, 20)
        f.meal = dict(here=[True, True])
        self.assertTrue(f.hushed(0) and f.hushed(1))
        f.meal['here'][1] = False
        self.assertTrue(f.hushed(0))
        self.assertFalse(f.hushed(1))
        f.meal = None
        self.assertFalse(f.hushed(0))


class Actions(Case):
    """Every action a page can send, by each seat, in the middle of an easter egg."""
    SETS = (scenes.GOES_ON, scenes.WAITS, scenes.TALKS, scenes.PARTS)

    def known(self):
        """The actions named anywhere in the page or in the server."""
        names = set()
        for path in WEB.glob('**/*.js'):
            names |= set(a or b for a, b in re.findall(r"\bsend\('(\w+)'|\bsheetAction\('\w+','(\w+)'", path.read_text(encoding='utf-8')))
        for path in (WEB.parent/'server').glob('**/*.py'):
            text = path.read_text(encoding='utf-8')
            names |= set(re.findall(r"\baction (?:==|!=) '(\w+)'", text))
            for row in re.findall(r"\baction (?:not )?in \(([^()]*)\)", text):
                names |= set(re.findall(r"'(\w+)'", row))
        return names

    def test_every_action_has_been_decided_on(self):
        # Before the journey and in battles nothing of the map can be going on.
        # 'goal' becomes the action it stands for before anything is asked (Field.act), see below.
        # 'pass' is heard in a battle only; test_timing.py NoPress has it in scenes, talks and on the way.
        elsewhere = {'cancel', 'solo', 'card', 'next', 'pass', 'timing', 'load', 'mount', 'retreat', 'goal'}
        known = self.known()
        self.assertLessEqual({'throw', 'duel', 'reply', 'fish', 'town', 'bond', 'pledge'}, known)
        self.assertEqual(set(), known-elsewhere-set().union(*self.SETS))
        self.assertEqual(sum(map(len, self.SETS)), len(set().union(*self.SETS)), 'one place for each')

    VALUES = dict(
        reply=[None, True], bond=['five'], town=['join', 1], interact='pier', duel=None, fish=[1, 1],
        site='duel_spot', sign=1, search=None, rest=20, buy=['bread', 1])

    def egg(self, friend, seat=0):
        f = self.f
        f.panel, f.title_until, f.words, f.invite, f.offer = [None, None], [0, 0], [[], []], None, None
        f.fights, f.results = [None, None], [None, None]
        for n in (0, 1):
            f.books[n][0].update(member('charmander', 5, SAMPLE.z), form='charmander')
            f.party[n] = [0]
            f.sync_lead(n)
            f.players[n]['battling'] = False
        self.stand(seat, SAMPLE.z, *SAMPLE.at)
        if friend == 'near':
            self.stand(1-seat, SAMPLE.z, SAMPLE.at[0]+2, SAMPLE.at[1])
        else:
            self.far(1-seat, SAMPLE.z, *SAMPLE.at)
        f.egg_scene = None
        f.tick(.05)  # they have arrived: the name of the map, and news
        f.panel, f.title_until, f.words = [None, None], [0, 0], [[], []]
        f.egg_begin(SAMPLE, 'small', seat, seat)
        f.tick(.05)
        self.assertTrue(f.egg_scene)

    def on(self, ticks=3):
        """The scene is still going on a moment later, with everything else that happens in it."""
        f = self.f
        for _ in range(ticks):
            f.tick(.05)
        return bool(f.egg_scene and f.egg_scene['home'] is None)

    def test_the_key_in_a_doorway_leaves_any_scene(self):
        """In a doorway the page always sends the number of the door (nearby.js); leaving on purpose
        is never refused, whoever's scene it is."""
        f = self.f
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: SAMPLE}):
            for star in (0, 1):
                self.egg('near', star)
                for i in (0, 1):
                    self.assertTrue(f.hushed(i))
                    for door in range(len(GATES[SAMPLE.z])):
                        self.assertIs(scenes.GOES_ON, scenes.part(f, i, 'interact', door))
                        self.assertEqual('', scenes.refuses(f, i, 'interact', door))

    def test_no_press_of_anybody_ends_an_egg(self):
        f = self.f
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: SAMPLE}):
            for star in (0, 1):
                for friend in ('near', 'far'):
                    for i in (0, 1):
                        for action in sorted(set().union(*self.SETS)-{'lead', 'team', 'warp', 'fly', 'shortcut', 'axis', 'move'}):
                            with self.subTest(action, star=star, friend=friend, by=i):
                                self.egg(friend, star)
                                f.notices[i] = None
                                value = self.VALUES.get(action)
                                if action == 'interact' and friend == 'near':
                                    value = dict(talk=0)
                                if action in ('throw', 'challenge'):
                                    value = self.wild(i)['id']
                                    f.cooldown = [0, 0]
                                f.act(i, action, value)
                                said = f.notices[i] and str(f.notices[i][1])
                                self.assertTrue(self.on())
                                self.assertFalse(f.fights[star])
                                if i == star or friend == 'near':
                                    kinds = scenes.WAITS | scenes.TALKS | {'reply', 'bond', 'interact'}
                                    if i == star:
                                        kinds = kinds | {'town'}  # a game of the friend
                                    self.assertEqual(action in kinds, said == scenes.HUSH)
                                elif action in ('duel', 'reply', 'bond', 'rest'):
                                    self.assertEqual(scenes.BUSY, said)

    def test_the_button_of_the_journal_is_refused_like_what_it_stands_for(self):
        f = self.f
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: SAMPLE}):
            for way, refused in ((('site', 'duel_spot'), True), (('interact', dict(talk=0)), True),
                                 (('interact', 0), False)):
                with self.subTest(way):
                    self.egg('near')
                    f.notices[0] = None
                    with mock.patch.object(f, 'goal_way', return_value=way):
                        f.act(0, 'goal', None)
                    said = f.notices[0] and str(f.notices[0][1])
                    self.assertEqual(refused, said == scenes.HUSH)
                    if refused:
                        self.assertTrue(self.on())

    def test_a_talk_of_a_far_friend_stays_theirs(self):
        f = self.f
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: SAMPLE}):
            for walked in (False, True):
                with self.subTest(walked=walked):
                    self.egg('far')
                    f.heard.clear()
                    s = SPOTS['road']
                    self.stand(1, s['z'], s['x'], s['y'])
                    if walked:  # pressed before the scene, and there now
                        f.walk_to[1] = (list(f.players[1]['pos']), ('spot', 'road'))
                    else:
                        f.act(1, 'site', 'road')
                    self.assertTrue(self.on())
                    self.assertEqual('road', f.panel[1][0])
                    self.assertIsNone(f.panel[0])
            # Without a scene both hear it.
            f.egg_scene = None
            f.panel = [None, None]
            f.heard.clear()
            self.stand(0, s['z'], s['x']+3, s['y'])
            self.stand(1, s['z'], s['x'], s['y'])
            f.act(1, 'site', 'road')
            f.tick(.05)
            self.assertEqual(f.panel[1], f.panel[0])

    def test_news_waits_for_the_end_of_an_egg(self):
        f = self.f
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: SAMPLE}):
            self.egg('far')
            f.tell(1, (('旁白', '一句话。'),))
            self.assertTrue(self.on())
            self.assertIsNone(f.panel[0])
            self.assertTrue(f.panel[1])
            f.egg_scene = None
            f.tick(.05)
            self.assertTrue(f.panel[0])

    def test_reeling_in_goes_on_beside_a_scene(self):
        f = self.f
        kind = next(k for k, v in fishing.TABLE['reel'].items() if isinstance(v, dict))
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: SAMPLE}):
            for friend in ('near', 'far'):
                with self.subTest(friend):
                    self.egg(friend)
                    sim = fishing.Reel(Random(1), kind, False, f.now)
                    f.life.lines[1] = dict(id=7, z=SAMPLE.z, x=0, y=0, cast=f.now, nibbles=[], bite=f.now, end=f.now+99,
                                           bait=False, night=False, phase='fight', catch=('loot', 'coins', 1), sim=sim)
                    for _ in range(60):
                        if sim.result:
                            break
                        f.act(1, 'fish', [7, sim.turn, sim.key])
                        f.tick(.1)
                    self.assertEqual('win', sim.result)

    def test_what_has_begun_can_be_answered(self):
        # A scene of any story is around both; none of these may be refused.
        f = self.f
        with self.with_hooks('school', playing=lambda f: (5,), hush=None):
            self.stand(0, 5, 20, 20)
            self.stand(1, 5, 21, 20)
            for action, value in (
                    ('fish', [1, 1, 'a']), ('reel', None), ('reel', 'cut'), ('resolve', [1, 'coop']), ('dismiss', 1),
                    ('pledge', [1, 'sleep']), ('bye', None), ('gymReady', 'x'), ('reply', [1, False]),
                    ('bond', ['yes', 1]), ('bond', ['give', 1, 'bread', 1]), ('town', ['join', 1]), ('town', ['a']),
                    ('town', ['hit', 'left']), ('interact', dict(ride='off')), ('interact', dict(ride='swap'))):
                with self.subTest(action, value=value):
                    self.assertEqual('', scenes.refuses(f, 0, action, value))
            for action, value in (('bond', ['five']), ('interact', dict(ride='fish')), ('interact', 'pier'), ('interact', 'cast'),
                                  ('duel', None)):
                with self.subTest(action, value=value):
                    self.assertTrue(scenes.refuses(f, 0, action, value))

    def test_a_scene_on_another_map_leaves_the_egg_alone(self):
        f = self.f
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: SAMPLE}):
            for z, goes_on in ((SAMPLE.z+1, True), (SAMPLE.z, False)):
                self.egg('far')
                with self.with_hooks('school', playing=lambda f, z=z: (z,), hush=lambda f, i: False):
                    self.assertTrue(f.egg_stage())
                    self.assertEqual(goes_on, self.on())

    def test_a_bell_of_the_friend_holds_nobody_up(self):
        f = self.f
        key, s = next((k, s) for k, s in THINGS.items() if s['do'] == 'ring')
        self.stand(0, s['z'], *s['at'])
        self.stand(1, s['z'], s['at'][0]+4, s['at'][1])
        f.tick(.05)
        f.words, f.panel, f.title_until = [[], []], [None, None], [0, 0]
        f.play_use(0, key)
        self.assertTrue(f.hushed(0))
        self.assertEqual('', scenes.cuts(f, 1))
        self.assertEqual([True, False], f.trip_view(0)['hush'])
        self.assertEqual([False, False], f.trip_view(1)['hush'])
        self.assertEqual([1, 0], f.leaving(1, 0, None))
        f.act(1, 'duel', None)
        self.assertTrue(f.invite)

    def test_the_bay_waits_only_while_something_is_shown(self):
        f = self.f
        f.flags.update({bay.MET: '1', bay.GYARADOS: 'x', bay.DAY: '0', bay.RAIN: 'x'})
        self.assertEqual('rain', f.bay_phase())
        for i in (0, 1):
            self.stand(i, bay.BAY, 24, 20)
        self.assertTrue(f.left_alone(0))
        self.assertEqual('', f.hushed(0))
        f.panel[1], f.pressed_at[1] = (DOWN, 3), f.now
        self.assertTrue(f.hushed(0))
        f.players[0]['ride'] = dict(ph='ride')
        self.assertEqual('', f.hushed(0))
        f.bay_scene = dict(kind='rain', at=f.now, seats=[1])
        self.assertTrue(f.hushed(0))
        f.players[0].pop('ride')
        f.bay_scene = None
        f.now += 60  # the friend has put the controller down
        self.assertEqual('', f.hushed(0))

    def test_a_duel_waits_for_both(self):
        f = self.f
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: SAMPLE}):
            for i in (0, 1):  # the one in the scene, and the friend far away
                self.egg('far')
                f.act(i, 'duel', None)
                self.assertIsNone(f.invite)
                self.assertEqual(scenes.BUSY if i else scenes.HUSH, str(f.notices[i][1]))
                # Any other invitation that a friend sends from elsewhere waits as well.
                f.request(1, 'duel')
                self.assertIsNone(f.invite)
            f.egg_scene = None
            f.act(1, 'duel', None)
            self.assertTrue(f.invite)

    def test_an_open_invitation_waits(self):
        f = self.f
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: SAMPLE}):
            self.egg('far')
            f.invite = dict(host=1, id='duel', ticket=7, until=f.now+35, name='x', rival2=False, rival3=False)
            self.assertTrue(self.on())
            self.assertIsNone(f.trip_view(0)['invited'])
            f.act(0, 'reply', [7, True])
            self.assertTrue(f.invite)
            self.assertFalse(f.fights[0])
            f.invite['until'] = f.now+2  # its clock stands still, and there is time to answer afterwards
            for _ in range(50):
                f.now += 1
                f.tick_trip()
            f.egg_scene = None
            f.tick_trip()
            self.assertGreaterEqual(f.trip_view(0)['invited']['left'], 14)
            f.act(0, 'reply', [7, True])
            self.assertTrue(f.fights[0])

    def test_the_host_hears_that_an_invitation_lapsed(self):
        f = self.f
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: SAMPLE}):
            for seen in (True, False):
                with self.subTest(seen=seen):
                    self.egg('far')
                    if seen:
                        f.egg_scene = None
                    f.duel_cool = 0
                    f.notices = [None, None]
                    f.invite = dict(host=1, id='duel', ticket=7, until=f.now+35, name='x', rival2=False, rival3=False)
                    for n in range(130):
                        f.tick_invite()
                        if not f.invite:
                            break
                        f.now += 1
                    self.assertEqual(35 if seen else 120, n)
                    self.assertIn('没有回应' if seen else '还没忙完', str(f.notices[1][1]))
                    self.assertIsNone(f.notices[0])
                    self.assertEqual(seen, f.duel_cool > f.now)

    def test_ringing_a_bell_neither_hides_nor_prolongs_an_invitation(self):
        f = self.f
        key, s = next((k, s) for k, s in THINGS.items() if s['do'] == 'ring')
        for by in (0, 1):
            for every in (2, 6, 12):
                with self.subTest(by=by, every=every):
                    for i in (0, 1):
                        self.stand(i, s['z'], *s['at'])
                    start = f.now
                    f.invite = dict(host=1, id='duel', ticket=7, until=f.now+35, name='x', rival2=False, rival3=False)
                    while f.invite and f.now < start+200:
                        if int(f.now-start) % every == 0:
                            f.play_use(by, key)
                            self.assertTrue(f.hushed(0))
                        self.assertTrue(f.trip_view(0)['invited'])
                        f.now += 1
                        f.tick_invite()
                    self.assertEqual(35, round(f.now-start))
        f.play_use(0, key)
        f.invite = dict(host=1, id='duel', ticket=8, until=f.now+35, name='x', rival2=False, rival3=False)
        f.act(0, 'reply', [8, True])
        self.assertTrue(f.fights[0])

    def test_scenes_one_after_the_other_do_not_prolong_it_for_ever(self):
        f = self.f
        f.invite = dict(host=1, id='duel', ticket=7, until=f.now+35, name='x', rival2=False, rival3=False)
        start = f.now
        with mock.patch.object(f, 'in_scene', lambda i: int(f.now-start) % 10 < 5):
            while f.invite and f.now < start+900:
                f.now += .5
                f.tick_invite()
        self.assertIsNone(f.invite)
        self.assertLessEqual(f.now-start, 35+120+1)

    def test_an_invitation_ends_when_either_side_is_gone(self):
        f = self.f
        for gone in ([True, False], [False, True]):
            with self.subTest(gone=gone):
                f.notices, f.duel_cool = [None, None], 0
                f.invite = dict(host=1, id='duel', ticket=7, until=f.now+35, name='x', rival2=False, rival3=False)
                f.set_presence(gone)
                f.act(0, 'reply', [7, True])
                f.tick_invite()
                self.assertIsNone(f.invite)
                self.assertEqual(([None, None], [None, None], 0), (f.fights, f.notices, f.duel_cool))
                f.set_presence([False, False])

    def test_a_battle_page_beside_a_scene(self):
        f = self.f
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: SAMPLE}):
            for key, ways, ticket in (('road', ['fight'], 98), ('switchyard', ['coop'], 99)):
                with self.subTest(key):
                    self.egg('far')
                    s = SPOTS[key]
                    self.stand(1, s['z'], s['x'], s['y'])
                    egg = f.egg_scene
                    with mock.patch.object(egg['egg'].__class__, 'z', s['z']):
                        f.players[0]['region'] = s['z']
                        self.assertTrue(scenes.cuts(f, 1))
                        self.assertFalse(f.side_by_side(1, key))
                        f.panel[1] = (key, ticket)
                        shown = [cmd for cmd, _ in f.trip_view(1)['point']['buttons']]
                        self.assertEqual(ways, [cmd for cmd in shown if cmd in ('fight', 'coop')])
                        f.act(1, 'resolve', [ticket, 'coop'])
                        self.assertEqual((key, ticket), f.panel[1])
                        self.assertEqual(scenes.BUSY, str(f.notices[1][1]))
                        self.assertFalse(f.fights[1])
                        if 'fight' in ways:
                            f.act(1, 'resolve', [ticket, 'fight'])
                            self.assertTrue(f.fights[1])
                            self.assertIsNone(f.fights[0])

    def test_the_battle_of_a_far_friend_can_be_joined_afterwards(self):
        f = self.f
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: SAMPLE}):
            self.egg('far')
            m = self.wild(1)
            f.cooldown = [0, 0]
            f.act(1, 'challenge', m['id'])
            fight = f.fights[1]
            self.assertTrue(fight)
            f.players[0]['pos'], back = list(f.players[1]['pos']), f.players[0]['pos']
            f.egg_scene['cast']['partner']['pos'] = list(f.players[0]['pos'])
            offer = f.nearby_wild_fight(0)
            self.assertIs(fight, offer)
            f.act(0, 'joinWild', fight.game.id)
            self.assertIsNone(f.fights[0])
            f.egg_scene = None
            f.act(0, 'joinWild', fight.game.id)
            self.assertIs(fight, f.fights[0])

    def test_a_friend_does_not_take_the_star_along(self):
        f = self.f
        with mock.patch.dict(eggs.TABLE, {SAMPLE.id: SAMPLE}):
            for friend in ('near', 'far'):
                self.egg(friend)
                self.assertIsNone(f.leaving(1, 0, None, far=True))
                self.assertEqual([0, 1], f.leaving(0, 0, None, far=True))  # the star may always go
                f.egg_scene = None
                f.departing = [None, None]
                f.players[1]['pos'] = list(f.players[0]['pos'])
                self.assertEqual([1, 0], f.leaving(1, 0, None, far=True))

    def test_a_story_leads_both_into_its_own_battle(self):
        f = self.f
        with self.with_hooks('school', playing=lambda f: (5,), hush=None):
            self.stand(0, 5, 20, 20)
            self.stand(1, 5, 21, 20)
            self.assertEqual('', scenes.cuts(f, 0))
            self.stand(0, 6, 20, 20)
            self.assertTrue(scenes.cuts(f, 0))
            f.offline[1] = True
            self.assertEqual('', scenes.cuts(f, 0))


class Buttons(unittest.TestCase):
    def test_nothing_wild_is_aimed_at_during_a_scene(self):
        script = """
          const el=()=>new Proxy(()=>{},{get:(o,k)=>k===Symbol.toPrimitive?()=>'':el(),set:()=>true,apply:()=>el()})
          globalThis.document={documentElement:{lang:'zh',classList:{contains:()=>false},hasAttribute:()=>false},createElement:el}
          const N=await import(%s), near=[[7],[8]], dist=m=>m[0]
          console.log(JSON.stringify([false,undefined,true].map(h=>[N.aimWild(h,near,near[1],null,dist),N.aimWild(h,near,undefined,8,dist)])))
          process.exit(0)""" % json.dumps((WEB/'field/nearby.js').as_uri())
        got = subprocess.run(['node', '--input-type=module', '-e', script], capture_output=True, text=True, timeout=60)
        self.assertEqual([[[8], [8]], [[8], [8]], [None, None]], json.loads(got.stdout or got.stderr))
        page = (WEB/'field.js').read_text(encoding='utf-8')
        self.assertIn('aimNear(x,y)', page)
        near = (WEB/'field/nearby.js').read_text(encoding='utf-8')
        self.assertIn('aim(aimWild(a.trip?.hush?.[seat] || a.rest?.[seat] || onCourse(state.players[seat]),', near)
        self.assertIn('nearbyBattle=!hush && a.joinWild', page)
        self.assertIn('hush=a.trip?.hush?.[me] ||', page)


if __name__ == '__main__':
    unittest.main()
