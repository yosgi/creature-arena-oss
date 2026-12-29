"""The world of chapter two: two new zones and three rooms, exits, wild partners, elites and the
boss, two shared battles, the friendly match and its rematch, collecting evidence apart, the
last letter, the last train and what happens to Chestnut, saves, and a check of the texts.
"""
import gzip
import json
import re
import tempfile
import unittest
from collections import deque
from pathlib import Path
from unittest import mock

from activities.life import HOUR
from battle.trials import Trial
from creatures.field_data import (
    CHAPTER2_EVOLVED, CHAPTER2_ORIGINAL, CHAPTER2_POOLS, CHAPTER2_SPECIES, FORMS,
    GATE_CLEARANCE, POOLS,
)
from field.catalog import WORLD
from field.population import calm_spot
from rooms import saves
from rooms.room import Room
from stories import chapter2, elites, lamplight
from stories.chapter2 import STORY, fresh_state
from world import places
from world.places import SPOTS
from world.regions import (
    FURNITURE, GATES, MAPS, NAMES, OUTDOORS, ROOMS, ROOM_TABLE, SITES, Z, ZONES, cell, center,
    near_gate, route, zone_look,
)

from test_chapter1_world import (
    Helpers, cleared_gym_staff, field, gate, setUpModule, tearDownModule, walk, worst,
)

LANE, WASTE, TOWNLET = Z('persimmon_lane'), Z('railside_waste'), Z('maple_bridge')
STATION, TOWER, HOME7 = Z('room.maple_station'), Z('room.signal_tower'), Z('room.lane_seven')
NEW = (LANE, WASTE)
ROOT = Path(__file__).resolve().parents[2]
BANNED = ('实验', '联盟', '失踪')


def at(f, hour):
    f.life.offset = hour*HOUR - f.now


class Layout(unittest.TestCase):
    def test_ids_order_and_rooms(self):
        self.assertEqual(['persimmon_lane', 'railside_waste'], [a['id'] for a in ZONES[15:17]])
        self.assertEqual(['柿子巷', '铁道旁荒地'], NAMES[15:17])
        self.assertEqual(['room.maple_station', 'room.signal_tower', 'room.lane_seven'],
                         [r[0] for r in ROOM_TABLE[12:15]])
        self.assertEqual([TOWNLET, WASTE, LANE], [ROOMS[z-OUTDOORS][0] for z in (STATION, TOWER, HOME7)])
        # The old landmark of the station is now the front of Maple Bridge station: the same
        # cells, and only one station on the map.
        self.assertEqual(1, sum(b == (32, 13, 'town_station') for b in MAPS[TOWNLET]['buildings']))
        for z in NEW:
            self.assertEqual((64, 48), (len(MAPS[z]['rows'][0]), len(MAPS[z]['rows'])))
            self.assertGreaterEqual(sum(g['kind'] == 'gate' for g in GATES[z]), 2)
            self.assertEqual(2, ZONES[z]['chapter'])

    def test_links_from_the_plan(self):
        links = {(NAMES[a], NAMES[g['to']], g['name']) for a in range(OUTDOORS) for g in GATES[a] if g['kind'] == 'gate'}
        for row in [('枫桥镇', '柿子巷', '柿子巷口'), ('柿子巷', '铁道旁荒地', '铁道小路'),
                    ('铁道旁荒地', '赤岩谷', '旧铁路桥'), ('赤岩谷', '铁道旁荒地', '旧铁路桥')]:
            self.assertIn(row, links)
        self.assertEqual([3, -2], zone_look(LANE)['grid'])
        self.assertEqual([3, -1], zone_look(WASTE)['grid'])

    def test_looks_and_music(self):
        self.assertEqual(dict(family='town', variant='dusk'), WORLD['looks'][LANE]['music'])
        self.assertEqual(dict(family='mountain', variant='rails'), WORLD['looks'][WASTE]['music'])
        self.assertEqual(30, WORLD['looks'][WASTE]['rails'])


class Routes(unittest.TestCase):
    """Chapter two can be reached from Tide town in both directions with every obstacle in place,
    and no road is one-way.
    """

    def test_reachable_both_ways(self):
        seen, todo = {Z('tide_town')}, deque([Z('tide_town')])
        while todo:
            z = todo.popleft()
            for g in GATES[z]:
                if g['to'] < OUTDOORS and g['to'] not in seen:
                    seen.add(g['to'])
                    todo.append(g['to'])
        self.assertTrue(set(NEW) <= seen)
        for z in NEW:
            ins = {a for a in range(OUTDOORS) for g in GATES[a] if g['to'] == z}
            self.assertGreaterEqual(len(ins), 2, NAMES[z])

    def test_every_gate_and_door_walkable_with_obstacles(self):
        for z in (LANE, WASTE, Z('red_rock_valley'), TOWNLET):
            for g in GATES[z]:
                self.assertTrue(route(center(32, 24), center(g['x'], g['y']), z, True, worst(z)), (NAMES[z], g['name']))

    def test_a_trainer_walks_from_red_rock_to_the_station(self):
        f = field()
        p = f.players[0]
        p.update(region=Z('red_rock_valley'), pos=center(32, 24))
        walk(self, f, 0, Z('red_rock_valley'), gate(Z('red_rock_valley'), WASTE))
        walk(self, f, 0, WASTE, gate(WASTE, LANE))
        walk(self, f, 0, LANE, gate(LANE, TOWNLET))
        walk(self, f, 0, TOWNLET, gate(TOWNLET, STATION))
        self.assertEqual(STATION, p['region'])

    def test_every_chapter_two_spot_reachable(self):
        for k, s in SPOTS.items():
            if s['z'] in NEW + (STATION, TOWER, HOME7) or k in ('tide_rematch', 'wind_rematch'):
                start = center(32, 24) if s['z'] < OUTDOORS else center(5, 7)
                self.assertTrue(route(start, center(s['x'], s['y']), s['z'], True, worst(s['z'])), k)


class Pools(unittest.TestCase):
    def test_pools_and_bands(self):
        self.assertEqual(list(CHAPTER2_POOLS.values()), POOLS[15:17])
        f = field(seed=3)
        for z in NEW:
            ms = [m for m in f.wild.values() if m['region'] == z]
            self.assertTrue(ms)
            for m in ms:
                low, high = CHAPTER2_SPECIES[m['key']][2]
                self.assertTrue(low <= m['level'] <= high, m)

    def test_half_original_half_reused(self):
        original = [k for k, v in CHAPTER2_SPECIES.items() if v[5]]
        self.assertEqual(6, len(original))
        self.assertEqual(12, len(CHAPTER2_SPECIES))
        home = set().union(*POOLS[:15])
        self.assertFalse(home & set(CHAPTER2_SPECIES))

    def test_aggressive_never_in_station_or_lane(self):
        """Aggressive species do not spawn in the station or on the main street of Persimmon lane."""
        self.assertFalse(calm_spot(LANE, center(20, 24)))
        self.assertFalse(calm_spot(STATION, center(5, 5)))
        f = field(seed=9)
        for _ in range(300):
            f.spawn(LANE, list(SITES[LANE][0]))
            m = f.spawn(WASTE, list(SITES[WASTE][0]), 'alleyhound')
            x, y = cell(m['pos'])
            self.assertFalse(near_gate(WASTE, x, y, GATE_CLEARANCE))
        # The same when one is asked for by name: Persimmon lane is a town without spawn cells for
        # them, so the mildest species of the zone comes instead.
        for key in ('alleyhound', 'tinbeetle', 'lanewarden'):
            self.assertEqual(POOLS[LANE][0], f.spawn(LANE, list(SITES[LANE][0]), key)['key'], key)
        lane = [m['key'] for m in f.wild.values() if m['region'] == LANE]
        self.assertFalse({'alleyhound', 'tinbeetle', 'lanewarden'} & set(lane))
        self.assertFalse([m for m in f.wild.values() if m['region'] >= OUTDOORS])

    def test_night_and_dusk_keys(self):
        f = field(seed=4)
        at(f, 12)
        noon = [f.spawn(LANE, list(SITES[LANE][0]))['key'] for _ in range(400)]
        self.assertNotIn('murkrow', noon)
        self.assertNotIn('origrane', noon)
        at(f, 17)
        dusk = [f.spawn(LANE, list(SITES[LANE][0]))['key'] for _ in range(600)]
        self.assertIn('origrane', dusk)
        at(f, 23)
        night = [f.spawn(WASTE, list(SITES[WASTE][0])) for _ in range(300)]
        self.assertIn('clockowl', [m['key'] for m in night])

    def test_clockowl_only_on_the_tower_at_night(self):
        """The clock owl is only at the old signal tower at night, never in Persimmon lane by day."""
        self.assertNotIn('clockowl', CHAPTER2_POOLS['柿子巷'])
        f = field(seed=5)
        for hour in (9, 12, 15):
            at(f, hour)
            for z in NEW:
                self.assertNotIn('clockowl', [f.spawn(z, list(SITES[z][0]))['key'] for _ in range(300)])
        at(f, 23)
        owls = [m for m in (f.spawn(WASTE, list(SITES[WASTE][0])) for _ in range(400)) if m['key'] == 'clockowl']
        self.assertTrue(owls)
        tx, ty = ZONES[WASTE]['night_perch']
        for m in owls:
            x, y = cell(m['home'])
            # Within 6 cells of the tower, but not in front of its door.
            self.assertLessEqual(max(abs(x-tx), abs(y-ty)), 6, (x, y))
            self.assertFalse(near_gate(WASTE, x, y, 3), (x, y))

    def test_lane_pool_has_seven_species(self):
        # The seven guaranteed places of Persimmon lane all differ, and the rare one is the steam
        # snail (not aggressive, so allowed in a town).
        lane = POOLS[LANE]
        self.assertEqual(7, len(set(lane)))
        self.assertEqual('steamsnail', lane[5])


class Encounters(Helpers, unittest.TestCase):
    def test_hound_boss(self):
        h = SPOTS['hound']
        self.assertEqual((WASTE, 'boss', 'lanewarden', 13), (h['z'], h['kind'], h['form'], h['level']))

    def test_feed_or_fight_the_hound(self):
        f = field()
        a = self.look(f, 'hound')
        self.assertNotIn('feed', [c for c, _ in a['buttons']])
        f.life.bags[0]['bread'] = 1
        self.do(f, 'hound', 'feed')
        self.assertIn('hound', f.flags)
        self.assertEqual(0, f.life.bags[0]['bread'])
        g = field()
        self.do(g, 'hound', 'fight')
        g.finish(0, 'A')
        self.assertIn('hound', g.flags)
        g.close_result(0)
        self.do(g, 'hound', 'befriend')
        self.assertEqual('lanewarden', g.books[0][-1]['form'])

    def test_coop_battles_only_offer_coop(self):
        for k, lv in (('switchyard', 12), ('tower_owl', 13)):
            self.assertEqual(lv, SPOTS[k]['level'])
            f = field()
            a = self.look(f, k)
            cmds = [c for c, _ in a['buttons']]
            self.assertIn('coop', cmds)
            self.assertNotIn('fight', cmds)
            # Solo play: the AI companion takes the second seat.
            f.act(0, 'resolve', [a['ticket'], 'coop'])
            trial = f.fights[0]
            self.assertIsInstance(trial, Trial)
            self.assertTrue(trial.coop)
            self.assertEqual([0, 1], trial.seats)
            self.assertTrue(trial.game.assist[1])
            f.finish(0, 'A')
            self.assertIn(k, f.flags)

    def test_coop_battle_with_a_friend(self):
        f = field(solo=False)
        a = self.look(f, 'switchyard')
        f.act(0, 'resolve', [a['ticket'], 'coop'])
        self.assertIsNotNone(f.invite)
        f.act(1, 'reply', [f.invite['ticket'], True])
        self.assertIs(f.fights[0], f.fights[1])
        self.assertFalse(f.fights[0].game.assist[1])
        f.fights[0].game.close()

    def test_rematches_need_the_badge_and_pay_coins_only(self):
        for k, orig in (('tide_rematch', 'tide'), ('wind_rematch', 'wind')):
            self.assertEqual(12, SPOTS[k]['level'])
            self.assertNotIn('badge', SPOTS[k])
            f = field()
            f.players[0]['region'] = SPOTS[k]['z']
            self.assertNotIn(k, {s['id'] for s in f.view(0)['trip']['spots']})
            cleared_gym_staff(f,orig)
            self.do(f, orig, 'fight')
            f.finish(0, 'A')
            self.assertEqual(SPOTS[orig]['badge'], f.results[0]['badge'])
            f.close_result(0)
            badges = f.badge_count(0)
            coins = f.life.coins[0]
            if k == 'wind_rematch':  # out in the yard with her horses by now (stories/reins.py): call her in
                self.assertFalse(f.suzuno_inside())
                f.players[0].update(region=SPOTS[k]['z'], pos=center(SPOTS[k]['x'], SPOTS[k]['y']+1))
                for _ in range(400):
                    f.tick(.05)
                    if f.nearest(0, k):
                        break
                self.assertTrue(f.nearest(0, k), 'she never came to the stage')
            self.do(f, k, 'fight')
            f.finish(0, 'A')
            self.assertEqual(badges, f.badge_count(0))
            self.assertEqual(coins+40, f.life.coins[0])
            self.assertIsNone(f.results[0]['badge'])
            f.close_result(0)
            # The first battle and the rematch share one arena, and every player only sees their
            # own stage.
            g = field(solo=False)
            g.seen[0][orig] = '胜利'
            g.players[1]['region'] = SPOTS[orig]['z']
            ids = {s['id'] for s in g.view(1)['trip']['spots']}
            self.assertIn(orig, ids)
            self.assertNotIn(k, ids)
            g.players[0]['region'] = SPOTS[orig]['z']
            own = {s['id'] for s in g.view(0)['trip']['spots']}
            self.assertIn(k, own)
            self.assertNotIn(orig, own)

    def test_friend_without_the_gym_gets_no_rematch_reward(self):
        """A friend invited into the rematch who never won the first battle gets neither the win
        nor the coins.
        """
        g = field(solo=False)
        g.seen[0]['tide'] = '胜利'
        a = self.look(g, 'tide_rematch', 0)
        g.players[1].update(region=g.players[0]['region'], pos=list(g.players[0]['pos']))
        g.act(0, 'resolve', [a['ticket'], 'coop'])  # the friend stands beside and is asked
        g.act(1, 'reply', [g.invite['ticket'], True])
        self.assertIsNotNone(g.fights[0])
        self.assertIs(g.fights[0], g.fights[1])
        coins = list(g.life.coins)
        g.finish(0, 'A')
        self.assertEqual(coins[0]+40, g.life.coins[0])
        self.assertEqual('胜利', g.seen[0]['tide_rematch'])
        self.assertEqual(coins[1], g.life.coins[1])
        self.assertNotEqual('胜利', g.seen[1].get('tide_rematch'))
        self.assertEqual(0, g.results[1]['coins'])
        self.assertIn('潮汐', g.results[1]['trial'])



class Letter(Helpers, unittest.TestCase):

    def test_mother_without_any_lead_just_chats(self):
        f = field()
        a = self.look(f, 'ahe_mother')
        self.assertEqual([], a['buttons'])
        self.assertNotIn('看病', a['text'])

    def morning(self, solo=True):
        f = field(solo=solo)
        f.ch2['pages'].update(home=True, tower=True)
        f.ch2['done'] = True
        f.ch2['chestnut'].update(met=True, train='morning')
        return f

    def test_follow_shows_in_the_follower_slot(self):
        f = self.morning(solo=False)
        self.do(f, 'chestnut_morning', 'follow', 1)
        self.assertEqual(('chosen', 'follow', 1), tuple(f.ch2['chestnut'][k] for k in ('train', 'choice', 'seat')))
        for i in (0, 1):
            trip = f.view(i)['trip']
            self.assertEqual(['platcat', 1], trip['escort'])
            self.assertEqual(['platcat', 1], trip['follower'])
            self.assertIn('纪念册', f.log[i][-1])
            self.assertIn('chestnut', f.seen[i])
        # It takes no place in the team: the book has no extra station cat.
        self.assertFalse([b for b in f.books[1] if b['key'] == 'platcat'])



class Saves(Helpers, unittest.TestCase):
    def room(self, folder):
        r = Room()
        r.path = Path(folder)/'CH2SAVE0.gz'
        r.tokens = ['Alice', 'Bob']
        g = r.game
        for i in (0, 1):
            g.act(i, dict(rev=g.revision, action='ok', value=dict(name='小'+str(i), look=i)))
        for i in (0, 1):
            g.choose(i, [i])
        return r

    def restored(self, r):
        back = Room()
        back.path = r.path
        self.assertTrue(saves.restore(back, 'Alice'))
        return back.game.field

    def test_choice_and_evidence_survive_a_reload(self):
        """What happened to Chestnut survives a reconnect, and evidence is kept per trainer."""
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            f = r.game.field
            f.ch2['evidence'] = [['mailbox'], ['window']]
            f.ch2['pages'].update(home=True, tower=True)
            f.ch2['done'] = True
            f.ch2['chestnut'].update(met=True, train='chosen', choice='follow', seat=1)
            saves.checkpoint(r)
            raw = json.loads(gzip.decompress(r.path.read_bytes()))
            self.assertEqual(2, raw['version'])
            self.assertEqual('follow', raw['chapter2']['chestnut']['choice'])
            back = self.restored(r)
            self.assertEqual(f.ch2, back.ch2)
            self.assertEqual(['platcat', 1], back.view(0)['trip']['escort'])
            # After disconnecting and returning, Chestnut still follows the same trainer.
            back.set_presence([False, True])
            back.tick(.1)
            back.set_presence([False, False])
            self.assertEqual(1, back.ch2['chestnut']['seat'])

    def test_old_and_bad_saves(self):
        with tempfile.TemporaryDirectory() as folder:
            r = self.room(folder)
            saves.checkpoint(r)
            raw = json.loads(gzip.decompress(r.path.read_bytes()))
            raw.pop('chapter2')
            r.path.write_bytes(gzip.compress(json.dumps(raw).encode()))
            self.assertEqual(fresh_state(), self.restored(r).ch2)
            # Broken data: chose to travel together without having read the letter, and strange
            # things among the evidence.
            raw['chapter2'] = {'chestnut': {'train': 'chosen', 'choice': 'follow', 'seat': 'x'},
                               'evidence': [['mailbox', 'bogus'], 7], 'pages': [], 'done': True}
            r.path.write_bytes(gzip.compress(json.dumps(raw).encode()))
            back = self.restored(r)
            self.assertEqual([['mailbox'], []], back.ch2['evidence'])
            self.assertIsNone(back.ch2['chestnut']['choice'])
            self.assertFalse(back.ch2['done'])

    def test_nothing_escapes(self):
        """Stand at every place and press every button that appears with a real panel ticket, so
        the story handlers really run. Then hit the public entry points with random commands
        and broken states: nothing may raise.
        """
        calls = []
        real = chapter2.ChapterTwo._ch2_resolve

        def spy(f, *a):
            calls.append(a[:2])
            return real(f, *a)
        keys = sorted(STORY | {'hound', 'switchyard', 'tower_owl', 'tide_rematch'})
        with mock.patch.object(chapter2.ChapterTwo, '_ch2_resolve', spy):
            for solo in (True, False):
                f = field(solo=solo)
                for hour in (12, 19, 19, 8):
                    at(f, hour)
                    f.tick(.05)
                    for i in ((0,) if solo else (0, 1)):
                        for k in keys:
                            p, s = f.players[i], f.nearest(i, k) or SPOTS[k]
                            p.update(region=s['z'], pos=center(s['x'], s['y']))
                            f.panel[i] = None
                            f.act(i, 'site', k)
                            a = f.view(i)['trip']['point']
                            for cmd, _ in (a or {}).get('buttons', []):
                                f.act(i, 'site', k)
                                a = f.view(i)['trip']['point']
                                if a:
                                    f.act(i, 'resolve', [a['ticket'], cmd])
                                for n in (0, 1):
                                    if f.fights[n]:
                                        f.finish(n, 'A')
                                    f.close_result(n)
        hit = set(calls)
        for row in [(0, 'letter_pile'), (0, 'ahe_mother')]:
            self.assertIn(row, hit)
        f = field()
        with self.assertLogs(level='ERROR'):
            for bad in (None, 'x', {'chestnut': 3}, None):
                for k in keys:
                    for cmd in ('meet', 'a', 'swap', 'read', 'watch', 'follow', 'bogus', None, 3):
                        f.ch2_resolve(0, k, cmd)
                        f.ch2_feed(0, k)
                        f.ch2_panel(0, k, 1)
                f.ch2['pages'] = bad
                f.ch2['chestnut'] = bad
        f = field()
        f.ch2['chestnut'] = None
        f.ch2['evidence'] = 'x'
        f.tick(.1)
        f.view(0)
        self.assertEqual(fresh_state(), f.ch2)
        f.load_ch2({'chestnut': 5, 'evidence': None, 'pages': {'home': 'yes'}})
        self.assertEqual(fresh_state(), f.ch2)


class Goals(Helpers, unittest.TestCase):
    def test_goals_follow_chapter_two(self):
        f = field()
        f.players[0].update(region=LANE, pos=center(32, 24))
        self.assertIn(f.view(0)['goal']['id'], ('switchyard', 'tower_owl', 'letter_pile', 'ahe_mother'))
        # Maple Bridge and its station hold no goals of chapter two any more.
        self.assertFalse({'chestnut', 'evidence'} & set(f.ch2_goals(0)))
        f.players[0].update(region=Z('tide_town'), pos=center(32, 24))
        self.assertEqual('tide', f.view(0)['goal']['id'])


class Text(unittest.TestCase):
    """No text of chapter two contains the words for experiment, league or missing."""

    def texts(self):
        out = [(ROOT/'adventure/server/stories/chapter2.py').read_text()]
        out += [(ROOT/p).read_text() for p in ('data/i18n/chapter2.json', 'data/chapter2/creatures.json')]
        ch2_rooms = {'room.maple_station', 'room.signal_tower', 'room.lane_seven'}
        out += [json.dumps(r, ensure_ascii=False) for r in ROOM_TABLE if r[0] in ch2_rooms]
        out += [json.dumps(FURNITURE[n], ensure_ascii=False) for n, r in enumerate(ROOM_TABLE) if r[0] in ch2_rooms]
        out += [NAMES[z] for z in NEW]
        keys = [k for k, s in SPOTS.items() if s['z'] in NEW + (STATION, TOWER, HOME7)] + ['tide_rematch', 'wind_rematch']
        for k in keys:
            out.append(json.dumps(SPOTS[k], ensure_ascii=False))
            for table in (elites.TRAIL_TEXT, places.DETAIL, places.AFTER, places.CLUES):
                out.append(json.dumps(table.get(k, ''), ensure_ascii=False))
        f = field()
        for k in sorted(STORY):
            f.panel[0] = (k, 1)
            out.append(json.dumps(f.ch2_panel(0, k, 1), ensure_ascii=False))
        # Pokedex entries, species names and words drawn by the client are checked as well.
        out += [(ROOT/'data/identity'/(k+'.json')).read_text() for k in CHAPTER2_ORIGINAL]
        forms = set(CHAPTER2_SPECIES) | set(CHAPTER2_EVOLVED.values())
        out += [v[0] + v[3] for v in CHAPTER2_SPECIES.values()] + [FORMS[k] for k in sorted(forms)]
        # Scan the whole client. The only exception is the lab bench, old furniture of the
        # home laboratory that has nothing to do with chapter two.
        for js in sorted((ROOT/'adventure/web').rglob('*.js')):
            out.append(js.read_text().replace("'实验台'", ''))
        return out

    def test_no_banned_words(self):
        texts = self.texts()
        self.assertGreater(len(texts), 20)
        for text in texts:
            for word in BANNED:
                self.assertNotIn(word, text)

    def test_scan_covers_identity_search_names_and_client(self):
        """The scan really covers these places: a banned word put into any of them is found."""
        joined = '\n'.join(self.texts())
        for probe in (chapter2.PAGE_TOWER.split('\n')[0], FORMS['lanewarden'], 'trip?.escorts',
                      '"family_id": "clockowl"', "case 'rails'"):
            self.assertIn(probe, joined)

    def test_chestnut_and_lamplight_lines_do_not_echo(self):
        """Chestnut waited three years and the lamp ten: the two stories do not echo each other
        with the same line.
        """
        mine = (ROOT/'adventure/server/stories/chapter2.py').read_text()
        self.assertNotIn('小灯', mine)
        self.assertNotIn('十年', mine)
        lamp = set(re.findall(r'[一-鿿]{6,}', ''.join(lamplight.LAMP) + lamplight.LAMP_END))
        self.assertFalse([s for s in lamp if s in mine])


if __name__ == '__main__':
    unittest.main()
