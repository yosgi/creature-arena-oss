"""The ground and the size of a boss are only pictures (battle/scenery.py)."""
import asyncio
import copy
import json
import re
import unittest
from pathlib import Path
from types import SimpleNamespace

from battle import scenery
from battle.bridge import Match
from field.wild import Field
from world.places import SPOTS
from world.regions import MAPS, OUTDOORS, REGION_IDS, TOWN, Z, center

RULED = {'neutral', 'grass', 'water', 'electric', 'sand', 'ice', 'lava'}
LOOKS = {'snow', 'wood', 'stone', 'cave'}  # drawn, but known to no rule
RENDERED = RULED | LOOKS
ARENA = Path(__file__).resolve().parents[2]


class Pipe:
    def __init__(self):
        self.lines = []

    def write(self, line):
        self.lines.append(line)

    async def drain(self):
        pass


class Engine:
    """Answers with fixed packets and remembers what it was told."""
    returncode = 0

    def __init__(self, replies):
        self.stdin, self.replies = Pipe(), [b'@battle'+json.dumps(r).encode() for r in replies]
        self.stdout = self

    async def readline(self):
        return self.replies.pop(0)

    async def wait(self):
        return 0


def packet(terrain):
    units = {side+'0': dict(creature_id='magikarp', side=side, visual_scale=1.55, radius=20, hp=99) for side in ('a1', 'b1')}
    return dict(state=dict(terrain=terrain, terrain_time_left=0, units=units), events=[])


class Scenery(unittest.TestCase):
    def fight(self, look):
        replies = [dict(packets=[packet(t), packet(t)], winner=w) for t, w in (('neutral', ''), ('water', ''), ('neutral', ''), ('neutral', 'A'))]
        for one in replies[1]['packets']:
            one['events'] = self.made('water', 'a10')
        match = Match([['magikarp']], True, opponents=[], gates=[])
        match.process, match.look, seen = Engine(replies), look, []
        told = match.process.stdin.lines

        async def run():
            for _ in replies:
                match.take(await match.ask(.075))
                seen.append(copy.deepcopy(match.frames))
        asyncio.run(run())
        return told, seen, match.winner

    def test_the_battle_is_the_same_to_the_last_hit(self):
        plain, drawn = self.fight(None), self.fight(dict(ground='sand', boss='magikarp', size=1.8))
        self.assertEqual(plain[0], drawn[0], 'the engine hears nothing of it')
        self.assertEqual(plain[2], drawn[2])
        for a, b in zip(plain[1], drawn[1]):
            for old, new in zip(a, b):
                units = new['state']['units']
                self.assertAlmostEqual(1.55*1.8, units['b10']['visual_scale'])
                self.assertEqual(1.55, units['a10']['visual_scale'], 'only the boss, not the same partner of a trainer')
                units['b10']['visual_scale'] = 1.55
                old['id'] = new['id']
                # A ground that a move has made stays, and afterwards the one of the place is back.
                self.assertEqual('water' if old['state']['terrain'] == 'water' else 'sand', new['state']['terrain'])
                new['state']['terrain'] = old['state']['terrain']
                self.assertEqual(old, new)

    def grounds(self, rows, ground):
        """What is drawn while the engine tells rows of (its ground, its news about it, second stage)."""
        match = Match([['magikarp']], True, opponents=[], gates=[])
        match.process, match.look = Engine([]), dict(ground=ground, boss=None, size=1)
        out, news = [], []
        for terrain, events, phase in rows:
            packets = [dict(packet(terrain), side=side, events=copy.deepcopy(events)) for side in ('a1', 'a2')]
            match.take(dict(packets=packets, winner='', phase=phase))
            one, two = match.frames
            self.assertEqual((one['state']['terrain'], one['events']), (two['state']['terrain'], two['events']))
            out.append(one['state']['terrain'])
            news.append([e['type'] for e in one['events']])
        return out, news

    @staticmethod
    def made(terrain, by=''):
        return [dict(type='terrain_changed', terrain=terrain, by_unit=by, by_side='b1')]

    OVER = [dict(type='terrain_expired', terrain='water')]

    def test_what_a_battle_begins_with_is_not_drawn(self):
        """Rain and thunder make the first seconds wet or electric: the floor stays that of the map."""
        for first in ('water', 'electric'):
            rows = [(first, self.made(first), False)]+[(first, [], False)]*30+[('neutral', self.OVER, False)]+[('neutral', [], False)]*3
            drawn, news = self.grounds(rows, 'grass')
            self.assertEqual({'grass'}, set(drawn))
            self.assertEqual([], sum(news, []))

    def test_what_a_gym_begins_with_lies_on_its_own_floor(self):
        """The floor stays; what counts for the first seconds is told beside it, and to nobody else."""
        for region, first in (('room.wind_gym', 'electric'), ('room.maple_gym', 'grass')):
            z = Z(region)
            staff = dict(kind='gym', terrain=first)
            look = scenery.of(z, staff)
            self.assertEqual(('wood', True), (look['ground'], look['lays']))
            frames = [dict(packet(t), side='a1', events=[]) for t in (first, first, 'neutral')]
            for frame in frames:
                scenery.paint(frame, look)
            self.assertEqual([first, first, None], [f['state'].get('laid') for f in frames])
            self.assertEqual({'wood'}, {f['state']['terrain'] for f in frames})
            made = dict(packet(first), side='a1', events=self.made(first, 'a10'))
            scenery.paint(made, look)
            self.assertEqual((first, None), (made['state']['terrain'], made['state'].get('laid')), 'a move paints the floor itself')
        self.assertFalse(scenery.of(Z('windmill_meadow'), dict(kind='boss', terrain='grass'))['lays'])
        self.assertFalse(scenery.of(Z('room.tide_gym'), dict(kind='gym', terrain='water'))['lays'], 'that floor is water itself')

    def test_a_move_makes_a_ground_and_it_goes_back(self):
        rows = [('water', self.made('water'), False), ('ice', self.made('ice', 'a10'), False), ('ice', [], False),
                ('neutral', self.OVER, False), ('neutral', [], False)]
        drawn, news = self.grounds(rows, 'grass')
        self.assertEqual(['grass', 'ice', 'ice', 'grass', 'grass'], drawn)
        self.assertEqual(['terrain_changed', 'terrain_expired'], sum(news, []))

    def test_the_second_stage_of_a_boss(self):
        """On land its ground comes in; in the water the water stays, without a moment of sand."""
        rows = [('neutral', [], False)]*3+[('water', self.made('water'), True)]+[('water', [], True)]*40+[('neutral', self.OVER, True)]*3
        self.assertEqual({'water'}, set(self.grounds(rows, 'water')[0]))
        self.assertEqual(['grass']*3+['water']*41+['grass']*3, self.grounds(rows, 'grass')[0])

    def test_the_second_stage_in_a_room_leaves_its_floor(self):
        """Frost lies on the boards of the classroom; they do not turn into a frozen lake."""
        look = scenery.of(Z('room.old_school'), SPOTS['school'])
        self.assertEqual(('wood', True, False), (look['ground'], look['room'], look['lays']))
        rows = [('ice', self.made('ice'), False), ('neutral', self.OVER, False), ('ice', self.made('ice'), True), *[('ice', [], True)]*9,
                ('neutral', self.OVER, True), ('water', self.made('water', 'a10'), True)]
        seen = []
        for terrain, events, phase in rows:
            scenery.step(look, phase)
            frame = dict(packet(terrain), side='a1', events=copy.deepcopy(events))
            scenery.paint(frame, look)
            seen.append((frame['state']['terrain'], frame['state'].get('laid'), len(frame['events'])))
        self.assertEqual([('wood', None, 0)]*2+[('wood', 'ice', 0)]*10+[('wood', None, 0), ('water', None, 1)], seen)

    def test_every_place_has_a_ground_that_can_be_drawn(self):
        """A new map or room without one fails here: say in scenery.py what lies there."""
        self.assertEqual(set(REGION_IDS[:OUTDOORS]), set(scenery.GROUND))
        self.assertEqual({m['style'] for m in MAPS[OUTDOORS:]}, set(scenery.ROOMS))
        self.assertLessEqual({*scenery.GROUND.values(), *scenery.AT.values()} | set(scenery.ROOMS.values())-{None}, RENDERED)
        self.assertLessEqual(set(scenery.AT), set(SPOTS))
        self.assertLessEqual(scenery.GREEN | scenery.SEASIDE, set(scenery.GROUND))
        drawn = (ARENA/'scripts/view/terrain_renderer.gd').read_text(encoding='utf-8')
        palettes = drawn[drawn.index('const SURFACE_PALETTES'):]
        self.assertEqual(RENDERED, set(re.findall(r'^\t"(\w+)"', palettes[:palettes.index('\n}')], re.M)))
        self.assertEqual(LOOKS, set(re.findall(r'"(\w+)"', re.search(r'const LOOKS := (.*)', drawn)[1])))

    def test_every_ground_has_a_name_in_both_languages(self):
        """The arena writes 「场地：…」 below the field; a ground without a name was written as its English key, 「场地：Snow」."""
        words = json.loads((Path(__file__).parents[2]/'data/i18n/content.json').read_text())
        for ground in sorted(RENDERED):
            for key in (f'terrain.{ground}', f'terrain.{ground}.desc'):
                self.assertTrue(words['en'].get(key), key)
                self.assertRegex(words['zh_CN'].get(key, ''), r'^[\u4e00-\u9fff。，、]+$', key)

    def test_the_ground_is_that_of_the_place(self):
        for key, ground in (('school', 'wood'), ('maple', 'wood'), ('wind', 'wood'), ('tide', 'water'), ('north_bird', 'snow'),
                            ('bridge', 'snow'), ('village', 'neutral'), ('road', 'grass')):
            spot = SPOTS[key]
            self.assertEqual(ground, scenery.ground(spot['z'], spot, pos=center(spot['x'], spot['y'])), key)
        town, rows = Z('maple_bridge'), MAPS[Z('maple_bridge')]['rows']
        for sign, ground in (('=', 'stone'), ('.', 'grass')):
            y = next(y for y, row in enumerate(rows) if sign in row)
            self.assertEqual(ground, scenery.ground(town, pos=center(rows[y].index(sign), y)))

    def test_no_rule_hears_of_a_ground_that_is_only_a_look(self):
        """What a boss begins with stays the rule of its place, whatever is drawn under it."""
        f = Field([dict(partner=0, name='a'), dict(partner=1, name='b')], False, seed=1)
        for key in ('school', 'bridge', 'north_bird', 'village'):
            spot = SPOTS[key]
            for p in f.players:
                p.update(region=spot['z'], pos=center(spot['x'], spot['y']))
            f.fights = [None, None]
            f.begin_trial(0, key, True)
            spec = f.fights[0].game.spec
            self.assertEqual((spot['terrain'], spot['terrain']), (spec['terrain'], spec['phase']), key)
            self.assertFalse(LOOKS & {v for v in spec.values() if isinstance(v, str)}, key)
        rules = json.loads((ARENA/'data/battle_config.json').read_text(encoding='utf-8'))['terrains']
        self.assertFalse(LOOKS & set(rules))

    def test_the_opening_picture_shows_the_ground_of_the_battle(self):
        f = SimpleNamespace(players=[dict(region=TOWN, pos=center(24, 24))], bay_burning=lambda: True)
        self.assertEqual(dict(floor='grass', smoke=False, foeSize=1), scenery.opening(scenery.at(f, 0)))
        rows = MAPS[TOWN]['rows']
        x, y = next((x, y) for y, row in enumerate(rows) for x, c in enumerate(row) if c == '~')
        f.players[0]['pos'] = center(x, y)
        self.assertEqual('sand', scenery.opening(scenery.at(f, 0))['floor'])
        self.assertEqual('water', scenery.opening(scenery.at(f, 0, water=True))['floor'])
        f.players[0].update(region=Z('shipwreck_bay'), pos=center(20, 20))
        for burning in (True, False):
            f.bay_burning = lambda: burning
            self.assertEqual(burning, scenery.opening(scenery.at(f, 0, SPOTS['bay']))['smoke'])
        self.assertEqual({}, scenery.opening(None))

    def test_a_battle_knows_where_it_is(self):
        f = Field([dict(partner=0, name='a'), dict(partner=1, name='b')], False, seed=1)
        bay = SPOTS['bay']
        for p in f.players:
            p.update(region=bay['z'], pos=center(bay['x'], bay['y']))
        f.begin_trial(0, 'bay', True)
        look = f.fights[0].game.look
        self.assertEqual(('water', 'magikarp', scenery.SIZE['gyarados']), (look['ground'], look['boss'], look['size']))
        self.assertNotIn('look', f.fights[0].game.spec)
        self.assertEqual('sand', scenery.of(Z('shipwreck_bay'))['ground'])
        self.assertEqual('water', scenery.of(Z('shipwreck_bay'), water=True)['ground'], 'a wild one that swims')


if __name__ == '__main__':
    unittest.main()
