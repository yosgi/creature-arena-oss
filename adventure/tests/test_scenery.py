"""The ground and the size of a boss are only pictures (battle/scenery.py)."""
import asyncio
import copy
import json
import unittest
from types import SimpleNamespace

from battle import scenery
from battle.bridge import Match
from field.wild import Field
from world.places import SPOTS
from world.regions import MAPS, OUTDOORS, REGION_IDS, TOWN, Z, center

RENDERED = {'neutral', 'grass', 'water', 'electric', 'sand', 'ice', 'lava'}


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

    def test_every_place_has_a_ground_that_can_be_drawn(self):
        self.assertLessEqual(set(scenery.GROUND), set(REGION_IDS))
        self.assertLessEqual({*scenery.GROUND.values(), *scenery.AT.values()}, RENDERED)
        self.assertLessEqual(set(scenery.AT), set(SPOTS))
        self.assertEqual('neutral', scenery.ground(OUTDOORS))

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
