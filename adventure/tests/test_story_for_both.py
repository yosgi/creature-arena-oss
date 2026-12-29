"""What the story tells once is read by both trainers and by each of them once, whatever one of them does
just then (field/both.py)."""
import dataclasses
import unittest
from math import dist
from unittest import mock

from field.both import MENU_SAID, WAIT
from field.dialogue import STUCK, WORD
from field.together import AWAY
from field.way import LIMIT
from field.wild import Field
from stories import home_gyms, ranch, registry
from test_gyms import field as gym_field
from test_unread_talks import Talks as Rooms
from world.places import SPOTS
from world.regions import GATES, MAPS, OUTDOORS, TOWN, Z, center, clear, route

RANCH, MEADOW, HOUSE = Z('ranch'), Z('windmill_meadow'), OUTDOORS
STEP = .075
KEYS = sorted(key for key, once in registry.ONCE.items() if once.both)
RESULT = dict(kind='wildResult', result='victory', key='rattata', level=2)
OPEN = 1e9  # a menu whose page keeps saying so
KINDS = ('free', 'result', 'evolution', 'words', 'fishing', 'menu', 'resident', 'elsewhere', 'offline')


def page(f, i):
    key, ticket = f.panel[i]
    if key == WORD:
        return f.word_panel(i, ticket)
    return f.story_panel(dict(ticket=ticket, id=key, title='', text='一句话。', buttons=[], form='', level=0))


class Two(unittest.TestCase):
    def start(self, z=TOWN):
        self.f = f = Field([dict(partner=0, name='甲'), dict(partner=1, name='乙')], False, seed=5)
        f.tide_story['active'] = True
        f.tide_story['opening'] = [True, True]
        f.sky, f.start_weather, f.grace, f.title_until = '晴', lambda: None, [1e9, 1e9], [0, 0]
        for i, p in enumerate(f.players):
            p.update(region=z, pos=center(30+i, 22))
        f.populate_wild_day = lambda *a: None
        f.last_seen = [None, None]
        self.watch()
        return f

    def watch(self):
        self.pages, self.read = [[], []], [None, None]

    def tick(self, seconds=STEP, reads=(0, 1), active=(0, 1)):
        """The room goes on; whoever has a page of a story open reads it to its end."""
        f = self.f
        for _ in range(max(1, round(seconds/STEP))):
            f.tick(STEP)
            for i in active:
                f.pressed_at[i] = f.now
            for i in range(2):
                panel = f.panel[i]
                if panel and panel != self.read[i]:
                    self.read[i] = panel
                    self.pages[i].append(panel[0])
            for i in reads:
                if f.panel[i]:
                    f.act(i, 'dismiss', f.panel[i][1])

    def again(self):
        """The same field, as if nothing had been told: a new one takes much longer."""
        f = self.f
        for i in range(2):
            f.panel[i] = f.listen[i] = f.mirror[i] = f.leftover[i] = f.results[i] = f.closed[i] = None
            f.life.lines[i] = f.life.talk[i] = f.offered[i] = f.passed[i] = f.reading[i] = None
            f.unread[i], f.words[i], f.menus[i] = [], [], None
            f.seen[i] = {k: v for k, v in f.seen[i].items() if not k.startswith('once:')}
            f.players[i].update(region=TOWN, pos=center(30+i, 22))
        f.offline, f.gathering, f.heard = [False, False], {}, set()
        self.watch()
        return f

    def count(self, key):
        return [row.count(key) for row in self.pages]


class EveryTalk(Two):
    """All that a story tells both, with the friend busy in every way there is."""

    def setUp(self):
        plain = {key: dataclasses.replace(once, first=None, still=None, ready=None, near=None, aside=None)
                 for key, once in registry.ONCE.items()}
        for change in (mock.patch.object(registry, 'ONCE', plain), mock.patch.object(Field, 'actions', page),
                       mock.patch.object(Field, 'tick_mount', lambda *a: None, create=True)):
            change.start()
            self.addCleanup(change.stop)

    def occupy(self, j, kind):
        f = self.f
        if kind in ('result', 'evolution'):
            f.results[j] = dict(RESULT, **(dict(evolved=[1]) if kind == 'evolution' else {}))
        elif kind == 'words':
            f.words[j] = [('乙', (('乙', '一句小话。'),))]
            f.tick_words()
            self.read[j] = f.panel[j]
        elif kind == 'fishing':
            f.life.lines[j] = dict(phase='wait')
        elif kind == 'menu':
            f.act(j, 'here', ['menu', True])
            self.assertTrue(f.in_menu(j))
            f.menus[j] = OPEN
        elif kind == 'resident':
            f.life.talk[j] = dict(name='x')
        elif kind == 'elsewhere':
            f.players[j]['region'] = HOUSE
        elif kind == 'offline':
            f.set_presence([n == j for n in range(2)])

    def set_free(self, j, kind, z):
        f = self.f
        if kind in ('result', 'evolution'):
            f.act(j, 'ok', None)
        elif kind == 'words':
            f.act(j, 'dismiss', f.panel[j][1])
        elif kind == 'fishing':
            f.life.lines[j] = None
        elif kind == 'menu':
            f.act(j, 'here', ['menu', False])
        elif kind == 'resident':
            f.life.talk[j] = None
        elif kind == 'elsewhere':
            f.players[j]['region'] = z
        elif kind == 'offline':
            f.set_presence([False, False])

    def test_each_reads_it_once(self):
        z = TOWN
        self.start(z)
        with mock.patch('activities.life.Life.tick', lambda *a: None):
            for key in KEYS:
                for kind in KINDS:
                    for j in (0, 1):
                        with self.subTest(key, kind=kind, busy=j):
                            f = self.again()
                            self.occupy(j, kind)
                            before = f.results[j], f.life.lines[j], f.panel[j]
                            f.tide_open(1-j, key)
                            self.tick(1, reads=(1-j,))
                            waits = kind not in ('free', 'elsewhere', 'offline')
                            self.assertEqual(0 if waits else 1, self.count(key)[1-j])
                            if waits:  # nothing was closed or cut short
                                self.assertEqual(before, (f.results[j], f.life.lines[j], f.panel[j]))
                            self.set_free(j, kind, z)
                            self.tick(.3, reads=())
                            if waits:
                                self.assertIn(f.listen, ([None, 0], [1, None]))  # from the same page
                                self.assertEqual([1, 1], self.count(key))
                            self.tick(1)
                            self.assertEqual([1, 1], self.count(key))
                            f.tide_open(j, key)  # the story asks once more
                            self.tick(1)
                            self.assertEqual([1, 1], self.count(key))

    def test_the_one_the_story_opens_it_for_is_not_cut_short_either(self):
        self.start()
        with mock.patch('activities.life.Life.tick', lambda *a: None):
            for kind in ('fishing', 'menu', 'resident'):
                for j in (0, 1):
                    with self.subTest(kind, busy=j):
                        f = self.again()
                        self.occupy(j, kind)
                        f.tide_open(j, 'tide_reveal')
                        self.tick(1)
                        self.assertEqual([0, 0], self.count('tide_reveal'))
                        self.set_free(j, kind, TOWN)
                        self.tick(1)
                        self.assertEqual([1, 1], self.count('tide_reveal'))

    def test_no_page_opens_over_the_journal_of_one_who_only_reads_there(self):
        """2P read the journal for longer than AWAY: the story went on with 1P, and its page lay over the journal."""
        self.start()
        f = self.again()
        f.act(1, 'here', ['menu', True])
        f.menus[1] = OPEN
        f.pressed_at[1] = f.now-AWAY-5
        for i in (0, 1):
            f.tide_open(i, 'tide_reveal')
        self.tick(1, active=(0,))
        self.assertEqual([1, 0], self.count('tide_reveal'))
        f.act(1, 'here', ['menu', False])
        self.tick(1)
        self.assertEqual([1, 1], self.count('tide_reveal'))

    def test_a_menu_nobody_speaks_of_any_more_is_closed(self):
        """The page went into a battle, or the room went back to a moment when the menu was open."""
        self.start()
        f = self.again()
        f.act(1, 'here', ['menu', True])
        f.tide_reveal(0)
        self.tick(1)
        self.assertEqual([0, 0], self.count('tide_reveal'))
        self.tick(MENU_SAID+1)
        self.assertEqual([1, 1], self.count('tide_reveal'))

    def test_a_battle_closes_the_menu(self):
        self.start()
        f = self.again()
        f.act(1, 'here', ['menu', True])
        with mock.patch.object(f, 'fights', [None, object()]):
            f.tick_reading()
        self.assertFalse(f.in_menu(1))

    def test_a_page_whose_button_goes_on_gives_way_to_the_waiting(self):
        self.start()
        f = self.again()
        f.panel[:] = [('some_talk', 3), ('other_talk', 4)]
        with mock.patch.object(Field, 'carry_out', lambda f, i, *a: [f.tide_open(seat, 'tide_reveal') for seat in (0, 1)]):
            f.act(1, 'resolve', None)
        self.assertEqual([('some_talk', 3), None], f.panel)  # what the friend reads stays open
        self.assertIn('text', f.gather_view(1))

    def test_nobody_waits_for_ever(self):
        key = 'tide_reveal'
        with mock.patch('activities.life.Life.tick', lambda *a: None):
            for kind in ('result', 'words', 'fishing', 'menu', 'resident'):
                for active, limit in (((0, 1), WAIT), ((0,), AWAY)):
                    with self.subTest(kind, active=active):
                        f = self.start()
                        self.occupy(1, kind)
                        f.tide_open(0, key)
                        self.tick(limit-3, reads=(0,), active=active)
                        self.assertEqual([0, 0], self.count(key))
                        self.tick(5, reads=(0,), active=active)
                        self.assertEqual([1, 0], self.count(key))
                        self.set_free(1, kind, TOWN)
                        self.tick(3)
                        self.assertEqual([1, 1], self.count(key))

    def test_whoever_waits_may_walk_but_not_leave(self):
        f = self.start()
        self.occupy(1, 'fishing')
        with mock.patch('activities.life.Life.tick', lambda *a: None):
            f.tide_open(0, 'tide_reveal')
            x = f.players[0]['pos'][0]
            for _ in range(6):
                f.act(0, 'axis', [-1, 0])
                self.tick()
            self.assertLess(f.players[0]['pos'][0], x-10)
            self.assertIsNone(f.leaving(0, MEADOW, ('cross', 0, {})))
            self.assertIn('乙', f.waiting_view(0)['text'])
            self.assertIn('甲', f.waiting_view(1)['text'])
            f.life.lines[1] = None
            f.act(0, 'axis', [-1, 0])  # also while still walking
            self.tick(1)
        self.assertEqual([1, 1], self.count('tide_reveal'))

    def long_page(self):
        """A talk of three lines that both read."""
        f = self.start()
        rows = [dict(speaker='', text=str(n)) for n in range(3)]
        patch = mock.patch.object(f, 'actions', lambda i: dict(id=f.panel[i][0], ticket=f.panel[i][1], title='', text='x', buttons=[], dialogue=rows))
        patch.start()
        self.addCleanup(patch.stop)
        f.tide_open(0, 'tide_departure')
        self.tick(reads=())
        self.assertEqual(['tide_departure']*2, [p and p[0] for p in f.panel])
        return f

    def test_back_never_loses_a_line_of_the_story(self):
        """"Back" on the first of three lines closed the page and counted it as read. Walking keeps it as well, but not
        for ever, and what was read before is left at any line."""
        f = self.long_page()
        for i in (0, 1):
            self.assertTrue(f.point_of(i)['keep'])
            for line in (0, 1):
                f.act(i, 'dismiss', [f.panel[i][1], line])
                self.tick(reads=())
                self.assertEqual('tide_departure', f.panel[i] and f.panel[i][0], (i, line))
        self.assertEqual([False, False], [f.has_read(i, 'tide_departure') for i in range(2)])
        for i in (1, 0):
            ticket = f.panel[i][1]
            f.act(i, 'heard', ticket)
            f.act(i, 'dismiss', [ticket, 2])
        self.tick(reads=())
        self.assertEqual([None, None], f.panel)
        self.assertEqual([True, True], [f.has_read(i, 'tide_departure') for i in range(2)])
        f = self.long_page()
        self.tick(1, reads=())
        f.push_ticket = [99, 99]
        f.act(0, 'axis', [1, 0])
        self.assertIsNotNone(f.panel[0])
        self.tick(STUCK, reads=())
        f.act(0, 'axis', [1, 0])
        self.assertIsNone(f.panel[0])
        f = self.long_page()
        for i in (0, 1):
            f.note_read(i, 'tide_departure')
            self.assertNotIn('keep', f.point_of(i))
        f.act(0, 'dismiss', [f.panel[0][1], 0])
        self.assertIsNone(f.panel[0])

    def test_letting_go_of_the_stick_closes_no_unread_page(self):
        """The page came while they walked: letting go, before the browser showed it, closed it."""
        for shown in (0, 1):
            f = self.long_page()
            f.title_until = [0, 0]  # no title card, which keeps the page by itself
            if shown:
                self.tick(1, reads=())
            for i in (0, 1):
                for idle in ([0, 0], [0, 0, 0]):
                    f.act(i, 'axis', idle)
                    self.assertEqual('tide_departure', f.panel[i] and f.panel[i][0], (shown, i))
            self.assertEqual([False, False], [f.has_read(i, 'tide_departure') for i in range(2)])

    def test_a_press_meant_for_the_map_does_not_close_it(self):
        f = self.start()
        for i in (0, 1):
            f.tide_open(i, 'tide_departure')
        for action, value in (('interact', 'cast'), ('interact', [3, 3]), ('site', 'tide'), ('skill', 0)):
            f.act(1, action, value)
        self.assertEqual('tide_departure', f.panel[1][0])

    def test_no_way_out_closes_a_talk_of_any_story(self):
        """The key for the way out, pressed before the page shows a talk that has just opened. Every talk told once,
        also one that each reads for themselves, with a friend and alone; and nobody else's page either."""
        for solo in (False, True):
            f = self.start()
            f.solo = solo
            for key, once in sorted(registry.ONCE.items()):
                for i in ((0,) if solo else (0, 1)):
                    with self.subTest(key=key, seat=i, solo=solo), mock.patch.object(
                            Field, 'says_once', lambda f, i, key, ticket: True):
                        self.again()
                        for n in ((0,) if solo else (0, 1)):
                            f.open_talk(n, key)
                        was = list(f.panel)
                        for action in ('interact', 'site', 'move'):
                            if f.held(i):
                                continue
                            f.act(i, action, 0 if action == 'interact' else [100, 100] if action == 'move' else key)
                            self.assertEqual(was, f.panel, action)


class Restart(Rooms):
    async def test_it_stays_so_after_a_restart(self):
        """Nobody is told it again, and whoever has yet to hear it still does."""
        for kind, before in (('waiting', []), ('one has read it', [0]), ('both have', [0, 1])):
            with self.subTest(kind):
                f = await self.start()
                f.menus[1] = OPEN if kind != 'both have' else None
                f.tide_reveal(0)
                for _ in range(WAIT+2 if kind == 'one has read it' else 2):
                    f.pressed_at = [f.now]*2
                    self.steps(.9)
                for i in range(2):
                    self.assertEqual(i in before, self.key(i) == 'tide_reveal')
                    if self.key(i):
                        self.press('dismiss', f.panel[i][1], i)
                self.steps(.2)
                self.drop(0)
                self.drop(1)
                await self.restart((0, 1))
                self.steps(1)
                self.field.tide_reveal(0)
                self.steps(1)
                self.assertEqual([i not in before for i in range(2)], [self.key(i) == 'tide_reveal' for i in range(2)])


class Seen(Two):
    """The three that players met."""

    def test_the_thanks_of_amu_with_a_word_of_the_friend_open(self):
        f = self.start(RANCH)
        f.flags.update({ranch.CHOICE: 'refused', ranch.EVIDENCE: '1'})
        f.results = [dict(RESULT), dict(RESULT)]
        f.ranch_won([0, 1])
        f.act(1, 'ok', None)
        f.think_of_friend(1)  # "wait until they are ready"
        self.tick(1, reads=())
        f.words[1] = [('旁白', (('旁白', '退回 40 金币。'),))]
        f.act(0, 'ok', None)
        coins = f.life.coins[:]
        self.tick(8)
        self.assertEqual([1, 1], self.count(ranch.RETURN))
        self.assertEqual(coins, f.life.coins)
        self.tick(5)
        self.assertEqual([1, 1], self.count(ranch.RETURN))

    def test_arriving_on_the_meadow_with_a_press_to_fish(self):
        f = self.start(TOWN)
        f.seen[0]['tide'] = f.seen[1]['tide'] = '胜利'
        for i, p in enumerate(f.players):
            p.update(region=MEADOW, pos=center(30+i, 40))
        from stories import tide
        for i in (0, 1):
            tide.crossed(f, i, TOWN, MEADOW)
        self.tick(.15, reads=())
        self.watch()  # their page has yet to show it, and the key was pressed for the water
        with mock.patch('activities.casting.landing', lambda *a: ((31, 41), None)), mock.patch.object(
                f, 'throw_line', lambda i, *a: None):
            f.act(1, 'interact', 'cast')
        self.tick(4)
        self.assertEqual([1, 1], self.count('tide_departure'))

    def test_the_wind_after_the_badge(self):
        """Lingye's last words wait for the friend who still looks at the badge."""
        for first in (0, 1):
            f, room = gym_field('wind', solo=False)
            self.f = f
            self.watch()
            f.title_until = [0, 0]
            for i in (0, 1):
                f.seen[i]['wind'] = '胜利'
            f.results[1-first] = dict(RESULT)
            self.tick(4)
            self.assertEqual([0, 0], self.count(home_gyms.WIND_AFTER))
            f.act(1-first, 'ok', None)
            self.tick(8)
            self.assertEqual([1, 1], self.count(home_gyms.WIND_AFTER))


class ClosedInTheMiddle(Two):
    """A talk closed with Esc goes on where it was; at its last line that is the same as reading it to the end."""

    def lines(self, *texts, buttons=(('give', '给'), ('keep', '留'))):
        self.point = lambda f, i: f.panel[i] and dict(id=f.panel[i][0], ticket=f.panel[i][1], title='', text='', buttons=[list(b) for b in buttons],
                                                      dialogue=[dict(speaker='A', text=text) for text in texts])

    def open(self):
        f = self.f
        f.ticket += 1
        f.panel[0] = ('some_talk', f.ticket)
        with mock.patch.object(Field, 'actions', self.point):
            return f.point_of(0).get('at')

    def close(self, line):
        f, done = self.f, []
        with mock.patch.object(Field, 'actions', self.point), mock.patch.object(Field, 'resolve', lambda f, i, value: done.append(value)):
            f.act(0, 'dismiss', [f.panel[0][1], line])
        return done

    def setUp(self):
        self.start()
        self.f.panel = [None, None]
        self.lines('a', 'b', 'c')

    def test_it_goes_on_at_that_line(self):
        self.assertIsNone(self.open())
        self.close(1)
        self.assertIsNone(self.f.panel[0])
        self.assertEqual(1, self.open())
        self.close(2)  # only the choice is left
        self.assertEqual(2, self.open())
        self.lines('a', 'other', 'c')
        self.assertIsNone(self.open())

    def test_a_friend_who_comes_later_hears_it_from_the_beginning(self):
        f = self.f
        self.open()
        self.close(1)
        for own, starts in ((None, None), (2, 2)):  # the friend has never heard it, or left it at the last line
            self.assertEqual(1, self.open())
            f.panel[1] = f.mirror[1] = f.panel[0]
            f.listen[1] = 0
            with mock.patch.object(Field, 'actions', self.point):
                if own:
                    f.seen[1]['at:some_talk'] = f.read_until(f.actions(0)['dialogue'], own)
                self.assertEqual(starts, f.point_of(1).get('at'))
                self.assertTrue(f.point_of(1)['mirror'])
                self.assertEqual(1, f.point_of(0)['at'])

    def test_the_last_line_is_the_end(self):
        self.lines('a', 'b', buttons=[('continue', '继续')])
        self.open()
        self.close(0)
        self.open()
        ticket = self.f.panel[0][1]
        self.assertEqual([[ticket, 'continue']], self.close(1))
        self.lines('a', 'b', buttons=())
        self.open()
        self.assertEqual([], self.close(1))
        self.assertIsNone(self.f.panel[0])
        self.assertIsNone(self.open())

    def test_nonsense_only_closes_it(self):
        for line in (-1, 9):
            self.open()
            self.close(line)
            self.assertIsNone(self.f.panel[0])
        self.open()
        self.f.act(0, 'dismiss', [self.f.panel[0][1]-1, 1])  # of the page before
        self.assertIsNotNone(self.f.panel[0])


# What the journal points at along the main road, as far as it has a place of its own that stays (Suicune's is staged, and
# the Gyarados lies in the water).
GOALS = ('tide', 'lamplight', 'road', 'ranch_fraud', 'wind', 'lake_first', 'lake_net', 'lake_shore', 'lake_island',
         'school', 'maple', 'village', 'north_mubo', 'bridge', 'north_bird', 'north_soup', 'north_den', 'stone', 'bay_aunt',
         'hold_box')


class OnePress(Two):
    """"Go now" is one journey, from wherever it is pressed: there, one page, and nothing more by itself. The
    walking and the opening are the real ones; only what each story says and does there is left out."""

    def setUp(self):
        plain = {key: dataclasses.replace(once, first=None, still=None, ready=None, near=None, aside=None)
                 for key, once in registry.ONCE.items()}
        spot = lambda f, i, key: dict(SPOTS[key]) if key == self.key and f.players[i]['region'] == SPOTS[key]['z'] else None
        for change in (mock.patch.object(registry, 'ONCE', plain), mock.patch.object(Field, 'actions', page),
                       mock.patch.object(Field, 'nearest', spot), mock.patch.object(Field, 'gate_open', lambda *a: True),
                       mock.patch('field.points.place_hook', lambda key, what: None)):
            change.start()
            self.addCleanup(change.stop)

    def places(self, key):
        """Where they start from: beside the goal, further off, and a room next door (None where there is none)."""
        s = SPOTS[key]
        z, at = s['z'], center(s['x'], s['y'])
        walls = self.f.walls(0, z)
        cells = [center(s['x']+a, s['y']+b) for a in range(-12, 13) for b in range(-12, 13)]
        cells = [q for q in cells if clear(q, z, walls) and dist(q, at) > 12]
        near = min(cells, key=lambda q: dist(q, at))
        far = max((q for q in cells if dist(q, at) < 300 and route(q, near, z, travel=True, blocked=walls)), key=lambda q: dist(q, at))
        # Only a room from whose door one can walk there: the island of Starfall Lake lies in the water.
        room = next(((r, n) for r in range(OUTDOORS, len(MAPS)) for n, gate in enumerate(GATES[r]) if z == gate['to'] < OUTDOORS
                     and route(center(*gate['landing']), near, z, travel=True, blocked=walls)), None)
        return near, far, room

    def begin(self, key):
        self.key = key
        f = self.start(SPOTS[key]['z'])
        f.panel, f.unread = [None, None], [[], []]
        for seen in f.seen:
            seen['north_meet'] = 1  # the first meeting at the bridge comes long before the bird
        return f

    def journey(self, f, key, start, via, seconds=60):
        s, asks = SPOTS[key], start == 'asks'
        f.travel_view = lambda i: dict(goal=dict(id=key, z=s['z'], x=s['x'], y=s['y'], **(
            {'via': via} if f.players[i]['region'] >= OUTDOORS > s['z'] else {})))
        pages, since, done, told = [], {}, None, False
        with mock.patch('field.together.NEAR', 1 if asks else 144):
            f.act(0, 'goal', None)
            for n in range(int((seconds+20)/STEP)):
                f.tick(STEP)
                f.pressed_at = [f.now]*2
                if start == 'story' and n == 8:
                    f.stop(0)
                    f.open_talk(0, 'tide_reveal')
                asked = f.departing_view(1)
                if asks and asked:
                    f.act(1, 'along', [asked['ticket'], True])
                    told = True
                for i in (0, 1):
                    panel = f.panel[i]
                    if panel and panel not in since:
                        since[panel] = f.now
                    if i == 0 and panel and panel not in pages:
                        pages.append(panel)
                    if panel and f.now-since[panel] > 1.2:  # read for a while
                        f.act(i, 'dismiss', panel[1])
                        if panel[0] == key and done is None:
                            done = f.now, list(f.players[0]['pos'])
                if done and f.now-done[0] > 20:
                    break
        names = [name for name, _ in pages]
        self.assertEqual(asks, told)
        self.assertIsNotNone(done, (names, f.players[0], f.on_way))
        self.assertEqual(1, names.count(key), names)
        self.assertEqual(start == 'story', 'tide_reveal' in names)
        self.assertLess(dist(f.players[0]['pos'], done[1]), 30)  # they may be moved a step aside
        self.assertLess(dist(f.players[0]['pos'], center(s['x'], s['y'])), 80)
        self.assertEqual([None, None], f.on_way)

    def test_every_goal_from_everywhere(self):
        for key in GOALS:
            self.begin(key)
            near, far, room = self.places(key)
            for start in ('beside', 'far', 'story')+(('room', 'asks') if room else ()):
                with self.subTest(key, start=start):
                    f, here, via = self.begin(key), near if start == 'beside' else far, None
                    if start in ('room', 'asks'):
                        z, via = room
                        door = center(GATES[z][via]['x'], GATES[z][via]['y'])
                        rows = MAPS[z]['rows']
                        here = max((q for q in (center(x, y) for y in range(len(rows)) for x in range(len(rows[0])))
                                    if clear(q, z, f.walls(0, z)) and route(q, door, z, travel=True)), key=lambda q: dist(q, door))
                        for p in f.players:
                            p['region'] = z
                    for i, p in enumerate(f.players):
                        p['pos'] = list(door if start == 'room' and i else here)
                    f.set_apart(1)
                    self.journey(f, key, start, via)

    def test_a_goal_without_a_page(self):
        """A patch of grass or somebody to talk to: they go there once, and stay."""
        for goal in (dict(id='tide_practice', x=44, y=9), dict(id='tide_letter', x=1, y=1, talk=4)):
            with self.subTest(goal['id']):
                f = self.begin('lamplight')
                f.players[0]['pos'] = center(40, 14)
                if 'talk' in goal:
                    z, x, y = f.life.post(4)
                    self.assertEqual(TOWN, z)
                    walls = f.walls(0, TOWN)
                    f.players[0]['pos'] = next(q for n in range(3, 9) for q in (center(x+n, y), center(x-n, y), center(x, y+n), center(x, y-n))
                                               if clear(q, TOWN, walls) and route(q, center(40, 14), TOWN, travel=True, blocked=walls))
                f.travel_view = lambda i: dict(goal=dict(goal, z=TOWN))
                f.act(0, 'goal', None)
                talks = []
                for _ in range(int(50/STEP)):
                    f.tick(STEP)
                    talk = f.panel[0]  # he answers with a page of the story
                    if talk and talk not in talks:
                        talks.append(talk)
                        end = f.now+1.2
                    if talk and f.now > end:
                        f.act(0, 'dismiss', talk[1])
                self.assertIsNone(f.on_way[0])
                self.assertFalse(f.players[0]['moving'])
                if 'talk' in goal:
                    self.assertEqual(1, len(talks), talks)
                else:
                    self.assertLess(dist(f.players[0]['pos'], center(44, 9)), 60)

    def test_a_friend_who_says_no_ends_it(self):
        for answers in (True, False):
            with self.subTest(answers=answers):
                f = self.begin('lamplight')
                z = next(r for r in range(OUTDOORS, len(MAPS)) if GATES[r][0]['to'] == TOWN)
                door = center(GATES[z][0]['x'], GATES[z][0]['y'])
                for p, q in zip(f.players, (door, [door[0], door[1]-96])):
                    p.update(region=z, pos=list(q))
                f.travel_view = lambda i: dict(goal=dict(id='lamplight', z=TOWN, x=30, y=30, via=0))
                with mock.patch('field.together.NEAR', 1):
                    f.act(0, 'goal', None)
                    for _ in range(int(60/STEP)):
                        f.tick(STEP)
                        f.pressed_at = [f.now]*2
                        if answers and (asked := f.departing_view(1)):
                            f.act(1, 'along', [asked['ticket'], False])
                self.assertEqual(z, f.players[0]['region'])
                self.assertIsNone(f.on_way[0])


class GoNow(Two):
    """The way to the next goal, pressed once in the journal."""

    def setUp(self):
        f = self.start(TOWN)
        f.panel, f.tide_story['active'] = [None, None], False
        for i, p in enumerate(f.players):
            p['pos'] = center(20+i, 25)
        self.goal = dict(id='nowhere', z=TOWN, x=40, y=25)
        f.travel_view = lambda i: dict(goal=self.goal)
        f.goal_way = lambda i: ('move', center(40, 25))
        f.act(1, 'goal', None)
        self.tick(.3)
        self.assertTrue(f.paths[1])

    def far(self):
        return self.f.players[1]['pos'][0]

    def test_a_chat_of_the_friend_does_not_stop_it(self):
        f, x = self.f, self.far()
        f.ticket += 1
        f.panel[0] = ('farm_board', f.ticket)
        with mock.patch.object(Field, 'actions', page):
            f.can_listen = lambda j, i: True
            f.story_panel = lambda p: dict(p, dialogue=[1])
            self.tick(2, reads=())
        self.assertIsNone(f.panel[1])
        self.assertGreater(self.far(), x+60)

    def test_it_goes_on_after_the_story(self):
        f = self.f
        for moved in (False, True):
            f.seen, f.heard = [{}, {}], set()
            f.act(1, 'goal', None)
            self.tick(.3)
            with mock.patch.object(Field, 'actions', page):
                f.tide_open(0, 'tide_reveal')
                self.tick(1, reads=())
            self.assertEqual('tide_reveal', f.panel[1][0])
            x = self.far()
            if moved:  # the story leads elsewhere now
                self.goal = dict(self.goal, id='elsewhere')
            for i in (0, 1):
                f.act(i, 'dismiss', f.panel[i] and f.panel[i][1])
            self.tick(2)
            self.assertEqual(not moved, self.far() > x+60)

    def test_only_out_of_a_room(self):
        f = self.f
        for before, goes in ((OUTDOORS+1, True), (MEADOW, False)):
            f.players[1]['pos'] = center(20, 25)
            x = self.far()
            f.stop(1)
            f.begin_way(1)
            f.on_way[1]['region'] = before
            self.tick(2)
            self.assertEqual(goes, self.far() > x+60, before)

    def test_nothing_goes_on_for_ever(self):
        f = self.f
        f.on_way[1]['at'] = f.now-LIMIT
        self.tick(.2)
        self.assertIsNone(f.on_way[1])

    def test_walking_elsewhere_ends_it(self):
        self.f.act(1, 'axis', [0, 1])
        self.assertIsNone(self.f.on_way[1])


class SmallTalk(Two):
    """Whom a talk stops: what the story tells both, or a battle, everybody on the map; small talk those nearby."""

    def joins(self, cells, key='somebody', buttons=()):
        f = self.start()
        f.players[1]['pos'] = center(30+cells, 22)
        said = dict(id=key, title='珠姨', text='', buttons=[list(b) for b in buttons], form='', level=0,
                    dialogue=[dict(speaker='珠姨', text='来得正好。')])
        f.actions = lambda i: dict(said, ticket=f.panel[i][1])
        f.ticket += 1
        f.panel[0] = (key, f.ticket)
        f.tick_dialogue()
        return f.panel[1] is not None

    def test_the_friend_forty_steps_away_goes_on(self):
        """But a battle and the story reach everybody on the map."""
        self.assertTrue(self.joins(5))
        self.assertFalse(self.joins(30))
        self.assertTrue(self.joins(30, buttons=[('coop', '一起上'), ('later', '等等')]))
        self.assertTrue(self.joins(30, key='school_home'))


if __name__ == '__main__':
    unittest.main()
